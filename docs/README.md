# bit documentation

[Русский](README.ru.md)

Start with the route that matches your task. Guides explain workflows, the reference
defines behavior, and implementation notes describe design or historical experiments.
A roadmap entry is not an implemented API. English and Russian pages use the same
code examples and are maintained together.

| Page | Purpose |
|---|---|
| [Tutorial](tutorial.md) | Complete programs from hello to channels |
| [Compiler CLI](cli.md) | Install, targets, arguments, diagnostics |
| [Language reference](language.md) | Syntax, types, methods and checks |
| [Memory and resources](memory.md) | Sharing, cleanup, manual lifetimes |
| [Packages](packages.md) | nibble and standard package APIs |
| [Plugins](plugins.md) | compiler plugins: `bitc plus` / `bitc minus` |
| [Channel contract](channels.md) | Blocking, close and ownership |
| [External programs audit](external-programs.md) | Utilities versus OS libraries |
| [Release readiness](release-readiness.md) | Validation and known limits |
| [Roadmap](roadmap.md) | Planned work and principles |
| [Native builds](native-build.md) | Own ELF/Mach-O/PE and native upgrades |
| [Inferred effects](effects-proposal.md) | Implemented inspect report and proposed restrictions |
| [Own Linux backend](own-linux.md) | Linux ELF layout and validation |
| [Optional representation](optional-model.md) | Current model and earlier storage experiment |
| [Performance measurements](performance.md) | Reproducible compiler and program benchmarks |
| [Memory history](memory-history.md) | Old measurements, not the current contract |

## Suggested reading routes

- New user: repository README → tutorial → CLI → reference as needed.
- System utility: file/dir/term sections → memory → running programs → network.
- Concurrent program: ownership → locks/thread rules → channels → error cleanup.
- Windows application: window reference → ui package → platform limitations.
- Package author: namespaces → package guide → exact-index tests in nibble.
- Compiler contributor: CLI developer workflow → ownership probes → backend notes.

## Examples and validation

Marked examples are complete programs. Unmarked code can be a fragment, a manifest,
a shell command or a protocol sketch; its surrounding explanation says how to use it.
The documentation checker validates local links and compiles/runs the marked programs.
Network listeners and UI loops are compile-only to avoid starting services or opening
windows during a documentation check. The package option uses an isolated offline
index/cache. It does not publish or update your normal project.

```sh
python3 tools/test_docs.py --compiler ./bitc
python3 tools/test_docs.py --compiler ./bitc --nibble ../nibble/nibble
```
