#!/usr/bin/env python3
"""Compile Windows windows, check target guards, then test in a logged-in desktop."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / 'tests/windows/ui'


def run(command, **kwargs):
    return subprocess.run([str(x) for x in command], check=True, timeout=60, **kwargs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--text-input', action='store_true')
    parser.add_argument('--host', help='Windows SSH alias; needs an active logged-in desktop and Python')
    parser.add_argument('--artifacts', type=Path, default=ROOT / 'build/window-artifacts')
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit-window-test-') as name:
        work = Path(name)
        for flags in [['--os', 'macos', '--arch', 'arm64'], ['--os', 'macos', '--arch', 'x86_64'], ['--os', 'linux']]:
            for source in ['host { window w = ui_window("guard", 1, 1); }',
                           'window w; host { WindowFrame frame = w >> poll; }']:
                fixture = work / 'guard.bit'
                fixture.write_text(source, encoding='utf-8')
                result = subprocess.run([str(compiler), 'asm', str(fixture), *flags], capture_output=True, text=True, timeout=60)
                assert result.returncode == 1 and 'only on Windows' in result.stderr + result.stdout, result
        print('macOS arm64/x86-64 and Linux: window construction and methods rejected', flush=True)
        run([compiler, 'build', FIXTURES / ('window_text_probe.bit' if args.text_input else 'window_probe.bit'), '--os', 'windows', '-o', work / 'probe.exe'])
        if not args.host:
            print('Windows probe built; live desktop test requires --host', flush=True)
            return
        opts = ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10']
        remote = 'bit-window-tests-' + uuid.uuid4().hex[:12]
        task = 'BitWindow-' + remote.rsplit('-', 1)[1]
        run(['ssh', *opts, args.host, f'mkdir {remote}'])
        try:
            run(['scp', '-q', *opts, work / 'probe.exe', FIXTURES / 'interactive.py', FIXTURES / 'start.ps1', f'{args.host}:{remote}/'])
            if args.text_input:
                marker=work/'text.flag';marker.write_text('text');run(['scp','-q',*opts,marker,f'{args.host}:{remote}/'])
            run(['ssh', *opts, args.host, f'powershell -NoProfile -ExecutionPolicy Bypass -File {remote}\\start.ps1 -TaskName {task}'])
            deadline = time.monotonic() + 180
            while time.monotonic() < deadline:
                result = run(['ssh', *opts, args.host, f"python -c \"from pathlib import Path; p=Path.home()/'{remote}'; print('OK' if (p/'probe-result.json').exists() else 'FAIL' if (p/'probe-error.txt').exists() else 'WAIT')\""], capture_output=True, text=True)
                if result.stdout.strip() != 'WAIT':
                    break
                time.sleep(1)
            else:
                raise TimeoutError('interactive desktop test did not finish')
            args.artifacts.mkdir(parents=True, exist_ok=True)
            run(['scp', '-q', *opts, f'{args.host}:{remote}/*.json', f'{args.host}:{remote}/*.png', f'{args.host}:{remote}/*.log', args.artifacts])
            if result.stdout.strip() != 'OK':
                run(['scp', '-q', *opts, f'{args.host}:{remote}/probe-error.txt', args.artifacts])
                raise AssertionError((args.artifacts / 'probe-error.txt').read_text())
            data = json.loads((args.artifacts / 'probe-result.json').read_text())
            assert data['cycles'] == 100 and data['owner_checks'] == 3
            print(json.dumps(data, indent=2), flush=True)
        finally:
            run(['ssh', *opts, args.host, f'powershell -NoProfile -Command "Stop-ScheduledTask -TaskName {task} -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName {task} -Confirm:$false -ErrorAction SilentlyContinue; Remove-Item -Recurse -Force {remote}"'])


if __name__ == '__main__':
    main()
