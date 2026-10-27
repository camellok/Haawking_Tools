"""Local release-candidate snapshots only; does not publish, sign, or bundle IDE tools."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
import subprocess
import zipfile

p = argparse.ArgumentParser()
p.add_argument('--output', required=True)
a = p.parse_args()
repo = Path(__file__).resolve().parents[3]
tool = repo / 'tools/hx2000_attach_debug'
out = Path(a.output).resolve()
out.mkdir(parents=True, exist_ok=False)
results = []
for kind in ['full', 'core_only']:
    folder = out / kind / 'hx2000_attach_debug'
    folder.mkdir(parents=True)
    for name in ['scripts', 'docs']:
        shutil.copytree(tool / name, folder / name)
    shutil.copytree(tool / 'configs/templates', folder / 'configs/templates')
    (folder / 'configs/user').mkdir()
    for name in ['README.md', '.gitignore']:
        shutil.copy2(tool / 'configs/user' / name, folder / 'configs/user' / name)
        shutil.copy2(tool / name, folder / name)
    if kind == 'full':
        shutil.copytree(tool / 'demos', folder / 'demos', ignore=shutil.ignore_patterns(
            'Debug', 'Release', '.metadata', '*.log', '*.elf', '*.hex', '*.map', '*.o', '*.d'))
        # The user's local launch customization is preserved in their checkout, never exported silently.
        for launch in (folder / 'demos').rglob('*.launch'):
            relative = (tool / 'demos' / launch.relative_to(folder / 'demos')).relative_to(repo).as_posix()
            launch.write_bytes(subprocess.check_output(['git', 'show', 'HEAD:' + relative], cwd=repo))
    files = {str(file.relative_to(folder).as_posix()): hashlib.sha256(file.read_bytes()).hexdigest()
             for file in sorted(folder.rglob('*')) if file.is_file()}
    manifest = {'status': 'local_candidate_not_board_qualified', 'hardware_verified': False,
                'includes_demos': kind == 'full', 'launch_policy': 'committed baseline; local customization excluded',
                'files_sha256': files}
    (folder / 'candidate_manifest.json').write_text(json.dumps(manifest, indent=2), encoding='utf-8')
    archive = out / ('hx2000_attach_debug_candidate_20261027_' + kind + '.zip')
    with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as z:
        for file in sorted(folder.rglob('*')):
            if file.is_file():
                z.write(file, 'hx2000_attach_debug/' + file.relative_to(folder).as_posix())
    results.append({'kind': kind, 'folder': str(folder), 'archive': str(archive),
                    'sha256': hashlib.sha256(archive.read_bytes()).hexdigest(), 'files': len(files) + 1})
(out / 'result.json').write_text(json.dumps({'hardware_verified': False, 'published': False, 'packages': results}, indent=2), encoding='utf-8')
print(json.dumps(results, indent=2))
