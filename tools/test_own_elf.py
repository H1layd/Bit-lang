#!/usr/bin/env python3
"""Validate the ELF writer; optionally execute its hello output on native Linux x86-64."""
import argparse
import os
import platform
from pathlib import Path
import struct
import subprocess
import tempfile

from test_own_assemble import read_elf, cstring

ROOT = Path(__file__).resolve().parent.parent


def symbols(sections, name, strings):
    result = []
    data = sections[name]['data']
    for pos in range(0, len(data), 24):
        offset, info, other, shndx, value, size = struct.unpack_from('<IBBHQQ', data, pos)
        result.append((cstring(sections[strings]['data'], offset), value, shndx))
    return result


def inspect(path):
    raw = path.read_bytes()
    assert struct.unpack_from('<HHI', raw, 16) == (2, 62, 1)
    entry, phoff = struct.unpack_from('<QQ', raw, 24)
    phsize, phcount = struct.unpack_from('<HH', raw, 54)
    segments = [struct.unpack_from('<IIQQQQQQ', raw, phoff + i * phsize) for i in range(phcount)]
    loads = [p for p in segments if p[0] == 1]
    assert len(loads) == 2 and loads[0][3] == 0x400000
    assert [p[1] for p in loads] == [5, 6]
    for p in loads:
        assert p[2] % p[7] == p[3] % p[7] and p[5] <= p[6]
        assert p[2] + p[5] <= len(raw)
    interp = next(p for p in segments if p[0] == 3)
    assert raw[interp[2]:interp[2] + interp[5]] == b'/lib64/ld-linux-x86-64.so.2\0'
    stack = next(p for p in segments if p[0] == 0x6474e551)
    assert stack[1] == 6
    sections, _ = read_elf(path)
    dyn = sections['.dynamic']['data']
    tags = {}
    for pos in range(0, len(dyn), 16):
        tag, value = struct.unpack_from('<QQ', dyn, pos)
        tags.setdefault(tag, []).append(value)
    strings = sections['.dynstr']['data']
    assert {cstring(strings, pos) for pos in tags[1]} == {'libc.so.6', 'libdl.so.2', 'libpthread.so.0'}
    assert tags[30][0] & 8 and tags[0x6ffffffb][0] & 1
    assert tags[11] == [24] and tags[9] == [24] and tags[0] == [0]
    for tag, name in [(4, '.hash'), (5, '.dynstr'), (6, '.dynsym'), (7, '.rela.dyn')]:
        assert tags[tag] == [sections[name]['addr']]
    assert tags[8] == [sections['.rela.dyn']['size']]
    assert tags[10] == [len(strings)]
    dynamic_symbols = symbols(sections, '.dynsym', '.dynstr')
    assert tags[0x6ffffff0] == [sections['.gnu.version']['addr']]
    assert tags[0x6ffffffe] == [sections['.gnu.version_r']['addr']]
    assert tags[0x6fffffff] == [1]
    verneed = sections['.gnu.version_r']['data']
    version, count, filename, aux, following = struct.unpack_from('<HHIII', verneed)
    assert version == 1 and cstring(strings, filename) == 'libc.so.6' and following == 0
    required = {}
    for i in range(count):
        _, flags, index, name, following = struct.unpack_from('<IHHII', verneed, aux)
        assert flags == 0 and index >= 2 and index not in required
        required[index] = cstring(strings, name)
        assert bool(following) == (i + 1 < count)
        aux += following
    versions = struct.unpack('<' + 'H' * len(dynamic_symbols), sections['.gnu.version']['data'])
    assert versions[0] == 0
    expected = {'__libc_start_main': 'GLIBC_2.34', 'memcpy': 'GLIBC_2.14', 'realpath': 'GLIBC_2.3'}
    for i, (name, _, _) in enumerate(dynamic_symbols[1:], 1):
        if name in expected:
            assert required[versions[i]] == expected[name], (name, versions[i])
        else:
            assert versions[i] == 1, (name, versions[i])
    relocations = sections['.rela.dyn']['data']
    slots = {}
    for pos in range(0, len(relocations), 24):
        address, info, addend = struct.unpack_from('<QQq', relocations, pos)
        assert info & 0xffffffff == 6 and addend == 0  # GLOB_DAT, never COPY
        sym = dynamic_symbols[info >> 32]
        assert sym[0] and sym[1] == 0 and sym[2] == 0
        assert sections['.got']['addr'] <= address < sections['.got']['addr'] + sections['.got']['size']
        assert address not in slots.values()
        slots[sym[0]] = address
    assert len(slots) == len(dynamic_symbols) - 1
    # Check that every dynamic symbol is reachable through the mandatory SysV hash.
    hashed = sections['.hash']['data']
    buckets, chains = struct.unpack_from('<II', hashed)
    assert chains == len(dynamic_symbols)
    table = struct.unpack_from('<' + 'I' * (buckets + chains), hashed, 8)
    for index, (name, _, _) in enumerate(dynamic_symbols[1:], 1):
        h = 0
        for byte in name.encode():
            h = ((h << 4) + byte) & 0xffffffff
            high = h & 0xf0000000
            h = (h ^ (high >> 24)) & ~high
        cursor = table[h % buckets]
        seen = set()
        while cursor and cursor != index:
            assert cursor not in seen and cursor < chains
            seen.add(cursor)
            cursor = table[buckets + cursor]
        assert cursor == index
    st = {name: value for name, value, shndx in symbols(sections, '.symtab', '.strtab') if shndx}
    assert entry == st['_start'] and sections['.text']['addr'] <= st['main'] < sections['.text']['addr'] + sections['.text']['size']
    start = entry - sections['.text']['addr']
    code = sections['.text']['data'][start:start + 35]
    assert code[:20].hex() == '31ed4989d15e4889e24883e4f050544531c031c9'
    assert code[20:23] == bytes.fromhex('488d3d') and code[27:29] == bytes.fromhex('ff15')
    assert code[33:] == bytes.fromhex('0f0b')
    assert entry + 27 + struct.unpack_from('<i', code, 23)[0] == st['main']
    assert entry + 33 + struct.unpack_from('<i', code, 29)[0] == slots['__libc_start_main']
    plt = sections['.plt']['data']
    assert len(plt) == len(slots) * 6
    for i in range(len(slots)):
        assert plt[i * 6:i * 6 + 2] == b'\xff\x25'
        target = sections['.plt']['addr'] + i * 6 + 6 + struct.unpack_from('<i', plt, i * 6 + 2)[0]
        assert target in slots.values()
    if 'local_target' in st:
        got = sections['.got']['data']
        assert st['local_target'] in struct.unpack('<' + 'Q' * (len(got) // 8), got)
    return len(slots)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--output', type=Path)
    parser.add_argument("--execute", action="store_true", help="also run hello on native Linux x86-64")
    args = parser.parse_args()
    if args.execute and (platform.system() != "Linux" or platform.machine() not in ("x86_64", "amd64")):
        parser.error("--execute requires native Linux x86-64")
    compiler = str(args.compiler.resolve())
    with tempfile.TemporaryDirectory(prefix='bit-own-elf-') as name:
        folder = Path(name)
        probe = folder / 'writer'
        result = subprocess.run([compiler, 'build', str(ROOT / 'tools/own_elf_probe.bit'), '-o', str(probe)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stdout + result.stderr)
        source = folder / 'hello.s'
        result = subprocess.run([compiler, 'asm', str(ROOT / 'examples/hello.bit'), '--os', 'linux'], capture_output=True, check=True)
        source.write_bytes(result.stdout)
        traps = folder / 'traps'
        traps.mkdir()
        marker = folder / 'external-tool-called'
        for tool in ['as', 'ld']:
            file = traps / tool
            file.write_text('#!/bin/sh\nprintf called > "$BIT_OWN_TOOL_MARKER"\nexit 99\n')
            file.chmod(0o755)
        env = dict(os.environ, PATH=str(traps), BIT_OWN_TOOL_MARKER=str(marker))
        target = args.output.resolve() if args.output else folder / 'hello.elf'
        subprocess.run([str(probe), str(source), str(target)], env=env, check=True, stdout=subprocess.PIPE)
        assert not marker.exists()
        count = inspect(target)
        print(f'hello ELF: headers, hash, {count} GOT imports, startup encoding and eager binding passed; no as/ld called')
        if args.execute:
            target.chmod(target.stat().st_mode | 0o111)
            result = subprocess.run([str(target)], env=env, capture_output=True, timeout=30)
            assert result.returncode == 0, (result.returncode, result.stderr)
            assert result.stdout == b'test 152 host, number 1\n', result.stdout
            assert result.stderr == b'', result.stderr
            assert not marker.exists()
            print('native Linux hello: expected output and exit 0 passed with tool-only PATH')
            source = ROOT / 'tests/asm/relative_data.s'
            relative = folder / 'relative-data.elf'
            subprocess.run([str(probe), str(source), str(relative)], env=env, check=True, stdout=subprocess.PIPE)
            relative.chmod(0o700)
            result = subprocess.run([str(relative)], env=env, capture_output=True, timeout=30)
            assert result.returncode == 0, (result.returncode, result.stderr)
            assert result.stdout == b'' and result.stderr == b'', (result.stdout, result.stderr)
            assert not marker.exists()
            print('native Linux relative table: both entries point to their target strings')
        source = folder / 'local-got.s'
        source.write_text('.intel_syntax noprefix\n.text\n.globl main\nmain:\nmov rax, [rip + local_target@GOTPCREL]\nret\nlocal_target:\nret\n')
        target = folder / 'local-got.elf'
        subprocess.run([str(probe), str(source), str(target)], env=env, check=True, stdout=subprocess.PIPE)
        inspect(target)
        assert not marker.exists()
        print('defined-symbol GOT address passed (this fixture is inspected, not executed)')
        if not args.execute:
            print('Linux execution skipped; use --execute on native Linux x86-64')


if __name__ == '__main__':
    main()
