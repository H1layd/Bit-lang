#!/usr/bin/env python3
"""Check `bitc plus` / `bitc minus` in a sandbox: plugins are added, used, listed and removed.

A copy of the compiler sources and a private BIT_HOME are used, so nothing real is changed.
Runs on macOS and Linux (native Windows cannot run programs through `bitc run`).
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ["bitc.bit", "version.bit", "release.bit", "plugins.bit", "official", "backend"]
PROGRAM = """host {
    print("{popcount(255)} {popcount(0)} {popcount(32767)}");
    print("{rotl(1, 3)} {rotr(8, 3)} {rotl(5, 0)}");
    num a = cycles();
    num b = cycles();
    print("cycles ok: {b >= a and a > 0}");
}
"""
WANT = "8 0 15\n8 1 5\ncycles ok: true"


def current_release():
    text = (ROOT / "release.bit").read_text(encoding="utf-8")
    return text.split('return "')[1].split('"')[0]


def fail(message):
    print("plugin test FAILED:", message)
    sys.exit(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "bitc")
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix="bit plugins ") as folder:
        work = Path(folder)
        home, tree = work / "home", work / "source tree"
        (home / "bin").mkdir(parents=True)
        tree.mkdir()
        for name in SOURCES:
            source = ROOT / name
            if source.is_dir():
                shutil.copytree(source, tree / name)
            else:
                shutil.copy2(source, tree / name)
        shutil.copy2(compiler, home / "bin" / "bitc")
        bitc = str(home / "bin" / "bitc")
        env = dict(os.environ, BIT_HOME=str(home), BIT_SOURCE=str(tree))
        program = work / "use.bit"
        program.write_text(PROGRAM, encoding="utf-8")

        def bit(*cmd, ok=True, stdin=None):
            r = subprocess.run([bitc, *cmd], env=env, capture_output=True, text=True, input=stdin, timeout=900)
            text = (r.stdout + r.stderr).strip()
            if (r.returncode == 0) != ok:
                fail(f"bitc {' '.join(cmd)} -> exit {r.returncode}: {text}")
            return text

        def expect(cond, what):
            if not cond:
                fail(what)

        expect(bit("plus") == "no plugins", "starts empty")
        expect("does not exist" in bit("run", str(program), ok=False), "functions are missing before plus")

        bits, cycles = ROOT / "examples/plugins/bits.bit", ROOT / "examples/plugins/cycles.bit"
        out = bit("plus", str(bits), stdin="wrong\n", ok=False)
        expect("cancelled" in out and bit("plus") == "no plugins", "a wrong confirmation changes nothing: " + out)
        out = bit("plus", str(bits), "--yes")
        expect("sha256" in out and "plugin bits installed" in out, out)
        expect("plugin cycles installed" in bit("plus", str(cycles), "--yes"), "second plugin")
        listed = bit("plus").splitlines()
        expect(len(listed) == 2 and listed[0].startswith("bits ") and listed[1].startswith("cycles "), str(listed))
        expect(bit("run", str(program)) == WANT, "plugins work")
        expect((home / "bin" / "bitc.old").exists(), "the previous compiler is kept")

        broken = work / "broken.bit"
        broken.write_text("fn names() { return 5; }\n", encoding="utf-8")
        out = bit("plus", str(broken), "--yes", ok=False)
        expect(bit("plus").splitlines() == listed, "a broken plugin does not change the list: " + out)
        expect(bit("run", str(program)) == WANT, "the compiler still works after a broken plugin")
        bit("plus", str(work / "Bad Name.bit"), "--yes", ok=False)
        bit("plus", str(work / "missing.bit"), "--yes", ok=False)

        expect("removed" in bit("minus", "bits"), "minus")
        expect(bit("plus").splitlines() == [listed[1]], "only cycles is left")
        expect("does not exist" in bit("run", str(program), ok=False), "removed functions are gone")
        bit("minus", "bits", ok=False)

        # a plugin that replaces a function of the compiler itself
        banner = ROOT / "examples/plugins/banner.bit"
        expect("replaces usage" in bit("plus", "--diff", str(banner)), "--diff shows what is replaced")
        expect("plugin banner installed" in bit("plus", str(banner), "--yes"), "patch plugin installs")
        shown = bit(ok=False)
        expect(shown.startswith("hello from the banner plugin") and "bitc — compiler for the bit language" in shown, shown)
        again = work / "second.bit"
        again.write_text('# patches: usage\n# compiler: ' + current_release() + '\nfn usage() { }\n', encoding="utf-8")
        expect("two plugins replace usage" in bit("plus", str(again), "--yes", ok=False), "two patches of one function")
        old = work / "oldver.bit"
        old.write_text("# patches: usage\n# compiler: 9.9.9\nfn usage() { }\n", encoding="utf-8")
        expect("is made for compiler 9.9.9" in bit("plus", str(old), "--yes", ok=False), "wrong compiler version")
        ghost = work / "ghost.bit"
        ghost.write_text('# patches: no_such_function\n# compiler: ' + current_release() + '\nfn no_such_function() { }\n', encoding="utf-8")
        expect("no function no_such_function" in bit("plus", str(ghost), "--yes", ok=False), "a function that does not exist")
        expect("hello from the banner plugin" in bit(ok=False), "failed installs change nothing")
        listed_now = bit("plus")
        same_name = work / "banner.bit"
        same_name.write_text("# patches: usage\n# compiler: " + current_release() + "\nfn usage() { return 1 +; }\n", encoding="utf-8")
        bit("plus", str(same_name), "--yes", ok=False)
        expect(bit("plus") == listed_now, "a failed re-install keeps the old plugin and its sha")
        expect("hello from the banner plugin" in bit(ok=False), "the old plugin still works after a failed re-install")
        left = sorted(item.name for item in (tree / "plugins").iterdir())
        expect(left == ["banner.bit", "cycles.bit", "list"], "no leftover files: " + str(left))
        expect("removed" in bit("minus", "banner"), "minus removes a patch")
        expect("hello from the banner plugin" not in bit(ok=False), "the original function is back")

        # the official ui plugin carries the window and drawing runtime that the compiler core does not
        window = work / "window.bit"
        window.write_text('host { window w = ui_window("t", 100, 100); do(w >> close); }\n', encoding="utf-8")
        targets = [("windows", "x86_64"), ("macos", "arm64"), ("macos", "x86_64")]
        for target, arch in targets:
            out = bit("build", str(window), "--os", target, "--arch", arch, "-o", str(work / "w.out"), ok=False)
            expect("add the ui plugin with: bitc plus ui" in out, "windows need the ui plugin on " + target + ": " + out)
        out = bit("plus", "--diff", "ui")
        expect("plugin ui: module" in out, out)
        expect("plugin ui installed" in bit("plus", "ui", "--yes"), "official ui plugin installs by name")
        for target, arch in targets:
            result = work / ("w-" + target + "-" + arch)
            bit("build", str(window), "--os", target, "--arch", arch, "-o", str(result))
            expect(result.exists() or result.with_suffix(".exe").exists(), "window program builds with the ui plugin on " + target)
        expect("removed" in bit("minus", "ui"), "ui plugin can be removed")
    print("plugins: plus, minus, patches, official ui, listing, confirmation and rollback checked")


if __name__ == "__main__":
    main()
