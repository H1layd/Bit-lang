#!/usr/bin/env python3
"""Verify map aliases, owned keys/values, returns, recover and thread transfer."""
import argparse
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--cross', action='store_true')
    parser.add_argument('--windows-host')
    args = parser.parse_args()
    common = ['--compiler', str(args.compiler.resolve())]
    if args.cross:
        common.append('--cross')
    if args.windows_host:
        common += ['--windows-host', args.windows_host]
    for fixture, roots in {
        'map_string_lifetime': [],
        'map_string_thread_lifetime': ['shared_map', 'empty_map'],
        'map_receiver_lifetime': ['receiver', 'vacant'],
    }.items():
        command = [sys.executable, str(ROOT / 'tools/test_string_refs.py'), *common,
                   '--only-unwind', '--check-arrays', '--lifetime-source',
                   str(ROOT / f'tests/rt/{fixture}.bit')]
        for name in roots:
            command += ['--drop-global-array', name]
        print(f'Map ownership: {fixture}', flush=True)
        subprocess.run(command, cwd=ROOT, check=True)
    print('Map ownership: all lifetime checks passed', flush=True)


if __name__ == '__main__':
    main()
