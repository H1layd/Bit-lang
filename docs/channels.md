# Native scalar channels

`rt/channel/native.c` is the source of the queue, compiled to checked-in assembly
for arm64 macOS and x86-64 macOS/Linux/Windows. It uses pthread mutexes/conditions
on POSIX and critical sections/condition variables on Windows. The generated code
is embedded in the compiler; Bit programs never invoke a C compiler or helper utility.
Windows entry points keep the runtime's System V calling convention and use the
Windows ABI for OS calls. Native layout probes validate the opaque synchronization
storage against platform headers; the x86 stack audit includes all five entry points.

Regenerate in this order:

```sh
python3 tools/make_channels.py
python3 tools/make_linux_rt.py
python3 tools/make_windows_rt.py
./bitc run tools/embed_rt.bit
```

Then rebuild `bitc`, regenerate the three bootstrap seeds with `bitc asm`, bootstrap
again, and run tests. Never hand-edit the generated channel assembly or bootstrap seeds.

Registry kind 6 identifies a channel. Each operation retains the queue for its full
call, including condition waits and argument evaluation. The final registry release
calls `_bit_chan_destroy` after the registry lock has been released. No channel lock
is held during allocation, result-box registration, error reporting, or registry release.
Scalar results use ordinary managed boxes; enum results use ordinal + 1. Receiving
from an already drained, closed channel returns zero without allocating a result box.

Tests exercise FIFO/draining, zero/false, enum separation, invalid capacities,
closed sends, simultaneous producers/consumers with exact duplicate/loss checks,
close waking waiters, aliases/containers/closures, partial record construction,
argument-induced replacement of the last external owner, and recover cleanup.

## Self-build measurement (macOS, three runs)

| Source | Median seconds | Median `mem >> used`, bytes |
| --- | ---: | ---: |
| Before channels (`ca1e288`) | 8.120 | 143,540,224 |
| Channels, including scaled-address parsing | 8.823 | 148,389,888 |
| Channels plus Windows source-path normalization | 9.015 | 147,931,136 |
| Control: channel type checks, embedded channel code replaced by unused destructor stubs | 8.180 | 144,310,272 |

The control is an isolated experiment, not a usable channel runtime or shipped source.
It indicates that most of the additional memory/time comes from parsing and emitting
four additional embedded assembly blocks. Existing array/map/record headers do not
grow. These readings measure compiler memory at build completion, not a separately
sampled high-water mark. Timings vary with machine load.

For WAN testing, `BIT_WIN_ARCHIVE=1 ./tests_win.sh dtwin-wan` transfers one xz archive
instead of individual executables; this optional test path needs remote Python >= 3.12.
