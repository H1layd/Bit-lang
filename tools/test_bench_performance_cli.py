#!/usr/bin/env python3
"""Check that the benchmark cannot claim equality without a baseline."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


class BenchmarkArgumentTests(unittest.TestCase):
    def test_identical_images_requires_a_comparison_compiler(self):
        benchmark = Path(__file__).with_name("bench_performance.py")
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            (root / "tools").mkdir()
            (root / "examples").mkdir()
            (root / "examples" / "bench.bit").write_text("", encoding="utf-8")
            (root / "bitc.bit").write_text("", encoding="utf-8")
            copied_benchmark = root / "tools" / benchmark.name
            shutil.copyfile(benchmark, copied_benchmark)
            result = subprocess.run(
                [sys.executable, str(copied_benchmark), "--label", "invalid-equality",
                 "--require-identical-images", "--runs", "1", "--self-runs", "0"],
                capture_output=True, text=True, timeout=10,
            )
            self.assertFalse((root / "build").exists())
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn(
            "--require-identical-images requires --compare-compiler",
            result.stderr,
        )


    @unittest.skipUnless(hasattr(os, "wait4"), "the benchmark needs POSIX wait4")
    def test_optimized_python_still_rejects_different_images(self):
        benchmark = Path(__file__).with_name("bench_performance.py")
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            (root / "tools").mkdir()
            (root / "examples").mkdir()
            (root / "examples" / "bench.bit").write_text("", encoding="utf-8")
            (root / "bitc.bit").write_text("", encoding="utf-8")
            copied_benchmark = root / "tools" / benchmark.name
            shutil.copyfile(benchmark, copied_benchmark)
            n = 120_000_000
            groups, tail = divmod(n, 7)
            positive = (
                21 * groups * (groups - 1) // 2
                + 3 * groups
                + sum(7 * groups + r for r in range(min(tail, 3)))
            )
            expected = 2 * positive - n * (n - 1) // 2
            compilers = [root / "baseline", root / "candidate"]
            for compiler in compilers:
                executable = "#!/bin/sh\nprintf '%s\\n' '" + str(expected) + "'\n# " + compiler.name + "\n"
                compiler.write_text(
                    "#!/bin/sh\ncat > \"$4\" <<'BITIK_EOF'\n"
                    + executable + "BITIK_EOF\nchmod +x \"$4\"\n",
                    encoding="utf-8",
                )
                compiler.chmod(0o700)
            result = subprocess.run(
                [sys.executable, "-O", str(copied_benchmark), "--label", "two-images",
                 "--compiler", str(compilers[1]), "--compare-compiler", str(compilers[0]),
                 "--require-identical-images", "--runs", "1", "--self-runs", "0"],
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(result.returncode, 1, (result.stdout, result.stderr))
            self.assertIn("integer: compiler images differ", result.stderr)


if __name__ == "__main__":
    unittest.main()
