# System primitives: implementation and validation

The original `sysops` implementation was checked on 6 December 2026 and is now
included in `main`, before the compiler plugins and the move of windows into
the official `ui` plugin (`2612004`). Bit remains 0.1.9. The measurements below
describe the original implementation; they are not new measurements of the
compiler with plugins. The OS/kernel work in the other checkout was not included.

## Compatibility with compiler plugins

`tools/test_sysops_plugins.py` installs `ui` into a private compiler and checks
all five system primitives together. On window targets, the same native image
also includes the window runtime; the check does not open a window. It compares
repeated builds for all four targets with helper utilities absent from `PATH`,
then executes the native targets. AES includes a known-answer vector.

The Windows test compiler uses `.exe` filenames. The Windows regression runner
selects that compiler for the font test, while keeping the core compiler for
other tests. The original implementation and TLS status are unchanged.

Rechecked on 10 December 2026 against `2612004`: macOS 460/0, Arch 253/0,
Windows 121/0 plus 89 expected compile errors. The new integration check passed
separately on all three hosts, in addition to those suite counts. Native
self-builds converged byte for byte on all three hosts. This validation excludes
the concurrent, unfinished plugin-preservation changes to `upgrade`.

## API

| Form | Result and ownership |
|---|---|
| `random >> bytes(n)` | OS CSPRNG, 0..1048576 bytes; explicit free; independent of seed/get |
| `b >> hex`, `b >> b64` | Managed string; binary input including NUL preserved |
| `s >> unhex`, `s >> unb64` | New bytes; explicit free; invalid input fails through recover |
| `mem >> jit(n)`, `do(b >> seal)`, `b >> call(...)` | Fixed-size RW buffer, one-way RX transition, 0..6 num arguments/result |
| `os >> call("library!symbol", ...)` | Native scalar ABI, cached libraries/functions, 0..6 num arguments |
| `data >> aes256_ctr(key, iv)` | New bytes of equal length; key 32 bytes, IV 16; same operation decrypts |
| `do(c >> secure(host[, ca_file]))` | **Not implemented**; separate [TLS stage](tls-plan.md) |

No new language keywords or duplicate shorthand names. Builtin names are scoped
to the applicable types; user methods with those names on unrelated types remain
available. See [language reference](language.md) and [ownership rules](memory.md).
JIT uses AAPCS64 on ARM64, SysV on macOS/Linux x86-64, and native Windows x64 on
Windows, including its 32-byte shadow space. Raw machine code/native signatures
are not checked or sandboxed. CTR is not authenticated encryption: use a separate
HMAC key with encrypt-then-MAC as described in the reference.

## Commits and build inputs

- `9169800` — OS-backed cryptographic random buffers.
- `240752c` — native hex/base64, string lifetime regression and ARM encodings.
- `96e6eed` — JIT lifecycle, write guards and native integer ABI.
- `62935e8` — native loader/caches, UTF-8 paths, recover cleanup.
- `4174ce8` — AES-256-CTR, independent oracles and method-name compatibility.
- `a4fe20d` - aligned forward-branch relaxation and full system-section oracle.

The runtime bridge lives in `rt/system/native.c`; its four assembly slices are
produced by `tools/make_system_primitives.py` and embedded through
`tools/embed_rt.bit`. Clang is a maintenance tool for changing that bridge;
ordinary user builds and compiler self-builds consume saved/embedded code and
need no C compiler, assembler, linker or signing utility. OS libraries remain
runtime dependencies. This work does not provide a freestanding/kernel target.

A full-module oracle exposed two forward branches that could become short only
together across an alignment. Starting local branches short and widening to a
stable layout fixes it: the regression shrank from 202 to GNU as's 186 bytes;
the complete system module matches at 8267 .text bytes and 260 relocations.

The four native seeds were regenerated through `tools/refresh_native_seeds.py`;
none was edited by hand. Hashes, raw measurements and source identities are in
[validation data](system-primitives-validation.json).

## Verification

Source snapshots were isolated from both active checkouts. Native seed bootstrap
converged on macOS ARM64, macOS x86-64 under Rosetta, Arch x86-64 and Windows x64.

```text
macOS:  passed: 459, failed: 0
Arch:   passed: 252, failed: 0
Windows: passed 121, failed 0; build errors checked: 89
```

The POSIX suites include test_nibble.py, ownership/thread checks, CLI/install/
upgrade tests, sockets and native builds. Windows additionally passed package,
source-path, release, byte-codec, JIT, native-call and DLL checks; 100 DLL cycles
left the handle count unchanged (148 -> 148), with four host threads.

New focused checks cover:

- Python hex/base64 oracle for lengths 0..256; malformed padding/characters and
  a 10000-iteration managed-string lifetime regression.
- JIT machine code returning 42 and summing six arguments; Windows shadow-space
  writes/stack alignment; invalid lifecycle, sealed writes and compile-time types.
- Native six-argument weighted function, signed results, omitted zero arguments,
  nested calls, Unicode/space/`!` library paths, caching, threads and recover.
- NIST F.5.5, AES lengths 0..70, 128-bit counter carry/wrap, 32 deterministic
  random OpenSSL comparisons, 65537-byte roundtrip, invalid lengths and threads.
- All 995 ARM bridge/probe instruction forms matched LLVM. GNU as checks covered
  the compiler and system bridge; compiler .text was 3791851 bytes with 57966
  relocations matching independent of order.

The extended `tools/test_native_build.py` also builds all five primitives together
with an empty helper PATH, compares repeated builds, and executes the result on
each host. This passed on Mac, Arch and Windows for all four build targets. The
maintenance C fixture used to check native calls is not an application dependency.

Typical reproduction on the corresponding host:

```sh
sh bootstrap.sh
sh tests.sh
python3 tools/test_native_build.py
# Separate x86-64 bootstrap on Apple silicon:
arch -x86_64 /bin/sh bootstrap.sh
```

On Windows use `bootstrap.ps1`, then `python -X utf8 tools/test_windows_local.py
--compiler ./bitc.exe` and the Python checks listed in the native CI workflow.
AES OpenSSL comparisons are test-only; the AES runtime never invokes OpenSSL.

The first macOS oracle was LibreSSL 3.3.6 behind /usr/bin/openssl. A separate
upstream OpenSSL 3.6.4 run then confirmed the vectors on all four targets.
The test tool now prefers upstream OpenSSL when installed and prints its actual
version, including an explicit LibreSSL label when that is the available oracle.

## Self-build measurements

Apple M2, macOS 27.0.1. Baseline is current main `1420053`, not an older 0.1.8
release. Final implementation is `a4fe20d`; both report version 0.1.9. Compiler
source hashes are checked against those Git revisions in the measurement record.

Three final pairs alternated order: before/after, after/before, before/after.

| Metric | Before | After | Observed change |
|---|---:|---:|---:|
| Median self-build wall time | 17.107 s | 17.903 s | +4.65% |
| Median reported peak | 525.70 MiB | 541.84 MiB | +3.07% |
| Highest peak in the three runs | 527.70 MiB | 543.31 MiB | +2.96% |

Earlier three-run stage medians were 17.884 s before changes, 17.997 s after
random bytes, 18.157 s after codecs, 19.009 s after JIT, 20.798 s after native
calls, and 18.162 s after AES. Some intermediate peaks/times varied markedly;
those isolated medians do not establish an improvement or a regression. The
alternating final comparison gives the useful whole-change estimate here.

Extra compiler source and embedded runtime strings have a compilation cost. The
new runtime caches are opt-in and are not activated by self-compiling the
compiler, so these numbers are not a measurement of a live library/key cache.
Use `tools/measure_self.py` with old/new source snapshots and their respective
compilers to repeat the comparison; keep raw samples, not only an average.

## Remaining TLS work

The task allows TLS to be a separate stage after the first five. The inspected
experimental client is not accepted as verified HTTPS: its certificate parser
needs critical-extension and constraint handling. The implementation plan keeps
OpenSSL on Linux/macOS, SChannel on Windows, mandatory chain/host verification and
SNI, and routes every conn I/O method through the TLS state. See
[TLS design and acceptance tests](tls-plan.md). No plaintext fallback or insecure
mode is proposed.
