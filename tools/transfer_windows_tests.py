#!/usr/bin/env python3
"""Upload a Windows test batch as one xz archive (remote Python >= 3.12)."""
import argparse
from pathlib import Path
import re
import subprocess
import tarfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    parser.add_argument('host')
    args = parser.parse_args()
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', args.host):
        parser.error('use an SSH hostname or config alias')
    files = sorted([*args.folder.glob('*.exe'), *args.folder.glob('*.in'), args.folder / 'all.bat'])
    archive = args.folder / 'payload.tar.xz'
    with tarfile.open(archive, 'w:xz') as output:
        for path in files:
            output.add(path, arcname=path.name, recursive=False)
    print(f'Windows upload: {sum(p.stat().st_size for p in files)} -> {archive.stat().st_size} bytes', flush=True)
    subprocess.run(['scp', '-q', archive, f'{args.host}:bit-win-tests/payload.tar.xz'], check=True, timeout=300)
    command = 'python -c "import tarfile; tarfile.open(\'bit-win-tests/payload.tar.xz\').extractall(\'bit-win-tests\', filter=\'data\')"'
    subprocess.run(['ssh', args.host, command], check=True, timeout=120)


if __name__ == '__main__':
    main()
