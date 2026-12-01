# `mb` representation and storage experiment

The storage experiment below preceded implementation. The sole type name
is `mb(T)`. Direct nesting `mb(mb(T))` is rejected. Presence is tested only
with `>> has`; `== none` is not supported. `>> get` on `none` fails through
`recover`; `>> get(fallback)` supplies a value instead.

Reference payloads use their existing pointer: zero means `none`, and a present value
uses its normal ownership rules. An empty string or empty container has a nonzero
pointer. Scalars `num`, `dec`, and `bool` need a separate present state, because every bit
pattern of the underlying value must remain usable. Only these three use a pointer
to an eight-byte box, registered with the
existing record ownership machinery. A box has a 32-byte registry entry before allocator
rounding. Enums use ordinal + 1 and need no box; numeric OS handles are currently
rejected as direct optional payloads. References never use boxes. The optional itself
remains one machine word; existing values and container
headers do not grow. `bytes` keeps explicit `free` semantics.

## Experiment on macOS, 2026-12-01

`python3 tools/bench_optional_representation.py --compiler ./bitc --report build/optional-model.json`
constructs 100,000 values using existing records, reads `mem >> used` while they are live,
and times the whole child process including cleanup. Each program runs three times.
The reference case repeats the same static string; it measures the absence of an extra
optional box, not allocation of 100,000 distinct strings.

| Model | Median memory, bytes | Median wall time |
| --- | ---: | ---: |
| Bare numbers | 2,572,288 | 7.591 ms |
| Existing references | 2,572,288 | 7.873 ms |
| Boxed numbers | 7,946,240 | 14.806 ms |

Boxes cost 5,373,952 extra bytes here (about 54 bytes per value including allocator
rounding and registry storage). The extra allocation and cleanup almost double this
small program's time. These process times are noisy and include startup; they are
not throughput guarantees. A scalar `none` needs no box.

Before optional implementation, the enum-enabled compiler self-build median is
8.398 s and 143,572,992 bytes reported by `mem >> used` (three runs). The clean-main
baseline was 8.236 s and 143,179,776 bytes. The compiler does not yet use `mb`, so this
is a baseline, not an after-optional result. The final comparison after implementation is below.

## Implemented representation, 2026-12-01

The same experiment with `--actual` includes real optional values:

| Model (100,000 values) | Median memory, bytes | Median wall time |
| --- | ---: | ---: |
| num | 2,588,672 | 9.913 ms |
| reference | 2,588,672 | 4.854 ms |
| boxed_num | 7,946,240 | 22.552 ms |
| optional_reference | 2,588,672 | 10.024 ms |
| optional_num | 7,962,624 | 12.861 ms |
| optional_none | 2,605,056 | 15.469 ms |

`optional_reference` has the same measured memory as ordinary references.
`optional_none` differs by one 16 KiB page in these runs, rather than a per-element
box cost. Source lowering creates no box for references, `none`, or enums.
Process times at this scale include startup and vary considerably; they do not
establish a throughput ratio.

Final self-build comparison (three sequential samples for each source snapshot):

| Compiler | Median wall time | Median `mem >> used`, bytes |
| --- | ---: | ---: |
| Before `mb` | 8.494 s | 143,491,072 |
| After `mb` | 8.181 s | 144,162,816 |

No noticeable slowdown remains. An earlier version took 10.898 s because checking
optional type prefixes allocated temporary byte arrays; using the existing native
string-prefix operation removed that overhead. Memory here is the compiler's own
completion-time `mem >> used` reading, not an independently sampled high-water mark.

The final source snapshot is `c1ec00a522b75ba422a97cedc8c9a63ee049015306896107a3cb2a07c023a27f`.
The baseline memory samples span 142.56–143.51 MB, the final samples 142.31–144.18 MB.
The median increased by 0.67 MB (0.47%); these overlapping ranges do not establish
whether that small difference is a persistent increase.
