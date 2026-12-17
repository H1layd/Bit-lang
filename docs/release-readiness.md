# Release readiness

[Русский](release-readiness.ru.md)

## Intended audience

An early preview for users who can build native software and report reproducible
problems. The API and source format may change. The full tests are evidence for
the listed cases; they do not prove that every possible program is correct.

## Checks

Current checkpoint (2026-12-04): macOS **442/442**, Arch **241/241**, Windows **115/115** plus **89** build-error checks. Native self-builds converge. Font and UI desktop/resource checks pass; see [0.1.3 notes](release-0.1.3.md). This checkpoint is local and has not been published.

Previous complete platform audit: macOS **421/421**, Arch **230/230**, Windows **106/106**, plus
88 Windows build-error checks. Native Windows self-hosting also converged.

- Fresh checkout bootstraps from committed seeds (native ELF/Mach-O/PE) and converges.
- Full suite on macOS arm64/x86-64 and live Arch x86-64, plus live Windows x86-64.
- Native Windows compiler self-hosting, nibble and source-path tests.
- Installer and updater in an isolated HOME: first install, shell PATH, repeated
  install, update, invalid source, corrupt archive, failed executable permissions
  and failed installation rename. Failures must preserve the installed binary.
- The real GitHub installation, metadata query and forced upgrade were checked
  before this audit; the audit adds local fault tests to that working path.
- Window pixels, orientation, mouse/keyboard, resize, wrong-thread errors, stale
  handles and 100 open/close cycles on a logged-in Windows desktop.
- Standard packages test/ui: offline installation, logic and ownership checks;
  ui widgets additionally checked on a real Windows desktop.

Reproduce the core checks with `./bootstrap.sh`, `./tests.sh`,
`./tests_win.sh dtwin-wan` and `python3 tools/test_window_windows.py --host dtwin-wan`.
The nibble repository has separate package tests. Host aliases and cross-toolchains
are test-environment configuration, not language runtime dependencies.

For the subsequent native-assembler optimization, see [performance measurements](performance.md):
macOS and Windows were rerun, while a fresh Arch run is still pending.

## Known limits

- Targets: macOS arm64/x86-64; Linux and Windows x86-64. No Linux arm64 backend.
- Default builds use native ELF/Mach-O/PE writers; macOS 13+, glibc 2.34+ or Windows 10+/UCRT are required.
- The shell installer supports macOS/Linux; native upgrade also works on Windows.
- HTTP uses system libcurl on macOS/Linux and WinHTTP on Windows.
- Windows windows require Windows 10+, explicit close and creator-thread access.
- `bytes` requires explicit free; shared reference cycles must be broken manually.
- Locks are not automatically released on return or recover; ownership misuse raises a recoverable failure,
  while inconsistent ordering of several locks can still deadlock. Shared data must obey one synchronization protocol.
- Channels currently accept scalar values; reference payloads are a later stage.
- Recursive records support finite trees through arrays, maps and optionals; required by-value cycles are rejected. A JSON package is separate.
- term fail retains a copy of its text until process exit, as documented.
- Raw strings currently occupy one source line.
- Do not run multiple installations/upgrades concurrently for one BIT_HOME.

## Publication

To prepare an unpublished compiler release from an exact, clean, checked-out
commit, run `python3 tools/package_release.py --tag vX.Y.Z --output build/release`.
The tag must match `release.bit`. Then run
`python3 tools/test_package_release.py --packages build/release`. The destination
must be new or empty: previous release assets are never deleted or mixed in.
Once the native gates pass, publish the artifacts and `bit-release-v1.txt`
together under the matching stable GitHub tag. The packager itself creates
no Git tag and publishes nothing. `SHA256SUMS` is not a developer signature.

Do not infer package publication from local commits. Each index SHA must refer to
a reachable commit containing that package, and the index must be published last.
History translation changes SHAs; repair package indices and retain a backup and
an old-to-new commit map. Publishing rewritten history requires an explicit
force-with-lease push by the repository owner.

Own Linux checks include fresh bootstrap with as/ld traps, matching ELF seed and
rebuilt compiler bytes, build/run without helper tools and atomic output replacement.
The Windows compiler also produced an ELF that ran on Arch.

## 0.1.0 native-build validation

macOS 421/421, Arch 230/230 and Windows 106/106 plus 88 rejected builds passed.
The Windows compiler separately passed package receipts, offline nibble installs,
background release checks, replacement of its running EXE and all four own image
writers with an empty tool PATH. Code-signature page hashes matched hashlib;
58,731 emitted ARM64 encodings matched LLVM with 11 invalid forms rejected.
On Arch, 81,356 x86 encodings matched GNU as; the whole compiler text was
3,558,027 bytes with 54,152 matching relocations. Tool-oracle counts depend on the
exact generated seed. See [native builds](native-build.md) for measured overhead.

These are local results. No GitHub publication or public first-install test of
this new native protocol is implied. Publish nibble's source commits before its
index; ui 0.1.1 is prepared separately. Old package SHAs still require their
compatibility archive tags to remain reachable.
