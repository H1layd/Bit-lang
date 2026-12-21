# Packages and the nibble workflow

[Русский](packages.ru.md)

nibble is the package repository/index used by bitc, not an external package-manager
program that bit runs. The compiler resolves metadata and fetches source files itself.
This guide describes the checked-in package APIs; `bitc search` determines which
versions are available in the index you selected. A local commit is not publication.

- [The first dependency](#the-first-dependency)
- [Dependency files and resolution](#dependency-files-and-resolution)
- [Names, aliases and local modules](#names-aliases-and-local-modules)
- [Documented package APIs](#documented-package-apis)
- [strx](#strx)
- [The test package](#the-test-package)
- [web and HTTP serving](#web-and-http-serving)
- [proxy](#proxy)
- [ui: frame lifecycle](#ui-frame-lifecycle)
- [ui: widgets and headless surfaces](#ui-widgets-and-headless-surfaces)
- [Writing a package](#writing-a-package)
- [Index format and offline work](#index-format-and-offline-work)
- [Publishing an immutable release](#publishing-an-immutable-release)


## The first dependency


```sh
mkdir my-project
cd my-project
bitc search strx
bitc add strx 0.1.1
```
<!-- bit-example: package-strx -->

```bit
use strx;
host { print(strx.shout("hi")); }
```
Save the program as main.bit and build/run it. The expected output is `HI!`.
The bare name resolves through bit.lock. A quoted import instead names a local file:
`use "lib/strx.bit" as strx;` is a different lookup operation.

```sh
bitc run main.bit
bitc build main.bit -o app
```


## Dependency files and resolution

| File | Meaning |
|---|---|
| `bit.deps` | direct requests: package name and optional numeric version prefix |
| `bit.lock` | resolved names, exact versions, sources, full SHAs and package paths |
| `bit.pkg` | package's own name, version, entry, included files, dependencies and license |

`add name` selects the latest available match. A request `0.1` matches `0.1.x`;
`0.1.1` selects that version. This is numeric prefix matching, not an implementation
of every ecosystem's range syntax (`^`, `~`, prerelease tags and unions).
Update respects the requests in bit.deps. remove drops a direct dependency; required
transitive dependencies can remain. Incompatible requests for one package produce
an error instead of silently installing both types under one name.

Commit both bit.deps and bit.lock. Compilation restores missing locked cache files,
using the recorded source/SHA rather than silently selecting the latest release.
A cache is replaceable; a lockfile is project input. Do not repair a cache by editing
its lib.bit in place: the next download can overwrite that edit.
Cache entries bind the full lock record and the resolved source. Legacy entries
without that provenance are not reused; restore the locked dependencies before
working offline or using read-only \`inspect\`.


## Names, aliases and local modules


```bit
use strx;
use test as checks;
use "lib/helpers.bit" as helpers;
```
Package names contain 1–64 lowercase letters, digits or hyphens and begin with a
letter. A hyphenated package needs an explicit identifier alias in source. One
module cannot be loaded under conflicting aliases, and a taken alias cannot name
a second module. Modules do not re-export a nested namespace automatically.
Types are qualified just like functions: `ui.Draw`, `web.Request`. Record fields
are still read as `value >> field`, not `value.field`.


## Documented package APIs

| Package | Documented version | Purpose |
|---|---|---|
| `strx` | 0.1.1 | small string helpers |
| `test` | 0.1.1 | tests registered as function values |
| `web` | 0.1.0 | HTTP request parsing, responses and serving |
| `proxy` | 0.1.0 | SOCKS5, HTTP CONNECT and forwarding |
| `ui` | 0.1.1 | software drawing and Windows immediate-mode widgets |

These are package versions, not the compiler's version number. Source implementations
live in the separate [nibble repository](https://github.com/H1layd/nibble).
[Recursive records](language.md#records-maps-and-function-values) can now represent
JSON arrays and objects. This does not install a parser or publish a `json` package.


## strx

`shout(text)` returns ASCII uppercased text plus `!`; `twice(text)` concatenates
it with itself. `shout("hi")` is `HI!`. Uppercase behavior follows the language's
ASCII case conversion, not a full Unicode locale transformation. Releases are pinned
by SHA: adding 0.1.1 does not change the stored record for 0.1.0.


## The test package

<!-- bit-example: package-test -->

```bit
use test;
host {
    do(test.add("sum", () -> test.eq(1 + 1, 2)));
    do(test.run());
}
```
A test callback takes no arguments and returns bool. An assertion returns true or
raises a recoverable failure; returning false also fails the test. Named callbacks
must return bool too. Empty import and a run with no registrations are supported
in 0.1.1. The runner consumes the suite, reports tests in registration order and
exits with code 1 when anything fails.

| Call | Meaning |
|---|---|
| `test.add(name, callback)` | register one test |
| `test.run()` | execute and consume the suite |
| `test.eq(actual, expected)` / `ne(...)` | compare supported number/string/bool values |
| `test.is_true(value)` / `is_false(value)` | assert a bool |
| `test.fails(operation)` | require a recoverable failure |
| `test.fails_with(operation, message)` | also require exact error text |

The summary currently reads `прошло N, упало M`; that is package output, independent
of the compiler's English diagnostics. A failing assertion includes expected and
actual values. Unexpected failures report the original error text. Do not register
or nest run during execution; package state is single-threaded. A callback can
coordinate its own workers, but registration/runner state must stay on one thread.


## web and HTTP serving

<!-- bit-example: package-web -->

```bit
use web;
fn handle(web.Request request) {
    if (request >> path) == "/" { return web.text(200, "hello"); }
    return web.text(404, "not found");
}
host { do(web.serve(8080, handle)); }
```
This example serves indefinitely and is compile-only in documentation checks.
`serve(port, handler)` listens on all IPv4 interfaces and uses its default worker
configuration. To choose the binding explicitly use
`serve_on(address, port, handler, workers, limit)`; `workers` must be positive and
negative limit is the unbounded mode. The package owns module-global serving state;
do not assume independently configurable simultaneous instances in one module.

Request fields are method, path, query, headers, body and peer. Response fields
are status, type, body and headers. Helpers include text, html, json, redirect,
set_header, header, param and form. `web.json` labels a response body as JSON; it
is not the unfinished dynamic JSON parser package.

Current web 0.1.0 and proxy 0.1.0 initialize a global loopback listener on port 0
at program startup. Import therefore has a socket side effect, even if no serving
function is called. The language supports deferred global server declarations,
but these package snapshots still contain the initializer. This is a package
limitation, not an assertion that all imports are pure.


## proxy

`proxy.open(via, target)` returns a conn. An empty via connects directly; supported
proxy schemes are `socks5://host:port` and `http://host:port`, with the package's
optional user/password forms. Hostnames are resolved by package helpers before
numeric socket operations. `socks5`, `http_connect` and their auth forms expose
specific protocols. `pipe(a,b,idle_ms)` forwards traffic, while forward/forward_on
and socks5_server are long-running service helpers.

Forwarding defaults to loopback in forward; forward_on selects an explicit address.
Module-level state is shared. These are native network operations, not a wrapper
around a system proxy utility. Socket resources still have explicit lifetimes.
See the package source API before embedding a long-running service.


## ui: frame lifecycle


```bit
use ui;
host {
    ui.Draw d = ui.create("Bit UI", 640, 480);
    while d >> alive {
        do(d >> begin >> fill(0xFF18202A));
        if d >> close_requested { do(d >> close); break; }
        do(d >> label("Hello, bit"));
        if d >> button("Save") { print("saved"); }
        bool enabled = d >> checkbox("Enabled", true);
        dec amount = d >> slider("Amount", 0.5, 0.0, 1.0);
        do(d >> finish);
        do(term >> wait(10));
    }
}
```
The native window part is Windows-only. Each frame polls input, describes all
visible widgets, then presents. begin reallocates the pixel buffer after resize.
finish returns false if another resize races present; redraw next frame. Other
errors propagate. close is explicit and repeatable and releases both the native
window and package pixels. close_requested is a request, not destruction.

Drawing chains: fill, rect(x,y,w,h,color), line(x0,y0,x1,y1,color),
text(x,y,value,color). Coordinates are client pixels from the top left. Colors
are 0xAARRGGBB, stored BGRA; alpha is ignored, without blending. The font is an
original 5x7 bitmap with Latin/Russian uppercase shapes, lowercase aliases, digits
and punctuation; unknown characters use `?`. No system fonts or IME are involved.


## ui: widgets and headless surfaces

button returns true on release inside the button that received the press.
checkbox and slider store state by label, so initial values are seeds, not values
that overwrite the widget each frame. Labels must be unique within a frame across
widget kinds. Keep labels stable to avoid retaining unnecessary state; reset clears
checkbox/slider state and active capture. Layout is vertical with 12-pixel inset,
26-pixel controls and 32-pixel row spacing; label advances by 24 pixels.

surface(width,height) creates a headless Draw. Use release to free it, and close
for a live window; release alone does not close an OS window. frame_input can feed
deterministic mouse snapshots for tests. Drawing/widget logic is available without
opening Windows windows, while create/begin/presentation remain target restricted.
Do not overwrite resource/size fields of Draw manually or free pixels behind it.


## Writing a package

A small package has an entry file and a manifest:

```text
packages/greet/
  bit.pkg
  lib.bit
```

```text
name greet
version 0.1.0
entry lib.bit
files lib.bit
license Apache-2.0
released 2026-12-02
```

```bit
fn hello(string name) { return "hello, {name}"; }
```
List every source/data file to download in files. Declare dependencies as
`dep name version`. Choose the actual license for your code. Paths must be relative
package files, not absolute paths or parent traversal. Do not rely on an undeclared
file existing beside the compiler. Package imports receive namespaces normally.


## Index format and offline work


```text
# index/names
greet
# index/greet
0.1.0 https://github.com/owner/repository FULL_40_CHARACTER_COMMIT_SHA packages/greet
```
The first file lists searchable names. Each version record contains version,
source, full SHA and package path. The placeholder above must be replaced with a
real commit. Local offline indices can replace the source URL with a directory
and set BIT_NIBBLE_INDEX to their index folder. Quote fields containing spaces.
Quoted backslashes and quotes are escaped; old unquoted records remain readable.
On Windows drive and UNC paths retain their absolute meaning.

BIT_HOME isolates a test cache. Offline tests should use a temporary project and
cache, call add, compile a bare use, invoke an exported function and check output.
Compiling lib.bit by file path alone does not exercise index/lock resolution.


## Publishing an immutable release

1. Set a new version, update code/docs and test actual package installation.
2. Commit package files and record their full commit SHA.
3. Append the new version row to the index and add the name when first publishing.
4. Commit the index last; publish package objects before or together with the index.
5. Keep old version rows unchanged. They identify immutable snapshots, not the moving main branch.

A commit cannot contain its own final SHA in an index row. Separate package and
index commits solve that problem. Rewriting history changes SHAs; preserve old
package commits under compatibility refs/tags before replacing branch history.
Do not silently edit existing lockfiles or old release records to hide a rewrite.
See the separate nibble repository's tools/test_index.py for exact-SHA checks.
