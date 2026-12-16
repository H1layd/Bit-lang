#!/usr/bin/env python3
"""Check native scalar calls, Unicode library paths, caching and argument diagnostics."""
import argparse
import os
import platform
from pathlib import Path
import subprocess
import tempfile

from host_arch import can_run_arch

ROOT = Path(__file__).resolve().parent.parent


def run(command, **kwargs):
    result = subprocess.run([str(x) for x in command], capture_output=True,
                            encoding='utf-8', timeout=60, **kwargs)
    assert result.returncode == 0, (command, result.returncode, result.stdout, result.stderr)
    return result.stdout.strip()


def literal(value):
    return '"' + value.replace('\\', '\\\\').replace('"', '\\"').replace('{', '{{').replace('}', '}}') + '"'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    architectures = ['arm64', 'x86_64'] if platform.system() == 'Darwin' else ['x86_64']
    with tempfile.TemporaryDirectory(prefix='bit native ! ') as name:
        folder = Path(name)
        for arch in architectures:
            if os.name == 'nt':
                library = folder / 'six args ü!.dll'
                source = folder / 'six.bit'
                source.write_text('fn weighted(num a,num b,num c,num d,num e,num f) { return a+10*b+100*c+1000*d+10000*e+100000*f; }\n')
                run([compiler, 'build', source, '--dll', '--export', 'weighted', '-o', folder / 'helper.dll'])
                (folder / 'helper.dll').rename(library)
            else:
                library = folder / ('six args ü!.dylib' if platform.system() == 'Darwin' else 'six args ü!.so')
                source = folder / 'six.c'
                source.write_text('long long weighted(long long a,long long b,long long c,long long d,long long e,long long f) { return a+10*b+100*c+1000*d+10000*e+100000*f; }\n')
                flags = ['-dynamiclib', '-arch', arch] if platform.system() == 'Darwin' else ['-shared', '-fPIC']
                run(['cc', '-O2', *flags, source, '-o', library])
            source = folder / 'fixture.bit'
            text = (ROOT / 'tests/system/os_call_fixture.bit').read_text()
            text = text.replace('term >> args >> get(0,"")', literal(str(library) + '!weighted'))
            source.write_text(text, encoding='utf-8')
            binary = folder / ('fixture.exe' if os.name == 'nt' else 'fixture')
            run([compiler, 'build', source, '--arch', arch, '-o', binary])
            native = can_run_arch(arch)
            if native:
                assert run([binary]) == 'native six-argument fixture passed'
            run([compiler, 'build', ROOT / 'tests/fixes/os_call.bit', '--arch', arch, '-o', binary])
            if not native:
                print(f'{arch}: cross-built scalar call fixtures; not executable on this runner')
                continue
            assert run([binary]) == 'native system calls passed'
            print(f'{arch}: six arguments, signed results, omitted arguments, Unicode/bang path, cache and recover passed')
        for label, expression, expected in [
            ('count', 'os >> call("lib!fn",1,2,3,4,5,6,7)', 'at most six'),
            ('type', 'os >> call("lib!fn",true)', 'must be num'),
            ('target', 'os >> call(42)', 'target must be string'),
            ('empty', 'os >> call', 'expects library!symbol'),
        ]:
            source = folder / (label + '.bit')
            source.write_text('host {num value=' + expression + ';}\n')
            result = subprocess.run([str(compiler), 'build', str(source), '-o', str(folder / label)],
                                    capture_output=True, encoding='utf-8', timeout=30)
            assert result.returncode != 0 and expected in result.stdout + result.stderr, result
        print('native call argument count, types and target checked at compile time')


if __name__ == '__main__':
    main()
