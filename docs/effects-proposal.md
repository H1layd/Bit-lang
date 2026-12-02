# Effect system proposal

Status: design proposal, not implemented. Existing programs do not accept `pure`,
`effect(...)` or `bitc inspect` yet. The syntax below is illustrative and needs a
separate language review.

The useful promise is a checked account of what code may do, including its
runtime and dependencies. An omitted annotation should infer effects, not grant
purity. Unknown behavior must remain visible.

## Proposed scope

| Effect | Meaning |
|---|---|
| `alloc` | Dynamic allocation, including hidden runtime allocations and ownership bookkeeping |
| `file` | Filesystem reads, writes and metadata access |
| `net` | DNS and network operations, including HTTP |
| `proc` | Starting, controlling or inspecting processes |
| `mem` | Raw memory access outside ordinary checked values |
| `state` | Reads or writes of mutable global, captured or shared state |
| `term` | Terminal and other user input/output |
| `env` | Reading or changing environment and working-directory state |
| `time` | Clocks and nondeterministic time observations |
| `random` | Randomness and entropy |
| `sync` | Threads, locks, blocking channel operations and synchronization |
| `fail` | A recoverable failure can escape this function |
| `any` | Effects cannot be bounded with the available information |

Resource effects cover both reads and writes initially; a later review can split
them if a useful guarantee requires it. A UI/window capability also needs an
explicit category before window calls can be admitted to a checked effect bound.

`alloc` deserves its own restriction: a function with no observable side effects
can still allocate temporary strings. Do not silently equate `pure` with
allocation-free or constant-time. Define the accepted effect set of `pure` and a
separate allocation prohibition before introducing either keyword.

Mutating a fresh local array need not imply `state`. Mutating an alias supplied by
a caller can affect the caller and must be represented. Precise receiver and
parameter effects require escape/alias analysis; until available, classify such
mutation conservatively. Effects are upper bounds, not statements that an action
necessarily happens on every execution.

## Soundness requirements

- Give every builtin and runtime helper an audited effect summary. String
  formatting, array growth, reference counting, failure formatting and optional
  boxing must not hide allocation.
- Propagate effects through the call graph to a fixed point, including recursion,
  imported modules, methods and closure bodies.
- Preserve effects in function-value types. A call through a callback or closure
  uses its declared bound; absent information becomes `any`, never `pure`.
- Distinguish closure creation from calling its body. Creation may allocate or
  retain captured values even when the body has no observable effects.
- `recover` handles an escaping failure but does not erase filesystem/network
  operations already performed. Failures inside the handler still propagate.
- Loading/patching code or calling through an untyped address must retain `any`.
  Raw memory that violates language invariants is outside the checked guarantee;
  the report must state that boundary. Reading mutable external state also
  counts as `state`, even if the function never writes it.
- Explicit `run`/`shell`/`start` implies `proc` and unconstrained behavior of the
  child. The report must not pretend to audit an arbitrary external program.
- Reachability pruning or proving an operation cannot fail can improve a bound,
  but missing analysis must make it more conservative, not less.

This is a compiler guarantee for well-defined bit code and audited runtime
operations. It is not an OS sandbox, permission dialog, malware classifier or
proof about another process or dynamically replaced system library.

## Incremental delivery

1. Inventory builtin effects and add transitive inference with conservative
   callback handling. Tests cover every effect category and recursive call cycles.
2. Add `bitc inspect app.bit` with per-function reasons and dependency paths.
   Report unknown effects separately. Counts must distinguish function categories
   from call sites and must say whether unreachable functions are included.
3. Review annotation spelling, then add opt-in checked bounds. An annotation is a
   restriction, not an unchecked assertion by the author.
4. Improve alias/escape precision and callback polymorphism after the basic
   guarantees hold. Only then consider optimizations that rely on the analysis.

Useful diagnostic: `pure function checksum calls load_config -> file.read (file,
alloc, fail)`. A count without an explanation path is insufficient for auditing a
package. Existing `do` marks an action in source; it alone cannot establish that a
function or expression is pure.
