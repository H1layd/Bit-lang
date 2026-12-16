#!/usr/bin/env python3
"""Check binary and text file cleanup after deterministic glibc I/O failures."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile


PROGRAM = """
host {
    string mode = term >> args >> get(0, "");
    file target = "fixture.bin";
    if mode == "ok" {
        bytes original = "0041ff" >> unhex;
        do(target >> save(original));
        do(original >> free);
        bytes saved = target >> load;
        print(saved >> hex);
        do(saved >> free);
        return;
    }
    if mode == "text-ok" {
        do(target >> write("abc") >> append("def"));
        print(target >> read);
        print(target >> sz);
        return;
    }
    bytes data = "0041ff" >> unhex;
    recover {
        if mode == "write" or mode == "write-close" { do(target >> save(data)); }
        else if mode >> starts("text-read") { string text = target >> read; }
        else if mode >> starts("size-") { num size = target >> sz; }
        else if mode == "text-write" { do(target >> write("abc")); }
        else if mode == "text-append" { do(target >> append("abc")); }
        else { bytes loaded = target >> load; do(loaded >> free); }
        print("unexpected success");
    } else { print("caught"); }
    do(data >> free);
}
"""

# The compiler targets glibc on Linux. Only operations on our named fixture
# are affected; the interposer is never loaded into the compiler itself.
INTERPOSER = r"""
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static FILE *target;
static void *read_buffer;
static const char *fault;
extern void __libc_free(void *);

FILE *fopen(const char *path, const char *mode) {
    FILE *(*next)(const char *, const char *) = dlsym(RTLD_NEXT, "fopen");
    FILE *file = next(path, mode);
    if (!strcmp(path, "fixture.bin")) {
        target = file;
        fault = getenv("BIT_TEST_FILE_FAULT");
    }
    return file;
}

int fseek(FILE *file, long offset, int whence) {
    int (*next)(FILE *, long, int) = dlsym(RTLD_NEXT, "fseek");
    if (file == target && fault && (!strcmp(fault, "seek") || !strcmp(fault, "size-seek"))) {
        errno = EIO;
        return -1;
    }
    return next(file, offset, whence);
}

long ftell(FILE *file) {
    long (*next)(FILE *) = dlsym(RTLD_NEXT, "ftell");
    if (file == target && fault && !strcmp(fault, "size-tell")) {
        errno = EIO;
        return -1;
    }
    return next(file);
}

int ferror(FILE *file) {
    int (*next)(FILE *) = dlsym(RTLD_NEXT, "ferror");
    if (file == target && fault && !strcmp(fault, "text-read")) return 1;
    return next(file);
}

int fputs(const char *text, FILE *file) {
    int (*next)(const char *, FILE *) = dlsym(RTLD_NEXT, "fputs");
    if (file == target && fault && (!strcmp(fault, "text-write") || !strcmp(fault, "text-append"))) {
        errno = EIO;
        return EOF;
    }
    return next(text, file);
}

size_t fread(void *buf, size_t size, size_t count, FILE *file) {
    size_t (*next)(void *, size_t, size_t, FILE *) = dlsym(RTLD_NEXT, "fread");
    if (file == target && fault && !strcmp(fault, "read") && count) {
        read_buffer = buf;
        return next(buf, size, count - 1, file);
    }
    // A final text read at EOF uses an interior pointer, not the allocation base.
    if (file == target && fault && !read_buffer &&
        (!strcmp(fault, "read-close") || !strncmp(fault, "text-read", 9)))
        read_buffer = buf;
    return next(buf, size, count, file);
}

size_t fwrite(const void *buf, size_t size, size_t count, FILE *file) {
    size_t (*next)(const void *, size_t, size_t, FILE *) = dlsym(RTLD_NEXT, "fwrite");
    if (file == target && fault && !strcmp(fault, "write") && count) {
        return next(buf, size, count - 1, file);
    }
    return next(buf, size, count, file);
}

int fclose(FILE *file) {
    int (*next)(FILE *) = dlsym(RTLD_NEXT, "fclose");
    int watched = file == target;
    int result = next(file);
    if (watched) {
        target = NULL;
        (void)write(STDERR_FILENO, "closed\n", 7);
        if (fault && strstr(fault, "-close")) {
            errno = EIO;
            return EOF;
        }
    }
    return result;
}

void free(void *ptr) {
    if (ptr && ptr == read_buffer) {
        read_buffer = NULL;
        (void)write(STDERR_FILENO, "freed\n", 6);
    }
    __libc_free(ptr);
}
"""


def check_windows_ftell(root):
    # Exercise the generated x64 ABI wrapper, not Windows itself. The CRT may
    # return a 32-bit LONG in EAX with the high half of RAX cleared.
    runtime = (Path(__file__).resolve().parents[1] / "rt/x86_64-windows.s").read_text()
    wrapper = runtime.split("\n_w_ftell:\n", 1)[1].split("\n    ret\n", 1)[0]
    assert wrapper.count("call ftell") == 1
    (root / "ftell.s").write_text(
        ".intel_syntax noprefix\n.text\n.global win_ftell\nwin_ftell:\n"
        + wrapper.replace("call ftell", "call .Lcrt_long")
        + '\n    ret\n.Lcrt_long:\n    mov eax, ecx\n    ret\n.section .note.GNU-stack,"",@progbits\n')
    (root / "ftell.c").write_text("""
extern long win_ftell(long);
int main(void) {
    return win_ftell(-1) != -1 || win_ftell(0) != 0 || win_ftell(2147483647) != 2147483647;
}
""")
    subprocess.run(["cc", "ftell.c", "ftell.s", "-o", "ftell"], cwd=root, check=True, timeout=30)
    subprocess.run([root / "ftell"], cwd=root, check=True, timeout=10)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", required=True, type=Path)
    args = parser.parse_args()
    if sys.platform != "linux":
        parser.error("this fault-injection test requires Linux/glibc")
    compiler = args.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix="bit-file-io-") as directory:
        root = Path(directory)
        if os.uname().machine == 'x86_64':
            check_windows_ftell(root)
        (root / "interposer.c").write_text(INTERPOSER)
        (root / "probe.bit").write_text(PROGRAM)
        subprocess.run(["cc", "-Wall", "-Wextra", "-Werror", "-fPIC", "-shared",
                        "interposer.c", "-o", "interposer.so", "-ldl"],
                       cwd=root, check=True, timeout=30)
        subprocess.run([compiler, "build", "probe.bit", "-o", "probe"],
                       cwd=root, check=True, timeout=120)
        failures = []
        for mode, stdout, stderr in (
            ("ok", "0041ff\n", "closed\nclosed\n"),
            ("seek", "caught\n", "closed\n"),
            ("read", "caught\n", "closed\nfreed\n"),
            ("write", "caught\n", "closed\n"),
            ("read-close", "caught\n", "closed\nfreed\n"),
            ("write-close", "caught\n", "closed\n"),
            ("text-ok", "abcdef\n6\n", "closed\n" * 4),
            ("text-read", "caught\n", "closed\nfreed\n"),
            ("text-read-close", "caught\n", "closed\nfreed\n"),
            ("size-seek", "caught\n", "closed\n"),
            ("size-tell", "caught\n", "closed\n"),
            ("size-close", "caught\n", "closed\n"),
            ("text-write", "caught\n", "closed\n"),
            ("text-append", "caught\n", "closed\n"),
        ):
            (root / "fixture.bin").write_bytes(b"\x00A\xff")
            env = dict(os.environ, LD_PRELOAD=str(root / "interposer.so"),
                       BIT_TEST_FILE_FAULT=mode)
            result = subprocess.run([root / "probe", mode], cwd=root, env=env,
                                    capture_output=True, text=True, timeout=10)
            if (result.returncode, result.stdout, result.stderr) != (0, stdout, stderr):
                failures.append(f"{mode}: exit={result.returncode}, stdout={result.stdout!r}, "
                                f"stderr={result.stderr!r}, expected stdout={stdout!r}, "
                                f"stderr={stderr!r}")
        if failures:
            raise SystemExit("\n".join(failures))
    print("Binary and text file operations: success and cleanup on I/O failures passed")


if __name__ == "__main__":
    main()
