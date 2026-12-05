# Window text input — Bit 0.1.8 / ui 0.4.0

[Русский](window-text-input.ru.md)

The reported limitation was real: virtual-key events could not provide characters
in the active keyboard layout. WindowFrame now contains `text: string` and
`text_overflow: bool`. The existing first 17 fields retain their offsets.

## Runtime contract

Each window queues up to 256 Unicode scalars (1024 UTF-8 bytes) independently.
Poll returns an owned string snapshot, empties that window's queue and clears
overflow. Polling a sibling window can dispatch messages without consuming this
window's text. Retained strings remain valid after new polls, record cleanup and
window destruction. Creator-thread checks still apply to window operations.

WM_CHAR is decoded from UTF-16, with repeats; WM_UNICHAR accepts full scalars.
Paired surrogates may span polls. Invalid sequences become U+FFFD; a pending high
surrogate remains pending until the next character or loss of focus. CR becomes
LF, Tab remains; other C0/C1 controls and DEL are dropped. Overflow drops newest
scalars and is explicitly observable. IME composition/preedit is not exposed.

`ui_text_width(text, family, pixels)` uses native font rules and DrawTextW metrics,
releasing the temporary font/DC on success and validation failures. It does not
need a window. On non-Windows targets the primitive fails through recover.
No external helper executable or additional DLL is shipped.

## Package

nibble ui 0.4.0 requires Bit 0.1.8. `text_field(id, initial)` is single-line,
with persistent internal cursor/selection/scroll state. It supports Unicode
code-point insertion/deletion, click/drag, Shift selection, Home/End, Ctrl+A,
Backspace/Delete, Enter submit and horizontal scrolling. Input with AltGr is not
intercepted as Ctrl+A. Use Segoe UI or another installed font for normal text.
See the package README and examples/input.bit for a complete application.

This is not yet a full note editor: no multiline wrap/vertical scroll, clipboard,
undo, word navigation, bidi caret layout, grapheme-aware editing or IME preedit.
The 4096-code-point field limit is checked; incoming excess is flagged. Escape,
Tab and outside clicks remove focus; Tab does not yet visit the next field.

## Validation — 2026-12-05

- macOS: 442/442; native self-hosting converges. Package offline-install suites
  pass on arm64 and x86-64, including 4 new input tests.
- Arch: 241/241, bootstrap converges; offline installed ui/test pass.
- Windows: 115/115 plus 89 expected compiler errors; bootstrap, executable
  formats, package installation, source paths, release CLI and DLL checks pass.
  Offline ui/test pass with the Windows-native compiler too.
- Live window runtime: Latin, digits, space, Cyrillic, controls, 4-byte characters,
  invalid/split UTF-16 pairs, WM_UNICHAR, repeats, overflow/reset, independent
  windows and retained-string lifetime. Existing owner checks, resize, keyboard,
  mouse, stale tokens and 100 open/close cycles also pass.
- Actual installed ui: mouse focus, Cyrillic typing, cursor, Backspace/Delete,
  Shift selection/replacement and Enter submission. A real Windows screenshot is
  saved under build/ui-input-final/text-input.png. Existing buttons, checkbox,
  slider, fonts, clipping and animation pass.
- Font drawing/measurement: 1000 cycles, GDI count 1 → 1. This checks GDI object
  stability, not proof that every possible allocation/error path is leak-free.

Reproduce: `python3 tools/test_window_windows.py --text-input --host dtwin`.
In nibble: `python3 tools/test_ui_package.py --compiler /path/bitc --windows-host dtwin`.
The desktop controllers require an active logged-in Windows desktop.

## Self-build measurements

Three interleaved before/after runs, from the corresponding instrumented compiler
sources with identical backend modules: median 20.511 → 19.995 seconds;
`mem >> used` 388579328 → 407732224 bytes (370.6 → 388.8 MiB).
Individual before peaks: 373506048–427556864; after: 386023424–471777280 bytes.
This noise is larger than the median difference; do not infer an exact allocation
cost or a speed gain. An initial run during concurrent validation gave 17.827 →
20.694 seconds and 491323392 → 354893824 bytes; those timings were not comparable.
Raw measurements are in build/memory-profile/input-interleaved.json.

Key actions are per-frame snapshots, not a fully ordered event stream. Several
editing actions between polls can coalesce; this API is not an event-replay editor.
