#!/usr/bin/env python3
"""Compare Bit's native encoder with GNU as, one instruction at a time.

as/objcopy/nm are test oracles only; the Bit module itself calls no utilities.
Run on Arch: python3 tools/test_own_x86.py --report build/own-x86.tsv
"""
import argparse
from pathlib import Path
import subprocess
import tempfile
import re

ROOT = Path(__file__).resolve().parent.parent


def cases():
    result = ['rep stosb', 'rep stosw', 'rep stosd', 'rep stosq', 'ret', 'nop', 'leave', 'cqo', 'syscall', 'ud2', 'cli', 'sti', 'hlt', 'pause', 'int3', 'cld', 'std', 'iretq', 'cpuid', 'rdtsc', 'rdmsr', 'wrmsr', 'in al, dx', 'in ax, dx', 'in eax, dx', 'out dx, al', 'out dx, ax', 'out dx, eax', 'cwde', 'cdqe', 'cdq', 'lea r13d, [eax + 1]', 'movsx eax, di', 'movsx rax, byte ptr [eax]', 'mov eax, [r8d + r9d*4 + 8]']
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
                            'r12 + r13*4 - 128', 'r9*8 + 4096', '1234',
                            '8*r12', 'rcx + 8*rdx', 'r12 + 4*r13 - 128']:
                result += [f'mov {reg}, [{address}]',
                           f'mov [{address}], {reg}',
                           f'add {prefix} ptr [{address}], 127']
    for registers, width in groups:
        for op in ['rol','ror','rcl','rcr','shl','shr','sal','sar']:
            for reg in registers:result.append(f'{op} {reg}')
            prefix={64:'qword',32:'dword',16:'word',8:'byte'}[width]
            result.append(f'{op} {prefix} ptr [rax]')
    for registers, width in groups:
        prefix={64:'qword',32:'dword',16:'word',8:'byte'}[width]
        for reg in registers:
            result += [f'cmpxchg {reg}, {reg}', f'lock cmpxchg {prefix} ptr [r12 + 8], {reg}']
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
    for registers, width in groups:
        for reg in registers:
            for op in ['inc', 'dec', 'neg', 'not', 'mul', 'imul', 'div', 'idiv']:
                result.append(f'{op} {reg}')
            for op in ['rol', 'ror', 'shl', 'shr', 'sal', 'sar']:
                for count in ['0', '1', '8', '255', 'cl']:
                    result.append(f'{op} {reg}, {count}')
            result += [f'test {reg}, {reg}', f'test {reg}, 127']
            if width != 8:
                result += [f'imul {reg}, {reg}', f'imul {reg}, {reg}, -129',
                           f'imul {reg}, {reg}, 127', f'bt {reg}, {reg}', f'bt {reg}, 31']
                if width in (32, 64):
                    for op in ['shrd', 'shld']:
                        for count in ['1', '7', '31']:
                            result.append(f'{op} {reg}, {registers[0]}, {count}')
                    result += [f'shrd {"qword" if width == 64 else "dword"} ptr [rax + 8], {reg}, 5']
                for cc in ['o', 'no', 'b', 'ae', 'e', 'ne', 'be', 'a',
                           's', 'ns', 'p', 'np', 'l', 'ge', 'le', 'g']:
                    result.append(f'cmov{cc} {reg}, {reg}')
            else:
                for cc in ['o', 'no', 'b', 'ae', 'e', 'ne', 'be', 'a',
                           's', 'ns', 'p', 'np', 'l', 'ge', 'le', 'g']:
                    result.append(f'set{cc} {reg}')
    result += ['movzx eax, al', 'movzx eax, ah', 'movzx r8, dil',
               'movzx rax, word ptr [r13]', 'movsxd rdi, edi',
               'lea rax, [r12 + 128]', 'lea r8d, [rsp + r8*8 - 1]',
               'push qword ptr [r13]', 'pop qword ptr [rsp + r12*8]',
               'call rax', 'call r8', 'jmp r15', 'call qword ptr [r13]',
               'jmp qword ptr [rdi + 56]']
    for op in ['movq', 'movsd', 'movaps', 'movups', 'movdqa', 'movdqu']:
        for reg in ['xmm0', 'xmm8', 'xmm15']:
            result += [f'{op} {reg}, xmm13', f'{op} {reg}, [rsp + r8*2 + 128]',
                       f'{op} [r12], {reg}']
    for op in ['pxor', 'xorpd', 'xorps', 'andps', 'pcmpeqd', 'punpcklqdq',
               'ucomisd', 'addsd', 'subsd', 'mulsd', 'divsd']:
        result += [f'{op} xmm0, xmm0', f'{op} xmm13, xmm15',
                   f'{op} xmm8, [r13 + r9*8 - 128]']
    result += ['movq xmm0, rbx', 'movq rax, xmm0', 'movq xmm15, r12',
               'movq r8, xmm12', 'movmskps ecx, xmm0', 'movmskps r8d, xmm15',
               'shufps xmm1, xmm2, 221', 'shufps xmm14, [r13], 255',
               'movaps xmmword ptr [rbp - 96], xmm0', 'mov rax, -0x8000000000000000']
    result += ['cvtsi2sd xmm0, rax', 'cvtsi2sd xmm13, r8d', 'cvtsi2sd xmm8, qword ptr [r13]',
               'cvtsi2sd xmm15, dword ptr [rsp + r8*8]', 'cvttsd2si rax, xmm0',
               'cvttsd2si r8d, qword ptr [r13]', 'cvtsd2si r12, xmm15',
               'movd eax, xmm0', 'movd xmm0, eax', 'movd xmm15, r12d',
               'movd [r13], xmm8', 'movd xmm8, [r12]', 'cvtss2sd xmm0, xmm0',
               'cvtss2sd xmm15, dword ptr [r13]', 'cvtsd2ss xmm0, xmm0',
               'cvtsd2ss xmm12, qword ptr [rsp]', 'minsd xmm0, xmm1', 'maxsd xmm0, xmm1',
               'bswap eax', 'bswap rax', 'bswap r12', 'btc rax, 63', 'btc r12w, 15',
               'btc r8, r13', 'btc qword ptr [r13], r8']
    for op in ['movapd','movupd','movss']:
        size='dword' if op=='movss' else 'xmmword'
        result += [f'{op} xmm13, xmm15',f'{op} xmm8, {size} ptr [r13 + 16]',f'{op} {size} ptr [r12 + 32], xmm15']
    result += ['cvttpd2dq xmm8, xmm15','cvttpd2dq xmm13, xmmword ptr [r12]',
               'cvtdq2pd xmm8, xmm15','cvtdq2pd xmm13, qword ptr [r12]']
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--report', type=Path)
    parser.add_argument('--tool-prefix', default='', help='for example x86_64-elf- on macOS')
    parser.add_argument('--assembly', type=Path,
                        help='also compare distinct emitted instructions; symbols become zero RIP displacements')
    args = parser.parse_args()
    commands = cases()
    if args.assembly:
        extra = set()
        branches = set()
        for line in args.assembly.read_text().splitlines():
            line = line.strip()
            while re.match(r'^[\w.]+:', line):
                line = line.split(':', 1)[1].strip()
            if not line or line.startswith(('#', '.', '//')):
                continue
            line = line.split('#', 1)[0].strip()
            op = line.split()[0]
            if op.startswith('j') or op == 'call':
                branches.add(line)
                continue
            line = re.sub(r'\[rip\s*\+\s*[^\]]+\]', '[rip + 0]', line)
            extra.add(line)
        commands += sorted(extra)
        print(f'emitted instructions: {len(extra)} distinct non-branches; '
              f'{len(branches)} distinct branches deferred')
    rejected = ['rep ret', 'rep stosd, eax', 'rep add rax, rbx', 'lock cmpxchg rax, rbx', 'lock add qword ptr [rax], rbx', 'lock cmpxchg byte ptr [rax], r8w', 'cmpxchg [rax], 1', 'mov ah, r8b', 'mov rax, eax', 'mov [rax], [rcx]',
                'mov [rax], 1', 'mov rax, [eax + rcx]', 'mov rax, [rax*3]',
                'mov rax, [rax + rsp*2]', 'add rax, 2147483648',
                'mov al, 256', 'push eax', 'movabs eax, 1', 'unknown rax, rbx',
                'mov xmm0, [rax]', 'mov rax, xmm0', 'movdqu xmm0, eax',
                'movq xmm0, eax', 'movsd xmm0, dword ptr [rax]',
                'movdqu xmm0, qword ptr [rax]', 'movq xmm0, xmmword ptr [rax]',
                'ucomisd xmm0, xmmword ptr [rax]', 'shufps xmm0, qword ptr [rax], 2',
                'add xmmword ptr [rax], 1', 'inc xmmword ptr [rax]',
                'shl xmmword ptr [rax], 1', 'imul xmmword ptr [rax]',
                'setl ax', 'movzx rax, eax', 'movzx eax, rax', 'bt al, 3',
                'movsxd eax, ax', 'call eax', 'cvtsi2sd xmm0, ax', 'cvtsi2sd rax, xmm0',
                'cvttsd2si ax, xmm0', 'cvttsd2si rax, dword ptr [rax]',
                'movd rax, xmm0', 'movd xmm0, xmm1', 'bswap ax', 'btc al, 1',
                'cvtss2sd xmm0, qword ptr [rax]', 'cvtsd2ss xmm0, dword ptr [rax]']
    with tempfile.TemporaryDirectory(prefix='bit-own-x86-') as name:
        folder = Path(name)
        exe = folder / 'encoder'
        build = subprocess.run([str(args.compiler.resolve()), 'build',
                                str(ROOT / 'tools/own_x86_probe.bit'), '-o', str(exe)],
                               capture_output=True, text=True)
        if build.returncode:
            raise RuntimeError(build.stdout + build.stderr)
        source = ['.intel_syntax noprefix', '.text']
        for i, command in enumerate(commands):
            source += [f'.global own_case_{i}', f'own_case_{i}:', command]
        source += [f'.global own_case_{len(commands)}', f'own_case_{len(commands)}:']
        (folder / 'cases.s').write_text('\n'.join(source) + '\n')
        subprocess.run([args.tool_prefix + 'as', '--64', '-o', str(folder / 'cases.o'),
                        str(folder / 'cases.s')], check=True)
        subprocess.run([args.tool_prefix + 'objcopy', '-O', 'binary', '--only-section=.text',
                        str(folder / 'cases.o'), str(folder / 'cases.bin')], check=True)
        symbols = subprocess.check_output([args.tool_prefix + 'nm', '-n', str(folder / 'cases.o')], text=True)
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
