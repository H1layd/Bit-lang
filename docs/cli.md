# Compiler CLI, installation and troubleshooting

[Русский](cli.ru.md)

- [Choosing a compiler](#choosing-a-compiler)
- [Command summary](#command-summary)
- [Output paths and program arguments](#output-paths-and-program-arguments)
- [Target matrix](#target-matrix)
- [Installing and updating](#installing-and-updating)
- [Environment variables](#environment-variables)
- [A small project layout](#a-small-project-layout)
- [Troubleshooting](#troubleshooting)
- [Changing compiler/runtime sources](#changing-compilerruntime-sources)


## Choosing a compiler

An installed compiler is normally `~/.bit/bin/bitc`; a repository compiler is
`./bitc`. They can be different versions. `command -v bitc` shows the PATH selection
in a POSIX shell; `bitc --version` identifies an installed source commit. A local
bootstrap uses `version.bit` with the development marker unless a build process
stamped another value. Do not edit the marker merely to claim an untested release.

```sh
command -v bitc
bitc --version
./bitc --version
```


## Command summary

| Command | Result |
|---|---|
| `bitc run file.bit [flags] -- [args]` | temporary native build and direct execution |
| `bitc build file.bit [-o path] [flags]` | executable retained on disk |
| `bitc asm file.bit [flags]` | generated assembly on stdout |
| `bitc --version` / `bitc version` | source version or development build |
| `bitc upgrade --check` | compare the language with GitHub main |
| `bitc upgrade [--force]` | install the current main language build |
| `bitc search [text]` | list matching indexed package names |
| `bitc add name [version]` | resolve and add a package |
| `bitc update [name]` | refresh matching package versions |
| `bitc remove name` | remove a direct package dependency |

Use the source file immediately after run/build/asm. `-o` is only for build;
`--` is only for run. Unknown flags are errors. Target flags are `--os` and `--arch`.
Package management and language upgrade are separate dispatch paths.


## Output paths and program arguments


```sh
bitc build src/main.bit -o "output folder/app"
bitc run src/main.bit -- --verbose "a file.txt"
bitc asm src/main.bit --os linux > app-linux.s
```
Without `-o`, build removes the `.bit` suffix to choose the output path. Use an
explicit `.exe` path for a Windows artifact. A source without `.bit` needs an
explicit output name. The compiler rejects the same textual source/output path.
Keep outputs separate from sources rather than relying on path-alias detection.
`run` arguments after `--` are passed literally, including leading dashes and spaces.
They are available through `term >> args`. Compiler diagnostics are not program input.


## Target matrix

| Host/toolchain | Operation |
|---|---|
| macOS with Apple tools/SDK | native macOS build; arm64 or x86-64 assembly/build |
| Linux x86-64 with glibc 2.34+ | own ELF build; no as/ld or crt files |
| macOS/Windows compiler, Linux target | own ELF cross-build; run it on Linux |
| Host with MinGW-w64 cross tools | Windows x86-64 build |
| Supported compiler host | emit assembly for supported target pairs |
| Native Windows with GCC tools | build an EXE, then execute it separately |

Accepted OS names are `macos`, `linux`, `windows`; CPU names are `arm64`, `x86_64`.
Linux/Windows select the supported x86-64 target even when the host is ARM. There
is no Linux arm64 backend. Emitting target assembly does not install a cross-linker,
SDK, runtime loader or emulator. An executable must run on a compatible target.
Windows `run` is deliberately disabled even for a native Windows compiler; use build.


## Installing and updating

The installer downloads one exact commit archive, stamps `version.bit`, bootstraps,
checks self-hosting and version output, then stages an executable in the install
folder. Permissions must be set successfully before activation. A backup copy is
prepared before the final replacement; the working executable is not moved away
first. A previous executable is kept as `bitc.old` after success.

The installer updates the selected shell and existing startup files, including
existing Bash login profiles. It writes a POSIX environment file and, where
applicable, a fish conf.d entry. Open a new shell or source the environment file
printed by the installer. To avoid startup-file edits, pass the environment setting
to the installer process itself:

```sh
curl -fsSL https://raw.githubusercontent.com/H1layd/Bit-lang/main/install.sh -o install-bit.sh
BIT_NO_MODIFY_PATH=1 sh install-bit.sh
```
`BIT_NO_MODIFY_PATH=1 curl ... | sh` only changes curl's environment, not sh's.
A custom `BIT_HOME` should be used consistently by installation, package commands
and upgrade. `upgrade` always targets its install folder, even when invoked as
`./bitc upgrade`; it does not overwrite that arbitrary `./bitc` in place.

A development build compares unequal to the current source hash, so `upgrade --check`
can report a newer version even when the sources look identical. Main is a rolling
source branch, not a separately tested stable release channel. Do not run concurrent
installations/upgrades into the same folder. Tests use an isolated HOME and local
archive mirror; they do not install into the developer's real account.


## Environment variables

| Setting | Meaning |
|---|---|
| `BIT_HOME` | installation and package-cache base; default `~/.bit` |
| `BIT_LINKER=own\|system` | Linux build path; default own, explicit system is a diagnostic fallback |
| `BIT_NIBBLE_INDEX` | alternate HTTPS index or local index directory |
| `BIT_NO_MODIFY_PATH=1` | installer leaves shell startup files unchanged |
| `BIT_PLAIN=1` | disable terminal progress animation in package/upgrade CLI |
| `NO_COLOR` | suppress colored progress formatting |
| `BIT_UPGRADE_SOURCE` | developer/offline archive mirror: latest + SHA.tar.gz |
| `TERM`, `CI` | help determine whether progress animation should be enabled |

These are compiler/installer settings, not keywords. A normal bit program reads
and writes its environment through term env. On Windows setting an environment
value updates both the process environment and the CRT copy used by child launches.


## A small project layout


```text
project/
  bit.deps
  bit.lock
  src/
    main.bit
    lib/
      math.bit
  build/
```
Use `use "lib/math.bit" as math;` inside src/main.bit. That import does not depend
on the shell working directory. File operations such as `file f = "data.txt"`
do depend on the program working directory. Run package add/update from the
project root so dependency files are written where you intend. Compilation of a
nested entry source finds bit.lock by walking upward. Paths with spaces are quoted
in dependency/index records when needed; do not hand-split those records on spaces.


## Troubleshooting

| Symptom | Check |
|---|---|
| `bitc: command not found` | open a new shell, inspect PATH and the printed env-file path |
| unexpected compiler version | compare `command -v bitc`, `bitc --version`, `./bitc --version` |
| assembler/linker not found | install the target's tools; verify their executable names on PATH |
| macOS SDK lookup fails | verify Command Line Tools/SDK installation; see compiler SDK tests |
| Linux runtime loader/version error | glibc 2.34+ and `/lib64/ld-linux-x86-64.so.2` are required |
| Linux system fallback link error | only BIT_LINKER=system needs binutils and libc startup/development files |
| Windows executable will not run on the Mac | run on Windows; cross-building is not emulation |
| package has no matching version | use search; check pins and the selected index |
| package is missing from lock | add it in the project root and commit dependency files |
| raw string is not closed | choose another quote delimiter; raw backslashes do not escape quotes |
| a dynamic array index is rejected | prove its range or use get(index, fallback) |
| recover does not catch a diagnostic | distinguish build errors from runtime failures |
| program hangs waiting for a worker | check lock order and bounded channels before wait |
| new compiler build fails | keep the installed binary and capture the full bootstrap output |

A failed child program is observed through term status; it is not automatically an
application-defined term fail. Inspect status and stderr where the API exposes it.


## Changing compiler/runtime sources

1. Start from a known branch and inspect uncommitted changes before editing shared files.
2. Change the source of the runtime bridge/generator, not only its generated output.
3. Run the relevant runtime generators, then `./bitc run tools/embed_rt.bit`.
4. Build a compiler with the changed embedded runtime. A second generation may be
   needed before the compiler's own executable uses that runtime; use bootstrap.
5. Generate seeds with compiler asm for macOS arm64, macOS x86-64 and Linux x86-64;
   generate `bootstrap/bitc_x86_64-linux.elf` with `build bitc.bit --os linux`.
   Linux bootstrap uses that ELF, so update it with the assembly seeds.
6. Run bootstrap and appropriate regressions, including live platforms for their behavior.
7. Check Windows native self-hosting separately when touching compiler/runtime code.
8. Update English/Russian docs and retain reproducible measurements for ownership work.

Generated seed assembly must not be resolved or patched by hand. A history-only
commit-message rewrite should preserve each tree and author/date metadata and be
backed up separately. It changes hashes and publication needs explicit coordination;
it is not a reason to merge the old and rewritten histories together.
