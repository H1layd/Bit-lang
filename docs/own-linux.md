# Native Linux build

Work in progress: `bitc build` still uses the system assembler and linker.
`backend/x86_encode.bit` is the first isolated part of a native x86-64 assembler,
written in Bit. It contains no calls to external utilities.

The current subset encodes integer `mov`/`movabs`, `add`, `or`, `adc`, `sbb`,
`and`, `sub`, `xor`, `cmp`, register `push`/`pop`, immediate `push`, `ret`,
`nop`, `leave`, `cqo`, `syscall`, and `ud2`. Operands include 8/16/32/64-bit
registers and base/index/scale/displacement memory addresses. Unsupported forms
fail; there is no fallback to another assembler. Labels, relocations, SSE,
branches, directives, and ELF output are not implemented yet.

On Linux with GNU binutils, run:

```
python3 tools/test_own_x86.py --report build/own-x86.tsv
```

The report lists each instruction, our bytes, GNU `as` bytes, and equality.
GNU `as`, `objcopy`, and `nm` are test oracles only. The test compares complete
instruction bytes, including immediate selection, prefixes, ModR/M and SIB.
Invalid forms are tested separately.

The agreed ELF design is fixed-address `ET_EXEC` at `0x400000`, eager GOT binding
(`DT_FLAGS: DF_BIND_NOW`, `DT_FLAGS_1: DF_1_NOW`), simple indirect-jump PLT entries,
and `R_X86_64_GLOB_DAT` for imported data, without COPY relocations. It includes
the dynamic hash, symbol, string and RELA tables, the Linux interpreter, and
dynamic libc/libdl/libpthread dependencies. `_start` will preserve `rtld_fini`,
align the stack and call `__libc_start_main`. The system path remains the default
until native self-hosting converges. libc replacement and other targets are
outside this stage.

Next: expand instruction coverage and symbol fixups; match GNU branch relaxation
and compare relocation records by type, symbol and addend; produce a hello ELF;
then run the complete Arch suite and native self-hosting, measuring time and size.

Encoding reference: [Intel SDM](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html).
ELF reference: [gABI dynamic linking](https://gabi.xinuos.com/elf/09-dynamic.html).
