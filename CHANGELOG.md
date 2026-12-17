# Changelog

[Русский](CHANGELOG.ru.md)

## 0.2.0 — in development

- Prepare native release builds for macOS (ARM64 and x86-64), x86-64 Linux, and
  x86-64 Windows. Build identity remains a separate full source commit SHA.
- Move installation and `bitc upgrade` to published stable GitHub Releases. An
  absent or invalid release does not install from `main`. The release manifest
  ties the binaries and compiler sources for `bitc plus` to one tagged commit.
- Preserve the native self-build check, backup, rollback and module-plugin
  carryover. Existing explicit offline mirrors are still supported.
- Fix whole-number and decimal input boundaries and compiler path narrowing;
  correct nested calls and closures, file and string cleanup, and package
  resolution and update diagnostics. Keep the existing language syntax.
- `--diagnostics=json` gives CI and editors JSON errors with file, line,
  column, code and message. Normal terminal diagnostics remain the default.
- Record fields can recurse through `mas`, `map` and `mb`. Required fields
  cannot form cycles without a finite constructor. The JSON tree model is now
  possible. A separate JSON parser package is outside this release.
- `bitc inspect` provides a read-only effect report with transitive effects,
  allocations and explicit unknown calls. `pure` and effect restrictions are
  intentionally deferred.

## After 0.1.9 — system primitives and compiler plugins

- `bitc upgrade` keeps your plugins: function plugins are carried into the new build and the compiler is installed with them. If it does not build with them it is installed without plugins and says so; plugins that replace compiler functions are left behind with a note. The upgrade test covers both cases.

- Move the window, drawing and DX11 runtime out of the compiler into the official `ui` plugin (`bitc plus ui`). The core shrinks by about 450 KB of source; windows are linked only when a program uses them, on Windows too. A program that opens a window without the plugin gets a clear message. Assembly for windows on macOS (arm64, x86-64) is identical to before, on Windows it differs by one blank line.

- Let plugins replace functions of the compiler itself: a file with `# patches:` and `# compiler:` header lines swaps the named functions and keeps each original as `name_original`. A plugin made for another compiler version, two plugins replacing one function, or a missing function are refused before anything changes; `bitc plus --diff file.bit` shows what would be replaced. Example `banner` plugin and tests added.

- Add compiler plugins: `bitc plus file.bit` adds functions with their own machine code, `bitc plus` lists them with sha256, `bitc minus name` removes one. The compiler rebuilds itself, verifies the result and keeps `bitc.old`; failures change nothing. Two example plugins (`bits`, `cycles`) and a sandbox test cover add, use, list, confirmation, rollback and removal. `plugins.bit` joins the source manifest.

- Regenerate all four native seeds; add system-primitive CI/oracle coverage and record successful full macOS/Arch/Windows checks. Prefer and identify upstream OpenSSL in AES tests. TLS remains a separate documented stage with mandatory certificate/host validation.

- Fix mutually dependent forward branches across x86 alignment by starting short and widening until stable; the new aligned-forward regression and complete system module match GNU as.

- Add portable AES-256-CTR as data >> aes256_ctr(key, iv), with NIST/OpenSSL vectors, partial blocks, counter carry, explicit ownership and temporary-state wiping. New method names preserve user methods on unrelated types.

- Add os >> call with up to six native integer arguments, UTF-8 library paths, locked library/function caches and recoverable loader errors. Balance duplicate Windows entropy-library references.

- Add fixed-size JIT buffers, one-way RX sealing and calls using each target's native integer ABI. Writes to sealed buffers fail through recover; Windows reserves 32 bytes of shadow space.

- Add native bytes hex/base64 encoding and strict decoding, with Python oracle tests.
- Complete ARM64 byte/halfword unscaled loads/stores and signed byte loads used by the bridge.

- Add random >> bytes(n), OS cryptographic entropy independent of the seeded PRNG.
- Validate size 0..1048576, preserve manual bytes ownership and diagnose repeated
  frees of new buffers before allocator address reuse, with locked bookkeeping.
- Add four-target regressions for entropy buffers, bounds, seeds, reuse and threads.
- Keep release/version metadata unchanged; work is isolated in a separate checkout.

## 0.1.9 — 2026-12-05

- Add an optional native macOS window/font backend for arm64 and x86-64:
  AppKit events, BGRA/sRGB frames, CoreText fonts, UTF-8 input and main-thread checks.
- Embed generated bridge assembly; installed builds still use no external tools.
- Extend the native encoders for the used ARM64 bitfield/vector/scalar forms and
  packed SSE moves/conversions, with LLVM/GNU byte comparisons.
- Add portable font aliases; nibble ui 0.5.0 exposes wheel and page-key snapshots.
- See [macOS UI support and limits](docs/ui-macos.md).

## 0.1.8 — 2026-12-05

- Add per-window UTF-8 typed text and an overflow flag to WindowFrame. Decode
  WM_CHAR surrogate pairs/repeats and WM_UNICHAR; retain independent snapshots.
- Add native text-width measurement for caret placement in nibble ui 0.4.0.
- The package adds a single-line text field with selection, editing and scrolling;
  a multiline editor and IME composition remain future work.
- See [window text input](docs/window-text-input.md).

## 0.1.7 — 2026-12-05

- Add DX11 font resources, UTF-8/Cyrillic text, layout measurements, multiline
  grayscale masks and dynamic signed-integer labels for nibble dx11 0.2.0.
- Cache bounded R8 text textures and release fonts/masks on font free or detach;
  restore the shape shader and host pipeline after text rendering.
- Allow immutable literals and borrowed internal string parameters in DLLs;
  keep public exports scalar and reject escaping/mutable/managed strings.
- Encode the used rep stos forms directly; test against GNU as.
- See [text API and validation](docs/dx11-text.md).

## 0.1.6 — 2026-12-05

- Validate the canonical IDXGISwapChain interface before calling swap-chain
  methods. A device pointer previously caused an access violation; it now returns
  E_NOINTERFACE without installing a hook.
- Expand DX11 regressions for boundary arguments, error latching, tokens, resource
  bindings/predication, RGBA/BGRA and sequential/flip-discard presentation.
- Preserve the original test failure when a crash prevents screenshot creation.
- The separate nibble dx11 0.1.1 fixes circle error latching and valid offscreen
  circle handling. See [the audit report](docs/dx11-audit.md).

## 0.1.5 — 2026-12-05

- Add the opt-in native DX11 DLL bridge for the separate nibble `dx11` package:
  cooperative instance Present hook, embedded GPU shaders, shapes, alpha and clip.
- Restore D3D11.1 context state and release back buffers before forwarding Present;
  require render-thread installation and explicit quiesced detachment.
- Add implicit x86 shifts and checked lock/cmpxchg encoding, compared with GNU as.
- Fix literal-brace escaping in the runtime embed generator and regenerate all
  four native bootstrap seeds. See [DX11 support and limits](docs/dx11.md).
- This is a local preview version, not a published GitHub Release.

## 0.1.1 — 2026-12-02

- Restore upgrades from pre-0.1 compilers, which checked the staged executable's
  plain `--version` output for a source hash. The archive-stage compatibility
  response adds build identity on stderr; installed version output stays clean.
- Add a regression for the legacy probe and an offline migration test accepting
  an actual archived compiler. Keep the 0.1.0 tag unchanged.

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
