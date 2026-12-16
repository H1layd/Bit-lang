#!/usr/bin/env python3
"""Compare native hex/base64 with Python for lengths 0..256, including NULs."""
import argparse
import base64
import os
import platform
from pathlib import Path
import subprocess
import tempfile

from host_arch import can_run_arch

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "bitc")
    args = parser.parse_args()
    expected = []
    for n in range(257):
        raw = bytes((i * 73 + n * 11) % 256 for i in range(n))
        expected.append(f"{n}|{raw.hex()}|{base64.b64encode(raw).decode()}")
    expected.append("native byte codecs passed")
    architectures = ["arm64", "x86_64"] if platform.system() == "Darwin" else ["x86_64"]
    with tempfile.TemporaryDirectory(prefix="bit codec oracle ") as name:
        for arch in architectures:
            binary = Path(name) / ("codecs.exe" if os.name == "nt" else "codecs")
            subprocess.run([
                str(args.compiler.resolve()), "build", str(ROOT / "tests/fixes/bytes_codecs.bit"),
                "--arch", arch, "-o", str(binary),
            ], check=True)
            if not can_run_arch(arch):
                print(f"{arch}: cross-built codecs; not executable on this runner")
                continue
            result = subprocess.run([str(binary), "--oracle"], capture_output=True,
                                    encoding="utf-8", timeout=30)
            assert result.returncode == 0 and result.stdout.splitlines() == expected, (
                arch, result.returncode, result.stdout[-1000:], result.stderr,
            )
            print(f"{arch}: hex/base64 lengths 0..256 match Python; malformed input rejected")


if __name__ == "__main__":
    main()
