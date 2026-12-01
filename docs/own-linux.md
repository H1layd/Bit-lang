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
data directives and ELF relocation records in memory. ELF file output and integration with `bitc build` are the next step.
The system build path remains unchanged.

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

Next: implement the ELF writer, execute hello on Arch, then connect it to
`BIT_LINKER=own|system`. System remains the default until the complete Arch
suite and native self-hosting pass.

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
binary64 regression values are checked with Python `struct.pack('<d', float(s))`.
The runtime input policy remains unchanged; its known differences are in the roadmap.

Encoding reference: [Intel SDM](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html).
ELF reference: [gABI dynamic linking](https://gabi.xinuos.com/elf/09-dynamic.html).
