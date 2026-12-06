# Changelog

[Русский](CHANGELOG.ru.md)

## Unreleased — system primitives

- Kernel target: examples of a scheduler with priorities and sleep, the VGA text screen and the PS/2 keyboard; the boot tests press keys and read the screen buffer through QEMU's control channel.
- Kernel target: preemption and processes. A context is a frame address everywhere: `cpu >> stack` makes one, `cpu >> swap` saves and continues them, and the new `cpu >> resume(next)` continues another context when an interrupt handler ends; continuing a ring 3 context points its interrupts and `syscall` at its own kernel stack. Examples: a physical page allocator, preemptive tasks, two ring 3 processes in separate address spaces.
- Kernel target: interrupt handlers are type-checked at build time; every interrupt saves the SSE state, so handlers may use `dec`; the heap is safe to use from handlers and stops at 64 MiB; `cpu >> on(256, handler)` handles the `syscall` instruction with the same frame; `mem >> regions` returns the physical memory map.
- Kernel target: `cpu >> stack/swap` (tasks and context switch), `cpu >> user_init/user` (ring 3, GDT/TSS), `int 0x80` system calls, and interrupt handlers receive the saved register frame as a third argument.
- Add the bare-metal target: `bitc build file.bit --os bare` writes a freestanding multiboot x86-64 image (no OS, libc or tools); `bitc run --os bare` boots it in QEMU. New `cpu` object (ports, interrupts with bit handlers, CR3, MSR) and `mem >> read/write` for kernels; example kernels and boot tests.
- Add the x86-64 instructions `cli sti hlt pause int3 cld iretq cpuid rdtsc rdmsr wrmsr`, port `in`/`out`; ARM64 `sbfx extr umaddl smaddl` and immediate `ror`; x86 `shrd shld`.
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
