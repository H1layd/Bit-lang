# bit roadmap and principles

**English** · [Русский](roadmap.ru.md)

A living document: where the language is going and by which rules. Updated as work goes on.

## Next four milestones

1. **Prepare the first stable release.** Make `bitc upgrade` follow published
   stable GitHub Releases instead of `main`. Remove only proven unused tracked
   artifacts, pass native checks, and prepare matching binaries and sources.
2. **JSON diagnostics.** Emit the file, line, column, error code, and message
   in a machine-readable format. Keep the existing terminal output. This makes
   diagnostics usable in CI and editors and lays groundwork for the deferred IDE.
3. **Recursive records, then JSON.** Let a `Json` record contain `mas(Json)` and
   `map(Json)`. This is the missing language support that has held up the `json` package.
4. **Inspect inferred effects.** Start with `bitc inspect` and show inferred effects
   as well as explicitly unknown calls. Defer `pure` and other restrictions until
   hidden allocations and indirect calls have been audited. See the
   [effect system proposal](effects-proposal.md).

## Principles (above any feature)

1. **Simple control over the system, out of the box.** Files, folders, processes, network, memory
   and the terminal are part of the language, not a library to install. A new feature is worth
   adding when it gives a program more control over its computer with less code.
2. **Names you can guess the first time.** No cryptic abbreviations; plain words in the spirit
   of `keep` / `each` / `has` / `sort`. Example: bit operations are `shift_left` / `shift_right` /
   `bit_and` / `bit_or` / `bit_xor` / `bit_not`, not `shl` / `shr` / `band`.
3. **Its own look.** bit has recognizable constructs, including `>>` chains and the `host` entry
   point. Keep or change each form based on how easily a reader can understand the code.
4. **Effects are visible in code.** Readers should be able to tell which operations change state.
   Assignment keeps the form `do(x >> ch(value));`.
5. **What can be proven is proven at build time:** types, empty variables, index ranges. Array length
   is also checked at run time, because another name can change the array. No new feature may weaken
   this.

## Simplify the whole language first

The first design milestone revisits the basic rules of bit. A small set of consistent rules should
be enough to learn the resulting language. Records, dictionaries, functions as values and modules
already exist; the agreed rules will apply to them as well.

- [ ] **Command names.** Find abbreviations and names whose meaning is hard to guess.
  Start with methods and agree on each new name using examples of how it is called.
- [ ] **Declarations.** Compare explicit and inferred types, uninitialized declarations and
  array creation forms.
- [x] **Blocks.** Keep `host { ... }`. Functions, conditions, loops and error handlers
  support a colon and indentation.
- [ ] **Expressions and actions.** Set one rule for `do`, `>>` and function calls. Some current
  chains can mutate data inside an expression.
- [ ] **Data operations.** Look for shared rules for indexing, slices, fallbacks, type conversions
  and sharing on assignment.
- [ ] **System operations and failures.** Compare files, sockets and processes. Identify which
  differences in passing data, getting results and handling errors can be removed.
- [ ] **Evaluate the result.** Compare before and after on a counter, array processing, copying a
  file and running a process. Count required constructs and rules the reader must remember. Agree
  on what to merge, make optional or remove. For accepted breaking changes, document migration
  and update self-hosting, examples and tests.

### Name readability

- [x] entry point: `fn main() {}` → `host { }`
- [x] bit operations: `shl…` → `shift_left` / `bit_and` / …
- [ ] `dec` — not obvious that it is a fractional number (rename candidate)
- [ ] `mas`, `conn`, `proc` — check that they read without guessing
- [x] `ch` stays in the assignment form `do(x >> ch(value));`

## Small additions — cheap, do not touch self-hosting

- [x] **Decimal input and literal consistency.** Explicit `string >> dec` and typed
  decimal input share a parser. Subnormals, signed underflow zero and signed
  overflow infinity match literal bits; invalid input and finite bounds retain
  their checks. No implicit string-to-number conversion.

- [x] **Bit operations** as `>>` methods.
- [x] **`break` / `next`** (`next` instead of `continue`: shorter, in the style of the language).
- [x] **Array operations**: `insert(i, v)` / `remove(i)` / `pop`, `first` / `last` with an optional
  fallback.
- [x] **Strings**: `split`, `trim`, `replace`, `starts`, `ends`.
- [x] **Math**: `sqrt`, `pow` (whole power), `abs`, `min` / `max`.
- [x] **`random`**: inclusive integer ranges. The seed is a hash of a word generated from OS entropy or set with `seed(word)`.
- [x] **Typed `bytes`**: read and write `u16`, `u32`, `i64`, `f32` and `f64` with explicit byte order.
- [x] **String escapes**: `\r` and escaped whitespace inside interpolated string expressions.
- [x] **Text and numbers for real programs**: `find`, `contains`, `upper`, `lower`, `code`,
  `char`, `pad`, `pad_left`, `repeat`; `hex` with a width and `fixed` for decimals;
  padding also works on numbers. Integer division into a `dec` is a build error.
- [x] **Sorting by a field**: `a >> sort(it >> f)` and `sort(it >> f, "down")` order records
  and any values by a `num` or `string` key.
- [x] **Walking a map**: `m >> keys`, `m >> values` and `for k in m` in the order entries
  were added.
- [x] **No limit on parameters**: arguments beyond the register count travel on the stack,
  so functions take as many parameters as they need.
- [x] **`pick`**: a choice by value without fall-through — `pick x { 1 { } 2, 4 { } else { } }`.
- [x] **Threads**: `thread name { ... }` starts a second flow on its own stack and
  `do(name >> wait)` joins it. Threads see globals.
- [x] **Locks**: `lock guard;`, `do(guard >> enter)` and `do(guard >> leave)` protect shared data.
- [x] **Checked manual lock ownership.** Recursive entry, leaving an unlocked lock,
  and leaving a lock owned by another thread raise recoverable failures. Per-lock
  metadata guards and non-reused thread tokens preserve aliases and thread lifetime.
  `return`, `break` and `recover` still require an explicit `leave`; inconsistent
  ordering of several locks can still deadlock.
- [x] **Immediate keyboard**: `do(term >> raw(true))` stops waiting for Enter and echoing, and
  `term >> key` returns one UTF-8 character, so interactive programs are possible.

## Control over the system

Goal: the program itself decides how system operations end, how much data to take and how long to
wait.

- [x] **Failures** — `recover { } else { }`: a failed operation goes to `else`, the program goes on;
  `term >> error` gives the error text, `term >> exit(code)` picks the exit code.
- [x] **Running programs directly** — `mas >> run`, `mas >> run("input")`, `term >> stderr`,
  `term >> status`, `do(cmd >> run)`. Both stdout and
  stderr are read concurrently. The updated Windows capture still needs a native stress test.
- [x] **`file >> move`**.
- [x] **Copy files** through a destination-directory temporary file and handle same-path operations.
- [x] **Check current bounds**, strictly parse `string >> num` and unwind `recover` on control flow.
- [ ] Reclaim strings that may escape their scope.
- [x] **Streaming**: bounded file reads and offset writes; text `recv` with a size and a timeout.
- [ ] Verify streaming on native Linux and Windows.
- [x] **Sorting**: `a >> sort` returns a copy; `do(a >> sort)` sorts in place.
- [x] **`proc` on Windows** through the system API (`OpenProcess`, `ReadProcessMemory`,
  `WriteProcessMemory`, `VirtualQueryEx`), checked on native Windows 11. The same program works on Linux.
- [x] **Native Windows run**: `tests_win.sh` checks 39 runtime tests and 53 expected compiler errors
  on Windows 11. File tests use bit itself; commands, processes, and large stdin/stderr have
  Windows variants. Only the root-directory write-denial test is skipped because it depends
  on the OS and permissions. Unexpected build failures now fail the suite. Fixed Windows exit
  codes being decoded as POSIX wait statuses. Previously fixed: files written in text mode (`\n` became `\r\n`),
  non-ASCII paths, commands and arguments broken by the ANSI code page, transliterated runtime
  messages. Windows programs are now UTF-8 throughout.
- [x] Updated runtimes passed 143/143 tests and self-hosting on native Arch Linux x86-64,
  including HOME protection, binary TCP/UDP and HTTP/TLS.
- [x] Linux in Colima: Debian, x86-64 under QEMU, unprivileged user;
  95/95 and self-hosting passed, including `remove_all` protection for HOME and its ancestors.
- [x] HOME/USERPROFILE ancestor protection passed on live Windows and was committed
  (`95be464`). The former Linux server was deleted; QEMU has intermittent emulator
  crashes. A separate native Arch Linux run has since been completed.
  After the thread lifecycle changes, two full QEMU runs passed 125/126 and 124/126;
  QEMU crashed during different tests. In 500 repetitions of one example it crashed
  once with the earlier version and four times with the new one; both core files were
  ARM64 QEMU processes. In a new paired run of 500 repetitions after stack alignment
  work, QEMU crashed eight times before and seven times after; those cores were also
  from QEMU. The final full run after the alignment fixes passed 128/128 and
  self-hosting. These measurements concerned the emulator; a later native Arch run passed 143/143.
- [x] **`d >> walk`** — every file inside a folder, nested folders included, without following links
  to folders; **`f >> modified`** — last change time.
- [x] **`connect(ms)`** — a TCP connect with a bound wait: a nonblocking socket,
  `poll`, and `SO_ERROR` on macOS/Linux; a socket timeout on Windows.
  **`term >> error_code`** — a stable numeric code of the last caught failure
  (1 refused, 2 wait ended, 3 no route, 0 no code) on macOS, Linux and Windows;
  a plain `connect` and a timed-out `recv` also fill it.

### Independence from external utilities

- [x] Remove implicit utility processes from built-in operations and default compiler builds; see
  [external-programs.md](external-programs.md) for the audit and remaining work.
  Keep explicit `run` and `start`. `os >> cpus` and `os >> procs` now use OS APIs;
  HTTP uses system libraries. ELF, Mach-O and PE now use native writers; installed
  upgrade also avoids tar/sh/chmod. First-install scripts and developer tests
  have separate requirements. See [native builds](native-build.md).

Author decision (2026-11-29): the goal is a toolchain that needs nothing besides bit itself.
Order:

1. **Linux first:**
   - [x] x86-64 encoding and ELF writing inside bitc, default build/run without as/ld
     or crt objects, native ELF bootstrap seed. glibc 2.34+ remains dynamic.
   - [ ] Runtime using direct system calls without libc; full independence is a later stage.
2. [x] **Windows:** a PE writer with `kernel32` imports, so `.exe` builds need no mingw.
3. [x] **macOS:** an arm64 encoder and a Mach-O writer that links `libSystem` dynamically and
   adds the ad-hoc code signature arm64 requires, so no Command Line Tools are needed.
   `libSystem` itself stays: Apple does not support direct system calls.
4. [ ] **HTTP:** HTTP/1.1 over bit's own sockets. TLS is a separate later decision: a TLS 1.3
   of our own (SHA-256, X25519, AES-GCM or ChaCha20-Poly1305, certificate checks, root
   store) is large and security-critical; until then HTTPS keeps using WinHTTP on Windows,
   the system library on macOS and `libcurl` on Linux.

Each writer is tested against the current `as`/`ld` output: the same program must behave the
same, and self-hosting must converge with the new path before the old one is dropped.

### Service capabilities and signals

- [x] **`ping` without an external program**: system ICMP for IPv4 and IPv6,
  tested with a fake executable on macOS, Windows, and Linux under QEMU.
  HTTP/HTTPS no longer launches the `curl` program either.
- [ ] **HTTP/HTTPS without `curl`**: on Windows `fetch`, `post`, and `download` use
  WinHTTP, validate TLS, and preserve the destination on truncated downloads. URLs
  with embedded credentials are not supported yet. Run `python3 tools/test_http_windows.py --stack-check host`
  for local Windows tests (Python 3 on Windows and OpenSSL for a short-lived test certificate are required).
  macOS uses the system libcurl library without starting a program; both architectures
  pass `tools/test_http_native.py`, including TLS and interrupted downloads. Linux
  uses `libcurl.so.4`; HTTP, TLS and downloads passed on native Arch Linux x86-64,
  alongside 143/143 tests and self-hosting. An in-project HTTP transport without
  libcurl remains separate work. Under QEMU, the full run passed 141/143: two unrelated
  tests exited 139; each passed three subsequent individual reruns.
- [ ] **Binary socket data**: `send(bytes)` and `recv_bytes(count, timeout)` are
  implemented; TCP/UDP, zero bytes, timeout and closure were tested on macOS and Linux.
  The Windows version builds but still needs to be run and tested on Windows.
  Full-width Windows `SOCKET` values and failure paths were checked with mocked calls
  in `tools/test_windows_socket_handles.py`; actual Windows testing remains.

- [x] `net >> listen(port, "address")`, `c >> peer`, `SO_REUSEADDR`, and `os >> clock`.
  Checked on both macOS architectures (217/217), Windows (54/54 plus 53 expected
  compile errors), and Linux under QEMU (109/109 plus the new error-line check).
  Fixed Linux `SO_ERROR` in `connect(ms)`, macOS `O_NONBLOCK`, its `fcntl` argument,
  and the error line. Address and port parsing is bounded. An end-to-end timeout test
  against a guaranteed nonresponding host remains outstanding.
- [x] **x86-64 stack alignment**: a static traversal of 207 macOS, 215 Linux, and
  269 Windows runtime functions found 24 call sites in Windows and 11 in macOS/Linux;
  no issues remain in that check. On Windows,
  68 test programs passed with a trap before every call; 11 selected programs were
  checked on macOS and Linux. `python3 tools/test_x86_stack_audit.py` is part of the
  regular suite; Windows also supports
  `./tests_win.sh --stack-check host`. The check analyzes RSP alignment, not shadow-space
  size, register preservation, or the correctness of external libraries.
- [x] Large local frames on Windows touch stack guard pages one at a time; a chain of
  1,200 variables passed on Windows with alignment checks before calls.
- [x] Signals through `term >> signalled`: separate child programs test SIGINT and
  SIGTERM on both macOS architectures and Linux under QEMU; Ctrl+C, Ctrl+Break and
  console close were tested on real Windows. Tests cover default behavior without
  opt-in, access from a thread and uninterrupted waits and network timeouts.
  Native Linux remains a separate check.

## System capability milestones

Status of the milestones already started. Each change ends with checks and documentation updates.

1. **Native test runs.** Done for Windows (`tests_win.sh`), including variants of tests that need
   POSIX tools on macOS/Linux. Next: a native Linux run when the VPS is available again.
2. ~~**Processes on macOS.**~~ Done: `start`, `pid`, `name`, `alive`, `wait`, `kill` and
   `"name" >> proc` work on macOS (libproc, `sysctl` for system processes); memory access is a clear
   build error there. Along the way: `kill` on a missing process (pid `-1`) on Linux would have
   signalled every process of the user — now it is a failure.
3. ~~**Working folder and environment.**~~ Done: `term >> folder`, `do(term >> go(path))`
   (`string` or `dir`), and `do(term >> env("K", "V"))`. New `run` and `start` calls inherit
   the directory and environment. Windows updates both the process environment and CRT copy.
   Tests cover saved `env` values, Unicode, spaces, invalid names, and failed directory changes.
4. ~~**File system to the end.**~~ Done: `read_only` on all three OSes; `permissions` on
   macOS/Linux with strict nine-character strings and build-time literal validation.
   `do(d >> remove_all)` removes trees without traversing link or junction targets.
   `d >> walk("info")` returns `FileInfo` records (`path`, `sz`, `modified`); ordinary files
   need no separate size/time requests. Record arrays are supported. Self-hosting converged;
   macOS: 187/187; Windows: 39 runtime checks and 53 expected compiler errors.

## Next — a stable language and a flagship project

**Packages:** nibble was implemented after the agreed checkpoint; package imports,
lockfiles, and offline package checks are included in the test suite.

**Memory:** ownership of `string`, `mas`, `map`, and records is complete, including
aliases, nested values, `recover`, threads, modules, and packages. Further internal
buffer auditing and long-running workloads remain; cycles are not collected and
`bytes` retains explicit release.

**Other directions:** an in-project HTTP transport remains unfinished; native
ELF/Mach-O/PE writers are implemented. Individual networking features need their
own checks. These are directions rather than a strict sequence; new language
decisions remain with the author.

1. ~~**Finish the current work.**~~ HOME/USERPROFILE ancestor protection passed on
   Windows, macOS, Linux under QEMU and native Arch Linux and was committed.
2. **Open the project to people.** A `LICENSE` file (the author picks the license; without one
   nobody may legally use the code). GitHub Actions: build, self-hosting and tests on macOS, Linux
   and Windows on every commit, with a badge in the README. A native Arch Linux run is complete.
   Compiler and runtime messages in English by default, Russian as an option, like the docs.
3. **Memory and long-running programs.** Define ownership for strings, arrays, maps,
   and records, returned values, and shared assignments. Reclaim objects without leaks
   or premature frees; keep explicit management of `bytes`.
   Author decision: ordinary, non-atomic reference counts. Implement `string` first,
   followed by `mas`, `map`, and records. After each stage compare self-build time and
   peak `mem >> used`; show any significant slowdown before proceeding further.
   Shared-data cycles are not reclaimed automatically. See the [memory plan](memory.md).
4. **Consistent language rules.** Complete the design milestone above: declarations,
   names, values and actions, `do`, `>>`, copying, and shared mutations. Remove ordinary
   programming limits, including mutual-recursion inference. Passing more than six
   parameters is already implemented and tested.
   Syntax and new names are decisions for the language author.
5. **Features for any program.** Threads, locks, and raw terminal input are already
   available, as are enums. Optional values (`mb`) are available too. Bounded channels for scalar values are available. Reference payloads
   are the next channel stage. Binary socket
   exchange, and talking to a running process (write stdin, read stdout). HTTP and TLS
   with an in-project HTTP transport and unsigned numbers where needed also remain.
   Every new name and syntax is agreed with the author.
6. **Libraries and convenient package installation.** Extend `use` with module namespaces
   and explicit public interfaces. Add project and dependency metadata, library versions,
   a lockfile, a local cache, and installation with one command.
   Details and the acceptance criterion are below.
7. **A stable release.** Automated macOS, Linux, and Windows checks, self-hosting,
   long-running memory tests, and clear diagnostics. Compiler binaries, simple installation,
   versions and compatibility rules, plus project checking and formatting commands.
   A "bit in an hour" tutorial, an examples gallery, an online playground if possible.
   Debug information (DWARF) so a debugger shows bit lines.
8. **A dedicated IDE for bit.** A project editor with builds, execution, diagnostics,
   navigation, and completion, followed by debugging. Write the tooling core in bit
   and exercise the language with a real application. Details and acceptance criteria follow.
9. **Recognition on GitHub.** GitHub detects languages with the Linguist library; a language is
   added by pull request, and only once it is already used widely. The requirements as stated in
   the Linguist contribution guide: at least 2000 files per extension indexed by GitHub Search
   in the last year, forks excluded, spread over different repositories — and the primary
   author's own repositories are subtracted from that count (`-user:`). Linguist says outright
   that pull requests for very new or hobby languages are closed. Also required: a TextMate
   grammar under one of the approved free licenses, added with `script/add-grammar` as a
   submodule, at least two samples with the license stated, and a link to the GitHub search
   results in the pull request. `.bit` is not taken in `languages.yml`, so no other format has
   to be told apart. Path: real users and projects → grammar for editors → PR to Linguist,
   in that order; the count grows from other people's code, not from the author's own repos.
10. **BitOS — a working name for the flagship project.** Build a system environment in bit
    and develop it into an experimental OS with a kernel, processes, and a filesystem.
    Use the project to exercise the language, extract reusable libraries, and install them
    through the package manager.

### Libraries and packages

Author-approved package handoff decisions: one command, `bit`, with `bitc` retained as
an alias; the registry is **nibble**. Initially it is a GitHub index repository without
a dedicated server; packages are published through pull requests to the index.
The intended workflow is `bit add json`, making the dependency available without manual
configuration. These details do not override the checkpoint before package-manager work.

- [ ] First agree on namespaces, public and internal declarations, libraries without
  `host`, and access to library functions. Current `use` merges file namespaces.
  Present examples to the author, then implement modules and their tests.
- [x] Package imports (author decision): a bare name is a nibble package, a quoted string is a
  local file; both take `as`: `use json;`, `use unlib as math;`, `use "test/json.bit";`,
  `use "test/unlib.bit" as math;`. No `local` keyword; the existing quoted form stays.
- [x] Package manager, first version: `bitc add/remove/update/search`, `bit.deps` (“name
  version”, `1.2` selects the latest `1.2.x`), `bit.lock` (“name version source sha path”),
  index lines “version source sha path” plus `index/names`, `bit.pkg` with `name`, `version`,
  `entry` (default `lib.bit`), `files`, `dep`. Nested dependencies, a conflict error, a cache
  in `~/.bit/nibble/<name>/<version>-<commit>/` with a completion marker, automatic downloads
  in `run`/`build`, files fetched from `raw.githubusercontent.com` at the full commit SHA
  without `git`. Offline tests: `tools/test_nibble.py` (macOS, Arch).
- [ ] Still open: content verification beyond the commit SHA (sha256 of files once bit has
  hashes), `publish`, the unified `bit` command, running the package manager inside the
  compiler on Windows, and the first real packages in the nibble repository.
- [ ] Proposals requiring agreement: `bit.deps` with “name version” lines (`1.2` selects
  the latest `1.2.x`); `bit.lock` with exact versions, HTTPS sources, and full commit SHAs;
  `index/<name>` entries containing “version git-url full-SHA”. Defer more complex version
  ranges. Define transitive dependency resolution and conflict diagnostics before
  implementing the format.
- [ ] After the checkpoint and the author's instruction: a package module written in bit,
  linked into the compiler; a unified `bit` command preserving `bitc` compatibility.
  Proposed subcommands: `add`, `remove`, `update`, `search`, `publish`; `build` / `run`
  automatically fetch missing dependencies recorded in the lockfile.
- [ ] Local offline index tests: adding packages, lock-file reproducibility,
  cache reuse, incorrect hashes and invalid names. Package downloads and verification
  must work without system `git` or other utilities. Define how package content is
  verified, including its relationship to a commit SHA or a separate archive hash,
  before implementation; test on all three systems.
- [ ] HTTPS only; no installation scripts. Package names contain 1–64 characters from
  `a-z`, `0-9`, `-`, with no paths. Verify full downloaded commit SHAs and report the index
  revision used. A mismatch produces a clear error and stops the build.
- [ ] An immutable cache at `~/.bit/nibble/<name>/<version>-<commit>/`
  (Windows: `%USERPROFILE%\.bit\nibble\...`); offline builds when every verified locked
  dependency is cached. Agree on the cache location before implementing it.
- [ ] `update`, `remove`, `search`; `publish` checks the build, entry point, and version tag,
  then prepares an index entry and PR text. The package author submits the PR.
- [ ] Prepare the index structure, publication rules, and an example package; the author
  creates the GitHub repository. Update the reference, README, and roadmap in both languages.
- [ ] First standard nibble packages: `json`, date and time (formatting, parsing, time zones),
  search patterns or regular expressions, hashes and encodings (sha256, base64, hex),
  cryptographically secure random bytes.
- [ ] Standard libraries in bit: data handling, configuration, file formats, and algorithms.
  A dedicated registry server, mirror, search, and website in bit are a later milestone.
- [ ] Acceptance criterion: a new project installs a library with one command, imports its
  public interface, and builds on another machine using the same lockfile; cached rebuilds
  work offline. Record missing language features and discuss them with the author instead
  of replacing them with external implementations.

- [ ] Windows: fix `bit.lock` discovery when importing a package from a nested project folder.
  Reproduced with the native compiler on the original nibble `main`; Windows `run`
  is also currently rejected explicitly by the compiler.

### Overlays inside another process (Present hook)

Author decision (2026-12-01): draw your own overlay directly into another program's frames,
written in bit. The overlay code runs inside the target process and hooks
`IDXGISwapChain::Present` (Direct3D 11, Windows first), so it works in exclusive fullscreen too.

Current implementation: scalar DLL output and the separate `dx11` package now
support cooperative host attachment to Present, GPU shapes, state restoration,
resize and explicit detach. See [DX11 contract](dx11.md). WARP/hardware tests
exercise 100 DLL cycles. Process injection, general managed DLL runtime, Present1,
batching and general image textures remain unfinished; the broader milestones below remain open.
Overlay initialization runs outside DllMain/the Windows loader lock.

1. [ ] **DLL output:** `bitc build x.bit --dll -o x.dll` — a PE DLL with `DllMain`, exports and
   a runtime that starts without `host`; the overlay's `init` runs on attach.
2. [ ] **Loading into a process:** `p >> load("x.dll")` for `proc` on Windows
   (`VirtualAllocEx` + `WriteProcessMemory` + `CreateRemoteThread(LoadLibraryW)`), with clear
   errors for access rights and 32/64-bit mismatch; `p >> unload`.
3. [ ] **Hooking:** find `Present` through a temporary device and swap chain, patch the vtable
   entry (first) or the function start with a trampoline (later); restore on unload.
4. [ ] **Drawing:** inside `Present` — a D3D11 render target on the back buffer, a small batched
   renderer for lines, rectangles, circles and text with a bitmap font; state saved and restored
   so the game's own rendering is untouched.
5. [ ] **`overlay` package API:** `overlay.frame(f)` registers a function called every frame;
   inside it `d >> line`, `rect`, `fill`, `circle`, `text`; `overlay.size`, `overlay.fps`;
   keyboard toggle; data shared with the host program through `proc` memory or a pipe.
6. [ ] Tests on the Windows machine: a sample D3D11 program as the target, attach, draw,
   unload, repeat 100 times without leaks or crashes.

Online games with anti-cheat treat such hooks as cheating and may ban the account; the docs and
the package say so plainly. Linux (Vulkan/OpenGL layers) and macOS (Metal) come later.

### A dedicated IDE for bit

A separate product before the OS milestone. Agree on its name, interface, and graphics
implementation with the author before development. An existing editor extension can
validate tooling along the way, but the deliverable is a dedicated IDE. Write the tooling
core in bit; plan missing UI and system facilities as language work without FFI.

1. **Prepare the compiler.** Machine-readable diagnostics with files and positions,
   symbol and type information, and resilient parsing of incomplete code. Extract shared
   compiler modules so the editor can reuse them.
2. **Editor and projects.** Open folders, browse a file tree, edit tabs, search and replace,
   save files, restore unsaved text, and configure projects. Check Russian text, Unicode,
   keyboard navigation, and large source files.
3. **Everyday development.** Build and run through `bit`, view output, stop programs,
   jump from diagnostics to source, format code, and inspect nibble dependencies.
4. **Code understanding.** Go to definition, find references, inspect types, complete code,
   and rename symbols respecting scope. Refresh information during editing without a full
   compiler self-build on each keystroke.
5. **Debugging.** First add debug information and the required compiler support, then
   breakpoints, stepping, call stacks, and value inspection. Select platform facilities
   and a debugger protocol separately; launching a program alone does not complete debugging.
6. **Acceptance criterion.** On macOS, Windows, and Linux, open the compiler source,
   edit it, build and run the result, follow diagnostics, and debug a small program.
   Reproduce IDE builds from its own source.

### BitOS: from a system environment to an operating system

The working name can change. This is a long-term goal with independently testable
milestones; the first stable bit release does not require a finished OS.

1. **A Linux system environment.** A shell written in bit, service launching and supervision,
   an event log, and file, network, and package management. Run the environment in a virtual
   machine as a usable, integrated product.
2. **Prepare for a kernel.** A separate freestanding compilation target without libc or
   host OS dependencies, a boot entry, code and memory layout, a minimal runtime, hardware
   access, and interrupt handling. The current runtime depends on system APIs;
   this milestone requires compiler and platform-layer changes.
3. **Boot a kernel in QEMU, x86-64.** Booting, serial output, memory allocation, and a timer.
   The first result is a reproducibly built image that boots and executes kernel code
   written in bit.
4. **A minimal standalone OS.** Virtual memory and process isolation, scheduling, system
   calls, basic drivers, a filesystem, and a user shell. Install and run bit programs
   inside BitOS.
5. **Self-host inside BitOS.** Port the compiler and tools: obtain source and packages,
   build programs, and rebuild the compiler from within the OS.

Each milestone must deliver a runnable result and identify concrete language limitations
encountered during development. New language mechanisms and names require author agreement.


## Core language features

- [x] **Records** with typed fields and shared updates.
- [x] **Maps** with string keys, one value type and linear lookup.
- [x] **Function values** with concrete signatures and arrow functions.
- [x] **Multi-file programs** with relative `use` directives and a shared namespace.
- [x] **Optimizing build**: constant positive powers of two use bit operations for `%`.

## Not now — honestly

- **Windows ACLs** — a separate permissions model; the `read_only` attribute is available for now.
- **General FFI bindings** — no C declarations, structs, callbacks or automatic marshalling. The explicitly approved narrow `os >> call` primitive accepts only native integer words; it is not a general binding system.
- **Unicode locales, BSD / wasm, `const`, tuples** — growth in width and comfort; we come back
  when there is a concrete need or real users. Threads, unsigned numbers, dates and time moved
  into the plan above.
