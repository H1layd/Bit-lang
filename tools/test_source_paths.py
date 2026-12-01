#!/usr/bin/env python3
"""Check relative/absolute module paths, spaces, and native path separators."""
import argparse
import json
from pathlib import Path
import os
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, required=True)
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit module paths ') as name:
        base = Path(name).resolve()
        library = base / 'library dir' / 'answer.bit'
        library.parent.mkdir()
        library.write_text('fn answer() { return 42; }\n', encoding='utf-8')
        project = base / 'project dir'
        source = project / 'nested dir' / 'main.bit'
        source.parent.mkdir(parents=True)
        other = base / 'unrelated cwd'
        other.mkdir()

        cases = []
        def check(imports, argument, cwd):
            lines = ['use ' + json.dumps(path, ensure_ascii=False) + ' as lib;' for path in imports]
            source.write_text('\n'.join(lines) + '\nhost { print(lib.answer()); }\n', encoding='utf-8')
            binary = base / ('program-' + str(len(cases)) + ('.exe' if os.name == 'nt' else ''))
            cases.append(argument)
            result = subprocess.run([str(compiler), 'build', str(argument), '-o', str(binary)], cwd=cwd,
                capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=90)
            if not result.returncode:
                result = subprocess.run([str(binary)], cwd=cwd, capture_output=True, text=True,
                    encoding='utf-8', errors='replace', timeout=90)
            if result.returncode or result.stdout != '42\n':
                raise AssertionError(f'{argument}: code {result.returncode}\n{result.stdout}{result.stderr}')

        relative = '../../library dir/answer.bit'
        check([relative, library.as_posix()], Path('nested dir/main.bit'), project)
        check([relative], source.as_posix(), other)
        if os.name == 'nt':
            check([str(library)], str(source), other)
            check([relative.replace('/', '\\')], str(source), other)
        else:
            literal = library.parent / 'literal\\name.bit'
            literal.write_text(library.read_text(encoding='utf-8'), encoding='utf-8')
            check(['../../library dir/literal\\name.bit'], source, other)
    print('native source paths: relative, absolute, spaces and separators passed')


if __name__ == '__main__':
    main()
