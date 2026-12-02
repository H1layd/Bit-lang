# Learn bit with complete programs

[Русский](tutorial.ru.md)

Each marked example below is a complete program. Save one example at a time as
`main.bit` and run `bitc run main.bit`. Repository builds use `./bitc` instead.
On Windows build `main.exe` and run it separately. Programs that create files use
relative paths; choose a scratch working directory for those examples.

Examples are checked by `tools/test_docs.py`. Network and window examples are
compiled rather than run automatically. Package examples need the corresponding
package installed; the checker can use a local nibble source tree offline.

- [The entry point](#the-entry-point)
- [Values, functions and arithmetic](#values-functions-and-arithmetic)
- [Strings and generating source](#strings-and-generating-source)
- [Arrays, transforms and aliases](#arrays-transforms-and-aliases)
- [Records and maps](#records-and-maps)
- [Distinct enum values](#distinct-enum-values)
- [Absence with mb](#absence-with-mb)
- [Closures and custom methods](#closures-and-custom-methods)
- [Custom chain syntax](#custom-chain-syntax)
- [Text files and paths](#text-files-and-paths)
- [Binary memory and byte order](#binary-memory-and-byte-order)
- [Handling runtime failures](#handling-runtime-failures)
- [Shared data and locks](#shared-data-and-locks)
- [Passing values through channels](#passing-values-through-channels)
- [A bounded TCP client](#a-bounded-tcp-client)
- [An explicit Windows window](#an-explicit-windows-window)
- [Where to go next](#where-to-go-next)


## The entry point

Execution begins in host. print appends a newline. Comments begin with # and run to the end of the source line. Statements normally end with a semicolon. Braces delimit a block; a colon plus indentation is an alternative for block constructs.

<!-- bit-example: hello -->

```bit
host {
    print("hello, bit");
}
```

Expected output:

```text
hello, bit
```

## Values, functions and arithmetic

num is signed 64-bit, dec is IEEE binary64, and bool is true/false. Function return types are inferred from returns. Use a fractional operand for fractional division: 7.0 / 2 gives 3.5. Integer 7 / 2 computes integer division; declaring a dec does not turn an already integer division into fractional arithmetic. Overflow is checked for num. A function without a return value is called as an action through do.

<!-- bit-example: basics -->

```bit
fn add(num a, num b) { return a + b; }
host {
    num answer = add(20, 22);
    dec ratio = 7.0 / 2;
    bool ready = answer == 42;
    print(answer);
    print(ratio);
    print(ready);
}
```

Expected output:

```text
42
3.5
true
```

## Strings and generating source

Ordinary strings interpolate expressions in braces. Double the braces when the brace itself is text. Raw strings leave both braces and backslashes unchanged. They do not support multiline content or quote escaping. To include a single quote, choose a double-quoted raw string, and vice versa. A backslash before the closing quote remains part of the value. UTF-8 character counts differ from encoded byte counts. Case conversion is ASCII-only.

<!-- bit-example: raw -->

```bit
host {
    string source = r'host { print("test"); }';
    string path = r'C:\work\new\';
    string name = "bit";
    print(source);
    print(path);
    print("name: {name}");
}
```

Expected output:

```text
host { print("test"); }
C:\work\new\
name: bit
```

## Arrays, transforms and aliases

The array contains one element type. each computes a new array and sort in an expression returns a sorted copy. it names the current element of keep/each/key expressions. alias and even refer to the same array; set mutates that shared data. values remains unchanged because the transform created a new array. ch would rebind only the named variable. A range a:b includes both endpoints. For dynamic indexing use a proven bounds check or get(index, fallback).

<!-- bit-example: arrays -->

```bit
host {
    mas values = (3, 1, 2);
    mas even = values >> each(it * 2) >> sort;
    print(even >> join(","));
    mas alias = even;
    if (alias >> sz) > 0 { do(alias >> set(0, 4)); }
    print(even >> each(it * 2) >> join(","));
    print(values >> join(","));
}
```

Expected output:

```text
2,4,6
8,8,12
3,1,2
```

## Records and maps

Declare a record before using its type. The constructor follows field order. p >> x reads a field; do(p >> x(value)) writes it. Fields are not accessed through a dot. map points = (Point) creates an empty map with Point values. Keys are strings; get without a fallback fails for a missing key. Iteration follows insertion order. Assigning a record or storing it in a map shares its data, rather than copying all fields.

<!-- bit-example: records -->

```bit
record Point:
    num x;
    num y;
host {
    Point point = Point(2, 3);
    Point alias = point;
    do(alias >> x(9));
    map points = (Point);
    do(points >> set("home", point));
    print(point >> x);
    print(points >> get("home") >> x);
    print(points >> sz);
}
```

Expected output:

```text
9
9
1
```

## Distinct enum values

Members are qualified through the type name. Values of different enums cannot be compared or substituted; an enum is not implicitly a num. Printing gives the member name. pick computes its input once and has no fall-through; one branch may list several values. else is optional when no fallback action is needed. A break inside pick refers to an enclosing loop.

<!-- bit-example: enums -->

```bit
enum Color { red; green; blue; }
host {
    Color color = Color.green;
    print(color);
    pick color {
        Color.red { print("stop"); }
        Color.green, Color.blue { print("continue"); }
    }
}
```

Expected output:

```text
green
continue
```

## Absence with mb

A function can return a value or none and infer mb(T). Test has before unwrapping, or supply a fallback. Zero, false and empty strings can all be present. get with no fallback on none is a recoverable failure. Fallback expressions are lazy. There is only mb, not a second maybe alias, and direct nested mb is rejected. Compare unwrapped values, not the optional itself or none.

<!-- bit-example: optional -->

```bit
fn positive(num value) {
    if value > 0 { return value; }
    return none;
}
host {
    mb(num) result = positive(0);
    print(result >> has);
    print(result >> get(42));
    mb(num) zero = 0;
    print(zero >> has);
    print(zero >> get);
}
```

Expected output:

```text
false
42
true
0
```

## Closures and custom methods

A closure captures values when it is created. Rebinding base afterwards does not change the captured number. Captured arrays, maps and records still share data with aliases; capture is not a deep copy. The default one-parameter x -> expression uses num. Specify parameter types for other signatures. A named function with concrete parameter types can also be used as a value.

<!-- bit-example: closures -->

```bit
fn adder(num base) { return x -> x + base; }
host {
    all add7 = adder(7);
    print(add7(1));
    num base = 10;
    all offset = x -> x + base;
    do(base >> ch(100));
    print(offset(1));
}
```

Expected output:

```text
8
11
```

## Custom chain syntax

The receiver is supplied as the first argument. 4 >> scaled(3) is scaled(4, 3). Built-in operations and record fields have their own rules; module qualification selects a particular exported function explicitly. do is required for a standalone action, and a declaration can evaluate an action chain when producing its value.

<!-- bit-example: methods -->

```bit
fn scaled(num value, num factor) { return value * factor; }
host {
    print(4 >> scaled(3));
}
```

Expected output:

```text
12
```

## Text files and paths

make creates the directory. file builds a child path. write truncates/replaces the file; append adds at the end. read returns text and sz reports file bytes. Paths do not mean a file has already been opened. Relative paths resolve from term folder, which can be changed through term go. Module imports instead resolve relative to the importing source file. Do not treat those two path bases as interchangeable.

<!-- bit-example: files -->

```bit
host {
    dir folder = "bit-example";
    do(folder >> make);
    file report = folder >> file("report.txt");
    do(report >> write("first\n"));
    do(report >> append("second\n"));
    print(report >> read >> trim);
    print(report >> sz);
}
```

Expected output:

```text
first
second
13
```

## Binary memory and byte order

take creates zeroed memory. A u32 occupies four bytes and little means least significant byte first. Format/order are literals so the compiler knows the result type. u16/u32/i64 read as num; f32/f64 as dec. Bounds checks apply to offsets, but automatic lifetime management does not: free exactly once after the last use. Aliases do not keep freed bytes alive. read/write with no format uses the existing eight-byte numeric form.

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

Expected output:

```text
12345678
```

## Handling runtime failures

The else block runs for a failure raised inside recover. The error text is term error and a supported category is term error_code. A build error happens before execution and cannot be caught. A failure does not roll back prior writes, sends or assignments. Managed local references are cleaned up, but locks, bytes and socket/window resources still need explicit lifecycle handling. term fail raises an application-defined error.

<!-- bit-example: recover -->

```bit
host {
    recover {
        num value = "not-a-number" >> num;
        print(value);
    } else {
        print("invalid number");
    }
    print("after recover");
}
```

Expected output:

```text
invalid number
after recover
```

## Shared data and locks

Both workers update one global value. The same lock protects the whole read-modify-write operation. The error path releases the lock before propagating the message; normal execution releases it afterwards. A lock is not scoped RAII and is not released automatically on return or recover. Do not wait for a worker while holding a lock that worker needs. A thread sees globals/functions, not the enclosing function locals. wait joins workers and releases native thread resources.

<!-- bit-example: locks -->

```bit
lock guard;
num total = 0;
fn increment() {
    do(guard >> enter);
    recover {
        do(total >> ch(total + 1));
    } else {
        string message = term >> error;
        do(guard >> leave);
        do(term >> fail(message));
    }
    do(guard >> leave);
}
host {
    thread first { for i in 1:100 { do(increment()); } }
    thread second { for i in 1:100 { do(increment()); } }
    do(first >> wait);
    do(second >> wait);
    print(total);
}
```

Expected output:

```text
200
```

## Passing values through channels

The producer may block when the capacity is full. The consumer drains values before waiting for the producer, preventing a full-queue deadlock. close wakes waiters; buffered items remain readable, then recv yields none. Closing twice is allowed; sending after close fails. Operations on the queue synchronize themselves. Rebinding a shared channel variable is still a shared-variable mutation that needs synchronization. Current payloads are num/dec/bool/enums.

<!-- bit-example: channels -->

```bit
chan(num) queue(2);
host {
    thread producer {
        do(queue >> send(10));
        do(queue >> send(32));
        do(queue >> close);
    }
    num total = 0;
    while true {
        mb(num) item = queue >> recv;
        if not (item >> has) { break; }
        do(total >> ch(total + (item >> get)));
    }
    do(producer >> wait);
    print(total);
}
```

Expected output:

```text
42
```

## A bounded TCP client

This example needs a server on port 9100, so the documentation checker compiles it without connecting. connect(1000) limits connection waiting and recv limits read waiting. One recv is one chunk, not a whole protocol message. Close a successful connection on all real application paths; a recover handler outside the connection scope is not automatic socket cleanup. For binary protocols use recv_bytes and free each returned buffer. Resolve hostnames separately before using numeric IPv4 socket addresses.

<!-- bit-example: network-client -->

```bit
host {
    recover {
        conn client = "127.0.0.1:9100" >> connect(1000);
        recover {
            do(client >> send("hello\n"));
            print(client >> recv(4096, 1000));
        } else {
            string message = term >> error;
            do(client >> close);
            do(term >> fail(message));
        }
        do(client >> close);
    } else {
        print("network error: {term >> error}");
    }
}
```

## An explicit Windows window

This is Windows-only and is compiled, not opened, by the checker. A zeroed buffer presents black pixels. Read dimensions from every poll, including a minimized zero-sized frame. The runtime validates the buffer against the latest client size; a resize racing presentation is caught by recover. The sample reports presentation failures and tries the next frame. The X button requests close but does not close automatically. A cached runtime copy supports repaint after the caller frees pixels. Every operation must run on the creating thread.

<!-- bit-example: window -->

```bit
host {
    window w = ui_window("Bit", 320, 200);
    while w >> alive {
        WindowFrame frame = w >> poll;
        if frame >> close_requested { do(w >> close); break; }
        bytes pixels = mem >> take((frame >> width) * (frame >> height) * 4);
        recover { do(w >> present(pixels)); }
        else { print(term >> error); }
        do(pixels >> free);
        do(term >> wait(10));
    }
}
```

## Where to go next

- [Reference](language.md): exact method signatures and platform restrictions.
- [CLI](cli.md): project layout, flags, troubleshooting and developer builds.
- [Memory](memory.md): resource cleanup patterns and alias ownership.
- [Packages](packages.md): test, strx, web, proxy and immediate-mode ui.
