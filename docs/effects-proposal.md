# Effect system proposal

## Inspect a program

Run `bitc inspect app.bit` (optionally `--os OS --arch CPU`). The compiler
resolves imports and type-checks and lowers functions in memory. It does not
link, run the program, write build outputs, check for updates or fetch missing
packages. Restore dependencies first if the cache is incomplete.

For example, given `fn load() { file f = "data"; return f >> read; }` and
`host { do(load()); }`, one explanation is
`file: program -> host -> load -> file.read at line 1`. The file is not opened
by the inspected program. Each category has one witness path, not a list of
every operation. Helper locations can refer to the enclosing statement.

- `program` combines global initialization and `host`. Function and
  function/effect counts exclude this synthetic node but include unreachable
  concrete functions and instantiated specializations. Uninstantiated bodies
  are listed separately, not silently reported as effect-free.
- The compiler propagates effects through resolved calls to a fixed point,
  including cycles, methods, modules and thread bodies. `recover` masks
  escaping `fail` from its protected block, not effects already performed
  or failures in the handler. A child thread has its own recovery context.
- Formatting, ownership bookkeeping, boxing and closure creation can allocate.
  Creating a closure does not call it. Indirect calls include known targets
  with matching signatures **and** retain `any`. The separate unknown-site
  count covers lowered call sites, not every caller that inherits `any`.
  Plugins, external programs, raw calls and helpers without summaries are
  unknown. Loading code or changing memory can invalidate language assumptions.
- This is an explanatory first pass, **not** a proof of purity, an audit of
  native code or a sandbox. Alias handling is conservative, so even local
  containers may show `state`. Runtime summaries still need auditing before
  enforcing bounds. `none inferred` is not a checked annotation.

Only the report is implemented. `pure` and `effect(...)` are proposals, not
accepted syntax. Existing programs need no annotations.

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

## Requirements for future checked bounds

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

Such a guarantee would cover only well-defined bit code and audited runtime
operations. It is not an OS sandbox, permission dialog, malware classifier or
proof about another process or dynamically replaced system library.

## Incremental delivery

1. Initial inventory and transitive inference: implemented. See
   [inspection tests](../tools/test_inspect.py) for every category and cycles.
2. Read-only report with explanation paths and unknown sites: implemented.
   Audit hidden allocation and indirect calls before adding restrictions.
3. Review annotation spelling, then add opt-in checked bounds. An annotation is a
   restriction, not an unchecked assertion by the author.
4. Improve alias/escape precision and callback polymorphism after the basic
   guarantees hold. Only then consider optimizations that rely on the analysis.

Useful diagnostic: `pure function checksum calls load_config -> file.read (file,
alloc, fail)`. A count without an explanation path is insufficient for auditing a
package. Existing `do` marks an action in source; it alone cannot establish that a
function or expression is pure.
