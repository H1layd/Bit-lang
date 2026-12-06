#!/usr/bin/env python3
"""Build the example kernels with --os bare, boot each in QEMU and compare the serial output."""
import argparse, json, platform, shutil, socket, subprocess, tempfile, threading
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def with_qmp(compiler, source, act, finishes=True):
    """Boot a kernel that prints "ready", then drive QEMU through QMP: act(call, dir) may press keys
    (send-key) or save guest memory (pmemsave). A kernel that finishes by itself returns the rest of
    its serial output; one that runs forever is stopped with quit."""
    with tempfile.TemporaryDirectory(prefix="bk") as name:
        d = Path(name)
        subprocess.run([compiler, "build", str(source), "--os", "bare", "-o", str(d / "k.bin")], check=True, capture_output=True)
        qemu = subprocess.Popen(["qemu-system-x86_64", "-kernel", str(d / "k.bin"), "-serial", "stdio", "-display", "none", "-no-reboot", "-m", "128",
                                 "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04", "-qmp", f"unix:{d / 'q'},server=on,wait=off"],
                                stdout=subprocess.PIPE, text=True)
        watchdog = threading.Timer(60, qemu.kill)
        watchdog.start()
        try:
            assert qemu.stdout.readline().strip() == "ready"
            channel = socket.socket(socket.AF_UNIX)
            channel.connect(str(d / "q"))
            stream = channel.makefile("rw")
            stream.readline()

            def call(command, **arguments):
                stream.write(json.dumps({"execute": command, "arguments": arguments}) + "\n")
                stream.flush()
                while True:
                    reply = json.loads(stream.readline())
                    if "return" in reply or "error" in reply:
                        assert "error" not in reply, reply
                        return reply
            call("qmp_capabilities")
            act(call, d)
            if not finishes:
                stream.write(json.dumps({"execute": "quit"}) + "\n")
                stream.flush()
                return ""
            return qemu.stdout.read()
        finally:
            watchdog.cancel()
            qemu.kill()
            qemu.wait()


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
    for kernel in ("hello", "features", "timer", "paging", "tasks", "user", "syscall", "regions", "sse", "pages", "preempt", "processes", "scheduler"):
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
    # Devices: press keys on the emulated keyboard, and read the screen out of guest memory.
    def type_hello(call, d):
        for key in ("h", "e", "l", "l", "o", "ret"):
            call("send-key", keys=[{"type": "qcode", "data": key}])
    typed = with_qmp(compiler, ROOT / "examples/kernel/keyboard.bit", type_hello)
    assert typed.replace("\r\n", "\n") == (ROOT / "tests/bare/keyboard.out").read_text(encoding="utf-8"), typed
    print("bare: kernel keyboard received the keys sent through the emulated PS/2 controller")
    screen = {}

    def read_screen(call, d):
        call("pmemsave", val=0xB8000, size=4000, filename=str(d / "screen.bin"))
        screen["bytes"] = (d / "screen.bin").read_bytes()
    with_qmp(compiler, ROOT / "examples/kernel/vga.bit", read_screen, finishes=False)
    cells = screen["bytes"]
    def row_text(row, column, length):
        return bytes(cells[(row * 80 + column + k) * 2] for k in range(length)).decode(), {cells[(row * 80 + column + k) * 2 + 1] for k in range(length)}
    assert row_text(0, 0, 10) == ("bit kernel", {31}), row_text(0, 0, 10)
    assert row_text(1, 2, 24) == ("written by a bit program", {10}), row_text(1, 2, 24)
    assert row_text(24, 70, 6) == ("row 24", {112}), row_text(24, 70, 6)
    assert row_text(10, 0, 80) == (" " * 80, {7}), row_text(10, 0, 80)
    print("bare: kernel vga wrote its text into the screen buffer (read back from guest memory)")


if __name__ == "__main__":
    main()
