#!/usr/bin/env python3
"""Exercise machine diagnostics through the native compiler CLI only."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
OPT = "--diagnostics=json"
EXE = ".exe" if os.name == "nt" else ""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / ("bitc" + EXE))
    compiler = parser.parse_args().compiler.resolve()
    with tempfile.TemporaryDirectory(prefix="bit diagnostics ") as folder:
        work = Path(folder).resolve()
        env = dict(os.environ, BIT_HOME=str(work / "home"), BIT_NO_UPDATE_CHECK="1",
                   BIT_LINKER="own", PATH="")
        target = work / ("output" + EXE)
        target.write_bytes(b"untouched")

        def run(*args):
            return subprocess.run([compiler, *args], cwd=work, capture_output=True,
                                  env=env, encoding="utf-8", timeout=60)

        def diagnostic(result, code, name, line, col, contains):
            assert result.returncode == 1 and not result.stdout, result
            assert result.stderr.endswith("\n") and result.stderr.count("\n") == 1, result
            data = json.loads(result.stderr)
            assert set(data) == {"code", "file", "line", "column", "message"}, data
            assert (data["code"], data["file"], data["line"], data["column"]) == (
                code, name, line, col), data
            assert contains in data["message"], data
            assert target.read_bytes() == b"untouched", "failed build replaced output"
            return data

        def reject(source, code, line, col, contains, name="input.bit"):
            (work / name).write_bytes(source.encode("utf-8"))
            result = run("build", name, OPT, "-o", target)
            return diagnostic(result, code, name, line, col, contains)

        reject("host {\n    num n = ;\n}\n", "E_PARSE", 2, 13, "expected a value")
        reject("host {\n    num n = 1  # note\n}\n", "E_PARSE", 2, 14, "missing ';'")
        reject("host {\n", "E_PARSE", 2, 1, "missing closing")
        reject("host {\n\tprint(пусто);\n}\n", "E_NAME", 2, 8, "пусто")
        reject('host { print("я🌲"); num n = @; }', "E_LEX", 1, 29, "unexpected")
        reject('host { num x = "строка"; }', "E_SEMANTIC", 1, 16, "expected num")
        reject('host { print("слово { missing }"); }', "E_NAME", 1, 23, "missing")
        escaped = r'host { print("a\n{{x}} { 1 } and { missing }"); }'
        reject(escaped, "E_NAME", 1, escaped.index("missing") + 1, "missing")
        reject("host { print(4 + missing); }", "E_NAME", 1, 18, "missing")
        reject("host {\n  print(42 +\n        missing);\n}\n",
               "E_NAME", 3, 9, "missing")
        rhs = 'host { print("я🌲: {42 + missing}"); }'
        reject(rhs, "E_NAME", 1, rhs.index("missing") + 1, "missing")
        # A successful fast RHS lookup must restore the enclosing operator's token.
        wrong_type = "host { bool flag = true; print(4 + flag); }"
        reject(wrong_type, "E_SEMANTIC", 1, wrong_type.index("+") + 1, "only with numbers")
        reject('host { print("a" + 1); }', "E_SEMANTIC", 1, 18, '"text {x}"')
        reject('host { print("oops); }', "E_LEX", 1, 14, 'missing quote "')
        reject('host { num n = 0x; }', "E_LEX", 1, 16, "hexadecimal")
        reject('use "absent.bit";\nhost { }', "E_IMPORT", 1, 1, "cannot open module")
        for eol in ("\n", "\r\n", "\r"):
            reject(eol.join(("host { # comment", "  print(unknown);", "}")),
                   "E_NAME", 2, 9, "unknown")
        reject("host {\r  # comment\r\n  num x = @;\n}", "E_LEX", 3, 11,
               "unexpected character")
        reject('', "E_SEMANTIC", 1, None, "no host")
        reject("record Loop:\n    Loop parent;\nhost {}\n", "E_SEMANTIC", 2, 5,
               "recursive field Loop.parent", "cycle.bit")
        reject("record Root:\n    mas(Missing) nodes;\nhost {}\n", "E_SEMANTIC", 2, 5,
               "unknown record field type Missing", "unresolved.bit")
        diagnostic(run("inspect", OPT, "cycle.bit"), "E_SEMANTIC", "cycle.bit", 2, 5,
                   "recursive field Loop.parent")
        if os.name != "nt":
            reject("host { @ }", "E_LEX", 1, 8, "unexpected", 'a"b\\c\td\n.bit')

        # One nested module after another: the location belongs to leaf.bit.
        (work / "app.bit").write_text('use "lib.bit";\nhost { do(run()); }\n', encoding="utf-8")
        (work / "lib.bit").write_text('use "leaf.bit";\n', encoding="utf-8")
        leaf = work / "leaf.bit"
        for text, code, column, hint in (
            ("fn run() {\n  num x = ;\n}\n", "E_PARSE", 11, "expected a value"),
            ("fn run() {\n  print(no_such);\n}\n", "E_NAME", 9, "no_such"),
            ("fn run() {\n  num x = @;\n}\n", "E_LEX", 11, "unexpected character"),
        ):
            leaf.write_text(text, encoding="utf-8")
            result = run("asm", OPT, "app.bit")
            diagnostic(result, code, leaf.as_posix(), 2, column, hint)

        diagnostic(run("build", OPT), "E_CLI", None, None, None, "source file")
        diagnostic(run("build", "missing.bit", OPT), "E_IO", "missing.bit", None, None,
                   "cannot open")
        diagnostic(run("build", "missing.bit", "--invalid", OPT), "E_CLI",
                   "missing.bit", None, None, "unknown flag")
        diagnostic(run("build", "missing.bit", OPT, OPT), "E_CLI", None, None, None,
                   "duplicate")
        bad = work / "bad.bit"
        bad.write_text("host {\n  num x = ;\n}\n", encoding="utf-8")
        plain = run("build", "bad.bit")
        assert plain.returncode == 1 and not plain.stderr, plain
        assert plain.stdout == ("Error in bad.bit, line 2:\n  2 | num x = ;\n"
                                "  expected a value, found ';'\n"), plain
        if os.name != "nt":
            diagnostic(run("run", "bad.bit", OPT), "E_PARSE", "bad.bit", 2, 11,
                       "expected a value")
        good = work / "good.bit"
        good.write_text('host { print("ok"); }\n', encoding="utf-8")
        for system in ("linux", "windows"):
            for command in ("build", "asm", "run", "inspect"):
                output = ("-o", target) if command == "build" else ()
                diagnostic(run(command, "good.bit", OPT, "--os", system, "--arch", "arm64", *output),
                           "E_CLI", "good.bit", None, None, f"unsupported target {system}/arm64")
        diagnostic(run("build", "good.bit", OPT, "--dll", "--export", "score", "--arch",
                       "arm64", "-o", target), "E_CLI", "good.bit", None, None,
                   "unsupported target windows/arm64")
        diagnostic(run("asm", "good.bit", OPT, "--dll", "--export", "score", "--arch", "mips"),
                   "E_CLI", "good.bit", None, None, "unknown architecture mips")
        plain = run("asm", "good.bit")
        machine = run("asm", "good.bit", OPT)
        assert plain.returncode == machine.returncode == 0 and not machine.stderr, machine
        assert plain.stdout == machine.stdout and machine.stdout, "assembly changed"
        assert run("build", "good.bit", "--diagnostics=nonsense").returncode == 1
        result = run("build", OPT, "good.bit", "-o", target)
        assert result.returncode == 0 and not result.stderr and target.read_bytes() != b"untouched", result
        if os.name != "nt":
            result = run("build", "good.bit", "-o", OPT)
            assert result.returncode == 0 and (work / OPT).is_file(), result
            good.write_text('host { print(term >> args >> get(0, "missing")); }\n', encoding="utf-8")
            result = run("run", "good.bit", "--", OPT)
            assert result.returncode == 0 and result.stdout == OPT + "\n", result
    print("JSON diagnostics: schema, positions, imports, escaping, CLI and human output passed")


if __name__ == "__main__":
    main()
