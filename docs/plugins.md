# Compiler plugins

[Русский](plugins.ru.md)

A plugin adds names to the compiler itself: new functions with their own machine code.
Programs then call them like built-in ones. Libraries (`use json;`) stay as they are;
plugins are for things a library cannot do.

```
bitc plus examples/plugins/bits.bit     # add a plugin
bitc plus                               # list plugins: name and sha256
bitc minus bits                         # remove it
```

`plus` copies the file into the compiler sources, rebuilds the compiler with it, checks that
the new compiler builds itself again with identical output, and only then replaces the running
one. The previous compiler is kept as `bitc.old`. If anything fails, nothing is changed.

A plugin runs **inside the compiler**, so `plus` prints its sha256 and asks you to type the plugin
name. Add `--yes` only in scripts. Only add plugins you trust.

The sources are looked up in `$BIT_SOURCE`, then in the source snapshot saved
by `install.sh` for the running build, then in `$BIT_HOME/src` (`~/.bit/src` by
default). The installer keeps snapshots by commit in `$BIT_HOME/compiler-sources`
and does not replace existing source trees. Native `bitc upgrade` does not currently
save a new snapshot: set `BIT_SOURCE` to a matching checkout when changing
plugins after that kind of upgrade. The new compiler replaces the one in
`$BIT_HOME/bin` (or the compiler built in the source folder).

## Official plugins

Plugins that ship with bit live in `official/` and are added by name:

| Plugin | What it adds |
|---|---|
| `ui` | the window, drawing and DX11 runtime: `window`, `ui_window`, `use ui;` programs and DX11 overlays |

```
bitc plus ui
```

The compiler core does not carry this code. A program that opens a window without the plugin
stops with `this program uses windows: add the ui plugin with: bitc plus ui`.
`official/ui.bit` is generated from `rt/window` and `rt/dx11` by `tools/embed_rt.bit`; do not edit it.

## Writing a plugin

A plugin is a bit file with five functions:

| Function | Returns |
|---|---|
| `names()` | the names it adds, as a `mas` of strings |
| `label(name)` | the assembly label that is called, without the `_bit_` prefix |
| `signature(name)` | argument types separated by commas: `""`, `"num"`, `"num,num"`, `"string,num"` |
| `result(name)` | the result type: `"num"`, `"string"`, `"void"` |
| `asm(os, used, out)` | adds assembly lines to `out` for the names listed in `used` |

`os` is `macos-arm`, `macos-x86`, `linux` or `windows`. Arguments arrive in `x0, x1, ...`
(arm64) or `rdi, rsi, rdx, rcx, ...` (x86-64); the answer goes back in `x0` / `rax`.
Only the names a program actually calls are listed in `used`, so unused plugins cost nothing.
Instructions the built-in assembler does not know can be written as raw words
(`.long`) or bytes (`.byte`). See `examples/plugins/`.

Plugin names use `a-z`, `0-9` and `_` and start with a letter. Two plugins cannot add the same name.

## Replacing parts of the compiler

A plugin may also replace functions of the compiler itself. Such a file starts with two header lines
and then contains ordinary functions:

```
# patches: usage
# compiler: 0.1.9

fn usage() {
    print("hello");
    do(usage_original());
}
```

`bitc plus` renames the compiler's own `usage` to `usage_original` and puts the plugin's version in
its place, so the plugin can wrap the original or replace it completely. Other functions in the file
are added to the compiler as helpers. `# compiler:` must equal the compiler's release number, so a
plugin made for another version is refused. Two plugins cannot replace the same function, and a
function that does not exist is an error. `bitc plus --diff file.bit` shows what a plugin would replace
without installing it. A file is either this kind or the kind with `names()` above, not both.
See `examples/plugins/banner.bit`.

## Limits

Plugins that add functions do not add new types or methods. `bitc upgrade` carries your
function plugins over and builds the new compiler with them (it uses the source folder from `BIT_SOURCE`). If the new
compiler does not build with them, it is installed without plugins and says so. Plugins that replace compiler
functions fit one compiler version only: add them again with `bitc plus` after an upgrade.
