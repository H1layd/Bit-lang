#!/usr/bin/env python3
"""Regenerate the small compiler-only upgrade lock bridge (Clang or Zig)."""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / "rt" / "upgrade_lock"
TARGETS = (
    ("arm64.s", "arm64-apple-macos11", "aarch64-macos.11.0"),
    ("x86_64.s", "x86_64-apple-macos11", "x86_64-macos.11.0"),
    ("x86_64-linux.s", "x86_64-linux-gnu", "x86_64-linux-gnu"),
    ("x86_64-windows.s", "x86_64-w64-windows-gnu", "x86_64-windows-gnu"),
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zig", type=Path, help="path to the optional Zig compiler")
    args = parser.parse_args()
    for filename, clang_target, zig_target in TARGETS:
        command = [str(args.zig), "cc"] if args.zig else ["clang"]
        command += [
            "-target", zig_target if args.zig else clang_target, "-O1", "-S", "-g0",
            "-fno-stack-protector", "-fno-asynchronous-unwind-tables", "-fno-unwind-tables",
            "-fno-ident", "-fno-addrsig", "-fno-vectorize", "-fno-slp-vectorize",
        ]
        if clang_target.startswith("x86"):
            command += ["-masm=intel", "-mno-red-zone"]
        with tempfile.TemporaryDirectory() as work:
            output = Path(work) / "lock.s"
            subprocess.run(command + [str(MODULE / "native.c"), "-o", str(output)], check=True)
            generated = output.read_text()

        generated = re.sub(
            r"(?m)^\s*\.(?:file|ident|build_version|macosx_version_min|subsections_via_symbols|"
            r"cfi_\w+|addrsig\w*|seh_\w+|intel_syntax)\b[^\n]*\n", "", generated,
        )
        generated = re.sub(r'(?m)^\s*\.section\s+"?\.note\.GNU-stack"?[^\n]*\n', "", generated)
        generated = re.sub(r"(?m)^\s*\.def\s+[\s\S]*?\.endef\s*\n", "", generated)
        generated = re.sub(r"(?m)^\s*\.(?:globl|set)\s+@feat\.00\b[^\n]*\n", "", generated)
        labels = re.findall(r"^([.]?L[\w.$]+|l_[\w.$]+):", generated, re.M)
        names = {label: f"Lbit_upgrade_lock_{i}" for i, label in enumerate(labels)}
        if names:
            token = r"(?<![\w.$])(" + "|".join(re.escape(n) for n in names) + r")(?![\w.$])"
            generated = re.sub(token, lambda m: names[m[0]], generated)
        generated = re.sub(r"(?<![\w])bit_upgrade_lock\b", "_bit_upgrade_lock", generated)
        (MODULE / filename).write_text(generated.rstrip() + "\n.text\n")


if __name__ == "__main__":
    main()
