# Native macOS UI — Bit 0.1.9 / ui 0.5.0

[Русский](ui-macos.ru.md)

The existing ui package now uses the same window API on macOS arm64/x86-64 and
Windows. No browser, SDL, Qt or user-installed rendering library is needed.
AppKit, Objective-C runtime, CoreGraphics and CoreText are system dependencies.

## Implementation

The optional bridge is embedded only when window/native-font operations are
compiled. Programs not using them do not load Cocoa. An installed Bit build uses
its own assembler, Mach-O writer and signer, with no clang/as/ld/codesign or SDK
in PATH. Regenerating the checked-in assembly is a maintainer task requiring
clang and Apple SDK headers: tools/make_macos_window.py, tools/embed_rt.bit,
self-build, then tools/refresh_native_seeds.py. Never hand-edit generated files.

Window creation/poll/key/present/close require the main thread and fail through
recover before touching a handle from another thread. NSWindow/NSView are created
through public Objective-C runtime calls. Each nonblocking poll pumps a bounded
number of CF run-loop sources and at most 4096 Cocoa events. Independent queues,
256-scalar UTF-8 input, key fronts, mouse buttons, wheel, resize and close requests
are copied into the existing owned WindowFrame. Navigation keys do not insert
Cocoa's private-use function-key characters.

Native coordinates are logical points, top-left origin. BGRA bytes are copied
into an sRGB CGImage with a data provider that owns their allocation. Repaint may
retain an older image safely; callers can free/reuse their frame immediately.
One software pixel maps to one point, and Cocoa scales the image on Retina.
This initial backend does not expose a separate high-resolution backing canvas.

CoreText measures/draws installed font families into a clipped grayscale mask,
then blends their coverage into the software frame. Portable aliases:
sans = Helvetica / Segoe UI; mono = Menlo / Consolas;
serif = Times / Times New Roman. Missing families fail instead of silent substitution.
Native fonts can be used without creating a window; Linux retains the pixel renderer.

## Package API

Use the existing create/begin/finish/close loop and font("sans",18).
ui.text_field is still single-line. ui 0.5.0 also adds:

- `d >> wheel`: per-frame vertical delta, positive up, 120 units per wheel notch;
  trackpad deltas may be fractional notches represented as smaller integer units.
- `d >> key_down(code)` / `key_pressed(code)`: keyboard snapshots. The native
  begin loop samples held/pressed states for the whole 0..255 code range.
- `wheel_input(delta)` alongside key_input for deterministic headless tests.

Command and Control map to 17, Option to 18, Shift to 16. PgUp/PgDn are 33/34;
Home/End 36/35. `examples/scroll.bit` demonstrates explicit offset/clipping with
wheel and page keys, including minimized/small-window handling.
There is no automatic scroll container or multiline editor yet.

IME/preedit, dead-key text composition, clipboard, undo, bidi/grapheme-aware
editing, and accessibility semantics for the software widgets remain future work.
Window operations/tests need a logged-in graphical Mac session. Linux native
windows remain a clear build error; offline pixel tests still work there.

## Validation — 2026-12-05

- Full suites: macOS 442/442, Arch 241/241, Windows 115/115 plus 89 expected
  compiler errors. Native self-builds converge on all four targets.
- `tools/test_window_macos.py`: both architectures, linked by Bit's own Mach-O
  writer. Real Cocoa window/raster capture, exact raw color/orientation checks,
  native queued key/mouse events, constructed Unicode NSEvent conversion,
  UTF-8 overflow/reset, independent windows, resize, close, 3 main-thread guards,
  stale tokens, 100 lifecycle and 1000 font-measurement cycles.
- Cocoa may re-translate synthetic queued keycodes using the live layout. Unicode
  conversion tests use explicitly constructed NSEvents; the queued physical-key
  path separately verifies actual layout text. These are not claimed as an IME test.
- Real Bit ui application opened and rendered labels/buttons/checkbox/slider/
  text field. Manual UI automation toggled the checkbox and observed a Cyrillic
  key in the text stream. Its activation click removed field focus; automated
  typing is not represented as a successful end-to-end text-field edit on Mac.
- Package offline-install suites pass on arm64/x86-64, Arch and Windows: raster,
  fonts, styles, state, Unicode field editing, wheel/page keys. Live Windows
  widgets, fonts, clipping/animation and text-field editing pass unchanged.
- Empty-PATH native builds include optional UI on Mac arm64/x86-64 and Windows;
  deterministic images require no external helpers.
- LLVM: 1000 ARM64 forms match byte for byte, 19 invalid forms rejected.
  GNU as: 5338 x86 cases including emitted Cocoa non-branches match; 48 invalid
  forms rejected. Branches are exercised by actual own-linked programs.

Self-build, three runs per version from complete source/module snapshots:
median 18.182 → 18.681 seconds (+2.7%); `mem >> used`
541229056 → 552189952 bytes (516.2 → 526.6 MiB, +10.5 MiB).
These local measurements are not a performance guarantee. Measurements and raw
logs: build/memory-profile/mac_ui_before_20261205 and mac_ui_after_20261205.
The measurement utility now copies version/release and the selected snapshot's
backend modules, rather than silently mixing current modules into a baseline.

Screenshots: build/window-macos/window-arm64.png and window-x86_64.png.
