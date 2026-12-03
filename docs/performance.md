# Performance measurements

[Русский](performance.ru.md)

Compilation speed and executable speed are separate measurements. A faster native
assembler can reduce build time while producing exactly the same program.

## Native ARM64 assembler, 2026-12-03

On the Apple M2 macOS ARM64 development machine, the previous compiler and the candidate
compiled the same current `bitc.bit` and backend modules. The baseline executable
was saved before the optimization (repository baseline `0869e2f`). Both used
`BIT_LINKER=own` and disabled update checks. Four paired self-builds alternated
baseline/candidate order; the machine ran no other intentional heavy workload.
These are local observations, not a cross-platform performance guarantee.

| Self-build measurement | Baseline | Candidate |
|---|---:|---:|
| Median wall time | 18.816 s | 15.629 s |
| Range across four samples | 18.680–19.520 s | 15.400–16.443 s |
| Largest observed peak RSS | 524.2 MiB | 497.8 MiB |

Raw self-build seconds: baseline `[18.680232, 19.519928, 18.770924, 18.861093]`;
candidate `[15.540565, 15.399999, 15.716940, 16.442655]`.

The median build time fell by 16.9% (about 1.20× throughput). Peak RSS varies with
the operating system; these four samples do not establish a general memory saving.
The final self-built compiler images were byte-identical, SHA-256
`7d1e56d7c2aedd001d3a116bc4032e17d340b061cffcb4abccd733c7c9be798c`.
The earlier comment/numeric-label shortcuts alone saved only about 1%, so the
larger result should not be attributed to those shortcuts.

ARM instructions were previously encoded as numbers, formatted as `.long` text,
then parsed back into numbers by the common assembler. The ARM adapter now passes
one encoded word per source line into the shared layout engine. Directives,
labels, alignment and relocation handling still use the same engine. Lines with
no encoded instruction use -1; valid instruction words are unsigned 32-bit values.
The 32-byte array header, reference ownership and runtime safety checks are unchanged.

## Program execution

Seven warmed samples of each workload checked their results against independent
expected checksums. First launches were recorded separately: macOS startup and
signature validation can dominate a short first run. Baseline/candidate program
images were byte-identical; their small timing differences are noise, not an
executable-speed improvement.

| Workload | Baseline median | Candidate median |
|---|---:|---:|
| 120 million checked integer iterations | 0.1049 s | 0.1046 s |
| 150 million array elements | 0.1699 s | 0.1706 s |
| 400,000 interpolation/split/parse iterations | 0.1675 s | 0.1697 s |
| Recursive Fibonacci, n=36 | 0.0711 s | 0.0709 s |

## Reproduce

Keep a copy of the old compiler before rebuilding the candidate, then run from
the repository root on macOS or Linux:

```sh
python3 tools/bench_performance.py --compiler ./bitc \
  --compare-compiler /absolute/path/to/old-bitc \
  --require-identical-images --label assembler-comparison --runs 7 --self-runs 4
```

Use a new label for each run. Logs, raw timings, peak RSS, source/image hashes and
`report.json` are saved under `build/performance-20261203/<label>/` and ignored by
git. The recorded experiment uses label `paired-direct-arm`. The script uses
POSIX `wait4`; it is a developer tool, not a compiler dependency. Do not use the
identical-image option when deliberately changing generated machine code.

The benchmark does not compare Bit with other languages and does not measure GUI,
network latency or channel throughput. Those require separate representative
workloads. Compiler optimization must preserve overflow/bounds checks, cleanup,
side-effect order and error recovery; a lower time alone is insufficient.

## Validation of this change

macOS: **423/423**, both CPU architectures. Windows: **107/107**, plus 88
expected build-error checks. Self-build images converged on macOS ARM64/x86-64
and native Windows. All four seeds were regenerated through the compiler.
Windows also checked all four native image writers against the previous compiler,
without helper tools, and passed offline nibble/package/release CLI checks.
ARM64 encoding comparison: 58,731 commands matched LLVM, with 11 invalid forms
rejected. The whole Linux compiler text and 54,172 relocations matched GNU as on
the Mac cross-toolchain. Documentation: 19 complete examples passed.

Arch SSH timed out; this change has **not** had a fresh native Linux execution
suite. Local commits are permitted, but this report does not authorize or imply
publication. Earlier Arch results concern the earlier revision.

## Checked lock ownership (2026-12-03)

Five serial ARM64 self-builds before and after the runtime change, on the same
source checkout and machine, using wait4 for compiler peak RSS:

| | Before | Checked locks |
|---|---:|---:|
| Median self-build | 14.908 s | 15.653 s |
| Largest peak RSS | 490.3 MiB | 494.6 MiB |

Time increased by 5.0%; peak RSS by 4.3 MiB. The final candidate is the
converged compiler, not the intermediate compiler used to bootstrap it. The generated runtime is larger; the
TLS block keeps its existing 64-byte size. Each user lock now has two native
mutexes and one owner word (168 bytes instead of 80). Locks have process lifetime.
These measurements concern the current, larger compiler; earlier rows above use
an older source revision and are not a direct baseline.

Lock validation: macOS **432/432**, native Arch **236/236**; native self-hosting
converged on Arch and both macOS architectures. Windows payload: 111 runnable
fixtures and 88 expected build errors prepared successfully. Native Windows
execution is pending host availability; no publication is implied.

## Shared decimal conversion (2026-12-03)

Five serial ARM64 self-builds with converged compilers, measured with wait4:

| | Checked-lock baseline | Shared decimal parser |
|---|---:|---:|
| Median self-build | 15.653 s | 15.882 s |
| Largest peak RSS | 494.6 MiB | 498.5 MiB |

Time increased by 1.5%; peak RSS by 3.9 MiB. The runtime now embeds the shared
conversion helper for four targets and the compiler recognizes the explicit
string method. The IEEE regression checks 23 edge values against Python binary64
bits, including signed underflow zero, signed infinity and subnormals.

Decimal validation: macOS **440/440**, native Arch **240/240**, including self-builds
and IEEE bit comparisons. Documentation: 19 complete examples passed. The Windows
payload prepares 114 executions and checks 89 expected build errors; live Windows
execution is pending. No sources or releases have been pushed.
