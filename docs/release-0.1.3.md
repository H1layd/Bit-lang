# 0.1.3 preview: native fonts

[Русский](release-0.1.3.ru.md)

Windows drawing packages can select installed font families and pixel sizes with
`ui_font_height` and `ui_draw_text`. The renderer handles UTF-8 conversion, literal
ampersands, line breaks, clipping and grayscale glyph coverage in BGRA buffers.
Font, DC and bitmap objects are released per call, including failure paths.
Unknown families raise recoverable errors rather than silently falling back.

The `ui` package 0.2.0 adds `d >> font("Segoe UI", 18)`, aliases sans/mono/serif,
scaled pixel fonts, and widget heights/hit areas based on the chosen font. Existing
text/label signatures and default 5x7 pixel rendering are preserved. Pixel mode
works on all existing targets; native families require Windows. Headless calls
on other targets raise a recoverable platform error. Custom TTF loading and text
editing are outside this change. The Windows native writer also recognizes the
UCRT memset import used by the text-mask renderer.

Five paired ARM64 self-builds: median 16.747 -> 16.857 s (+0.7%); largest peak RSS
498.5 -> 505.2 MiB (+6.7 MiB). Both compiler revisions were measured on the same
machine, alternating order. Raw samples are under build/font-benchmark/.

Status: locally validated preview; not published yet. Checks on 2026-12-04:

- macOS: **442/442**, both ARM64 and x86-64 fixtures; native seed self-builds converge.
- Arch Linux: **241/241**, native bootstrap and self-build convergence.
- Windows: **115/115** executions and **89** expected build errors. Native bootstrap
  converges; its compiler is byte-identical to the cross-built native PE seed.
- Native Windows package, source-path, release CLI and own-image tests pass.
- UI: installed families, lowercase/Cyrillic, clipping, validation and widget input
  pass on a live Windows desktop. After 1,000 rendering cycles GDI objects remain
  **1 -> 1**. A four-family demo window was opened, captured and closed successfully.
- 19 documentation examples and all 14 currently indexed package imports pass.

The UI test driver synchronizes the real cursor before injecting mouse messages;
slider drag assertions remain enabled. The source package is installed through an
offline index for these checks. Publish Bit 0.1.3 before the ui 0.2.0 index, since
native font rendering needs the new runtime primitives.
