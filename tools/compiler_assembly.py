#!/usr/bin/env python3
"""Generate a fresh compiler listing for diagnostics; never store it in Git."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def emit(compiler, osname, arch, destination):
    destination = Path(destination).resolve()
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(dir=destination.parent, prefix=destination.name + '.', delete=False) as stream:
            temporary = Path(stream.name)
            result = subprocess.run(
                [str(Path(compiler).resolve()), 'asm', 'bitc.bit', '--os', osname, '--arch', arch],
                cwd=ROOT, env=dict(os.environ, BIT_NO_UPDATE_CHECK='1'), stdout=stream,
                stderr=subprocess.PIPE, timeout=120)
        if result.returncode:
            with temporary.open('rb') as stream:
                diagnostic = stream.read(4096)
            raise RuntimeError((diagnostic + result.stderr).decode('utf-8', errors='replace'))
        temporary.replace(destination)
        return destination
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--os', choices=['linux', 'macos', 'windows'], required=True)
    parser.add_argument('--arch', choices=['arm64', 'x86_64'], default='x86_64')
    parser.add_argument('-o', type=Path, required=True)
    args = parser.parse_args()
    emit(args.compiler, args.os, args.arch, args.o)


if __name__ == '__main__':
    main()
