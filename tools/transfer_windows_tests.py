#!/usr/bin/env python3
"""Upload a Windows test batch as one xz archive (remote Python >= 3.12)."""
import argparse
from pathlib import Path
import re
import subprocess
import tarfile
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--download', action='store_true')
    parser.add_argument('folder', type=Path)
    parser.add_argument('host')
    args = parser.parse_args()
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', args.host):
        parser.error('use an SSH hostname or config alias')
    if args.download:
        command = "python -c \"import pathlib,zipfile; z=zipfile.ZipFile('bit-win-tests/results.zip','w',zipfile.ZIP_DEFLATED); [z.write(p,p.name) for p in pathlib.Path('bit-win-tests').iterdir() if p.suffix in ('.got','.code')]; z.close()\""
        subprocess.run(['ssh', args.host, command], check=True, timeout=120)
        archive=args.folder/'results.zip'
        subprocess.run(['scp','-q',f'{args.host}:bit-win-tests/results.zip',str(archive)],check=True,timeout=300)
        destination=args.folder/'got';destination.mkdir(exist_ok=True)
        with zipfile.ZipFile(archive) as source:
            for name in source.namelist():
                if Path(name).name!=name or Path(name).suffix not in ('.got','.code'):
                    raise RuntimeError('invalid test result archive member: '+name)
                (destination/name).write_bytes(source.read(name))
        print('Windows results downloaded as one archive',flush=True)
        return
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
