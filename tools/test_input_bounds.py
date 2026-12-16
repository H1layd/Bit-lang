#!/usr/bin/env python3
"""Check that input bounds use the same numeric order at build and execution."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parent.parent
EXE = ".exe" if os.name == "nt" else ""
BITS = '''fn bits(dec value) {
    bytes raw = mem >> take(8);
    do(raw >> write(0, value, "f64", "little"));
    num value_bits = raw >> read(0);
    do(raw >> free);
    return value_bits >> hex(16);
}
'''
RETRY = "a number from 9 to 10 is needed, try again: "
RUNTIME = [
    (
        "scientific",
        BITS + '''host {
    dec low >> input(9e0:1e1);
    print(bits(low));
    dec high >> input(9e0:1e1);
    print(bits(high));
}
''',
        "8\n9\n11\n10\n",
        RETRY + "4022000000000000\n" + RETRY + "4024000000000000\n",
    ),
    (
        "typed-bounds",
        BITS + '''host {
    num whole >> input(0x9:10);
    print(whole);
    dec from_hex >> input(0x9:10.0);
    print(bits(from_hex));
    dec negative >> input(-1e1:-9e0);
    print(bits(negative));
    dec zero >> input(0.0:-0e42);
    print(bits(zero));
    dec rounded >> input(9007199254740993:9007199254740992.0);
    print(bits(rounded));
}
''',
        "9\n10\n-9\n-0\n9007199254740992\n",
        "9\n4024000000000000\nc022000000000000\n8000000000000000\n4340000000000000\n",
    ),
]
REJECT = [
    ("reverse-dec", "dec", "1e1:9e0"),
    ("reverse-num", "num", "10:0x9"),
]


def probe_input(assembly):
    # Raw buffers never enter the string registry. Track the actual pointer:
    # reading again before free, or freeing a different pointer, fails the test.
    arm = "    bl _getline\n" in assembly
    windows = "_w_getchar:" in assembly
    if arm:
        acquire = "    bl _getline\n"
        save = """    adrp x9, _g_pending@PAGE
    ldr x10, [x9, _g_pending@PAGEOFF]
    cbnz x10, _bit_oom
    ldr x10, [sp]
    str x10, [x9, _g_pending@PAGEOFF]
"""
        free = "    bl _free\n"
        clear = """    adrp x9, _g_pending@PAGE
    ldr x10, [x9, _g_pending@PAGEOFF]
    cmp x0, x10
    b.ne _bit_oom
    str xzr, [x9, _g_pending@PAGEOFF]
"""
    else:
        if windows:
            acquire, free = "    call _bit_alloc\n", "    call _w_free\n"
            save_ptr = "    mov [rip + _g_pending], rax\n"
        else:
            linux = "    call getline@PLT\n" in assembly
            acquire = "    call getline@PLT\n" if linux else "    call _getline\n"
            free = "    call free@PLT\n" if linux else "    call _free\n"
            save_ptr = "    mov r10, [rsp]\n    mov [rip + _g_pending], r10\n"
        save = "    cmp qword ptr [rip + _g_pending], 0\n    jne _bit_oom\n" + save_ptr
        clear = """    cmp rdi, [rip + _g_pending]
    jne _bit_oom
    mov qword ptr [rip + _g_pending], 0
"""
    for symbol in ("readline", "input_num", "input_dec", "input_bool"):
        start = assembly.index("_bit_" + symbol + ":")
        end = assembly.index("\n_bit_", start)
        body = assembly[start:end]
        if symbol == "readline":
            if body.count(acquire) != 1:
                raise RuntimeError("cannot locate the input allocation")
            body = body.replace(acquire, acquire + save)
            if windows:
                resize = "    call _w_realloc\n"
                body = body.replace(resize, resize + save_ptr)
        assembly = assembly[:start] + body.replace(free, clear + free) + assembly[end:]
    return assembly


def check_lifetime(work, compiler, run, build):
    source = work / "lifetime.bit"
    source.write_text("""num pending = 0;
host {
    num n >> input(0:9);
    dec d >> input(0:9);
    bool yes >> input;
    bool no >> input;
    print(n); print(d); print(yes); print(no);
    recover { num end >> input; }
    else { print(term >> error); }
    print(pending);
}
""", encoding="utf-8")
    result = run([compiler, "asm", source])
    result.check_returncode()
    assembly = probe_input(result.stdout)
    (work / "input.s").write_bytes(assembly.encode("utf-8"))
    # Use the project linker so the check also runs on Windows without a C compiler.
    backend = {"darwin": "macho", "linux": "elf", "win32": "pe"}[sys.platform]
    arch = ""
    if backend == "macho":
        arch = ", true" if "    bl _getline\n" in assembly else ", false"
    shutil.copytree(ROOT / "backend", work / "backend")
    result, linker = build("link", f"""use "backend/{backend}.bit" as image;
host {{
    file src = "input.s";
    file out = "probe{EXE}";
    bytes data = image.link(src >> read{arch});
    do(out >> save(data));
    do(data >> free);
}}
""")
    result.check_returncode()
    run([linker]).check_returncode()
    binary = work / ("probe" + EXE)
    if not EXE:
        binary.chmod(0o755)
    result = run([binary], "11\n5\nbad\n2.5\nnot-a-boolean-value\ntrue\nno", timeout=15)
    expected = ("a whole number from 0 to 9 is needed, try again: "
                "a number from 0 to 9 is needed, try again: "
                "true or false (yes/no) is needed, try again: 5\n2.5\ntrue\nfalse\n"
                "input ended while the program was waiting for a value\n0\n")
    if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
        raise AssertionError(f"unbalanced input allocation or unexpected output: {result}")
    print("typed input: all buffers released on success, retry, and EOF")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / ("bitc" + EXE))
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    env = dict(os.environ, BIT_NO_UPDATE_CHECK="1")
    env.setdefault("BIT_LINKER", "own")
    errors = []

    with tempfile.TemporaryDirectory(prefix="bit input bounds ") as name:
        work = Path(name)

        def run(command, data=None, timeout=120):
            return subprocess.run(
                command, cwd=work, env=env, input=data, capture_output=True,
                encoding="utf-8", timeout=timeout,
            )

        def build(name, source):
            source_path = work / (name + ".bit")
            source_path.write_text(source, encoding="utf-8")
            output = work / (name + EXE)
            result = run([str(compiler), "build", str(source_path), "-o", str(output)])
            return result, output

        check_lifetime(work, compiler, run, build)

        for name, kind, bounds in REJECT:
            result, output = build(name, f"host {{ {kind} x >> input({bounds}); }}\n")
            expected = f"in input({bounds}) the start is greater than the end"
            if result.returncode == 0 or output.exists() or expected not in result.stdout + result.stderr:
                errors.append(f"{name}: expected build rejection; got {result}")
            else:
                print(f"{name}: rejected at build")

        for name, source, data, expected in RUNTIME:
            result, output = build(name, source)
            if result.returncode != 0 or not output.is_file():
                errors.append(f"{name}: expected successful build; got {result}")
                continue
            result = run([str(output)], data, timeout=15)
            if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
                errors.append(f"{name}: expected {expected!r}; got {result}")
            else:
                print(f"{name}: runtime output and exit matched")

    if errors:
        raise SystemExit("\n".join(errors))


if __name__ == "__main__":
    main()
