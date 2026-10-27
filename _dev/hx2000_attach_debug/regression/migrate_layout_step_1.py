"""One-time, guarded step-1 migration. Keeps user data and reversible backups."""
from pathlib import Path
import hashlib
import json
import shutil

repo = Path(__file__).resolve().parents[3]
tool = repo / 'tools/hx2000_attach_debug'
dev = repo / '_dev/hx2000_attach_debug'
old = tool / 'hx28002x_attach_debug_base'
new = tool / 'demos/hx280025_attach_demo'
base137 = tool / 'demos/hx2800137_attach_demo'
backup = dev / 'artifacts/step_1/before_refactor'
legacy = dev / 'legacy/pre_refactor'
user_data = tool / 'captures/legacy_hx280025_20261027'

def safe(path):
    resolved = path.resolve()
    if not resolved.is_relative_to(repo) or resolved == repo:
        raise RuntimeError('Path outside intended repository: ' + str(path))
    return resolved

def move(source, dest):
    safe(source); safe(dest)
    if not source.exists():
        return
    if dest.exists():
        raise RuntimeError('Refusing to overwrite: ' + str(dest))
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(source), str(dest))
    moves.append({'from': str(source.relative_to(repo)), 'to': str(dest.relative_to(repo))})

def inventory(path):
    return {str(p.relative_to(path)).replace('\\', '/'): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in path.rglob('*') if p.is_file()}

for path in [old, new, base137, backup, legacy, user_data]:
    safe(path)
if not old.is_dir() or not base137.is_dir() or new.exists() or backup.exists() or legacy.exists() or user_data.exists():
    raise RuntimeError('Unexpected starting state; inspect before attempting migration.')
backup.mkdir(parents=True)
baseline25 = inventory(old)
baseline137 = inventory(base137)
shutil.copytree(old, backup / 'hx280025_project')
shutil.copytree(base137, backup / 'hx2800137_project')
for name in ['scripts', 'docs']:
    shutil.copytree(tool / name, backup / name)
shutil.copy2(tool / 'README.md', backup / 'README.md')
root_files = {}
for path in tool.iterdir():
    if path.is_file() and path.suffix.lower() in ['.log', '.stackdump']:
        root_files[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
        dest = backup / 'root_logs' / path.name
        dest.parent.mkdir(exist_ok=True)
        shutil.copy2(path, dest)
(backup / 'inventory.json').write_text(json.dumps({'hx280025': baseline25, 'hx2800137': baseline137,
    'root_logs': root_files}, indent=2, ensure_ascii=False), encoding='utf-8')
if inventory(backup / 'hx280025_project') != baseline25 or inventory(backup / 'hx2800137_project') != baseline137:
    raise RuntimeError('Backup verification failed; no original moved.')
moves = []
move(old, new)
old_name = b'hx28002x_attach_debug_base'
new_name = b'hx280025_attach_demo'
renamed_files = []
for relative in ['.project', '.cproject', '.desc', 'hx28002x_attach_debug_base.launch']:
    path = new / relative
    if not path.exists():
        continue
    original = path.read_bytes()
    updated = original.replace(old_name, new_name)
    if updated != original:
        path.write_bytes(updated)
        renamed_files.append(relative)
launch_old = new / 'hx28002x_attach_debug_base.launch'
launch_new = new / 'hx280025_attach_demo.launch'
move(launch_old, launch_new)
if launch_new.read_bytes().replace(new_name, old_name) != (backup / 'hx280025_project/hx28002x_attach_debug_base.launch').read_bytes():
    raise RuntimeError('User launch settings changed beyond project-name substitution.')
for name in ['Debug', 'Release', 'offline_build']:
    move(new / name, dev / 'artifacts/step_1/legacy_builds' / name)
move(new / 'captures', user_data / 'captures')
for name in root_files:
    move(tool / name, user_data / 'root_logs' / name)
move(new / 'validation', legacy / 'validation')
move(new / 'README.md', legacy / 'hx280025_project_README.md')
move(tool / 'README.md', legacy / 'tool_README.md')
for folder in ['docs', 'scripts']:
    for path in list((tool / folder).iterdir()):
        move(path, legacy / folder / path.name)
if inventory(base137) != baseline137:
    raise RuntimeError('User HX2800137 blank project changed.')
# Original source/driver/linker bytes are retained; only IDE project identifiers change.
for path in (new / 'haawking-drivers').rglob('*'):
    if path.is_file():
        relative = str(path.relative_to(new)).replace('\\', '/')
        if hashlib.sha256(path.read_bytes()).hexdigest() != baseline25[relative]:
            raise RuntimeError('Vendor file changed: ' + relative)
report = {'backups_verified': True, 'hx2800137_unchanged': True, 'vendor_files_unchanged': True,
    'launch_customizations_preserved': True, 'renamed_project_files': renamed_files, 'moves': moves,
    'backup': str(backup.relative_to(repo)), 'user_data': str(user_data.relative_to(repo)),
    'hardware_access': False}
(dev / 'artifacts/step_1/migration_result.json').write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding='utf-8')
print(json.dumps(report, indent=2, ensure_ascii=False))
