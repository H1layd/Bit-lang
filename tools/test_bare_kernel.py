#!/usr/bin/env python3
"""Build the example kernels with --os bare, boot each in QEMU and compare the serial output."""
import argparse, platform, shutil, subprocess, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "bitc")
    args = parser.parse_args()
    compiler = str(args.compiler.resolve())
    # Compile-time behaviour that needs no emulator.
    with tempfile.TemporaryDirectory(prefix="bit kernel ") as name:
        d = Path(name)
        r = subprocess.run([compiler, "build", str(ROOT / "tests/bare/unsupported.bit"), "--os", "bare", "-o", str(d / "x.bin")],
                           capture_output=True, encoding="utf-8")
        assert r.returncode != 0 and "bare target does not provide" in r.stdout + r.stderr, (r.stdout, r.stderr)
        hosted = d / "hosted.bit"
        hosted.write_text('host { do(cpu >> outb(1016, 65)); }\n')
        r = subprocess.run([compiler, "build", str(hosted), "-o", str(d / "h")], capture_output=True, encoding="utf-8")
        assert r.returncode != 0 and "--os bare" in r.stdout + r.stderr, (r.stdout, r.stderr)
        # Handlers are checked at compile time: cpu >> on wants fn(num vector[, num error[, num frame]]), cpu >> stack fn().
        for source, words in (('fn h(string s) { return 0; }\nhost { do(cpu >> on(32, h)); }\n', "fn handler(num vector, num error, num frame)"),
                              ('host { do(cpu >> on(32, 7)); }\n', "but got num"),
                              ('fn t(num a) { return 0; }\nhost { num s = cpu >> stack(4096, t); }\n', "fn task()"),
                              ('host { mas r = mem >> regions; }\n', "--os bare")):
            bad = d / "bad.bit"
            bad.write_text(source)
            extra = [] if "regions" in source else ["--os", "bare"]
            r = subprocess.run([compiler, "build", str(bad), *extra, "-o", str(d / "bad.bin")], capture_output=True, encoding="utf-8")
            assert r.returncode != 0 and words in r.stdout + r.stderr, (source, r.stdout, r.stderr)
        image = d / "hello.bin"
        subprocess.run([compiler, "build", str(ROOT / "examples/kernel/hello.bit"), "--os", "bare", "-o", str(image)], check=True, capture_output=True)
        data = image.read_bytes()
        assert int.from_bytes(data[0:4], "little") == 0x1BADB002 and (int.from_bytes(data[0:4], "little") + int.from_bytes(data[4:8], "little") + int.from_bytes(data[8:12], "little")) % 2**32 == 0
    print("bare: image has a valid multiboot header; unsupported features, wrong handlers and hosted use are rejected")
    if not shutil.which("qemu-system-x86_64"):
        print("qemu-system-x86_64 not found: boot tests skipped"); return
    for kernel in ("hello", "features", "timer", "paging", "tasks", "user", "syscall", "regions", "sse", "pages", "preempt", "processes"):
        r = subprocess.run([compiler, "run", str(ROOT / f"examples/kernel/{kernel}.bit"), "--os", "bare"],
                           capture_output=True, encoding="utf-8", timeout=120)
        expected = (ROOT / f"tests/bare/{kernel}.out").read_text(encoding="utf-8")
        assert r.returncode == 0 and r.stdout.replace("\r\n", "\n") == expected, (kernel, r.returncode, r.stdout, r.stderr)
        print(f"bare: kernel {kernel} booted in QEMU and printed the expected output")
    with tempfile.TemporaryDirectory(prefix="bit kernel ") as name:
        outside = Path(name) / "outside.bit"
        outside.write_text("host { do(cpu >> resume(0)); }\n")
        r = subprocess.run([compiler, "run", str(outside), "--os", "bare"], capture_output=True, encoding="utf-8", timeout=120)
        assert r.returncode == 1 and "resume works only inside an interrupt handler" in r.stdout, (r.returncode, r.stdout, r.stderr)
    print("bare: cpu >> resume outside a handler stops the machine with a message")


if __name__ == "__main__":
    main()
