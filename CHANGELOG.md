# Changelog

[Русский](CHANGELOG.ru.md)

## 0.1.0 — 2026-12-02

Initial preview release. APIs and source compatibility may change before 1.0.
A local version/tag does not publish a GitHub Release by itself.

- Native executable writers for macOS arm64/x86-64, Linux x86-64 and Windows
  x86-64. Default builds need no external assembler, linker, SDK or signing tool.
  System libraries remain required; macOS images target macOS 13+.
- Native bootstrap seeds and checked self-hosting. The explicit `system` builder
  remains available for diagnostics; there is no automatic fallback.
- Native language updates from an exact commit manifest and host seed, with two
  matching self-builds and a backup. Installed upgrade needs no tar/sh/chmod,
  including replacement of a running Windows compiler.
- Package receipts show version, installed size, declared release date, license
  and exact source link. Repeat add preserves pins and explains available updates.
  Invalid or unavailable bit.pkg metadata produces an actionable source error.
- Clean semantic version output; verbose build identity and cached, background
  update notices on stderr. Development builds and CI skip automatic checks.
- Full native regressions: macOS 421, Arch 230, Windows 106 plus 88 build-error
  checks. Additional checks cover all image formats, signatures and native updates.

The native self-builder currently costs more time and memory than Apple tools;
see [measurements and dependencies](docs/native-build.md). Effects are a
[design proposal](docs/effects-proposal.md), not a new implemented language feature.

For subsequent releases, bump release.bit before producing seeds and recording
validation. Use a patch version for fixes and a minor version for new pre-1.0
features; record compatibility changes explicitly. Publish source commits and
matching native seeds together, then the release tag. Package versions and their
immutable index records are maintained independently in nibble.
