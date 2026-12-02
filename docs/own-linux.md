# Native Linux build

[Русский](own-linux.ru.md)

Linux x86-64 `bitc build` and `bitc run` use the assembler and ELF writer inside
bitc by default. They do not invoke `as`, `ld`, `chmod` or a shell, and do not read
crt1.o/crti.o/crtn.o. macOS and Windows also use native image writers; see [native builds](native-build.md).

## Selecting the path

```sh
bitc build app.bit --os linux -o app
BIT_LINKER=own bitc build app.bit --os linux -o app
BIT_LINKER=system bitc build app.bit --os linux -o app
```

Unset BIT_LINKER means own. Only own and system are accepted on every supported target. There is
no automatic fallback on an unsupported instruction or writer error. The explicit
system path is retained for diagnosis/comparison and requires GNU as/ld plus libc
startup/development files. The same setting selects native/system linking on macOS and Windows.
A Mac or Windows compiler can also write a Linux ELF; that does not emulate Linux.

## Remaining dependencies

The output is a fixed-address ET_EXEC ELF at 0x400000, not PIE or static:

| Part | Requirement |
|---|---|
| Generated program | glibc 2.34+, `/lib64/ld-linux-x86-64.so.2` |
| Dynamic dependencies | libc.so.6, libdl.so.2, libpthread.so.0 |
| Optional Linux HTTP | libcurl.so.4, loaded when HTTP is used |
| Normal Linux build | bitc itself; no binutils or libc startup objects |
| Linux bootstrap | committed ELF seed, glibc, shell and basic file utilities |
| Installer | shell, tar and basic utilities; curl for online download |
| Reference tests | Python and GNU binutils for comparisons |

This removes external assembler/linker processes; it does not replace libc with
system calls. Modern glibc integrates pthread/dl implementation into libc but
compatibility library names remain DT_NEEDED entries.

## Implementation

- `backend/x86_encode.bit` encodes the x86-64 integer/SSE subset emitted by bitc.
- `backend/assemble.bit` handles sections, symbolic/numeric labels, branch
  relaxation, alignment, data directives and relocation records in memory.
- `backend/elf.bit` resolves local addresses and writes ELF, its own `_start`,
  dynamic hash/symbol/string tables, six-byte PLT entries and GOT relocations.
- `_start` preserves rtld_fini, aligns the stack and calls __libc_start_main.
- Eager binding uses DF_BIND_NOW/DF_1_NOW. Imported data uses GLOB_DAT, never COPY.
- GNU version tables request GLIBC_2.34 for __libc_start_main, GLIBC_2.14 for
  memcpy and GLIBC_2.3 for realpath. Unversioned references can bind compatibility
  ABIs: old realpath rejects a NULL destination and broke the HOME removal guard.
- Output is staged in a private folder beside the destination, saved, marked
  executable through chmod's library API and renamed into place. A failed stage
  preserves the previous destination; replacing the running compiler works.

This is not a general-purpose assembler. Unsupported forms fail explicitly;
text alignment padding above 31 bytes remains unsupported. Decimal constants
are emitted as IEEE bit patterns in `.quad` on all four targets, with source
spelling in comments. Runtime decimal input is a separate policy.

## Seeds and self-hosting

Linux bootstrap copies `bootstrap/bitc_x86_64-linux.elf` to its work folder and
runs it; it does not assemble the `.s` seed. The compiler builds the next
compiler, which builds itself again, and bootstrap compares assembly output.
The ELF seed and three assembly seeds must be regenerated together:

```sh
./bitc asm bitc.bit --arch arm64 > bootstrap/bitc_arm64.s
./bitc asm bitc.bit --arch x86_64 > bootstrap/bitc_x86_64.s
./bitc asm bitc.bit --os linux > bootstrap/bitc_x86_64-linux.s
./bitc build bitc.bit --os linux -o bootstrap/bitc_x86_64-linux.elf
```

The ELF seed is a generated executable, not handwritten source. Regeneration
and native self-hosting are its checks. macOS also bootstraps from native Mach-O seeds. Do not silently use a stale ELF after changing compiler sources.

## Verification

```sh
python3 tools/test_own_build.py --compiler ./bitc
python3 tools/test_own_elf.py --compiler ./bitc --execute
python3 tools/test_own_x86.py --assembly bootstrap/bitc_x86_64-linux.s
python3 tools/test_own_assemble.py --assembly tests/asm/layout.s tests/asm/branches.s tests/asm/float.s bootstrap/bitc_x86_64-linux.s
```

`--execute` requires native Linux x86-64; omit it for static ELF checks on Mac.
On macOS use --as-tool x86_64-elf-as for whole-section comparison and
--tool-prefix x86_64-elf- for instruction checks. GNU tools are the test oracle,
not a production dependency of the own path.

The build regression checks default/explicit own selection, deterministic bytes,
paths with spaces, executable mode, failure cleanup and preserving an existing
output. On Linux it also checks run input/arguments/status and replacing the
running compiler. Tool traps catch accidental helper launches.

The initial live audit passed hello, a generated compiler ELF and fourteen
runtime examples with an empty PATH. Integrated self-hosting then converged in
both assembly and executable bytes with an empty PATH. Complete platform-suite
results and remaining limits belong in the release-readiness report.

References: [Intel SDM](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html),
[gABI dynamic linking](https://gabi.xinuos.com/elf/09-dynamic.html).

## Self-build cost on Arch

Measurements on 2 December 2026 used source snapshots before/after integration.
An instrumented compiler copy printed `mem >> used` after build (peak process RSS
on Linux). Time is the full build command; size is the resulting compiler.

| Path | Seconds | Peak MiB | Bytes |
|---|---:|---:|---:|
| before-system | 11.155 | 147.34 | 4659856 |
| after-own | 31.583 | 409.93 | 4924152 |
| after-system | 12.279 | 174.52 | 4905560 |
| after-own | 31.252 | 421.53 | 4924152 |

This small, non-isolated run partly overlapped other tests. It shows a substantial
own-assembler cost, not a precise sustained speed ratio. Source sizes differ, so
the new compiler with system linking is listed separately. Own assembler memory
and speed optimization remain follow-up work; explicit BIT_LINKER=system is kept
for comparison. This stage does not replace libc.
