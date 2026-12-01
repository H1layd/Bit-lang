# Planned `mb` representation

This is a storage experiment, not an implemented language feature. The sole type name
will be `mb(T)`. Direct nesting `mb(mb(T))` will be rejected. Presence is tested only
with `>> has`; `== none` will not be supported. `>> get` on `none` must fail through
`recover`; `>> get(fallback)` supplies a value instead.

Reference payloads use their existing pointer: zero means `none`, and a present value
uses its normal ownership rules. An empty string or empty container has a nonzero
pointer. Scalars (`num`, `dec`, `bool`, enum and numeric OS handles) need a separate
present state, because every bit pattern of the underlying value must remain usable.
The proposed representation is a pointer to an eight-byte box, registered with the
existing record ownership machinery. A box has a 32-byte registry entry before allocator
rounding. The optional itself remains one machine word; existing values and container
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
is a baseline, not an after-optional result. Repeat the self-build measurement after
implementation before accepting the change.
