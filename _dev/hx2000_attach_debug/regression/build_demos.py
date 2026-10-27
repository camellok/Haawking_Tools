"""Development-only isolated CDT build of the shipped projects; no device access."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import shutil
import subprocess

p = argparse.ArgumentParser()
p.add_argument('--ide-root', required=True)
p.add_argument('--output', required=True)
a = p.parse_args()
ide = Path(a.ide_root).resolve()
out = Path(a.output).resolve()
out.mkdir(parents=True, exist_ok=False)
repo = Path(__file__).resolve().parents[3]
tool = repo / 'tools/hx2000_attach_debug'
projects = ['hx2800137_attach_demo', 'hx280025_attach_demo']
shutil.copytree(tool / 'demos', out / 'demos', ignore=shutil.ignore_patterns('Debug', 'Release', '.metadata'))
config = out / 'eclipse_config'
config.mkdir()
shutil.copy2(ide / 'configuration/config.ini', config / 'config.ini')
shutil.copytree(ide / 'configuration/org.eclipse.equinox.simpleconfigurator', config / 'org.eclipse.equinox.simpleconfigurator')
env = os.environ.copy()
env['PATH'] = os.pathsep.join([str(ide / 'haawking-tools/compiler/Haawking-RISCV-LLVM/bin'),
                             str(ide / 'haawking-tools/compiler/bin'), env.get('PATH', '')])
launcher = next((ide / 'plugins').glob('org.eclipse.equinox.launcher_*.jar'))
base = [str(ide / 'jre/bin/java.exe'), '-jar', str(launcher), '-nosplash', '-consoleLog',
        '-install', str(ide), '-configuration', str(config), '-data', str(out / 'workspace'),
        '-application', 'org.eclipse.cdt.managedbuilder.core.headlessbuild', '-no-indexer']
for project in projects:
    base += ['-import', str(out / 'demos' / project)]
results = []
for mode in [1, 0]:
    cmd = base + ['-D', 'DEMO_MODE=' + str(mode), '-cleanBuild', 'all']
    log = out / ('mode_' + str(mode) + '_build.log')
    print('Building both vendor projects, DEMO_MODE=' + str(mode), flush=True)
    with log.open('w', encoding='utf-8') as stream:
        stream.write(subprocess.list2cmdline(cmd) + '\n')
        stream.flush()
        proc = subprocess.run(cmd, env=env, cwd=out, stdout=stream, stderr=subprocess.STDOUT, timeout=180)
    text = log.read_text(encoding='utf-8', errors='replace')
    mode_dir = out / ('mode_' + str(mode))
    mode_dir.mkdir()
    for project in projects:
        build = out / 'demos' / project / 'Debug'
        elf = build / (project + '.elf')
        if proc.returncode or not elf.exists() or 'DEMO_MODE=' + str(mode) not in (build / 'demo_app/subdir.mk').read_text():
            raise RuntimeError('Build failed or mode flag absent; inspect ' + str(log))
        target = mode_dir / project
        target.mkdir()
        for file in build.iterdir():
            if file.is_file() and file.suffix in ['.elf', '.map', '.hex', '.bin']:
                shutil.copy2(file, target / file.name)
        shutil.copy2(build / 'demo_app/demo_app.o', target / 'demo_app.o')
        results.append({'project': project, 'mode': mode, 'elf': str(target / elf.name),
                        'sha256': hashlib.sha256(elf.read_bytes()).hexdigest(), 'headless_exit': proc.returncode})
report = {'pass': True, 'hardware_access': False, 'builder': 'unmodified vendor .cproject, CDT linked resource',
          'ide_root': str(ide), 'builds': results,
          'common_source_sha256': hashlib.sha256((tool / 'demos/common/app/demo_app.c').read_bytes()).hexdigest()}
(out / 'result.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
print(json.dumps(report, indent=2))
