# Windows DLL target (initial scalar ABI)

[Русский](windows-dll.ru.md)

```bit
num stored = 7;
fn add(num a, num b) { return a + b; }
fn get() { return stored; }
fn set(num value) { do(stored >> ch(value)); }
```

```sh
bitc build library.bit --dll --export add --export get --export set -o library.dll
```

`--dll` selects Windows x86-64 on any compiler host. Explicit non-Windows targets
are rejected. Repeat `--export NAME` for each public function. Without `-o`, the
output is the source basename plus `.dll`. `asm --dll --export NAME` shows the
function wrappers. Only `BIT_LINKER=own` is supported: the compiler encodes PE32+
itself, including exports, system imports and base relocations. No assembler,
linker, C compiler or Windows SDK is needed to build a Bit DLL from committed
compiler sources/seeds. The operating system's runtime libraries remain required.

## ABI

Public names are exact ASCII identifiers, without internal Bit name mangling.
Only named functions explicitly listed with `--export` appear in the export table.
Their argument types must be concrete: `num`, `dec`, `bool`. Return type is inferred
and must be one of those or no value. Up to 16 parameters are supported.

| Bit | Native Windows x64 type |
| --- | --- |
| `num` | signed 64-bit integer (`int64_t`) |
| `dec` | IEEE binary64 (`double`) |
| `bool` | one-byte C/C++ boolean (not the 32-bit Win32 BOOL typedef) |
| no result | `void` |

The export wrapper implements the Microsoft x64 ABI: positional integer/float
registers, stack arguments and nonvolatile registers. It translates to Bit's
internal word-based calling convention, including double values and booleans.
Bit functions call each other normally; the adapter exists only at the DLL edge.
Do not call internal Bit labels as foreign functions. C++ exceptions/SEH unwind
across Bit frames are not supported.

## Initial target restrictions

A DLL source has no `host {}` block. `DllMain` returns success without running Bit
code, initializing the host console or installing process handlers. Scalar global
variables are initialized from num/dec/bool literals directly in the PE image;
negative literals are allowed. Computed global initializers are rejected.

Public exports and local storage remain scalar. Since 0.1.7, internal functions
may borrow immutable string parameters originating in literals; those strings
cannot be returned, reassigned, interpolated or stored in locals/globals. This
path performs no string ownership/registry calls. Exported string parameters and
managed string operations, containers, records, closures, raw-memory objects,
recover, locks and Bit-created threads are rejected. Their runtime ownership, shutdown and unload contracts need
a separate implementation before being exposed by a general DLL ABI. Host threads
may call independent scalar exports concurrently; synchronize mutable globals in
the host, and join all callers before `FreeLibrary`. No function pointer may be
used after unload. Unhandled Bit runtime failures still terminate the process;
guard arithmetic inputs rather than relying on cross-DLL exception propagation.

## Normal loading and tests

A host can use normal `LoadLibraryExW` and `GetProcAddress`. The tests use a Python
host and do not write into, inject into or patch another process:

```sh
python3 tools/test_dll.py --compiler ./bitc --host dtwin
```

The fixture checks deterministic output with an empty helper PATH, valid export
and relocation directories, invalid builds preserving an existing output, mixed
integer/double/bool arguments, 16 stack/register arguments, recursion, scalar
globals and four host threads. It reserves the preferred image base so Windows
must load elsewhere, then performs 100 real load/free cycles and checks globals
reset and the process handle count returns to baseline.

This is the compiler foundation for a separate `dx11` package. Swap-chain hooks,
GPU drawing, attaching to another process and the overlay lifetime protocol are
not implemented by `--dll`.

## DX11 bridge (0.1.5)

The separate nibble `dx11` package can be compiled into this DLL target. It uses
an opt-in native Present bridge; ordinary programs and DLLs that do not call the
DX11 intrinsics do not include it. See [DX11 contract](dx11.md).

Text support: [DX11 fonts and text](dx11-text.md).
