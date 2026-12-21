#!/usr/bin/env python3
"""Exercise real bitc inspect in isolated projects; never run the programs."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path,
                        default=ROOT / ("bitc.exe" if os.name == "nt" else "bitc"))
    compiler = parser.parse_args().compiler.resolve()
    with tempfile.TemporaryDirectory(prefix="bit inspect ") as folder:
        root = Path(folder)
        home = root / "empty home"
        home.mkdir()
        original_env = dict(os.environ)
        for key in ("BIT_SOURCE", "BIT_UPGRADE_SOURCE", "BIT_RELEASE_FIXTURE",
                    "BIT_RELEASE_SOURCE", "BIT_NO_UPDATE_CHECK", "CI"):
            original_env.pop(key, None)
        env = dict(original_env, BIT_HOME=str(home), HOME=str(home), USERPROFILE=str(home),
                   BIT_UPDATE_CHECK="1", PATH="", BIT_LINKER="own", BIT_PLAIN="1")
        env["BIT_NIBBLE_INDEX"] = str(root / "index")
        primary = root / "app.bit"

        def contents():
            return {p.relative_to(root): p.read_bytes() if p.is_file() else None
                    for p in root.rglob("*")}

        def inspect(source, *flags, ok=True):
            primary.write_text(source, encoding="utf-8")
            before = contents()
            result = subprocess.run([compiler, "inspect", primary.name, *flags],
                                    env=env, cwd=root, text=True, capture_output=True,
                                    timeout=60, encoding="utf-8")
            output = result.stdout + result.stderr
            assert (result.returncode == 0) == ok, (source, output)
            assert contents() == before, "inspect changed the project, cache or home"
            return output

        def summary(text, name):
            matches = [line.split("]: ", 1)[1] for line in text.splitlines()
                       if line.startswith(name + " [") and "]: " in line]
            assert len(matches) == 1, (name, text)
            return set(matches[0].split(", ")) if matches[0] != "none inferred" else set()

        # Graph edges use resolved instances, not raw strings or matching names.
        (root / "store.bit").write_text(
            'fn load() { file f = "should-not-exist"; return f >> read; }\n'
            'fn echo(string v) { print(v); }\n', encoding="utf-8")
        graph = '''use "store.bit" as store;
fn first(bool b) { if b { do(second()); } }
fn second() { do(first(false)); do(store.load()); }
fn unused() { do(term >> env("NO", "WRITE")); }
fn never(all x) { print(x); }
fn read(num x) { return x; }
fn fake() { # do(term >> fail("not executed"));
    return "file >> read; term >> env";
}
host {
    do(first(true));
    do("hi" >> echo);
    file sentinel = "inspect-must-not-run";
    do(sentinel >> write("no"));
}
'''
        result = inspect(graph)
        assert not summary(result, "read(num)") and summary(result, "fake") <= {"alloc"}, result
        assert {"file", "term", "alloc", "fail"} <= summary(result, "program"), result
        assert "env" not in summary(result, "program")
        assert "env" in summary(result, "unused")
        assert "file" in summary(result, "first(bool)") and "file" in summary(result, "second")
        assert "first(bool) -> second -> store.load -> file.read" in result, result
        assert "store.echo(string) -> print" in result and "Not instantiated: never" in result
        assert "Unknown call sites: 0" in result
        assert result == inspect(graph), "unstable effect paths"
        assert not (root / "inspect-must-not-run").exists()

        handler = inspect('''
fn load() { file f = "missing"; return f >> read; }
fn safe() { recover { do(load()); } else { print("caught"); } }
fn escape() { recover { do(term >> fail("inner")); } else { do(term >> fail("outer")); } }
host { do(safe()); }
''')
        assert {"file", "alloc", "term"} <= summary(handler, "safe")
        assert "fail" not in summary(handler, "safe") | summary(handler, "host"), handler
        assert "fail" in summary(handler, "escape") and "fail" in summary(handler, "load")

        refs = inspect('''
fn box(num v) { mb(num) result = v; return result; }
fn format(num n) { return "item {n}"; }
fn make(num n) { return x -> n + x + (os >> clock); }
fn indirect(all f) { return f(1); }
host { all closure = make(7); print(indirect(closure)); }
''')
        assert "alloc" in summary(refs, "box(num)")
        assert "alloc" in summary(refs, "format(num)")
        assert "alloc" in summary(refs, "make(num)") and "time" not in summary(refs, "make(num)")
        assert {"time", "any", "state"} <= summary(refs, "host"), refs
        assert "indirect call f" in refs and "Unknown call sites: 1" in refs, refs

        all_effects = '''
num global = 1;
fn change() { do(global >> ch(42)); }
fn typed() { bytes data = mem >> take(8); do(data >> free); }
fn op() { num v = os >> call("lib!abs", -1); }
fn child() { string response = "do not execute" >> shell; }
fn visit() { string reply = "https://example.invalid/" >> fetch; }
host {
    thread worker { do(change()); print(os >> now); }
    do(worker >> wait);
    string value = term >> env("HOME");
    file sentinel = "sentinel"; do(sentinel >> write("never"));
    print(random >> get(1, 5));
    do(typed()); do(op()); do(child()); do(visit());
}
'''
        effects = inspect(all_effects)
        assert summary(effects, "program") == {
            "alloc", "file", "net", "proc", "mem", "state", "term", "env", "time",
            "random", "sync", "fail", "any"}, effects
        assert "global write global" in effects
        assert "sys.oscall" in effects and "Unknown call sites: 2" in effects
        assert {"any", "mem"} <= summary(effects, "op")
        assert {"any", "proc"} <= summary(effects, "child")
        assert "any" not in summary(effects, "visit")
        # No toolchain or child execution is required even for non-host targets.
        for system, arch in (("macos", "arm64"), ("macos", "x86_64"),
                             ("linux", "x86_64"), ("windows", "x86_64")):
            alternate = inspect(all_effects, "--os", system, "--arch", arch)
            assert summary(alternate, "program") == summary(effects, "program"), alternate

        # No implicit package download, no compiler outputs and no swallowed diagnostics.
        (root / "bit.lock").write_text("missing 1.0.0 local " + "1" * 40 + " .\n", encoding="utf-8")
        refusal = inspect("use missing; host {}", ok=False)
        assert "read-only" in refusal and "not cached" in refusal, refusal
        assert "only for build" in inspect("host {}", "-o", "ignored", ok=False)
        assert "missing_name" in inspect("host { print(missing_name); }", ok=False)
        assert not list(home.iterdir()), "unexpected writable cache on inspect"
        package = root / "index" / "local"
        package.mkdir(parents=True)
        (package / "bit.pkg").write_text(
            "name missing\nversion 1.0.0\nentry lib.bit\nfiles lib.bit\n", encoding="utf-8")
        (package / "lib.bit").write_text(
            'fn read() { return term >> env("HOME"); }\n', encoding="utf-8")
        source = "use missing; string value = missing.read(); host {}"
        primary.write_text(source, encoding="utf-8")
        built = subprocess.run([compiler, "build", primary.name, "-o", "cache-build"],
                               env=dict(env, BIT_NO_UPDATE_CHECK="1"), cwd=root,
                               text=True, capture_output=True, timeout=60, encoding="utf-8")
        assert built.returncode == 0, (built.stdout, built.stderr)
        restored = inspect(source)
        assert "env" in summary(restored, "program") and "env" not in summary(restored, "host")
        assert "program -> missing.read -> env" in restored, restored
        assert re.search(r"Functions: [0-9]+; function/effect pairs: [0-9]+;", effects)

    print("inspect passed: read-only, modules, recursion, methods, recover, closures,")
    print("hidden allocation, unknown calls, all effect categories and four target configurations")


if __name__ == "__main__":
    main()
