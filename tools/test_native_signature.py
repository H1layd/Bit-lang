#!/usr/bin/env python3
"""Check native Mach-O ad-hoc signatures against hashlib, without codesign."""
import argparse
import hashlib
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def inspect(path):
    data = path.read_bytes()
    assert data[:4] == b'\xcf\xfa\xed\xfe'
    at = 32
    signature = None
    for _ in range(struct.unpack_from('<I', data, 16)[0]):
        kind, size = struct.unpack_from('<II', data, at)
        assert size >= 8 and size % 8 == 0
        if kind == 29:
            signature = struct.unpack_from('<II', data, at + 8)
        at += size
    assert at == 32 + struct.unpack_from('<I', data, 20)[0]
    assert signature
    start, length = signature
    assert start + length == len(data)
    magic, size, count, slot, offset = struct.unpack_from('>IIIII', data, start)
    assert (magic, size, count, slot) == (0xfade0cc0, length, 1, 0)
    cd = start + offset
    magic, size, version, flags, hashes, identifier, special, slots, limit = struct.unpack_from('>9I', data, cd)
    assert magic == 0xfade0c02 and version == 0x20400 and flags & 2
    assert cd + size == len(data) and limit == start and special == 0
    assert data[cd + 36:cd + 40] == bytes([32, 2, 0, 12])
    assert slots == (start + 4095) // 4096
    assert data[cd + identifier:data.index(0, cd + identifier)] == b'bit'
    for i in range(slots):
        expected = hashlib.sha256(data[i * 4096:min((i + 1) * 4096, start)]).digest()
        assert data[cd + hashes + i * 32:cd + hashes + (i + 1) * 32] == expected, i
    return slots


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit signature ') as name:
        folder = Path(name)
        source = folder / 'main.bit'
        source.write_text('host { print("native signature"); }\n')
        for arch in ['arm64', 'x86_64']:
            output = folder / arch
            result = subprocess.run([compiler, 'build', source, '--os', 'macos', '--arch', arch, '-o', output], capture_output=True, timeout=90)
            assert result.returncode == 0, (result.stdout, result.stderr)
            print(f'{arch}: {inspect(output)} SHA-256 code pages match hashlib')
            corrupted = bytearray(output.read_bytes())
            corrupted[0x4000] ^= 1
            output.write_bytes(corrupted)
            try:
                inspect(output)
            except AssertionError:
                pass
            else:
                raise AssertionError('modified executable passed signature verification')


if __name__ == '__main__':
    main()
