# Writing a kernel in bit

`bitc build kernel.bit --os bare -o kernel.bin` produces a freestanding x86-64 image:
no operating system, no libc, no linker, no helper tools. The file is a multiboot
image (an address-style header, so QEMU `-kernel` and GRUB load it as is). The same
compiler, the same language and the same runtime functions as an ordinary program
are used; only the small part that talked to an operating system is replaced.

```bash
bitc run examples/kernel/hello.bit --os bare      # boots in QEMU, serial output on the terminal
bitc build examples/kernel/hello.bit --os bare -o hello.bin
qemu-system-x86_64 -kernel hello.bin -serial stdio -display none
```

`bitc run --os bare` needs `qemu-system-x86_64`. It passes the guest's exit code on:
when `host` ends, or `term >> exit(code)` runs, the kernel powers the machine off
(QEMU debug-exit, then ACPI) and the code becomes the exit code of `bitc`.

## The machine you start on

| | |
|---|---|
| Entry | multiboot, 32-bit protected mode; a generated stub builds page tables and enters 64-bit mode |
| Memory map | image at 1 MiB; the first GiB is identity-mapped with 2 MiB pages, writable and executable |
| Stack | 1 MiB inside the image |
| Heap | from the end of the image: half of the RAM above it, at most 64 MiB; the rest is listed by `mem >> regions` |
| Console | `print` writes to COM1 (115200 8N1); on QEMU use `-serial stdio` |
| Processor | one core, SSE enabled, interrupts off, no timer, no devices initialised |
| Boot data | multiboot info pointer at physical 0x600, magic at 0x604, `mem_upper` (KiB) at 0x608 |

Everything outside the language runtime is yours: remapping the interrupt controller,
programming the timer, page tables, drivers.

## What works, what does not

Everything that needs no operating system works: numbers, strings and interpolation,
`mas`, `map`, records, enums, functions and function values, `recover`, `print`,
`mem >> take` and `free`, runtime errors (they print the message and power off).
Not available (the build says so): files, directories, processes, sockets, threads and
channels, terminal input, `dec` formatting and parsing, the native primitives (random
bytes, hex, base64) and graphics. A program that uses one fails at
build time with `the bare target does not provide ...`.

## The processor: `cpu`

`cpu` and the raw-memory methods below exist only with `--os bare`; on any other
target they are build errors.

| | |
|---|---|
| `cpu >> inb(port)`, `inw`, `inl` | read 8, 16 or 32 bits from an I/O port |
| `do(cpu >> outb(port, value))`, `outw`, `outl` | write to an I/O port |
| `do(cpu >> halt)` | stop until the next interrupt (`hlt`) |
| `do(cpu >> irq_on)`, `do(cpu >> irq_off)` | enable or disable interrupts (`sti`, `cli`) |
| `do(cpu >> on(vector, handler))` | run the function `handler` for interrupt `vector` (0-255), or for the `syscall` instruction (256) |
| `cpu >> cr3`, `do(cpu >> set_cr3(table))` | the page table root |
| `do(cpu >> flush(address))` | drop one translation (`invlpg`) |
| `cpu >> msr(n)`, `do(cpu >> set_msr(n, value))` | model-specific registers |
| `cpu >> ticks` | the time-stamp counter |

| | |
|---|---|
| `mem >> read(address)`, `read32`, `read8` | read 8, 4 or 1 bytes at an address |
| `do(mem >> write(address, value))`, `write32`, `write8` | write 8, 4 or 1 bytes |
| `mem >> regions` | the physical memory map: a `mas` of `num` in triples base, length, type |

A handler is a normal function written as `fn handler(num vector, num error, num frame)`;
the error code (pushed by the processor for some exceptions, 0 otherwise) and the frame
may be left out, so `fn tick(num vector)` is a handler too. The build rejects anything
else: `on expects a function written as fn handler(num vector, num error, num frame)`.
A device interrupt must be acknowledged by the handler (`do(cpu >> outb(32, 32))` for
the first interrupt controller). Every interrupt saves and restores all integer registers
and the SSE state, so handlers may use `dec` arithmetic while the interrupted code is in
the middle of its own (`examples/kernel/sse.bit`). Handlers run with interrupts off. An
interrupt with no handler prints its number, error code, address and the faulting
address of a page fault, then powers off.

```bit
num ticks = 0;

fn tick(num vector) {
    do(ticks >> ch(ticks + 1));
    do(cpu >> outb(32, 32));
}

host {
    # ... remap the controller, program the timer (see examples/kernel/timer.bit)
    do(cpu >> on(32, tick));
    do(cpu >> irq_on);
    while ticks < 5 { do(cpu >> halt); }
}
```

Keep page tables and other hardware structures in memory from `mem >> take`: the
allocator never hands those pages out again (`examples/kernel/paging.bit`). The heap
turns interrupts off while it works and restores the previous state, so handlers may
allocate too (strings, `mas`, `print` with interpolation).

### Physical memory: `mem >> regions`

`mem >> regions` reads the memory map the boot loader passed and returns it as triples:
base address, length in bytes, type. Type 1 is RAM the kernel may use; everything below
the end of the heap (low memory with the boot tables, the image, its stack and the heap)
is already cut away from it, and its ranges start on a 4 KiB boundary. Other types are
the loader's own numbers (2 reserved, 3 ACPI tables, 4 ACPI storage, 5 bad memory) and
are passed through unchanged. Hand pages out of the type 1 ranges with your own
allocator; only the first GiB is mapped at boot, so map higher ranges before touching
them.

```bit
mas r = mem >> regions;
num i = 0;
while i + 2 < r >> sz {
    if r >> get(i + 2, 0) == 1 {
        print("free: {r >> get(i, 0)} .. {r >> get(i, 0) + r >> get(i + 1, 0)}");
    }
    do(i >> ch(i + 3));
}
```

## Tasks, user mode and system calls

| | |
|---|---|
| `cpu >> stack(top, function)` | a new task that will run `function` on the stack ending at `top`; returns its context |
| `do(cpu >> swap(save_at, next))` | store the current context at address `save_at` and continue the context `next` |
| `do(cpu >> resume(next))` | in an interrupt handler: when the handler ends, continue the context `next` instead of the interrupted one |
| `do(cpu >> user_init(kernel_stack_top))` | install a GDT with ring 3 segments and a TSS; `int 0x80` becomes callable from user mode; interrupts and `syscall` from ring 3 run on this stack |
| `do(cpu >> user(address, stack_top))` | jump to ring 3 at `address` with the given stack |

A context is one number: the address of a saved frame (the table below), with the SSE
registers saved in the 512 bytes under it. A handler's `frame` argument is the context of
the interrupted code, `cpu >> stack` makes one for a new task, and `swap` saves the current
code as one, so all three mix: a task interrupted by the timer can be continued with
`swap`, and a task that called `swap` can be continued by `resume`. The contexts live in
memory you choose (cells of a `mem >> take` buffer), and the scheduler is ordinary bit code
that picks the next one.

`swap` is cooperative (`examples/kernel/tasks.bit`) and never changes whether interrupts
are on: the next context runs with the caller's setting. `resume` is preemption: a timer
handler stores `frame`, picks another context and resumes it (`examples/kernel/preempt.bit`);
a context continued this way gets back its own interrupt setting, so a new task from
`cpu >> stack` starts with interrupts on. `resume` outside a handler stops the machine with
a message. A task function that returns ends the machine.

A ring 3 program is a context too: take a new task's frame and turn it into a user one by
writing `rip`, `cs` 35, `rflags` 514, `rsp` and `ss` 27 into it. Its frame sits at the top
of the stack given to `cpu >> stack`, and that stack becomes the program's kernel stack:
whenever such a context is continued, its interrupts and `syscall`s land there. Switching
`cpu >> set_cr3` before `resume` gives every program its own address space
(`examples/kernel/processes.bit`).

A handler receives `(vector, error, frame)`; `frame` is the address of the registers saved
by the interrupt, readable and writable with `mem >> read`/`write`:

| field | offset | field | offset |
|---|---|---|---|
| r15 | 0 | rbp | 80 |
| r14 | 8 | rbx | 88 |
| r13 | 16 | rdx | 96 |
| r12 | 24 | rcx | 104 |
| r11 | 32 | rax | 112 |
| r10 | 40 | vector | 120 |
| r9 | 48 | error code | 128 |
| r8 | 56 | rip | 136 |
| rdi | 64 | cs, rflags | 144, 152 |
| rsi | 72 | rsp, ss | 160, 168 |

System calls come in two ways, both handled by an ordinary handler. With `int 0x80` the
user program puts the number and arguments in registers, the handler registered with
`do(cpu >> on(128, handler))` reads them from the frame and may store a result in `rax`
(offset 112) for the program to see. The `syscall` instruction (what Linux programs
use) is enabled by `do(cpu >> on(256, handler))`: it sets up the model-specific registers
(EFER.SCE, STAR, LSTAR, SFMASK), switches to the kernel stack given to `user_init`, and
calls the handler with vector 256 and the same frame: `rip` and `rsp` are the user
program's, `rflags` the flags it had, `rcx` and `r11` are overwritten as the instruction
defines. The return goes back to the instruction after `syscall`, with whatever the
handler wrote into the frame. Call `user_init` before the first `syscall` runs. Ring 3
code can only use pages with the user flag; `examples/kernel/user.bit` builds such tables
and runs a program that calls the kernel twice with `int 0x80`,
`examples/kernel/syscall.bit` does the same with `syscall` and passes a result back.

### A scheduler with priorities and sleep

There is no scheduler in the language: it is a function that picks the next context.
`examples/kernel/scheduler.bit` is about forty lines of bit. The timer handler stores `frame`
under the current task's number, picks the awake task with the highest priority (equal
priorities take turns) and calls `cpu >> resume` on its context. A task sleeps by writing
the tick it wants to wake at into a cell and halting; the picker skips it until then. When
no task is awake the main context runs.

## Devices

Devices are ports and memory, and drivers are ordinary functions.

**Screen.** In text mode the VGA buffer at `0xb8000` holds 80 by 25 cells; a cell is a
character byte followed by a color byte (letter color in the low four bits, background in
the high four). `examples/kernel/vga.bit` clears it and writes text with `mem >> write8`.

**Keyboard.** The PS/2 controller raises interrupt 1 for every key event and keeps the scan
code at port `0x60` (`cpu >> inb(96)`). Scan code set 1: a press is the key's code, a release
the code plus 128. Unmask the line at the interrupt controller (`do(cpu >> outb(33, 253))`
once the controller is remapped), register `cpu >> on(33, handler)` and acknowledge with
`do(cpu >> outb(32, 32))`. `examples/kernel/keyboard.bit` turns press events into characters
with a table indexed by the scan code and collects a line.

The tests drive both the way a person would: they press keys through the emulator's control
channel and read the screen buffer back out of guest memory (`tools/test_bare_kernel.py`).

## Examples

`examples/kernel/hello.bit` (a kernel that computes and prints), `features.bit`
(records, maps, `recover` and strings with no operating system), `timer.bit` (ports,
the interrupt controller, a timer interrupt handled by a bit function) and
`paging.bit` (new page tables, one physical page at two virtual addresses), `tasks.bit` (two tasks switching stacks), `user.bit` (a ring 3 program making system calls with
`int 0x80`), `syscall.bit` (the same with the `syscall` instruction), `regions.bit` (the
physical memory map), `sse.bit` (`dec` arithmetic in a timer handler), `pages.bit` (a
physical page allocator), `preempt.bit` (two tasks that never yield, switched by the timer)
and `processes.bit` (two ring 3 programs in their own address spaces at the same virtual
address, preempted by the timer, calling the kernel with `syscall`), `scheduler.bit`
(priorities and sleep), `vga.bit` (text on the screen) and `keyboard.bit` (a line typed on
the PS/2 keyboard).
`python3 tools/test_bare_kernel.py` builds and boots all of them.

## How it is built

`rt/bare/kernel.c` is the freestanding support (heap, console, formatted text, the
interrupt entry code); `tools/make_bare_runtime.py` compiles it and cuts the ordinary
runtime down to the functions whose whole call tree needs only that support, writing
`rt/bare/*.s`. `backend/bare.bit` lays the sections out at 1 MiB and writes the
multiboot header. No file is edited by hand.
