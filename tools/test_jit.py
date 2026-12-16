#!/usr/bin/env python3
"""Exercise executable JIT buffers, native argument registers and compile-time limits."""
import argparse
import os
import platform
from pathlib import Path
import subprocess
import tempfile

from host_arch import can_run_arch

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    args = parser.parse_args()
    compiler = str(args.compiler.resolve())
    targets = [('arm64', 'arm64'), ('x86_64', 'x86_64')] if platform.system() == 'Darwin' else [
        ('x86_64', 'windows' if os.name == 'nt' else 'x86_64')]
    with tempfile.TemporaryDirectory(prefix='bit JIT ') as name:
        folder = Path(name)
        for arch, kind in targets:
            native = can_run_arch(arch)
            binary = folder / ('jit.exe' if os.name == 'nt' else 'jit')
            for source, expected, arguments in [
                ('tests/fixes/jit_buffers.bit', 'JIT buffer checks passed', []),
                ('tests/system/jit_native.bit', 'JIT native ABI passed', [kind]),
            ]:
                subprocess.run([compiler, 'build', str(ROOT / source), '--arch', arch, '-o', str(binary)], check=True)
                if not native:
                    continue
                result = subprocess.run([str(binary)] + arguments, capture_output=True, encoding='utf-8', timeout=30)
                assert result.returncode == 0 and result.stdout.strip() == expected, (
                    arch, source, result.returncode, result.stdout, result.stderr)
            if native:
                print(f'{arch}: RW/RX lifecycle, native calls and recover checks passed')
            else:
                print(f'{arch}: cross-built JIT fixtures; not executable on this runner')
        for suffix, expression, expected in [
            ('count', 'b >> call(1,2,3,4,5,6,7)', 'at most six'),
            ('type', 'b >> call(1.5)', 'must be num'),
        ]:
            source = folder / (suffix + '.bit')
            source.write_text('host { bytes b=mem >> jit(8);num n=' + expression + '; }\n')
            result = subprocess.run([compiler, 'build', str(source), '-o', str(folder / suffix)],
                                    capture_output=True, encoding='utf-8', timeout=30)
            assert result.returncode != 0 and expected in result.stdout + result.stderr, result
        print('JIT argument count and types rejected at compile time')


if __name__ == '__main__':
    main()
