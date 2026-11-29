#!/usr/bin/env python3
"""Prove container and string ownership across scopes, aliases and module calls."""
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
    fixtures = {
        'mas_num_lifetime': [],
        'mas_string_lifetime': [],
        'mas_inferred_lifetime': [],
        'mas_other_lifetime': [],
        'mas_file_lifetime': [],
        'mas_walk_lifetime': [],
        'mas_modules_lifetime': [],
        'mas_global_lifetime': ['shared_values', 'initial', 'global_alias', 'inferred_alias', 'returned'],
        'mas_receiver_lifetime': ['shared', 'empty'],
        'mas_string_thread_lifetime': ['shared', 'empty'],
    }
    for fixture, globals_ in fixtures.items():
        command = [sys.executable, str(ROOT / 'tools/test_string_refs.py'), *common,
                   '--only-unwind', '--check-arrays', '--lifetime-source',
                   str(ROOT / f'tests/rt/{fixture}.bit')]
        for name in globals_:
            command += ['--drop-global-array', name]
        print(f'Ownership: {fixture}', flush=True)
        subprocess.run(command, cwd=ROOT, check=True)
    subprocess.run([sys.executable, str(ROOT / 'tools/test_mas_nibble_lifetime.py'), *common],
                   cwd=ROOT, check=True)
    print('Array ownership: all lifetime checks passed', flush=True)


if __name__ == '__main__':
    main()
