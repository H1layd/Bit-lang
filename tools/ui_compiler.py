#!/usr/bin/env python3
"""Build a compiler that has the official ui plugin and print its path (build/bitc-ui or build/bitc-ui.exe).

The tests that open windows or measure fonts need the plugin, because the compiler core does not
carry the window runtime. The result is rebuilt only when the compiler or the plugin changed.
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    executable = "bitc.exe" if os.name == "nt" else "bitc"
    parser.add_argument("--compiler", type=Path, default=ROOT / executable)
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    result = ROOT / "build" / ("bitc-ui.exe" if os.name == "nt" else "bitc-ui")
    inputs = [compiler, ROOT / "bitc.bit", ROOT / "plugins.bit", ROOT / "official" / "ui.bit"]
    newest = max(path.stat().st_mtime for path in inputs)
    if result.exists() and result.stat().st_mtime >= newest:
        print(result)
        return
    with tempfile.TemporaryDirectory(prefix="bit ui compiler ") as folder:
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
        shutil.copy2(compiler, home / "bin" / executable)
        env = dict(os.environ, BIT_HOME=str(home), BIT_SOURCE=str(tree))
        done = subprocess.run([str(home / "bin" / executable), "plus", "ui", "--yes"], env=env,
                              capture_output=True, text=True, timeout=900)
        if done.returncode != 0:
            sys.exit("could not build the ui compiler:\n" + done.stdout + done.stderr)
        result.parent.mkdir(exist_ok=True)
        shutil.copy2(home / "bin" / executable, result)
    print(result)


if __name__ == "__main__":
    main()
