#!/usr/bin/env python3
"""Exercise a long local alias chain without recursion or runaway compilation."""
import argparse
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--write-source', type=Path)
    args = parser.parse_args()
    length = 1200
    lines = ['fn alias_depth(num n) {', 'string a0 = "alias-{n}";']
    lines.extend(f'string a{i} = a{i-1};' for i in range(1, length + 1))
    lines += [f'return a{length};', '}', 'host {',
              'string value = alias_depth(term >> pid);',
              'if not (value >> starts("alias-")) { print("wrong alias"); }',
              'print("long alias chain works");', '}']
    program = '\n'.join(lines) + '\n'
    if args.write_source:
        args.write_source.write_text(program)
        return
    with tempfile.TemporaryDirectory(prefix='bit-alias-depth-') as folder:
        source = Path(folder) / 'long_aliases.bit'
        source.write_text(program)
        result = subprocess.run([str(args.compiler.resolve()), 'run', str(source)], cwd=ROOT,
                                capture_output=True, text=True, timeout=45)
        if result.returncode or result.stdout.strip() != 'long alias chain works':
            raise RuntimeError(f'long alias chain: exit={result.returncode}, '
                               f'out={result.stdout!r}, err={result.stderr!r}')
        # Force the indexed path with escaped values, mutable aliases and a
        # nested scope, then verify that an owned value survives the scope.
        filler = "\n".join(f"num padding{i} = {i};" for i in range(70))
        program = "\n".join([
            "host {", "mas saved = (string);", filler,
            'string original = "kept-{term >> pid}";',
            "string alias = original;", "do(saved >> add(alias));",
            'do(alias >> ch("changed"));',
            "if true {", 'string inner = "inside-{term >> pid}";',
            'if not (inner >> starts("inside-")) { print("nested error"); }', "}",
            'if not ((saved >> get(0, "")) >> starts("kept-")) { print("escaped error"); }',
            'if alias != "changed" { print("mutation error"); }',
            'print("indexed aliases work");', "}"])
        source.write_text(program + "\n")
        result = subprocess.run([str(args.compiler.resolve()), 'run', str(source)], cwd=ROOT,
                                capture_output=True, text=True, timeout=45)
        if result.returncode or result.stdout.strip() != 'indexed aliases work':
            raise RuntimeError(f'indexed aliases: exit={result.returncode}, '
                               f'out={result.stdout!r}, err={result.stderr!r}')
    print(f'{length} local aliases and indexed escapes compile and run')


if __name__ == '__main__':
    main()
