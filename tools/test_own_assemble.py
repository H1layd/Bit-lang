#!/usr/bin/env python3
"""Compare complete ELF object sections and relocations with the native assembler.

Default oracle: GNU as on Linux. --oracle clang is an additional local check on
macOS, not a substitute for the required GNU as and live Linux validation.
"""
import argparse
from collections import Counter
from pathlib import Path
import re
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def cstring(data, offset):
    return data[offset:data.index(b'\0', offset)].decode()


def read_elf(path):
    data = path.read_bytes()
    if data[:6] != b'\x7fELF\x02\x01':
        raise ValueError('expected little-endian ELF64')
    shoff, = struct.unpack_from('<Q', data, 40)
    entry, count, strings_index = struct.unpack_from('<HHH', data, 58)
    sections = []
    for i in range(count):
        values = struct.unpack_from('<IIQQQQIIQQ', data, shoff + i * entry)
        section = dict(zip(('name_offset', 'type', 'flags', 'addr', 'offset',
                            'size', 'link', 'info', 'alignment', 'entsize'), values))
        section['data'] = (data[section['offset']:section['offset'] + section['size']]
                           if section['type'] != 8 else b'')
        sections.append(section)
    names = sections[strings_index]['data']
    for section in sections:
        section['name'] = cstring(names, section['name_offset'])
    symbols = {}
    for index, section in enumerate(sections):
        if section['type'] not in (2, 11):
            continue
        strings = sections[section['link']]['data']
        rows = []
        for offset in range(0, section['size'], section['entsize']):
            name, info, other, shndx, value, size = struct.unpack_from('<IBBHQQ', section['data'], offset)
            rows.append(dict(name=cstring(strings, name), bind=info >> 4,
                             type=info & 15, section=shndx, value=value))
        symbols[index] = rows
    relocs = []
    for section in sections:
        if section['type'] != 4:
            continue
        for offset in range(0, section['size'], section['entsize']):
            pos, info, addend = struct.unpack_from('<QQq', section['data'], offset)
            sym = symbols[section['link']][info >> 32]
            name = sym['name']
            if 0 < sym['section'] < count and (sym['bind'] == 0 or sym['type'] == 3):
                name = sections[sym['section']]['name']
                addend += sym['value']
            relocs.append((sections[section['info']]['name'], pos, info & 0xffffffff, name, addend))
    return {section['name']: section for section in sections}, Counter(relocs)


def read_native(output, prefix):
    sections, raw_relocs, symbols = {}, [], {}
    for line in output.splitlines():
        words = line.split()
        if words[0] == 'section':
            index, name, size, alignment = words[1:]
            sections[int(index)] = dict(name=name, size=int(size), alignment=int(alignment),
                                       data=Path(f'{prefix}.{index}.bin').read_bytes())
        elif words[0] == 'reloc':
            sec, pos, kind, name, addend, width, base = words[1:]
            raw_relocs.append((int(sec), int(pos), int(kind), name, int(addend), int(width), base))
        elif words[0] == 'symbol':
            name, sec, pos, defined, glob = words[1:]
            symbols[name] = dict(section=int(sec), value=int(pos),
                                 defined=defined == 'true', glob=glob == 'true')
        else:
            raise AssertionError(f'unexpected native output: {line}')
    relocs = []
    for sec, pos, kind, name, addend, width, base in raw_relocs:
        if kind >= 1000:
            sub = symbols[base]
            if width != 4 or not sub['defined'] or sub['section'] != sec:
                raise AssertionError(f'not representable as ELF PC32: {name}-{base}')
            # Native computes S + A - B; ELF PC32 computes S + A' - P.
            # B and P share a section, so A' = A + (P - B).
            kind = 2
            addend += pos - sub['value']
        sym = symbols[name]
        if sym['defined'] and not sym['glob']:
            name = sections[sym['section']]['name']
            addend += sym['value']
        relocs.append((sections[sec]['name'], pos, kind, name, addend))
    return {sec['name']: sec for sec in sections.values()}, Counter(relocs)


# GNU as versions can split the same .text alignment fill into different
# sequences of multi-byte NOPs. Keep every other byte comparison exact.
NOP_ENCODINGS = tuple(map(bytes.fromhex, (
    '90', '6690', '0f1f00', '0f1f4000', '0f1f440000', '660f1f440000',
    '0f1f8000000000', '0f1f840000000000', '660f1f840000000000',
    '662e0f1f840000000000', '66662e0f1f840000000000',
)))
ALIGNMENT = re.compile(r'\.(?:p2align|balign|align)\s+(?:0x[0-9a-fA-F]+|[0-9]+)(?:\s*,\s*(?:0x90|144))?(?:\s*#.*)?$')


def only_nops(data):
    while data:
        encoding = next((x for x in NOP_ENCODINGS if data.startswith(x)), None)
        if encoding is None:
            return False
        data = data[len(encoding):]
    return True


def gnu_text_alignment(listing):
    section = None
    for line in listing:
        columns, separator, source = line.partition('\t')
        if not separator:
            continue
        source = source.strip()
        if re.match(r'^\.text(?:\s|$)', source):
            section = '.text'
        elif re.match(r'^\.section\s+\.text(?:\s|,|$)', source):
            section = '.text'
        elif re.match(r'^\.(?:data|bss|rodata|section|pushsection|popsection|previous|subsection)(?:\s|$)', source):
            section = None
        fields = columns.split()
        if section == '.text' and ALIGNMENT.fullmatch(source) and len(fields) >= 3:
            try:
                yield int(fields[1], 16), bytes.fromhex(''.join(fields[2:]))
            except ValueError:
                continue


def normalize_equivalent_padding(native, reference, spans):
    if len(native) != len(reference):
        return native
    normalized = bytearray(native)
    for start, expected in spans:
        end = start + len(expected)
        actual = native[start:end]
        if (len(actual) == len(expected) and reference[start:end] == expected
                and only_nops(actual) and only_nops(expected)):
            normalized[start:end] = expected
    return bytes(normalized)


def compare(native, reference, ours_relocs, ref_relocs, text_padding=()):
    issues = []
    for name, ours in native.items():
        ref = reference.get(name)
        if ref is None:
            issues.append(f'missing reference section {name}')
            continue
        for field in ('size', 'alignment'):
            if ours[field] != ref[field]:
                issues.append(f'{name} {field}: ours {ours[field]}, reference {ref[field]}')
        a, b = ours['data'], ref['data']
        if name == '.text' and text_padding:
            a = normalize_equivalent_padding(a, b, text_padding)
        if a != b:
            pos = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            issues.append(f'{name} bytes at {pos:#x}: ours {a[pos:pos+16].hex()}, '
                          f'reference {b[pos:pos+16].hex()}')
    for label, rows in [('extra native relocations', ours_relocs - ref_relocs),
                        ('missing native relocations', ref_relocs - ours_relocs)]:
        if rows:
            issues.append(f'{label}: {list(rows.elements())[:12]} ({sum(rows.values())} total)')
    return issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--oracle', choices=['as', 'clang'], default='as')
    parser.add_argument('--as-tool', default='as', help='GNU ELF assembler executable')
    parser.add_argument('--assembly', type=Path, nargs='+', required=True)
    parser.add_argument('--report', type=Path)
    args = parser.parse_args()
    report = []
    with tempfile.TemporaryDirectory(prefix='bit-own-assemble-') as name:
        folder = Path(name)
        probe = folder / 'probe'
        build = subprocess.run([str(args.compiler.resolve()), 'build', str(ROOT / 'tools/own_assemble_probe.bit'),
                                '-o', str(probe)], capture_output=True, text=True)
        if build.returncode:
            raise RuntimeError(build.stdout + build.stderr)
        for i, source in enumerate(args.assembly):
            prefix = folder / f'ours-{i}'
            output = subprocess.check_output([str(probe), str(source.resolve()), str(prefix)], text=True)
            target = folder / f'reference-{i}.o'
            # Runtime slices inherit Intel mode from the surrounding program.
            # Standalone oracle input needs the same mode explicitly.
            reference_source = source.resolve()
            source_text = source.read_text()
            if not re.search(r'^\s*\.(?:intel|att)_syntax\b', source_text, re.M):
                reference_source = folder / f'reference-{i}.s'
                reference_source.write_text('.intel_syntax noprefix\n' + source_text)
            if args.oracle == 'as':
                command = [args.as_tool, '--64', '-o', str(target), str(reference_source)]
            else:
                command = ['clang', '-target', 'x86_64-unknown-linux-gnu', '-c',
                           str(reference_source), '-o', str(target)]
            subprocess.run(command, check=True)
            native, our_relocs = read_native(output, prefix)
            reference, ref_relocs = read_elf(target)
            issues = compare(native, reference, our_relocs, ref_relocs)
            if args.oracle == 'as' and any(issue.startswith('.text bytes at ') for issue in issues):
                listing_path = folder / 'reference.list'
                with listing_path.open('wb') as listing:
                    subprocess.run(
                        [args.as_tool, '--64', '-alh', '--listing-lhs-width=4',
                         '-o', str(target), str(reference_source)],
                        stdout=listing, check=True,
                    )
                with listing_path.open(encoding='ascii', errors='replace') as listing:
                    spans = tuple(gnu_text_alignment(listing))
                issues = compare(native, reference, our_relocs, ref_relocs, spans)
            report += [str(source), *issues]
            if issues:
                raise AssertionError('\n'.join(report))
            message = (f'{source.name}: sections match {args.oracle} (equivalent GNU .text NOP padding accepted); '
                       f'.text {native[".text"]["size"]} bytes, '
                       f'{sum(our_relocs.values())} relocations match without order')
            report.append(message)
            print(message)
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text('\n'.join(report) + '\n')


if __name__ == '__main__':
    main()
