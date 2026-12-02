# Native Linux build

Work in progress: `bitc build` still uses the system assembler and linker.
`backend/x86_encode.bit` is the first isolated part of a native x86-64 assembler,
written in Bit. It contains no calls to external utilities.

The encoder covers integer moves and extensions, arithmetic, `test`, shifts,
rotates, multiply/divide, conditional moves and `setcc`, stack operations and
indirect calls/jumps. It also covers the SSE forms emitted by the compiler and
runtime (`movq`, scalar/vector moves, comparisons, arithmetic, masks and shuffles).
Operands include 8/16/32/64-bit integer and XMM registers, memory with
base/index/scale/displacement, and numeric RIP-relative addresses. Unsupported
forms fail; there is no fallback to another assembler. `backend/assemble.bit`
adds sections, symbolic and numeric labels, direct branches with relaxation,
data directives and ELF relocation records in memory. `backend/elf.bit` is a
prototype ELF writer with its own `_start`, dynamic tables, hash, eager GOT and
six-byte PLT entries. It is not connected to `bitc build` yet. The custom hello ELF and compiler ELF
have run on Arch x86-64. The system build path remains unchanged.

On Linux with GNU binutils, run:

```
python3 tools/test_own_x86.py --report build/own-x86.tsv
python3 tools/test_own_x86.py --assembly bootstrap/bitc_x86_64-linux.s --report build/own-x86-compiler.tsv
```

The report lists each instruction, our bytes, GNU `as` bytes, and equality.
GNU `as`, `objcopy`, and `nm` are test oracles only. The test compares complete
instruction bytes, including immediate selection, prefixes, ModR/M and SIB.
Invalid forms are tested separately.

`--assembly` additionally checks every distinct non-branch instruction from the
given assembly file. Symbolic RIP operands are replaced with numeric zero for
both encoders. This checks instruction encodings, not symbol resolution or
relocations; direct branches are counted and explicitly deferred.

The agreed ELF design is fixed-address `ET_EXEC` at `0x400000`, eager GOT binding
(`DT_FLAGS: DF_BIND_NOW`, `DT_FLAGS_1: DF_1_NOW`), simple indirect-jump PLT entries,
and `R_X86_64_GLOB_DAT` for imported data, without COPY relocations. It includes
the dynamic hash, symbol, string and RELA tables, the Linux interpreter, and
dynamic libc/libdl/libpthread dependencies. `_start` will preserve `rtld_fini`,
align the stack and call `__libc_start_main`. The system path remains the default
until native self-hosting converges. libc replacement and other targets are
outside this stage.

Next: connect the writer and executable-file mode
to `BIT_LINKER=own|system`, then run the complete Arch suite and native
self-hosting, measuring time and file size. System remains the default.

Whole-section comparison (GNU ELF binutils; use `--as-tool x86_64-elf-as` on macOS):

```
python3 tools/test_own_assemble.py --assembly tests/asm/layout.s tests/asm/branches.s tests/asm/float.s bootstrap/bitc_x86_64-linux.s
```

It compares section bytes, sizes and alignment, and relocation type/target/addend
without order. Local symbols are normalized to their section and offset for both
objects. Default text padding above 31 bytes is currently rejected explicitly.
The object builder is not yet a general-purpose assembler.

The compiler now converts decimal constants to IEEE bits itself and emits
`.quad 0x…` with the original spelling in a comment on all four targets. This
avoids GNU as decimal-rounding differences at halfway and subnormal boundaries.
`backend/float_bits.bit` uses integer arithmetic and nearest-even rounding;
binary64 regression values are checked against reference IEEE-754 bit patterns.
The runtime input policy remains unchanged; its known differences are in the roadmap.

Prototype writer check (static, on macOS/Linux):

```
python3 tools/test_own_elf.py --output build/own-hello.elf
```

The probe builds its writer once using the existing compiler, then runs the writer
with `as`/`ld` traps. The test checks ELF headers, dynamic dependencies, hash chains,
GLOB_DAT relocations, local GOT values, startup bytes and PLT targets. On Arch,
add `--execute` to run hello and check its output and exit status; without that
flag the test remains static. The probe currently writes raw bytes;
setting executable file mode will be part of the compiler integration.

Encoding reference: [Intel SDM](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html).
ELF reference: [gABI dynamic linking](https://gabi.xinuos.com/elf/09-dynamic.html).

## Dependency audit: 2026-12-02

A live Arch Linux x86-64 check established the following:

- The writer produced the same hello ELF with an empty PATH as in the trap-based
  check. It ran with exit 0 and output `test 152 host, number 1`.
- The current Linux compiler seed matched GNU as: `.text` was 3,072,501 bytes;
  all 49,876 relocations matched by type, symbol and addend, ignoring order.
  Layout, branch and floating-point fixtures also matched.
- The writer linked the compiler seed into a 4,678,208-byte ELF in one measured
  18.0-second run. That compiler ran `--version` and emitted Linux assembly.
- Fourteen documented runtime examples passed through that compiler's `asm`,
  the custom writer and native execution, with an empty PATH throughout.
  Coverage included strings, arrays, records, closures,
  enums, optional values, bytes, recover, files, threads, locks and channels.
  These are smoke checks, not the complete regression suite or converged self-hosting.
- The ordinary compiler's `build` failed at the assembler step with an empty PATH.
  Compiler integration is still missing.

| Part | Dependencies that remain |
|---|---|
| Encoding / section assembly / ELF writing | Bit modules; no external tool calls found in these modules |
| Already-built native writer | Linux loader and libc; observed through its dynamic dependency table |
| Generated hello ELF | `/lib64/ld-linux-x86-64.so.2`, `libc.so.6`, `libdl.so.2`, `libpthread.so.0` |
| Current ordinary Linux build | system `as`, `ld`, libc startup objects and libraries |
| Initial writer compilation | existing compiler and its system build toolchain |
| Verification scripts / GNU comparison | Python and reference GNU binutils; test dependencies |

Thus the custom byte generation works without assembler/linker executables in
these checks, but neither the complete build command nor the generated program
is independent of everything except itself. System libraries remain intentional
in this first stage. No syscall-only runtime or other executable format was added.

To repeat the live hello test on native Linux x86-64:

```sh
python3 tools/test_own_elf.py --compiler ./bitc --execute --output build/own-hello.elf
```
