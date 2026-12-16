#!/usr/bin/env python3
"""Check that input bounds use the same numeric order at build and execution."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parent.parent
EXE = ".exe" if os.name == "nt" else ""
BITS = '''fn bits(dec value) {
    bytes raw = mem >> take(8);
    do(raw >> write(0, value, "f64", "little"));
    num value_bits = raw >> read(0);
    do(raw >> free);
    return value_bits >> hex(16);
}
'''
RETRY = "a number from 9 to 10 is needed, try again: "
RUNTIME = [
    (
        "scientific",
        BITS + '''host {
    dec low >> input(9e0:1e1);
    print(bits(low));
    dec high >> input(9e0:1e1);
    print(bits(high));
}
''',
        "8\n9\n11\n10\n",
        RETRY + "4022000000000000\n" + RETRY + "4024000000000000\n",
    ),
    (
        "typed-bounds",
        BITS + '''host {
    num whole >> input(0x9:10);
    print(whole);
    dec from_hex >> input(0x9:10.0);
    print(bits(from_hex));
    dec negative >> input(-1e1:-9e0);
    print(bits(negative));
    dec zero >> input(0.0:-0e42);
    print(bits(zero));
    dec rounded >> input(9007199254740993:9007199254740992.0);
    print(bits(rounded));
}
''',
        "9\n10\n-9\n-0\n9007199254740992\n",
        "9\n4024000000000000\nc022000000000000\n8000000000000000\n4340000000000000\n",
    ),
]
REJECT = [
    ("reverse-dec", "dec", "1e1:9e0"),
    ("reverse-num", "num", "10:0x9"),
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / ("bitc" + EXE))
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    env = dict(os.environ, BIT_NO_UPDATE_CHECK="1")
    env.setdefault("BIT_LINKER", "own")
    errors = []

    with tempfile.TemporaryDirectory(prefix="bit input bounds ") as name:
        work = Path(name)

        def run(command, data=None, timeout=120):
            return subprocess.run(
                command, cwd=work, env=env, input=data, capture_output=True,
                encoding="utf-8", timeout=timeout,
            )

        def build(name, source):
            source_path = work / (name + ".bit")
            source_path.write_text(source, encoding="utf-8")
            output = work / (name + EXE)
            result = run([str(compiler), "build", str(source_path), "-o", str(output)])
            return result, output

        for name, kind, bounds in REJECT:
            result, output = build(name, f"host {{ {kind} x >> input({bounds}); }}\n")
            expected = f"in input({bounds}) the start is greater than the end"
            if result.returncode == 0 or output.exists() or expected not in result.stdout + result.stderr:
                errors.append(f"{name}: expected build rejection; got {result}")
            else:
                print(f"{name}: rejected at build")

        for name, source, data, expected in RUNTIME:
            result, output = build(name, source)
            if result.returncode != 0 or not output.is_file():
                errors.append(f"{name}: expected successful build; got {result}")
                continue
            result = run([str(output)], data, timeout=15)
            if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
                errors.append(f"{name}: expected {expected!r}; got {result}")
            else:
                print(f"{name}: runtime output and exit matched")

    if errors:
        raise SystemExit("\n".join(errors))


if __name__ == "__main__":
    main()
