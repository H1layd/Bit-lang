# Release readiness

[Русский](release-readiness.ru.md)

## Intended audience

An early preview for users who can build native software and report reproducible
problems. The API and source format may change. The full tests are evidence for
the listed cases; they do not prove that every possible program is correct.

## Checks

Audit results: macOS **418/418**, Arch **227/227**, Windows **106/106**, plus
88 Windows build-error checks. Native Windows self-hosting also converged.

- Fresh checkout bootstraps from committed seeds (Linux ELF, macOS assembly) and converges.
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

## Known limits

- Targets: macOS arm64/x86-64; Linux and Windows x86-64. No Linux arm64 backend.
- Linux uses its own ELF writer and glibc 2.34+; macOS/Windows still need build tools.
- The installer/updater supports macOS and x86-64 Linux, not Windows.
- HTTP uses system libcurl on macOS/Linux and WinHTTP on Windows.
- Windows windows require Windows 10+, explicit close and creator-thread access.
- `bytes` requires explicit free; shared reference cycles must be broken manually.
- Locks are not automatically released on return or recover; misuse can deadlock
  or cause undefined behavior. Shared data must obey one synchronization protocol.
- Channels currently accept scalar values; reference payloads are a later stage.
- Recursive records are not supported yet; the requested JSON model is pending.
- term fail retains a copy of its text until process exit, as documented.
- Raw strings currently occupy one source line.
- Do not run multiple installations/upgrades concurrently for one BIT_HOME.

## Publication

Do not infer package publication from local commits. Each index SHA must refer to
a reachable commit containing that package, and the index must be published last.
History translation changes SHAs; repair package indices and retain a backup and
an old-to-new commit map. Publishing rewritten history requires an explicit
force-with-lease push by the repository owner.

Own Linux checks include fresh bootstrap with as/ld traps, matching ELF seed and
rebuilt compiler bytes, build/run without helper tools and atomic output replacement.
The Windows compiler also produced an ELF that ran on Arch.
