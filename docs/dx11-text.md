# DX11 text — Bit 0.1.7 / nibble dx11 0.2.0

[Русский](dx11-text.ru.md)

Create fonts after attaching, on the render thread; retain their numeric tokens
and reuse them in each frame. See the package's `examples/text.bit` for a complete
DLL with two font families, Cyrillic, multiline text and a changing integer.

```bit
num font = dx11.font("Segoe UI", 20);
# Inside frame:
do(dx11.text(20, 190, "Привет, мир!", 0xFFEAF2FF, font));
do(dx11.number(20, 230, index, 0xFF80BFFF, font));
num width = dx11.text_width("Привет, мир!", font);
num height = dx11.text_height("two\nlines", font);
num line = dx11.font_height(font);
# Before replacing this font:
do(dx11.font_free(font));
```

The first two text arguments are position, not font size. Font size is a pixel em
value (6..256); line height comes from actual font metrics. Names select installed
Windows families, case-insensitively. Missing families fail instead of substituting
silently. At most 32 fonts may be live. Font creation, measurement and freeing may
run outside the callback on its owner thread. Drawing belongs inside the callback.
Uninstall releases every font and cached mask. Old font tokens are rejected.

`text`, `font_free` return zero or a negative sign-extended HRESULT; `font` returns
a positive token or a negative error. Width/height are nonnegative, or negative
HRESULTs on failure. Empty captions measure 0×0 and draw nothing. Newlines, tabs,
ampersands, Cyrillic and UTF-8 work through Windows DrawTextW layout. Color is
straight `0xAARRGGBB`; the current scissor applies. Integer number rendering and
measurement cover the whole signed 64-bit range with locale-independent digits.

## Ownership and rendering

Internal DLL functions may now borrow immutable string parameters originating
in literals. The compiler emits no retain/own/drop operations for those arguments.
They cannot be returned, reassigned, interpolated, captured in managed values or
stored in local/global string variables. Public exports still accept only the
previous scalar ABI. Dynamic counters use `number`/`number_width`; full managed
DLL strings remain a separate runtime/unload task.

GDI rasterizes a grayscale mask into a top-down memory DIB; it does not paint the
host window. A cached immutable R8 texture and embedded text pixel shader draw
six vertices. No runtime HLSL compiler, external executable or third-party font
library is used. Each visible label takes one Draw. The shape shader is restored
immediately afterward, the text SRV is unbound, and the complete host context state
is restored by the existing Present bridge. Cached views therefore do not retain
unneeded per-frame back buffers or interfere with resize.

The LRU cache is limited to 64 labels and 16 MiB of logical mask/key/UTF-16 data;
actual driver allocations and temporary GDI memory are additional. Labels accept
at most 16 KiB UTF-8, layout dimensions ≤4096 each and at most 4 Mi pixels.
Missing/invalid fonts, oversized input and stale tokens return checked errors.
GDI objects, CPU buffers and GPU references are cleaned up on their error paths.
There is no font-file loading, color emoji, explicit bold/italic/rotation or glyph
batching. The existing cooperative-host, owner-thread and quiesced-unload contract
continues to apply.

## Validation

```
python3 tools/test_dx11.py --packages /path/to/nibble --host dtwin --hardware --text
```

The package's `tests/text.bit` checks two font families, size changes, 6/256 pixel
limits, line/space metrics, empty and oversized input, missing fonts, 32-font
exhaustion/free/stale tokens, signed integer extrema, clip and transparent text,
100 changing cached labels, and a shape drawn after text. Generated user assembly
is checked for absence of string ownership calls. Separate scalar DLL tests cover
borrowed parameters and compile-time rejection of exported/returned/mutable strings.

Eight graphics configurations passed: hardware/WARP × BGRA/RGBA ×
sequential/flip-discard, with 100 DLL cycles each. Sequential tests read GPU pixels;
flip-discard tests validate actual desktop pixels, not undefined discarded buffers.
Host shaders, resources, buffers, samplers and predication are checked afterward.
Resize/minimize/restore and stable idle GDI/USER/handle counts are checked.

Full checks: macOS 442/442, Arch 241/241, Windows 115/115 plus 89 expected
compiler errors. All four native self-build targets converge. Offline package
installation and text DLL compilation pass on all three systems; the Windows-
native compiler's DLL also passes live hardware RGBA text checks. Scalar DLLs
with borrowed internal strings pass native loading, relocation and 100 unloads;
unsupported string paths are rejected without overwriting existing output.

Self-build medians (three `mem >> used` samples per version), 0.1.6 → 0.1.7:
17.501 → 16.841 seconds;
533184512 → 534249472 bytes
(508.48 → 509.50 MiB).
The ~1 MiB peak increase is small. Timing under concurrent validation load does
not establish a speed improvement.

Maintenance order: regenerate HLSL bytes on Windows with
`tools/compile_dx11_shaders.py`, regenerate bridge assembly with
`tools/make_windows_dx11.py`, run `tools/embed_rt.bit`, self-build, then refresh
all native seeds. Generated assembly/seeds are never edited by hand. The added
rep stos byte/word/dword/qword encodings match GNU as. Local logs and screenshots
are under `build/dx11-text` and `/tmp/bit-dx11-text-*`.
