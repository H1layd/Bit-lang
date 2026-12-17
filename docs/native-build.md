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

`bitc upgrade` selects a published stable GitHub Release. It resolves the tag
to the exact commit, verifies the manifest against its GitHub SHA-256 digest,
and checks each downloaded input. The native compiler and sources for `bitc plus`
come from the same release. The upgrader requires two matching self-builds and
checks build identity before activating. Native file operations and permission
changes do not invoke `tar`, `sh` or `chmod`. Windows renames a running compiler
and restores it on activation failure. The backup is `bitc.old` or `bitc.old.exe`.

`install.sh` installs a verified prebuilt binary and matching sources. Neither
command falls back to `main` when there is no stable release. An explicitly set
`BIT_UPGRADE_SOURCE` remains available for offline development. Developer
generators and tests may use Python, C compilers, assemblers and OS inspection
tools; normal users do not need them for `bitc build`.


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
