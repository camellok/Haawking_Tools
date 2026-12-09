"""Local build/OTP image audit only. Never connects to or programs a device."""
from pathlib import Path
import argparse
import json
import os
import re
import shutil
import struct
import subprocess

p = argparse.ArgumentParser()
p.add_argument('--output', required=True)
p.add_argument('--ide-root', default=r'D:\Haawking-IDE-2.3.17')
a = p.parse_args()
repo = Path(__file__).resolve().parents[3]
project = repo / 'tools/hx2000_attach_debug/demos/HX280025_GPIO_toggle'
ide = Path(a.ide_root)
out = Path(a.output).resolve()
out.mkdir(parents=True, exist_ok=False)

keys = {}
for line in (repo / 'tools/hx2000_attach_debug/configs/user/hx280025_board.cfg').read_text(encoding='utf-8-sig').splitlines():
    m = re.fullmatch(r'\s*set\s+(ATTACH_ZONE[12]_KEY[0-3])\s+(.+?)\s*', line)
    if not m:
        continue
    value = re.split(r'\s+#', m[2], maxsplit=1)[0].strip().strip('{}"\'')
    assert re.fullmatch(r'(?:0x)?[0-9a-fA-F]{8}', value), 'Invalid local key syntax'
    assert m[1] not in keys, 'Duplicate local key field'
    keys[m[1]] = int(value, 16)
assert all(f'ATTACH_ZONE{z}_KEY{i}' in keys for z in (1, 2) for i in range(4)), 'Missing local key field'

def redact(text):
    for value in keys.values():
        for token in (f'{value:08x}', f'{value:08X}', str(value)):
            text = text.replace(token, '[PRIVATE_WORD]')
    return text

def source_words(zone):
    text = (project / f'src/hx28002x_dcsm_z{zone}otp.S').read_text(encoding='utf-8-sig')
    m = re.search(rf'^\.section "b0_dcsm_zsel_z{zone}"[^\n]*\n(.*?)(?=^\.section|\Z)', text, re.M | re.S)
    assert m, 'Missing ZSB source section'
    words = [int(x, 16) for x in re.findall(r'^\s*\.word\s+0x([0-9a-fA-F]{8})\b', m[1], re.M)]
    assert len(words) == 8, 'Expected eight source ZSB words'
    assert words[4:] == [keys[f'ATTACH_ZONE{zone}_KEY{i}'] for i in range(4)], 'Source password differs from current local cfg'
    return words

z1 = source_words(1)
source_words(2)  # Retained disabled reference must still keep the original key data.
assert z1[:4] == [0xffffffff, 0xffffffff, 0xffffaaff, 0x55555555], 'Wrong Zone1 security configuration'
factory = [0xffffffff] * 8
factory[5] = 0x53ffffff  # ZSB7 word from the supplied OTP screenshot, not a user password.
assert all((old & new) == new for old, new in zip(factory, z1)), 'ZSB7 needs an impossible OTP 0-to-1 transition'
assert (0x1ffffff0 & 0x1fffffc0) == 0x1fffffc0, 'LinkPointer transition invalid'

metadata = {name: (project / name).read_bytes() for name in
            ('.project', '.cproject', '.haawking', 'HX280025_GPIO_toggle.launch')}
config = out / 'eclipse_config'
config.mkdir()
shutil.copy2(ide / 'configuration/config.ini', config / 'config.ini')
shutil.copytree(ide / 'configuration/org.eclipse.equinox.simpleconfigurator', config / 'org.eclipse.equinox.simpleconfigurator')
launcher = next((ide / 'plugins').glob('org.eclipse.equinox.launcher_*.jar'))
env = os.environ.copy()
env['PATH'] = os.pathsep.join([str(ide / 'haawking-tools/compiler/Haawking-RISCV-LLVM/bin'),
                             str(ide / 'haawking-tools/compiler/bin'), env.get('PATH', '')])
cmd = [str(ide / 'jre/bin/java.exe'), '-jar', str(launcher), '-nosplash', '-consoleLog',
       '-install', str(ide), '-configuration', str(config), '-data', str(out / 'workspace'),
       '-application', 'org.eclipse.cdt.managedbuilder.core.headlessbuild', '-no-indexer',
       '-import', str(project), '-cleanBuild', 'HX280025_GPIO_toggle/Debug']
print('Build: vendor CDT, original project, Debug; hardware access disabled.', flush=True)
proc = subprocess.Popen(cmd, env=env, cwd=out, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                        text=True, encoding='utf-8', errors='replace', creationflags=subprocess.CREATE_NO_WINDOW)
try:
    log, _ = proc.communicate(timeout=180)
except subprocess.TimeoutExpired:
    subprocess.run(['taskkill', '/PID', str(proc.pid), '/T', '/F'], capture_output=True)
    log, _ = proc.communicate()
    (out / 'build.log').write_text(redact(log), encoding='utf-8')
    raise RuntimeError('Owned build timed out; inspect sanitized build.log') from None
(out / 'build.log').write_text(redact(log), encoding='utf-8')
assert proc.returncode == 0, 'Vendor headless build failed; inspect sanitized build.log'
assert all((project / name).read_bytes() == data for name, data in metadata.items()), 'Project or IDE launch metadata changed during build'

build = project / 'Debug'
elf = build / 'HX280025_GPIO_toggle.elf'
hexfile = build / 'HX280025_GPIO_toggle.hex'
assert elf.is_file() and hexfile.is_file(), 'Expected fresh ELF/HEX missing'
assert all(name in (build / 'src/subdir.mk').read_text() for name in
           ('hx28002x_dcsm_z1otp.S', 'hx28002x_dcsm_z2otp.S')), 'CDT did not include both OTP assembly files'

image = elf.read_bytes()
assert image[:6] == b'\x7fELF\x01\x01', 'Expected ELF32 little endian'
assert struct.unpack_from('<H', image, 18)[0] == 243, 'Expected RISC-V ELF'
entry, = struct.unpack_from('<I', image, 24)
assert entry == 0x600000, 'Unexpected Flash program entry'
shoff, = struct.unpack_from('<I', image, 32)
shsize, shnum, shstr = struct.unpack_from('<HHH', image, 46)
headers = [struct.unpack_from('<10I', image, shoff + i * shsize) for i in range(shnum)]
strings_header = headers[shstr]
strings = image[strings_header[4]:strings_header[4] + strings_header[5]]
sections = {}
for h in headers:
    name = strings[h[0]:].split(b'\0', 1)[0].decode('ascii')
    sections[name] = h

linkwords = [0x1fffffc0, 0xffffffff, 0x1fffffc0, 0xffffffff, 0x1fffffc0, 0xffffffff]
expected = {}
for name, address, words in (('.dcsm_otp_z1_linkpointer', 0x7a0000, linkwords),
                             ('.dcsm_zsel_z1', 0x7a0100, z1)):
    h = sections[name]
    raw = struct.pack('<' + 'I' * len(words), *words)
    assert h[1] == 1 and h[3] == address and h[5] == len(raw), 'Wrong OTP section type, address or size'
    assert image[h[4]:h[4] + h[5]] == raw, 'ELF OTP bytes do not match the approved profile'
    expected.update({address + i: b for i, b in enumerate(raw)})
for name, h in sections.items():
    if h[5] and (h[2] & 2) and 0x7a0000 <= h[3] < 0x7a0800:
        assert name in ('.dcsm_otp_z1_linkpointer', '.dcsm_zsel_z1'), 'Unapproved allocated OTP section'

memory = {}
base = 0
eof = False
for line in hexfile.read_text().splitlines():
    assert line.startswith(':'), 'Invalid Intel HEX line'
    data = bytes.fromhex(line[1:])
    assert len(data) == data[0] + 5 and sum(data) & 255 == 0, 'Intel HEX checksum or length error'
    count, address, kind = data[0], int.from_bytes(data[1:3], 'big'), data[3]
    payload = data[4:4 + count]
    if kind == 0:
        for i, b in enumerate(payload):
            pos = base + address + i
            assert pos not in memory or memory[pos] == b, 'Conflicting HEX addresses'
            memory[pos] = b
    elif kind == 1:
        eof = True
    elif kind == 2:
        base = int.from_bytes(payload, 'big') << 4
    elif kind == 4:
        base = int.from_bytes(payload, 'big') << 16
    else:
        assert kind in (3, 5), 'Unsupported HEX record'
assert eof, 'Missing Intel HEX EOF'
actual_otp = {pos: b for pos, b in memory.items() if 0x7a0000 <= pos < 0x7a0800}
assert actual_otp == expected, 'HEX contains missing or unexpected OTP bytes'
assert all(0x600000 <= pos < 0x640000 or pos in expected for pos in memory), 'HEX writes outside Flash and approved OTP addresses'

report = {'pass': True, 'hardware_access': False, 'programming_performed': False,
          'builder': 'Haawking IDE 2.3.17 native CDT headless, original Debug configuration',
          'project_metadata_unchanged': True, 'elf': str(elf), 'hex': str(hexfile),
          'zone1_slot': 7, 'zone1_zsb_address': '0x007A0100',
          'linkpointer_addresses': ['0x007A0000', '0x007A0008', '0x007A0010'],
          'linkpointer_value': '0x1FFFFFC0', 'linkpointer_one_to_zero_compatible': True,
          'zone1_configuration': {'EXEONLYRAM': '0xFFFFFFFF', 'EXEONLYSECT': '0xFFFFFFFF',
                                  'GRABRAM': '0xFFFFAAFF', 'GRABSECT': '0x55555555'},
          'zone1_password_unchanged': True, 'zone1_password_factory_bits_compatible': True,
          'factory_snapshot_source': 'User-supplied OTP screenshots; target not reread by this build',
          'zone2_otp_bytes_emitted': 0, 'zone2_existing_slot': 1,
          'otp_bytes_emitted': len(actual_otp), 'optional_boot_and_lock_bytes_emitted': 0,
          'elf_and_hex_otp_bytes_match': True, 'intel_hex_checksums_valid': True}
(out / 'verification.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
print(json.dumps(report, indent=2))
keys.clear()
