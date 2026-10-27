"""Preservation and release-content checks; reads no hardware."""
from pathlib import Path
import hashlib
import json
import subprocess
import xml.etree.ElementTree as ET
import zipfile

repo = Path(__file__).resolve().parents[3]
tool = repo / 'tools/hx2000_attach_debug'
art = repo / '_dev/hx2000_attach_debug/artifacts/step_4'
sha = lambda file: hashlib.sha256(Path(file).read_bytes()).hexdigest()
allowed = {str(tool / 'demos' / project / file).lower() for project in ['hx2800137_attach_demo', 'hx280025_attach_demo'] for file in ['.project', 'src/main.c']}
allowed |= {str(tool / 'demos' / file).lower() for file in ['README.md', 'common/app/README.md']}
removed = {str(tool / 'demos/hx280025_attach_demo/src' / file).lower() for file in ['fault_test.c', 'fault_test.h', 'trap_capture.S']}
preserved = 0
for record in json.loads((art / 'pre_state/files.json').read_text(encoding='utf-8-sig')):
    path = Path(record['File'])
    if str(path).lower() in allowed | removed:
        continue
    if sha(path) != record['Sha256'].lower():
        raise RuntimeError('Unexpected source change: ' + str(path))
    preserved += 1
for project in ['hx2800137_attach_demo', 'hx280025_attach_demo']:
    root = ET.parse(tool / 'demos' / project / '.project').getroot()
    links = root.findall('./linkedResources/link')
    assert len(links) == 1 and links[0].findtext('name') == 'demo_app'
    assert links[0].findtext('locationURI') == 'PARENT-1-PROJECT_LOC/common/app'
for file in removed:
    assert not Path(file).exists()
packages = json.loads((art / 'release_candidate_final/result.json').read_text())
package_checks = []
for pack in packages['packages']:
    root = Path(pack['folder'])
    assert not (root / '_dev').exists() and not (root / 'captures').exists()
    assert (root / 'demos').exists() == (pack['kind'] == 'full')
    assert sorted(f.name for f in (root / 'configs/user').iterdir()) == ['.gitignore', 'README.md']
    for file in (tool / 'scripts').rglob('*'):
        if file.is_file():
            assert sha(file) == sha(root / 'scripts' / file.relative_to(tool / 'scripts'))
    if pack['kind'] == 'full':
        for launch in (root / 'demos').rglob('*.launch'):
            rel = (tool / 'demos' / launch.relative_to(root / 'demos')).relative_to(repo).as_posix()
            assert launch.read_bytes() == subprocess.check_output(['git', 'show', 'HEAD:' + rel], cwd=repo)
    with zipfile.ZipFile(pack['archive']) as z:
        assert z.testzip() is None
        for name in z.namelist():
            assert not any(part in ['_dev', '.metadata', 'Debug', 'Release', 'captures'] for part in Path(name).parts)
            assert Path(name).suffix.lower() not in ['.exe', '.dll', '.elf', '.map', '.hex', '.o', '.log']
    assert sha(pack['archive']) == pack['sha256']
    package_checks.append({'kind': pack['kind'], 'files': pack['files'], 'pass': True})
tested = art / 'release candidate/core_only/hx2000_attach_debug'
for file in (tool / 'scripts').rglob('*'):
    if file.is_file() and file.suffix in ['.ps1', '.psm1']:
        assert sha(file) == sha(tested / 'scripts' / file.relative_to(tool / 'scripts'))
report = {'pass': True, 'hardware_access': False, 'unchanged_original_files': preserved,
          'original_vendor_settings_preserved': True, 'user_launch_preserved': True,
          'shared_source_links': True, 'personal_launch_not_exported': True,
          'final_scripts_equal_portable_tested_copy': True, 'packages': package_checks}
(art / 'preservation_and_package_result.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
print(json.dumps(report, indent=2))
