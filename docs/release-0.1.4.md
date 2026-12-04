# 0.1.4 preview: scalar Windows DLLs

[Русский](release-0.1.4.ru.md)

`bitc build library.bit --dll --export add -o library.dll` builds a Windows x64
DLL with the native PE writer, without helper tools. Exports adapt the Microsoft
x64 ABI to Bit's internal calling convention. The initial supported boundary is
num/dec/bool/void, up to 16 parameters; scalar globals use literal initializers.
`DllMain` performs no user work. See [the complete contract](windows-dll.md).

This is the first compiler stage for a separate dx11 package and Present overlay.
It is not a GPU renderer, injector or Present hook. Managed DLL state, callbacks,
raw-memory objects, recover and Bit-created threads need further work. The previous
window-upload DX11 experiment was saved outside Git rather than mixed into this
change. The ui package and the nibble index were not changed.

Checks on 2026-12-04:

- macOS **442/442**; native ARM64 bootstrap converged.
- Arch **241/241**, native bootstrap converged; native compiler also builds DLLs.
- Windows **115/115 + 89** expected build errors, both cross-built test executables
  and a fresh native bootstrap/compiler. Native Windows package and release tests pass.
- DLL tests: deterministic output with empty helper PATH; invalid builds preserve
  existing files; real Windows relocation with the preferred base occupied;
  mixed scalar arguments, 16 arguments, recursion, globals and four host threads.
- 100 real DLL load/free cycles reset globals. Handles stayed **266 -> 266** with
  cross-built DLLs and **148 -> 148** in the separate native Windows test host.

A final paired ARM64 self-build measured **17.675 -> 17.181 s**, peak RSS
**502.2 -> 486.1 MiB**. A development pair had gone the other way (15.665 ->16.451 s,
503.9 ->506.2 MiB). These are small descriptive samples with different development
snapshots; they do not establish a performance improvement or regression. Raw
final samples are in build/dll-benchmark/final.json locally.

Local preview; no push or release publication performed.
