#!/usr/bin/env python3
"""Check literal bits on four targets and compare runtime decimal input."""
import argparse
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import platform

ROOT = Path(__file__).resolve().parent.parent
CASES = [
    '1.00000000000000011102230246251565404236316680908203126',
    '1.00000000000000033306690738754696212708950042724609375',
    '1.000000059604644775390626', '1.000000178813934326171875',
    '7.006492321624086e-46', '0.1', '0.3', '1e23', '1E+23',
    '9007199254740993', '9007199254740993.0', '2.2250738585072014e-308',
    '5e-324', '1.7976931348623157e308', '-0.0', '1e309',
    '0.0', '1e-9999', '-1e-9999', '-1e309', '-5e-324',
    '2.4703282292062327e-324', '4.9406564584124654e-324',
]


def bits(text):
    return f'{struct.unpack("<Q", struct.pack("<d", float(text)))[0]:016x}'


def fixture(strings=False):
    body = ['fn bits(dec value) {', '    bytes raw = mem >> take(8);',
            '    do(raw >> write(0, value, "f64", "little"));',
            '    num value_bits = raw >> read(0);', '    do(raw >> free);',
            '    return value_bits >> hex(16);', '}', 'host {']
    body += [f'    print(bits("{text}" >> dec));' if strings else
             f'    print(bits({text}));' for text in CASES]
    body += ['}']
    return '\n'.join(body) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--write-fixture', action='store_true')
    parser.add_argument('--report', type=Path)
    args = parser.parse_args()
    expected = [bits(text) for text in CASES]
    if args.write_fixture:
        (ROOT / 'tests/fixes/ieee_constants.bit').write_text(fixture())
        (ROOT / 'tests/fixes/ieee_constants.out').write_text('\n'.join(expected) + '\n0 \n')
        (ROOT / 'tests/fixes/ieee_strings.bit').write_text(fixture(True))
        (ROOT / 'tests/fixes/ieee_strings.out').write_text('\n'.join(expected) + '\n0 \n')
        return
    compiler = str(args.compiler.resolve())
    if (ROOT / 'tests/fixes/ieee_constants.bit').read_text() != fixture():
        raise AssertionError('constant fixture does not match the reviewed cases')
    if (ROOT / 'tests/fixes/ieee_strings.bit').read_text() != fixture(True):
        raise AssertionError('string fixture does not match the reviewed cases')
    messages = []
    for os_name, arch in [('macos', 'arm64'), ('macos', 'x86_64'),
                          ('linux', 'x86_64'), ('windows', 'x86_64')]:
        result = subprocess.run([compiler, 'asm', str(ROOT / 'tests/fixes/ieee_constants.bit'),
                                 '--os', os_name, '--arch', arch], capture_output=True, text=True, check=True)
        if re.search(r'^Ldec\d+: \.double', result.stdout, re.M):
            raise AssertionError(f'{os_name}/{arch}: decimal text still passed to assembler')
        rows = re.findall(r'^Ldec\d+: \.quad 0x([0-9a-f]{16}) (//|#) (\S+)$', result.stdout, re.M)
        spellings = {text.lstrip('-') for text in CASES if '.' in text or 'e' in text.lower()}
        if {text for _, _, text in rows} != spellings:
            raise AssertionError(f'{os_name}/{arch}: missing literal/comment rows')
        for actual, comment, text in rows:
            if actual != bits(text) or comment != ('//' if arch == 'arm64' else '#'):
                raise AssertionError(f'{os_name}/{arch}: {text}: {actual}, Python {bits(text)}')
        messages.append(f'{os_name}/{arch}: .quad bits and original-spelling comments match Python')
    # Literal, explicit conversion, and interactive input share IEEE results.
    differences = []
    with tempfile.TemporaryDirectory(prefix='bit-ieee-') as name:
        folder = Path(name)
        native_arches = ['arm64', 'x86_64'] if platform.system() == 'Darwin' and platform.machine() == 'arm64' else ['x86_64']
        suffix = '.exe' if platform.system() == 'Windows' else ''
        for arch in native_arches:
            constants = folder / ('constants-' + arch + suffix)
            subprocess.run([compiler, 'build', str(ROOT / 'tests/fixes/ieee_constants.bit'),
                            '--arch', arch, '-o', str(constants)], check=True, stdout=subprocess.PIPE)
            run = subprocess.run([str(constants)], capture_output=True, text=True, check=True)
            if run.stdout.splitlines() != expected:
                raise AssertionError(f'{arch}: compiled literal bits differ from Python: {run.stdout}')
            strings = folder / ('strings-' + arch + suffix)
            subprocess.run([compiler, 'build', str(ROOT / 'tests/fixes/ieee_strings.bit'),
                            '--arch', arch, '-o', str(strings)], check=True, stdout=subprocess.PIPE)
            converted = subprocess.run([str(strings)], capture_output=True, text=True, check=True)
            if converted.stdout.splitlines() != expected:
                raise AssertionError(f'{arch}: string conversion differs from Python: {converted.stdout}')
            executable = folder / ('input-' + arch + suffix)
            subprocess.run([compiler, 'build', str(ROOT / 'tests/helpers/ieee_input.bit'),
                            '--arch', arch, '-o', str(executable)], check=True, stdout=subprocess.PIPE)
            for text, value_bits in zip(CASES, expected):
                run = subprocess.run([str(executable)], input=text + '\n', capture_output=True, text=True, timeout=10)
                if run.returncode or run.stdout.strip() != value_bits:
                    differences.append(f'{arch}: input {text!r}: code {run.returncode}, '
                                       f'output {run.stdout.strip()!r}; literal bits {value_bits}')
    if differences:
        raise AssertionError('runtime input differs from literals:\n' + '\n'.join(differences))
    messages.append('Explicit string conversion and runtime input match literal bits')
    messages.append(f'{len(CASES)} literals checked; input differences: {len(differences)}')
    print('\n'.join(messages))
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text('\n'.join(messages) + '\n')


if __name__ == '__main__':
    main()
