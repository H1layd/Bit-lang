#!/usr/bin/env python3
"""Check nibble packages against the offline index in tests/nibble."""
import argparse
import json
import shlex
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
GREET_11 = 'greet 1.1.0 ../src 2222222222222222222222222222222222222222 greet-1.1'
MAIN = 'use mathy;\nuse greet;\n\nhost {\n    print(mathy.twice(21));\n    print(mathy.hi());\n    print(greet.hello("мир"));\n}\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    args = parser.parse_args()
    bitc = str(args.compiler.resolve())
    with tempfile.TemporaryDirectory(prefix='bit-nibble-') as folder:
        work = Path(folder)
        project = work / 'проект с пробелом'
        nested = project / 'src'
        nested.mkdir(parents=True)
        env = dict(os.environ, BIT_HOME=str(work / 'home'), BIT_NIBBLE_INDEX=str(ROOT / 'tests/nibble/index'))

        def bit(*cmd, ok=True, cwd=project):
            # Native Windows supports build; its CLI intentionally rejects run.
            # Exercise the same package compilation and output through an exe.
            program = None
            if os.name == 'nt' and cmd[0] == 'run':
                program = work / 'nibble-run.exe'
                cmd = ('build', cmd[1], '-o', str(program))
            r = subprocess.run([bitc, *cmd], cwd=cwd, env=env, capture_output=True, text=True,
                               encoding='utf-8', errors='replace')
            if program is not None and not r.returncode:
                r = subprocess.run([str(program)], cwd=cwd, env=env, capture_output=True,
                                   encoding='utf-8', errors='replace')
            out = (r.stdout + r.stderr).strip()
            if ok and r.returncode:
                raise RuntimeError(f'{cmd}: rc={r.returncode}\n{out}')
            if not ok and not r.returncode:
                raise RuntimeError(f'{cmd}: expected command to fail\n{out}')
            return out

        def expect(cond, what):
            if not cond:
                raise RuntimeError(what)

        expect(bit('search') == 'greet 2.0.0\nmathy 0.3.0\nstrict 0.1.0', 'search')
        expect(bit('search', 'ma') == 'mathy 0.3.0', 'search ma')
        out = bit('add', 'mathy')
        expect('Installed mathy@0.3.0' in out and 'Installed greet@1.1.0' in out, out)
        expect('Size      ' in out and 'Released  ' in out and 'Source    ' in out, out)
        lock = (project / 'bit.lock').read_text(encoding='utf-8')
        expect(GREET_11 in lock, 'lock: ' + lock)
        expect((project / 'bit.deps').read_text(encoding='utf-8') == 'mathy\n', 'deps')
        (nested / 'main.bit').write_text(MAIN, encoding='utf-8')
        want = '42\nпривет, mathy (greet 1.1)\nпривет, мир (greet 1.1)'
        expect(bit('run', 'src/main.bit') == want, 'run')

        shutil.rmtree(work / 'home')
        expect(bit('run', 'src/main.bit') == want, 'run downloads missing packages')
        out = bit('add', 'mathy')
        expect('Already installed mathy@0.3.0' in out and 'greet@' not in out, out)
        expect((project / 'bit.lock').read_text(encoding='utf-8') == lock, 'lock is reproducible')

        # A targeted update may name a transitive package, but not a typo.
        expect('Already installed greet@1.1.0' in bit('update', 'greet'), 'transitive update')
        typo_project = work / 'misspelled update'
        typo_project.mkdir()
        preserved = {typo_project / name: b'# keep this comment\n' + (project / name).read_bytes()
                     for name in ('bit.deps', 'bit.lock')}
        for f, data in preserved.items():
            f.write_bytes(data)
        out = bit('update', 'grete', ok=False, cwd=typo_project)
        expect('package grete is not in this project' in out, out)
        expect(all(f.read_bytes() == data for f, data in preserved.items()), 'failed update modified files')

        # mathy requires greet 1.x. A bare direct request allows it, in either
        # order, even though the newest overall index entry is greet 2.0.0.
        for first, second in [('mathy', 'greet'), ('greet', 'mathy')]:
            both = work / ('first-' + first)
            both.mkdir()
            bit('add', first, cwd=both)
            bit('add', second, cwd=both)
            for args in [(), ('update',), ('update', 'greet')]:
                if args:
                    bit(*args, cwd=both)
                saved = (both / 'bit.lock').read_text(encoding='utf-8')
                expect(saved.splitlines().count(GREET_11) == 1, saved)
            out = bit('add', 'greet', '2', ok=False, cwd=both)
            expect('version conflict for greet' in out and 'mathy' in out, out)
            expect((both / 'bit.lock').read_text(encoding='utf-8') == saved, 'conflict changed lock')
            bit('remove', 'mathy', cwd=both)
            bit('update', 'greet', cwd=both)
            expect('greet 2.0.0' in (both / 'bit.lock').read_text(encoding='utf-8'), 'stale constraint')

        # Promoting a transitive package must not silently update a valid pin.
        promoted = work / 'promoted'
        promoted.mkdir()
        bit('add', 'greet', '1.0', cwd=promoted)
        bit('add', 'mathy', cwd=promoted)
        bit('remove', 'greet', cwd=promoted)
        out = bit('add', 'greet', cwd=promoted)
        expect('Already installed greet@1.0.0' in out and '1.0.0 -> 1.1.0' in out, out)
        expect('Updated greet@1.1.0' in bit('update', 'greet', cwd=promoted), 'compatible update')
        out = bit('add', 'greet', cwd=promoted)
        expect('bitc update greet' not in out, out)

        out = bit('add', 'strict', ok=False)
        expect('version conflict for greet' in out, out)
        expect((project / 'bit.deps').read_text(encoding='utf-8') == 'mathy\n', 'failed add keeps deps')

        out = bit('add', 'greet', '1.0')
        expect('Updated greet@1.0.0' in out and 'mathy@' not in out, out)
        expect('(greet 1.0)' in bit('run', 'src/main.bit'), 'pinned version is used')
        out = bit('update', 'greet')
        expect('Already installed greet@1.0.0' in out and 'mathy@' not in out, out)
        out = bit('add', 'greet', '1')
        expect('Updated greet@1.1.0' in out and 'mathy@' not in out, out)
        expect('Removed direct dependency greet' in bit('remove', 'greet'), 'remove keeps nested dep')
        expect(bit('remove', 'mathy') == 'No packages installed', 'remove last')
        expect((project / 'bit.lock').read_text(encoding='utf-8') == '', 'empty lock')

        for cmd, text in [(('add', 'Bad'), 'bad package name'), (('add', 'zzz'), 'not found in the index'),
                          (('add', 'greet', '9'), 'has no version 9'), (('add', 'greet', 'x.1'), 'bad version'),
                          (('remove', 'zzz'), 'is not in')]:
            out = bit(*cmd, ok=False)
            expect(text in out, f'{cmd}: {out}')

        out = bit('run', 'src/main.bit', ok=False)
        expect('package mathy is not in' in out, out)
        (project / 'bit.lock').write_text(GREET_11.replace('2222', 'zz22', 1) + '\n', encoding='utf-8')
        (nested / 'one.bit').write_text('use greet;\nhost {\n    print(greet.hello("x"));\n}\n', encoding='utf-8')
        out = bit('run', 'src/one.bit', ok=False)
        expect('broken bit.lock line' in out, out)
        (project / 'bit.lock').unlink()
        out = bit('run', 'src/one.bit', ok=False)
        expect('no bit.lock' in out, out)
        (nested / 'two.bit').write_text('use date-time;\nhost { }\n', encoding='utf-8')
        out = bit('run', 'src/two.bit', ok=False)
        expect('a package with a hyphen needs a name' in out, out)

        bit('add', 'greet', '1.0')
        stale = next((work / 'home/nibble/greet').glob('1.0.0-*'))
        (stale / '.ok').unlink()
        (stale / 'lib.bit').write_text('сломано', encoding='utf-8')
        expect('(greet 1.0)' in bit('run', 'src/one.bit'), 'half-written cache is downloaded again')

        # Both index sources and package subdirectories may contain spaces.
        # Existing unquoted records are covered above and must stay byte-for-byte stable.
        spaced_source = work / ('источник с пробелом' if os.name == 'nt' else 'источник "quoted" \\ folder')
        shutil.copytree(ROOT / 'tests/nibble/src', spaced_source)
        shutil.copytree(spaced_source / 'greet-1.0', spaced_source / 'package with space')
        spaced_index = work / 'index with spaces'
        spaced_index.mkdir()
        quote = lambda value: json.dumps(str(value), ensure_ascii=False)
        (spaced_index / 'greet').write_text(
            '1.0.0 ' + quote(spaced_source) + ' ' + '1' * 40 + ' ' + quote('package with space') + '\n', encoding='utf-8')
        env['BIT_NIBBLE_INDEX'] = str(spaced_index)
        spaced_project = work / 'quoted-lock-project'
        spaced_project.mkdir()
        bit('add', 'greet', '1.0', cwd=spaced_project)
        encoded_lock = (spaced_project / 'bit.lock').read_text(encoding='utf-8')
        fields = shlex.split(encoded_lock)
        expect(fields == ['greet', '1.0.0', str(spaced_source), '1' * 40, 'package with space'], encoded_lock)
        (spaced_project / 'main.bit').write_text('use greet;\nhost { print(greet.hello("spaces")); }\n', encoding='utf-8')
        shutil.rmtree(work / 'home')
        expect('greet 1.0' in bit('run', 'main.bit', cwd=spaced_project), 'quoted lock restores cache')
        bit('update', cwd=spaced_project)
        expect((spaced_project / 'bit.lock').read_text(encoding='utf-8') == encoded_lock, 'quoted lock is reproducible')
        (spaced_index / 'greet').write_text('1.0.0 "unterminated source\n', encoding='utf-8')
        expect('quotes' in bit('update', cwd=spaced_project, ok=False), 'reject unterminated field')
        env['BIT_NIBBLE_INDEX'] = str(ROOT / 'tests/nibble/index')

        bad_index = work / 'index'
        shutil.copytree(ROOT / 'tests/nibble/index', bad_index)
        (bad_index / 'greet').write_text('1.0.0 ../../escape 1111111111111111111111111111111111111111 ../x\n', encoding='utf-8')
        env['BIT_NIBBLE_INDEX'] = str(bad_index)
        out = bit('update', ok=False)
        expect('broken path' in out, out)
    print('nibble: packages, lock, cache and errors checked')


if __name__ == '__main__':
    main()
