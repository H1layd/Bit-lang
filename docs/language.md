# bit language reference

**English** · [Русский](language.ru.md)

The complete description of the language: philosophy, syntax, types, every method by type,
failures, running programs, compiler checks and building for other platforms.
For a short overview see the [README](../README.md).

> Compiler and runtime messages are in English.

## Contents

- [Philosophy: do and ch](#philosophy-do-and-ch)
- [Syntax basics](#syntax-basics)
- [Types](#types)
- [Declaring variables](#declaring-variables)
- [Chains and it](#chains-and-it)
- [Operators](#operators)
- [Control flow](#control-flow)
- [Functions](#functions)
- [Enums](#enums)
- [Optional values: `mb(T)`](#optional-values-mbt)
- [Channels between threads](#channels-between-threads)
- [Records, maps and function values](#records-maps-and-function-values)
  - [Your own methods](#your-own-methods)
- [Including files](#including-files)
  - [Namespaces](#namespaces)
  - [Packages (nibble)](#packages-nibble)
- [Installing and upgrading the language](#installing-and-upgrading-the-language)
- [Failures: recover and else](#failures-recover-and-else)
- [Methods by type](#methods-by-type)
  - [num and dec](#num-and-dec)
  - [string](#string)
  - [mas (array)](#mas-array)
  - [file](#file)
  - [dir (folder)](#dir-folder)
  - [Permissions (file and dir)](#permissions-file-and-dir)
  - [bytes (raw memory)](#bytes-raw-memory)
  - [mem (computer memory)](#mem-computer-memory)
  - [random](#random)
  - [os (system)](#os-system)
  - [term (terminal)](#term-terminal)
  - [Running programs](#running-programs)
  - [Network](#network)
  - [window: native macOS and Windows windows](#window-native-macos-and-windows-windows)
  - [proc: other processes](#proc-other-processes)
- [Compiler checks](#compiler-checks)
- [Building for other platforms](#building-for-other-platforms)
- [How the compiler works](#how-the-compiler-works)

## Philosophy: do and ch

bit is about **simple control over your computer, out of the box**, and about seeing what a program
does. Types are checked before execution; supported conversions such as `num` to `dec`
and wrapping a value in `mb(T)` are described in the relevant sections. The language
separates two things:

- a **value** is something computed: `2 + 2`, `a >> get(0)`, `mem >> free`;
- an **action** changes the world: writing a file, sending data, **assigning a variable**.

Standalone action statements use `do(...)`, and reassignment is written `ch` (change).
A value-producing operation can also occur in an initializer or another expression:

```
num x = 10;
do(x >> ch(x + 1));     # x is now 11
```

So the code always shows where something is merely computed and where state changes. `do` and `ch`
are there on purpose: they are a signature under every change, not noise.

---

## Syntax basics

- **Comments** start with `#` and run to the end of the line.
- **Strings** use double `"..."` or single `'...'` quotes.
- **Interpolation**: `{expression}` inside a string inserts a value. A literal brace is `{{` or `}}`.
- **Escapes**: `\n` (line feed), `\r` (carriage return), `\t` (tab), `\\`, `\"` and `\'`. Escapes also work in string expressions inside interpolation.
- Quotes inside `{...}` belong to the nested expression and may match the outer quotes: `"x: {f("a")}"`. Nested strings may contain their own interpolations; their ordinary escapes are decoded once.
- **Raw strings**: `r'host { print("test"); }'` or `r"C:\new\file"` preserve their
  contents literally: no interpolation, no escapes, no doubled braces. The `r` must
  touch the opening quote. Raw strings occupy one source line and end at the next
  matching quote; a backslash never escapes that quote. Choose the other quote
  delimiter when the text contains one of them. Empty raw strings are allowed.
- **Numbers**: `152`, `-7`, hex `0xFF`, fractions `1.5`.
- **Statements** end with `;`.
- **Blocks** for functions, `if`, `else if`, `else`, `for`, `while` and `recover` can open
  with a colon. The body starts on the next line and is indented. Returning to the header's
  indentation ends the block. The existing `{ ... }` syntax is also supported.
- **Entry point** is the `host { … }` block. The program starts there; there is no `main` function.

```
host {
    string who = "world";
    print("hello, {who}!");          # hello, world!
    print("brace: {{ not interpolation }}");
}
```

In `for i in 0:3:`, the first colon forms the range and the second opens the block.
With colon blocks, `else if` and `else` align with their `if` or `recover` header.

```
fn sum_to(num limit):
    num total = 0;
    for i in 0:limit:
        do(total >> ch(total + i));
    return total;

host {
    if sum_to(3) == 6:
        print("matched");
    else:
        print("failed");
}
```

---

## Types

| Type | Holds | Example |
|---|---|---|
| `num` | whole number (64-bit) | `num x = 152;` |
| `dec` | fractional number | `dec p = 1.5;` |
| `string` | text (UTF-8) | `string s = "Hello";` |
| `bool` | `true` / `false` | `bool ok = true;` |
| `mas` | array of values of one kind | `mas a = (1, 2, 3);` |
| `bytes` | a block of raw memory | `bytes b = mem >> take(16);` |
| `file` | a path to a file | `file f = "data.txt";` |
| `dir` | a path to a folder | `dir d = "logs";` |
| `conn` | a network connection | `conn c = "host:port" >> connect;` |
| `server` | a listening socket | `server s = net >> listen(9100);` |
| `proc` | another process | see [proc](#proc-other-processes) |
| `map` | string keys and one value type | `map counts = (num);` |
| `record` | shared typed fields | `Point p = Point(1, 2);` |
| `enum` | distinct named values | `Color c = Color.red;` |
| `mb(T)` | T or absence | `mb(num) n = none;` |
| `chan(T)` | bounded scalar queue | `chan(num) q(16);` |
| `lock` | shared lock | `lock guard;` |
| `window` | explicit Windows window token | `window w = ui_window("Bit", 320, 200);` |
| `all` | type taken from the value | `all n = a >> get(0);` |

`all` means "work it out": the compiler takes the real type from the right-hand side.
The resulting variable has a static type; `all` is not a dynamic any-value type.

`dec` constants use IEEE 754 binary64, rounded to the nearest value, with ties
going to the even significand. Scientific notation is accepted: `1e23`, `1E+23`,
`5e-324`. Negative zero is preserved; overflow such as `1e309` becomes infinity.
The compiler emits the final bits on every target, so rounding does not depend
on the system assembler. Converting a `num` to `dec` may also round, for example
`9007199254740993` becomes `9007199254740992`.

`"0.3" >> dec` and `dec value >> input` use the same conversion policy. Decimal
strings round to the same binary64 bits as literals: subnormals are accepted,
underflow preserves signed zero, and overflow preserves signed infinity. Empty
text, NaN and trailing non-space text are invalid. Leading whitespace and trailing
ASCII spaces are allowed. `string >> dec` fails through `recover`; interactive
input asks again for malformed or out-of-range values. A finite input range also
rejects infinities. There is no implicit string-to-number conversion.


---

## Declaring variables

```
num x = 152;              # with a starting value
num e();                  # empty: cannot be read until something is assigned
all s = add(2, 3);        # type taken from the call

string g = "global";      # declared outside functions: global
mas names = (string);     # empty array of strings (kind in parentheses)
mas a = (1, 2, 3);        # array with elements
mas b(3) = (10, 20);      # with a capacity limit of 3
mas c = ();               # empty; kind comes from the first add
```

An empty variable (`num e();`) has no value, and the compiler refuses to read it until data is
assigned with `ch`:

```
num e();
do(e >> ch(x * 2));       # now it can be read
```

Declarations outside functions are **global** and visible in every function.

Global `server`, `conn`, `proc`, and `window` variables may omit an initializer: `server listener;`,
`conn peer;`, `proc worker;` (the `worker()` form also works). Declaration performs no
socket or process operation. Initialize explicitly with `ch`, including from a module
function. Reading before initialization raises a failure for `recover`; uninitialized
local reads remain build errors. A separate readiness flag preserves explicitly
assigned descriptor `0` and PID `-1`. Resources still require explicit closing.

---

## Chains and it

`>>` passes a value from left to right; read it as "then". A chain can be as long as you like:

```
mas top = a >> sort >> get(3:4);                 # sort, then take a slice
num n = path >> open >> append("x\n") >> sz;
```

When an action chain is assigned to a variable, `do` is not needed — the declaration wraps it:

```
mas even = nums >> keep(it % 2 == 0);      # a declaration, no do
do(c >> add(7) >> add(8));                 # a pure action, needs do
```

`it` is the current element inside array methods (`keep`, `each`):

```
a >> keep(it > 4)          # keep elements greater than 4
a >> each(it * 2)          # replace each with its double
```

---

## Operators

- **Arithmetic**: `+` `-` `*` `/` `%`
- **Comparison**: `==` `!=` `<` `>` `<=` `>=`
- **Logic**: `and` `or` `not`
- **Range**: `a:b` — from `a` to `b` inclusive (in `for`, slices and `input`)
- **Bits** are methods, not symbols: see [num and dec](#num-and-dec).

```
print("{x / 3}, remainder {x % 7}");
if x > 100 and ok { print("yes"); }
for i in 0:4 { ... }           # 0, 1, 2, 3, 4
s >> get(0:5)                  # characters 0 to 5
```

---

## Control flow

```
if x > 100 and ok {
    print("big");
} else {
    print("small");
}

for v in a {                   # over the elements of an array
    do(sum >> ch(sum + v));
}

for i in 0:4 {                 # over a range (inclusive)
    print(a >> get(i));
}

num k = 0;
while k < 3 {
    do(k >> ch(k + 1));
}
```

`thread name { ... }` starts a second thread of the program and gives it a name. The block runs
on its own stack, without waiting for the main flow, and `do(name >> wait)` waits for it to finish:

```
num total = 0;

host {
    thread work {
        do(total >> ch(42));
    }
    do(work >> wait);
    print(total);
}
```

`wait` releases the thread's system resources. Multiple threads can wait for the same
thread; waiting again for a completed and already joined thread returns immediately.
Wait for threads that are no longer needed: their resources remain allocated until then.

A thread body sees global variables and the functions of the program; variables local to the
surrounding function are not visible there, so anything shared is written down as a global.
Threads run concurrently, so protect shared mutable data with the same lock:

```bit
lock guard;
num total = 0;

fn increment() {
    do(guard >> enter);
    do(total >> ch(total + 1));
    do(guard >> leave);
}

host {
    thread a { do(increment()); }
    thread b { do(increment()); }
    do(a >> wait);
    do(b >> wait);
    print(total);                    # 2
}
```

`enter` waits for and acquires the lock; `leave` releases it. A lock can be passed as a
`lock` parameter, and `lock other = guard;` makes another name for the same lock. All
accesses to shared data, including reads, must use the same lock. The thread that entered
must leave it. Recursive entry, leaving an unlocked lock, and leaving a lock owned by
another thread raise a failure caught by `recover`. Aliases share ownership. Owner
tokens are unique for the process lifetime, even after a thread exits.

Do not wait while holding a lock needed by another thread: ownership checks cannot
prevent deadlocks involving several locks. A thread exiting with a held lock leaves
it held; another thread cannot take over or release it.

A lock is not released automatically by `return`, `break`, or a failure caught by `recover`;
release it explicitly on every path. Each created lock lasts until program termination, so
reuse locks for repeated work instead of creating them in a loop.

Each thread has its own `recover` handlers and its own text of the last error, so a failure in one
thread never jumps into another thread's handler. A thread that fails with no handler of its own
reports the error and ends the program, as the main flow would.

`pick` chooses a branch by the value of an expression. Values are written plainly, one branch
may list several of them separated by commas, and `else` runs when nothing matched. There is no
fall-through, so no `break` is needed, and the value is computed once:

```
pick status {
    200 { print("ok"); }
    301, 302 { print("moved"); }
    else { print("other: {status}"); }
}
```

`pick` works with `num`, `string`, and enum values of one type. Each branch opens its own scope, like any block.
`break` inside `pick` belongs to the enclosing loop, not to the choice.

`break` leaves the nearest loop; `next` skips to its next iteration:

```
for v in a {
    if v == 0 { next; }        # skip and go on
    if v > 100 { break; }      # leave the loop
    do(sum >> ch(sum + v));
}
```

---

## Functions

```
fn fib(num n) {
    if n < 2 { return n; }
    return fib(n - 1) + fib(n - 2);
}

fn add(num a, num b) {
    return a + b;
}

fn show(mas m) {
    print("{m >> sz} elements");
}
```

Parameters are `type name`, separated by commas. `return` returns a value. A function without
`return` returns nothing and is called through `do(...)` when it is an action.

---

## Enums

An enum declares distinct named values:

```bit
enum Color { red; green; blue; }
Color c = Color.green;
pick c {
    Color.red { print("warm"); }
    Color.green, Color.blue { print(c); }
}
```

The indented form `enum Color:` is also supported, with one member per line.
An enum must contain at least one member. Members cannot have explicit numeric values.
Each value occupies one `num` slot, numbered from zero in declaration order; there is
no allocation or reference counting per value. This representation is internal:
implicit conversion to or from `num`, arithmetic, and ordering comparisons are rejected.
Equality and inequality require the same enum type. `print(c)` prints the member name
(`green`), and arrays of enum values print member names too.

Enum types work in record fields, `mas(Color)`, `map(Color)`, function parameters and
return values, including anonymous functions. `pick` requires cases of the same enum.
A module can export an enum (`colors.Color`, `colors.Color.green`). A module alias and
an enum declared in the same scope cannot share a name; `Color.Color.green` is valid
when the module alias is `Color` and the enum is inside that module.

## Optional values: `mb(T)`

```bit
mb(num) count = none;
print(count >> has);       # false
print(count >> get(10));   # 10
do(count >> ch(0));
print(count >> has);       # true: zero is a value
print(count >> get);       # 0
```

Only `mb` is a type name; there is no `maybe` alias. Ordinary values wrap implicitly
when stored in an `mb(T)` variable, field, array element, map value, or parameter.
Unwrapping requires `>> get`. Without a fallback, reading `none` fails with
`mb contains none`, which `recover` catches. A fallback is evaluated only when empty.
Presence is tested with `>> has`; comparisons involving `none` or `mb` are rejected.
Compare the unwrapped values instead. Direct `mb(mb(T))` nesting is rejected.
A function returning `T` on one path and `none` on another infers `mb(T)`; returning
an existing `mb(T)` and a plain `T` is supported too.

Every optional occupies one machine word. Strings, files, directories, arrays, maps,
records and function values use their existing pointer, with zero for `none`; wrapping
adds no allocation. Present `num`, `dec`, and `bool` use an owned eight-byte box, keeping
all payload bit patterns distinct from `none`. Enum ordinals are shifted by one inside
`mb`, so enums need no box either. Numeric OS handles (`conn`, `server`, `proc`) are
not supported as direct optional payloads; a record containing a handle can be optional.
`mb(bytes)` uses the buffer pointer but keeps the usual explicit `free` rule.
See [the storage experiment](optional-model.md) for the cost of scalar boxes.

Ownership follows the payload: aliases, fields, containers, closures, thread transfer
under synchronization, and cleanup during `recover` retain and release the appropriate
string or object. Wrapping a reference preserves sharing. `print` displays `none` or
the present value. For arrays/maps containing optional values, print individual elements.
Array `keep(it >> has)` selects present elements; use a predicate on unwrapped values
instead of array `find`/`has` on optional elements. The words `mb` and `none` are reserved.

## Channels between threads

```bit
chan(num) queue(64);
host {
    thread producer {
        do(queue >> send(42));
        do(queue >> close);
    }
    mb(num) item = queue >> recv;
    print(item >> get);
    print(queue >> recv >> has);  # false after the buffer is drained
    do(producer >> wait);
}
```

`chan(T) name(capacity)` creates a bounded FIFO queue. Capacity is a positive `num`
expression; invalid sizes and allocation failures fail through `recover`. This first
stage accepts `num`, `dec`, `bool`, and enum payloads. Reference payloads and
`chan(mb(T))` are deferred. Enum types stay distinct; there is no channel-type conversion.

`do(q >> send(value))` blocks while the buffer is full. `q >> recv` blocks while empty,
and returns `mb(T)`. Zero, false and the first enum member remain present values.
`do(q >> close)` is idempotent: it wakes waiting senders and receivers. Buffered values
are still received in FIFO order; once drained, `recv` returns `none`. A send after
close fails with `cannot send to a closed channel`, catchable by `recover`.
Ordering between different producers and fairness between waiting threads are unspecified.

Channels share their queue through aliases, function parameters/returns, record fields,
arrays, maps and closures. Active operations hold an owner even while blocked; the last
owner releases the native synchronization objects and buffer. Scope exit does not
implicitly close a channel: arrange a close before waiting for consumers that need an
end-of-stream signal. Queue operations synchronize themselves. Reassigning a shared
variable holding a channel still needs the ordinary shared-variable synchronization.
Channels cannot be printed; sorting an array of channels requires an explicit key.

## Records, maps and function values

`record` declares a record. The constructor takes values in field order. `p >> x` reads a field,
and `do(p >> x(7))` updates it. Assignment gives the same record another name, and `ch` rebinds
the variable. Fields use concrete types. A field may name the record itself or a record
declared later. Each recursive path must pass through `mas`, `map` or `mb`: an empty
collection or `none` gives the constructor a way to terminate. A required `Json child;`
inside `Json` would have no such base case and is rejected.

```bit
record Json:
    string text;
    mas(Json) items;
    map(Json) fields;

fn node(string text) {
    mas items = (Json);
    map fields = (Json);
    return Json(text, items, fields);
}

host {
    Json root = node("root");
    do(root >> items >> add(node("leaf")));
    do(root >> fields >> set("key", root >> items >> first(root)));
    print(root >> fields >> get("key") >> text);
}
```

This prints `leaf`. The two entries share one child. This is a data model, not a JSON
parser. As with other [shared values](memory.md), reference counting does not collect
cycles: avoid linking a child back to an ancestor or break that link explicitly.

A `map` has string keys and one value type. `set` adds or replaces an entry. `remove` ignores a
missing key. `has` checks for a key and `sz` gives the key count. `get(key)` raises an error for
a missing key. `get(key, fallback)` computes the fallback only when needed. From 8 keys up, lookup uses a hash index, so `get`, `has` and `set` take about the same time for any size; `remove` rebuilds the index on the next lookup.

`keys` gives the keys as a `mas` of strings and `values` gives the values, both in the order the
entries were added. `for k in m` walks the keys in the same order, so a map can be printed or
serialised without extra bookkeeping.

A named function with concrete parameter types can be assigned to an `all` variable, passed
or returned. In `x -> ...`, the parameter has type `num`. Supply types explicitly with
`(num x, dec y) -> ...`. An anonymous function captures the local variables it uses: it gets
their values at the moment it is created, so a later `ch` of a `num` or `string` does not change
it, while arrays, maps and records stay shared, as with any assignment. Such a function can be
returned, stored and called later, also from another thread:

```bit
fn adder(num n) {
    return x -> x + n;        # n is captured
}

host {
    all add7 = adder(7);
    print(add7(1));           # 8
    num base = 10;
    all add_base = x -> x + base;
    do(base >> ch(100));
    print(add_base(5));       # 15: base was 10 when add_base was created
}
```


```bit
record Point:
    num x;
    num y;

fn apply(all operation, num value):
    return operation(value);

host {
    Point p = Point(2, 3);
    do(p >> x(7));
    map counts = (num);
    do(counts >> set("x", p >> x));

    all twice = x -> x * 2;
    print(apply(twice, counts >> get("x", 0)));

    print(counts >> keys);                  # (x)
    for k in counts {
        print("{k}: {counts >> get(k, 0)}");  # x: 7
    }
}
```

### Your own methods

`x >> name(a, b)` calls your function `name(x, a, b)` when the type of `x` has no built-in
method or record field called `name`. The first parameter of the function must have the type of
`x` (or `all`, `mas`, `map`). Methods chain like built-in ones:

```bit
record Point:
    num x;
    num y;

fn dist2(Point a, Point b) {
    num dx = (a >> x) - (b >> x);
    num dy = (a >> y) - (b >> y);
    return dx * dx + dy * dy;
}

fn shout(string s) { return (s >> upper) + "!"; }

host {
    Point a = Point(1, 2);
    print(a >> dist2(Point(4, 6)));     # 25, the same as dist2(a, Point(4, 6))
    print("hi" >> shout >> lower);      # hi!
}
```

The function is looked up in the module the type comes from, then among your own functions,
then in included modules. With `use web;`, `r >> header("host")` calls `web.header(r, "host")`
because `r` is a `web.Request`. `x >> web.header("host")` names the module explicitly; use it
when two modules have a function with the same name. Built-in methods (`get`, `add`, `sz`, …)
and record fields keep their meaning and cannot be replaced.

## Including files

`use "lib/math.bit";` resolves paths relative to the file that contains the directive.
Absolute source/module paths are preserved. On Windows, drive paths (`C:/...` or
`C:\\...`) and UNC paths retain their roots; both slash styles are normalized for
module lookup. On POSIX, a backslash remains an ordinary filename character.
Included files share a namespace. Each path is loaded once, and cycles are errors.
Only the entry file can contain `host { }`.

### Namespaces

`use "lib/math.bit" as math;` puts everything the file declares at top level (`fn`, `record`,
global variables) under the name `math`. Reach it with a dot:

```
use "lib/math.bit" as math;

fn parse(num n) { return n * 3; }

host {
    print(parse(5));          # 15, your own parse
    print(math.parse(5));     # parse from lib/math.bit
    math.Point p = math.origin();
    print(p >> x);            # fields and methods keep their names
}
```

Two libraries can now both define `parse` without clashing. Rules:

- A module keeps its own names short inside: `parse(n)` in `math.bit` still means its own `parse`.
  Strings with `{...}` inside the module work the same way.
- The name is global to the program: one name cannot mean two modules, and one module cannot
  be included under two names. Both are errors. `use "x.bit";` without `as` still shares one
  namespace, as before.
- A module included by another module is not re-exported: `math.com.offset` does not exist.
  Include it yourself under the same name.
- `name.name` is the only use of `.` in the language (outside numbers like `1.5` and strings).

### Packages (nibble)

A bare name includes a package; a quoted string is always a local file:

```
use strx;                # package strx, reached as strx.shout(...)
use test as checks;       # package under another name
use "test/json.bit";     # local file
```

A package is always under a name: its own, or the one after `as`. A name with `-` needs `as`.
Packages come from the project's `bit.lock`, found next to the entry file or in a parent folder.
Manage it from the project folder:

| Command | What it does |
|---|---|
| `bitc add strx` | add the latest version; `bitc add strx 0.1` takes the newest `0.1.x` |
| `bitc remove strx` | remove it from `bit.deps` |
| `bitc update [strx]` | move to the newest versions that still match `bit.deps` |
| `bitc search [text]` | list packages in the index with their latest version |

`bit.deps` holds the wanted versions (`strx 0.1`); `bit.lock` holds exact versions, sources and
full commit SHAs of every package, nested ones included. Commit `bit.lock` so builds are
reproducible. `run` and `build` download locked packages missing from the cache
`~/.bit/nibble/<name>/<version>-<commit>/` (`BIT_HOME` replaces `~/.bit`); no `git` is needed.
`add` and `update` show one line per downloaded file; cached packages and `run` stay silent.
On a terminal the line is redrawn in place with a spinner and a filling bar and ends green:
`ok web 0.1.0 [####################] 1/1 lib.bit 10.4 KB`. Without a terminal (`TERM` unset or
`dumb`, `CI` set, or `BIT_PLAIN` set; Windows consoles do not set `TERM`) it is one plain line:
`web 0.1.0 [####################] 1/1 lib.bit (10.4 KB)`. `NO_COLOR` turns the colour off.
The bar shows finished files, not bytes: a download itself cannot report progress yet.
Two packages that need incompatible versions of one package are an error naming both.
The index is `https://raw.githubusercontent.com/H1layd/nibble/main/index`; `BIT_NIBBLE_INDEX`
points to another index, including a local folder.

Index and `bit.lock` fields containing spaces may be double-quoted:

```
greet 1.0.0 "/Volumes/T7 Shield/nibble/src" 1111111111111111111111111111111111111111 "package space"
```

Index records have the same fields without the package name. Quoted fields recognize
`\"`, `\\`, `\n`, `\r`, and `\t`; write Windows path backslashes as `\\`.
Absolute Windows source paths (drive paths or UNC) are not prefixed with the index folder.
Ordinary unquoted fields and old lockfiles remain readable; an unquoted backslash
stays literal. Lockfile writing escapes fields automatically. The same field syntax
also applies to `bit.pkg` and `bit.deps`.

A package is a folder with `bit.pkg`:

```
name mathy
version 0.3.0
entry lib.bit
files lib.bit util.bit
dep greet 1
```

`entry` defaults to `lib.bit`; `files` lists everything to download; `dep` adds a dependency.
A package cannot contain `host { }`. As with files, one package cannot be included under two
different names in one program.

## Installing and upgrading the language

`install.sh` (see the README) installs `bitc` into `~/.bit/bin` and puts that folder in `PATH`.

| Command | What it does |
|---|---|
| `bitc --version` | the commit this compiler was built from, or `development build` for `./bitc` built by `bootstrap.sh` |
| `bitc upgrade --check` | compare with the newest commit of `main` on GitHub, change nothing |
| `bitc upgrade` | download that commit, build it, replace `~/.bit/bin/bitc` (the previous one stays as `bitc.old`) |
| `bitc upgrade --force` | reinstall even if this is already the newest |

The new compiler is built and asked for its version before anything is replaced, so a broken
commit never replaces a working compiler. `bitc upgrade` always installs into `~/.bit/bin`
(`BIT_HOME` changes it), whichever copy of `bitc` you ran. It needs `tar`, `sh`, `as` and `ld`;
it does not work on Windows yet. `BIT_UPGRADE_SOURCE` replaces GitHub with a folder
(`latest` and `<commit>.tar.gz`), which is how the tests run offline.

## Failures: recover and else

When a system operation fails (no such file, no such folder, no connection), the program stops by
default with exit code 1 and a message. To decide yourself — skip, retry, log — wrap the operations
in `recover`:

```
for p in files {
    file f = p;
    recover {
        string d = f >> read;
        do(report >> append(d));
    } else {
        do(report >> append("not read: {p}\n"));
    }
}
```

If anything inside `recover` fails, execution jumps to `else` and the program goes on. `recover`
blocks can be nested; the nearest one catches the failure. Changes made inside `recover` before the
failure are kept.

`term >> error` tells what failed: the text of the last caught error (an empty string if nothing
failed). The program picks its own exit code with `term >> exit(code)`:

```
recover {
    do(f >> write(data));
} else {
    print("failed: {term >> error}");
    do(term >> exit(3));
}
```

---

## Methods by type

Methods are called with `>>`. The main ones for each type follow.

### num and dec

Arithmetic and comparison use operators. `num` is a signed 64-bit integer, and `dec` is a
floating-point number. A `num` overflow that occurs at runtime can be handled with `recover`.

| Method | What it does |
|---|---|
| `n >> abs` | absolute value (`num` or `dec`) |
| `n >> sqrt` | square root, result is `dec` |
| `n >> pow(k)` | `n` to the whole power `k` (`num` only; negative `k` gives 0, overflow raises an error) |
| `a >> min(b)` / `a >> max(b)` | smaller / larger of two (`num` or `dec`) |
| `n >> hex` / `n >> hex(w)` | lowercase hex text; `w` zero-pads it to that width |
| `d >> fixed(k)` | text with exactly `k` digits after the point, rounded |
| `n >> pad(w)` / `n >> pad_left(w)` | the number as text, widened to `w` characters |

Bit operations on `num`:

| Method | What it does |
|---|---|
| `n >> shift_left(k)` | shift bits left by `k` |
| `n >> shift_right(k)` | shift bits right by `k` (logical) |
| `a >> bit_and(b)` / `bit_or(b)` / `bit_xor(b)` | bitwise AND / OR / XOR |
| `n >> bit_not` | invert all bits |

```
num m = n >> shift_left(3) >> bit_and(0xFF);
dec r = 2 >> sqrt;                 # 1.4142135623730951
num c = 3 >> pow(4);               # 81
print(255 >> hex);                 # ff
print(255 >> hex(4));              # 00ff
print(3.14159 >> fixed(2));        # 3.14
string cell = 42 >> pad_left(6);   # "    42"
```

The text of `hex`, `fixed` and the padding methods is a `string`, so it can be joined and
printed directly. `dec` division stays decimal, but integer division gives an integer: writing
`dec x = 1 / 3;` is a build error that asks for a fractional operand.

### string

| Method | What it does |
|---|---|
| `s >> sz` | length in characters (not bytes) |
| `s >> get(i)` | character at an index |
| `s >> get(a:b)` | substring (by characters) |
| `s >> num` | parse a signed decimal integer, with surrounding ASCII whitespace allowed |
| `s >> dec` | explicitly parse a floating-point value; invalid text raises a recoverable failure |
| `s >> lines` | `mas` of lines |
| `s >> split(sep)` | `mas` of parts between separators |
| `s >> trim` | without spaces, tabs and line breaks at both ends |
| `s >> replace(from, to)` | every `from` replaced with `to` |
| `s >> starts(p)` / `s >> ends(p)` | `true` if the text starts / ends with `p` |
| `s >> bytes` | `mas` of the string's bytes |
| `s >> shell` | explicitly run a shell command and return its output |
| `s >> run` | run as a shell command, return the output |
| `s >> find(p)` | character index of the first `p`, or -1 |
| `s >> contains(p)` | `true` if `p` occurs in the text |
| `s >> upper` / `s >> lower` | ASCII letters in the other case; other characters are kept |
| `s >> code` | code of the first character; a two- or three-byte character gives one code |
| `s >> pad(w)` / `s >> pad_left(w)` | text widened to `w` characters with spaces |
| `s >> pad(w, ".")` | the same, with `.` as the filling character |
| `s >> repeat(n)` | the text repeated `n` times |

`n >> char` goes the other way: a character code becomes a one-character string.

`pad` and `pad_left` measure the width in characters, not bytes, and the filling character may
be any UTF-8 character: `"я" >> pad(3, ".")` gives `я..`, and `"a" >> pad(3, "я")` gives `aяя`.

Invalid input or a value outside the `num` range raises an error that `recover` can handle.
A width or a repeat count outside its range is the same kind of error.

Network methods of strings are under [Network](#network).

```
string s = "Hello, world";
print("{s >> get(0)} | {s >> get(0:4)} | length {s >> sz}");
mas parts = "a,b,c" >> split(",");            # (a, b, c)
string t = "  text  " >> trim;                # "text"
bool web = url >> starts("http://");
print("привет" >> find("вет"));              # 2
print("Привет" >> get(0) >> code);           # 1055, the code of П
string line = 65 >> char;                    # "A"
string cell = "ab" >> pad(4, ".");           # "ab.."
string bar = "=" >> repeat(10);              # "=========="
```

### mas (array)

Array literals work in arguments, returns and chains: `do(send(c, (5, 1, 0)));`,
`return (1, 2);`, `(10, 0, 0, 1) >> join(".")`. A single-element literal outside a
`mas` declaration needs a comma: `(5,)`; `(5)` groups an expression. An empty literal
outside a declaration needs a type: `(num)` or `(string)`. Existing declarations
`mas a = (5);` and `mas empty = ();` keep their meaning. Temporary arrays retain their
elements until the last owner releases them, including cleanup through `recover`.

Parentheses do not stop a chain: `mas words = (lines >> get(0, "")) >> split(" ");`.
`join` accepts `string`, `num`, and `dec` arrays and formats numbers as printing does:
`(10, 0, 0, 1) >> join(".")` produces `10.0.0.1`. An empty array produces an empty
string; separators may contain Unicode. Mixed `num`/`dec` elements become `dec`.

| Method | What it does |
|---|---|
| `a >> sz` | number of elements |
| `a >> get(i)` | element at an index |
| `a >> get(i, fallback)` | element, or the fallback if there is no such index |
| `a >> get(a:b)` | slice (a new array) |
| `a >> first` / `a >> last` | first / last element |
| `a >> first(d)` / `a >> last(d)` | the same, or `d` if the array is empty |
| `a >> add(v)` | append an element |
| `a >> insert(i, v)` | insert `v` before index `i` |
| `a >> remove(i)` | remove the element at index `i` |
| `a >> pop` | remove the last element |
| `a >> set(i, v)` | replace an element |
| `a >> ch(other)` | replace the whole array |
| `a >> keep(it ...)` | keep matching elements (filter) |
| `a >> each(it ...)` | transform every element |
| `a >> find(v)` | index of the first `v` (or -1) |
| `a >> has(v)` | whether `v` is present |
| `a >> sum` | sum (numbers) |
| `a >> sort` | return a sorted copy |
| `do(a >> sort)` | sort the original array in place |
| `a >> sort(it >> f)` | sorted copy by the expression `f`; `num` and `string` keys |
| `a >> sort(it >> f, "down")` | the same, descending |
| `a >> join(sep)` | join strings or numbers with a separator |
| `a >> text(from, to)` | decode a slice of bytes as a string |

`insert`, `remove`, `pop`, `add` and `set` are actions and go inside `do(...)`. Indexes for `get`,
`set`, `insert` and `remove` must be provably in range. `first` and `last` without a fallback need
an array the compiler knows is not empty. Use `first(d)` or `last(d)` for a fallback. If an
alias shrinks an array, access checks its current length and raises a recoverable error. A
`for` loop over an array checks both the original and current lengths.

A `mas` is data, not a copy: `mas b = a` gives the same elements a second name. `>> add` and
`>> set` change the data itself, visible through any name; `>> ch` rebinds the variable (other names
keep looking at the old data). So an array passed to a function can be changed there, and everyone
who holds it sees the change.

Sorting in an expression creates a separate array. The original and its aliases keep their element
order. In an action chain inside `do(...)`, sorting changes the receiver in place.

Sorting by an expression orders records and any other values by a chosen key:

```bit
record User:
    string name;
    num age;

mas users = (User("b", 30), User("a", 20));
mas by_age = users >> sort(it >> age);      # a, then b
mas newest = users >> sort(it >> age, "down");
print(users >> sort(it >> age) >> each(it >> name));
```

```
mas a = (5, 3, 9, 1, 7);
print(a >> keep(it > 4));          # (5, 9, 7)
print(a >> each(it * 2));          # (10, 6, 18, 2, 14)
do(a >> insert(0, 42) >> pop);
mas words = ("cat", "dog", "ant");
print(words >> sort >> join(", "));
```

### file

| Method | What it does |
|---|---|
| `f >> write(text)` | write (overwrite) |
| `f >> append(text)` | add to the end |
| `f >> read` | the whole text |
| `f >> lines` | `mas` of lines |
| `f >> get(i)` / `get(a:b)` | line(s) by number |
| `f >> sz` | size in bytes |
| `f >> exists` | whether it exists |
| `f >> modified` | last change time (seconds since 1970, like `os >> now`) |
| `f >> delete` | delete the file |
| `f >> copy(path)` / `move(path)` | copy / move |
| `f >> save(bytes)` | write bytes as they are |
| `f >> load` | read as `bytes` |
| `f >> load(offset, count)` | read up to `count` bytes starting at the zero-based offset |
| `f >> save(bytes, offset)` | write a chunk at the zero-based offset, creating the file if needed |
| `f >> name` / `path` | name / full path |

`copy` streams data to a temporary file in the destination directory and replaces the destination
after the write succeeds. `move` uses a system rename and falls back to copying and deleting the
source across file systems. Passing the exact source path to either operation leaves the file in place.

Both the offset and the count are non-negative. `load(offset, count)` returns a buffer
whose size is the number of bytes actually read. At or past EOF it returns an empty
buffer. Free each chunk with `do(chunk >> free)` when done. `save(chunk, offset)` preserves
existing bytes outside the written range. Use `save(bytes)` to replace the entire file.

```
file f = "notes.txt";
do(f >> write("first\n") >> append("second\n"));
print("{f >> lines >> sz} lines, {f >> sz} bytes");
do(f >> delete);
```

### dir (folder)

| Method | What it does |
|---|---|
| `d >> make` | create (with any missing parents) |
| `d >> list` | `mas` of names inside (sorted) |
| `d >> walk` | `mas` of paths to every file inside, nested folders included |
| `d >> walk("info")` | `mas` of `FileInfo` records: path, size, and modification time |
| `d >> file(name)` | a `file` inside the folder |
| `d >> dir(name)` | a nested `dir` |
| `d >> exists` | whether it exists |
| `d >> remove` | delete an empty folder |
| `do(d >> remove_all)` | delete the folder and all its contents |
| `d >> name` / `path` | name / path |

```
dir d = "logs";
do(d >> make);
file f = d >> file("today.txt");
do(f >> write("..."));
print(d >> list);
```

`walk` goes into nested folders depth first, each folder in alphabetical order. Paths start with
the folder's own path. Links to folders are not followed, so a link back to a parent cannot loop;
links to files are listed.

```
dir src = "src";
for p in src >> walk {
    file f = p >> open;
    if os >> now - f >> modified < 3600 {
        print("changed in the last hour: {p}");
    }
}
```

`walk("info")` keeps the same traversal order as `walk`. The `"info"` argument must
be a literal so the result type is known at build time. Each item is a built-in record
(already defined; do not redeclare it):

```
record FileInfo:
    string path;
    num sz;
    num modified;
```

`path` starts with the original directory path, `sz` is measured in bytes, and
`modified` is in seconds since 1970. Records are snapshots; later file changes do
not update them. For ordinary files, size and time come from the same type check on
POSIX or from directory enumeration on Windows, with no separate request per field.
Links to files expose target metadata and may require another request; broken links
are skipped. Links to directories inside the tree are not followed.

```
dir src = "src";
for entry in src >> walk("info") {
    print("{entry >> path}: {entry >> sz} bytes, modified {entry >> modified}");
}
```

Record arrays support `for`, `get`, `first`, `last`, `add`, `set`, `keep`, `each`,
and slices. Create an empty array with `mas entries = (FileInfo);`.
For printing or sorting, select fields: `entries >> each(it >> sz) >> sort`.
Printing or sorting the records themselves is rejected at build time.

`remove_all` is a separate action; `remove` and `delete` still require an empty
folder. Nested symbolic links and Windows junctions are removed without traversing
their targets. A root path pointing to a directory link removes the link itself.
A regular file in place of the root directory, filesystem roots, empty paths, and
final `.` / `..` components are rejected. Home directories are protected: POSIX
compares canonical target and `HOME` paths; Windows resolves paths through file handles
and checks both `USERPROFILE` and `HOME`, ignoring case. Removal is rejected for home
itself and any ancestor containing it. Component boundaries matter: `home` does not
block deletion of its sibling `homeX`. Failures include the path where removal
stopped, including nested files, and can be caught with `recover`;
content already deleted is not restored. Windows READONLY is not cleared automatically:
call `read_only(false)` first when needed.

### Permissions (file and dir)

| Form | What it does |
|---|---|
| `f/d >> read_only` | macOS/Linux: none of the write bits are set; Windows: READONLY is set |
| `do(f/d >> read_only(true))` | clear all three write bits on macOS/Linux; set READONLY on Windows |
| `do(f/d >> read_only(false))` | set all three write bits on macOS/Linux; clear READONLY on Windows |
| `f/d >> permissions` | POSIX permission string, for example `"rw-r-----"` |
| `do(f/d >> permissions("rw-r-----"))` | replace permissions on macOS/Linux |

`f/d` means a file or directory. `read_only(false)` grants write permission to the owner,
group, and others; it does not restore a saved mode. Other POSIX mode bits are preserved.
On Windows this is a file attribute: it does not describe ACLs and does not prevent
writing inside a directory.

`permissions` is available only on macOS/Linux; using it on Windows gives a clear build
error. ACLs are not supported yet. The string has exactly nine characters: `rwxrwxrwx`,
with any character replaced by `-` in the same position. Invalid literals are rejected
at build time; invalid dynamic strings fail at runtime and can be caught with `recover`.
Setting permissions replaces the nine ordinary bits and clears setuid, setgid, and sticky.
POSIX permission operations follow symbolic links to their targets. Windows `read_only`
uses the path attributes returned by the system API.

```
file f = "data.txt";
do(f >> read_only(true));
print(f >> read_only);
do(f >> read_only(false));
```

### bytes (raw memory)

`bytes` is a raw block of memory. Indexed operations check the offset against its length.

| Method | What it does |
|---|---|
| `mem >> take(n)` | allocate `n` zeroed bytes |
| `b >> set(i, v)` | write the byte `v` at offset `i` |
| `b >> write(off, num)` | write a number (8 bytes) at an offset |
| `b >> get(i)` | the byte at an offset |
| `b >> read(off)` | the number (8 bytes) at an offset |
| `b >> read(off, format, order)` | read a value in the specified format |
| `do(b >> write(off, value, format, order))` | write a value in the specified format |
| `b >> text` | the contents as a string |
| `b >> sz` | size in bytes |
| `b >> addr` | address of the data as a `num` |
| `b >> free` | release the memory (buffer and descriptor) |

The format and byte order are string literals. `"u16"`, `"u32"` and `"i64"` return `num`.
`"f32"` and `"f64"` return `dec`. Use `"little"` or `"big"` for byte order.
For example, `b >> read(0, "u16", "big")` reads the first two bytes. Bounds errors and
out-of-range unsigned writes can be handled with `recover`.

`bytes` is raw memory and is **not** released automatically. When it is no longer needed, release it
explicitly, like any other action:

```
bytes b = mem >> take(1024);
do(b >> set(0, 42));
print("byte 0: {b >> get(0)}");
do(b >> free);                       # do not touch b after free
```

Free `bytes` once through any name referring to it. All aliases and addresses into
that buffer become invalid; the program controls how long they remain usable.

Strings, `mas`, `map`, and records use automatic reference counting. Assignment,
arguments, returns, container elements, and record fields retain their values.
Array, map, and record aliases share data: changes through one name are visible
through the others. Removing an element or replacing a field releases the storage's
reference; a separate variable holding the old value keeps it alive. Scope exit and
`recover` release local references, including partially constructed records.

Globals remain roots until process exit because workers may use them after `host`
returns. String and object registries are process-wide, with ordinary counters
protected by an internal lock. The last owner may be a different thread. Shared
application data still requires the program's own `lock`; registry locking does not
synchronize application data.

Known limitation: shared-data cycles are not reclaimed automatically; break those
links explicitly. `bytes` retains explicit `free`.

### mem (computer memory)

| Method | What it does |
|---|---|
| `mem >> total` | total memory (bytes) |
| `mem >> free` | free memory (a value; not the same as `b >> free`) |
| `mem >> used` | memory used by the program |
| `mem >> take(n)` | allocate `n` bytes → `bytes` |

### random

`random >> get(min, max)` returns an integer in the inclusive range. On first use the
generator creates a word with system entropy and uses the word's hash as its seed.
`do(random >> seed("word"))` sets the word explicitly. The same seed and range calls
produce the same sequence across architectures.

### os (system)

| Method | What it does |
|---|---|
| `os >> host` | computer name |
| `os >> user` | user name |
| `os >> cpus` | number of cores |
| `os >> now` | time (seconds since 1970) |
| `os >> clock` | monotonic milliseconds for measuring intervals |
| `os >> procs` | processes, one `PID name` line each |

`os >> procs` uses OS interfaces without launching `ps` or `tasklist`. Process
names and visibility depend on the OS and permissions; the format is consistent
across systems and differs from the previous `tasklist` output.

### term (terminal)

| Value | What it gives |
|---|---|
| `term >> args` | command-line arguments (`mas`) |
| `term >> env("NAME")` | an environment variable |
| `term >> folder` | the current working directory (`dir`, absolute path) |
| `term >> pid` | the current process id |
| `term >> status` | exit code of the last command or program |
| `term >> error` | text of the last error caught by `recover` |
| `term >> error_code` | numeric code of the last caught failure |
| `term >> stderr` | stderr of the last `mas >> run` |
| `term >> key` | one character from the keyboard, without waiting for Enter |
| `term >> signalled` | whether a termination signal was received (`bool`) |

| Action | What it does |
|---|---|
| `term >> clear` | clear the screen |
| `term >> write(text)` | print text without a line break and flush it; `"\r"` returns to the line start, so `do(term >> write("\r[###---] 50%"));` redraws one line in place |
| `term >> wait(ms)` | pause for milliseconds |
| `term >> exit(code)` | exit with a code |
| `term >> fail(text)` | raise a failure with a message, catchable with `recover` |
| `term >> go(path)` | change the current directory; accepts `string` or `dir` |
| `term >> raw(true)` / `raw(false)` | turn the immediate keyboard mode on or off |
| `term >> env("NAME", "value")` | set an environment variable in the current program |

`fail` copies its message and keeps that copy until the program exits (about the
message length per call). A thread can catch its own failure with `recover`;
without a handler in that thread, the program prints the error and exits with code 1.

When a program uses `term >> signalled`, SIGINT or SIGTERM on macOS and Linux makes
the value `true` until the program exits. On Windows, Ctrl+C, Ctrl+Break, and console close
are handled. The flag is shared across threads; the program decides when to exit. Programs
that do not use `signalled` keep the default signal behavior. Windows allows only limited
time to finish after the console is closed. `term >> wait` and a timed network `recv`
continue waiting after a signal without extending their requested timeout.

`go` changes the base for all subsequent relative paths. Future `string >> run`,
`mas >> run`, and `string >> start` inherit the current directory and environment;
processes already running are unaffected. Changes do not affect the parent shell.
A saved `term >> env("NAME")` value remains valid after the environment changes.
An empty value reads as `""`; names must be nonempty and must not contain `=`.
Failures in `go` or environment updates can be caught with `recover`; a failed `go`
leaves the current directory unchanged. Windows updates both the process environment
and the CRT copy so `env` reads and all launch forms see the new value.

```
dir previous = term >> folder;
dir work = "working directory";
do(work >> make);
do(term >> go(work));
do(term >> env("BIT_MODE", "test"));
string mode = term >> env("BIT_MODE");
do(term >> go(previous));
```

For interactive programs the keyboard can be read one character at a time. In `raw(true)` mode
the terminal stops waiting for Enter and stops echoing keys back, so `term >> key` returns as soon
as a key is pressed; a whole UTF-8 character is returned, not a byte. Arrow keys and other special
keys arrive as their escape sequences. When the input is not a terminal (a pipe or a file), `raw`
does nothing and `key` simply reads the next character:

```
do(term >> raw(true));
string k = term >> key;
do(term >> raw(false));
print("нажато: {k}");
```

Console input is a declaration with `input`:

```
num i >> input(0:4);           # read a number 0..4 (asks again if out of range)
string s >> input;             # read a line
```

The range of `input` is also a proof: after `num i >> input(0:4)` the compiler knows `i` is in 0..4,
so `a >> get(i)` on a five-element array passes the build-time check. The current length is still
checked when the program runs, because another name for the same array may have shortened it.

### Running programs

An explicit shell command is `string >> shell`; it returns the output:

```
string count = "ls | wc -l" >> shell;
do("echo hello && echo done" >> shell); # output goes directly to the terminal
```

`shell` invokes the system shell (`/bin/sh` on macOS/Linux, `cmd.exe` on Windows),
so pipelines, redirection and `&&` use that shell's syntax. `string >> run` remains
an equivalent form for compatibility and convenience, including `do(command >> run)`.
Use `term >> status` for the exit code. This is separate from direct program execution.

A program **directly**, without a shell, is `mas >> run`. The first element is the program, the rest
are its arguments; each arrives exactly as written, so spaces and quotes break nothing:

```
mas cmd = ("convert", "my photo.jpg", "out.png");
string out = cmd >> run;              # the program's stdout
string res = cmd >> run("input");     # the same, with text on stdin
num code = term >> status;            # exit code (127 — program not found)
string err = term >> stderr;          # stderr, separate from stdout
do(cmd >> run);                       # output straight to the terminal, code in term >> status
```

The runtime reads stdout and stderr while feeding stdin. macOS and Linux use `poll`.
On Windows two worker threads read the output streams.

### Network

Native `fetch`, `post` and `download` requests identify themselves with
`User-Agent: bit/1.0`, including after redirects. No external HTTP utility is used.


On Windows, `fetch`, `post`, and `download` use system WinHTTP; on macOS and Linux they use
the libcurl library. No external program is launched. Linux requires the shared library
`libcurl.so.4`; if unavailable, the operation raises an error for `recover`. HTTPS verifies the certificate
and server name. URLs with embedded usernames or passwords fail. Downloads first write a
temporary sibling file, replacing the destination only after the complete response.

`ping` uses system ICMP facilities without launching a program: IPv4 and IPv6, with one
wait of up to one second after name resolution. On macOS and Linux the system must permit
ICMP sockets; if the request cannot be sent or there is no response, it returns `false`.

**HTTP:**

| Method | What it does |
|---|---|
| `"url" >> fetch` | GET — return the response body |
| `"url" >> post(data)` | POST — return the response |
| `"url" >> download("file")` | download into a file |
| `"host" >> ping` | `true` if the host answers |

**DNS:**

| Method | What it does |
|---|---|
| `"host" >> ip` | resolve a name to an IP address |

**TCP and UDP (sockets directly):**

| Method | What it does |
|---|---|
| `net >> listen(port)` | listen on all IPv4 interfaces → `server` |
| `net >> listen(port, "address")` | listen on a specified IPv4 address → `server` |
| `s >> accept` | accept a connection → `conn` |
| `c >> peer` | remote address and port as an `ip:port` string |
| `"ip:port" >> connect` | connect over TCP → `conn` |
| `"ip:port" >> connect(ms)` | connect over TCP, waiting no longer than `ms` milliseconds |
| `"ip:port" >> udp` | open UDP → `conn` |
| `c >> send("...")` | send |
| `c >> send(data)` | send all `bytes`, including zero bytes |
| `c >> recv` | receive a string |
| `c >> recv(count, timeout_ms)` | receive up to `count` bytes as text, with a timeout |
| `c >> recv_bytes(count, timeout_ms)` | receive binary data → `bytes` |
| `c >> close` / `s >> close` | close |

```
# server
server s = net >> listen(9100);
conn c = s >> accept;
string msg = c >> recv;
do(c >> send("echo: {msg}"));
do(c >> close);
do(s >> close);

# client
conn c = "127.0.0.1:9100" >> connect;
do(c >> send("hello"));
print(c >> recv);
do(c >> close);
```

`listen` takes a port from 0 to 65535 and a numeric IPv4 address such as `"127.0.0.1"`;
hostnames and IPv6 are not supported here yet. Without an address it listens on all
interfaces. The socket uses `SO_REUSEADDR`; failures close it and can be caught by `recover`.
`connect` and `udp` take a numeric IPv4 address and port such as `"127.0.0.1:9100"`;
the port must contain only digits and be in 0–65535. Invalid addresses raise an error.
`peer` returns the remote end of a connected socket; a lookup failure is an error.

`os >> clock` returns monotonic milliseconds from an arbitrary origin. Subtract two
values to measure an interval; this is not calendar time, and values cannot be compared
across reboots or computers.

`recv` returns what a single read from the system gives; over TCP a long message may arrive in parts.
In `recv(count, timeout_ms)`, the count is in bytes (1–2147483647) and the timeout is in
milliseconds (0–2147483647). A zero timeout checks for data without waiting. A timeout
is an error that `recover` can handle, while a clean TCP close returns an empty string.
Join the chunks before processing text when a UTF-8 character can span two reads.

`recv_bytes` takes the same count and timeout as `recv` and preserves arbitrary bytes.
It returns one system read, so TCP data can arrive in chunks. Free the returned `bytes`
with `do(data >> free)`. An empty result means a TCP close; an empty UDP datagram has
the same representation. Sending empty `bytes` sends an empty UDP datagram.

`connect(ms)` bounds the connection wait. macOS and Linux use a nonblocking socket
and `poll`; Windows uses a socket timeout.
What happened is told by `term >> error_code`: `1` the target refused, `2` the wait ended,
`3` no route to the target, `0` the failure has no code. The codes are the same on macOS,
Linux and Windows. A plain `connect` also fills `error_code` for refused and unreachable
targets, and a timed-out `recv` gives `2`.

### window: native macOS and Windows windows

`window` is an opaque explicitly closed handle, available on macOS 13+ and Windows 10+.
Linux constructors/methods are compile errors. No external program is launched.
Windows uses User32/GDI32; macOS uses AppKit and requires the main thread.

```
window w = ui_window("Bit", 800, 600);
while w >> alive {
    WindowFrame f = w >> poll;
    if f >> close_requested { do(w >> close); break; }
    bytes pixels = mem >> take((f >> width) * (f >> height) * 4);
    # Fill every pixel here, then present and release the caller's buffer.
    recover { do(w >> present(pixels)); }
    else { print(term >> error); }
    do(pixels >> free);
    do(term >> wait(10));
}
```

| Method | Result |
|---|---|
| `ui_window(title, width, height)` | create a visible window; dimensions in 1..32768 |
| `w >> alive` | whether the window still exists; false for closed/stale handles |
| `w >> poll` | nonblocking message processing and a new `WindowFrame` snapshot |
| `w >> key(code)` | key held in the latest snapshot |
| `w >> key_pressed(code)` / `key_released(code)` | key transitions since the preceding poll |
| `do(w >> present(pixels))` | display a `bytes` frame matching the client size |
| `do(w >> close)` | destroy window and release its cached image; repeatable |

All operations on a live window check its creator thread ID. Calling them from
another thread fails through `recover`, including `poll`, `present` and `close`.
Aliases share one handle: closing one closes them all. Reused registry slots have
new generations, so old handles cannot operate on a newer window. Global windows
may be declared without opening a socket or window; initialize before reading.

`poll` processes at most 4096 queued messages and never waits for input. It can
also dispatch messages for other windows on the same thread. Each window retains
its own pending transitions until that window is polled. `WindowFrame` is an
ordinary reference-counted record with fields:

- `width`, `height`: current client pixels; zero when minimized.
- `mouse_x`, `mouse_y`: client pixels, origin at the upper left; can be outside
  the client area while dragging with capture.
- `left`, `right`, `middle`: held mouse buttons; each also has `_pressed` and
  `_released` bool fields, for example `f >> left_pressed`.
- `wheel`: accumulated vertical wheel delta (120 per standard wheel notch).
- `resized`, `close_requested`: events in this snapshot; reset after polling.
- `frame`: per-window increasing snapshot number, starting at 1.

Press and release can both be true in one snapshot. Losing focus releases held
keys/buttons. Reading keys requires a preceding poll; key results stay fixed
until that window is polled again. Clicking X sets `close_requested`, and leaves
`alive` true: the program decides whether to close or ignore that request.

Key codes are Windows virtual-key numbers in 0..255, reserved as the scheme for
future backends. They identify keys rather than text input:

| Keys | Codes |
|---|---|
| A–Z | `0x41`–`0x5A` (independent of letter case) |
| 0–9 | `0x30`–`0x39` |
| Left, Up, Right, Down | `0x25`, `0x26`, `0x27`, `0x28` |
| Escape, Enter, Space | `0x1B`, `0x0D`, `0x20` |
| Tab, Backspace, Delete | `0x09`, `0x08`, `0x2E` |
| Shift, Ctrl, Alt | `0x10`, `0x11`, `0x12` |
| F1–F12 | `0x70`–`0x7B` |

`present` requires exactly `width * height * 4` bytes. Each pixel is
`0xAARRGGBB`, stored as B,G,R,A bytes on little-endian Windows. Alpha is ignored.
Rows run top to bottom, no padding, with stride `width * 4`. On Windows the native path is a
32-bit BI_RGB DIB, **negative `biHeight`**, `SetDIBitsToDevice`, without scaling.
Read the size from the latest poll and recreate the buffer after resize. A size
mismatch, or a resize between poll and present, fails through `recover`: poll and
redraw on the next iteration. A minimized 0×0 window accepts an empty buffer.
The runtime copies the frame for repaint, so callers may free/reuse their bytes
immediately. Explicit `close` frees that copy. The process retains its loaded
system libraries, registered window class and reusable handle slots.

Live desktop regression: `python3 tools/test_window_windows.py --host dtwin-wan`.
It checks image orientation/colors, events, resize, creator checks, stale tokens
and 100 open/close cycles; GDI/USER counts must return to the warmed baseline.
Private bytes are reported as a diagnostic, not used as proof of leak freedom.

### Typed text (0.1.8)

`f >> text` is the UTF-8 text committed since the previous poll of this window,
not a translation of virtual-key numbers. WM_CHAR therefore follows the active
layout, Shift and AltGr. `f >> text_overflow` reports that the per-window queue
exceeded 256 Unicode scalar values: keep the oldest input and drop the excess.
Both fields reset after that window is polled; strings retained from an older
frame remain valid after later polls and closing the window.

Enter becomes `\n`, Tab stays `\t`; Backspace, arrows and other control actions
use the key methods. Other C0/C1 controls and DEL are excluded. UTF-16 surrogate
pairs become a single scalar, including pairs split across polls. Unpaired lows,
an interrupted high and invalid WM_UNICHAR scalars become U+FFFD. A pending high
surrogate waits for its low; on loss of focus it becomes U+FFFD. WM_CHAR repeat
counts are respected within the queue limit. WM_UNICHAR capability probes add
nothing. There is no IME composition/preedit API.

```bit
WindowFrame f = w >> poll;
string typed = f >> text;
if f >> text_overflow { print("Input queue overflow"); }
```

`ui_text_width(text, family, size)` measures native text in buffer pixels
with the same font rules as `ui_draw_text`. This is a layout primitive for packages;
on Linux it fails through `recover`, like native font drawing. The pixel
font in nibble ui has its own portable measurement implementation.
See [input tests and current limits](window-text-input.md).


### proc: other processes

Find, start, wait for and stop processes — on macOS, Linux and Windows. On Linux and Windows `proc`
also reads and writes another process's memory, like a debugger: on Linux through `/proc/<pid>/mem`,
on Windows through the system API (`OpenProcess`, `ReadProcessMemory`, `WriteProcessMemory`,
`VirtualQueryEx`). macOS closes other processes' memory without debugger rights, so there `read`,
`grab`, `scan`, `maps`, `write` and `paste` are a build error with a clear message.

| Form | What it does |
|---|---|
| `"name" >> proc` | find a process by name (pid `-1` if there is none); on Windows with or without `.exe` |
| `1234 >> proc` | a process by its pid |
| `"command" >> start` | start a process and return it |
| `p >> pid` / `name` / `alive` | pid / name / whether it is running |
| `p >> wait` | wait for it to finish, return the exit code |
| `p >> read(addr)` | the number (8 bytes) at an address |
| `p >> grab(addr, n)` | `n` bytes at an address → `bytes` |
| `p >> scan(value)` | `mas` of addresses where this 8-byte number lies |
| `p >> maps` | `mas` of memory regions, each line starting with `start-end rwxp` |
| `do(p >> write(addr, num))` | write a number (8 bytes) |
| `do(p >> paste(addr, bytes))` | write bytes |
| `do(p >> kill)` | stop the process; `wait` then returns 143 |

```
proc p = "exec ./target" >> start;
num v = p >> read(addr);
do(p >> write(addr, 0x00DEADBEEF000000));
mas hits = p >> scan(0x1122334455667788);
print("exit code {p >> wait}");
```

Reading or writing an address the process does not have is a failure that `recover` catches.

Differences between the systems: on macOS and Linux `start` runs the command through the shell
(`exec` makes the shell become the program, so the pid and name are the program's), on Windows the
program starts directly and a leading `exec ` is ignored — `"exec ./target"` works everywhere.
On macOS and Linux `wait` works for processes the program started itself (otherwise `-1`), and
`maps` lines on Linux carry more fields after the permissions. `kill` asks the process to finish;
right after it `alive` may still be `true`, `wait` waits for the end. A missing process (pid `-1`)
is never signalled: `kill` on it is a failure that `recover` catches. Examples: [`examples/linux/`](../examples/linux/),
[`examples/win/`](../examples/win/). In `gold_game.bit` and `gold_hack.bit` one program finds
another by name, scans its memory for a value and replaces it.

---

## Compiler checks

The compiler checks types, initialization and index ranges before generating code.

- **Array bounds.** `a >> get(i)` needs a provable index, for example from `for i in 0:a>>sz-1`
  or a check such as `if i >= 0 and i < a >> sz`. The generated code checks the current length
  before accessing the element.
- **`num` overflow.** Arithmetic that goes beyond 64 bits is caught.
- **Empty variables.** `num e();` cannot be read before it is assigned.
- **Types.** A type mismatch is a build error.

---

## Building for other platforms

Portable source can be built for each supported target. Platform-specific APIs still
produce a build error on targets where they are unavailable:

```bash
./bitc build prog.bit -o prog                  # current OS and architecture
./bitc build prog.bit -o prog --arch x86_64     # x86-64 (on an ARM Mac — via Rosetta)
./bitc build prog.bit -o prog --os linux        # Linux (assemble on Linux)
./bitc build prog.bit -o prog.exe --os windows  # Windows (needs mingw-w64)
```

Inside, the language uses one calling convention (System V) everywhere; the differences of Windows
(another calling convention, Winsock, argument quoting) are hidden in thin runtime wrappers.

On Windows a program behaves like on macOS and Linux: text is UTF-8 everywhere — in paths, commands,
arguments and the console (the program embeds a manifest and switches the console to UTF-8 while it
runs, Windows 10 1903 or newer). Files are written byte for byte, `\n` stays `\n`. Runtime messages
are the same as on the other systems.

`./tests_win.sh host` builds the test suite for Windows, runs it on a real machine over SSH and
compares the output.

---

## How the compiler works

- `bitc.bit` is the compiler itself, written in bit: lexer → parser → type checks and proofs →
  ARM64 or x86-64 assembly.
- `rt/arm64.s`, `rt/x86_64.s` are the runtime in assembly (printing, strings, arrays, files, memory,
  network, processes). The Linux and Windows runtimes are generated from them by the scripts in
  `tools/`; the generated files are committed, so building needs no extra tools.
- `tools/embed_rt.bit` embeds the runtime into the compiler, so a built `bitc` is self-contained.
- `bootstrap/` holds the four native compiler seeds. `bootstrap.sh`
  or `bootstrap.ps1` checks matching self-build generations without an external toolchain.

The default build uses bit itself and its native encoders/image writers; system libraries remain dependencies.

### Native font primitives (Windows 0.1.3, macOS 0.1.9)

The `ui` package 0.2.0 exposes `do(d >> font("Segoe UI", 18))`; existing `text`
coordinates remain X/Y positions. Installed Windows families provide native
lowercase/Cyrillic and antialiasing. Pixel fonts remain the default on every target.

Low-level support for drawing packages:

- `ui_font_height(family, pixels) -> num`: validate an installed family and return
  its text-metric height. Pixel size is 6..256.
- `ui_draw_text(buffer, geometry, text, family, pixels)`: an action used through
  `do`. Geometry is `mas(num)` with exactly `(width,height,x,y,color)`; the BGRA
  buffer length must equal width*height*4. It clips and alpha-coverage blends
  antialiased glyphs into the buffer. Coordinates are buffer pixels (logical points on macOS), color is
  0xAARRGGBB; color alpha does not make the window transparent. No wrapping;
  newline/tab are supported and ampersands are literal.

Windows implementation details follow; macOS uses the [CoreText backend](ui-macos.md).
Unknown families, invalid geometry/buffers, size/coordinate limits, malformed
UTF-8 and allocation/GDI failures raise recoverable errors. Text is limited to
one MiB of UTF-8 per call; X/Y are in -1000000000..1000000000. Every GDI object
and mask is released before returning or raising a failure. Only the clipped
text region gets a temporary bitmap, rather than a copy of the complete frame.
On Linux these primitives raise a recoverable platform error when
called; this keeps the portable pixel renderer usable. Window creation itself
requires macOS or Windows at compile time. User code must keep borrowed raw
buffers alive and synchronize concurrent mutation. System fonts require no
external rendering utility; custom font-file loading is not provided here.

The implementation requests ANTIALIASED_QUALITY; smoothing depends on font/size
support ([CreateFontW](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-createfontw)).
DIB access follows [CreateDIBSection synchronization](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-createdibsection).

### Windows DLL (Bit 0.1.4)

`bitc build library.bit --dll --export add -o library.dll`

[DLL ABI and restrictions](windows-dll.md)

Since 0.1.7, internal DLL functions can borrow immutable string parameters originating in literals; exported strings and managed string storage remain rejected. See [DX11 text](dx11-text.md).

### macOS windows and native fonts — 0.1.9

The same `window` and WindowFrame API now works on macOS arm64/x86-64. All window
creation, polling, key reads, presentation and close operations require the
**main thread**, checked before accessing a handle. Linux windows remain a build
error. macOS uses AppKit and CoreText loaded from system frameworks; Bit's own
assembler/Mach-O writer emits the executable without helper tools.

Coordinates/sizes are logical macOS points, origin at the top left. One buffer
pixel maps to one logical point; Cocoa scales this software image on Retina.
This initial backend does not provide a separate high-resolution backing buffer.
Pixels remain tightly packed BGRA with ignored alpha and explicit sRGB colors.
The runtime copies bytes into a retained CGImage/data provider, so asynchronous
repaint cannot access caller memory or a freed previous frame.

Physical keys use the existing virtual-key scheme; Command and Control both map
to Ctrl (17), Option to Alt (18), Shift to 16. PgUp/PgDn are 33/34, Home/End
36/35. Text comes from Cocoa key-event characters in UTF-8; navigation/function
keys do not insert Cocoa private-use characters. Window queues remain independent
and bounded to 256 scalars. The software widget is still single-line; IME/preedit,
dead-key composition/text services and clipboard integration are not implemented.

Native font families are installed **on that OS**. Portable aliases are `sans`
(Helvetica / Segoe UI), `mono` (Menlo / Consolas), `serif` (Times / Times New Roman).
A Windows-only font name is not silently mapped to a different Mac font.
`ui_font_height`, `ui_text_width`, `ui_draw_text` work on both systems; Linux uses
pixel fonts in the package and reports a recoverable error for native font calls.
See [macOS UI validation](ui-macos.md).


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

Random-byte stage: all four native targets passed the new regression. Three-run
self-build medians: 17.884 → 17.997 s; mem >> used 551911424 → 553877504 bytes
(+1.875 MiB). Full existing suites are scheduled again after integration.

### Native byte codecs (unreleased)

`data >> hex` encodes `bytes` as lowercase hexadecimal; `data >> b64` encodes
standard RFC 4648 base64 with padding. Both return an automatically managed
`string`. `text >> unhex` and `text >> unb64` return new `bytes`; free them
explicitly after the last use. Empty inputs produce valid empty results.

```bit
bytes data = "0001ff" >> unhex;
print(data >> b64);               # AAH/
do(data >> free);
```

Hex accepts uppercase/lowercase digits and requires an even digit count; prefixes,
spaces and other characters are errors. Base64 accepts ASCII whitespace and an
unpadded final group of two or three characters. It rejects invalid characters,
misplaced/excess padding and nonzero unused trailing bits. It does not accept the
URL-safe alphabet. Invalid input/size overflow raises a recoverable error with
`term >> error_code` 1; allocation failure uses 3. No external utility runs and
no intermediate byte array is built. Source strings follow Bit's existing
NUL-terminated string contract; use `bytes` to preserve arbitrary binary input.

Codec-stage validation: Python oracle lengths 0..256 and malformed-input cases
passed on macOS ARM64/x86-64, Arch and Windows. All 409 instruction forms from
the ARM bridge/probe matched LLVM. Three-run self-build medians after the random
stage: 17.997 → 18.157 s; mem >> used 553877504 → 556630016 bytes
(+2.625 MiB). These measurements do not replace the final full-suite run.

### Executable buffers (unreleased)

```bit
bytes code = mem >> jit(64);       # fixed-size, zero-filled RW memory
# Fill it with machine code for the target CPU and ABI.
do(code >> seal);                 # one-way transition to read/execute
num answer = code >> call(1, 2);  # zero to six num arguments; num result
do(code >> free);
```

`jit(n)` accepts 1..16777216 bytes. `seal` works only on live JIT buffers and
succeeds once; ordinary buffers cannot be sealed/called. `call` requires a
successful seal. Absent arguments are zero. Argument count/types are checked at
build time. Code uses AAPCS64 x0-x5 on ARM64, System V on macOS/Linux x86-64,
and native Windows x64 on Windows (four registers, stack arguments, 32-byte
shadow space). No floating-point arguments, callbacks or signature inference.

JIT buffers cannot grow. `set` and both forms of `write` reject sealed buffers
through aliases too. Pages are RW before sealing and RX afterwards, never RWX.
The runtime flushes the instruction cache where needed. Host policy can reject
executable mappings (including hardened macOS applications without the required
permissions); this is a recoverable error, with no silent RWX fallback.

Codes: 1 invalid size/lifecycle/write, 2 protection/cache/release failure,
3 allocation failure. Machine code is not checked: wrong instructions, wrong ABI,
invalid addresses and use after free can terminate or corrupt the process;
`recover` does not sandbox code or catch arbitrary CPU faults.

Validation: lifecycle/recover tests and native machine-code calls passed on all
four targets, including six Windows arguments, shadow-space writes and entry
stack alignment. All 525 ARM bridge/probe instruction forms matched LLVM.
Initial three-run JIT self-build: median 19.009 s (18.492..19.624); mem >> used
455606272..560988160 bytes. The earlier codec median was 18.157 s / 556630016
bytes. Memory samples vary substantially, so this is not evidence of a reduction.
A complete suite/self-build comparison follows integration.

### Native scalar calls (unreleased)

`num value = os >> call("library!symbol", a, b);` resolves and calls a native
function in the current process. The target is a string; zero to six arguments
and the result are `num`. Omitted arguments are zero. The last `!` separates the
library path and symbol, allowing `!` in paths. Each part is limited to 32767
bytes. No declaration, new keyword or signature language is introduced.

```bit
# Linux; on macOS use libSystem.B.dylib, on Windows use msvcrt.dll.
bytes text = "686900" >> unhex;    # hi followed by NUL
num length = os >> call("libc.so.6!strlen", text >> addr);
do(text >> free);
```

macOS/Linux load with RTLD_NOW | RTLD_LOCAL; Windows decodes UTF-8 paths and uses
LoadLibraryW. Names/search paths follow the OS loader. Library handles and resolved
function addresses are cached under a process-wide lock for process lifetime.
Loader calls run outside that lock; racing loads balance duplicate references.
No external tool is started. Codes: 1 invalid target, 2 load/symbol failure,
3 allocation failure. These adapter failures are handled by recover.

This is a raw machine-word interface using the host's native ABI, not a C type
checker: no floats, structs, variadic calls, callbacks, pointer lifetime tracking,
or automatic conversion of narrow signed C return values. For example, an int
returning -1 may appear as 4294967295. Native APIs' error return values must be
interpreted by the program; they are not automatically Bit errors. Incorrect
signatures/pointers can corrupt or terminate the process. Keep pointed-to buffers
alive and supply NUL termination when a native function expects a C string.

Validation: strlen, PID, failures, threaded cache use and a native six-argument
fixture passed on macOS ARM64/x86-64, Arch and Windows. The fixture uses a Unicode
library filename containing spaces and `!`, checks signed 64-bit results and
omitted zero arguments. Initial self-build median: 19.009 → 20.798 s; samples
18.615..21.354 s and mem >> used 455966720..561168384 bytes. A paired baseline
comparison is required at final integration because the samples are noisy.

### AES-256-CTR (unreleased)

`bytes encrypted = data >> aes256_ctr(key, iv);` borrows three bytes buffers and
returns a new, independently owned buffer of the same length as data. Apply the
same operation with the same key/IV to decrypt. The key must be 32 bytes and IV
16 bytes. Empty and partial-block inputs work; inputs are not modified. Free the
result and the inputs after their respective last uses.

The counter is the full 128-bit IV, incremented big-endian modulo 2^128, matching
OpenSSL's AES-256-CTR. The implementation is portable scalar code, with no external
program or cryptographic-library dependency. It computes the S-box rather than
using secret-indexed lookup tables. This implementation has vector/oracle tests,
not an independent side-channel audit. Errors use recover: 1 invalid lengths/size,
3 allocation failure.

CTR provides confidentiality only. Counter blocks must never repeat under one
key, including overlapping ranges in separate messages. Keep the IV with the
ciphertext. Use HMAC (for example the hash package) with a separate MAC key in
**encrypt-then-MAC** order: authenticate the IV, ciphertext and relevant context,
verify the tag before accepting/decrypting the message. CTR alone cannot detect
modified ciphertext or a wrong key.

References: [NIST SP 800-38A, F.5.5](https://nvlpubs.nist.gov/nistpubs/legacy/sp/nistspecialpublication800-38a.pdf#page=64),
[OpenSSL enc](https://docs.openssl.org/master/man1/openssl-enc/).

Validation: all four native targets passed NIST F.5.5, lengths 0..70, full counter
carry/wrap, 32 deterministic random OpenSSL comparisons and a 65537-byte roundtrip.
Wrong key/IV lengths, empty input and concurrent calls are covered. Initial
three-run AES self-build median: 18.162 s / 569589760 bytes, versus the previous
20.798 s / 498515968 bytes; individual samples overlap and memory varies. The
final paired baseline comparison is authoritative for the whole feature set.
