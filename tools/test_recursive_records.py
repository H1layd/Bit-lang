#!/usr/bin/env python3
"""Exercise recursive records through the host compiler on every native target."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
EXE = ".exe" if os.name == "nt" else ""

# One of these fields may be empty even when a nested value is present.
NESTED = """record Node:
    mb(mas(Node)) children;
    map(mb(Node)) named;
host {
    mas items = (Node);
    map named = (mb(Node));
    Node parent = Node(items, named);
    map fields = (mb(Node));
    Node leaf = Node(none, fields);
    do(items >> add(leaf));
    do(named >> set("child", leaf));
    print(parent >> children >> get >> sz);
    print(parent >> named >> get("child") >> get >> children >> has);
}
"""
# A previously visited, completed record is not an active cycle.
DIAMOND = """record Top:
    Left a;
    Right b;
record Left:
    Leaf common;
record Right:
    Leaf common;
record Leaf:
    num value;
host { print(Top(Left(Leaf(1)), Right(Leaf(2))) >> b >> common >> value); }
"""
INVALID = [
    ("self", "record Loop:\n    Loop parent;", 2, "recursive field Loop.parent"),
    ("cycle", "record A:\n    map(A) can_end;\n    B child;\nrecord B:\n    C child;\n"
              "record C:\n    A again;", 7, "recursive field C.again"),
    ("unknown", "record A:\n    mas(mb(Missing)) children;", 2,
     "unknown record field type Missing"),
    ("duplicate", "record A:\n    map(A) entries;\nrecord A:\n    num n;", 3,
     "record name A is already taken"),
    ("mismatch", "record Json:\n    mas(Json) items;\nmas other = (string);\n"
                 "Json invalid = Json(other);", 4, "field items: expected mas of Json"),
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / ("bitc" + EXE))
    compiler = parser.parse_args().compiler.resolve()
    env = dict(os.environ, BIT_NO_UPDATE_CHECK="1", BIT_LINKER="own")
    with tempfile.TemporaryDirectory(prefix="bit recursive records ") as folder:
        work = Path(folder)

        def build(name, source):
            binary = work / (name + EXE)
            result = subprocess.run([compiler, "build", source, "-o", binary],
                                    cwd=work, env=env, capture_output=True,
                                    encoding="utf-8", timeout=60)
            return result, binary

        for name, text, expected in [
            ("tree", None, "leaf-42\n"),
            ("nested", NESTED, "1\nfalse\n"),
            ("diamond", DIAMOND, "2\n"),
        ]:
            source = ROOT / "tests/rt/recursive_records.bit"
            if text is not None:
                source = work / (name + ".bit")
                source.write_text(text, encoding="utf-8")
            result, binary = build(name, source)
            if result.returncode:
                raise AssertionError((name, result.stdout, result.stderr))
            # 'bitc run' is unavailable on Windows; execute the host image directly.
            run = subprocess.run([binary], cwd=work, env=env, capture_output=True,
                                 encoding="utf-8", timeout=30)
            if run.returncode or run.stdout != expected or run.stderr:
                raise AssertionError((name, run.returncode, run.stdout, run.stderr))

        for name, text, line, message in INVALID:
            source = work / (name + ".bit")
            source.write_text(text + "\nhost {}\n", encoding="utf-8")
            result, binary = build(name, source)
            output = result.stdout + result.stderr
            if (result.returncode != 1 or binary.exists() or message not in output
                    or f"line {line}:" not in output):
                raise AssertionError((name, result.returncode, output))
    print("Recursive records: 3 native programs and 5 expected diagnostics passed")


if __name__ == "__main__":
    main()
