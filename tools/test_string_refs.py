#!/usr/bin/env python3
"""Exercise private string ownership operations without exposing them in bit."""
import argparse
from pathlib import Path
import platform
import re
import subprocess


def run(args, **kwargs):
    return subprocess.run([str(arg) for arg in args], check=True, **kwargs)


def write_unwind_probes(root, work, compiler, source=None, check_arrays=False, drop_global_arrays=()):
    # Observe the ownership invariant after an ordinary compiled program returns:
    # no live strings or stack cleanup records remain after successful calls or recover.
    arm_check = """    bl _bit_tstate
    ldr x1, [x0, #8]
    cbnz x1, Lprobe_unwind_bad
    adrp x1, Lrt_str_registry@PAGE
    ldr x1, [x1, Lrt_str_registry@PAGEOFF]
    cbz x1, Lprobe_strings_empty
    mov x2, #1048576
Lprobe_unwind_scan:
    ldr x3, [x1], #8
    cbnz x3, Lprobe_unwind_bad
    subs x2, x2, #1
    b.ne Lprobe_unwind_scan
Lprobe_strings_empty:
    mov x0, #0
    b Lprobe_unwind_end
Lprobe_unwind_bad:
    mov x0, #1
Lprobe_unwind_end:
"""
    x86_check = """    call _bit_tstate
    cmp qword ptr [rax + 8], 0
    jne Lprobe_unwind_bad
    mov rdx, [rip + Lrt_str_registry]
    test rdx, rdx
    jz Lprobe_strings_empty
    mov ecx, 1048576
Lprobe_unwind_scan:
    cmp qword ptr [rdx], 0
    jne Lprobe_unwind_bad
    add rdx, 8
    dec ecx
    jnz Lprobe_unwind_scan
Lprobe_strings_empty:
    xor eax, eax
    jmp Lprobe_unwind_end
Lprobe_unwind_bad:
    mov eax, 1
Lprobe_unwind_end:
"""
    if check_arrays:
        arm_array_check = """    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    mov x2, #65536
Lprobe_mas_scan:
    ldr x3, [x1], #8
    cbnz x3, Lprobe_unwind_bad
    subs x2, x2, #1
    b.ne Lprobe_mas_scan
"""
        x86_array_check = """    lea rdx, [rip + Lrt_mas_registry]
    mov ecx, 65536
Lprobe_mas_scan:
    cmp qword ptr [rdx], 0
    jne Lprobe_unwind_bad
    add rdx, 8
    dec ecx
    jnz Lprobe_mas_scan
"""
        arm_check = arm_check.replace("    mov x0, #0\n    b Lprobe_unwind_end", arm_array_check + "    mov x0, #0\n    b Lprobe_unwind_end")
        x86_check = x86_check.replace("    xor eax, eax\n    jmp Lprobe_unwind_end", x86_array_check + "    xor eax, eax\n    jmp Lprobe_unwind_end")
    for name, flags, check, zero in (
        ("arm64", ["--arch", "arm64"], arm_check, "    mov x0, #0\n"),
        ("x86_64", ["--arch", "x86_64"], x86_check, "    xor eax, eax\n"),
        ("linux", ["--os", "linux"], x86_check, "    xor eax, eax\n"),
        ("windows", ["--os", "windows"], x86_check, "    xor eax, eax\n"),
    ):
        if platform.system() == "Linux" and name in ("arm64", "x86_64"):
            continue
        asm = subprocess.check_output(
            [str(compiler), "asm", str(source or root / "tests/rt/string_unwind.bit"), *flags],
            cwd=root, text=True,
        )
        entry, marker, rest = asm.partition("_bit_ginit:")
        if not marker or entry.count(zero) != 1:
            raise RuntimeError(f"cannot locate {name} entry point result")
        # Test-only teardown after the fixture has joined its threads. Production
        # globals intentionally remain roots until exit, so teardown there could
        # race a worker. Dropping each named root here lets registry scans prove
        # that aliases and their string elements have exactly balanced references.
        cleanup = ""
        for glob in drop_global_arrays:
            label = "_g_" + glob
            if not re.search(r"^" + re.escape(label) + r":", asm, re.M):
                raise RuntimeError(f"global array {glob!r} not found in {name}")
            if name == "arm64":
                cleanup += f"    adrp x0, {label}@PAGE\n    ldr x0, [x0, {label}@PAGEOFF]\n    bl _bit_mas_release\n"
            else:
                cleanup += f"    mov rdi, [rip + {label}]\n    call _bit_mas_release\n"
        (work / f"unwind-{name}.s").write_text(entry.replace(zero, cleanup + check) + marker + rest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cross", action="store_true")
    parser.add_argument("--windows-host")
    parser.add_argument("--compiler", default="bitc")
    parser.add_argument("--lifetime-source", type=Path,
                        help="compile a different string lifetime fixture")
    parser.add_argument("--check-arrays", action="store_true", help="also verify the managed object registry is empty")
    parser.add_argument("--drop-global-array", "--drop-global-reference", action="append", default=[],
                        help="test-only release of a global managed reference after joined workers return")
    parser.add_argument("--only-unwind", action="store_true",
                        help="run only compiled-program lifetime probes")
    args = parser.parse_args()
    if args.windows_host and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", args.windows_host):
        parser.error("use an SSH hostname or config alias")
    if any(not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name) for name in args.drop_global_array):
        parser.error("use plain global array identifiers")
    root = Path(__file__).resolve().parent.parent
    work = root / "build/string-ref-probe"
    work.mkdir(parents=True, exist_ok=True)
    arm = (root / "tests/rt/string_refs_arm64.s").read_text()
    x86 = (root / "tests/rt/string_refs_x86_64.s").read_text()
    (work / "arm64.s").write_text(arm + "\n" + (root / "rt/arm64.s").read_text())
    targets = [
        ("x86_64", "_main", "_strlen", "_free", "x86_64.s"),
        ("linux", "main", "strlen@PLT", "free@PLT", "x86_64-linux.s"),
        ("windows", "main", "_w_strlen", "_w_free", "x86_64-windows.s"),
    ]
    for name, entry, strlen, free, runtime in targets:
        driver = x86.replace("MAIN", entry).replace("STRLEN", strlen).replace("FREE", free)
        if name == "x86_64":
            driver = driver.replace(".text\n", ".section __TEXT,__text,regular,pure_instructions\n", 1)
        (work / f"{name}.s").write_text(driver + "\n" + (root / "rt" / runtime).read_text())
    write_unwind_probes(root, work, (root / args.compiler).resolve(), args.lifetime_source, args.check_arrays, args.drop_global_array)
    probes = [("unwind-", "compiled calls and recover leave no live string references")]
    if not args.only_unwind:
        probes.insert(0, ("", "reference counts and 1048577 entries with guaranteed collisions"))
    for prefix, description in probes:
        if platform.system() == "Darwin":
            sdk = subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip()
            arches = ("arm64", "x86_64") if platform.machine() == "arm64" else ("x86_64",)
            for arch in arches:
                run(["as", "-arch", arch, "-mmacosx-version-min=13.0",
                     "-o", work / f"{prefix}{arch}.o", work / f"{prefix}{arch}.s"])
                run(["ld", "-arch", arch, "-platform_version", "macos", "13.0", "13.0",
                     "-syslibroot", sdk, "-lSystem", "-e", "_main",
                     "-o", work / f"{prefix}{arch}", work / f"{prefix}{arch}.o"])
                run([work / f"{prefix}{arch}"])
                print(f"{arch}: {description} passed", flush=True)
        elif platform.system() == "Linux":
            run(["as", "--64", "-o", work / f"{prefix}linux.o", work / f"{prefix}linux.s"])
            candidates = [Path(p) for p in (
                "/usr/lib/x86_64-linux-gnu", "/usr/lib64", "/usr/lib", "/lib/x86_64-linux-gnu"
            )]
            library = next((p for p in candidates if (p / "crt1.o").exists()), None)
            if library is None:
                raise SystemExit("Linux probe needs x86-64 libc development files")
            run(["ld", "-o", work / f"{prefix}linux", "-dynamic-linker", "/lib64/ld-linux-x86-64.so.2",
                 library / "crt1.o", library / "crti.o", work / f"{prefix}linux.o", "-lc",
                 library / "crtn.o"])
            run([work / f"{prefix}linux"])
            print(f"Linux: {description} passed", flush=True)
        else:
            raise SystemExit("native probes require macOS or an x86-64 Linux toolchain")
        if args.cross or args.windows_host:
            run(["clang", "-target", "x86_64-linux-gnu", "-c",
                 work / f"{prefix}linux.s", "-o", work / f"{prefix}linux.o"])
            run(["x86_64-w64-mingw32-gcc", "-static", work / f"{prefix}windows.s",
                 "-o", work / f"{prefix}windows.exe", "-lws2_32", "-lbcrypt"])
            print(f"{description}: Linux and Windows probes assembled", flush=True)
        if args.windows_host:
            host = args.windows_host
            run(["scp", "-q", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
                 work / f"{prefix}windows.exe", f"{host}:bit-string-refs-{prefix}probe.exe"], timeout=30)
            try:
                run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
                     host, f"bit-string-refs-{prefix}probe.exe"], timeout=30)
            finally:
                subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
                                host, f"del bit-string-refs-{prefix}probe.exe"], timeout=15, check=False)
            print(f"Windows: {description} passed", flush=True)


if __name__ == "__main__":
    main()
