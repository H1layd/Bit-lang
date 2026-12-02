# Native executable generation

The default `bitc build` path assembles and links its own output. It does not
start `as`, `ld`, GCC, Clang, `codesign`, `xcrun`, `chmod` or a shell. `bitc run`
uses this path and starts the resulting executable directly on macOS/Linux.
Windows currently exposes `build`, not `run`.

| Target | Image | Dynamic system dependencies |
|---|---|---|
| macOS 13+ arm64 / x86-64 | Mach-O executable, in-process ad-hoc signature | dyld and libSystem |
| Linux x86-64 | fixed-address ELF64, eager GOT binding | glibc 2.34+, libdl, libpthread, `/lib64/ld-linux-x86-64.so.2` |
| Windows x86-64 | PE32+, imports, base relocations, UTF-8 manifest | Windows 10+ system DLLs and Universal CRT |

HTTP and window APIs can load additional platform libraries when used. This is
independence from build utilities, not independence from the OS or its libraries.
Linux arm64, arbitrary assembly inputs, static libc replacement and an OS kernel
are outside this implementation.

## Implementation

`backend/assemble.bit` lays out sections, labels, alignment and relocations.
`x86_encode.bit` encodes the x86-64 subset emitted by the compiler and runtime.
`arm64_encode.bit`/`arm64_assemble.bit` perform ARM64 encoding and relocation.
Platform syntax adapters normalize generated assembly. Format writers are
`elf.bit`, `macho.bit` and `pe.bit`; `sha256.bit` hashes Mach-O code pages.

Mach-O has dyld binding/rebasing information, a libSystem import and an LC_MAIN
entry. ARM64 and x86-64 images carry SHA-256 CodeDirectory signatures produced by
bit itself. Ad-hoc signing does not grant Apple notarization or distribution trust.
PE carries an import table, eager import thunks and a valid relocation directory,
including images without absolute fixups. Compatibility shims adapt UCRT startup,
formatted output, temporary files and redirected standard handles. System import
names are checked against an explicit DLL map, never guessed silently.

Set `BIT_LINKER=system` only to compare against the previous platform toolchain.
That explicit path still requires Apple tools/SDK, GNU binutils or MinGW-w64.
There is no automatic fallback: a native writer failure is reported as a native
build error. Keeping the diagnostic path does not make it a default dependency.

## Bootstrap and update

The checked-in native seeds are `bootstrap/bitc_arm64.macho`,
`bootstrap/bitc_x86_64.macho`, `bootstrap/bitc_x86_64-linux.elf` and
`bootstrap/bitc_x86_64-windows.exe`. `bootstrap.sh` or `bootstrap.ps1` copies the
right seed and checks two self-build generations for identical bytes. The wrapper
script itself naturally uses its host shell; compiler build operations do not.

`bitc upgrade` reads `bootstrap/sources.txt` from an exact source commit, downloads
only the compiler's bit modules and the current host seed, validates the seed
format, builds twice and compares the binaries before installation. It copies,
changes file permissions and renames files through native runtime operations,
without `tar`, `sh` or `chmod` child processes. POSIX native compiler execution uses
`execv`, so an invalid seed is not retried as a shell script. Windows retires a
running installed image before activation, with rollback if activation fails.
A retained `bitc.replaced.exe` can be removed after the old process exits; the next
upgrade attempts that cleanup. `bitc.old` / `bitc.old.exe` is the backup.

The explicitly invoked first-install `install.sh` still needs its shell, `curl`
and `tar` to obtain the initial compiler. This is distinct from an installed
compiler's native update path. Developer generators/tests may use Python, C
compilers, assemblers and OS inspection tools as generators or test oracles;
normal users do not need them for `bitc build`.

## Reproduction

- `python3 tools/refresh_native_seeds.py`: regenerate the four native seeds; `--assembly` adds ignored local listings.
- `python3 tools/test_own_x86.py`: compare instruction bytes with GNU as.
- `python3 tools/test_own_arm64.py`: compare emitted ARM64 instructions with LLVM.
- `python3 tools/test_native_signature.py`: independently check signature hashes.
- `python3 tools/test_native_build.py`: build all four images with an empty tool PATH.
- `python3 tools/test_upgrade.py`: isolated native update and installer failure cases.
- `./tests.sh`, `./tests_win.sh dtwin-wan`: native regression suites and self-hosting.

Instruction equality and a valid file header are insufficient by themselves;
executables must also be exercised on each real target system.

## Self-build cost

One paired macOS arm64 run on 2 December 2026 used the same compiler sources and
host compiler: `BIT_LINKER=system` took 11.01 s with 198.6 MiB peak RSS;
`BIT_LINKER=own` took 19.29 s with 524.0 MiB peak RSS. The separate macOS peak
memory-footprint counter was 197.3 versus 427.0 MiB. This is a single measurement,
not a statistical performance claim; other regression checks were active.
Native instruction/layout processing currently costs more time and memory than
Apple's toolchain. Optimization remains work, not an already-achieved benefit.
