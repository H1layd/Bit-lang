#!/usr/bin/env python3
"""Check that the benchmark cannot claim equality without a baseline."""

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


if __name__ == "__main__":
    unittest.main()
