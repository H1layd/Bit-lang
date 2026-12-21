#!/usr/bin/env python3
"""Exercise quoted index/lock fields through native nibble metadata commands."""
import argparse
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='bit nibble fields ') as folder:
        base = Path(folder)
        project = base / 'project space'
        project.mkdir()
        index = base / 'index space'
        index.mkdir()
        source = base / 'source space' / 'package space'
        shutil.copytree(ROOT / 'tests/nibble/src/greet-1.0', source)
        entry = '1.0.0 "../source space" ' + '1' * 40 + ' "package space"\n'
        (index / 'greet').write_text(entry, encoding='utf-8')
        home = base / 'home space'
        env = dict(os.environ, BIT_HOME=str(home), BIT_NIBBLE_INDEX=str(index))

        def bit(*command, ok=True):
            result = subprocess.run([str(args.compiler.resolve()), *command], cwd=project,
                                    env=env, capture_output=True, encoding='utf-8', errors='replace')
            if (result.returncode == 0) != ok:
                raise RuntimeError(f'{command}: {result.returncode}\n{result.stdout}\n{result.stderr}')
            return result

        bit('add', 'greet', '1.0')
        locked = (project / 'bit.lock').read_text(encoding='utf-8')
        expected = ['greet', '1.0.0', '../source space', '1' * 40, 'package space']
        if shlex.split(locked) != expected:
            raise RuntimeError(f'quoted fields did not round-trip: {locked!r}')
        shutil.rmtree(home)
        bit('update')
        def cached_entries():
            return set((home / 'nibble/greet').glob('1.0.0-*/lib.bit'))
        cached, = cached_entries()
        assert shlex.split((cached.parent / '.ok').read_text(encoding='utf-8'))[:5] == expected
        # A completion marker without provenance is not a ready entry.
        (cached.parent / '.ok').write_text('legacy marker', encoding='utf-8')
        bit('update')
        assert shlex.split((cached.parent / '.ok').read_text(encoding='utf-8'))[:5] == expected
        if not cached.is_file() or (project / 'bit.lock').read_text(encoding='utf-8') != locked:
            raise RuntimeError('quoted lock did not restore the cache reproducibly')
        absolute_source = str(base / 'source space')
        (index / 'greet').write_text('1.0.0 ' + json.dumps(absolute_source, ensure_ascii=False) +
                                   ' ' + '1' * 40 + ' "package space"\n', encoding='utf-8')
        bit('update')
        absolute_lock = (project / 'bit.lock').read_text(encoding='utf-8')
        if shlex.split(absolute_lock)[2] != absolute_source:
            raise RuntimeError('absolute source path did not round-trip')
        entries = cached_entries()
        assert len(entries) == 2 and cached in entries, entries
        absolute_cache, = entries - {cached}
        assert shlex.split((absolute_cache.parent / '.ok').read_text(encoding='utf-8'))[:5] == shlex.split(absolute_lock)
        another = base / 'source space' / 'another package'
        shutil.copytree(source, another)
        (index / 'greet').write_text(entry.replace('"package space"', '"another package"'), encoding='utf-8')
        bit('update')
        assert len(cached_entries()) == 3
        locked = (project / 'bit.lock').read_text(encoding='utf-8')
        (index / 'greet').write_text('1.0.0 "unterminated\n', encoding='utf-8')
        bit('update', ok=False)
        if (project / 'bit.lock').read_text(encoding='utf-8') != locked:
            raise RuntimeError('failed parsing changed the lock file')
    print('nibble: native quoted fields, cache restoration and invalid quoting passed')


if __name__ == '__main__':
    main()
