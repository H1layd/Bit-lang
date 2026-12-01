#!/usr/bin/env python3
"""Record or compare examples/fixes outputs across a compiler change on macOS."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, required=True)
    parser.add_argument('--baseline', type=Path, required=True)
    parser.add_argument('--record', action='store_true')
    parser.add_argument('--report', type=Path)
    args = parser.parse_args()
    compiler = str(args.compiler.resolve())
    work = args.baseline.with_suffix('.work')
    work.mkdir(exist_ok=True)
    if args.record:
        files = subprocess.check_output(['git', 'ls-files', '-z', 'examples/*.bit', 'tests/fixes/*.bit'], cwd=ROOT).decode().split('\0')
        files = sorted(name for name in files if name and
                       (Path(name).parent == Path('examples') or Path(name).parent == Path('tests/fixes')))
        state = dict(files=files, hashes={name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest()
                                        for name in files}, results={})
    else:
        state = json.loads(args.baseline.read_text())
        for name in state['files']:
            if hashlib.sha256((ROOT / name).read_bytes()).hexdigest() != state['hashes'][name]:
                raise RuntimeError(f'fixture changed since baseline: {name}')
    changes = []
    for arch in ['arm64', 'x86_64']:
        helper = work / f'helper-{arch}'
        subprocess.run([compiler, 'build', str(ROOT / 'tests/helpers/workenv_child.bit'),
                        '--arch', arch, '-o', str(helper)], check=True, stdout=subprocess.PIPE)
        for name in state['files']:
            source = ROOT / name
            data = b'9\nabc\n2\n' if source.parent == ROOT / 'examples' else b''
            if source.with_suffix('.in').exists():
                data = source.with_suffix('.in').read_bytes()
            command = [compiler, 'run', str(source), '--arch', arch]
            if source.stem == 'workenv':
                command += ['--', os.path.relpath(helper, ROOT)]
            result = subprocess.run(command, cwd=ROOT, input=data, capture_output=True, timeout=90)
            value = dict(code=result.returncode, stdout=base64.b64encode(result.stdout).decode(),
                         stderr=base64.b64encode(result.stderr).decode())
            key = arch + ':' + name
            if args.record:
                state['results'][key] = value
            elif value != state['results'][key]:
                changes.append(key)
    if args.record:
        args.baseline.write_text(json.dumps(state, ensure_ascii=False, indent=2) + '\n')
        print(f'recorded {len(state["files"])} fixtures on two macOS architectures')
    else:
        message = (f'compared {len(state["files"])} fixtures on two macOS architectures; '
                   f'changed outputs/exit codes: {len(changes)}')
        print(message)
        for name in changes:
            print(name)
        if args.report:
            args.report.parent.mkdir(parents=True, exist_ok=True)
            args.report.write_text(message + '\n' + '\n'.join(changes) + '\n')
        if changes:
            raise SystemExit(1)


if __name__ == '__main__':
    main()
