"""Construct explicitly SYNTHETIC SRAM/frames from built demo ELFs, not a simulator."""
from pathlib import Path
import argparse
import json
import re
import struct
import subprocess

p = argparse.ArgumentParser()
p.add_argument('--ide-root', required=True)
p.add_argument('--build-root', required=True)
p.add_argument('--output', required=True)
a = p.parse_args()
ide, builds, out = map(lambda v: Path(v).resolve(), (a.ide_root, a.build_root, a.output))
out.mkdir(parents=True, exist_ok=False)
repo = Path(__file__).resolve().parents[3]
bindir = ide / 'haawking-tools/compiler/haawking-elf-gcc/bin'

def run(tool, *args):
    return subprocess.check_output([str(bindir / tool), *map(str, args)], encoding='utf-8', errors='replace', timeout=30)

cases = []
for mode in [1, 0]:
    for chip in ['hx2800137', 'hx280025']:
        project = chip + '_attach_demo'
        elf = builds / ('mode_' + str(mode)) / project / (project + '.elf')
        symbols = {}
        for line in run('haawking-elf-nm.exe', '-n', elf).splitlines():
            m = re.match(r'([0-9a-fA-F]+)\s+\w\s+(\S+)', line)
            if m:
                symbols[m[2]] = int(m[1], 16)
        disassembly = run('haawking-elf-objdump.exe', '-d', elf)
        functions, current = {}, None
        for line in disassembly.splitlines():
            m = re.match(r'^([0-9a-fA-F]+) <([^>]+)>:$', line)
            if m:
                current = functions.setdefault(m[2], [])
                continue
            m = re.match(r'^\s*([0-9a-fA-F]+):\s+([0-9a-fA-F]+)\s+([.\w]+)\s*(.*)', line)
            if m and current is not None:
                current.append((int(m[1], 16), len(m[2]) // 2, m[3], m[4]))
        chain = ['main', 'DEMO_run', 'demoProcessCycle']
        if mode:
            chain += ['demoStallEntry', 'demoStallLeaf']
        profile = (repo / 'tools/hx2000_attach_debug/configs/templates' / chip / 'capture.psd1').read_text()
        regions = [{'Name': m[0], 'Start': int(m[1], 16), 'End': int(m[2], 16)} for m in
                   re.findall(r"Name = '(\w+)'; Start = (0x[\da-fA-F]+); End = (0x[\da-fA-F]+)", profile)]
        memories = [(r, bytearray(r['End'] - r['Start'])) for r in regions]

        def word(address, value):
            for region, data in memories:
                if region['Start'] <= address <= region['End'] - 4:
                    struct.pack_into('<I', data, address - region['Start'], value)
                    return
            raise ValueError('Synthetic write outside SRAM: ' + hex(address))

        sp = symbols['__global_sp$']
        saved_ra = 0
        for index, name in enumerate(chain):
            instructions = functions[name]
            alloc = re.search(r'sp,sp,-(\d+)', instructions[0][3])
            if instructions[0][2] != 'addi' or not alloc:
                raise ValueError('Unsupported actual compiler frame prologue: ' + name)
            sp -= int(alloc[1])
            for address, length, opcode, args in instructions[:8]:
                match = re.match(r'ra,(\d+)\(sp\)', args)
                if opcode == 'sw' and match:
                    word(sp + int(match[1]), saved_ra)
            if index + 1 < len(chain):
                callee = chain[index + 1]
                calls = [(addr, length) for addr, length, op, args in instructions if op in ['jal', 'jalr'] and '<' + callee + '>' in args]
                if len(calls) != 1:
                    raise ValueError('Cannot identify exact call site: ' + name + ' -> ' + callee)
                saved_ra = sum(calls[0])
        loops = []
        for addr, length, op, args in functions[chain[-1]]:
            m = re.search(r'([0-9a-fA-F]+) <' + re.escape(chain[-1]) + r'\+0x[0-9a-fA-F]+>', args)
            if op == 'j' and m and int(m[1], 16) <= addr:
                loops.append(int(m[1], 16))
        if not loops:
            raise ValueError('No stable loop PC found.')
        counter = 65536 if mode else 1234
        values = [counter, counter ^ 0xA5A5A5A5, 0x12345678, 0x87654321]
        word(symbols['g_demo_counter'], counter)
        for i, value in enumerate([mode, 2 if mode else 1, counter, 65536, 0x5354414C if mode else 0]):
            word(symbols['g_demo_status'] + 4 * i, value)
        for i, value in enumerate(values):
            word(symbols['g_demo_samples'] + 4 * i, value)
        word(symbols['g_demo_sample_ptr'], symbols['g_demo_samples'])
        word(symbols['s_demo_cookie'], 0x5A5AA5A5 if mode else 0)
        if mode:
            # The leaf keeps stackCookie at sp+40 in this verified compiler prologue.
            word(sp + 40, 0x5A5AA5A5)
        regs = [0] * 40  # x0..x31, PC, seven declared CSRs.
        regs[1], regs[2], regs[3], regs[32] = saved_ra, sp, symbols['__global_pointer$'], loops[-1]
        folder = out / (chip + '_mode_' + str(mode))
        folder.mkdir()
        for region, data in memories:
            region['File'] = region['Name'] + '.bin'
            (folder / region['File']).write_bytes(data)
        fixture = {'Origin': 'SYNTHETIC; not hardware, simulation, or execution proof', 'Elf': str(elf),
                   'Chip': chip, 'Mode': mode, 'Registers': regs, 'Regions': regions,
                   'ExpectedStack': list(reversed(chain)), 'ExpectedCounter': counter}
        (folder / 'fixture.json').write_text(json.dumps(fixture, indent=2), encoding='utf-8')
        (folder / 'disassembly.txt').write_text(disassembly, encoding='utf-8')
        cases.append(str(folder / 'fixture.json'))
(out / 'cases.json').write_text(json.dumps(cases, indent=2), encoding='utf-8')
print(json.dumps({'hardware_access': False, 'cases': cases}, indent=2))
