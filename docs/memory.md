# Memory, ownership and resource lifetimes

[Русский](memory.ru.md)

This page describes the current user-visible contract. Older implementation stages,
unresolved measurements and superseded checklists are preserved separately in the
[measurement history](memory-history.md). They are not the current ownership rules.

- [The lifetime table](#the-lifetime-table)
- [Sharing versus rebinding](#sharing-versus-rebinding)
- [Scope, arguments and recover](#scope-arguments-and-recover)
- [Manual bytes](#manual-bytes)
- [Threads and the ownership registry](#threads-and-the-ownership-registry)
- [Channels, processes and windows](#channels-processes-and-windows)
- [Cycles and retained errors](#cycles-and-retained-errors)
- [Measuring memory](#measuring-memory)


## The lifetime table

| Value/resource | Ownership | Completion |
|---|---|---|
| num, dec, bool, enum | value | no heap cleanup for the value itself |
| string, file, dir | managed string/path references | released automatically when owners leave |
| mas, map, record | shared managed data | last owner releases contained managed values |
| captured function value | managed environment | captured owners live as long as needed |
| mb(T) | payload ownership | scalar boxes managed; references share their existing owner |
| chan(T) | shared queue | last owner releases queue; close communicates end-of-stream |
| bytes | explicit buffer ownership | exactly one free after last use |
| conn, server | explicit OS socket resource | close, coordinated across aliases |
| proc | process identity/lifecycle | wait for a started child; scope exit does not stop it |
| thread | native thread resources | wait for completion/release |
| lock | shared lock with process lifetime | explicit enter/leave; reuse rather than allocating in a loop |
| window | explicit generation-checked token | close on creating thread; repeat close is safe |

An OS resource is not made safe to abandon merely because its variable has a
static type. In particular, reference cleanup is not a general destructor protocol.


## Sharing versus rebinding

Assigning a managed value adds an owner of the same data. Container/record mutation
is visible to other aliases. Rebinding one variable changes that variable's owner;
other aliases still refer to the prior data. A returned string or a value obtained
from a container remains usable while a separate owner holds it, even after the
original entry is removed/replaced. This is why freeing only the string at removal
without considering other owners would be incorrect.

Use a new literal, transformation or explicitly constructed record when independent
data is needed. A new outer record containing an existing array still shares that
array. There is no implicit recursive deep-copy operation on assignment.

```bit
mas first = (1, 2);
mas alias = first;
do(alias >> add(3));       # first now sees (1, 2, 3)
mas replacement = (9,);
do(alias >> ch(replacement)); # first still sees the previous array
```


## Scope, arguments and recover

The compiler emits retain/release operations for managed assignments, parameters,
returns, container entries and record fields. It tracks temporary values through
calls and expressions, including a failure in a later argument. Leaving a scope
normally or unwinding to recover releases its managed owners. Returning a value
preserves an owner for the caller; a value stored in an outer container remains
owned by that container.

Globals are retained as roots until process exit, because workers can use them
after host returns. Do not interpret a reachable global's memory as an unreferenced
object leak. Conversely, data kept forever in a global array grows as requested.

recover does not undo prior side effects. It does not automatically close sockets,
free bytes, leave a lock, or close a window. An early return before explicit resource
cleanup still skips that cleanup. Structure code so each manual resource has one
clear owner and every exit path completes its lifecycle.


## Manual bytes

<!-- bit-example: bytes -->

```bit
host {
    bytes data = mem >> take(4);
    do(data >> write(0, 0x12345678, "u32", "little"));
    num value = data >> read(0, "u32", "little");
    print(value >> hex(8));
    do(data >> free);
}
```
take returns a zeroed allocation. Typed accesses check bounds, format and byte order.
After free, every alias and numeric address into that buffer is invalid. No automatic
reference count keeps it alive. Do not double-free, use an alias after free, or
assume that every lifetime error becomes a clean recoverable diagnostic.

For operations that may fail, catch locally while the buffer is still available,
then free before propagating the saved message. The following is a structural
pattern, not a complete program; replace the body with your actual operation:

```bit
bytes data = mem >> take(4096);
recover {
    # use data here
} else {
    string message = term >> error;
    do(data >> free);
    do(term >> fail(message));
}
do(data >> free);
```


## Threads and the ownership registry

String and object registries are process-wide; ordinary reference counters are
protected by an internal lock. The last owner may run in a different thread from
the creator. This protects lifetime bookkeeping, not the contents of your objects.
Concurrent reads/writes of a shared array, record, map or global variable require
a consistent application lock. Holding a reference does not serialize mutation.

Closures capture scalar/string values at creation; captured containers remain
shared. A thread block has separate rules: it sees globals/functions rather than
enclosing locals. Channels synchronize their queue operations. A shared variable
holding a channel still needs protection when reassigned.

A lock is not released automatically during recover. Save error text before other
operations can replace it, release the lock, then propagate if needed. Avoid joining
a worker while holding a lock that worker needs to finish.


## Channels, processes and windows

close on a channel signals end-of-stream, wakes waiters and keeps buffered values
readable. It is not the same as releasing the last reference. Dropping an unclosed
queue does not notify consumers by policy; arrange close before joining a consumer
that waits for more values. Sending/receiving holds an owner during a blocked call.

Closing a socket must be coordinated with users of its aliases. Do not assume the
window token's stale-handle guarantees apply to file descriptors or sockets. A
started child needs wait; leaving the proc variable's scope does not kill it.

window tokens are generation checked. Repeated close and old closed aliases are
safe, but operations on a live window require the creator thread. present copies
the pixels for repaint; your frame bytes can be freed afterwards. close frees the
cached image. The ui package owns its drawing bytes and needs explicit close, or
release for a headless surface.


## Cycles and retained errors

Reference counting does not collect shared-data cycles. Break cycle edges explicitly
using the operations supported by those types before discarding external owners.
A new outer container does not sever references inside an old cyclic graph.

term fail copies its message. Each thread keeps at most one such copy: the next
caught error replaces it, and a worker releases it when exiting. A string already
read through term error is independent and remains valid after another error.
For expected absence or normal stream termination, prefer mb, a fallback, or a
protocol-specific value rather than treating every iteration as exceptional.


## Measuring memory

mem used reports program memory according to the runtime's platform-specific
measurement. It is not an exact count of live language objects. RSS, allocator
reservations and peaks can remain high after objects are released. Compare the
same workload, checksums, compiler source and target; alternate versions and report
multiple runs. Do not generalize a single machine's noisy result into a speed claim.

The repository also has private registry probes that check whether managed objects
and cleanup frames remain after controlled workloads. They complement functional
results and OS memory observations; they do not prove all possible programs leak-free.
See tools/test_string_refs.py, test_mas_lifetime.py, test_map_lifetime.py and
test_record_lifetime.py. Historical figures live in [the archive](memory-history.md),
not in the current API contract.


### Cryptographic random bytes (unreleased)

`bytes token = random >> bytes(n);` returns an explicitly freed buffer of 0..1048576
bytes from the OS CSPRNG. It does not consume/change random >> get or seed.
macOS/Linux use getentropy in bounded chunks; Windows uses BCryptGenRandom.
No external program runs. Codes: 1 invalid argument/repeated free, 2 entropy
failure, 3 allocation/tracking failure. Use recover and free after the last use.

The optional system bridge tracks its new buffers in a process-wide locked hash
table. Repeated free is diagnosed without dereferencing a freed header, before
that address is reused by another bytes allocation. All aliases/addresses become
invalid at free; stale aliases after address reuse still have undefined behavior.
Ordinary pre-existing bytes methods retain their original lifetime contract.
The small address-tracking cache has process lifetime and reuses entries when
allocator addresses repeat; it does not retain freed data or headers.

### Native codecs (unreleased)

`bytes >> hex` and `bytes >> b64` return automatically managed strings; they do
not consume or modify their input. `string >> unhex` and `string >> unb64`
return independently allocated, manually freed buffers, including empty results.
Validation finishes before allocating output. Invalid input is recoverable
(error code 1); allocation failure is recoverable (code 3). The returned buffers
use the same lifetime and repeated-free checks as random bytes above. Do not use
aliases or raw addresses after free. Encoders allocate only their output string;
decoders allocate only their output buffer/header plus shared tracking metadata.

### JIT buffer lifetime (unreleased)

`mem >> jit(n)` owns a separate page mapping and a normal bytes header. Its length
is fixed and its contents start at zero. `free` releases both the mapping and
header, before or after sealing. A small process-wide locked table tracks live
mappings; their entries are removed on free. The address tombstones described
above detect immediate repeated free until header reuse.

All aliases and raw addresses expire at free. Calling freed code is undefined.
Use user locks to coordinate filling, sealing, calls and freeing across threads:
the internal table lock protects metadata, not concurrent execution/free or writes
racing with seal. The mapping must remain alive until every call returns. A failed
seal may leave a read/execute, unusable buffer; free it after handling the error.
This feature does not promise automatic key/data wiping or safe arbitrary native
code. Raw pointers and native calls can bypass language-level write checks.

### Native call ownership (unreleased)

`os >> call` neither retains nor frees passed raw pointers. The caller owns their
storage and any native resources returned by a function. Native allocations are
not bytes headers and cannot be passed to bytes free. Use the corresponding
native release function when required by that API. The internal library/symbol
cache retains one entry per distinct successful name; failed symbol lookups do
not add entries, and failed load paths release temporary allocations before
recover. Library handles remain loaded to keep cached function pointers valid.

### AES buffers (unreleased)

`data >> aes256_ctr(key, iv)` does not consume any input. The output is a new
manually freed bytes buffer, including for empty input, with the same ownership
checks as random bytes. Invalid key/IV lengths are checked before output allocation.
Crypto state is local to each call; there is no shared key schedule or key cache.
Temporary key-schedule, counter and block-state arrays are overwritten through
volatile stores on normal return. This does not guarantee erasure of compiler
registers, all copies, source strings or caller-owned key/data buffers. Ordinary
bytes free does not promise secure erasure.
