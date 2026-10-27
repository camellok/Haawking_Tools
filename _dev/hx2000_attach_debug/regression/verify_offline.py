"""Development-only feasibility probe; creates ELF + synthetic core, no device access."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import struct
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--ide-root', required=True)
parser.add_argument('--output', required=True)
args = parser.parse_args()
ide = Path(args.ide_root).resolve()
out = Path(args.output).resolve()
out.mkdir(parents=True, exist_ok=True)
src = Path(__file__).resolve().parent
llvm = ide / 'haawking-tools/compiler/Haawking-RISCV-LLVM/bin'
gcc = ide / 'haawking-tools/compiler/haawking-elf-gcc'
cc = llvm / 'riscv32-haawking-elf-gcc.exe'
gdb = gcc / 'bin/haawking-elf-gdb.exe'
transcript = []

def run(cmd):
    cmd = [str(x) for x in cmd]
    result = subprocess.run(cmd, cwd=out, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            encoding='utf-8', errors='replace', timeout=30)
    transcript.append(subprocess.list2cmdline(cmd) + '\n' + result.stdout)
    (out / 'transcript.txt').write_text('\n\n'.join(transcript), encoding='utf-8')
    return result

flags = ['-march=rv32imfc_xhaawkaa1p0_xhaawkab1p0_xhaawkac1p0', '-mabi=ilp32f',
         '-menable-experimental-extensions', '--target=riscv32-unknown-elf',
         '--sysroot=' + str(gcc / 'riscv32-unknown-elf'), '--gcc-toolchain=' + str(gcc),
         '-O0', '-g3', '-gdwarf-3', '-fno-omit-frame-pointer', '-fno-optimize-sibling-calls']
objects = []
for filename in ['offline_fixture.c', 'offline_duplicate.c', 'offline_frames.S']:
    obj = out / (Path(filename).stem + '.o')
    result = run([cc, *flags, '-c', src / filename, '-o', obj])
    if result.returncode:
        raise RuntimeError(result.stdout)
    objects.append(obj)
elf = out / 'fixture.elf'
result = run([cc, *flags, '-nostdlib', '-nostartfiles', '-T', src / 'offline_fixture.ld',
              '-Wl,-Map,' + str(out / 'fixture.map'), '-o', elf, *objects])
if result.returncode:
    raise RuntimeError(result.stdout)
nm = run([llvm / 'llvm-nm.exe', '-n', elf])
symbols = {}
for line in nm.stdout.splitlines():
    m = re.match(r'([0-9a-fA-F]+)\s+\w\s+(\S+)', line)
    if m:
        symbols[m[2]] = int(m[1], 16)
ram_base, ram_size = 0x10000, 0x4000
ram = bytearray(ram_size)
def word(address, value):
    struct.pack_into('<I', ram, address - ram_base, value)
word(symbols['fixture_counter'], 0xAABBCCDD)
word(symbols['fixture_static_state'], 0x12345678)
word(symbols['fixture_status'], 0x44)
word(symbols['fixture_status'] + 4, 0x55)
for index, value in enumerate([0x10, 0x20, 0x30, 0x40]):
    word(symbols['fixture_array'] + 4 * index, value)
word(symbols['fixture_pointer'], 0x20000000)
word(0x12FD8, 0x12FF0)
word(0x12FDC, symbols['fixture_middle_return'])
word(0x12FE8, 0x13000)
word(0x12FEC, symbols['fixture_root_return'])
word(0x12FF8, 0)
word(0x12FFC, 0)
regs = [0] * 32  # Linux RV32 gregset: PC, x1..x31 (x0 is implicit).
regs[0] = symbols['fixture_stopped_pc']
regs[1] = symbols['fixture_middle_return']
regs[2] = 0x12FD0
regs[8] = 0x12FE0
status = bytearray(204)
struct.pack_into('<I', status, 0, 5)
struct.pack_into('<H', status, 12, 5)
struct.pack_into('<I', status, 24, 1234)
struct.pack_into('<32I', status, 72, *regs)
note = struct.pack('<III', 5, len(status), 1) + b'CORE\0\0\0\0' + status
ident = b'\x7fELF' + bytes([1, 1, 1, 3]) + bytes(8)
header = struct.pack('<16sHHIIIIIHHHHHH', ident, 4, 243, 1, 0, 52, 0, 3, 52, 32, 2, 0, 0, 0)
ph_note = struct.pack('<8I', 4, 0x100, 0, 0, len(note), len(note), 0, 4)
ph_ram = struct.pack('<8I', 1, 0x1000, ram_base, ram_base, len(ram), len(ram), 6, 0x1000)
core = bytearray(0x1000 + len(ram))
core[:52] = header
core[52:116] = ph_note + ph_ram
core[0x100:0x100 + len(note)] = note
core[0x1000:] = ram
(out / 'snapshot.core').write_bytes(core)
(out / 'ram.bin').write_bytes(ram)
(out / 'fixture_snapshot.json').write_text(json.dumps({'ram_base': ram_base, 'registers': regs,
    'symbols': symbols, 'origin': 'synthetic fixture, no hardware'}, indent=2), encoding='utf-8')
commands = ['set pagination off', 'set confirm off', 'core-file snapshot.core',
    'printf "CHECK_PC=%x\\n", $pc', 'printf "CHECK_SP=%x\\n", $sp',
    'printf "CHECK_GLOBAL=%x\\n", fixture_counter',
    'printf "CHECK_STATIC=%x\\n", fixture_static_state',
    'printf "CHECK_STRUCT=%x,%x\\n", fixture_status.state, fixture_status.count', 'bt']
cmd = [gdb, '-nx', '-batch', '-s', elf]
for command in commands:
    cmd += ['-ex', command]
result = run(cmd)
partial = bytearray(core)
# Omit all RAM PT_LOAD mappings while retaining registers/symbol information.
struct.pack_into('<H', partial, 44, 1)
(out / 'missing_ram.core').write_bytes(partial)
hole_result = run([gdb, '-nx', '-batch', '-s', elf, '-ex', 'core-file missing_ram.core',
                   '-ex', 'p/x fixture_counter'])
expected = ['CHECK_PC=' + format(regs[0], 'x'), 'CHECK_SP=12fd0', 'CHECK_GLOBAL=aabbccdd',
            'CHECK_STATIC=12345678', 'CHECK_STRUCT=44,55', 'fixture_leaf', 'fixture_middle', 'fixture_root']
checks = {value: value in result.stdout for value in expected}
checks['missing_ram_is_error_not_elf_initial_value'] = (
    hole_result.returncode != 0 and 'Cannot access memory' in hole_result.stdout
    and '11223344' not in hole_result.stdout.lower())
summary = {'pass': all(checks.values()) and result.returncode == 0, 'checks': checks,
           'gdb_return_code': result.returncode, 'gdb': str(gdb), 'elf_sha256': hashlib.sha256(elf.read_bytes()).hexdigest(),
           'hardware_access': False, 'dependency': 'Python used only to generate this development fixture, not required by released tool'}
(out / 'result.json').write_text(json.dumps(summary, indent=2), encoding='utf-8')
print(result.stdout)
print(json.dumps(summary, indent=2))
raise SystemExit(0 if summary['pass'] else 1)
