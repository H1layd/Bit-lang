#!/usr/bin/env python3
"""Check NIST AES-256-CTR, partial blocks, counter carry and random OpenSSL oracles."""
import argparse
import os
import platform
from pathlib import Path
import random
import shutil
import subprocess
import tempfile

from host_arch import can_run_arch

ROOT = Path(__file__).resolve().parent.parent
KEY = '603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4'
IV = 'f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff'


def choose_oracle(requested=None):
    candidates = [requested] if requested else [shutil.which('openssl'),
        '/opt/homebrew/opt/openssl@3/bin/openssl', '/usr/local/opt/openssl@3/bin/openssl']
    fallback = None
    for executable in candidates:
        if not executable:
            continue
        executable = shutil.which(executable) or executable
        if not Path(executable).is_file():
            continue
        result = subprocess.run([executable, 'version'], capture_output=True, encoding='utf-8', timeout=10)
        if result.returncode:
            continue
        version = result.stdout.strip()
        if version.startswith('OpenSSL '):
            return str(executable), version
        if version.startswith('LibreSSL '):
            fallback = (str(executable), version)
    if fallback:
        return fallback
    raise RuntimeError('No OpenSSL-compatible test oracle; pass --openssl /path/to/openssl')


def openssl(raw, key=KEY, iv=IV, executable='openssl'):
    return subprocess.run([executable, 'enc', '-aes-256-ctr', '-K', key, '-iv', iv],
                          input=raw, capture_output=True, check=True).stdout


def vectors(executable='openssl'):
    carry = bytes(40)
    expected = [f'carry|{carry.hex()}|{openssl(carry, iv="ff" * 16, executable=executable).hex()}']
    for n in range(71):
        raw = bytes((i * 37 + n * 5) % 256 for i in range(n))
        expected.append(f'{n}|{raw.hex()}|{openssl(raw, executable=executable).hex()}')
    expected.append('aes256_ctr passed')
    rng = random.Random(0xB17A35)
    rows, results = [], []
    lengths = [0, 1, 15, 16, 17, 31, 32, 33, 255, 256, 257, 4097] + [rng.randrange(1025) for _ in range(20)]
    for n in lengths:
        key, iv, raw = rng.randbytes(32), rng.randbytes(16), rng.randbytes(n)
        rows.append(f'{key.hex()}|{iv.hex()}|{raw.hex()}')
        results.append(openssl(raw, key.hex(), iv.hex(), executable).hex())
    return expected, rows, results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--openssl', help='test oracle only; auto-prefers upstream OpenSSL when installed')
    args = parser.parse_args()
    oracle, version = choose_oracle(args.openssl)
    print("AES oracle: " + version, flush=True)
    expected, rows, results = vectors(oracle)
    architectures = ['arm64', 'x86_64'] if platform.system() == 'Darwin' else ['x86_64']
    with tempfile.TemporaryDirectory(prefix='bit aes oracle ') as name:
        folder = Path(name)
        cases = folder / 'cases.txt'
        cases.write_text('\n'.join(rows) + '\n')
        for arch in architectures:
            native = can_run_arch(arch)
            binary = folder / ('aes.exe' if os.name == 'nt' else 'aes')
            for source, arguments, want in [
                ('tests/fixes/aes256_ctr.bit', ['--oracle'], expected),
                ('tests/system/aes_cases.bit', [str(cases)], results),
            ]:
                subprocess.run([str(args.compiler.resolve()), 'build', str(ROOT / source),
                                '--arch', arch, '-o', str(binary)], check=True)
                if not native:
                    continue
                result = subprocess.run([str(binary)] + arguments, capture_output=True,
                                        encoding='utf-8', timeout=120)
                assert result.returncode == 0 and result.stdout.splitlines() == want, (
                    arch, source, result.returncode, result.stdout[-1500:], result.stderr)
            if native:
                print(f'{arch}: NIST, 0..70 bytes, 128-bit carry, 32 random cases and 65537-byte roundtrip passed')
            else:
                print(f'{arch}: cross-built AES fixtures; not executable on this runner')


if __name__ == '__main__':
    main()
