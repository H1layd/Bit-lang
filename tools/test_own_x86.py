#!/usr/bin/env python3
"""Compare Bit's native encoder with GNU as, one instruction at a time.

as/objcopy/nm are test oracles only; the Bit module itself calls no utilities.
Run on Arch: python3 tools/test_own_x86.py --report build/own-x86.tsv
"""
import argparse
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def cases():
    result = ['ret', 'nop', 'leave', 'cqo', 'syscall', 'ud2']
    groups = [
        ('rax rcx rsp rbp r8 r12 r15'.split(), 64),
        ('eax ecx esp ebp r8d r12d r15d'.split(), 32),
        ('ax cx sp bp r8w r12w r15w'.split(), 16),
        ('al cl spl bpl r8b r12b r15b'.split(), 8),
    ]
    for registers, width in groups:
        prefix = {64: 'qword', 32: 'dword', 16: 'word', 8: 'byte'}[width]
        for reg in registers:
            for other in registers:
                result += [f'mov {reg}, {other}', f'xor {reg}, {other}']
            for value in [-128, -1, 0, 1, 127, 128, 255]:
                result += [f'mov {reg}, {value}', f'add {reg}, {value}',
                           f'cmp {reg}, {value}']
            for address in ['rax', 'rsp', 'rbp', 'r12', 'r13', 'rax + 127',
                            'rax - 128', 'rax + 128', 'rax - 129',
                            'r12 + r13*4 - 128', 'r9*8 + 4096', '1234']:
                result += [f'mov {reg}, [{address}]',
                           f'mov [{address}], {reg}',
                           f'add {prefix} ptr [{address}], 127']
    for op in ['add', 'or', 'adc', 'sbb', 'and', 'sub', 'xor', 'cmp']:
        for value in [-2147483648, -129, -128, 127, 128, 2147483647]:
            result += [f'{op} rax, {value}', f'{op} r13, {value}',
                       f'{op} dword ptr [rsp + r8*2 + 128], {value}']
        result += [f'{op} r8, [r13]', f'{op} [r13], r8']
    result += ['mov ah, bl', 'mov bh, ah', 'mov byte ptr [rax], ah',
               'mov ah, byte ptr [rax]', 'mov rax, 0xffffffffffffffff',
               'mov rax, 0x8000000000000000', 'mov rax, 0x7fffffffffffffff',
               'mov rax, 0xffffffff', 'mov eax, 0xffffffff', 'movabs rax, 1']
    for reg in ['rax', 'rsp', 'rbp', 'r8', 'r15', 'ax', 'r12w']:
        result += [f'push {reg}', f'pop {reg}']
    for value in [-2147483648, -129, -128, 0, 127, 128, 2147483647]:
        result.append(f'push {value}')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--report', type=Path)
    args = parser.parse_args()
    commands = cases()
    rejected = ['mov ah, r8b', 'mov rax, eax', 'mov [rax], [rcx]',
                'mov [rax], 1', 'mov rax, [eax]', 'mov rax, [rax*3]',
                'mov rax, [rax + rsp*2]', 'add rax, 2147483648',
                'mov al, 256', 'push eax', 'movabs eax, 1', 'unknown rax, rbx']
    with tempfile.TemporaryDirectory(prefix='bit-own-x86-') as name:
        folder = Path(name)
        exe = folder / 'encoder'
        subprocess.run([str(args.compiler.resolve()), 'build',
                        str(ROOT / 'tools/own_x86_probe.bit'), '-o', str(exe)],
                       check=True, stdout=subprocess.PIPE)
        source = ['.intel_syntax noprefix', '.text']
        for i, command in enumerate(commands):
            source += [f'.global own_case_{i}', f'own_case_{i}:', command]
        source += [f'.global own_case_{len(commands)}', f'own_case_{len(commands)}:']
        (folder / 'cases.s').write_text('\n'.join(source) + '\n')
        subprocess.run(['as', '--64', '-o', str(folder / 'cases.o'),
                        str(folder / 'cases.s')], check=True)
        subprocess.run(['objcopy', '-O', 'binary', '--only-section=.text',
                        str(folder / 'cases.o'), str(folder / 'cases.bin')], check=True)
        symbols = subprocess.check_output(['nm', '-n', str(folder / 'cases.o')], text=True)
        offsets = {}
        for line in symbols.splitlines():
            address, _, symbol = line.split()
            if symbol.startswith('own_case_'):
                offsets[int(symbol[len('own_case_'):])] = int(address, 16)
        data = (folder / 'cases.bin').read_bytes()
        payload = '\n'.join([str(len(commands) + len(rejected)), *commands, *rejected]) + '\n'
        actual = subprocess.check_output([str(exe)], input=payload, text=True).splitlines()
        if len(actual) != len(commands) + len(rejected):
            raise AssertionError(f'encoder returned {len(actual)} lines')
        rows = ['instruction\tours\tGNU as\tmatch']
        failures = []
        for i, (command, ours) in enumerate(zip(commands, actual)):
            expected = data[offsets[i]:offsets[i + 1]].hex()
            match = ours == expected
            rows.append(f'{command}\t{ours}\t{expected}\t{match}')
            if not match:
                failures.append(rows[-1])
        for command, output in zip(rejected, actual[len(commands):]):
            if not output.startswith('ERROR: '):
                failures.append(f'accepted invalid form: {command}: {output}')
        if args.report:
            args.report.parent.mkdir(parents=True, exist_ok=True)
            args.report.write_text('\n'.join(rows) + '\n')
        if failures:
            raise AssertionError('\n'.join(failures[:30]) + f'\n{len(failures)} failures')
    print(f'own x86: {len(commands)} encodings match GNU as; '
          f'{len(rejected)} invalid forms rejected')


if __name__ == '__main__':
    main()
