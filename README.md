# bit


Development version **0.2.0**: [changelog](CHANGELOG.md).
**English** · [Русский](README.ru.md)

**bit** is a statically typed systems language for direct, readable control over a
computer. Files, directories, processes, sockets, the terminal and raw memory are
part of the language. The compiler is written in bit and compiles itself.

This is an **early preview** for experimentation and feedback. Interfaces can change.
The project has native tests on macOS, Arch Linux and Windows; this is not a promise
that every program or platform configuration has been verified.

- [Start here](#start-here)
- [What is built in](#what-is-built-in)
- [Supported targets and dependencies](#supported-targets-and-dependencies)
- [Installation](#installation)
- [Build from the repository](#build-from-the-repository)
- [Run, build and inspect assembly](#run-build-and-inspect-assembly)
- [Read the language](#read-the-language)
- [Strings, interpolation and raw text](#strings-interpolation-and-raw-text)
- [Data and optional values](#data-and-optional-values)
- [Files, memory and failures](#files-memory-and-failures)
- [Programs and shells](#programs-and-shells)
- [Modules and packages](#modules-and-packages)
- [Threads, channels and native UI](#threads-channels-and-native-ui)
- [Limits to know before writing a project](#limits-to-know-before-writing-a-project)
- [Documentation map](#documentation-map)
- [Tests and contributing](#tests-and-contributing)
- [Repository layout](#repository-layout)
- [License](#license)


## Start here

1. Install the compiler or bootstrap it from this repository.
2. Save the program below as `hello.bit`.
3. Run `bitc run hello.bit`, or `./bitc run hello.bit` for a repository build.
4. Continue with the [tutorial](docs/tutorial.md), then the [language reference](docs/language.md).
<!-- bit-example: hello -->

```bit
host {
    print("hello, bit");
}
```
Output: `hello, bit`. `host` is the entry point; no `main` function is needed.

## What is built in

| Area | Examples |
|---|---|
| Values | `num`, `dec`, `bool`, UTF-8 `string` |
| Structured data | `mas`, `map`, `record`, `enum`, optional `mb(T)` |
| Functions | named functions, function values, closures, custom `>>` methods |
| Filesystem | text/binary files, offsets, directories, walks, permissions |
| System | arguments, environment, current directory, processes, clocks |
| Network | IPv4 TCP/UDP, binary sockets, DNS lookup, ping, HTTP through OS libraries |
| Concurrency | threads, locks, bounded channels with scalar payloads |
| Native graphics | native windows, pixel presentation and input snapshots |
| Packages | nibble index, manifests, dependencies and lockfiles |


## Supported targets and dependencies

| Target | CPU | Notes |
|---|---|---|
| macOS 13+ | arm64, x86-64 | own assembler/Mach-O writer and ad-hoc signature |
| Linux | x86-64 | own assembler/ELF writer; glibc 2.34+ |
| Windows | x86-64 | own PE writer; Windows 10+ and Universal CRT |

Linux arm64 is not implemented. See [native executable generation](docs/native-build.md).
Builds on all supported targets use the own encoders and executable writers by
default. There are no assembler/linker, SDK or code-signing utility requirements.
System libraries remain dependencies: HTTP uses libcurl on macOS/Linux and
WinHTTP on Windows. Explicit `run`, `shell` and `start` launch programs requested
by your code. First installation and developer tests have additional requirements.


## Installation

The installer supports macOS and x86-64 Linux. It needs `curl`, `sh` and
`sha256sum` or `shasum`. Linux needs glibc 2.34+. This script does not install
on Windows; see [native builds](docs/native-build.md).

```sh
curl -fsSL https://github.com/H1layd/Bit-lang/releases/latest/download/install.sh -o install-bit.sh && sh install-bit.sh
```
After a stable GitHub Release is published, this installs its native compiler
and matching sources for `bitc plus`. It does not install from `main` if there is
no stable release. Open a new terminal:

```sh
bitc --version
bitc upgrade --check
bitc upgrade
```
`upgrade` updates the language; `update` updates packages. The prior installed compiler
is retained as `bitc.old`. `BIT_HOME` chooses a different installation/cache folder;
`BIT_NO_MODIFY_PATH=1` disables installer edits to startup files. Run one installation
or upgrade at a time for the same `BIT_HOME`. Full details: [CLI and installation](docs/cli.md).


## Build from the repository


```sh
git clone https://github.com/H1layd/Bit-lang.git
cd Bit-lang
./bootstrap.sh
./bitc --version
```
Native seeds build the next generation; bootstrap checks identical bytes after
two self-builds. Windows uses `./bootstrap.ps1` and its PE seed. Python, C
compilers and external assemblers/linkers are not needed for normal builds;
some developer generators/tests use them. `bitc --version` prints `bitc 0.2.0`;
`--version --verbose` includes the source commit or `dev`.


## Run, build and inspect assembly


```sh
bitc run hello.bit
bitc build hello.bit -o hello
./hello
bitc asm hello.bit > hello.s
bitc run app.bit -- first "argument with spaces"
```
`run` builds a temporary executable and starts it directly. `build` keeps an executable;
`-o` chooses its path. `asm` prints assembly. Arguments after `--` belong to the program.
On Windows use `build` and then start the `.exe`; `bitc run --os windows` is rejected.

```sh
bitc build hello.bit --arch x86_64 -o hello-x86
bitc asm hello.bit --os linux > hello-linux.s
bitc build hello.bit --os windows -o hello.exe
```
All four target pairs can be cross-built directly, without a cross toolchain.
Execute the result on its target OS; x86-64 macOS programs need Rosetta on an
arm64 Mac. `asm` remains available for inspection. See the
[target matrix](docs/cli.md#target-matrix).


## Read the language

`>>` chains an operation from its receiver. `do(...)` marks an action statement.
`ch` rebinds an existing variable; `=` introduces it. Field/container changes mutate
shared data, while rebinding a variable leaves its aliases attached to the old value.
<!-- bit-example: basics -->

```bit
fn add(num a, num b) { return a + b; }
host {
    num answer = add(20, 22);
    dec ratio = 7.0 / 2;
    bool ready = answer == 42;
    print(answer);
    print(ratio);
    print(ready);
}
```
<!-- bit-example: methods -->

```bit
fn scaled(num value, num factor) { return value * factor; }
host {
    print(4 >> scaled(3));
}
```
A custom `value >> scaled(3)` calls `scaled(value, 3)`. Record fields and built-in
methods retain their defined meaning; explicitly qualify a module method when needed.


## Strings, interpolation and raw text

<!-- bit-example: raw -->

```bit
host {
    string source = r'host { print("test"); }';
    string path = r'C:\work\new\';
    string name = "bit";
    print(source);
    print(path);
    print("name: {name}");
}
```
Ordinary strings interpolate `{expression}`. Write `{{` and `}}` for literal braces.
Escapes include `\n`, `\r`, `\t`, backslash and quotes. Raw strings begin with `r`
immediately before either quote, preserve backslashes/braces, and occupy one source
line. A matching quote closes a raw string even after a backslash; choose the other
quote delimiter when necessary. Strings are UTF-8: `sz` counts characters, while
`bytes` exposes encoded bytes. Case conversion currently handles ASCII letters.


## Data and optional values

<!-- bit-example: arrays -->

```bit
host {
    mas values = (3, 1, 2);
    mas even = values >> each(it * 2) >> sort;
    print(even >> join(","));
    mas alias = even;
    if (alias >> sz) > 0 { do(alias >> set(0, 4)); }
    print(even >> each(it * 2) >> join(","));
    print(values >> join(","));
}
```
`mas` is a homogeneous array; `map` has string keys and one value type; `record`
provides named typed fields. Arrays/maps/records share their underlying data on
assignment. `keep` filters, `each` maps, and sorting in an expression returns a copy.
Enums provide distinct named values and print their member names.
<!-- bit-example: optional -->

```bit
fn positive(num value) {
    if value > 0 { return value; }
    return none;
}
host {
    mb(num) result = positive(0);
    print(result >> has);
    print(result >> get(42));
    mb(num) zero = 0;
    print(zero >> has);
    print(zero >> get);
}
```
`none` is absence, not zero or an empty string. Test presence with `has`; unwrap
with `get` or a lazy fallback `get(default)`. Nested `mb(mb(T))` is not supported.
The [reference](docs/language.md) defines payload restrictions and enum rules.


## Files, memory and failures

<!-- bit-example: files -->

```bit
host {
    dir folder = "bit-example";
    do(folder >> make);
    file report = folder >> file("report.txt");
    do(report >> write("first\n"));
    do(report >> append("second\n"));
    print(report >> read >> trim);
    print(report >> sz);
}
```
<!-- bit-example: recover -->

```bit
host {
    recover {
        num value = "not-a-number" >> num;
        print(value);
    } else {
        print("invalid number");
    }
    print("after recover");
}
```
File paths are `file`/`dir` values, not automatically opened handles. `write`
replaces content; `append` adds content. Relative paths use the program's current
directory. Read failures can be caught by `recover`; build errors cannot.

Strings and managed containers use reference counting. `bytes` needs explicit
`free`. Sockets, windows, process waits and locks have their own lifecycle rules.
See [memory and resources](docs/memory.md) before sharing data across threads.


## Programs and shells

These fragments belong inside `host` or a function:

```bit
mas command = ("git", "status", "--short");
string output = command >> run;           # direct executable + arguments
print(output);
do("ls | wc -l" >> shell);               # explicit system shell
string legacy = "whoami" >> run;          # compatible string shell form
```
An argument array preserves spaces and special characters within each argument;
it does not interpret pipelines or a sequence of shell commands. `shell` is for
shell syntax such as `|`, `>`, and `&&`. `string >> run` remains an alias for the
shell path. Shell syntax differs between POSIX `/bin/sh` and Windows `cmd.exe`.
Use `term >> status` for the last exit status; `mas >> run` also exposes stderr.


## Modules and packages

Split a program into files with `use "lib/math.bit" as math;`. Module paths are
relative to the file containing the import. Use `math.function(...)` or
`math.Record`; record fields still use `>>`. Bare imports such as `use test;`
refer to nibble packages, not local files.

```sh
bitc search
bitc add test
bitc add strx 0.1.1
bitc update
bitc remove strx
```
<!-- bit-example: package-test -->

```bit
use test;
host {
    do(test.add("sum", () -> test.eq(1 + 1, 2)));
    do(test.run());
}
```
Run package commands in your project folder. `bit.deps` records requested
versions; `bit.lock` records the selected commit and package source. Keep both in
version control. Published package availability is defined by the index; local
package commits do not publish themselves. The [package guide](docs/packages.md)
covers `test`, `strx`, `web`, `proxy`, `ui`, offline indices and authoring packages.


## Threads, channels and native UI

<!-- bit-example: channels -->

```bit
chan(num) queue(2);
host {
    thread producer {
        do(queue >> send(10));
        do(queue >> send(32));
        do(queue >> close);
    }
    num total = 0;
    while true {
        mb(num) item = queue >> recv;
        if not (item >> has) { break; }
        do(total >> ch(total + (item >> get)));
    }
    do(producer >> wait);
    print(total);
}
```
A thread sees globals and program functions, not local variables of the enclosing
function. Join threads with `wait`. Channels synchronize queue operations and
return `mb(T)` on receive; close the queue to communicate end-of-stream. Mutable
shared variables still need locks. Locks are manual and are not released on
return or recover. See the [tutorial](docs/tutorial.md) and [channel contract](docs/channels.md).

The official `ui` plugin provides `ui_window`, `WindowFrame`, input snapshots and BGRA frame presentation on macOS and Windows.
The immediate-mode `ui` package adds drawing and widgets. Window operations check
the creating thread. Linux window calls are build errors. See the
[window reference](docs/language.md#window-native-macos-and-windows-windows) and [package guide](docs/packages.md).


## Limits to know before writing a project

- Automatic reference counting does not collect shared cycles. `bytes` has manual lifetime.
- Locks must be released on every exit path. Ownership misuse is a recoverable failure;
  waiting on several locks in an inconsistent order can still deadlock.
- Channels currently accept scalar types and enums, not reference payloads.
- Recursive record fields can use `mas`, `map` or `mb` for finite values. A JSON package is separate from the record model.
- TCP/UDP socket addresses use numeric IPv4; DNS resolution is a separate operation.
- TCP reads return chunks, not whole application messages. Define framing in your protocol.
- Window handles require explicit close and creator-thread access. There is no Linux UI backend yet.
- Default builds use native ELF/Mach-O/PE writers; explicit `BIT_LINKER=system` still needs its platform tools.

See the [release-readiness notes](docs/release-readiness.md) and [roadmap](docs/roadmap.md)
for the distinction between implemented behavior and future work.


## Documentation map

| Read this | When |
|---|---|
| [Documentation index](docs/README.md) | choose a route through the documentation |
| [Tutorial](docs/tutorial.md) | learn with complete runnable programs |
| [CLI and troubleshooting](docs/cli.md) | install, build, pass arguments, select targets |
| [0.1.2 preview notes](docs/release-0.1.2.md) | corrective release and packaging |
| [0.1.3 font preview](docs/release-0.1.3.md) | native fonts and validation status |
| [Language reference](docs/language.md) | look up syntax, types and methods |
| [Memory and resource lifetime](docs/memory.md) | understand sharing, cleanup and manual resources |
| [Package guide](docs/packages.md) | use and publish nibble packages |
| [Channels](docs/channels.md) | check blocking and close behavior |
| [External programs audit](docs/external-programs.md) | see which operations launch processes |
| [Own Linux backend](docs/own-linux.md) | Linux build path, remaining libraries and verification |
| [Roadmap](docs/roadmap.md) | see planned language and tooling work |


## Tests and contributing


```sh
./bootstrap.sh
./tests.sh
./tests_win.sh dtwin-wan
python3 tools/test_docs.py --compiler ./bitc --nibble ../nibble/nibble
```
The Windows host alias is an example of a configured test machine, not a public
service. Python-based extra checks require Python; some checks need cross-toolchains,
Rosetta or test certificates. The default bootstrap and finished programs do not
need the Python test runner.

For a bug report include the smallest `.bit` file, the exact command, compiler
version, OS/CPU, expected and actual output, and whether it happens after a clean
bootstrap. Add a regression for compiler/runtime changes, update both language
versions, regenerate native seeds with the compiler, and check supported targets.
Never hand-edit generated listings or native seeds. Do not mix unrelated working-tree
changes into a release. [CLI](docs/cli.md) explains the developer workflow.


## Repository layout

| Path | Purpose |
|---|---|
| `bitc.bit`, `backend/`, `version.bit`, `release.bit` | compiler and its source helpers |
| `rt/` | checked-in assembly runtimes and native bridge sources |
| `bootstrap/` | four native compiler seeds and the source manifest |
| `bootstrap.sh` | seed build and self-hosting convergence |
| `install.sh` | installer for macOS/x86-64 Linux |
| `examples/` | example programs |
| `tests/`, `tests.sh`, `tests_win.sh` | regressions and host-specific runners |
| `tools/` | runtime generators, ownership probes, benchmarks and doc checks |
| `docs/` | guides, reference and implementation notes |


Compiler assembly listings are generated under `build/bootstrap-asm/` when needed;
only the four native bootstrap executables are versioned. Build outputs, analysis
reports, logs and backups stay local and are ignored by Git.


Report security issues through the [security policy](SECURITY.md).

## License

[Apache License 2.0](LICENSE) with the documented runtime exception. Programs built
with bit, including the embedded runtime, may be distributed under any terms without
runtime attribution. Packages use the licenses declared by their authors.

Windows DLLs: `bitc build library.bit --dll --export add`. See [the scalar DLL ABI](docs/windows-dll.md).

Separate nibble `dx11`: Windows DLL Present rendering. See [the bridge contract](docs/dx11.md).

Native macOS UI (Bit 0.1.9, nibble ui 0.5.0): [API, tests and limits](docs/ui-macos.md).
