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

Status: local preview only. Portable pixel/scaling/layout tests and Windows
cross-builds pass. Native Windows text/visual/resource tests are prepared but
have not run because the test machine's SSH service is unavailable. Publishing
the language or indexing ui 0.2.0 waits for that live validation.

Local checks: macOS **442/442**, 19 documentation examples, four native image
writers without helper utilities, and Windows payload preparation (115 executions,
89 expected build errors). Native ARM64 bootstrap and two successive x86-64 native seed self-builds converged. These counts do not
include live Windows or a fresh Arch run.
