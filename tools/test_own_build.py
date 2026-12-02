#!/usr/bin/env python3
"""Check the integrated Linux build without assembler/linker/helper executables."""
import argparse
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit own build ') as name:
        work = Path(name)
        tools = work / 'empty-path'
        tools.mkdir()
        marker = work / 'external-tool-called'
        for tool in ['as', 'ld', 'chmod', 'gcc', 'cc', 'sh', 'rm', 'mktemp', 'uname']:
            path = tools / tool
            path.write_text('#!/bin/sh\nprintf called > "$BIT_OWN_MARKER"\nexit 99\n')
            path.chmod(0o755)
        env = dict(os.environ, PATH=str(tools), BIT_OWN_MARKER=str(marker), TMPDIR=str(work))
        env.pop('BIT_LINKER', None)
        source = work / 'source with spaces.bit'
        source.write_text('host { print("own ELF"); }\n')
        output = work / 'output with spaces'

        def run(arguments, **kwargs):
            return subprocess.run([str(x) for x in arguments], cwd=work, env=env,
                                  capture_output=True, timeout=90, **kwargs)

        def check_build():
            result = run([compiler, 'build', source, '--os', 'linux', '-o', output])
            assert result.returncode == 0, (result.stdout, result.stderr)
            assert output.read_bytes()[:6] == b'\x7fELF\x02\x01'
            assert os.name == 'nt' or output.stat().st_mode & 0o111
            assert not marker.exists(), 'a build helper was invoked'
            assert not list(work.glob('*.bitc.*')), 'output staging was not removed'

        check_build()
        original = output.read_bytes()
        check_build()
        assert output.read_bytes() == original, 'repeated builds differ'
        env['BIT_LINKER'] = 'own'
        check_build()
        assert output.read_bytes() == original
        env['BIT_LINKER'] = 'invalid'
        result = run([compiler, 'build', source, '--os', 'linux', '-o', output])
        assert result.returncode != 0 and b'BIT_LINKER must be own or system' in result.stdout
        assert output.read_bytes() == original
        env['BIT_LINKER'] = 'own'
        destination = work / 'existing directory'
        destination.mkdir()
        (destination / 'keep').write_text('keep')
        result = run([compiler, 'build', source, '--os', 'linux', '-o', destination])
        assert result.returncode != 0 and (destination / 'keep').read_text() == 'keep'
        assert not list(work.glob('*.bitc.*')), 'failed output staging was not removed'
        assert not marker.exists()
        if platform.system() == 'Linux':
            result = run([output])
            assert (result.returncode, result.stdout, result.stderr) == (0, b'own ELF\n', b'')
            source.write_text('host { string x >> input; print(x); for a in term >> args { print(a); } do(term >> exit(37)); }\n')
            values = ['', 'space here', 'кириллица', '$HOME', 'a"b', '--flag']
            result = run([compiler, 'run', source, '--', *values], input=b'input\n')
            assert result.returncode == 37 and result.stdout == ('input\n' + '\n'.join(values) + '\n').encode(), result
            assert not result.stderr
            # A running compiler can atomically replace its own file.
            source.write_text('host { print("own ELF"); }\n')
            running = work / 'running compiler'
            shutil.copy2(compiler, running)
            result = run([running, 'build', source, '-o', running])
            assert result.returncode == 0, (result.stdout, result.stderr)
            result = run([running])
            assert result.returncode == 0 and result.stdout == b'own ELF\n'
        assert not marker.exists()
        assert not list(work.glob('bitc.*')), 'compiler temporary files were not removed'
        assert not list(work.glob('*.bitc.*'))
    print('own Linux build: default/explicit path, no helpers, deterministic bytes, executable mode and atomic output passed')


if __name__ == '__main__':
    main()
