
// ─────────── среда выполнения bit ───────────
.p2align 2
_bit_ui_text_width:
    mov x1, x3
    b Lrt_no_system_font
_bit_ui_font_height:
    mov x1, x2
    b Lrt_no_system_font
_bit_ui_text:
    mov x1, x5
Lrt_no_system_font:
    adrp x0, Lrt_efont@PAGE
    add x0, x0, Lrt_efont@PAGEOFF
    b _bit_die
.section __TEXT,__cstring,cstring_literals
Lrt_efont: .asciz "system fonts are available on macOS and Windows; use font(\"pixel\", size)"
.text
_bit_signal_handler:                 // async-signal-safe: set one aligned flag
    adrp x9, Lrt_signalled@PAGE
    add x9, x9, Lrt_signalled@PAGEOFF
    mov w10, #1
    stlr w10, [x9]
    ret

_bit_signalled:
    adrp x9, Lrt_signalled@PAGE
    add x9, x9, Lrt_signalled@PAGEOFF
    ldar w0, [x9]
    cmp w0, #0
    cset w0, ne
    ret

_bit_signal_init:                    // Darwin sigaction: handler, mask, flags
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #16
    adrp x9, _bit_signal_handler@PAGE
    add x9, x9, _bit_signal_handler@PAGEOFF
    str x9, [sp]
    str wzr, [sp, #8]
    mov w9, #2                       // SA_RESTART
    str w9, [sp, #12]
    mov w0, #2                       // SIGINT
    mov x1, sp
    mov x2, #0
    bl _sigaction
    cbnz w0, 9f
    mov w0, #15                      // SIGTERM
    mov x1, sp
    mov x2, #0
    bl _sigaction
    cbnz w0, 9f
    add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret
9:  add sp, sp, #16
    ldp x29, x30, [sp], #16
    adrp x0, Lrt_esignal@PAGE
    add x0, x0, Lrt_esignal@PAGEOFF
    mov x1, #0
    b _bit_die

_bit_rt_ensure:                     // однократная подготовка ключа потока и замка строк
    adrp x9, Lrt_ready@PAGE
    ldrb w10, [x9, Lrt_ready@PAGEOFF]
    cbnz w10, 9f
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    adrp x0, Lrt_tkey@PAGE
    add x0, x0, Lrt_tkey@PAGEOFF
    mov x1, #0
    bl _pthread_key_create
    adrp x0, Lrt_slock@PAGE
    add x0, x0, Lrt_slock@PAGEOFF
    mov x1, #0
    bl _pthread_mutex_init
    adrp x9, Lrt_ready@PAGE
    mov w10, #1
    strb w10, [x9, Lrt_ready@PAGEOFF]
    ldp x29, x30, [sp], #16
9:  ret

_bit_lock:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _bit_rt_ensure
    adrp x0, Lrt_slock@PAGE
    add x0, x0, Lrt_slock@PAGEOFF
    bl _pthread_mutex_lock
    ldp x29, x30, [sp], #16
    ret

_bit_unlock:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    adrp x0, Lrt_slock@PAGE
    add x0, x0, Lrt_slock@PAGEOFF
    bl _pthread_mutex_unlock
    ldp x29, x30, [sp], #16
    ret

_bit_tstate:                        // → блок состояния этого потока
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    bl _bit_rt_ensure
    adrp x0, Lrt_tkey@PAGE
    add x0, x0, Lrt_tkey@PAGEOFF
    ldr x0, [x0]
    bl _pthread_getspecific
    cbnz x0, 9f
    mov x0, #64
    bl _bit_alloc
    mov x19, x0
    mov x0, x19
    mov x1, #0
    mov x2, #64
    bl _memset
    adrp x0, Lrt_tkey@PAGE
    add x0, x0, Lrt_tkey@PAGEOFF
    ldr x0, [x0]
    mov x1, x19
    bl _pthread_setspecific
    mov x0, x19
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_recover_enter:                 // x0 = frame allocated by the compiler
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_tstate
    mov x20, x0
    ldr x1, [x20]
    str x1, [x19, #168]
    str x19, [x20]
    ldr x1, [x20, #8]
    str x1, [x19, #176]
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_recover_leave:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    bl _bit_tstate
    mov x1, x0
    ldr x2, [x1]
    ldr x2, [x2, #168]
    str x2, [x1]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_own_str:                       // x0 = stack record with string and previous pointer
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_tstate
    ldr x1, [x0, #8]
    str x1, [x19, #8]
    str x19, [x0, #8]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_own_mas:                       // stack record tagged for array destruction
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_tstate
    ldr x1, [x0, #8]
    orr x1, x1, #1
    str x1, [x19, #8]
    str x19, [x0, #8]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_drop_owned:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    bl _bit_tstate
    mov x1, x0
    ldr x0, [x1, #8]
    ldr x2, [x0, #8]
    and x3, x2, #1
    and x2, x2, #-2
    str x2, [x1, #8]
    ldr x0, [x0]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    cbnz x3, _bit_mas_release
    b _bit_drop_str

_bit_setjmp:                        // x0 = буфер → 0; сохраняет x19-x30, sp, d8-d15
    stp x19, x20, [x0, #0]
    stp x21, x22, [x0, #16]
    stp x23, x24, [x0, #32]
    stp x25, x26, [x0, #48]
    stp x27, x28, [x0, #64]
    stp x29, x30, [x0, #80]
    mov x1, sp
    str x1, [x0, #96]
    stp d8, d9, [x0, #104]
    stp d10, d11, [x0, #120]
    stp d12, d13, [x0, #136]
    stp d14, d15, [x0, #152]
    mov x0, #0
    ret

_bit_longjmp:                       // x0 = буфер, x1 = значение → возврат из _bit_setjmp
    ldp x19, x20, [x0, #0]
    ldp x21, x22, [x0, #16]
    ldp x23, x24, [x0, #32]
    ldp x25, x26, [x0, #48]
    ldp x27, x28, [x0, #64]
    ldp x29, x30, [x0, #80]
    ldr x2, [x0, #96]
    mov sp, x2
    ldp d8, d9, [x0, #104]
    ldp d10, d11, [x0, #120]
    ldp d12, d13, [x0, #136]
    ldp d14, d15, [x0, #152]
    mov x0, x1
    ret

_bit_set_errcode:                   // x0 = pending code for the next raise; word 7 is scratch
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_tstate
    str x19, [x0, #56]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_term_errcode:                  // → код последней пойманной ошибки (0 = без кода)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _bit_tstate
    ldr x0, [x0, #32]
    ldp x29, x30, [sp], #16
    ret

_bit_errno_map:                     // w0 = код ошибки системы → 1 отказ, 2 таймаут, 3 нет маршрута, 0 без кода
    cmp w0, #61                        // ECONNREFUSED (Darwin)
    b.eq 1f
    cmp w0, #60                        // ETIMEDOUT (Darwin)
    b.eq 2f
    cmp w0, #51                        // ENETUNREACH (Darwin)
    b.eq 3f
    cmp w0, #65                        // EHOSTUNREACH (Darwin)
    b.eq 3f
    mov w0, #0
    ret
1:  mov w0, #1
    ret
2:  mov w0, #2
    ret
3:  mov w0, #3
    ret

_bit_errno_code:                    // → код ошибки системы из errno
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl ___error
    ldr w0, [x0]
    bl _bit_errno_map
    ldp x29, x30, [sp], #16
    ret

// Checked user locks are generated from rt/lock/native.c.
_bit_thread_start:                  // x0 = code -> stable thread token
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    // No bit thread can start before the shared registry and TLS key exist.
    bl _bit_rt_ensure
    mov x0, #128
    bl _bit_alloc
    mov x20, x0
    str xzr, [x20, #24]           // waiters
    str xzr, [x20, #32]           // 0 = unjoined, 1 = joining, 2 = joined
    str xzr, [x20, #120]          // pthread_join result
    add x0, x20, #40
    mov x1, #0
    bl _pthread_cond_init
    cbnz w0, 8f
    add x0, x20, #16
    mov x1, #0
    adrp x2, _bit_thread_run@PAGE
    add x2, x2, _bit_thread_run@PAGEOFF
    mov x3, x19
    bl _pthread_create
    cbnz w0, 9f
    bl _bit_lock
    adrp x1, Lrt_thread_next@PAGE
    ldr x21, [x1, Lrt_thread_next@PAGEOFF]
    add x2, x21, #1
    str x2, [x1, Lrt_thread_next@PAGEOFF]
    str x21, [x20, #8]
    adrp x1, Lrt_thread_list@PAGE
    ldr x2, [x1, Lrt_thread_list@PAGEOFF]
    str x2, [x20]
    str x20, [x1, Lrt_thread_list@PAGEOFF]
    bl _bit_unlock
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  add x0, x20, #40
    bl _pthread_cond_destroy
8:  mov x0, x20
    bl _free
    adrp x0, Lrt_ethread@PAGE
    add x0, x0, Lrt_ethread@PAGEOFF
    mov x1, #0
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_thread_run:                    // x0 = код потока
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    blr x0
    // State is optional: do not allocate it just to destroy it.
    adrp x0, Lrt_tkey@PAGE
    add x0, x0, Lrt_tkey@PAGEOFF
    ldr x0, [x0]
    bl _pthread_getspecific
    cbz x0, 1f
    mov x19, x0
    ldr x0, [x19, #48]
    bl _free
    mov x0, x19
    bl _free
1:
    mov x0, #0
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_thread_wait:                   // x0 = stable token; completed tokens are no-ops
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    adrp x0, Lrt_thread_list@PAGE
    ldr x20, [x0, Lrt_thread_list@PAGEOFF]
1:  cbz x20, 8f
    ldr x0, [x20, #8]
    cmp x0, x19
    b.eq 2f
    ldr x20, [x20]
    b 1b
2:  ldr x0, [x20, #24]
    add x0, x0, #1
    str x0, [x20, #24]
    mov x21, #0
    ldr x0, [x20, #32]
    cbnz x0, 4f
    mov x0, #1
    str x0, [x20, #32]
    bl _bit_unlock
    ldr x0, [x20, #16]
    mov x1, #0
    bl _pthread_join
    mov x21, x0
    bl _bit_lock
    str x21, [x20, #120]
    mov x0, #2
    str x0, [x20, #32]
    add x0, x20, #40
    bl _pthread_cond_broadcast
    b 6f
4:  ldr x0, [x20, #32]
    cmp x0, #2
    b.eq 5f
    add x0, x20, #40
    adrp x1, Lrt_slock@PAGE
    add x1, x1, Lrt_slock@PAGEOFF
    bl _pthread_cond_wait
    cbz w0, 4b
    mov x21, x0
    b 6f
5:  ldr x21, [x20, #120]
6:  ldr x0, [x20, #24]
    subs x0, x0, #1
    str x0, [x20, #24]
    b.ne 7f
    adrp x22, Lrt_thread_list@PAGE
    add x22, x22, Lrt_thread_list@PAGEOFF
61: ldr x0, [x22]
    cmp x0, x20
    b.eq 62f
    mov x22, x0
    b 61b
62: ldr x0, [x20]
    str x0, [x22]
    bl _bit_unlock
    add x0, x20, #40
    bl _pthread_cond_destroy
    mov x0, x20
    bl _free
    b 9f
7:  bl _bit_unlock
    b 9f
8:  bl _bit_unlock
    mov x21, #0
9:  cbnz x21, 10f
    mov x0, #0
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
10: adrp x0, Lrt_ewait_thread@PAGE
    add x0, x0, Lrt_ewait_thread@PAGEOFF
    mov x1, #0
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_term_raw:                      // x0 = 1 сырой режим, 0 обычный
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #128
    mov w19, w0
    mov x0, #0
    mov x1, sp
    bl _tcgetattr
    tbnz w0, #31, 9f
    ldr w1, [sp, #24]
    cbz w19, 1f
    movn w2, #0x108                  // снять ICANON|ECHO (Darwin)
    and w1, w1, w2
    b 2f
1:  mov w2, #0x108                   // вернуть ICANON|ECHO (Darwin)
    orr w1, w1, w2
2:  str w1, [sp, #24]
    mov x0, #0
    mov x1, #0
    mov x2, sp
    bl _tcsetattr
9:  add sp, sp, #128
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_term_key:                      // → строка из одного символа
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x0, #8
    bl _bit_alloc
    mov x19, x0
    mov x0, #0
    mov x1, x19
    mov x2, #1
    bl _read
    cmp x0, #1
    b.lt 9f
    ldrb w1, [x19]
    mov x20, #1
    cmp w1, #0xF0
    b.lo 1f
    mov x20, #4
    b 3f
1:  cmp w1, #0xE0
    b.lo 2f
    mov x20, #3
    b 3f
2:  cmp w1, #0xC0
    b.lo 3f
    mov x20, #2
3:  mov x21, #1
4:  cmp x21, x20
    b.hs 8f
    mov x0, #0
    add x1, x19, x21
    mov x2, #1
    bl _read
    cmp x0, #1
    b.lt 8f
    add x21, x21, #1
    b 4b
8:  strb wzr, [x19, x21]
    mov x0, x19
    b 10f
9:  strb wzr, [x19]
    mov x0, x19
10: ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_term_error:                    // → копия текста последней пойманной ошибки ("" если не было)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    bl _bit_tstate
    ldr x19, [x0, #16]
    cbnz x19, 1f
    mov x0, #1
    bl _bit_alloc
    strb wzr, [x0]
    b 2f
1:  mov x0, x19
    bl _strlen
    mov x1, x0
    mov x0, x19
    bl _bit_substr
2:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_die:                           // x0 = сообщение, x1 = строка программы
    mov x2, #0
Lrt_die_common:                     // x2 = owned message allocation, or null
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x20, x0
    mov x21, x1
    mov x23, x2
    bl _bit_tstate
    mov x19, x0
    ldr x10, [x19]
    cbz x10, 5f
    str x20, [x19, #16]
    str x21, [x19, #24]
    ldr x11, [x19, #56]
    str x11, [x19, #32]
    str xzr, [x19, #56]
    ldr x11, [x10, #168]
    str x11, [x19]
    mov x22, x10
    // Install the new error before unwinding the argument's managed reference.
    ldr x0, [x19, #48]
    str x23, [x19, #48]
    cbz x0, 1f
    bl _free
1:  ldr x12, [x19, #8]
    ldr x11, [x22, #176]
    cmp x12, x11
    b.eq 2f
    bl _bit_drop_owned
    b 1b
2:  mov x0, x22
    mov x1, #1
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_longjmp
5:  mov x19, x20
    mov x20, x21
    mov x0, #0
    bl _fflush
    sub sp, sp, #16
    str x20, [sp]
    str x19, [sp, #8]
    adrp x0, ___stderrp@GOTPAGE
    ldr x0, [x0, ___stderrp@GOTPAGEOFF]
    ldr x0, [x0]
    adrp x1, Lrt_die@PAGE
    add x1, x1, Lrt_die@PAGEOFF
    bl _fprintf
    mov x0, #1
    bl _exit

_bit_fail:                          // x0 = текст ошибки (строка bit), x1 = строка программы
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    bl _strlen
    add x21, x0, #1
    mov x0, x21
    bl _malloc
    cbz x0, 1f
    mov x22, x0
    mov x1, x19
    mov x2, x21
    bl _memcpy
    mov x19, x22
    mov x2, x22
    b 2f
1:  adrp x19, Lrt_oom@PAGE
    add x19, x19, Lrt_oom@PAGEOFF
    mov x2, #0
2:  mov x0, x19
    mov x1, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b Lrt_die_common

_bit_oom:
    adrp x0, Lrt_oom@PAGE
    add x0, x0, Lrt_oom@PAGEOFF
    mov x1, #0
    b _bit_die

_bit_key_cmp:                       // x0=a, x1=b, x2=вид → w0 (-1, 0, 1)
    cmp x2, #2
    b.eq 1f
    cmp x0, x1
    b.lt 3f
    b.gt 4f
    mov w0, #0
    ret
1:  ldrb w2, [x0]
    ldrb w3, [x1]
    cmp w2, w3
    b.lo 3f
    b.hi 4f
    cbz w2, 5f
    add x0, x0, #1
    add x1, x1, #1
    b 1b
5:  mov w0, #0
    ret
3:  mov w0, #-1
    ret
4:  mov w0, #1
    ret

_bit_mas_sort_by:                   // x0=значения, x1=ключи, x2=вид, x3=убывание, x4=строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    sub sp, sp, #64
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    ldr x23, [x19, #8]
    ldr x24, [x20, #8]
    cmp x23, x24
    b.le 1f
    mov x23, x24
1:  mov x24, #1
2:  cmp x24, x23
    b.hs 9f
    ldr x0, [x19]
    ldr x5, [x0, x24, lsl #3]
    str x5, [sp, #16]
    ldr x0, [x20]
    ldr x5, [x0, x24, lsl #3]
    str x5, [sp, #24]
    mov x25, x24
3:  cbz x25, 6f
    sub x25, x25, #1
    str x25, [sp, #32]
    ldr x0, [x20]
    ldr x0, [x0, x25, lsl #3]
    ldr x1, [sp, #24]
    mov x2, x21
    bl _bit_key_cmp
    cbz x22, 31f
    neg w0, w0
31: cmp w0, #0
    b.le 7f
    ldr x25, [sp, #32]
    ldr x0, [x20]
    ldr x5, [x0, x25, lsl #3]
    add x6, x25, #1
    str x5, [x0, x6, lsl #3]
    ldr x0, [x19]
    ldr x5, [x0, x25, lsl #3]
    str x5, [x0, x6, lsl #3]
    b 3b
6:  mov x25, #0
    b 52f
7:  add x25, x25, #1
52: ldr x0, [x20]
    ldr x5, [sp, #24]
    str x5, [x0, x25, lsl #3]
    ldr x0, [x19]
    ldr x5, [sp, #16]
    str x5, [x0, x25, lsl #3]
    add x24, x24, #1
    b 2b
9:  add sp, sp, #64
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_map_keys:                      // x0=словарь, x1=строка → mas строк
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x21, x1
    ldr x20, [x19, #8]
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x22, x0
    mov x23, #0
1:  cmp x23, x20
    b.hs 2f
    ldr x0, [x19]
    ldr x0, [x0, x23, lsl #3]
    ldr x0, [x19]
    ldr x0, [x0, x23, lsl #3]
    ldr x1, [x0]
    mov x0, x22
    mov x2, x21
    bl _bit_mas_add
    add x23, x23, #1
    b 1b
2:  mov x0, x22
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_map_values:                    // x0=словарь, x1=вид значения, x2=строка → mas
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0
    mov x21, x2
    mov x24, x1
    ldr x20, [x19, #8]
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x22, x0
    mov x23, #0
1:  cmp x23, x20
    b.hs 2f
    ldr x0, [x19]
    ldr x0, [x0, x23, lsl #3]
    ldr x25, [x0, #8]
3:  mov x0, x22
    mov x1, x25
    mov x2, x21
    bl _bit_mas_add
    add x23, x23, #1
    b 1b
2:  mov x0, x22
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_map_find:                      // map, key -> index or -1; от 8 записей — через хеш-индекс в [map+24]
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x23, x0
    ldr x19, [x0]
    ldr x20, [x0, #8]
    mov x21, x1
    cmp x20, #8
    b.ge 5f
    mov x22, #0
1:  cmp x22, x20
    b.ge 2f
    ldr x0, [x19, x22, lsl #3]
    ldr x0, [x0]
    mov x1, x21
    bl _bit_str_eq
    cbnz x0, 3f
    add x22, x22, #1
    b 1b
2:  mov x22, #-1
3:  mov x0, x22
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
5:  ldr x24, [x23, #24]
    tbz x24, #63, 6f
    mov x0, x23
    bl _bit_map_index_build
    mov x24, x0
6:  mov x0, x21
    bl _bit_str_hash
    ldr x1, [x24]
    and x22, x0, x1
7:  add x2, x24, #8
    ldr x3, [x2, x22, lsl #3]
    cbz x3, 2b
    sub x20, x3, #1
    ldr x0, [x19, x20, lsl #3]
    ldr x0, [x0]
    mov x1, x21
    bl _bit_str_eq
    cbnz x0, 8f
    ldr x1, [x24]
    add x22, x22, #1
    and x22, x22, x1
    b 7b
8:  mov x22, x20
    b 3b

_bit_str_hash:                      // x0 = строка → 64-битный хеш FNV-1a
    movz x1, #0x2325
    movk x1, #0x8422, lsl #16
    movk x1, #0x9ce4, lsl #32
    movk x1, #0xcbf2, lsl #48
    movz x2, #0x01b3
    movk x2, #0x0100, lsl #32
1:  ldrb w3, [x0], #1
    cbz w3, 2f
    eor x1, x1, x3
    mul x1, x1, x2
    b 1b
2:  eor x0, x1, x1, lsr #29
    ret

_bit_map_index_build:               // x0 = словарь → новый хеш-индекс: [маска, позиция+1 …]
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    ldr x20, [x19, #8]
    mov x21, #16
    lsl x1, x20, #1
    add x1, x1, #2
1:  cmp x21, x1
    b.hs 2f
    lsl x21, x21, #1
    b 1b
2:  add x0, x21, #1
    mov x1, #8
    bl _calloc
    cbnz x0, 3f
    bl _bit_oom
3:  mov x22, x0
    sub x1, x21, #1
    str x1, [x22]
    str x22, [x19, #24]
    mov x23, #0
4:  cmp x23, x20
    b.hs 7f
    ldr x0, [x19]
    ldr x0, [x0, x23, lsl #3]
    ldr x0, [x0]
    bl _bit_str_hash
    ldr x1, [x22]
    add x2, x22, #8
5:  and x0, x0, x1
    ldr x3, [x2, x0, lsl #3]
    cbz x3, 6f
    add x0, x0, #1
    b 5b
6:  add x3, x23, #1
    str x3, [x2, x0, lsl #3]
    add x23, x23, #1
    b 4b
7:  mov x0, x22
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_map_index_drop:                // x0 = словарь: выбросить хеш-индекс, он построится заново
    ldr x1, [x0, #24]
    tbnz x1, #63, 1f
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    mov x2, #-1
    str x2, [x0, #24]
    mov x0, x1
    bl _free
    ldp x29, x30, [sp], #16
1:  ret

_bit_map_index_add:                 // x0 = словарь: последняя запись — новая, добавить её в индекс
    ldr x1, [x0, #24]
    tbnz x1, #63, 9f
    ldr x2, [x0, #8]
    ldr x3, [x1]
    lsl x4, x2, #1
    cmp x4, x3
    b.hi _bit_map_index_drop
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x1
    sub x20, x2, #1
    ldr x0, [x0]
    ldr x0, [x0, x20, lsl #3]
    ldr x0, [x0]
    bl _bit_str_hash
    ldr x1, [x19]
    add x2, x19, #8
1:  and x0, x0, x1
    ldr x3, [x2, x0, lsl #3]
    cbz x3, 2f
    add x0, x0, #1
    b 1b
2:  add x3, x20, #1
    str x3, [x2, x0, lsl #3]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
9:  ret

_bit_value_retain:                   // value, kind: 0 scalar, 1 string, 2 managed object
    cmp x1, #1
    b.eq _bit_str_retain
    cmp x1, #2
    b.eq _bit_mas_retain
    ret

_bit_value_release:
    cmp x1, #1
    b.eq _bit_str_release
    cmp x1, #2
    b.eq _bit_mas_release
    ret

_bit_map_entry_release:              // registry kind, entry (outside registry lock)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    ldr x0, [x20]
    bl _bit_str_release
    ldr x0, [x20, #8]
    sub x1, x19, #2
    bl _bit_value_release
    mov x0, x20
    bl _free
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_map_set:                       // map, key, value, source line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    bl _bit_mas_kind
    mov x23, x0
    mov x0, x19
    mov x1, x20
    bl _bit_map_find
    tbnz x0, #63, 1f
    ldr x1, [x19]
    ldr x24, [x1, x0, lsl #3]
    mov x0, x21
    sub x1, x23, #2
    bl _bit_value_retain
    ldr x0, [x24, #8]
    str x21, [x24, #8]
    sub x1, x23, #2
    bl _bit_value_release
    b 2f
1:  mov x0, #16
    bl _bit_alloc
    mov x24, x0
    stp x20, x21, [x24]
    mov x0, x20
    bl _bit_str_retain
    mov x0, x21
    sub x1, x23, #2
    bl _bit_value_retain
    mov x1, x24
    mov x0, x19
    mov x2, x22
    bl _bit_mas_add
    mov x0, x19
    bl _bit_map_index_add
2:  mov x0, x19
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_map_remove:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _bit_map_find
    tbnz x0, #63, 1f
    mov x20, x0
    ldr x1, [x19]
    ldr x21, [x1, x20, lsl #3]
    mov x0, x19
    mov x1, x20
    bl _bit_mas_remove
    mov x0, x19
    bl _bit_map_index_drop
    mov x0, x19
    bl _bit_mas_kind
    mov x1, x21
    bl _bit_map_entry_release
1:  mov x0, x19
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_random_seed:                   // Hash a UTF-8 seed word with FNV-1a.
    movz x1, #0x2325
    movk x1, #0x8422, lsl #16
    movk x1, #0x9ce4, lsl #32
    movk x1, #0xcbf2, lsl #48
    movz x2, #0x01b3
    movk x2, #0x0100, lsl #32
1:  ldrb w3, [x0], #1
    cbz w3, 2f
    eor x1, x1, x3
    mul x1, x1, x2
    b 1b
2:  adrp x3, Lrt_random_state@PAGE
    str x1, [x3, Lrt_random_state@PAGEOFF]
    adrp x3, Lrt_random_ready@PAGE
    mov x1, #1
    str x1, [x3, Lrt_random_ready@PAGEOFF]
    ret

_bit_random_next:                   // SplitMix64 with unsigned wrapping arithmetic.
    adrp x1, Lrt_random_state@PAGE
    ldr x0, [x1, Lrt_random_state@PAGEOFF]
    movz x2, #0x7c15
    movk x2, #0x7f4a, lsl #16
    movk x2, #0x79b9, lsl #32
    movk x2, #0x9e37, lsl #48
    add x0, x0, x2
    str x0, [x1, Lrt_random_state@PAGEOFF]
    eor x0, x0, x0, lsr #30
    movz x2, #0xe5b9
    movk x2, #0x1ce4, lsl #16
    movk x2, #0x476d, lsl #32
    movk x2, #0xbf58, lsl #48
    mul x0, x0, x2
    eor x0, x0, x0, lsr #27
    movz x2, #0x11eb
    movk x2, #0x1331, lsl #16
    movk x2, #0x49bb, lsl #32
    movk x2, #0x94d0, lsl #48
    mul x0, x0, x2
    eor x0, x0, x0, lsr #31
    ret

_bit_random_range:                  // Inclusive signed bounds, source line.
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #32
    mov x19, x0
    mov x21, x2
    cmp x0, x1
    b.gt 9f
    sub x20, x1, x0
    add x20, x20, #1
    adrp x3, Lrt_random_ready@PAGE
    ldr x3, [x3, Lrt_random_ready@PAGEOFF]
    cbnz x3, 2f
    mov x0, sp
    mov x1, #16
    bl _getentropy
    cbnz w0, 8f
    mov x3, sp
    mov x4, #16
1:  ldrb w0, [x3]
    and w0, w0, #15
    add w0, w0, #97
    strb w0, [x3], #1
    subs x4, x4, #1
    b.ne 1b
    strb wzr, [x3]
    mov x0, sp
    bl _bit_random_seed
2:  cbz x20, 4f
    // Rejection avoids modulo bias. A zero width denotes the entire num range.
    neg x3, x20
    udiv x4, x3, x20
    msub x22, x4, x20, x3
3:  bl _bit_random_next
    cmp x0, x22
    b.lo 3b
    udiv x3, x0, x20
    msub x0, x3, x20, x0
    b 5f
4:  bl _bit_random_next
5:  add x0, x0, x19
    add sp, sp, #32
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  adrp x0, Lrt_random_entropy@PAGE
    add x0, x0, Lrt_random_entropy@PAGEOFF
    b 7f
9:  adrp x0, Lrt_random_bounds@PAGE
    add x0, x0, Lrt_random_bounds@PAGEOFF
7:  mov x1, x21
    bl _bit_die


// String ownership registry. Unknown pointers (literals and borrowed values) are ignored.
// Node layout: payload, references, next. Ownership adoption is explicit and idempotent.
_bit_str_find_raw:
    adrp x1, Lrt_str_low@PAGE
    ldr x1, [x1, Lrt_str_low@PAGEOFF]
    cmp x0, x1
    b.lo 2f
    adrp x1, Lrt_str_high@PAGE
    ldr x1, [x1, Lrt_str_high@PAGEOFF]
    cmp x0, x1
    b.hi 2f
    adrp x1, Lrt_str_registry@PAGE
    ldr x1, [x1, Lrt_str_registry@PAGEOFF]
    cbz x1, 2f
    lsr x2, x0, #4
    eor x2, x2, x0, lsr #20
    and x2, x2, #1048575
    ldr x1, [x1, x2, lsl #3]
1:  cbz x1, 2f
    ldr x3, [x1]
    cmp x3, x0
    b.eq 3f
    ldr x1, [x1, #16]
    b 1b
2:  mov x0, #0
    ret
3:  mov x0, x1
    ret

_bit_str_find:                      // x0 = указатель → запись реестра или 0 (под замком)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    mov x0, x19
    bl _bit_str_find_raw
    mov x19, x0
    bl _bit_unlock
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_retain:
    adrp x1, Lrt_str_low@PAGE
    ldr x1, [x1, Lrt_str_low@PAGEOFF]
    cmp x0, x1
    b.lo 3f
    adrp x1, Lrt_str_high@PAGE
    ldr x1, [x1, Lrt_str_high@PAGEOFF]
    cmp x0, x1
    b.hi 3f
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    mov x0, x19
    bl _bit_str_find_raw
    cbz x0, 1f
    ldr x1, [x0, #8]
    add x1, x1, #1
    str x1, [x0, #8]
1:  bl _bit_unlock
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
3:  ret

_bit_str_adopt:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    cbz x0, 2f
    bl _bit_lock
    mov x0, x19
    bl _bit_str_find_raw
    cbnz x0, 3f
    adrp x20, Lrt_str_registry@PAGE
    ldr x20, [x20, Lrt_str_registry@PAGEOFF]
    cbnz x20, 1f
    mov x0, #1048576
    mov x1, #8
    bl _calloc
    cbz x0, _bit_oom
    mov x20, x0
    adrp x1, Lrt_str_registry@PAGE
    str x0, [x1, Lrt_str_registry@PAGEOFF]
1:  lsr x21, x19, #4
    eor x21, x21, x19, lsr #20
    and x21, x21, #1048575
    mov x0, #24
    bl _bit_alloc
    str x19, [x0]
    mov x1, #1
    str x1, [x0, #8]
    ldr x1, [x20, x21, lsl #3]
    str x1, [x0, #16]
    str x0, [x20, x21, lsl #3]
    // Conservative bounds never shrink: pointers outside them cannot be owned strings.
    adrp x1, Lrt_str_low@PAGE
    ldr x2, [x1, Lrt_str_low@PAGEOFF]
    cmp x19, x2
    csel x2, x19, x2, lo
    str x2, [x1, Lrt_str_low@PAGEOFF]
    adrp x1, Lrt_str_high@PAGE
    ldr x2, [x1, Lrt_str_high@PAGEOFF]
    cmp x19, x2
    csel x2, x19, x2, hi
    str x2, [x1, Lrt_str_high@PAGEOFF]
3:  bl _bit_unlock
2:  mov x0, x19
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_release:
    adrp x1, Lrt_str_low@PAGE
    ldr x1, [x1, Lrt_str_low@PAGEOFF]
    cmp x0, x1
    b.lo 3f
    adrp x1, Lrt_str_high@PAGE
    ldr x1, [x1, Lrt_str_high@PAGEOFF]
    cmp x0, x1
    b.hi 3f
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    adrp x20, Lrt_str_registry@PAGE
    ldr x20, [x20, Lrt_str_registry@PAGEOFF]
    cbz x20, 2f
    lsr x1, x19, #4
    eor x1, x1, x19, lsr #20
    and x1, x1, #1048575
    add x20, x20, x1, lsl #3
1:  ldr x0, [x20]
    cbz x0, 2f
    ldr x1, [x0]
    cmp x1, x19
    b.eq 4f
    add x20, x0, #16
    b 1b
4:  ldr x1, [x0, #8]
    subs x1, x1, #1
    str x1, [x0, #8]
    b.ne 2f
    ldr x1, [x0, #16]
    str x1, [x20]
    bl _free
    mov x0, x19
    bl _free
2:  bl _bit_unlock
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
3:  ret

_bit_alloc:                         // x0 = байты → x0 = память
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _malloc
    cbz x0, _bit_oom
    ldp x29, x30, [sp], #16
    ret

_bit_print:                         // x0 = строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _puts
    ldp x29, x30, [sp], #16
    ret

_bit_num_str:                       // x0 = num → строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x0, #32
    bl _bit_alloc
    mov x20, x0
    sub sp, sp, #16
    str x19, [sp]
    mov x0, x20
    mov x1, #32
    adrp x2, Lrt_lld@PAGE
    add x2, x2, Lrt_lld@PAGEOFF
    bl _snprintf
    add sp, sp, #16
    mov x0, x20
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_dec_str:                       // x0 = биты dec → самая короткая точная запись
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x0, #48
    bl _bit_alloc
    mov x20, x0
    mov x21, #15
1:  sub sp, sp, #16
    str x21, [sp]
    str x19, [sp, #8]
    mov x0, x20
    mov x1, #44
    adrp x2, Lrt_gp@PAGE
    add x2, x2, Lrt_gp@PAGEOFF
    bl _snprintf
    add sp, sp, #16
    cmp x21, #17
    b.ge 2f
    mov x0, x20
    mov x1, #0
    bl _strtod
    fmov x2, d0
    cmp x2, x19
    b.eq 2f
    add x21, x21, #1
    b 1b
2:  mov x0, x20
    adrp x1, Lrt_decch@PAGE
    add x1, x1, Lrt_decch@PAGEOFF
    bl _strpbrk
    cbnz x0, 3f
    mov x0, x20
    adrp x1, Lrt_dot0@PAGE
    add x1, x1, Lrt_dot0@PAGEOFF
    bl _strcat
3:  mov x0, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_bool_str:                      // x0 = bool → строка
    cbz x0, 1f
    adrp x0, Lrt_true@PAGE
    add x0, x0, Lrt_true@PAGEOFF
    ret
1:
    adrp x0, Lrt_false@PAGE
    add x0, x0, Lrt_false@PAGEOFF
    ret

_bit_string_str:
    ret

_bit_to_str:                        // x0 = значение, x1 = вид (0 num, 1 dec, 2 string, 3 bool)
    cmp x1, #16
    b.hs Lto_str_enum
    cmp x1, #0
    b.eq _bit_num_str
    cmp x1, #1
    b.eq _bit_dec_str
    cmp x1, #3
    b.eq _bit_bool_str
    ret
Lto_str_enum:
    ldr x0, [x1, x0, lsl #3]
    ret

_bit_cat:                           // x0 = a, x1 = b → новая строка a+b
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    bl _strlen
    mov x21, x0
    mov x0, x20
    bl _strlen
    mov x22, x0
    add x0, x21, x22
    add x0, x0, #1
    bl _bit_alloc
    mov x23, x0
    mov x1, x19
    mov x2, x21
    bl _memcpy
    add x0, x23, x21
    mov x1, x20
    add x2, x22, #1
    bl _memcpy
    mov x0, x23
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_eq:                        // x0, x1 = строки → 1 если равны
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _strcmp
    cmp w0, #0
    cset x0, eq
    ldp x29, x30, [sp], #16
    ret

_bit_str_starts:                    // x0=строка, x1=начало → 1/0
1:  ldrb w2, [x1]
    cbz w2, 2f
    ldrb w3, [x0]
    cmp w2, w3
    b.ne 3f
    add x0, x0, #1
    add x1, x1, #1
    b 1b
2:  mov x0, #1
    ret
3:  mov x0, #0
    ret

_bit_str_ends:                      // x0=строка, x1=конец → 1/0
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x0, x1
    bl _strlen
    mov x21, x0
    mov x0, x19
    bl _strlen
    cmp x21, x0
    b.gt 3f
    add x4, x19, x0
    sub x4, x4, x21
    mov x5, x20
    mov x3, x21
1:  cbz x3, 2f
    ldrb w6, [x4]
    ldrb w7, [x5]
    cmp w6, w7
    b.ne 3f
    add x4, x4, #1
    add x5, x5, #1
    sub x3, x3, #1
    b 1b
2:  mov x0, #1
    b 4f
3:  mov x0, #0
4:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_trim:                      // x0=строка → новая строка без краёв-пробелов
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
1:  ldrb w1, [x19]
    cmp w1, #0x20
    b.eq 2f
    cmp w1, #0x09
    b.eq 2f
    cmp w1, #0x0A
    b.eq 2f
    cmp w1, #0x0D
    b.eq 2f
    b 3f
2:  add x19, x19, #1
    b 1b
3:  mov x0, x19
    bl _strlen
    mov x20, x0
4:  cbz x20, 6f
    sub x1, x20, #1
    ldrb w1, [x19, x1]
    cmp w1, #0x20
    b.eq 5f
    cmp w1, #0x09
    b.eq 5f
    cmp w1, #0x0A
    b.eq 5f
    cmp w1, #0x0D
    b.eq 5f
    b 6f
5:  sub x20, x20, #1
    b 4b
6:  add x0, x20, #1
    bl _bit_alloc
    mov x21, x0
    mov x0, x21
    mov x1, x19
    mov x2, x20
    bl _memcpy
    strb wzr, [x21, x20]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_substr:                        // x0=указатель, x1=длина → новая строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    add x0, x20, #1
    bl _bit_alloc
    mov x21, x0
    mov x0, x21
    mov x1, x19
    mov x2, x20
    bl _memcpy
    strb wzr, [x21, x20]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_index:                     // x0=строка, x1=подстрока → номер символа или -1
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, #0
    ldrb w2, [x20]
    cbz w2, 8f
1:  ldrb w2, [x19]
    cbz w2, 7f
    mov x3, x19
    mov x4, x20
2:  ldrb w2, [x4]
    cbz w2, 6f
    ldrb w5, [x3]
    cmp w2, w5
    b.ne 3f
    add x3, x3, #1
    add x4, x4, #1
    b 2b
3:  ldrb w2, [x19]
    and w5, w2, #0xC0
    cmp w5, #0x80
    b.eq 4f
    add x21, x21, #1
4:  add x19, x19, #1
    b 1b
6:  mov x0, x21
    b 9f
7:  mov x0, #-1
    b 9f
8:  mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_contains:                  // x0=строка, x1=подстрока → 1/0
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _bit_str_index
    cmn x0, #1
    b.ne 1f
    mov x0, #0
    ldp x29, x30, [sp], #16
    ret
1:  mov x0, #1
    ldp x29, x30, [sp], #16
    ret

_bit_str_upper:                     // x0=строка → новая строка в верхнем регистре
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _strlen
    mov x20, x0
    add x0, x20, #1
    bl _bit_alloc
    mov x21, x0
    mov x22, #0
1:  cmp x22, x20
    b.hs 3f
    ldrb w2, [x19, x22]
    cmp w2, #97
    b.lo 2f
    cmp w2, #122
    b.hi 2f
    sub w2, w2, #32
2:  strb w2, [x21, x22]
    add x22, x22, #1
    b 1b
3:  strb wzr, [x21, x20]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_lower:                     // x0=строка → новая строка в нижнем регистре
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _strlen
    mov x20, x0
    add x0, x20, #1
    bl _bit_alloc
    mov x21, x0
    mov x22, #0
1:  cmp x22, x20
    b.hs 3f
    ldrb w2, [x19, x22]
    cmp w2, #65
    b.lo 2f
    cmp w2, #90
    b.hi 2f
    add w2, w2, #32
2:  strb w2, [x21, x22]
    add x22, x22, #1
    b 1b
3:  strb wzr, [x21, x20]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_code:                      // x0=строка, x1=строка программы → код первого символа
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x1
    ldrb w2, [x0]
    cbz w2, 9f
    cmp w2, #0x80
    b.hs 1f
    mov x0, x2
    b 8f
1:  and w3, w2, #0xE0
    cmp w3, #0xC0
    b.ne 2f
    and w4, w2, #0x1F
    lsl w4, w4, #6
    ldrb w5, [x0, #1]
    and w5, w5, #0x3F
    orr w0, w4, w5
    b 8f
2:  and w3, w2, #0xF0
    cmp w3, #0xE0
    b.ne 3f
    and w4, w2, #0x0F
    lsl w4, w4, #12
    ldrb w5, [x0, #1]
    and w5, w5, #0x3F
    lsl w5, w5, #6
    orr w4, w4, w5
    ldrb w5, [x0, #2]
    and w5, w5, #0x3F
    orr w0, w4, w5
    b 8f
3:  and w4, w2, #0x07
    lsl w4, w4, #18
    ldrb w5, [x0, #1]
    and w5, w5, #0x3F
    lsl w5, w5, #12
    orr w4, w4, w5
    ldrb w5, [x0, #2]
    and w5, w5, #0x3F
    lsl w5, w5, #6
    orr w4, w4, w5
    ldrb w5, [x0, #3]
    and w5, w5, #0x3F
    orr w0, w4, w5
8:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_ecode_empty@PAGE
    add x0, x0, Lrt_ecode_empty@PAGEOFF
    mov x1, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_num_char:                      // x0=код, x1=строка программы → строка из одного символа
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    tbnz x19, #63, 9f
    movz w2, #0xFFFF
    movk w2, #0x0010, lsl #16
    cmp x19, x2
    b.gt 9f
    mov x0, #5
    bl _bit_alloc
    mov x21, x0
    cmp x19, #0x80
    b.lo 1f
    cmp x19, #0x800
    b.lo 2f
    cmp x19, #0x10000
    b.lo 3f
    lsr w2, w19, #18
    orr w2, w2, #0xF0
    strb w2, [x21]
    lsr w2, w19, #12
    and w2, w2, #0x3F
    orr w2, w2, #0x80
    strb w2, [x21, #1]
    lsr w2, w19, #6
    and w2, w2, #0x3F
    orr w2, w2, #0x80
    strb w2, [x21, #2]
    and w2, w19, #0x3F
    orr w2, w2, #0x80
    strb w2, [x21, #3]
    strb wzr, [x21, #4]
    b 8f
1:  strb w19, [x21]
    strb wzr, [x21, #1]
    b 8f
2:  lsr w2, w19, #6
    orr w2, w2, #0xC0
    strb w2, [x21]
    and w2, w19, #0x3F
    orr w2, w2, #0x80
    strb w2, [x21, #1]
    strb wzr, [x21, #2]
    b 8f
3:  lsr w2, w19, #12
    orr w2, w2, #0xE0
    strb w2, [x21]
    lsr w2, w19, #6
    and w2, w2, #0x3F
    orr w2, w2, #0x80
    strb w2, [x21, #1]
    and w2, w19, #0x3F
    orr w2, w2, #0x80
    strb w2, [x21, #2]
    strb wzr, [x21, #3]
8:  mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_echar_range@PAGE
    add x0, x0, Lrt_echar_range@PAGEOFF
    mov x1, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_str_pad:                       // x0=строка, x1=ширина, x2=заполнитель, x3=строка
    mov x4, #1
    b _bit_str_pad_do

_bit_str_pad_left:                  // x0=строка, x1=ширина, x2=заполнитель, x3=строка
    mov x4, #0
    b _bit_str_pad_do

_bit_str_pad_do:                    // x0=строка, x1=ширина в символах, x2=заполнитель, x3=строка, x4=направление
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    sub sp, sp, #96
    mov x19, x0
    mov x20, x1
    mov x21, x3
    mov x22, x4
    mov x23, x2
    tbnz x20, #63, 99f
    movz w1, #0x4240
    movk w1, #0x000F, lsl #16
    cmp x20, x1
    b.gt 99f
    mov x0, x19
    bl _strlen
    str x0, [sp, #32]
    mov x2, #0
    mov x3, #0
1:  cmp x3, x0
    b.hs 2f
    ldrb w4, [x19, x3]
    and w5, w4, #0xC0
    cmp w5, #0x80
    b.eq 11f
    add x2, x2, #1
11: add x3, x3, #1
    b 1b
2:  str x2, [sp, #40]
    mov w4, #32
    strb w4, [sp]
    mov x5, #1
    str x5, [sp, #48]
    cbz x23, 5f
    ldrb w4, [x23]
    cbz w4, 5f
    strb w4, [sp]
    cmp w4, #0xC0
    b.lo 52f
    and w6, w4, #0xF0
    cmp w6, #0xE0
    b.eq 53f
    cmp w6, #0xF0
    b.eq 54f
    mov x5, #2
    b 52f
53: mov x5, #3
    b 52f
54: mov x5, #4
52: str x5, [sp, #48]
    cmp x5, #1
    b.ls 5f
    mov x6, #1
55: ldrb w7, [x23, x6]
    strb w7, [sp, x6]
    add x6, x6, #1
    cmp x6, x5
    b.lo 55b
5:  ldr x2, [sp, #40]
    cmp x20, x2
    b.hi 6f
    mov x0, x19
    ldr x1, [sp, #32]
    bl _bit_substr
    b 8f
6:  sub x2, x20, x2
    str x2, [sp, #56]
    ldr x3, [sp, #48]
    mul x4, x2, x3
    ldr x5, [sp, #32]
    add x4, x4, x5
    str x4, [sp, #64]
    add x0, x4, #1
    bl _bit_alloc
    mov x23, x0
    cbz x22, 20f
    mov x0, x23
    mov x1, x19
    ldr x2, [sp, #32]
    bl _memcpy
    ldr x9, [sp, #56]
    ldr x10, [sp, #48]
    ldr x8, [sp, #32]
    mov x11, #0
10: cmp x11, x9
    b.hs 30f
    mov x12, #0
12: cmp x12, x10
    b.hs 13f
    ldrb w13, [sp, x12]
    strb w13, [x23, x8]
    add x8, x8, #1
    add x12, x12, #1
    b 12b
13: add x11, x11, #1
    b 10b
20: ldr x9, [sp, #56]
    ldr x10, [sp, #48]
    mov x8, #0
    mov x11, #0
21: cmp x11, x9
    b.hs 22f
    mov x12, #0
23: cmp x12, x10
    b.hs 24f
    ldrb w13, [sp, x12]
    strb w13, [x23, x8]
    add x8, x8, #1
    add x12, x12, #1
    b 23b
24: add x11, x11, #1
    b 21b
22: add x0, x23, x8
    mov x1, x19
    ldr x2, [sp, #32]
    bl _memcpy
30: ldr x4, [sp, #64]
    strb wzr, [x23, x4]
    mov x0, x23
8:  add sp, sp, #96
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
99: adrp x0, Lrt_epad_width@PAGE
    add x0, x0, Lrt_epad_width@PAGEOFF
    mov x1, x21
    add sp, sp, #96
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_str_repeat:                    // x0=строка, x1=раз, x2=строка → строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x22, x2
    tbnz x20, #63, 9f
    movz w21, #0xE100
    movk w21, #0x05F5, lsl #16
    cmp x20, x21
    b.gt 9f
    bl _strlen
    mov x24, x0
    cbz x20, 5f
    mul x25, x24, x20
    cmp x25, x21
    b.gt 9f
    add x0, x25, #1
    bl _bit_alloc
    mov x26, x0
    mov x23, #0
1:  cmp x23, x20
    b.hs 3f
    mov x0, x26
    mul x2, x23, x24
    add x0, x0, x2
    mov x1, x19
    mov x2, x24
    bl _memcpy
    add x23, x23, #1
    b 1b
3:  strb wzr, [x26, x25]
    mov x0, x26
    b 8f
5:  mov x0, #1
    bl _bit_alloc
    strb wzr, [x0]
8:  ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_epad_count@PAGE
    add x0, x0, Lrt_epad_count@PAGEOFF
    mov x1, x22
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_num_hex:                       // x0=число, x1=ширина, x2=строка → строка в hex
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    tbnz x20, #63, 9f
    cmp x20, #64
    b.gt 9f
    adrp x22, Lrt_hex@PAGE
    add x22, x22, Lrt_hex@PAGEOFF
    mov x3, x19
    mov x4, #1
1:  lsr x5, x3, #4
    cbz x5, 2f
    mov x3, x5
    add x4, x4, #1
    b 1b
2:  cmp x4, x20
    b.hs 3f
    mov x4, x20
3:  add x0, x4, #1
    mov x23, x4
    bl _bit_alloc
    mov x24, x0
    mov x3, x19
    mov x5, x23
4:  cbz x5, 6f
    sub x5, x5, #1
    and x6, x3, #0x0F
    ldrb w6, [x22, x6]
    strb w6, [x24, x5]
    lsr x3, x3, #4
    b 4b
6:  strb wzr, [x24, x23]
    mov x0, x24
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_ehex_width@PAGE
    add x0, x0, Lrt_ehex_width@PAGEOFF
    mov x1, x21
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_dec_fixed:                     // x0=биты dec, x1=знаков после точки, x2=строка → строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    tbnz x20, #63, 9f
    cmp x20, #17
    b.gt 9f
    mov x0, #512
    bl _bit_alloc
    mov x22, x0
    sub sp, sp, #16
    str x20, [sp]
    str x19, [sp, #8]
    mov x0, x22
    mov x1, #512
    adrp x2, Lrt_fp@PAGE
    add x2, x2, Lrt_fp@PAGEOFF
    bl _snprintf
    add sp, sp, #16
    mov x0, x22
    bl _strlen
    mov x1, x0
    mov x0, x22
    bl _bit_substr
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_efixed_places@PAGE
    add x0, x0, Lrt_efixed_places@PAGEOFF
    mov x1, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_str_split:                     // x0=строка, x1=разделитель → mas строк
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x0, x1
    bl _strlen
    mov x21, x0
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x22, x0
    cbnz x21, 10f
    mov x0, x19
    bl _strlen
    mov x1, x0
    mov x0, x19
    bl _bit_substr
    mov x1, x0
    mov x0, x22
    mov x2, #0
    bl _bit_mas_add
    b 9f
10: mov x23, x19
11: ldrb w0, [x23]
    cbz w0, 15f
    mov x2, #0
12: cmp x2, x21
    b.ge 16f
    ldrb w0, [x23, x2]
    ldrb w1, [x20, x2]
    cmp w0, w1
    b.ne 17f
    add x2, x2, #1
    b 12b
17: add x23, x23, #1
    b 11b
16: mov x0, x19
    sub x1, x23, x19
    bl _bit_substr
    mov x1, x0
    mov x0, x22
    mov x2, #0
    bl _bit_mas_add
    add x19, x23, x21
    b 10b
15: mov x0, x19
    sub x1, x23, x19
    bl _bit_substr
    mov x1, x0
    mov x0, x22
    mov x2, #0
    bl _bit_mas_add
9:  mov x0, x22
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_replace:                   // x0=строка, x1=что, x2=на что → новая строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, x20
    bl _strlen
    mov x22, x0
    cbnz x22, 1f
    mov x0, x19
    bl _strlen
    mov x1, x0
    mov x0, x19
    bl _bit_substr
    b 9f
1:  mov x0, x21
    bl _strlen
    mov x23, x0
    mov x0, x19
    bl _strlen
    mov x24, x0
    mov x9, x19
    mov x10, #0
2:  ldrb w0, [x9]
    cbz w0, 5f
    mov x11, #0
3:  cmp x11, x22
    b.ge 4f
    ldrb w0, [x9, x11]
    ldrb w1, [x20, x11]
    cmp w0, w1
    b.ne 6f
    add x11, x11, #1
    b 3b
4:  add x10, x10, #1
    add x9, x9, x22
    b 2b
6:  add x9, x9, #1
    b 2b
5:  sub x0, x23, x22
    mul x0, x0, x10
    add x0, x0, x24
    add x0, x0, #1
    bl _bit_alloc
    mov x12, x0
    mov x13, x0
    mov x9, x19
7:  ldrb w0, [x9]
    cbz w0, 11f
    mov x11, #0
8:  cmp x11, x22
    b.ge 10f
    ldrb w0, [x9, x11]
    ldrb w1, [x20, x11]
    cmp w0, w1
    b.ne 12f
    add x11, x11, #1
    b 8b
10: mov x11, #0
13: cmp x11, x23
    b.ge 14f
    ldrb w0, [x21, x11]
    strb w0, [x13]
    add x13, x13, #1
    add x11, x11, #1
    b 13b
14: add x9, x9, x22
    b 7b
12: ldrb w0, [x9]
    strb w0, [x13]
    add x13, x13, #1
    add x9, x9, #1
    b 7b
11: strb wzr, [x13]
    mov x0, x12
9:  ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_sz:                        // x0 = строка → сколько символов (UTF-8)
    mov x1, #0
1:  ldrb w2, [x0], #1
    cbz w2, 2f
    and w3, w2, #0xC0
    cmp w3, #0x80
    cinc x1, x1, ne
    b 1b
2:  mov x0, x1
    ret

// массив: [0] данные, [8] длина, [16] ёмкость, [24] лимит (-1 = нет)
// Array ownership registry; protected by the runtime lock. Nodes contain
// object pointer, element kind, reference count, and next node.
_bit_mas_register:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x0, #32
    bl _bit_alloc
    mov x21, x0
    bl _bit_lock
    adrp x22, Lrt_mas_registry@PAGE
    add x22, x22, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    ldr x3, [x22, x2, lsl #3]
1:  cbz x3, 2f
    ldr x4, [x3]
    cmp x4, x19
    b.eq 3f
    ldr x3, [x3, #24]
    b 1b
2:  stp x19, x20, [x21, #0]
    mov x1, #1
    str x1, [x21, #16]
    ldr x1, [x22, x2, lsl #3]
    str x1, [x21, #24]
    str x21, [x22, x2, lsl #3]
    bl _bit_unlock
    b 4f
3:  bl _bit_unlock
    mov x0, x21
    bl _free
4:  mov x0, x19
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Unregistered arrays are borrowed and remain unmanaged during migration.
_bit_mas_retain:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    ldr x1, [x1, x2, lsl #3]
1:  cbz x1, 2f
    ldr x2, [x1]
    cmp x2, x19
    b.eq 3f
    ldr x1, [x1, #24]
    b 1b
3:  ldr x2, [x1, #16]
    add x2, x2, #1
    str x2, [x1, #16]
2:  bl _bit_unlock
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Detach the last owner while locked; destroy elements after unlocking.
_bit_mas_release:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    add x20, x1, x2, lsl #3
1:  ldr x21, [x20]
    cbz x21, 2f
    ldr x1, [x21]
    cmp x1, x19
    b.eq 3f
    add x20, x21, #24
    b 1b
3:  ldr x1, [x21, #16]
    subs x1, x1, #1
    str x1, [x21, #16]
    b.ne 2f
    ldr x1, [x21, #24]
    str x1, [x20]
    ldr x22, [x21, #8]
    bl _bit_unlock
    mov x0, x21
    bl _free
    cmp x22, #6
    b.eq Lmas_release_channel
    cmp x22, #16
    b.hs Lmas_release_record
    cmp x22, #2
    b.lo Lmas_release_array
    cmp x22, #4
    b.hi Lmas_release_array
    mov x20, #0
Lmas_release_map_loop:
    ldr x1, [x19, #8]
    cmp x20, x1
    b.hs Lmas_release_map_done
    ldr x1, [x19]
    ldr x1, [x1, x20, lsl #3]
    mov x0, x22
    bl _bit_map_entry_release
    add x20, x20, #1
    b Lmas_release_map_loop
Lmas_release_map_done:
    mov x0, x19
    bl _bit_map_index_drop
    b 5f
Lmas_release_channel:
    mov x0, x19
    bl _bit_chan_destroy
    b 6f
Lmas_release_record:
    ldr x21, [x22]
    mov x20, #0
Lmas_release_record_loop:
    cmp x20, x21
    b.hs Lmas_release_record_done
    add x1, x22, #8
    ldr x1, [x1, x20, lsl #3]
    ldr x0, [x19, x20, lsl #3]
    bl _bit_value_release
    add x20, x20, #1
    b Lmas_release_record_loop
Lmas_release_record_done:
    mov x0, x19
    bl _free
    b 6f
Lmas_release_array:
    cmp x22, #5
    b.eq Lmas_release_ref_array
    cmp x22, #1
    b.ne 5f
    mov x20, #0
4:  ldr x1, [x19, #8]
    cmp x20, x1
    b.hs 5f
    ldr x1, [x19]
    ldr x0, [x1, x20, lsl #3]
    bl _bit_str_release
    add x20, x20, #1
    b 4b
Lmas_release_ref_array:
    mov x20, #0
Lmas_release_ref_loop:
    ldr x1, [x19, #8]
    cmp x20, x1
    b.hs 5f
    ldr x1, [x19]
    ldr x0, [x1, x20, lsl #3]
    bl _bit_mas_release
    add x20, x20, #1
    b Lmas_release_ref_loop
5:  ldr x0, [x19]
    bl _free
    mov x0, x19
    bl _free
    b 6f
2:  bl _bit_unlock
6:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_kind:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, #0
    bl _bit_lock
    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    ldr x1, [x1, x2, lsl #3]
1:  cbz x1, 2f
    ldr x2, [x1]
    cmp x2, x19
    b.eq 3f
    ldr x1, [x1, #24]
    b 1b
3:  ldr x20, [x1, #8]
2:  bl _bit_unlock
    mov x0, x20
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_has_strings:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, #0
    bl _bit_lock
    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    ldr x1, [x1, x2, lsl #3]
1:  cbz x1, 2f
    ldr x2, [x1]
    cmp x2, x19
    b.eq 3f
    ldr x1, [x1, #24]
    b 1b
3:  ldr x20, [x1, #8]
2:  bl _bit_unlock
    cmp x20, #1
    cset x0, eq
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_add_str:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    bl _bit_mas_set_strings
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl _bit_mas_add
    mov x0, x20
    bl _bit_str_retain
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_insert_str:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x2
    bl _bit_mas_insert
    mov x0, x19
    bl _bit_str_retain
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_set_str:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, x21
    bl _bit_str_retain
    ldr x0, [x19]
    ldr x22, [x0, x20, lsl #3]
    str x21, [x0, x20, lsl #3]
    mov x0, x19
    bl _bit_mas_has_strings
    cbz x0, 1f
    mov x0, x22
    bl _bit_str_release
1:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_remove_str:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    ldr x2, [x19]
    ldr x21, [x2, x20, lsl #3]
    bl _bit_mas_remove
    mov x0, x19
    bl _bit_mas_has_strings
    cbz x0, 1f
    mov x0, x21
    bl _bit_str_release
1:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_pop_str:
    ldr x1, [x0, #8]
    cbz x1, 1f
    sub x1, x1, #1
    b _bit_mas_remove_str
1:  ret

// Register a fresh array of copied string pointers and retain every element.
_bit_mas_register_string_copy:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x1, #1
    bl _bit_mas_register
    mov x20, #0
1:  ldr x1, [x19, #8]
    cmp x20, x1
    b.hs 2f
    ldr x1, [x19]
    ldr x0, [x1, x20, lsl #3]
    bl _bit_str_retain
    add x20, x20, #1
    b 1b
2:  mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_set_strings:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    ldr x1, [x1, x2, lsl #3]
1:  cbz x1, 2f
    ldr x2, [x1]
    cmp x2, x19
    b.eq 3f
    ldr x1, [x1, #24]
    b 1b
3:  mov x2, #1
    str x2, [x1, #8]
2:  bl _bit_unlock
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Every element must be a distinct owned allocation (for example split).
_bit_mas_register_adopt_strings:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, #0
1:  ldr x1, [x19, #8]
    cmp x20, x1
    b.hs 2f
    ldr x1, [x19]
    ldr x0, [x1, x20, lsl #3]
    bl _bit_str_adopt
    add x20, x20, #1
    b 1b
2:  mov x0, x19
    mov x1, #1
    bl _bit_mas_register
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Convert individually borrowed slices of one owned buffer into owned strings.
_bit_mas_register_backed_strings:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #32
    mov x19, x0
    mov x21, #0
    ldr x1, [x19, #8]
    cbz x1, 1f
    ldr x1, [x19]
    ldr x21, [x1]
    mov x0, x21
    bl _bit_str_adopt
    str x21, [sp]
    mov x0, sp
    bl _bit_own_str
1:  mov x0, x19
    mov x1, #1
    bl _bit_mas_register
    cbz x21, 2f
    mov x0, x21
    bl _bit_str_retain
2:  str x19, [sp, #16]
    add x0, sp, #16
    bl _bit_own_mas
    mov x20, #0
3:  ldr x1, [x19, #8]
    cmp x20, x1
    b.hs 4f
    ldr x1, [x19]
    ldr x0, [x1, x20, lsl #3]
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
    bl _bit_str_adopt
    ldr x1, [x19]
    str x0, [x1, x20, lsl #3]
    cbnz x20, 5f
    mov x0, x21
    bl _bit_str_release
5:  add x20, x20, #1
    b 3b
4:  mov x0, x19
    bl _bit_mas_retain
    bl _bit_drop_owned
    cbz x21, 6f
    bl _bit_drop_owned
6:  mov x0, x19
    add sp, sp, #32
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_has_refs:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, #0
    bl _bit_lock
    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    ldr x1, [x1, x2, lsl #3]
1:  cbz x1, 2f
    ldr x2, [x1]
    cmp x2, x19
    b.eq 3f
    ldr x1, [x1, #24]
    b 1b
3:  ldr x20, [x1, #8]
2:  bl _bit_unlock
    cmp x20, #5
    cset x0, eq
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret


_bit_mas_set_refs:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl _bit_lock
    adrp x1, Lrt_mas_registry@PAGE
    add x1, x1, Lrt_mas_registry@PAGEOFF
    lsr x2, x19, #4
    eor x2, x2, x19, lsr #20
    and x2, x2, #65535
    ldr x1, [x1, x2, lsl #3]
1:  cbz x1, 2f
    ldr x2, [x1]
    cmp x2, x19
    b.eq 3f
    ldr x1, [x1, #24]
    b 1b
3:  mov x2, #5
    str x2, [x1, #8]
2:  bl _bit_unlock
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Every element must be a distinct owned allocation (for example split).

_bit_mas_add_ref:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    bl _bit_mas_set_refs
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl _bit_mas_add
    mov x0, x20
    bl _bit_mas_retain
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret


_bit_mas_insert_ref:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x2
    bl _bit_mas_insert
    mov x0, x19
    bl _bit_mas_retain
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret


_bit_mas_set_ref:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, x21
    bl _bit_mas_retain
    ldr x0, [x19]
    ldr x22, [x0, x20, lsl #3]
    str x21, [x0, x20, lsl #3]
    mov x0, x19
    bl _bit_mas_has_refs
    cbz x0, 1f
    mov x0, x22
    bl _bit_mas_release
1:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret


_bit_mas_remove_ref:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    ldr x2, [x19]
    ldr x21, [x2, x20, lsl #3]
    bl _bit_mas_remove
    mov x0, x19
    bl _bit_mas_has_refs
    cbz x0, 1f
    mov x0, x21
    bl _bit_mas_release
1:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret


_bit_mas_pop_ref:
    ldr x1, [x0, #8]
    cbz x1, 1f
    sub x1, x1, #1
    b _bit_mas_remove_ref
1:  ret

// Register a fresh array of copied string pointers and retain every element.

_bit_mas_register_ref_copy:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x1, #5
    bl _bit_mas_register
    mov x20, #0
1:  ldr x1, [x19, #8]
    cmp x20, x1
    b.hs 2f
    ldr x1, [x19]
    ldr x0, [x1, x20, lsl #3]
    bl _bit_mas_retain
    add x20, x20, #1
    b 1b
2:  mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_new:                       // x0 = лимит, x1 = сколько элементов
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x0, #32
    bl _bit_alloc
    mov x21, x0
    mov x22, #4
    cmp x20, x22
    csel x22, x20, x22, gt
    lsl x0, x22, #3
    bl _bit_alloc
    str x0, [x21]
    str x20, [x21, #8]
    str x22, [x21, #16]
    str x19, [x21, #24]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_add:                       // x0 = массив, x1 = значение, x2 = строка программы
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    ldr x3, [x19, #24]
    ldr x4, [x19, #8]
    tbnz x3, #63, 1f
    cmp x4, x3
    b.lt 1f
    adrp x0, Lrt_full@PAGE
    add x0, x0, Lrt_full@PAGEOFF
    mov x1, x21
    bl _bit_die
1:  ldr x5, [x19, #16]
    cmp x4, x5
    b.lt 2f
    lsl x5, x5, #1
    str x5, [x19, #16]
    ldr x0, [x19]
    lsl x1, x5, #3
    bl _realloc
    cbz x0, _bit_oom
    str x0, [x19]
2:  ldr x0, [x19]
    ldr x4, [x19, #8]
    str x20, [x0, x4, lsl #3]
    add x4, x4, #1
    str x4, [x19, #8]
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_insert:                    // x0=массив, x1=i, x2=значение, x3=строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    ldr x3, [x19, #24]
    ldr x4, [x19, #8]
    tbnz x3, #63, 1f
    cmp x4, x3
    b.lt 1f
    adrp x0, Lrt_full@PAGE
    add x0, x0, Lrt_full@PAGEOFF
    mov x1, x22
    bl _bit_die
1:  ldr x5, [x19, #16]
    cmp x4, x5
    b.lt 2f
    lsl x5, x5, #1
    str x5, [x19, #16]
    ldr x0, [x19]
    lsl x1, x5, #3
    bl _realloc
    cbz x0, _bit_oom
    str x0, [x19]
2:  ldr x3, [x19]
    ldr x4, [x19, #8]
3:  cmp x4, x20
    b.le 4f
    sub x5, x4, #1
    ldr x6, [x3, x5, lsl #3]
    str x6, [x3, x4, lsl #3]
    mov x4, x5
    b 3b
4:  str x21, [x3, x20, lsl #3]
    ldr x4, [x19, #8]
    add x4, x4, #1
    str x4, [x19, #8]
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_remove:                    // x0=массив, x1=i
    ldr x2, [x0]
    mov x3, x1
    ldr x4, [x0, #8]
    sub x4, x4, #1
1:  cmp x3, x4
    b.ge 2f
    add x5, x3, #1
    ldr x6, [x2, x5, lsl #3]
    str x6, [x2, x3, lsl #3]
    mov x3, x5
    b 1b
2:  ldr x3, [x0, #8]
    sub x3, x3, #1
    str x3, [x0, #8]
    ret

_bit_ipow:                          // x0=основание, x1=степень → x0 (целая степень; отриц. → 0)
    mov x2, x0
    mov x0, #1
    tbnz x1, #63, 2f
    mov x3, x1
1:  cbz x3, 3f
    mul x0, x0, x2
    sub x3, x3, #1
    b 1b
2:  mov x0, #0
3:  ret

_bit_mas_str:                       // x0 = массив, x1 = вид элементов → "(1, 2, 3)"
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, #0
    adrp x22, Lrt_lpar@PAGE
    add x22, x22, Lrt_lpar@PAGEOFF
1:  ldr x2, [x19, #8]
    cmp x21, x2
    b.ge 3f
    cbz x21, 2f
    mov x0, x22
    adrp x1, Lrt_comma@PAGE
    add x1, x1, Lrt_comma@PAGEOFF
    bl _bit_cat
    mov x22, x0
2:  ldr x0, [x19]
    ldr x0, [x0, x21, lsl #3]
    mov x1, x20
    bl _bit_to_str
    mov x1, x0
    mov x0, x22
    bl _bit_cat
    mov x22, x0
    add x21, x21, #1
    b 1b
3:  mov x0, x22
    adrp x1, Lrt_rpar@PAGE
    add x1, x1, Lrt_rpar@PAGEOFF
    bl _bit_cat
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_readline:                      // x0 = строка программы → буфер: string забирает, num/dec/bool освобождают
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x0, #0
    bl _fflush
    str xzr, [sp]
    str xzr, [sp, #8]
    mov x0, sp
    add x1, sp, #8
    adrp x2, ___stdinp@GOTPAGE
    ldr x2, [x2, ___stdinp@GOTPAGEOFF]
    ldr x2, [x2]
    bl _getline
    cmp x0, #0
    b.lt 9f
    ldr x20, [sp]
    add x1, x20, x0
1:  cmp x1, x20
    b.eq 2f
    ldrb w2, [x1, #-1]
    cmp w2, #10
    b.eq 3f
    cmp w2, #13
    b.ne 2f
3:  sub x1, x1, #1
    strb wzr, [x1]
    b 1b
2:  mov x0, x20
    add sp, sp, #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  ldr x0, [sp]
    bl _free
    adrp x0, Lrt_eof@PAGE
    add x0, x0, Lrt_eof@PAGEOFF
    mov x1, x19
    bl _bit_die

_bit_input_num:                     // x0 = есть границы, x1 = от, x2 = до, x3 = строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
1:  mov x0, x22
    bl _bit_readline
    mov x23, x0
    bl ___error
    str wzr, [x0]
    mov x0, x23
    mov x1, sp
    mov x2, #10
    bl _strtoll
    mov x24, x0
    ldr x1, [sp]
    cmp x1, x23
    b.eq 5f
2:  ldrb w2, [x1]
    cmp w2, #32
    b.ne 3f
    add x1, x1, #1
    b 2b
3:  cbnz w2, 5f
    bl ___error
    ldr w0, [x0]
    cbnz w0, 5f
    cbz x19, 4f
    cmp x24, x20
    b.lt 5f
    cmp x24, x21
    b.gt 5f
4:  mov x0, x23
    bl _free
    mov x0, x24
    add sp, sp, #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
5:  mov x0, x23
    bl _free
    cbz x19, 6f
    sub sp, sp, #16
    str x20, [sp]
    str x21, [sp, #8]
    adrp x0, Lrt_numr@PAGE
    add x0, x0, Lrt_numr@PAGEOFF
    bl _printf
    add sp, sp, #16
    b 1b
6:
    adrp x0, Lrt_num@PAGE
    add x0, x0, Lrt_num@PAGEOFF
    bl _printf
    b 1b

_bit_input_dec:                     // x0 = есть границы, x1 = от, x2 = до (биты dec), x3 = строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
1:  mov x0, x22
    bl _bit_readline
    mov x23, x0
    mov x1, sp
    bl _bit_try_dec
    cbz x0, 5f
    ldr x24, [sp]
    cbz x19, 4f
    fmov d0, x24
    fmov d1, x20
    fcmp d0, d1
    b.mi 5f
    fmov d1, x21
    fcmp d0, d1
    b.gt 5f
4:  mov x0, x23
    bl _free
    mov x0, x24
    add sp, sp, #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
5:  mov x0, x23
    bl _free
    cbz x19, 6f
    sub sp, sp, #16
    str x20, [sp]
    str x21, [sp, #8]
    adrp x0, Lrt_decr@PAGE
    add x0, x0, Lrt_decr@PAGEOFF
    bl _printf
    add sp, sp, #16
    b 1b
6:
    adrp x0, Lrt_dec@PAGE
    add x0, x0, Lrt_dec@PAGEOFF
    bl _printf
    b 1b

_bit_input_str:                     // x0 = строка программы
    b _bit_readline

_bit_input_bool:                    // x0 = строка программы
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
1:  mov x0, x19
    bl _bit_readline
    mov x20, x0
    adrp x1, Lrt_true@PAGE
    add x1, x1, Lrt_true@PAGEOFF
    bl _strcmp
    cbz w0, 2f
    mov x0, x20
    adrp x1, Lrt_da@PAGE
    add x1, x1, Lrt_da@PAGEOFF
    bl _strcmp
    cbz w0, 2f
    mov x0, x20
    adrp x1, Lrt_1@PAGE
    add x1, x1, Lrt_1@PAGEOFF
    bl _strcmp
    cbz w0, 2f
    mov x0, x20
    adrp x1, Lrt_false@PAGE
    add x1, x1, Lrt_false@PAGEOFF
    bl _strcmp
    cbz w0, 3f
    mov x0, x20
    adrp x1, Lrt_net@PAGE
    add x1, x1, Lrt_net@PAGEOFF
    bl _strcmp
    cbz w0, 3f
    mov x0, x20
    adrp x1, Lrt_0@PAGE
    add x1, x1, Lrt_0@PAGEOFF
    bl _strcmp
    cbz w0, 3f
    mov x0, x20
    bl _free
    adrp x0, Lrt_boolm@PAGE
    add x0, x0, Lrt_boolm@PAGEOFF
    bl _printf
    b 1b
2:  mov x19, #1
    b 4f
3:  mov x19, #0
4:  mov x0, x20
    bl _free
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_errpath:                       // x0 = текст, x1 = путь, x2 = строка программы
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    str x2, [sp, #-16]!
    bl _bit_cat
    ldr x1, [sp], #16
    bl _bit_die

_bit_file_read:                     // x0 = путь, x1 = строка -> весь текст (до конца, размер не нужен)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    adrp x1, Lrt_rb@PAGE
    add x1, x1, Lrt_rb@PAGEOFF
    bl _fopen
    cbz x0, 9f
    mov x21, x0
    mov x23, #4096
    mov x0, x23
    bl _bit_alloc
    mov x22, x0
    mov x24, #0
1:  sub x0, x23, x24
    cbnz x0, 2f
    lsl x23, x23, #1
    mov x0, x22
    mov x1, x23
    bl _realloc
    cbz x0, _bit_oom
    mov x22, x0
2:  add x0, x22, x24
    mov x1, #1
    sub x2, x23, x24
    mov x3, x21
    bl _fread
    add x24, x24, x0
    cbnz x0, 1b
    mov x0, x21
    bl _ferror
    cbnz w0, 8f
    cmp x24, x23
    b.ne 3f
    mov x0, x22
    add x1, x23, #1
    bl _realloc
    cbz x0, _bit_oom
    mov x22, x0
3:  strb wzr, [x22, x24]
    mov x0, x21
    bl _fclose
    cbnz w0, 7f
    mov x0, x22
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  mov x0, x21
    bl _fclose
7:  mov x0, x22
    bl _free
    adrp x0, Lrt_eread@PAGE
    add x0, x0, Lrt_eread@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath
9:  adrp x0, Lrt_eopen@PAGE
    add x0, x0, Lrt_eopen@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_file_size:                     // x0 = путь, x1 = строка → байты
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    adrp x1, Lrt_rb@PAGE
    add x1, x1, Lrt_rb@PAGEOFF
    bl _fopen
    cbz x0, 9f
    mov x21, x0
    mov x1, #0
    mov x2, #2
    bl _fseek
    cbnz w0, 8f
    mov x0, x21
    bl _ftell
    tbnz x0, #63, 8f
    mov x22, x0
    mov x0, x21
    bl _fclose
    cbnz w0, 7f
    mov x0, x22
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  mov x0, x21
    bl _fclose
7:  adrp x0, Lrt_eread@PAGE
    add x0, x0, Lrt_eread@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath
9:
    adrp x0, Lrt_eopen@PAGE
    add x0, x0, Lrt_eopen@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_file_write:                    // x0 = путь, x1 = текст, x2 = строка, x3 = режим ("w"/"a")
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x1, x3
    bl _fopen
    cbz x0, 9f
    mov x22, x0
    mov x0, x20
    mov x1, x22
    bl _fputs
    cmn w0, #1
    b.eq 8f
    mov x0, x22
    bl _fclose
    cbnz w0, 9f
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  mov x0, x22
    bl _fclose
9:  adrp x0, Lrt_ewrite@PAGE
    add x0, x0, Lrt_ewrite@PAGEOFF
    mov x1, x19
    mov x2, x21
    bl _bit_errpath

_bit_file_lines:                    // x0 = путь, x1 = строка → mas из строк
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x20, x1
    bl _bit_file_read
    mov x19, x0
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x21, x0
    mov x22, x19
1:  ldrb w2, [x19]
    cbz w2, 3f
    cmp w2, #10
    b.ne 2f
    strb wzr, [x19]
    mov x0, x21
    mov x1, x22
    mov x2, x20
    bl _bit_mas_add
    add x19, x19, #1
    mov x22, x19
    b 1b
2:  add x19, x19, #1
    b 1b
3:  cmp x19, x22
    b.eq 4f
    mov x0, x21
    mov x1, x22
    mov x2, x20
    bl _bit_mas_add
4:  ldr x0, [x21, #8]
    cbnz x0, 5f
    mov x0, x22
    bl _free
5:  mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_kind:                          // x0 = путь → 0 нет, 1 файл, 2 папка, 3 другое
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #160
    mov x1, sp
    bl _stat
    cbnz w0, 1f
    ldrh w1, [sp, #4]
    and w1, w1, #0xF000
    mov x0, #3
    cmp w1, #0x8000
    b.ne 2f
    mov x0, #1
    b 3f
2:  cmp w1, #0x4000
    b.ne 3f
    mov x0, #2
    b 3f
1:  mov x0, #0
3:  add sp, sp, #160
    ldp x29, x30, [sp], #16
    ret

_bit_dir_exists:                    // x0 = путь → 1 если это папка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _bit_kind
    cmp x0, #2
    cset x0, eq
    ldp x29, x30, [sp], #16
    ret

_bit_file_exists:                   // x0 = путь → 1 если это файл
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _bit_kind
    cmp x0, #1
    cset x0, eq
    ldp x29, x30, [sp], #16
    ret

_bit_file_remove:                   // x0 = путь, x1 = строка: удаляет только файл
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    bl _bit_kind
    cmp x0, #1
    b.ne 8f
    mov x0, x19
    bl _unlink
    cbnz w0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:
    adrp x0, Lrt_enotfile@PAGE
    add x0, x0, Lrt_enotfile@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath
9:
    adrp x0, Lrt_erm@PAGE
    add x0, x0, Lrt_erm@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_dir_remove:                    // x0 = путь, x1 = строка: удаляет только пустую папку
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    bl _bit_kind
    cmp x0, #2
    b.ne 8f
    mov x0, x19
    bl _rmdir
    cbnz w0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:
    adrp x0, Lrt_enotdir@PAGE
    add x0, x0, Lrt_enotdir@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath
9:
    adrp x0, Lrt_erm@PAGE
    add x0, x0, Lrt_erm@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_move:                          // x0 = from, x1 = to, x2 = source line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    bl _rename
    cbz w0, 1f
    bl ___error
    ldr w0, [x0]
    cmp w0, #18                      // EXDEV
    b.ne 9f
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl _bit_copy
    mov x0, x19
    bl _unlink
    cbnz w0, 9f
1:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_emv@PAGE
    add x0, x0, Lrt_emv@PAGEOFF
    mov x1, x19
    mov x2, x21
    bl _bit_errpath

_bit_copy_temp:                     // x0 = destination path; returns a sibling template
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov w1, #47
    bl _strrchr
    cbz x0, 1f
    sub x1, x0, x19
    add x1, x1, #1
    b 2f
1:  mov x1, #0
2:  mov x0, x19
    bl _bit_substr
    mov x19, x0
    adrp x1, Lrt_copy_suffix@PAGE
    add x1, x1, Lrt_copy_suffix@PAGEOFF
    bl _bit_cat
    mov x20, x0
    mov x0, x19
    bl _free
    mov x0, x20
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_copy:                          // Copy through a temporary sibling; replace only on success.
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x23, #0
    mov x24, #0
    mov x25, #0
    mov w26, #-1
    adrp x1, Lrt_rb@PAGE
    add x1, x1, Lrt_rb@PAGEOFF
    bl _fopen
    cbz x0, 9f
    mov x22, x0
    mov x0, x19
    mov x1, x20
    bl _strcmp
    cbnz w0, 1f
    mov x0, x22
    bl _fclose
    b 4f
1:  mov x0, #65536
    bl _bit_alloc
    mov x25, x0
    mov x0, x20
    bl _bit_copy_temp
    mov x24, x0
    bl _mkstemp
    tbnz w0, #31, 6f
    mov w26, w0
    adrp x1, Lrt_wb@PAGE
    add x1, x1, Lrt_wb@PAGEOFF
    bl _fdopen
    cbz x0, 5f
    mov x23, x0
    mov w26, #-1
2:  mov x0, x25
    mov x1, #1
    mov x2, #65536
    mov x3, x22
    bl _fread
    cbz x0, 3f
    str x0, [sp, #-16]!
    mov x2, x0
    mov x0, x25
    mov x1, #1
    mov x3, x23
    bl _fwrite
    ldr x1, [sp], #16
    cmp x0, x1
    b.ne 5f
    b 2b
3:  mov x0, x22
    bl _ferror
    cbnz w0, 5f
    mov x0, x23
    mov x23, #0
    bl _fclose
    cbnz w0, 5f
    mov x0, x22
    mov x22, #0
    bl _fclose
    cbnz w0, 5f
    mov x0, x24
    mov x1, x20
    bl _rename
    cbnz w0, 5f
    mov x0, x24
    bl _free
    mov x0, x25
    bl _free
4:  ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
5:  cbz x23, 51f
    mov x0, x23
    bl _fclose
51: tbnz w26, #31, 52f
    mov w0, w26
    bl _close
52: mov x0, x24
    bl _unlink
6:  cbz x22, 7f
    mov x0, x22
    bl _fclose
7:  mov x0, x24
    bl _free
    mov x0, x25
    bl _free
    adrp x0, Lrt_ewrite@PAGE
    add x0, x0, Lrt_ewrite@PAGEOFF
    mov x1, x20
    b 8f
9:  adrp x0, Lrt_eopen@PAGE
    add x0, x0, Lrt_eopen@PAGEOFF
    mov x1, x19
8:  mov x2, x21
    bl _bit_errpath

_bit_dir_make:                      // x0 = путь, x1 = строка; создаёт и все папки на пути
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x20, x1
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
    mov x19, x0
    mov x21, x0
    ldrb w2, [x21]
    cbz w2, 3f
    add x21, x21, #1
1:  ldrb w2, [x21]
    cbz w2, 3f
    cmp w2, #47
    b.ne 2f
    strb wzr, [x21]
    mov x0, x19
    mov x1, #493
    bl _mkdir
    mov w2, #47
    strb w2, [x21]
2:  add x21, x21, #1
    b 1b
3:  mov x0, x19
    mov x1, #493
    bl _mkdir
    cbz w0, 4f
    mov x0, x19
    bl _bit_dir_exists
    cbz x0, 9f
4:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:
    adrp x0, Lrt_emk@PAGE
    add x0, x0, Lrt_emk@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_strptr_cmp:
    ldr x0, [x0]
    ldr x1, [x1]
    b _strcmp

_bit_dir_list:                      // x0 = путь, x1 = строка → mas имён по алфавиту
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    bl _opendir
    cbz x0, 9f
    mov x21, x0
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x22, x0
1:  mov x0, x21
    bl _readdir
    cbz x0, 3f
    add x1, x0, #21
    ldrb w2, [x1]
    cmp w2, #46
    b.ne 2f
    ldrb w2, [x1, #1]
    cbz w2, 1b
    cmp w2, #46
    b.ne 2f
    ldrb w2, [x1, #2]
    cbz w2, 1b
2:  mov x0, x1
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
    mov x1, x0
    mov x0, x22
    mov x2, x20
    bl _bit_mas_add
    b 1b
3:  mov x0, x21
    bl _closedir
    ldr x0, [x22]
    ldr x1, [x22, #8]
    mov x2, #8
    adr x3, _bit_strptr_cmp
    bl _qsort
    mov x0, x22
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:
    adrp x0, Lrt_edir@PAGE
    add x0, x0, Lrt_edir@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath




_bit_remove_is_home:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    adrp x0, Lrt_remove_home@PAGE
    add x0, x0, Lrt_remove_home@PAGEOFF
    bl _getenv
    cbz x0, 7f
    ldrb w1, [x0]
    cbz w1, 7f
    mov x1, #0
    bl _realpath
    cbz x0, 7f
    mov x20, x0
    mov x0, x19
    mov x1, #0
    bl _realpath
    mov x21, x0
    mov x19, #0
    cbz x0, 1f
    mov x2, #0
2:  ldrb w3, [x21, x2]
    cbz w3, 3f
    ldrb w4, [x20, x2]
    cmp w3, w4
    b.ne 1f
    add x2, x2, #1
    b 2b
3:  sub x3, x2, #1
    ldrb w3, [x21, x3]
    cmp w3, #47
    b.eq 4f
    ldrb w3, [x20, x2]
    cbz w3, 4f
    cmp w3, #47
    b.ne 1f
4:  mov x19, #1
1:  mov x0, x20
    bl _free
    mov x0, x21
    bl _free
    mov x0, x19
    b 8f
7:  mov x0, #0
8:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_remove_error:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x1
    mov x20, x2
    bl _bit_cat
    str x0, [sp, #-16]!
    mov x0, x19
    bl _free
    ldr x0, [sp], #16
    mov x1, x20
    bl _bit_die

_bit_remove_prefix:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x1
    adrp x1, Lrt_slash@PAGE
    add x1, x1, Lrt_slash@PAGEOFF
    bl _bit_cat
    mov x20, x0
    mov x1, x19
    bl _bit_cat
    mov x21, x0
    mov x0, x20
    bl _free
    mov x0, x19
    bl _free
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_dir_remove_all:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x20, x1
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
    mov x19, x0
    bl _strlen
    cbz x0, 8f
1:  cmp x0, #1
    b.ls 2f
    sub x1, x0, #1
    ldrb w2, [x19, x1]
    cmp w2, #47
    b.ne 2f
    mov x0, x1
    strb wzr, [x19, x1]
    b 1b
2:  ldrb w1, [x19]
    cmp w1, #47
    b.ne 3f
    ldrb w1, [x19, #1]
    cbz w1, 8f
3:  mov x0, x19
    mov x1, #47
    bl _strrchr
    cbnz x0, 4f
    sub x0, x19, #1
4:  add x0, x0, #1
    ldrb w1, [x0]
    cmp w1, #46
    b.ne 5f
    ldrb w1, [x0, #1]
    cbz w1, 8f
    cmp w1, #46
    b.ne 5f
    ldrb w1, [x0, #2]
    cbz w1, 8f
5:  mov x0, x19
    bl _bit_remove_is_home
    cbnz x0, 11f
    mov x0, #-2
    mov x1, x19
    mov x2, x20
    mov x3, #1
    bl _bit_remove_at
    mov x21, x0
    mov x0, x19
    bl _free
    cbnz x21, 9f
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  adrp x0, Lrt_ermroot@PAGE
    add x0, x0, Lrt_ermroot@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_remove_error
11: adrp x0, Lrt_ermhome@PAGE
    add x0, x0, Lrt_ermhome@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_remove_error
9:  adrp x0, Lrt_ermtree@PAGE
    add x0, x0, Lrt_ermtree@PAGEOFF
    mov x1, x21
    mov x2, x20
    bl _bit_remove_error

_bit_remove_at:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #160
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x24, x3
    mov x2, sp
    mov x3, #32
    bl _fstatat
    cbnz w0, 9f
    ldrh w1, [sp, #4]
    and w1, w1, #0xf000
    cmp w1, #0x4000
    b.eq 2f
    cbz x24, 1f
    cmp w1, #0xa000
    b.ne 9f
1:  mov x0, x19
    mov x1, x20
    mov x2, #0
    bl _unlinkat
    cbnz w0, 9f
    b 7f
2:  mov x0, x19
    mov x1, x20
    mov x2, #256
    movk x2, #16, lsl #16
    bl _openat
    tbnz w0, #31, 9f
    mov x23, x0
    bl _fdopendir
    cbz x0, 6f
    mov x22, x0
3:  bl ___error
    str wzr, [x0]
    mov x0, x22
    bl _readdir
    cbz x0, 5f
    add x1, x0, #21
    ldrb w2, [x1]
    cmp w2, #46
    b.ne 4f
    ldrb w2, [x1, #1]
    cbz w2, 3b
    cmp w2, #46
    b.ne 4f
    ldrb w2, [x1, #2]
    cbz w2, 3b
4:  mov x0, x23
    mov x2, x21
    mov x3, #0
    bl _bit_remove_at
    cbnz x0, 8f
    b 3b
5:  bl ___error
    ldr w1, [x0]
    cbnz w1, 11f
    mov x0, x22
    bl _closedir
    cbnz w0, 9f
    mov x0, x19
    mov x1, x20
    mov x2, #128
    bl _unlinkat
    cbnz w0, 9f
    b 7f
6:  mov x0, x23
    bl _close
    b 9f
7:  mov x0, #0
    b 10f
8:  mov x24, x0
    mov x0, x22
    bl _closedir
    mov x0, x20
    mov x1, x24
    bl _bit_remove_prefix
    b 10f
11: mov x0, x22
    bl _closedir
9:  mov x0, x20
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
10: add sp, sp, #160
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_path_mode:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #160
    mov x19, x0
    mov x20, x1
    mov x1, sp
    bl _stat
    cbnz w0, 9f
    ldrh w0, [sp, #4]
    add sp, sp, #160
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_epermread@PAGE
    add x0, x0, Lrt_epermread@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_mode_set:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x2
    bl _chmod
    cbnz w0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_epermwrite@PAGE
    add x0, x0, Lrt_epermwrite@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_permissions_parse:             // text, line -> permission bits
    mov x3, #0
    mov x4, #256
    mov x5, #0
    adrp x6, Lrt_permchars@PAGE
    add x6, x6, Lrt_permchars@PAGEOFF
1:  ldrb w7, [x0, x5]
    cmp w7, #45
    b.eq 2f
    ldrb w8, [x6, x5]
    cmp w7, w8
    b.ne 9f
    orr x3, x3, x4
2:  lsr x4, x4, #1
    add x5, x5, #1
    cmp x5, #9
    b.ne 1b
    ldrb w7, [x0, #9]
    cbnz w7, 9f
    mov x0, x3
    ret
9:  adrp x0, Lrt_epermissions@PAGE
    add x0, x0, Lrt_epermissions@PAGEOFF
    b _bit_die

_bit_permissions_text:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x0, #10
    bl _bit_alloc
    mov x2, #0
    mov x3, #256
    adrp x4, Lrt_permchars@PAGE
    add x4, x4, Lrt_permchars@PAGEOFF
1:  mov w5, #45
    tst x19, x3
    b.eq 2f
    ldrb w5, [x4, x2]
2:  strb w5, [x0, x2]
    lsr x3, x3, #1
    add x2, x2, #1
    cmp x2, #9
    b.ne 1b
    strb wzr, [x0, #9]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_permissions_get:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _bit_path_mode
    bl _bit_permissions_text
    ldp x29, x30, [sp], #16
    ret

_bit_permissions_set:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x2
    mov x0, x1
    mov x1, x2
    bl _bit_permissions_parse
    mov x1, x0
    mov x0, x19
    mov x2, x20
    bl _bit_mode_set
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_read_only_get:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _bit_path_mode
    mov x1, #146
    tst x0, x1
    cset x0, eq
    ldp x29, x30, [sp], #16
    ret

_bit_read_only_set:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x1, x2
    bl _bit_path_mode
    and x1, x0, #4095
    mov x2, #146
    cbz x20, 1f
    bic x1, x1, x2
    b 2f
1:  orr x1, x1, x2
2:  mov x0, x19
    mov x2, x21
    bl _bit_mode_set
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_lkind:                         // x0 = путь → как _bit_kind, но ссылка — 3 (не заходим по ней)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #160
    mov x1, sp
    bl _lstat
    cbnz w0, 1f
    ldrh w1, [sp, #4]
    and w1, w1, #0xF000
    mov x0, #3
    cmp w1, #0x8000
    b.ne 2f
    mov x0, #1
    b 3f
2:  cmp w1, #0x4000
    b.ne 3f
    mov x0, #2
    b 3f
1:  mov x0, #0
3:  add sp, sp, #160
    ldp x29, x30, [sp], #16
    ret

_bit_file_mtime:                    // x0 = путь, x1 = строка → время изменения (секунды с 1970)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #160
    mov x19, x0
    mov x20, x1
    mov x1, sp
    bl _stat
    cbnz w0, 9f
    ldr x0, [sp, #48]
    add sp, sp, #160
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:
    adrp x0, Lrt_eread@PAGE
    add x0, x0, Lrt_eread@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_dir_walk:                      // path, line -> owned array of file paths
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x1, #1
    bl _bit_mas_register
    mov x21, x0
    str x21, [sp]
    mov x0, sp
    bl _bit_own_mas
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl _bit_walk_into
    mov x0, x21
    bl _bit_mas_retain
    bl _bit_drop_owned
    mov x0, x21
    add sp, sp, #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_walk_into:                     // path, result array, line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    sub sp, sp, #32
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x1, x21
    bl _bit_dir_list
    bl _bit_mas_register_adopt_strings
    mov x22, x0
    str x22, [sp]
    mov x0, sp
    bl _bit_own_mas
    mov x23, #0
1:  ldr x9, [x22, #8]
    cmp x23, x9
    b.ge 5f
    mov x0, x19
    adrp x1, Lrt_slash@PAGE
    add x1, x1, Lrt_slash@PAGEOFF
    bl _bit_cat
    bl _bit_str_adopt
    mov x25, x0
    str x25, [sp, #16]
    add x0, sp, #16
    bl _bit_own_str
    mov x0, x25
    ldr x9, [x22]
    ldr x1, [x9, x23, lsl #3]
    bl _bit_cat
    mov x24, x0
    bl _bit_drop_owned
    mov x0, x24
    bl _bit_str_adopt
    mov x24, x0
    str x24, [sp, #16]
    add x0, sp, #16
    bl _bit_own_str
    mov x0, x24
    bl _bit_lkind
    cmp x0, #2
    b.ne 2f
    mov x0, x24
    mov x1, x20
    mov x2, x21
    bl _bit_walk_into
    b 4f
2:  mov x0, x24
    bl _bit_kind
    cmp x0, #1
    b.ne 4f
    mov x0, x20
    mov x1, x24
    mov x2, x21
    bl _bit_mas_add_str
4:  bl _bit_drop_owned
    add x23, x23, #1
    b 1b
5:  bl _bit_drop_owned
    add sp, sp, #32
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_path_info:                     // path, line -> path, size, modified, kind
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #160
    mov x19, x0
    mov x20, x1
    mov x1, sp
    bl _lstat
    cbnz w0, 9f
    ldrh w1, [sp, #4]
    and w1, w1, #0xf000
    cmp w1, #0xa000
    b.ne 1f
    mov x0, x19
    mov x1, sp
    bl _stat
    cbnz w0, 7f
    ldrh w1, [sp, #4]
    and w1, w1, #0xf000
    cmp w1, #0x8000
    b.ne 7f
1:  mov x21, #1
    cmp w1, #0x8000
    b.eq 2f
    mov x21, #2
    cmp w1, #0x4000
    b.ne 7f
2:  mov x0, #32
    bl _bit_alloc
    str x19, [x0]
    ldr x1, [sp, #96]
    str x1, [x0, #8]
    ldr x1, [sp, #48]
    str x1, [x0, #16]
    str x21, [x0, #24]
    b 8f
7:  mov x0, #0
8:  add sp, sp, #160
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_eread@PAGE
    add x0, x0, Lrt_eread@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_fileinfo_from_paths:            // owned path array (borrowed), descriptor, source line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #32
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x1, #5
    bl _bit_mas_register
    mov x22, x0
    str x0, [sp]
    mov x0, sp
    bl _bit_own_mas
    mov x23, #0
1:  ldr x1, [x19, #8]
    cmp x23, x1
    b.hs 3f
    ldr x0, [x19]
    ldr x0, [x0, x23, lsl #3]
    mov x1, x21
    bl _bit_path_info
    cbz x0, 2f
    mov x1, x20
    bl _bit_mas_register
    mov x24, x0
    ldr x0, [x24]
    bl _bit_str_retain
    str x24, [sp, #16]
    add x0, sp, #16
    bl _bit_own_mas
    mov x0, x22
    mov x1, x24
    mov x2, x21
    bl _bit_mas_add_ref
    bl _bit_drop_owned
2:  add x23, x23, #1
    b 1b
3:  mov x0, x22
    bl _bit_mas_retain
    bl _bit_drop_owned
    mov x0, x22
    add sp, sp, #32
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_dir_walk_info:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x21, x0
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl _bit_walk_info_into
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_walk_info_into:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x1, x21
    bl _bit_dir_list
    mov x22, x0
    mov x23, #0
1:  ldr x9, [x22, #8]
    cmp x23, x9
    b.ge 5f
    mov x0, x19
    adrp x1, Lrt_slash@PAGE
    add x1, x1, Lrt_slash@PAGEOFF
    bl _bit_cat
    mov x25, x0
    ldr x9, [x22]
    ldr x1, [x9, x23, lsl #3]
    bl _bit_cat
    mov x24, x0
    mov x0, x25
    bl _free
    mov x0, x24
    mov x1, x21
    bl _bit_path_info
    cbz x0, 4f
    ldr x9, [x0, #24]
    cmp x9, #2
    b.ne 2f
    mov x25, x0
    mov x0, x24
    mov x1, x20
    mov x2, x21
    bl _bit_walk_info_into
    mov x0, x25
    bl _free
    b 4f
2:  mov x1, x0
    mov x0, x20
    mov x2, x21
    bl _bit_mas_add
    b 3f
4:  mov x0, x24
    bl _free
3:  ldr x9, [x22]
    ldr x0, [x9, x23, lsl #3]
    bl _free
    add x23, x23, #1
    b 1b
5:  ldr x0, [x22]
    bl _free
    mov x0, x22
    bl _free
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ── proc (macOS): процессы без доступа к их памяти ──
_bit_mac_pname:                     // x0 = pid, x1 = буфер 256 байт → длина имени или 0
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #688
    mov x19, x0
    mov x20, x1
    mov w2, #256
    bl _proc_name
    cmp w0, #0
    b.gt 9f
    // чужие системные процессы: имя через sysctl (как у ps)
    mov w9, #1
    str w9, [sp]
    mov w9, #14
    str w9, [sp, #4]
    mov w9, #1
    str w9, [sp, #8]
    str w19, [sp, #12]
    mov x9, #648
    str x9, [sp, #16]
    mov x0, sp
    mov w1, #4
    add x2, sp, #32
    add x3, sp, #16
    mov x4, #0
    mov x5, #0
    bl _sysctl
    cbnz w0, 0f
    ldr x9, [sp, #16]
    cmp x9, #648
    b.ne 0f
    mov x0, x20
    add x1, sp, #275
    mov x2, #17
    bl _strlcpy
    cmp x0, #0
    b.gt 9f
0:  mov x0, #0
9:  add sp, sp, #688
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_proc_start:                    // x0 = команда, x1 = строка → pid (через /bin/sh -c)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #48
    mov x19, x0
    mov x20, x1
    mov x0, #0
    bl _fflush
    adrp x9, Lrt_msh@PAGE
    add x9, x9, Lrt_msh@PAGEOFF
    str x9, [sp, #8]
    adrp x9, Lrt_mdashc@PAGE
    add x9, x9, Lrt_mdashc@PAGEOFF
    str x9, [sp, #16]
    str x19, [sp, #24]
    str xzr, [sp, #32]
    mov x0, sp
    adrp x1, Lrt_mbinsh@PAGE
    add x1, x1, Lrt_mbinsh@PAGEOFF
    mov x2, #0
    mov x3, #0
    add x4, sp, #8
    adrp x9, _environ@GOTPAGE
    ldr x9, [x9, _environ@GOTPAGEOFF]
    ldr x5, [x9]
    bl _posix_spawn
    cbnz w0, 9f
    ldrsw x0, [sp]
    add sp, sp, #48
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_mespawn@PAGE
    add x0, x0, Lrt_mespawn@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_proc_find:                     // x0 = имя, x1 = строка → pid первого процесса с таким именем или -1
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #256
    mov x19, x0
    mov x20, x1
    mov x0, #262144
    bl _malloc
    cbz x0, 8f
    mov x21, x0
    mov w1, #262144
    bl _proc_listallpids
    sxtw x22, w0
    mov x23, #0
1:  cmp x23, x22
    b.ge 7f
    ldr w0, [x21, x23, lsl #2]
    cmp w0, #0
    b.le 2f
    mov x1, sp
    mov w2, #256
    bl _bit_mac_pname
    cmp w0, #0
    b.le 2f
    mov x0, sp
    mov x1, x19
    bl _strcmp
    cbz w0, 6f
2:  add x23, x23, #1
    b 1b
6:  ldrsw x24, [x21, x23, lsl #2]
    b 5f
7:  mov x24, #-1
5:  mov x0, x21
    bl _free
    mov x0, x24
    b 4f
8:  mov x0, #-1
4:  add sp, sp, #256
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_proc_alive:                    // x0 = pid → 1 если процесс работает (завершённый, но не дождавшийся — нет)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #144
    mov x19, x0
    cmp x0, #0
    b.le 0f
    mov w1, #3
    mov x2, #0
    mov x3, sp
    mov w4, #136
    bl _proc_pidinfo
    cmp w0, #136
    b.ne 3f
    ldr w1, [sp, #4]
    cmp w1, #5
    b.eq 0f
    mov x0, #1
    b 9f
3:  mov x0, x19
    mov w1, #0
    bl _kill
    cbz w0, 1f
    bl ___error
    ldr w1, [x0]
    cmp w1, #1
    b.ne 0f
1:  mov x0, #1
    b 9f
0:  mov x0, #0
9:  add sp, sp, #144
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_proc_name:                     // x0 = pid → имя процесса или ""
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #272
    cmp x0, #0
    b.le 1f
    mov x1, sp
    mov w2, #256
    bl _bit_mac_pname
    cmp w0, #0
    b.le 1f
    mov x0, sp
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
    b 2f
1:  adrp x0, Lrt_empty@PAGE
    add x0, x0, Lrt_empty@PAGEOFF
    mov x1, x0
    bl _bit_cat
2:  add sp, sp, #272
    ldp x29, x30, [sp], #16
    ret

_bit_proc_wait:                     // x0 = pid → код выхода (-1, если это не наш процесс)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #16
    cmp x0, #0
    b.le 1f
    mov x1, sp
    mov w2, #0
    bl _waitpid
    cmp w0, #0
    b.lt 1f
    ldr w0, [sp]
    bl _bit_wstatus
    b 2f
1:  mov x0, #-1
2:  add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

_bit_proc_kill:                     // x0 = pid, x1 = строка: просит процесс завершиться (SIGTERM)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    cmp x0, #0
    b.le 9f
    mov w1, #15
    bl _kill
    cbnz w0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  mov x0, x19
    bl _bit_num_str
    mov x1, x0
    adrp x0, Lrt_mekill@PAGE
    add x0, x0, Lrt_mekill@PAGEOFF
    mov x2, x20
    bl _bit_errpath
// ── конец proc (macOS) ──

_bit_basename:                      // x0 = путь → имя после последнего /
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x1, #47
    bl _strrchr
    cbz x0, 1f
    add x0, x0, #1
    b 2f
1:  mov x0, x19
2:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_wstatus:                       // w0 = статус wait → код выхода (сигнал → 128+номер), запоминает его
    cmn w0, #1
    b.eq 2f
    and w1, w0, #0x7f
    cbnz w1, 1f
    lsr w0, w0, #8
    and w0, w0, #0xff
    b 3f
1:  add w0, w1, #128
    b 3f
2:  mov w0, #127
3:  adrp x1, Lrt_status@PAGE
    str x0, [x1, Lrt_status@PAGEOFF]
    ret

_bit_status:                        // → код выхода последней команды
    adrp x0, Lrt_status@PAGE
    ldr x0, [x0, Lrt_status@PAGEOFF]
    ret

_bit_eof:                           // → 1 если ввод закончился
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x0, #0
    bl _fflush
    adrp x0, ___stdinp@GOTPAGE
    ldr x0, [x0, ___stdinp@GOTPAGEOFF]
    ldr x19, [x0]
    mov x0, x19
    bl _getc
    cmn w0, #1
    b.eq 1f
    mov x1, x19
    bl _ungetc
    mov x0, #0
    b 2f
1:  mov x0, #1
2:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_run_live:                      // x0 = команда: вывод сразу в терминал
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x0, #0
    bl _fflush
    mov x0, x19
    bl _system
    bl _bit_wstatus
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_run:                           // x0 = команда, x1 = строка → её вывод
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x0, #0
    bl _fflush
    mov x0, x19
    adrp x1, Lrt_r@PAGE
    add x1, x1, Lrt_r@PAGEOFF
    bl _popen
    cbz x0, 9f
    mov x21, x0
    mov x22, #4096
    mov x0, x22
    bl _bit_alloc
    mov x23, x0
    mov x24, #0
1:  add x0, x23, x24
    mov x1, #1
    sub x2, x22, x24
    sub x2, x2, #1
    mov x3, x21
    bl _fread
    cbz x0, 3f
    add x24, x24, x0
    sub x2, x22, #1
    cmp x24, x2
    b.lt 1b
    lsl x22, x22, #1
    mov x0, x23
    mov x1, x22
    bl _realloc
    cbz x0, _bit_oom
    mov x23, x0
    b 1b
3:  cbz x24, 4f
    sub x2, x24, #1
    ldrb w3, [x23, x2]
    cmp w3, #10
    b.ne 4f
    mov x24, x2
4:  strb wzr, [x23, x24]
    mov x0, x21
    bl _pclose
    bl _bit_wstatus
    mov x0, x23
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:
    adrp x0, Lrt_erun@PAGE
    add x0, x0, Lrt_erun@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_args:                          // → mas из аргументов командной строки
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x19, x0
    adrp x2, Lrt_argc@PAGE
    ldr x20, [x2, Lrt_argc@PAGEOFF]
    adrp x2, Lrt_argv@PAGE
    ldr x21, [x2, Lrt_argv@PAGEOFF]
    mov x22, #1
1:  cmp x22, x20
    b.ge 2f
    ldr x1, [x21, x22, lsl #3]
    mov x0, x19
    mov x2, #0
    bl _bit_mas_add
    add x22, x22, #1
    b 1b
2:  mov x0, x19
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_env:                           // x0 = имя → значение или ""
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _getenv
    cbnz x0, 1f
    adrp x0, Lrt_empty@PAGE
    add x0, x0, Lrt_empty@PAGEOFF
1:
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
    ldp x29, x30, [sp], #16
    ret

_bit_mkdtemp:                      // template, source line -> owned directory path
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x1
    adrp x1, Lrt_empty@PAGE
    add x1, x1, Lrt_empty@PAGEOFF
    bl _bit_cat
    mov x20, x0
    bl _strlen
    cmp x0, #6
    b.lt 9f
    add x9, x20, x0
    sub x9, x9, #6
    mov x10, #0
1:  ldrb w11, [x9, x10]
    cmp w11, #88
    b.ne 9f
    add x10, x10, #1
    cmp x10, #6
    b.lt 1b
    mov x0, x20
    bl _mkdtemp
    cbz x0, 9f
    mov x0, x20
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  mov x0, x20
    bl _free
    adrp x0, Lrt_etmp@PAGE
    add x0, x0, Lrt_etmp@PAGEOFF
    mov x1, x19
    bl _bit_die

_bit_term_folder:                   // x0 = строка программы → текущая папка (новая строка)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x0, #0
    mov x1, #0
    bl _getcwd
    cbz x0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_ecwd@PAGE
    add x0, x0, Lrt_ecwd@PAGEOFF
    mov x1, x19
    bl _bit_die

_bit_term_go:                       // x0 = путь, x1 = строка программы
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    bl _chdir
    cbnz w0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_ego@PAGE
    add x0, x0, Lrt_ego@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_env_set:                       // x0 = имя, x1 = значение, x2 = строка программы
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x20, x2
    mov x2, #1
    bl _setenv
    cbnz w0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_eenv@PAGE
    add x0, x0, Lrt_eenv@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_clear:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    adrp x0, Lrt_cls@PAGE
    add x0, x0, Lrt_cls@PAGEOFF
    bl _printf
    mov x0, #0
    bl _fflush
    ldp x29, x30, [sp], #16
    ret

_bit_term_write:                    // x0 = string -> terminal, no newline, flushed
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #16
    str x0, [sp]
    adrp x0, Lrt_fmt_s@PAGE
    add x0, x0, Lrt_fmt_s@PAGEOFF
    bl _printf
    add sp, sp, #16
    mov x0, #0
    bl _fflush
    ldp x29, x30, [sp], #16
    ret

_bit_wait:                          // x0 = milliseconds
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #32                 // timespec request and remainder
    mov x19, x0
    mov x0, #0
    bl _fflush
1:  cmp x19, #0
    b.le 3f
    mov x20, #1000
    cmp x19, x20
    csel x20, x19, x20, lt
    sub x19, x19, x20
    mov x2, #1000
    udiv x3, x20, x2
    msub x4, x3, x2, x20
    str x3, [sp]
    mov x2, #0x4240
    movk x2, #15, lsl #16
    mul x4, x4, x2
    str x4, [sp, #8]
2:  mov x0, sp
    add x1, sp, #16
    bl _nanosleep
    cbz w0, 1b
    bl ___error
    ldr w0, [x0]
    cmp w0, #4                     // EINTR
    b.ne 3f
    ldp x2, x3, [sp, #16]
    stp x2, x3, [sp]
    b 2b
3:  add sp, sp, #32
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_exit:                          // x0 = код выхода
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x0, #0
    bl _fflush
    mov x0, x19
    bl _exit

_bit_mem_used:                      // → сколько байт памяти программа заняла (пик)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #160
    mov x0, #0
    mov x1, sp
    bl _getrusage
    ldr x0, [sp, #32]
    add sp, sp, #160
    ldp x29, x30, [sp], #16
    ret

_bit_str_bytes:                     // x0 = строка → mas из байтов
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _strlen
    mov x20, x0
    mov x1, x0
    mov x0, #-1
    bl _bit_mas_new
    mov x21, x0
    ldr x2, [x21]
    mov x3, #0
1:  cmp x3, x20
    b.ge 2f
    ldrb w4, [x19, x3]
    str x4, [x2, x3, lsl #3]
    add x3, x3, #1
    b 1b
2:  mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_text:                      // x0 = mas байтов, x1 = от, x2 = до → строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    cmp x1, #0
    csel x1, x1, xzr, gt
    ldr x3, [x19, #8]
    cmp x2, x3
    csel x2, x2, x3, lt
    cmp x2, x1
    csel x2, x2, x1, gt
    mov x20, x1
    sub x21, x2, x1
    add x0, x21, #1
    bl _bit_alloc
    mov x22, x0
    ldr x2, [x19]
    mov x3, #0
1:  cmp x3, x21
    b.ge 2f
    add x4, x20, x3
    ldr x5, [x2, x4, lsl #3]
    strb w5, [x22, x3]
    add x3, x3, #1
    b 1b
2:  strb wzr, [x22, x21]
    mov x0, x22
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_join_num:
    mov x2, #0
    b _bit_mas_join_values

_bit_mas_join_dec:
    mov x2, #1
    b _bit_mas_join_values

_bit_mas_join_values:                // array, separator, scalar kind -> raw string
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #32
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x1, #1
    bl _bit_mas_register
    mov x22, x0
    str x0, [sp]
    mov x0, sp
    bl _bit_own_mas
    mov x23, #0
1:  ldr x1, [x19, #8]
    cmp x23, x1
    b.hs 2f
    ldr x0, [x19]
    ldr x0, [x0, x23, lsl #3]
    mov x1, x21
    bl _bit_to_str
    bl _bit_str_adopt
    str x0, [sp, #16]
    add x0, sp, #16
    bl _bit_own_str
    mov x0, x22
    ldr x1, [sp, #16]
    mov x2, #0
    bl _bit_mas_add_str
    bl _bit_drop_owned
    add x23, x23, #1
    b 1b
2:  mov x0, x22
    mov x1, x20
    bl _bit_mas_join
    mov x24, x0
    bl _bit_drop_owned
    mov x0, x24
    add sp, sp, #32
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_join:                      // x0 = mas строк, x1 = разделитель → одна строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x0, x20
    bl _strlen
    mov x21, x0
    mov x22, #0
    mov x23, #0
1:  ldr x2, [x19, #8]
    cmp x23, x2
    b.ge 2f
    ldr x2, [x19]
    ldr x0, [x2, x23, lsl #3]
    bl _strlen
    add x22, x22, x0
    add x22, x22, x21
    add x23, x23, #1
    b 1b
2:  add x0, x22, #1
    bl _bit_alloc
    mov x24, x0
    mov x22, x24
    mov x23, #0
3:  ldr x2, [x19, #8]
    cmp x23, x2
    b.ge 5f
    cbz x23, 4f
    mov x0, x22
    mov x1, x20
    mov x2, x21
    bl _memcpy
    add x22, x22, x21
4:  ldr x2, [x19]
    ldr x0, [x2, x23, lsl #3]
    bl _strlen
    str x0, [sp, #-16]!
    mov x2, x0
    ldr x3, [x19]
    ldr x1, [x3, x23, lsl #3]
    mov x0, x22
    bl _memcpy
    ldr x2, [sp], #16
    add x22, x22, x2
    add x23, x23, #1
    b 3b
5:  strb wzr, [x22]
    mov x0, x24
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mem_total:                     // → сколько байт памяти в компьютере
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #16
    str xzr, [sp]
    mov x0, #8
    str x0, [sp, #8]
    adrp x0, Lrt_memsize@PAGE
    add x0, x0, Lrt_memsize@PAGEOFF
    mov x1, sp
    add x2, sp, #8
    mov x3, #0
    mov x4, #0
    bl _sysctlbyname
    ldr x0, [sp]
    add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_slice:                     // x0 = массив, x1 = от, x2 = до (включительно) → новый массив
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    cmp x1, #0
    csel x1, x1, xzr, gt
    ldr x3, [x19, #8]
    sub x3, x3, #1
    cmp x2, x3
    csel x2, x2, x3, lt
    sub x21, x2, x1
    add x21, x21, #1
    cmp x21, #0
    csel x21, x21, xzr, gt
    mov x20, x1
    mov x0, #-1
    mov x1, x21
    bl _bit_mas_new
    mov x22, x0
    ldr x2, [x19]
    ldr x3, [x22]
    mov x4, #0
1:  cmp x4, x21
    b.ge 2f
    add x5, x20, x4
    ldr x6, [x2, x5, lsl #3]
    str x6, [x3, x4, lsl #3]
    add x4, x4, #1
    b 1b
2:  mov x0, x22
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_slice:                     // x0 = строка, x1 = от, x2 = до (символы, включительно) → строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    cmp x1, #0
    csel x1, x1, xzr, gt
    cmp x2, x1
    b.lt 8f
    sub x20, x2, x1
    mov x3, #0
1:  cmp x3, x1
    b.ge 2f
    ldrb w4, [x19]
    cbz w4, 2f
    add x19, x19, #1
3:  ldrb w4, [x19]
    and w5, w4, #0xC0
    cmp w5, #0x80
    b.ne 4f
    add x19, x19, #1
    b 3b
4:  add x3, x3, #1
    b 1b
2:  mov x21, x19
5:  tbnz x20, #63, 6f
    ldrb w4, [x19]
    cbz w4, 6f
    add x19, x19, #1
7:  ldrb w4, [x19]
    and w5, w4, #0xC0
    cmp w5, #0x80
    b.ne 9f
    add x19, x19, #1
    b 7b
9:  sub x20, x20, #1
    b 5b
6:  sub x22, x19, x21
    add x0, x22, #1
    bl _bit_alloc
    mov x20, x0
    mov x1, x21
    mov x2, x22
    bl _memcpy
    strb wzr, [x20, x22]
    mov x0, x20
    b 10f
8:
    adrp x0, Lrt_empty@PAGE
    add x0, x0, Lrt_empty@PAGEOFF
    mov x1, #0
    bl _bit_substr
10:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_file_line:                     // path, index, source line -> independent copy
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x20, x1
    mov x1, x2
    bl _bit_file_read
    mov x19, x0
    mov x21, x0
    tbnz x20, #63, 4f
1:  cbz x20, 2f
    ldrb w2, [x21], #1
    cbz w2, 4f
    cmp w2, #10
    b.ne 1b
    sub x20, x20, #1
    b 1b
2:  mov x22, x21
3:  ldrb w2, [x21]
    cbz w2, 5f
    cmp w2, #10
    b.eq 5f
    add x21, x21, #1
    b 3b
4:  adrp x22, Lrt_empty@PAGE
    add x22, x22, Lrt_empty@PAGEOFF
    mov x21, x22
5:  mov x0, x22
    sub x1, x21, x22
    bl _bit_substr
    mov x23, x0
    mov x0, x19
    bl _free
    mov x0, x23
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_file_slice:                    // path, from, to, line -> owned mas:string
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x1
    mov x20, x2
    mov x1, x3
    bl _bit_file_lines
    bl _bit_mas_register_backed_strings
    mov x21, x0
    str x21, [sp]
    mov x0, sp
    bl _bit_own_mas
    mov x0, x21
    mov x1, x19
    mov x2, x20
    bl _bit_mas_slice
    bl _bit_mas_register_string_copy
    mov x22, x0
    bl _bit_drop_owned
    mov x0, x22
    add sp, sp, #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_mas_sum:                       // x0 = массив, x1 = вид (0 num, 1 dec), x2 = строка программы
    ldr x3, [x0]
    ldr x4, [x0, #8]
    mov x5, #0
    cmp x1, #1
    b.eq 5f
    mov x6, #0
1:  cmp x5, x4
    b.ge 2f
    ldr x7, [x3, x5, lsl #3]
    adds x6, x6, x7
    b.vs 9f
    add x5, x5, #1
    b 1b
2:  mov x0, x6
    ret
5:  fmov d0, xzr
6:  cmp x5, x4
    b.ge 7f
    ldr d1, [x3, x5, lsl #3]
    fadd d0, d0, d1
    add x5, x5, #1
    b 6b
7:  fmov x0, d0
    ret
9:
    adrp x0, Lrt_ovf@PAGE
    add x0, x0, Lrt_ovf@PAGEOFF
    mov x1, x2
    bl _bit_die

_bit_cmp_num:
    ldr x0, [x0]
    ldr x1, [x1]
    cmp x0, x1
    cset w2, gt
    csetm w3, lt
    orr w0, w2, w3
    ret

_bit_cmp_dec:
    ldr d0, [x0]
    ldr d1, [x1]
    fcmp d0, d1
    cset w2, gt
    csetm w3, mi
    orr w0, w2, w3
    ret

_bit_mas_sort:                      // x0 = массив, x1 = вид элементов: сортирует на месте
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    mov x9, x1
    ldr x1, [x0, #8]
    ldr x0, [x0]
    mov x2, #8
    cmp x9, #2
    b.eq 1f
    cmp x9, #1
    b.eq 2f
    adr x3, _bit_cmp_num
    b 3f
1:  adr x3, _bit_strptr_cmp
    b 3f
2:  adr x3, _bit_cmp_dec
3:  bl _qsort
    ldp x29, x30, [sp], #16
    ret

// bytes: [0] данные, [8] длина, [16] ёмкость, [24] лимит; один байт на элемент
_bit_bytes_new:                     // x0 = сколько байт (нулями) → bytes
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    cmp x0, #0
    csel x19, x0, xzr, gt
    mov x0, #32
    bl _bit_alloc
    mov x20, x0
    mov x21, #16
    cmp x19, x21
    csel x21, x19, x21, gt
    mov x0, x21
    mov x1, #1
    bl _calloc
    cbz x0, _bit_oom
    str x0, [x20]
    str x19, [x20, #8]
    str x21, [x20, #16]
    mov x0, #-1
    str x0, [x20, #24]
    mov x0, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_bytes_add:                     // x0 = bytes, x1 = значение (младший байт)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    ldr x4, [x19, #8]
    ldr x5, [x19, #16]
    cmp x4, x5
    b.lt 1f
    lsl x5, x5, #1
    str x5, [x19, #16]
    ldr x0, [x19]
    mov x1, x5
    bl _realloc
    cbz x0, _bit_oom
    str x0, [x19]
1:  ldr x0, [x19]
    ldr x4, [x19, #8]
    strb w20, [x0, x4]
    add x4, x4, #1
    str x4, [x19, #8]
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_bytes_slice:                   // x0 = bytes, x1 = от, x2 = до (включительно) → новые bytes
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    cmp x1, #0
    csel x1, x1, xzr, gt
    ldr x3, [x19, #8]
    sub x3, x3, #1
    cmp x2, x3
    csel x2, x2, x3, lt
    sub x21, x2, x1
    add x21, x21, #1
    cmp x21, #0
    csel x21, x21, xzr, gt
    mov x20, x1
    mov x0, x21
    bl _bit_bytes_new
    mov x22, x0
    ldr x0, [x22]
    ldr x1, [x19]
    add x1, x1, x20
    mov x2, x21
    bl _memcpy
    mov x0, x22
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_bytes_text:                    // x0 = bytes → строка
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    ldr x20, [x19, #8]
    add x0, x20, #1
    bl _bit_alloc
    mov x21, x0
    ldr x1, [x19]
    mov x2, x20
    bl _memcpy
    strb wzr, [x21, x20]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_bytes_str:                     // x0 = bytes → "<01 a0 ff>"
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    ldr x20, [x19, #8]
    mov x0, #3
    mul x0, x0, x20
    add x0, x0, #3
    bl _bit_alloc
    mov x21, x0
    mov x2, #60
    strb w2, [x21]
    mov x22, #1
    mov x3, #0
    adrp x6, Lrt_hex@PAGE
    add x6, x6, Lrt_hex@PAGEOFF
1:  cmp x3, x20
    b.ge 2f
    cbz x3, 3f
    mov w2, #32
    strb w2, [x21, x22]
    add x22, x22, #1
3:  ldr x4, [x19]
    ldrb w5, [x4, x3]
    lsr w7, w5, #4
    ldrb w7, [x6, x7]
    strb w7, [x21, x22]
    add x22, x22, #1
    and w7, w5, #15
    ldrb w7, [x6, x7]
    strb w7, [x21, x22]
    add x22, x22, #1
    add x3, x3, #1
    b 1b
2:  mov w2, #62
    strb w2, [x21, x22]
    add x22, x22, #1
    strb wzr, [x21, x22]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_file_load:                     // x0 = путь, x1 = строка → bytes (всё содержимое как есть)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    adrp x1, Lrt_rb@PAGE
    add x1, x1, Lrt_rb@PAGEOFF
    bl _fopen
    cbz x0, 9f
    mov x21, x0
    mov x1, #0
    mov x2, #2
    bl _fseek
    cbnz w0, 8f
    mov x0, x21
    bl _ftell
    tbnz x0, #63, 8f
    mov x22, x0
    mov x0, x21
    mov x1, #0
    mov x2, #0
    bl _fseek
    cbnz w0, 8f
    mov x0, x22
    bl _bit_bytes_new
    mov x23, x0
    ldr x0, [x23]
    mov x1, #1
    mov x2, x22
    mov x3, x21
    bl _fread
    cmp x0, x22
    b.ne 7f
    mov x0, x21
    bl _fclose
    cbnz w0, 6f
    mov x0, x23
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
7:  mov x0, x21
    bl _fclose
6:  mov x0, x23
    bl _bit_bytes_free
    b 5f
8:  mov x0, x21
    bl _fclose
5:
    adrp x0, Lrt_eread@PAGE
    add x0, x0, Lrt_eread@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath
9:
    adrp x0, Lrt_eopen@PAGE
    add x0, x0, Lrt_eopen@PAGEOFF
    mov x1, x19
    mov x2, x20
    bl _bit_errpath

_bit_file_save:                     // x0 = путь, x1 = bytes, x2 = строка: записывает байты как есть
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    adrp x1, Lrt_wb@PAGE
    add x1, x1, Lrt_wb@PAGEOFF
    bl _fopen
    cbz x0, 9f
    mov x22, x0
    ldr x0, [x20]
    mov x1, #1
    ldr x2, [x20, #8]
    mov x3, x22
    bl _fwrite
    ldr x2, [x20, #8]
    cmp x0, x2
    b.ne 8f
    mov x0, x22
    bl _fclose
    cbnz w0, 9f
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  mov x0, x22
    bl _fclose
9:
    adrp x0, Lrt_ewrite@PAGE
    add x0, x0, Lrt_ewrite@PAGEOFF
    mov x1, x19
    mov x2, x21
    bl _bit_errpath

_bit_file_load_at:                  // path, offset, count, source line -> bytes
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    tbnz x20, #63, 9f
    tbnz x21, #63, 9f
    mov x0, x21
    bl _bit_bytes_new
    mov x23, x0
    mov x0, x19
    adrp x1, Lrt_rb@PAGE
    add x1, x1, Lrt_rb@PAGEOFF
    bl _fopen
    cbz x0, 8f
    mov x24, x0
    mov x1, x20
    mov w2, #0
    bl _fseeko
    cbnz w0, 7f
    ldr x0, [x23]
    mov x1, #1
    mov x2, x21
    mov x3, x24
    bl _fread
    str x0, [x23, #8]
    mov x0, x24
    bl _ferror
    cbnz w0, 7f
    mov x0, x24
    bl _fclose
    cbnz w0, 8f
    mov x0, x23
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
7:  mov x0, x24
    bl _fclose
8:  mov x0, x23
    bl _bit_bytes_free
    adrp x0, Lrt_eread@PAGE
    add x0, x0, Lrt_eread@PAGEOFF
    mov x1, x19
    mov x2, x22
    bl _bit_errpath
9:  adrp x0, Lrt_echunk@PAGE
    add x0, x0, Lrt_echunk@PAGEOFF
    mov x1, x22
    bl _bit_die

_bit_file_save_at:                  // path, bytes, offset, source line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    tbnz x21, #63, 9f
    sub sp, sp, #16
    mov w1, #513                    // O_WRONLY | O_CREAT (Darwin)
    mov x2, #438                    // 0666, variadic argument on the Darwin stack
    str x2, [sp]
    bl _open
    add sp, sp, #16
    tbnz w0, #31, 8f
    mov w23, w0
    adrp x1, Lrt_wb@PAGE
    add x1, x1, Lrt_wb@PAGEOFF
    bl _fdopen                      // does not truncate an existing descriptor
    cbz x0, 6f
    mov x23, x0
    mov x1, x21
    mov w2, #0
    bl _fseeko
    cbnz w0, 7f
    ldr x0, [x20]
    mov x1, #1
    ldr x2, [x20, #8]
    mov x3, x23
    bl _fwrite
    ldr x2, [x20, #8]
    cmp x0, x2
    b.ne 7f
    mov x0, x23
    bl _fclose
    cbnz w0, 8f
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
6:  mov w0, w23
    bl _close
    b 8f
7:  mov x0, x23
    bl _fclose
8:  adrp x0, Lrt_ewrite@PAGE
    add x0, x0, Lrt_ewrite@PAGEOFF
    mov x1, x19
    mov x2, x22
    bl _bit_errpath
9:  adrp x0, Lrt_echunk@PAGE
    add x0, x0, Lrt_echunk@PAGEOFF
    mov x1, x22
    bl _bit_die

_bit_mem_free:                      // → сколько байт памяти свободно (свободные + неактивные страницы)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #176
    bl _mach_host_self
    mov x1, #4
    mov x2, sp
    mov w3, #38
    str w3, [sp, #168]
    add x3, sp, #168
    bl _host_statistics64
    cbnz w0, 1f
    ldr w19, [sp]
    ldr w20, [sp, #8]
    add x19, x19, x20
    str xzr, [sp, #144]
    mov x0, #8
    str x0, [sp, #152]
    adrp x0, Lrt_vmps@PAGE
    add x0, x0, Lrt_vmps@PAGEOFF
    add x1, sp, #144
    add x2, sp, #152
    mov x3, #0
    mov x4, #0
    bl _sysctlbyname
    ldr w0, [sp, #144]
    mul x0, x19, x0
    b 2f
1:  mov x0, #0
2:  add sp, sp, #176
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_self_pid:                      // → pid текущего процесса
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl _getpid
    sxtw x0, w0
    ldp x29, x30, [sp], #16
    ret

_bit_bytes_addr:                    // x0 = bytes → адрес данных
    ldr x0, [x0]
    ret

_bit_bytes_num:                     // x0 = bytes, x1 = номер, x2 = строка -> 8 байт как число
    tbnz x1, #63, 1f
    add x3, x1, #8
    ldr x4, [x0, #8]
    cmp x3, x4
    b.gt 1f
    ldr x0, [x0]
    ldr x0, [x0, x1]
    ret
1:  adrp x0, Lrt_e8@PAGE
    add x0, x0, Lrt_e8@PAGEOFF
    mov x1, x2
    bl _bit_die

_bit_bytes_put:                     // x0 = bytes, x1 = номер, x2 = число, x3 = строка
    tbnz x1, #63, 1f
    add x4, x1, #8
    ldr x5, [x0, #8]
    cmp x4, x5
    b.gt 1f
    ldr x0, [x0]
    str x2, [x0, x1]
    ret
1:  adrp x0, Lrt_e8@PAGE
    add x0, x0, Lrt_e8@PAGEOFF
    mov x1, x3
    bl _bit_die

_bit_hexval_ptr:                    // x0 = указатель -> x0 = число, x1 = конец
    mov x2, x0
    mov x0, #0
1:  ldrb w3, [x2]
    sub w4, w3, #48
    cmp w4, #9
    b.ls 3f
    orr w3, w3, #0x20
    sub w4, w3, #97
    cmp w4, #5
    b.hi 2f
    add w4, w4, #10
3:  lsl x0, x0, #4
    orr x0, x0, x4
    add x2, x2, #1
    b 1b
2:  mov x1, x2
    ret

_bit_str_hex:                       // x0 = строка -> число (hex, можно с 0x)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
1:  ldrb w1, [x0]
    cmp w1, #32
    b.ne 2f
    add x0, x0, #1
    b 1b
2:  ldrb w1, [x0]
    cmp w1, #48
    b.ne 3f
    ldrb w1, [x0, #1]
    orr w1, w1, #0x20
    cmp w1, #120
    b.ne 3f
    add x0, x0, #2
3:  bl _bit_hexval_ptr
    ldp x29, x30, [sp], #16
    ret

_bit_drop_str:                      // release an adopted string reference
    b _bit_str_release

_bit_bytes_free:                    // x0 = bytes (или 0) -> освободить буфер и описатель
    cbz x0, 1f
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    ldr x0, [x19]
    bl _free
    mov x0, x19
    bl _free
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
1:  ret

_bit_tcp_connect:                   // x0 = "ip:port", x1 = строка -> TCP conn
    mov w2, #1
    b _bit_ip_connect

_bit_udp_connect:                   // x0 = "ip:port", x1 = строка -> UDP conn
    mov w2, #2
    b _bit_ip_connect

_bit_ip_connect:                    // x0 = адрес, x1 = строка, x2 = тип сокета
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #112
    str x2, [sp, #96]
    mov x19, x0
    mov x20, x1
    add x21, sp, #0
    add x22, sp, #80
1:  ldrb w2, [x19]
    cbz w2, 9f
    cmp w2, #58
    b.eq 2f
    add x4, sp, #15
    cmp x21, x4
    b.hs 9f
    strb w2, [x21]
    add x19, x19, #1
    add x21, x21, #1
    b 1b
2:  strb wzr, [x21]
    add x19, x19, #1
    mov w3, #0
    ldrb w2, [x19]
    cbz w2, 9f
3:  ldrb w2, [x19]
    cbz w2, 4f
    sub w4, w2, #48
    cmp w4, #9
    b.hi 9f
    mov w5, #6553
    cmp w3, w5
    b.hi 9f
    b.ne 5f
    cmp w4, #5
    b.hi 9f
5:  mov w5, #10
    mul w3, w3, w5
    add w3, w3, w4
    add x19, x19, #1
    b 3b
4:  str xzr, [x22]
    str xzr, [x22, #8]
    mov w2, #0x210                 // Darwin sin_len and AF_INET
    strh w2, [x22]
    lsl w4, w3, #8
    lsr w5, w3, #8
    orr w4, w4, w5
    strh w4, [x22, #2]
    mov w0, #2
    add x1, sp, #0
    add x2, sp, #84
    bl _inet_pton
    cmp w0, #1
    b.ne 9f
    mov w0, #2
    ldr w1, [sp, #96]
    mov w2, #0
    bl _socket
    tbnz w0, #31, 9f
    mov w19, w0
    mov w0, w19
    add x1, sp, #80
    mov w2, #16
    bl _connect
    tbnz w0, #31, 8f
    mov w0, w19
    add sp, sp, #112
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  bl _bit_errno_code
    bl _bit_set_errcode
    mov w0, w19
    bl _close
    b 10f
9:  mov x0, #0
    bl _bit_set_errcode
10: add sp, sp, #112
    adrp x0, Lrt_enet@PAGE
    add x0, x0, Lrt_enet@PAGEOFF
    mov x1, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    bl _bit_die

_bit_tcp_connect_timed:               // x0 = "ip:port", x1 = таймаут мс, x2 = строка -> TCP conn
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #112
    mov x20, x2                       // строка исходника
    mov w21, w1                       // таймаут мс
    tbnz x1, #63, 10f
    mov x4, #2147483647
    cmp x1, x4
    b.gt 10f
    add x22, sp, #0                   // буфер адреса
1:  ldrb w3, [x0]
    cbz w3, 9f                        // пустой адрес
    cmp w3, #58
    b.eq 2f
    add x4, sp, #15
    cmp x22, x4
    b.hs 9f
    strb w3, [x22]
    add x0, x0, #1
    add x22, x22, #1
    b 1b
2:  strb wzr, [x22]
    add x0, x0, #1
    mov w3, #0
    ldrb w4, [x0]
    cbz w4, 9f
3:  ldrb w4, [x0]
    cbz w4, 4f
    sub w5, w4, #48
    cmp w5, #9
    b.hi 9f
    mov w6, #6553
    cmp w3, w6
    b.hi 9f
    b.ne 5f
    cmp w5, #5
    b.hi 9f
5:  mov w6, #10
    mul w3, w3, w6
    add w3, w3, w5
    add x0, x0, #1
    b 3b
4:  str xzr, [sp, #80]
    str xzr, [sp, #88]
    mov w4, #2
    strh w4, [sp, #80]
    lsl w5, w3, #8
    lsr w6, w3, #8
    orr w5, w5, w6
    strh w5, [sp, #82]
    mov w0, #2
    add x1, sp, #0
    add x2, sp, #84
    bl _inet_pton
    cmp w0, #1
    b.ne 9f
    mov w0, #2
    mov w1, #1
    mov w2, #0
    bl _socket
    tbnz w0, #31, 9f
    mov w19, w0                       // сокет
    mov w0, w19
    mov w1, #3                        // F_GETFL
    bl _fcntl
    tbnz w0, #31, 8f
    orr w0, w0, #4               // O_NONBLOCK (Darwin)
    mov w22, w0
    mov w0, w19
    mov w1, #4                        // F_SETFL
    sub sp, sp, #16
    str w22, [sp]                     // Darwin ARM64 variadic argument
    bl _fcntl
    add sp, sp, #16
    tbnz w0, #31, 8f
    mov w0, w19
    add x1, sp, #80
    mov w2, #16
    bl _connect
    cbz w0, 11f                       // подключился сразу
    bl ___error
    ldr w0, [x0]
    cmp w0, #36                       // EINPROGRESS (Darwin)
    b.ne 7f
    str w19, [sp, #32]
    mov w4, #4                        // POLLOUT; revents = 0
    str w4, [sp, #36]
    add x0, sp, #32
    mov w1, #1
    mov w2, w21
    bl _poll
    cbz w0, 6f                        // истёк таймаут
    tbnz w0, #31, 7f                  // ошибка poll
11: mov w0, w19
    mov w1, #65535                    // SOL_SOCKET (Darwin)
    mov w2, #4103                     // SO_ERROR
    add x3, sp, #96
    mov w4, #4
    str w4, [sp, #100]
    add x4, sp, #100
    bl _getsockopt
    tbnz w0, #31, 7f
    ldr w0, [sp, #96]
    cbz w0, 12f                       // ошибки нет — подключён
    bl _bit_errno_map
    bl _bit_set_errcode
    mov w0, w19
    bl _close
    adrp x0, Lrt_enet@PAGE
    add x0, x0, Lrt_enet@PAGEOFF
    b 71f
12: mov w0, w19
    mov w1, #3                        // F_GETFL
    bl _fcntl
    tbnz w0, #31, 8f
    mov w4, #4
    bic w0, w0, w4                    // снять O_NONBLOCK (Darwin)
    mov w22, w0
    mov w0, w19
    mov w1, #4                        // F_SETFL
    sub sp, sp, #16
    str w22, [sp]                     // Darwin ARM64 variadic argument
    bl _fcntl
    add sp, sp, #16
    tbnz w0, #31, 8f
    mov w0, w19
    add sp, sp, #112
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
6:  mov x0, #2
    bl _bit_set_errcode
    mov w0, w19
    bl _close
    adrp x0, Lrt_econn_timeout@PAGE
    add x0, x0, Lrt_econn_timeout@PAGEOFF
    b 71f
7:  bl _bit_errno_code
    bl _bit_set_errcode
    mov w0, w19
    bl _close
    adrp x0, Lrt_enet@PAGE
    add x0, x0, Lrt_enet@PAGEOFF
    b 71f
8:  mov x0, #0
    bl _bit_set_errcode
    mov w0, w19
    bl _close
    adrp x0, Lrt_enet@PAGE
    add x0, x0, Lrt_enet@PAGEOFF
    b 71f
9:  mov x0, #0
    bl _bit_set_errcode
    adrp x0, Lrt_enet@PAGE
    add x0, x0, Lrt_enet@PAGEOFF
    b 71f
10: mov x0, #0
    bl _bit_set_errcode
    adrp x0, Lrt_econn_args@PAGE
    add x0, x0, Lrt_econn_args@PAGEOFF
71: mov x1, x20
    add sp, sp, #112
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_tcp_listen:                    // port, line -> server
    mov x2, x1
    mov x1, #0
    b _bit_tcp_listen_at

_bit_tcp_listen_at:                 // port, IPv4 address or null, line -> server
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #32
    mov x19, x0
    mov x20, x1
    mov x22, x2
    mov x21, #-1
    cmp x19, #0
    b.lt 9f
    mov x3, #65535
    cmp x19, x3
    b.gt 9f
    stp xzr, xzr, [sp]
    mov w3, #0x210                   // Darwin sockaddr_in: length 16, AF_INET 2
    strh w3, [sp]
    rev16 w3, w19
    strh w3, [sp, #2]
    cbz x20, 1f
    mov w0, #2
    mov x1, x20
    add x2, sp, #4
    bl _inet_pton
    cmp w0, #1
    b.ne 8f
1:  mov w0, #2
    mov w1, #1
    mov w2, #0
    bl _socket
    tbnz w0, #31, 9f
    mov w21, w0
    mov w3, #1
    str w3, [sp, #16]
    mov w0, w21
    mov w1, #0xffff                 // Darwin SOL_SOCKET
    mov w2, #4                      // Darwin SO_REUSEADDR
    add x3, sp, #16
    mov w4, #4
    bl _setsockopt
    cbnz w0, 7f
    mov w0, w21
    mov x1, sp
    mov w2, #16
    bl _bind
    cbnz w0, 7f
    mov w0, w21
    mov w1, #16
    bl _listen
    cbnz w0, 7f
    mov w0, w21
    add sp, sp, #32
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
7:  mov w0, w21
    bl _close
9:  adrp x0, Lrt_elisten@PAGE
    add x0, x0, Lrt_elisten@PAGEOFF
    b 6f
8:  adrp x0, Lrt_elisten_addr@PAGE
    add x0, x0, Lrt_elisten_addr@PAGEOFF
6:  mov x1, x22
    bl _bit_die

_bit_tcp_accept:                    // x0 = server, x1 = строка -> conn
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x20, x1
    mov w1, #0
    mov w2, #0
    bl _accept
    tbnz w0, #31, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_eaccept@PAGE
    add x0, x0, Lrt_eaccept@PAGEOFF
    mov x1, x20
    ldp x19, x20, [sp], #16
    bl _bit_die

_bit_sock_peer:                     // socket, source line -> owned "IPv4:port"
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #64
    mov x19, x1
    mov w2, #16
    str w2, [sp, #16]
    mov x1, sp
    add x2, sp, #16
    bl _getpeername
    cbnz w0, 9f
    ldrh w21, [sp, #2]
    rev16 w21, w21
    mov w0, #2
    add x1, sp, #4
    add x2, sp, #32
    mov w3, #16
    bl _inet_ntop
    cbz x0, 9f
    add x0, sp, #32
    adrp x1, Lrt_peer_colon@PAGE
    add x1, x1, Lrt_peer_colon@PAGEOFF
    bl _bit_cat
    mov x22, x0
    mov x0, x21
    bl _bit_num_str
    mov x23, x0
    mov x1, x0
    mov x0, x22
    bl _bit_cat
    mov x24, x0
    mov x0, x22
    bl _free
    mov x0, x23
    bl _free
    mov x0, x24
    add sp, sp, #64
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_epeer@PAGE
    add x0, x0, Lrt_epeer@PAGEOFF
    mov x1, x19
    bl _bit_die

_bit_sock_send_bytes:               // socket, bytes, source line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    ldr x20, [x1]
    ldr x21, [x1, #8]
    mov x22, x2
    mov w9, #1
    str w9, [sp]
    mov w0, w19
    mov w1, #65535
    mov w2, #4130
    mov x3, sp
    mov w4, #4
    bl _setsockopt
    cbnz w0, 9f
1:  mov w0, w19
    mov x1, x20
    mov x2, x21
    mov w3, #0
    bl _send
    cmp x0, #0
    b.gt 2f
    cbz x0, 5f
    bl ___error
    ldr w0, [x0]
    cmp w0, #4
    b.eq 1b
    b 9f
2:  add x20, x20, x0
    sub x21, x21, x0
    cbnz x21, 1b
    b 3f
5:  cbz x21, 3f
    b 9f
3:  add sp, sp, #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_esend@PAGE
    add x0, x0, Lrt_esend@PAGEOFF
    mov x1, x22
    bl _bit_die

_bit_sock_send:                     // x0 = conn, x1 = строка, x2 = строка программы
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, x20
    bl _strlen
    stp x20, x0, [sp]
    mov x0, x19
    mov x1, sp
    mov x2, x21
    bl _bit_sock_send_bytes
    add sp, sp, #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_sock_recv:                     // x0 = conn, x1 = строка -> строка (то, что пришло)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    mov x0, #65536
    bl _bit_alloc
    mov x21, x0
    mov w0, w19
    mov x1, x21
    mov x2, #65535
    mov w3, #0
    bl _recv
    tbnz x0, #63, 9f
    strb wzr, [x21, x0]
    mov x0, x21
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  mov x0, x21
    bl _free
    adrp x0, Lrt_erecv@PAGE
    add x0, x0, Lrt_erecv@PAGEOFF
    mov x1, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    bl _bit_die

_bit_sock_recv_timed:               // socket, count, timeout in ms, source line -> string
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x21, x3
    mov w4, #2147483647
    cmp x20, #1
    b.lt 9f
    cmp x20, x4
    b.gt 9f
    tbnz x2, #63, 9f
    cmp x2, x4
    b.gt 9f
    mov x24, x2
    mov x0, x21
    bl _bit_os_clock
    add x23, x0, x24              // absolute deadline
    str w19, [sp]
1:  mov w4, #1                     // POLLIN; clear revents
    str w4, [sp, #4]
    mov x0, sp
    mov w1, #1
    mov x2, x24
    bl _poll
    cbz w0, 8f
    tbz w0, #31, 2f
    bl ___error
    ldr w0, [x0]
    cmp w0, #4                     // EINTR
    b.ne 7f
    mov x0, x21
    bl _bit_os_clock
    subs x24, x23, x0
    b.le 8f
    b 1b
2:
    add x0, x20, #1
    bl _bit_alloc
    mov x22, x0
    mov w0, w19
    mov x1, x22
    mov x2, x20
    mov w3, #0
    bl _recv
    tbnz x0, #63, 6f
    strb wzr, [x22, x0]
    mov x0, x22
    add sp, sp, #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
6:  mov x0, x22
    bl _free
7:  adrp x0, Lrt_erecv@PAGE
    add x0, x0, Lrt_erecv@PAGEOFF
    b 5f
8:  mov x0, #2
    bl _bit_set_errcode
    adrp x0, Lrt_erecv_timeout@PAGE
    add x0, x0, Lrt_erecv_timeout@PAGEOFF
    b 5f
9:  adrp x0, Lrt_erecv_args@PAGE
    add x0, x0, Lrt_erecv_args@PAGEOFF
5:  mov x1, x21
    bl _bit_die

_bit_sock_recv_bytes:               // socket, count, timeout ms, source line -> bytes
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x21, x3
    mov w4, #2147483647
    cmp x20, #1
    b.lt 9f
    cmp x20, x4
    b.gt 9f
    tbnz x2, #63, 9f
    cmp x2, x4
    b.gt 9f
    mov x24, x2
    mov x0, x21
    bl _bit_os_clock
    add x23, x0, x24
    str w19, [sp]
1:  mov w4, #1
    str w4, [sp, #4]
    mov x0, sp
    mov w1, #1
    mov x2, x24
    bl _poll
    cbz w0, 8f
    tbz w0, #31, 2f
    bl ___error
    ldr w0, [x0]
    cmp w0, #4
    b.ne 7f
    mov x0, x21
    bl _bit_os_clock
    subs x24, x23, x0
    b.le 8f
    b 1b
2:  mov x0, x20
    bl _bit_bytes_new
    mov x22, x0
    mov w0, w19
    ldr x1, [x22]
    mov x2, x20
    mov w3, #0
    bl _recv
    cmp x0, #0
    b.lt 6f
    str x0, [x22, #8]
    mov x0, x22
    add sp, sp, #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
6:  mov x0, x22
    bl _bit_bytes_free
7:  adrp x0, Lrt_erecv@PAGE
    add x0, x0, Lrt_erecv@PAGEOFF
    b 5f
8:  mov x0, #2
    bl _bit_set_errcode
    adrp x0, Lrt_erecv_timeout@PAGE
    add x0, x0, Lrt_erecv_timeout@PAGEOFF
    b 5f
9:  adrp x0, Lrt_erecv_args@PAGE
    add x0, x0, Lrt_erecv_args@PAGEOFF
5:  mov x1, x21
    bl _bit_die

_bit_sock_close:                    // x0 = conn/server
    b _close

_bit_shquote:                       // x0 = строка -> 'строка' с экранированием для shell
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _strlen
    lsl x1, x0, #2
    add x0, x1, #3
    bl _bit_alloc
    mov x20, x0
    mov x21, x19
    mov x22, x20
    mov w2, #39
    strb w2, [x22], #1
1:  ldrb w2, [x21], #1
    cbz w2, 3f
    cmp w2, #39
    b.ne 2f
    mov w3, #39
    strb w3, [x22], #1
    mov w3, #92
    strb w3, [x22], #1
    mov w3, #39
    strb w3, [x22], #1
    mov w3, #39
    strb w3, [x22], #1
    b 1b
2:  strb w2, [x22], #1
    b 1b
3:  mov w2, #39
    strb w2, [x22], #1
    strb wzr, [x22]
    mov x0, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_spawn_capture:                 // x0 = argv (char**, NULL-терм), x1 = строка -> вывод stdout
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x0, #0
    bl _fflush
    mov x0, sp
    bl _pipe
    cmp w0, #0
    b.lt 9f
    bl _fork
    cmp x0, #0
    b.lt 8f
    b.ne 2f
    ldr w0, [sp, #4]
    mov w1, #1
    bl _dup2
    ldr w0, [sp]
    bl _close
    ldr w0, [sp, #4]
    bl _close
    ldr x0, [x19]
    mov x1, x19
    bl _execvp
    mov w0, #127
    bl _exit
2:  mov x21, x0
    ldr w0, [sp, #4]
    bl _close
    mov x0, #4096
    bl _bit_alloc
    mov x22, x0
    mov x23, #4096
    mov x24, #0
3:  add x0, x24, #1
    cmp x0, x23
    b.lo 4f
    lsl x23, x23, #1
    mov x0, x22
    mov x1, x23
    bl _realloc
    cbz x0, _bit_oom
    mov x22, x0
4:  ldr w0, [sp]
    add x1, x22, x24
    sub x2, x23, x24
    sub x2, x2, #1
    bl _read
    cmp x0, #0
    b.le 5f
    add x24, x24, x0
    b 3b
5:  ldr w0, [sp]
    bl _close
    mov x0, x21
    add x1, sp, #8
    mov x2, #0
    bl _waitpid
    ldr w0, [sp, #8]
    bl _bit_wstatus
    cbz x24, 6f
    sub x0, x24, #1
    ldrb w1, [x22, x0]
    cmp w1, #10
    b.ne 6f
    sub x24, x24, #1
6:  strb wzr, [x22, x24]
    mov x0, x22
    add sp, sp, #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  ldr w0, [sp]
    bl _close
    ldr w0, [sp, #4]
    bl _close
9:  adrp x0, Lrt_erun@PAGE
    add x0, x0, Lrt_erun@PAGEOFF
    mov x1, x20
    bl _bit_die

_bit_compiler_run_direct:                  // argv array -> status, preserving Ctrl+C cleanup
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #16
    ldr x9, [x0, #8]
    cbz x9, 8f
    bl _bit_mas_argv
    mov x20, x0
    mov w0, #2
    mov x1, #1                    // SIG_IGN in the compiler
    bl _signal
    cmn x0, #1
    b.eq 7f
    mov x21, x0
    mov w0, #3
    mov x1, #1
    bl _signal
    cmn x0, #1
    b.eq 6f
    mov x22, x0
    mov x0, #0
    bl _fflush
    bl _fork
    cmp w0, #0
    b.lt 5f
    b.ne 2f
    mov w0, #2
    mov x1, x21
    bl _signal
    mov w0, #3
    mov x1, x22
    bl _signal
    ldr x0, [x20]
    mov x1, x20
    bl _execvp
    mov w0, #127
    bl _exit
2:  sxtw x23, w0
3:  mov x0, x23
    mov x1, sp
    mov x2, #0
    bl _waitpid
    cmp w0, #0
    b.ge 4f
    bl ___error
    ldr w0, [x0]
    cmp w0, #4                    // EINTR
    b.eq 3b
5:  mov w0, #-1
    bl _bit_wstatus
    mov x24, x0
    b 9f
4:  ldr w0, [sp]
    bl _bit_wstatus
    mov x24, x0
9:  mov w0, #3
    mov x1, x22
    bl _signal
    mov w0, #2
    mov x1, x21
    bl _signal
    mov x0, x20
    bl _free
    mov x0, x24
    b 10f
6:  mov w0, #2
    mov x1, x21
    bl _signal
7:  mov x0, x20
    bl _free
8:  mov w0, #-1
    bl _bit_wstatus
10: add sp, sp, #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_spawn_status:                  // x0 = argv, x1 = тихо(0/1), x2 = строка -> код выхода
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, #0
    bl _fflush
    bl _fork
    cmp x0, #0
    b.lt 9f
    b.ne 2f
    cbz x20, 1f
    adrp x0, Lrt_devnull@PAGE
    add x0, x0, Lrt_devnull@PAGEOFF
    mov w1, #1
    mov w2, #0
    bl _open
    cmp w0, #0
    b.lt 1f
    mov x22, x0
    mov x0, x22
    mov w1, #1
    bl _dup2
    mov x0, x22
    mov w1, #2
    bl _dup2
1:  ldr x0, [x19]
    mov x1, x19
    bl _execvp
    mov w0, #127
    bl _exit
2:  mov x1, sp
    mov x2, #0
    bl _waitpid
    ldr w0, [sp]
    bl _bit_wstatus
    add sp, sp, #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_erun@PAGE
    add x0, x0, Lrt_erun@PAGEOFF
    mov x1, x21
    bl _bit_die

_bit_resolve:                       // x0 = имя хоста, x1 = строка -> IP-адрес строкой
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x20, x1
    bl _gethostbyname
    cbz x0, 9f
    ldr x1, [x0, #24]
    ldr x1, [x1]
    mov x19, x1
    mov x0, #32
    bl _bit_alloc
    mov x2, x0
    mov w0, #2
    mov x1, x19
    mov x3, #32
    bl _inet_ntop
    cbz x0, 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_edns@PAGE
    add x0, x0, Lrt_edns@PAGEOFF
    mov x1, x20
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b _bit_die

_bit_ping_clock:                    // monotonic milliseconds, -1 on failure
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #16
    mov w0, #6                      // CLOCK_MONOTONIC on Darwin
    mov x1, sp
    bl _clock_gettime
    cbnz w0, 1f
    ldr x0, [sp]
    mov x1, #1000
    mul x0, x0, x1
    ldr x1, [sp, #8]
    mov x2, #0x4240
    movk x2, #15, lsl #16
    udiv x1, x1, x2
    add x0, x0, x1
    b 2f
1:  mov x0, #-1
2:  add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

_bit_ping:                          // host -> ICMP echo reply, without a subprocess
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #336
    mov x19, #-1                    // socket
    mov x20, #0                     // addrinfo list
    cbz x0, 9f
    ldrb w9, [x0]
    cbz w9, 9f
    stp xzr, xzr, [sp]
    stp xzr, xzr, [sp, #16]
    stp xzr, xzr, [sp, #32]
    mov w9, #2                      // SOCK_DGRAM, any IP family
    str w9, [sp, #8]
    mov x1, #0
    mov x2, sp
    add x3, sp, #48
    bl _getaddrinfo
    cbnz w0, 9f
    ldr x20, [sp, #48]
    cbz x20, 9f
    mov x21, x20
11: ldr w9, [x21, #4]               // ai_family
    cmp w9, #2
    b.eq 12f
    cmp w9, #30                     // AF_INET6 on Darwin
    b.eq 12f
    ldr x21, [x21, #40]
    cbnz x21, 11b
    b 9f
12: str w9, [sp, #4]                // retain family after freeaddrinfo
    ldr w22, [x21, #16]             // ai_addrlen
    ldr x21, [x21, #32]             // ai_addr on Darwin
    cbz x21, 9f
    mov w0, w9
    mov w1, #2                      // SOCK_DGRAM
    mov w2, #1                      // IPPROTO_ICMP
    cmp w9, #2
    b.eq 13f
    mov w2, #58                     // IPPROTO_ICMPV6
13: bl _socket
    tbnz w0, #31, 9f
    mov w19, w0
    mov x1, x21
    mov w2, w22
    bl _connect
    mov w21, w0
    mov x0, x20
    bl _freeaddrinfo
    mov x20, #0
    cbnz w21, 9f
    // Echo request: type 8, code 0, checksum f135, id 0, sequence 5162,
    // and payload "bit-ping". The OS supplies the socket's ICMP identifier.
    movz x9, #0x0008
    movk x9, #0x35f1, lsl #16
    movk x9, #0x6251, lsl #48
    ldr w10, [sp, #4]
    cmp w10, #2
    b.eq 14f
    movz x9, #0x0080                // ICMPv6 echo, checksum supplied by OS
    movk x9, #0x6251, lsl #48
14: str x9, [sp, #56]
    movz x9, #0x6962
    movk x9, #0x2d74, lsl #16
    movk x9, #0x6970, lsl #32
    movk x9, #0x676e, lsl #48
    str x9, [sp, #64]
    mov w0, w19
    add x1, sp, #56
    mov w2, #16
    mov w3, #0
    bl _send
    cmp x0, #16
    b.ne 9f
    bl _bit_ping_clock
    tbnz x0, #63, 9f
    add x22, x0, #1000              // one-second deadline
    mov x21, #1000
1:  str w19, [sp, #72]
    mov w9, #1                      // POLLIN; clear revents
    str w9, [sp, #76]
    add x0, sp, #72
    mov w1, #1
    mov x2, x21
    bl _poll
    cbz w0, 9f
    tbnz w0, #31, 6f
    mov w0, w19
    add x1, sp, #80
    mov w2, #256
    mov w3, #0
    bl _recv
    tbnz x0, #63, 6f
    cmp x0, #16
    b.lt 7f
    mov x10, #0
    ldrb w9, [sp, #80]
    lsr w11, w9, #4
    cmp w11, #4
    b.ne 2f
    and x10, x9, #15                // Darwin includes IPv4 header
    lsl x10, x10, #2
    cmp x10, #20
    b.lo 7f
2:  add x11, x10, #16
    cmp x0, x11
    b.lo 7f
    add x11, sp, #80
    add x11, x11, x10
    ldrb w9, [x11]
    ldrb w10, [x11, #1]
    cbnz w10, 7f                    // code must be zero
    ldr w10, [sp, #4]
    cmp w10, #2
    b.ne 15f
    cbnz w9, 7f                     // ICMP echo reply type 0
    b 16f
15: cmp w9, #129                    // ICMPv6 echo reply type 129
    b.ne 7f
16: ldrh w9, [x11, #6]
    mov w10, #0x6251                // network bytes 51 62
    cmp w9, w10
    b.ne 7f
    ldr x9, [x11, #8]
    movz x10, #0x6962
    movk x10, #0x2d74, lsl #16
    movk x10, #0x6970, lsl #32
    movk x10, #0x676e, lsl #48
    cmp x9, x10
    b.ne 7f
    mov x21, #1
    b 8f
6:  bl ___error
    ldr w0, [x0]
    cmp w0, #4                      // EINTR
    b.ne 9f
7:  bl _bit_ping_clock
    tbnz x0, #63, 9f
    subs x21, x22, x0
    b.gt 1b
9:  mov x21, #0
8:  cmn w19, #1
    b.eq 3f
    mov w0, w19
    bl _close
3:  cbz x20, 4f
    mov x0, x20
    bl _freeaddrinfo
4:  mov x0, x21
    add sp, sp, #336
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_str_num:                       // x0 = строка -> число (десятичное)
    mov x1, x0
    mov x3, #0
1:  ldrb w2, [x1]
    cmp w2, #32
    b.ne 2f
    add x1, x1, #1
    b 1b
2:  cmp w2, #45
    b.ne 3f
    mov x3, #1
    add x1, x1, #1
3:  mov x0, #0
4:  ldrb w2, [x1]
    sub w4, w2, #48
    cmp w4, #9
    b.hi 5f
    mov x5, #10
    mul x0, x0, x5
    add x0, x0, x4
    add x1, x1, #1
    b 4b
5:  cbz x3, 6f
    neg x0, x0
6:  ret

_bit_str_num_checked:               // x0 = string, x1 = source line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov x20, x1
    bl ___error
    mov x21, x0
    str wzr, [x21]
    mov x0, x19
    mov x1, sp
    mov w2, #10
    bl _strtoll
    mov x22, x0
    ldr w0, [x21]
    cbnz w0, 9f
    ldr x1, [sp]
    cmp x1, x19
    b.eq 9f
1:  ldrb w0, [x1], #1
    cbz w0, 2f
    cmp w0, #32
    b.eq 1b
    sub w0, w0, #9
    cmp w0, #4
    b.ls 1b
    b 9f
2:  mov x0, x22
    add sp, sp, #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_badnum@PAGE
    add x0, x0, Lrt_badnum@PAGEOFF
    mov x1, x20
    bl _bit_die

_bit_str_lines:                     // x0 = строка -> mas строк (по переводу строки)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    bl _strlen
    mov x21, x0
    add x0, x0, #1
    bl _bit_alloc
    mov x20, x0
    mov x0, x20
    mov x1, x19
    add x2, x21, #1
    bl _memcpy
    mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x22, x0
    mov x19, x20
    mov x21, x20
1:  ldrb w2, [x19]
    cbz w2, 3f
    cmp w2, #10
    b.ne 2f
    strb wzr, [x19]
    mov x0, x22
    mov x1, x21
    mov x2, #0
    bl _bit_mas_add
    add x19, x19, #1
    mov x21, x19
    b 1b
2:  add x19, x19, #1
    b 1b
3:  mov x0, x22
    mov x1, x21
    mov x2, #0
    bl _bit_mas_add
    mov x0, x22
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_os_host:                       // -> имя компьютера
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x0, #256
    bl _bit_alloc
    mov x19, x0
    mov x0, x19
    mov x1, #256
    bl _gethostname
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_os_user:                       // -> имя пользователя
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    adrp x0, Lrt_userenv@PAGE
    add x0, x0, Lrt_userenv@PAGEOFF
    bl _getenv
    cbnz x0, 1f
    adrp x0, Lrt_empty@PAGE
    add x0, x0, Lrt_empty@PAGEOFF
1:  ldp x29, x30, [sp], #16
    ret

_bit_os_clock:                      // x0 = source line -> monotonic milliseconds
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    sub sp, sp, #16
    mov x19, x0
    mov w0, #6                       // CLOCK_MONOTONIC on Darwin
    mov x1, sp
    bl _clock_gettime
    cbnz w0, 9f
    ldr x0, [sp]
    mov x1, #1000
    mul x0, x0, x1
    ldr x1, [sp, #8]
    mov x2, #0x4240
    movk x2, #15, lsl #16
    udiv x1, x1, x2
    add x0, x0, x1
    add sp, sp, #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_eclock@PAGE
    add x0, x0, Lrt_eclock@PAGEOFF
    mov x1, x19
    bl _bit_die

_bit_os_now:                        // -> время (секунды с 1970)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    mov x0, #0
    bl _time
    ldp x29, x30, [sp], #16
    ret

_bit_os_cpus:                       // source line -> online logical processors
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    mov x0, #58                    // Darwin _SC_NPROCESSORS_ONLN
    bl _sysconf
    cmp x0, #1
    b.lt 9f
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  adrp x0, Lrt_ecpus@PAGE
    add x0, x0, Lrt_ecpus@PAGEOFF
    mov x1, x19
    bl _bit_die

_bit_procs_add:                    // array, pid, name, source line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x0, x20
    bl _bit_num_str
    mov x23, x0
    adrp x1, Lrt_pspc@PAGE
    add x1, x1, Lrt_pspc@PAGEOFF
    bl _bit_cat
    mov x24, x0
    mov x0, x23
    bl _free
    mov x0, x24
    mov x1, x21
    bl _bit_cat
    mov x23, x0
    mov x0, x24
    bl _free
    mov x0, x19
    mov x1, x23
    mov x2, x22
    bl _bit_mas_add
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_procs_finish:                 // array -> joined string; free temporary entries
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    adrp x1, Lrt_pnl@PAGE
    add x1, x1, Lrt_pnl@PAGEOFF
    bl _bit_mas_join
    mov x20, x0
    mov x21, #0
1:  ldr x9, [x19, #8]
    cmp x21, x9
    b.ge 2f
    ldr x9, [x19]
    ldr x0, [x9, x21, lsl #3]
    bl _free
    add x21, x21, #1
    b 1b
2:  ldr x0, [x19]
    bl _free
    mov x0, x19
    bl _free
    mov x0, x20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_os_procs:                     // source line -> PID and process name per line
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    sub sp, sp, #256
    mov x19, x0
    mov x20, #4096
    mov x0, x20
    bl _bit_alloc
    mov x21, x0
1:  mov x0, x21
    mov x1, x20
    bl _proc_listallpids
    cmp w0, #0
    b.lt 8f
    sxtw x22, w0
    lsl x9, x22, #2
    cmp x9, x20
    b.lt 2f
    mov x9, #16777216
    cmp x20, x9
    b.hs 8f
    lsl x20, x20, #1
    mov x0, x21
    mov x1, x20
    bl _realloc
    cbz x0, _bit_oom
    mov x21, x0
    b 1b
2:  mov x0, #-1
    mov x1, #0
    bl _bit_mas_new
    mov x23, x0
    mov x24, #0
3:  cmp x24, x22
    b.ge 6f
    ldr w25, [x21, x24, lsl #2]
    cbz w25, 5f
    mov x0, x25
    mov x1, sp
    bl _bit_mac_pname
    cmp w0, #0
    b.le 5f
    mov x0, x23
    mov x1, x25
    mov x2, sp
    mov x3, x19
    bl _bit_procs_add
5:  add x24, x24, #1
    b 3b
6:  mov x0, x21
    bl _free
    mov x0, x23
    bl _bit_procs_finish
    add sp, sp, #256
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
8:  mov x0, x21
    bl _free
    adrp x0, Lrt_eprocs@PAGE
    add x0, x0, Lrt_eprocs@PAGEOFF
    mov x1, x19
    bl _bit_die

// ── mas >> run: программа напрямую массивом аргументов; stdout и stderr отдельно, stdin ──
_bit_mas_argv:                      // x0 = mas строк → x0 = char** (NULL в конце)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    ldr x0, [x19, #8]
    lsl x0, x0, #3
    add x0, x0, #8
    bl _bit_alloc
    ldr x1, [x19, #8]
    ldr x2, [x19]
    mov x3, #0
1:  cmp x3, x1
    b.ge 2f
    ldr x4, [x2, x3, lsl #3]
    str x4, [x0, x3, lsl #3]
    add x3, x3, #1
    b 1b
2:  str xzr, [x0, x1, lsl #3]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_buf_read:                      // w0 = fd, x1 = буфер (ptr, len, cap) → x0 = прочитано
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    ldr x2, [x20, #8]
    add x2, x2, #1
    ldr x3, [x20, #16]
    cmp x2, x3
    b.lo 1f
    lsl x3, x3, #1
    str x3, [x20, #16]
    ldr x0, [x20]
    mov x1, x3
    bl _realloc
    cbz x0, _bit_oom
    str x0, [x20]
1:  mov w0, w19
    ldr x1, [x20]
    ldr x2, [x20, #8]
    add x1, x1, x2
    ldr x3, [x20, #16]
    sub x2, x3, x2
    sub x2, x2, #1
    bl _read
    cmp x0, #0
    b.le 2f
    ldr x1, [x20, #8]
    add x1, x1, x0
    str x1, [x20, #8]
2:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

_bit_buf_finish:                    // x0 = буфер → строка (без последнего \n)
    ldr x1, [x0, #8]
    ldr x2, [x0]
    cbz x1, 1f
    sub x3, x1, #1
    ldrb w4, [x2, x3]
    cmp w4, #10
    b.ne 1f
    mov x1, x3
1:  strb wzr, [x2, x1]
    mov x0, x2
    ret

_bit_exec:                          // x0 = mas строк, x1 = stdin (или 0), x2 = строка → stdout
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #160
    mov x19, #0
    mov x20, x1
    mov x21, x2
    mov x3, #-1
    stp x3, x3, [sp]
    str x3, [sp, #16]
    ldr x3, [x0, #8]
    cbz x3, 9f
    bl _bit_mas_argv
    mov x19, x0
    mov x0, #0
    bl _fflush
    mov x0, sp
    bl _pipe
    tbnz w0, #31, 9f
    add x0, sp, #8
    bl _pipe
    tbnz w0, #31, 9f
    cbz x20, 1f
    add x0, sp, #16
    bl _pipe
    tbnz w0, #31, 9f
    ldr w0, [sp, #20]
    mov w1, #3                       // F_GETFL
    bl _fcntl
    tbnz w0, #31, 9f
    orr w2, w0, #4                   // O_NONBLOCK on Darwin
    ldr w0, [sp, #20]
    mov w1, #4                       // F_SETFL
    sub sp, sp, #16
    str w2, [sp]                     // Darwin arm64 variadic argument
    bl _fcntl
    add sp, sp, #16
    tbnz w0, #31, 9f
1:  bl _fork
    tbnz w0, #31, 9f
    cbnz w0, 3f
    ldr w0, [sp, #4]
    mov w1, #1
    bl _dup2
    ldr w0, [sp, #12]
    mov w1, #2
    bl _dup2
    cbz x20, 2f
    ldr w0, [sp, #16]
    mov w1, #0
    bl _dup2
    ldr w0, [sp, #16]
    bl _close
    ldr w0, [sp, #20]
    bl _close
2:  ldr w0, [sp]
    bl _close
    ldr w0, [sp, #4]
    bl _close
    ldr w0, [sp, #8]
    bl _close
    ldr w0, [sp, #12]
    bl _close
    ldr x0, [x19]
    mov x1, x19
    bl _execvp
    mov w0, #127
    bl _exit
3:  str w0, [sp, #24]
    mov x0, x19
    bl _free
    ldr w0, [sp, #4]
    bl _close
    ldr w0, [sp, #12]
    bl _close
    mov w0, #-1
    str w0, [sp, #144]
    mov x0, #2
    str x0, [sp, #104]
    cbz x20, 5f
    ldr w0, [sp, #16]
    bl _close
    mov x0, x20
    bl _strlen
    mov x22, x0
    mov x23, x20
    cbz x22, 6f
    mov x0, #13
    mov x1, #1                       // SIG_IGN
    bl _signal
    str x0, [sp, #112]
    ldr w0, [sp, #20]
    str w0, [sp, #144]
    mov w0, #4                       // POLLOUT
    str w0, [sp, #148]
    mov x0, #3
    str x0, [sp, #104]
    b 5f
6:  ldr w0, [sp, #20]
    bl _close
5:  mov x0, #4096
    bl _bit_alloc
    str x0, [sp, #48]
    str xzr, [sp, #56]
    mov x1, #4096
    str x1, [sp, #64]
    mov x0, #4096
    bl _bit_alloc
    str x0, [sp, #72]
    str xzr, [sp, #80]
    mov x1, #4096
    str x1, [sp, #88]
    ldr w0, [sp]
    str w0, [sp, #128]
    mov w1, #1
    str w1, [sp, #132]
    ldr w0, [sp, #8]
    str w0, [sp, #136]
    str w1, [sp, #140]
7:  ldr x1, [sp, #104]
    cbz x1, 8f
    add x0, sp, #128
    mov x1, #3
    mov w2, #-1
    bl _poll
    tbnz w0, #31, 7b
    ldr w0, [sp, #128]
    tbnz w0, #31, 71f
    ldrh w1, [sp, #134]
    cbz w1, 71f
    add x1, sp, #48
    bl _bit_buf_read
    cmp x0, #0
    b.gt 71f
    ldr w0, [sp, #128]
    bl _close
    mov w0, #-1
    str w0, [sp, #128]
    ldr x1, [sp, #104]
    sub x1, x1, #1
    str x1, [sp, #104]
71: ldr w0, [sp, #136]
    tbnz w0, #31, 72f
    ldrh w1, [sp, #142]
    cbz w1, 72f
    add x1, sp, #72
    bl _bit_buf_read
    cmp x0, #0
    b.gt 72f
    ldr w0, [sp, #136]
    bl _close
    mov w0, #-1
    str w0, [sp, #136]
    ldr x1, [sp, #104]
    sub x1, x1, #1
    str x1, [sp, #104]
    b 72f
72: ldr w0, [sp, #144]
    tbnz w0, #31, 7b
    ldrh w1, [sp, #150]
    cbz w1, 7b
    mov x1, x23
    mov x2, #65536
    cmp x22, x2
    csel x2, x22, x2, lo
    bl _write
    cmp x0, #0
    b.gt 73f
    bl ___error
    ldr w0, [x0]
    cmp w0, #4                       // EINTR
    b.eq 7b
    cmp w0, #35                      // EAGAIN on Darwin
    b.eq 7b
    b 74f
73: add x23, x23, x0
    subs x22, x22, x0
    b.ne 7b
74: ldr w0, [sp, #144]
    bl _close
    mov w0, #-1
    str w0, [sp, #144]
    mov x0, #13
    ldr x1, [sp, #112]
    bl _signal
    ldr x1, [sp, #104]
    sub x1, x1, #1
    str x1, [sp, #104]
    b 7b
8:  ldr w0, [sp, #24]
    add x1, sp, #96
    mov w2, #0
    bl _waitpid
    tbnz w0, #31, 81f
    ldr w0, [sp, #96]
    bl _bit_wstatus
    b 82f
81: bl ___error
    ldr w0, [x0]
    cmp w0, #4                       // EINTR
    b.eq 8b
    mov x0, #127
    adrp x1, Lrt_status@PAGE
    str x0, [x1, Lrt_status@PAGEOFF]
82: adrp x1, Lrt_stderr@PAGE
    ldr x0, [x1, Lrt_stderr@PAGEOFF]
    bl _free
    add x0, sp, #72
    bl _bit_buf_finish
    adrp x1, Lrt_stderr@PAGE
    str x0, [x1, Lrt_stderr@PAGEOFF]
    add x0, sp, #48
    bl _bit_buf_finish
    add sp, sp, #160
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  mov x0, x19
    bl _free
    mov x22, #0
91: ldr w0, [sp, x22]
    tbnz w0, #31, 92f
    bl _close
92: add x22, x22, #4
    cmp x22, #24
    b.ne 91b
    adrp x0, Lrt_erun@PAGE
    add x0, x0, Lrt_erun@PAGEOFF
    mov x1, x21
    bl _bit_die

// BEGIN GENERATED COMPILER CAPTURE
_bit_compiler_capture_direct:                          // x0 = mas строк, x1 = stdin (или 0), x2 = строка → stdout
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    sub sp, sp, #160
    mov x19, #0
    mov x20, x1
    mov x21, x2
    mov x3, #-1
    stp x3, x3, [sp]
    str x3, [sp, #16]
    ldr x3, [x0, #8]
    cbz x3, 9f
    bl _bit_mas_argv
    mov x19, x0
    mov x0, #0
    bl _fflush
    mov x0, sp
    bl _pipe
    tbnz w0, #31, 9f
    add x0, sp, #8
    bl _pipe
    tbnz w0, #31, 9f
    cbz x20, 1f
    add x0, sp, #16
    bl _pipe
    tbnz w0, #31, 9f
    ldr w0, [sp, #20]
    mov w1, #3                       // F_GETFL
    bl _fcntl
    tbnz w0, #31, 9f
    orr w2, w0, #4                   // O_NONBLOCK on Darwin
    ldr w0, [sp, #20]
    mov w1, #4                       // F_SETFL
    sub sp, sp, #16
    str w2, [sp]                     // Darwin arm64 variadic argument
    bl _fcntl
    add sp, sp, #16
    tbnz w0, #31, 9f
1:  bl _fork
    tbnz w0, #31, 9f
    cbnz w0, 3f
    ldr w0, [sp, #4]
    mov w1, #1
    bl _dup2
    ldr w0, [sp, #12]
    mov w1, #2
    bl _dup2
    cbz x20, 2f
    ldr w0, [sp, #16]
    mov w1, #0
    bl _dup2
    ldr w0, [sp, #16]
    bl _close
    ldr w0, [sp, #20]
    bl _close
2:  ldr w0, [sp]
    bl _close
    ldr w0, [sp, #4]
    bl _close
    ldr w0, [sp, #8]
    bl _close
    ldr w0, [sp, #12]
    bl _close
    ldr x0, [x19]
    mov x1, x19
    bl _execv
    mov w0, #127
    bl _exit
3:  str w0, [sp, #24]
    mov x0, x19
    bl _free
    ldr w0, [sp, #4]
    bl _close
    ldr w0, [sp, #12]
    bl _close
    mov w0, #-1
    str w0, [sp, #144]
    mov x0, #2
    str x0, [sp, #104]
    cbz x20, 5f
    ldr w0, [sp, #16]
    bl _close
    mov x0, x20
    bl _strlen
    mov x22, x0
    mov x23, x20
    cbz x22, 6f
    mov x0, #13
    mov x1, #1                       // SIG_IGN
    bl _signal
    str x0, [sp, #112]
    ldr w0, [sp, #20]
    str w0, [sp, #144]
    mov w0, #4                       // POLLOUT
    str w0, [sp, #148]
    mov x0, #3
    str x0, [sp, #104]
    b 5f
6:  ldr w0, [sp, #20]
    bl _close
5:  mov x0, #4096
    bl _bit_alloc
    str x0, [sp, #48]
    str xzr, [sp, #56]
    mov x1, #4096
    str x1, [sp, #64]
    mov x0, #4096
    bl _bit_alloc
    str x0, [sp, #72]
    str xzr, [sp, #80]
    mov x1, #4096
    str x1, [sp, #88]
    ldr w0, [sp]
    str w0, [sp, #128]
    mov w1, #1
    str w1, [sp, #132]
    ldr w0, [sp, #8]
    str w0, [sp, #136]
    str w1, [sp, #140]
7:  ldr x1, [sp, #104]
    cbz x1, 8f
    add x0, sp, #128
    mov x1, #3
    mov w2, #-1
    bl _poll
    tbnz w0, #31, 7b
    ldr w0, [sp, #128]
    tbnz w0, #31, 71f
    ldrh w1, [sp, #134]
    cbz w1, 71f
    add x1, sp, #48
    bl _bit_buf_read
    cmp x0, #0
    b.gt 71f
    ldr w0, [sp, #128]
    bl _close
    mov w0, #-1
    str w0, [sp, #128]
    ldr x1, [sp, #104]
    sub x1, x1, #1
    str x1, [sp, #104]
71: ldr w0, [sp, #136]
    tbnz w0, #31, 72f
    ldrh w1, [sp, #142]
    cbz w1, 72f
    add x1, sp, #72
    bl _bit_buf_read
    cmp x0, #0
    b.gt 72f
    ldr w0, [sp, #136]
    bl _close
    mov w0, #-1
    str w0, [sp, #136]
    ldr x1, [sp, #104]
    sub x1, x1, #1
    str x1, [sp, #104]
    b 72f
72: ldr w0, [sp, #144]
    tbnz w0, #31, 7b
    ldrh w1, [sp, #150]
    cbz w1, 7b
    mov x1, x23
    mov x2, #65536
    cmp x22, x2
    csel x2, x22, x2, lo
    bl _write
    cmp x0, #0
    b.gt 73f
    bl ___error
    ldr w0, [x0]
    cmp w0, #4                       // EINTR
    b.eq 7b
    cmp w0, #35                      // EAGAIN on Darwin
    b.eq 7b
    b 74f
73: add x23, x23, x0
    subs x22, x22, x0
    b.ne 7b
74: ldr w0, [sp, #144]
    bl _close
    mov w0, #-1
    str w0, [sp, #144]
    mov x0, #13
    ldr x1, [sp, #112]
    bl _signal
    ldr x1, [sp, #104]
    sub x1, x1, #1
    str x1, [sp, #104]
    b 7b
8:  ldr w0, [sp, #24]
    add x1, sp, #96
    mov w2, #0
    bl _waitpid
    tbnz w0, #31, 81f
    ldr w0, [sp, #96]
    bl _bit_wstatus
    b 82f
81: bl ___error
    ldr w0, [x0]
    cmp w0, #4                       // EINTR
    b.eq 8b
    mov x0, #127
    adrp x1, Lrt_status@PAGE
    str x0, [x1, Lrt_status@PAGEOFF]
82: adrp x1, Lrt_stderr@PAGE
    ldr x0, [x1, Lrt_stderr@PAGEOFF]
    bl _free
    add x0, sp, #72
    bl _bit_buf_finish
    adrp x1, Lrt_stderr@PAGE
    str x0, [x1, Lrt_stderr@PAGEOFF]
    add x0, sp, #48
    bl _bit_buf_finish
    add sp, sp, #160
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
9:  mov x0, x19
    bl _free
    mov x22, #0
91: ldr w0, [sp, x22]
    tbnz w0, #31, 92f
    bl _close
92: add x22, x22, #4
    cmp x22, #24
    b.ne 91b
    adrp x0, Lrt_erun@PAGE
    add x0, x0, Lrt_erun@PAGEOFF
    mov x1, x21
    bl _bit_die

// END GENERATED COMPILER CAPTURE

_bit_term_stderr:                   // → копия stderr последнего mas >> run ("" если не было)
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    stp x19, x20, [sp, #-16]!
    adrp x1, Lrt_stderr@PAGE
    ldr x19, [x1, Lrt_stderr@PAGEOFF]
    cbnz x19, 1f
    mov x0, #1
    bl _bit_alloc
    strb wzr, [x0]
    b 2f
1:  mov x0, x19
    bl _strlen
    mov x1, x0
    mov x0, x19
    bl _bit_substr
2:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section __DATA,__data
.p2align 3
Lrt_mas_registry: .zero 524288
Lrt_str_registry: .quad 0
Lrt_str_low: .quad -1
Lrt_str_high: .quad 0
Lrt_argc: .quad 0
Lrt_argv: .quad 0
Lrt_status: .quad 0
Lrt_random_state: .quad 0
Lrt_random_ready: .quad 0
.p2align 2
Lrt_signalled: .long 0
Lrt_ready: .byte 0
.p2align 3
Lrt_tkey: .quad 0
Lrt_thread_list: .quad 0
Lrt_thread_next: .quad 1
.p2align 3
Lrt_slock: .zero 80
Lrt_recover: .quad 0
Lrt_owned: .quad 0
Lrt_errmsg: .quad 0
Lrt_errline: .quad 0
Lrt_errcode: .quad 0
Lrt_stderr: .quad 0
.p2align 4
.section __TEXT,__text,regular,pure_instructions
.p2align 2

.section __TEXT,__cstring,cstring_literals
Lrt_eclock: .asciz "cannot get monotonic time"
Lrt_elisten_addr: .asciz "listen: invalid IPv4 address"
Lrt_peer_colon: .asciz ":"
Lrt_epeer: .asciz "cannot get the peer address"
Lrt_curl: .asciz "curl"
Lrt_sS: .asciz "-sS"
Lrt_L: .asciz "-L"
Lrt_ddp: .asciz "--"
Lrt_d: .asciz "-d"
Lrt_o: .asciz "-o"
Lrt_pingp: .asciz "ping"
Lrt_pingc: .asciz "-c"
Lrt_devnull: .asciz "/dev/null"
Lrt_userenv: .asciz "USER"
Lrt_ecpus: .asciz "os >> cpus: cannot determine processor count"
Lrt_pspc: .asciz " "
Lrt_pnl: .asciz "\012"
Lrt_eprocs: .asciz "os >> procs: cannot list processes"
Lrt_edns: .asciz "cannot resolve the host address"
Lrt_pingcmd: .asciz "ping -c 1 "
Lrt_quiet: .asciz " >/dev/null 2>&1"
Lrt_curlget: .asciz "curl -sS -L -- "
Lrt_curlpost: .asciz "curl -sS -L -d "
Lrt_curlout: .asciz "curl -sS -L -o "
Lrt_dashdash: .asciz " -- "
Lrt_enet: .asciz "cannot connect"
Lrt_econn_timeout: .asciz "connection timed out"
Lrt_econn_args: .asciz "connect: timeout from 0 to 2147483647 ms"
Lrt_elisten: .asciz "cannot open the port"
Lrt_eaccept: .asciz "error accepting a connection"
Lrt_esend: .asciz "send error"
Lrt_erecv: .asciz "receive error"
Lrt_e8: .asciz "bytes has no 8 bytes at this offset"
Lrt_vmps: .asciz "vm.pagesize"
Lrt_hex: .asciz "0123456789abcdef"
Lrt_ovf: .asciz "num overflow — the number does not fit"
Lrt_echunk: .asciz "offset and size must not be negative"
Lrt_erecv_timeout: .asciz "recv timed out"
Lrt_erecv_args: .asciz "recv: size 1..2147483647, wait 0..2147483647 ms"
Lrt_wb: .asciz "wb"
Lrt_copy_suffix: .asciz ".bit-copy-XXXXXX"
Lrt_badnum: .asciz "invalid num: expected a decimal integer in range"
Lrt_random_bounds: .asciz "random: expected minimum <= maximum"
Lrt_random_entropy: .asciz "random: cannot read system entropy"
Lrt_gp: .asciz "%.*g"
Lrt_fp: .asciz "%.*f"
Lrt_ecode_empty: .asciz "code: empty string"
Lrt_echar_range: .asciz "char: character code from 0 to 1114111"
Lrt_elock: .asciz "lock operation failed"
Lrt_ewait_thread: .asciz "thread wait failed"
Lrt_esignal: .asciz "cannot install the signal handler"
Lrt_ethread: .asciz "cannot create a thread"
Lrt_epad_width: .asciz "pad: width from 0 to 1000000"
Lrt_epad_count: .asciz "repeat: count from 0 to 100000000"
Lrt_ehex_width: .asciz "hex: width from 0 to 64"
Lrt_efixed_places: .asciz "fixed: digits from 0 to 17"
Lrt_eread: .asciz "cannot read file: "
Lrt_enotfile: .asciz "not a file: "
Lrt_enotdir: .asciz "not a folder: "
Lrt_die: .asciz "\012Runtime error (line %lld): %s\012"
Lrt_oom: .asciz "out of memory"
Lrt_full: .asciz "the array is full — it already holds as many elements as its limit"
Lrt_eof: .asciz "input ended while the program was waiting for a value"
Lrt_lld: .asciz "%lld"
Lrt_g: .asciz "%.15g"
Lrt_decch: .asciz ".eni"
Lrt_dot0: .asciz ".0"
Lrt_true: .asciz "true"
Lrt_false: .asciz "false"
Lrt_da: .asciz "yes"
Lrt_net: .asciz "no"
Lrt_1: .asciz "1"
Lrt_0: .asciz "0"
Lrt_lpar: .asciz "("
Lrt_rpar: .asciz ")"
Lrt_comma: .asciz ", "
Lrt_numr: .asciz "a whole number from %lld to %lld is needed, try again: "
Lrt_num: .asciz "a whole number is needed, try again: "
Lrt_decr: .asciz "a number from %g to %g is needed, try again: "
Lrt_dec: .asciz "a number is needed, try again: "
Lrt_boolm: .asciz "true or false (yes/no) is needed, try again: "
Lrt_rb: .asciz "rb"
Lrt_w: .asciz "w"
Lrt_a: .asciz "a"
Lrt_r: .asciz "r"
Lrt_empty: .asciz ""

Lrt_ermroot: .asciz "remove_all: cannot remove the root, an empty path, . or ..: "
Lrt_ermtree: .asciz "cannot remove the folder with its contents: "
Lrt_remove_home: .asciz "HOME"
Lrt_ermhome: .asciz "remove_all: cannot remove the home folder: "
Lrt_permchars: .asciz "rwxrwxrwx"
Lrt_epermissions: .asciz "permissions: exactly 9 characters, rwx in their places or -"
Lrt_epermread: .asciz "cannot read permissions: "
Lrt_epermwrite: .asciz "cannot change permissions: "

Lrt_etmp: .asciz "cannot create temporary directory"
Lrt_ecwd: .asciz "cannot get the current folder"
Lrt_ego: .asciz "cannot change folder: "
Lrt_eenv: .asciz "cannot set the environment variable: "
Lrt_slash: .asciz "/"
Lrt_msh: .asciz "sh"
Lrt_mdashc: .asciz "-c"
Lrt_mbinsh: .asciz "/bin/sh"
Lrt_mespawn: .asciz "cannot start: "
Lrt_mekill: .asciz "cannot stop process "
Lrt_cls: .asciz "\033[2J\033[H"
Lrt_fmt_s: .asciz "%s"
Lrt_memsize: .asciz "hw.memsize"
Lrt_eopen: .asciz "cannot open file: "
Lrt_ewrite: .asciz "cannot write to file: "
Lrt_erm: .asciz "cannot delete: "
Lrt_emv: .asciz "cannot move: "
Lrt_emk: .asciz "cannot create folder: "
Lrt_edir: .asciz "cannot open folder: "
Lrt_erun: .asciz "cannot run command: "
.section __TEXT,__text,regular,pure_instructions

// BEGIN GENERATED MACOS HTTP BRIDGE
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_fetch                      ; -- Begin function bit_fetch
	.p2align	2
_bit_fetch:                             ; @bit_fetch
; %bb.0:
	mov	x3, x1
	mov	x1, #0                          ; =0x0
	mov	x2, #0                          ; =0x0
	mov	x4, #0                          ; =0x0
	mov	x5, #0                          ; =0x0
	b	_http_request
                                        ; -- End function
	.p2align	2                               ; -- Begin function http_request
_http_request:                          ; @http_request
; %bb.0:
	sub	sp, sp, #192
	stp	x28, x27, [sp, #96]             ; 16-byte Folded Spill
	stp	x26, x25, [sp, #112]            ; 16-byte Folded Spill
	stp	x24, x23, [sp, #128]            ; 16-byte Folded Spill
	stp	x22, x21, [sp, #144]            ; 16-byte Folded Spill
	stp	x20, x19, [sp, #160]            ; 16-byte Folded Spill
	stp	x29, x30, [sp, #176]            ; 16-byte Folded Spill
	add	x29, sp, #176
	mov	x26, x5
	stp	x3, x4, [sp, #16]               ; 16-byte Folded Spill
	mov	x23, x2
	mov	x24, x1
	mov	x27, x0
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [sp, #64]
	stp	q0, q0, [sp, #32]
	str	x4, [sp, #64]
Lloh0:
	adrp	x1, l_.str.3@PAGE
Lloh1:
	add	x1, x1, l_.str.3@PAGEOFF
	mov	w19, #8                         ; =0x8
	mov	w2, #8                          ; =0x8
	bl	_strncasecmp
	cbz	w0, LBB1_2
; %bb.1:
Lloh2:
	adrp	x1, l_.str.7@PAGE
Lloh3:
	add	x1, x1, l_.str.7@PAGEOFF
	mov	w19, #7                         ; =0x7
	mov	x0, x27
	mov	w2, #7                          ; =0x7
	bl	_strncasecmp
	cbnz	w0, LBB1_23
LBB1_2:
	add	x8, x27, x19
	ldrb	w12, [x8]
	mov	w9, #1                          ; =0x1
	lsl	x9, x9, x12
                                        ; kill: def $w12 killed $w12 killed $x12 def $x12
	cmp	w12, #63
	mov	x10, #-9223372036854775807      ; =0x8000000000000001
	movk	x10, #32776, lsl #32
	and	x9, x9, x10
	ccmp	x9, #0, #4, ls
	b.ne	LBB1_23
; %bb.3:
	cmp	w12, #33
	b.hs	LBB1_10
LBB1_4:
	tst	w12, #0xff
	b.ne	LBB1_23
; %bb.5:
Lloh4:
	adrp	x0, _http_once@PAGE
Lloh5:
	add	x0, x0, _http_once@PAGEOFF
Lloh6:
	adrp	x1, _http_initialize@PAGE
Lloh7:
	add	x1, x1, _http_initialize@PAGEOFF
	bl	_pthread_once
	adrp	x8, _http_available@PAGE
	ldrb	w8, [x8, _http_available@PAGEOFF]
	tbz	w8, #0, LBB1_77
; %bb.6:
Lloh8:
	adrp	x8, _easy_init_fn@PAGE
Lloh9:
	ldr	x8, [x8, _easy_init_fn@PAGEOFF]
	blr	x8
	cbz	x0, LBB1_23
; %bb.7:
	mov	x22, x0
	cbz	x23, LBB1_26
; %bb.8:
	mov	x0, x23
	mov	w1, #47                         ; =0x2f
	bl	_strrchr
	sub	x8, x0, x23
	cmp	x0, #0
	csinc	x25, xzr, x8, eq
	cmn	x25, #18
	b.ls	LBB1_31
; %bb.9:
	mov	x21, #0                         ; =0x0
	b	LBB1_34
LBB1_10:
	mov	w9, #1                          ; =0x1
	mov	x10, #140771848093696           ; =0x800800000000
	movk	x10, #32768, lsl #48
	mov	w11, #1                         ; =0x1
	b	LBB1_12
LBB1_11:                                ;   in Loop: Header=BB1_12 Depth=1
	ldrb	w12, [x8, #1]!
	and	w13, w12, #0xff
	cmp	w13, #32
	b.ls	LBB1_4
LBB1_12:                                ; =>This Inner Loop Header: Depth=1
	mov	w25, #0                         ; =0x0
	and	w13, w12, #0xff
	cmp	w13, #92
	b.eq	LBB1_24
; %bb.13:                               ;   in Loop: Header=BB1_12 Depth=1
	cmp	w13, #127
	b.eq	LBB1_24
; %bb.14:                               ;   in Loop: Header=BB1_12 Depth=1
	and	w13, w12, #0xff
	cmp	w13, #64
	b.ne	LBB1_16
; %bb.15:                               ;   in Loop: Header=BB1_12 Depth=1
	cbnz	w11, LBB1_23
LBB1_16:                                ;   in Loop: Header=BB1_12 Depth=1
	and	x12, x12, #0xff
	lsl	x12, x9, x12
	tst	x12, x10
	csel	w12, wzr, w11, ne
	cmp	w13, #63
	csel	w11, w11, w12, hi
	cmp	w13, #37
	b.ne	LBB1_11
; %bb.17:                               ;   in Loop: Header=BB1_12 Depth=1
	ldrb	w13, [x8, #1]
	cbz	w13, LBB1_23
; %bb.18:                               ;   in Loop: Header=BB1_12 Depth=1
	ldrb	w12, [x8, #2]!
	cbz	w12, LBB1_23
; %bb.19:                               ;   in Loop: Header=BB1_12 Depth=1
	orr	w13, w13, #0x20
	sub	w14, w13, #48
	cmp	w14, #10
	b.lo	LBB1_21
; %bb.20:                               ;   in Loop: Header=BB1_12 Depth=1
	sub	w13, w13, #97
	cmp	w13, #5
	b.hi	LBB1_23
LBB1_21:                                ;   in Loop: Header=BB1_12 Depth=1
	orr	w12, w12, #0x20
	sub	w13, w12, #48
	cmp	w13, #10
	b.lo	LBB1_11
; %bb.22:                               ;   in Loop: Header=BB1_12 Depth=1
	sub	w12, w12, #97
	cmp	w12, #5
	b.ls	LBB1_11
LBB1_23:
	mov	w25, #0                         ; =0x0
LBB1_24:
	ldr	x0, [sp, #32]
	bl	_free
	ldr	x8, [sp, #24]                   ; 8-byte Folded Reload
	cbnz	x8, LBB1_72
LBB1_25:
Lloh10:
	adrp	x0, l_.str.6@PAGE
Lloh11:
	add	x0, x0, l_.str.6@PAGEOFF
	ldr	x1, [sp, #16]                   ; 8-byte Folded Reload
	bl	_bit_die
LBB1_26:
	mov	x21, #0                         ; =0x0
	mov	w19, #0                         ; =0x0
LBB1_27:
	adrp	x25, _easy_setopt_fn@PAGE
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	str	x27, [sp]
	mov	x0, x22
	mov	w1, #10002                      ; =0x2712
	blr	x8
	cbnz	w0, LBB1_35
; %bb.28:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
Lloh12:
	adrp	x9, l_.str.2@PAGE
Lloh13:
	add	x9, x9, l_.str.2@PAGEOFF
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #10018                      ; =0x2722
	blr	x8
	cbnz	w0, LBB1_35
; %bb.29:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	mov	w20, #1                         ; =0x1
	str	x20, [sp]
	mov	x0, x22
	mov	w1, #52                         ; =0x34
	blr	x8
	cbz	w0, LBB1_50
LBB1_30:
	mov	w25, #0                         ; =0x0
	b	LBB1_37
LBB1_31:
	add	x0, x25, #17
	bl	_malloc
	mov	x21, x0
	cbz	x0, LBB1_34
; %bb.32:
	mov	x0, x21
	mov	x1, x23
	mov	x2, x25
	bl	_memcpy
	add	x8, x21, x25
	strb	wzr, [x8, #16]
Lloh14:
	adrp	x9, l___const.http_request.suffix@PAGE
Lloh15:
	add	x9, x9, l___const.http_request.suffix@PAGEOFF
Lloh16:
	ldr	q0, [x9]
	str	q0, [x8]
	mov	x0, x21
	bl	_mkstemp
	mov	x28, x0
	tbnz	w0, #31, LBB1_48
; %bb.33:
Lloh17:
	adrp	x1, l_.str.1@PAGE
Lloh18:
	add	x1, x1, l_.str.1@PAGEOFF
	mov	x0, x28
	bl	_fdopen
	str	x0, [sp, #72]
	mov	w19, #1                         ; =0x1
	cbnz	x0, LBB1_27
	b	LBB1_49
LBB1_34:
	mov	w19, #0                         ; =0x0
LBB1_35:
	mov	w25, #0                         ; =0x0
LBB1_36:
	mov	w20, #1                         ; =0x1
LBB1_37:
	mov	w28, #-1                        ; =0xffffffff
LBB1_38:
Lloh19:
	adrp	x8, _easy_cleanup_fn@PAGE
Lloh20:
	ldr	x8, [x8, _easy_cleanup_fn@PAGEOFF]
	mov	x0, x22
	blr	x8
	ldr	x0, [sp, #72]
	cbz	x0, LBB1_40
; %bb.39:
	bl	_fclose
LBB1_40:
	tbnz	w28, #31, LBB1_42
; %bb.41:
	mov	x0, x28
	bl	_close
LBB1_42:
	cbz	x21, LBB1_46
; %bb.43:
	cmp	w19, #0
	eor	w8, w20, #0x1
	csinc	w8, w8, wzr, ne
	tbnz	w8, #0, LBB1_45
; %bb.44:
	mov	x0, x21
	bl	_unlink
LBB1_45:
	mov	x0, x21
	bl	_free
	tbz	w20, #0, LBB1_47
	b	LBB1_24
LBB1_46:
	cbnz	w20, LBB1_24
LBB1_47:
	ldr	x0, [sp, #32]
	ldp	x29, x30, [sp, #176]            ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #160]            ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #144]            ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #128]            ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #112]            ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #96]             ; 16-byte Folded Reload
	add	sp, sp, #192
	ret
LBB1_48:
	mov	w19, #0                         ; =0x0
LBB1_49:
	mov	w25, #0                         ; =0x0
	mov	w20, #1                         ; =0x1
	b	LBB1_38
LBB1_50:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	mov	w9, #20                         ; =0x14
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #68                         ; =0x44
	blr	x8
	cbnz	w0, LBB1_35
; %bb.51:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	mov	w9, #3                          ; =0x3
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #181                        ; =0xb5
	blr	x8
	cbnz	w0, LBB1_35
; %bb.52:
	ldr	x20, [x25, _easy_setopt_fn@PAGEOFF]
	ldr	x8, [sp, #24]                   ; 8-byte Folded Reload
	cbz	x8, LBB1_54
; %bb.53:
Lloh21:
	adrp	x1, l_.str.3@PAGE
Lloh22:
	add	x1, x1, l_.str.3@PAGEOFF
	mov	x0, x27
	mov	w2, #8                          ; =0x8
	bl	_strncasecmp
	cmp	w0, #0
	mov	w8, #2                          ; =0x2
	cinc	x8, x8, ne
	b	LBB1_55
LBB1_54:
	mov	w8, #3                          ; =0x3
LBB1_55:
	str	x8, [sp]
	mov	x0, x22
	mov	w1, #182                        ; =0xb6
	blr	x20
	cbnz	w0, LBB1_35
; %bb.56:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	mov	w20, #1                         ; =0x1
	str	x20, [sp]
	mov	x0, x22
	mov	w1, #99                         ; =0x63
	blr	x8
	cbz	w0, LBB1_58
LBB1_57:
	mov	w25, #0                         ; =0x0
	mov	w28, #-1                        ; =0xffffffff
                                        ; kill: def $w20 killed $w20 killed $x20 def $x20
	b	LBB1_38
LBB1_58:
	ldr	x8, [sp, #24]                   ; 8-byte Folded Reload
	cbz	x8, LBB1_62
; %bb.59:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	mov	w9, #10000                      ; =0x2710
	cmp	x26, x9
	csel	x9, x26, x9, lt
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #156                        ; =0x9c
	blr	x8
	cbnz	w0, LBB1_35
; %bb.60:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	str	x26, [sp]
	mov	x0, x22
	mov	w1, #155                        ; =0x9b
	blr	x8
	cbnz	w0, LBB1_35
; %bb.61:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	ldr	x9, [sp, #24]                   ; 8-byte Folded Reload
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #30117                      ; =0x75a5
	blr	x8
	cbnz	w0, LBB1_35
LBB1_62:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	mov	w20, #1                         ; =0x1
	str	x20, [sp]
	mov	x0, x22
	mov	w1, #64                         ; =0x40
	blr	x8
	cbnz	w0, LBB1_57
; %bb.63:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	mov	w9, #2                          ; =0x2
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #81                         ; =0x51
	blr	x8
	cbnz	w0, LBB1_35
; %bb.64:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
Lloh23:
	adrp	x9, _http_body@PAGE
Lloh24:
	add	x9, x9, _http_body@PAGEOFF
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #20011                      ; =0x4e2b
	blr	x8
	cbnz	w0, LBB1_35
; %bb.65:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	add	x9, sp, #32
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #10001                      ; =0x2711
	blr	x8
	cbnz	w0, LBB1_35
; %bb.66:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
Lloh25:
	adrp	x9, _http_header@PAGE
Lloh26:
	add	x9, x9, _http_header@PAGEOFF
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #20079                      ; =0x4e6f
	blr	x8
	cbnz	w0, LBB1_35
; %bb.67:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	add	x9, sp, #32
	str	x9, [sp]
	mov	x0, x22
	mov	w1, #10029                      ; =0x272d
	blr	x8
	cbnz	w0, LBB1_35
; %bb.68:
	cbz	x24, LBB1_70
; %bb.69:
	ldr	x8, [x25, _easy_setopt_fn@PAGEOFF]
	str	x24, [sp]
	mov	x0, x22
	mov	w1, #10015                      ; =0x271f
	blr	x8
	cbnz	w0, LBB1_35
LBB1_70:
Lloh27:
	adrp	x8, _easy_perform_fn@PAGE
Lloh28:
	ldr	x8, [x8, _easy_perform_fn@PAGEOFF]
	mov	x0, x22
	blr	x8
	cbz	w0, LBB1_78
; %bb.71:
	mov	x25, x0
	b	LBB1_36
LBB1_72:
	cmp	w25, #63
	b.eq	LBB1_76
; %bb.73:
	ldr	w8, [sp, #80]
	cbnz	w8, LBB1_76
; %bb.74:
	cmp	w25, #28
	b.ne	LBB1_25
; %bb.75:
Lloh29:
	adrp	x0, l_.str.5@PAGE
Lloh30:
	add	x0, x0, l_.str.5@PAGEOFF
	ldr	x1, [sp, #16]                   ; 8-byte Folded Reload
	bl	_bit_die
LBB1_76:
Lloh31:
	adrp	x0, l_.str.4@PAGE
Lloh32:
	add	x0, x0, l_.str.4@PAGEOFF
	ldr	x1, [sp, #16]                   ; 8-byte Folded Reload
	bl	_bit_die
LBB1_77:
Lloh33:
	adrp	x0, l_.str@PAGE
Lloh34:
	add	x0, x0, l_.str@PAGEOFF
	ldr	x1, [sp, #16]                   ; 8-byte Folded Reload
	bl	_bit_die
LBB1_78:
	ldr	x0, [sp, #72]
	cbz	x0, LBB1_81
; %bb.79:
	bl	_fclose
	str	xzr, [sp, #72]
	cbnz	w0, LBB1_35
; %bb.80:
	mov	x0, x21
	mov	x1, x23
	bl	_rename
	cbnz	w0, LBB1_35
	b	LBB1_83
LBB1_81:
	ldr	x8, [sp, #32]
	cbnz	x8, LBB1_83
; %bb.82:
	mov	w20, #1                         ; =0x1
	mov	w0, #1                          ; =0x1
	mov	w1, #1                          ; =0x1
	bl	_calloc
	str	x0, [sp, #32]
	cbz	x0, LBB1_57
LBB1_83:
	mov	w20, #0                         ; =0x0
	b	LBB1_30
	.loh AdrpAdd	Lloh0, Lloh1
	.loh AdrpAdd	Lloh2, Lloh3
	.loh AdrpAdd	Lloh6, Lloh7
	.loh AdrpAdd	Lloh4, Lloh5
	.loh AdrpLdr	Lloh8, Lloh9
	.loh AdrpAdd	Lloh10, Lloh11
	.loh AdrpAdd	Lloh12, Lloh13
	.loh AdrpAddLdr	Lloh14, Lloh15, Lloh16
	.loh AdrpAdd	Lloh17, Lloh18
	.loh AdrpLdr	Lloh19, Lloh20
	.loh AdrpAdd	Lloh21, Lloh22
	.loh AdrpAdd	Lloh23, Lloh24
	.loh AdrpAdd	Lloh25, Lloh26
	.loh AdrpLdr	Lloh27, Lloh28
	.loh AdrpAdd	Lloh29, Lloh30
	.loh AdrpAdd	Lloh31, Lloh32
	.loh AdrpAdd	Lloh33, Lloh34
                                        ; -- End function
	.globl	_bit_http_post                  ; -- Begin function bit_http_post
	.p2align	2
_bit_http_post:                         ; @bit_http_post
; %bb.0:
	mov	x3, x2
	mov	x2, #0                          ; =0x0
	mov	x4, #0                          ; =0x0
	mov	x5, #0                          ; =0x0
	b	_http_request
                                        ; -- End function
	.globl	_bit_download                   ; -- Begin function bit_download
	.p2align	2
_bit_download:                          ; @bit_download
; %bb.0:
	mov	x3, x2
	mov	x2, x1
	mov	x1, #0                          ; =0x0
	mov	x4, #0                          ; =0x0
	mov	x5, #0                          ; =0x0
	b	_http_request
                                        ; -- End function
	.globl	_bit_fetch_bounded              ; -- Begin function bit_fetch_bounded
	.p2align	2
_bit_fetch_bounded:                     ; @bit_fetch_bounded
; %bb.0:
	mov	x8, #-16777217                  ; =0xfffffffffeffffff
	mov	x9, #-60001                     ; =0xffffffffffff159f
	add	x10, x2, x9
	mov	x11, #-16777216                 ; =0xffffffffff000000
	add	x8, x1, x8
	cmp	x8, x11
	ccmp	x10, x9, #0, hs
	b.ls	LBB4_2
; %bb.1:
	mov	x5, x2
	mov	x4, x1
	mov	x1, #0                          ; =0x0
	mov	x2, #0                          ; =0x0
	b	_http_request
LBB4_2:
	stp	x29, x30, [sp, #-16]!           ; 16-byte Folded Spill
	mov	x29, sp
Lloh35:
	adrp	x0, l_.str.19@PAGE
Lloh36:
	add	x0, x0, l_.str.19@PAGEOFF
	mov	x1, x3
	bl	_bit_die
	.loh AdrpAdd	Lloh35, Lloh36
                                        ; -- End function
	.globl	_bit_download_bounded           ; -- Begin function bit_download_bounded
	.p2align	2
_bit_download_bounded:                  ; @bit_download_bounded
; %bb.0:
	mov	x8, x2
	mov	x9, #-16777217                  ; =0xfffffffffeffffff
	mov	x10, #-60001                    ; =0xffffffffffff159f
	add	x11, x3, x10
	mov	x12, #-16777216                 ; =0xffffffffff000000
	add	x9, x2, x9
	cmp	x9, x12
	ccmp	x11, x10, #0, hs
	b.ls	LBB5_2
; %bb.1:
	mov	x5, x3
	mov	x2, x1
	mov	x1, #0                          ; =0x0
	mov	x3, x4
	mov	x4, x8
	b	_http_request
LBB5_2:
	stp	x29, x30, [sp, #-16]!           ; 16-byte Folded Spill
	mov	x29, sp
Lloh37:
	adrp	x0, l_.str.19@PAGE
Lloh38:
	add	x0, x0, l_.str.19@PAGEOFF
	mov	x1, x4
	bl	_bit_die
	.loh AdrpAdd	Lloh37, Lloh38
                                        ; -- End function
	.p2align	2                               ; -- Begin function http_initialize
_http_initialize:                       ; @http_initialize
; %bb.0:
	stp	x24, x23, [sp, #-64]!           ; 16-byte Folded Spill
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
Lloh39:
	adrp	x0, l_.str.8@PAGE
Lloh40:
	add	x0, x0, l_.str.8@PAGEOFF
	mov	w1, #6                          ; =0x6
	bl	_dlopen
	cbz	x0, LBB6_8
; %bb.1:
Lloh41:
	adrp	x1, l_.str.9@PAGE
Lloh42:
	add	x1, x1, l_.str.9@PAGEOFF
	mov	x20, x0
	bl	_dlsym
	mov	x19, x0
Lloh43:
	adrp	x1, l_.str.10@PAGE
Lloh44:
	add	x1, x1, l_.str.10@PAGEOFF
	mov	x0, x20
	bl	_dlsym
	adrp	x21, _easy_init_fn@PAGE
	str	x0, [x21, _easy_init_fn@PAGEOFF]
Lloh45:
	adrp	x1, l_.str.11@PAGE
Lloh46:
	add	x1, x1, l_.str.11@PAGEOFF
	mov	x0, x20
	bl	_dlsym
	adrp	x22, _easy_setopt_fn@PAGE
	str	x0, [x22, _easy_setopt_fn@PAGEOFF]
Lloh47:
	adrp	x1, l_.str.12@PAGE
Lloh48:
	add	x1, x1, l_.str.12@PAGEOFF
	mov	x0, x20
	bl	_dlsym
	adrp	x23, _easy_perform_fn@PAGE
	str	x0, [x23, _easy_perform_fn@PAGEOFF]
Lloh49:
	adrp	x1, l_.str.13@PAGE
Lloh50:
	add	x1, x1, l_.str.13@PAGEOFF
	mov	x0, x20
	bl	_dlsym
	adrp	x8, _easy_cleanup_fn@PAGE
	str	x0, [x8, _easy_cleanup_fn@PAGEOFF]
	cbz	x19, LBB6_8
; %bb.2:
	ldr	x8, [x21, _easy_init_fn@PAGEOFF]
	cbz	x8, LBB6_8
; %bb.3:
	ldr	x8, [x22, _easy_setopt_fn@PAGEOFF]
	cbz	x8, LBB6_8
; %bb.4:
	ldr	x8, [x23, _easy_perform_fn@PAGEOFF]
	cbz	x8, LBB6_8
; %bb.5:
	cbz	x0, LBB6_8
; %bb.6:
	mov	w0, #3                          ; =0x3
	blr	x19
	cbnz	w0, LBB6_8
; %bb.7:
	mov	w8, #1                          ; =0x1
	adrp	x9, _http_available@PAGE
	strb	w8, [x9, _http_available@PAGEOFF]
LBB6_8:
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp], #64             ; 16-byte Folded Reload
	ret
	.loh AdrpAdd	Lloh39, Lloh40
	.loh AdrpAdd	Lloh49, Lloh50
	.loh AdrpAdd	Lloh47, Lloh48
	.loh AdrpAdd	Lloh45, Lloh46
	.loh AdrpAdd	Lloh43, Lloh44
	.loh AdrpAdd	Lloh41, Lloh42
                                        ; -- End function
	.p2align	2                               ; -- Begin function http_body
_http_body:                             ; @http_body
; %bb.0:
	stp	x24, x23, [sp, #-64]!           ; 16-byte Folded Spill
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	mov	x20, x3
	cbz	x2, LBB7_3
; %bb.1:
	umulh	x8, x2, x1
	cmp	xzr, x8
	b.eq	LBB7_3
LBB7_2:
	mov	x19, #0                         ; =0x0
	b	LBB7_23
LBB7_3:
	mul	x19, x2, x1
	ldr	x22, [x20, #32]
	cbz	x22, LBB7_6
; %bb.4:
	ldr	x23, [x20, #8]
	sub	x8, x22, x23
	cmp	x19, x8
	b.ls	LBB7_8
; %bb.5:
	mov	x19, #0                         ; =0x0
	mov	w8, #1                          ; =0x1
	str	w8, [x20, #48]
	b	LBB7_23
LBB7_6:
	ldr	x3, [x20, #40]
	cbnz	x3, LBB7_9
; %bb.7:
	ldr	x23, [x20, #8]
	b	LBB7_13
LBB7_8:
	ldr	x3, [x20, #40]
	cbz	x3, LBB7_11
LBB7_9:
	mov	w1, #1                          ; =0x1
	mov	x2, x19
	bl	_fwrite
	mov	x19, x0
	ldr	x8, [x20, #32]
	cbz	x8, LBB7_23
; %bb.10:
	ldr	x8, [x20, #8]
	add	x8, x8, x19
	str	x8, [x20, #8]
	b	LBB7_23
LBB7_11:
	mov	x21, x0
	mov	w1, #0                          ; =0x0
	mov	x2, x19
	bl	_memchr
	cbnz	x0, LBB7_2
; %bb.12:
	mov	x0, x21
LBB7_13:
	mov	x8, #-2                         ; =0xfffffffffffffffe
	sub	x8, x8, x23
	cmp	x19, x8
	b.hi	LBB7_2
; %bb.14:
	add	x8, x19, x23
	add	x8, x8, #1
	ldr	x9, [x20, #16]
	cmp	x8, x9
	b.ls	LBB7_18
; %bb.15:
	mov	w10, #4096                      ; =0x1000
	cmp	x9, #0
	csel	x9, x10, x9, eq
	cmp	x9, x8
	b.hs	LBB7_20
LBB7_16:                                ; =>This Inner Loop Header: Depth=1
	tbnz	x9, #63, LBB7_19
; %bb.17:                               ;   in Loop: Header=BB7_16 Depth=1
	lsl	x9, x9, #1
	cmp	x9, x8
	b.lo	LBB7_16
	b	LBB7_20
LBB7_18:
	mov	x21, x0
	ldr	x0, [x20]
	b	LBB7_22
LBB7_19:
	mov	x9, x8
LBB7_20:
	mov	x21, x0
	add	x8, x22, #1
	cmp	x9, x8
	csinc	x8, x9, x22, lo
	cmp	x22, #0
	csel	x22, x9, x8, eq
	ldr	x0, [x20]
	mov	x1, x22
	bl	_realloc
	cbz	x0, LBB7_2
; %bb.21:
	str	x0, [x20]
	str	x22, [x20, #16]
	ldr	x23, [x20, #8]
LBB7_22:
	add	x0, x0, x23
	mov	x1, x21
	mov	x2, x19
	bl	_memcpy
	ldp	x9, x8, [x20]
	add	x8, x8, x19
	str	x8, [x20, #8]
	strb	wzr, [x9, x8]
LBB7_23:
	mov	x0, x19
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp], #64             ; 16-byte Folded Reload
	ret
                                        ; -- End function
	.p2align	2                               ; -- Begin function http_header
_http_header:                           ; @http_header
; %bb.0:
	stp	x24, x23, [sp, #-64]!           ; 16-byte Folded Spill
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	mov	x19, x0
	cbz	x2, LBB8_2
; %bb.1:
	umulh	x8, x2, x1
	cmp	xzr, x8
	b.ne	LBB8_14
LBB8_2:
	mul	x0, x2, x1
	cmp	x0, #2, lsl #12                 ; =8192
	b.hi	LBB8_14
; %bb.3:
	ldr	x8, [x3, #24]
	mov	w9, #65536                      ; =0x10000
	sub	x9, x9, x8
	cmp	x0, x9
	b.hi	LBB8_14
; %bb.4:
	add	x8, x8, x0
	str	x8, [x3, #24]
	cmp	x0, #5
	b.lo	LBB8_12
; %bb.5:
	ldr	w8, [x19]
	ldrb	w9, [x19, #4]
	mov	w10, #21576                     ; =0x5448
	movk	w10, #20564, lsl #16
	cmp	w8, w10
	mov	w8, #47                         ; =0x2f
	ccmp	w9, w8, #0, eq
	b.eq	LBB8_16
; %bb.6:
	cmp	x0, #15
	b.lo	LBB8_12
; %bb.7:
	ldrb	w8, [x19, #14]
	cmp	w8, #58
	b.ne	LBB8_9
; %bb.8:
Lloh51:
	adrp	x1, l_.str.15@PAGE
Lloh52:
	add	x1, x1, l_.str.15@PAGEOFF
	mov	x20, x0
	mov	x0, x19
	mov	w2, #14                         ; =0xe
	mov	x21, x3
	bl	_strncasecmp
	mov	x3, x21
	mov	x8, x0
	mov	x0, x20
	cbz	w8, LBB8_29
LBB8_9:
	cmp	x0, #18
	b.lo	LBB8_12
; %bb.10:
	ldrb	w8, [x19, #17]
	cmp	w8, #58
	b.ne	LBB8_12
; %bb.11:
Lloh53:
	adrp	x1, l_.str.16@PAGE
Lloh54:
	add	x1, x1, l_.str.16@PAGEOFF
	mov	x20, x0
	mov	x0, x19
	mov	w2, #17                         ; =0x11
	mov	x21, x3
	bl	_strncasecmp
	mov	x3, x21
	mov	x8, x0
	mov	x0, x20
	cbz	w8, LBB8_32
LBB8_12:
	mov	x20, x3
Lloh55:
	adrp	x2, l_.str.18@PAGE
Lloh56:
	add	x2, x2, l_.str.18@PAGEOFF
	mov	x1, x0
	mov	x0, x19
	mov	x21, x1
	bl	_header_name
	cbz	w0, LBB8_28
; %bb.13:
	ldr	w8, [x20, #60]
	add	w9, w8, #1
	str	w9, [x20, #60]
	cbz	w8, LBB8_17
LBB8_14:
	mov	x0, #0                          ; =0x0
LBB8_15:
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp], #64             ; 16-byte Folded Reload
	ret
LBB8_16:
	str	x0, [x3, #24]
	str	xzr, [x3, #56]
	str	wzr, [x3, #52]
	b	LBB8_15
LBB8_17:
	add	x20, x19, #9
	mov	x0, x21
	add	x22, x19, x21
	cmp	x21, #10
	b.lo	LBB8_20
LBB8_18:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w8, [x20]
	cmp	w8, #32
	ccmp	w8, #9, #4, ne
	b.ne	LBB8_20
; %bb.19:                               ;   in Loop: Header=BB8_18 Depth=1
	add	x20, x20, #1
	cmp	x20, x22
	b.lo	LBB8_18
LBB8_20:
	sub	x23, x22, x20
	cmp	x23, #2
	b.lt	LBB8_15
; %bb.21:
	ldrb	w8, [x20]
	cmp	w8, #47
	b.ne	LBB8_24
; %bb.22:
	ldrb	w8, [x20, #1]
	cmp	w8, #47
	b.ne	LBB8_24
; %bb.23:
	add	x8, x20, #2
	b	LBB8_46
LBB8_24:
	cmp	x23, #7
	b.lo	LBB8_15
; %bb.25:
Lloh57:
	adrp	x1, l_.str.7@PAGE
Lloh58:
	add	x1, x1, l_.str.7@PAGEOFF
	mov	x0, x20
	mov	w2, #7                          ; =0x7
	bl	_strncasecmp
	cbz	w0, LBB8_31
; %bb.26:
	cmp	x23, #7
	b.eq	LBB8_28
; %bb.27:
Lloh59:
	adrp	x1, l_.str.3@PAGE
Lloh60:
	add	x1, x1, l_.str.3@PAGEOFF
	mov	x0, x20
	mov	w2, #8                          ; =0x8
	bl	_strncasecmp
	cbz	w0, LBB8_44
LBB8_28:
	mov	x0, x21
	b	LBB8_15
LBB8_29:
	ldr	w8, [x3, #52]
	add	w9, w8, #1
	str	w9, [x3, #52]
	cbnz	w8, LBB8_14
; %bb.30:
	ldr	w8, [x3, #56]
	cbnz	w8, LBB8_14
	b	LBB8_15
LBB8_31:
	add	x8, x20, #7
	b	LBB8_45
LBB8_32:
	ldr	w8, [x3, #56]
	add	w9, w8, #1
	str	w9, [x3, #56]
	cbnz	w8, LBB8_14
; %bb.33:
	ldr	w8, [x3, #52]
	cbnz	w8, LBB8_14
; %bb.34:
	add	x8, x19, #18
	add	x9, x19, x0
	cmp	x0, #18
	b.eq	LBB8_37
LBB8_35:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w10, [x8]
	cmp	w10, #32
	ccmp	w10, #9, #4, ne
	b.ne	LBB8_37
; %bb.36:                               ;   in Loop: Header=BB8_35 Depth=1
	add	x8, x8, #1
	cmp	x8, x9
	b.lo	LBB8_35
LBB8_37:
	cmp	x9, x8
	b.ls	LBB8_42
; %bb.38:
	mov	w10, #1                         ; =0x1
	mov	x11, #9728                      ; =0x2600
	movk	x11, #1, lsl #32
	mov	x12, x9
LBB8_39:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w13, [x12, #-1]!
	cmp	w13, #32
	lsl	x13, x10, x13
	and	x13, x13, x11
	ccmp	x13, #0, #4, ls
	b.eq	LBB8_42
; %bb.40:                               ;   in Loop: Header=BB8_39 Depth=1
	mov	x9, x12
	cmp	x12, x8
	b.hi	LBB8_39
; %bb.41:
	mov	x9, x8
LBB8_42:
	sub	x9, x9, x8
	cmp	x9, #7
	b.ne	LBB8_14
; %bb.43:
Lloh61:
	adrp	x1, l_.str.17@PAGE
Lloh62:
	add	x1, x1, l_.str.17@PAGEOFF
	mov	x0, x8
	mov	w2, #7                          ; =0x7
	bl	_strncasecmp
	mov	x8, x0
	mov	x0, x20
	cbnz	w8, LBB8_14
	b	LBB8_15
LBB8_44:
	add	x8, x20, #8
LBB8_45:
	mov	x0, x21
LBB8_46:
	cmp	x8, x22
	b.hs	LBB8_15
; %bb.47:
	add	x9, x0, x19
	sub	x9, x9, x8
	mov	w10, #1                         ; =0x1
	mov	x11, #9007336695791648          ; =0x20002000200020
	movk	x11, #9
	movk	x11, #512, lsl #16
	b	LBB8_49
LBB8_48:                                ;   in Loop: Header=BB8_49 Depth=1
	add	x8, x8, #1
	subs	x9, x9, #1
	b.eq	LBB8_15
LBB8_49:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w12, [x8]
	sub	w12, w12, #10
	cmp	w12, #54
	b.hi	LBB8_48
; %bb.50:                               ;   in Loop: Header=BB8_49 Depth=1
	lsl	x13, x10, x12
	tst	x13, x11
	b.ne	LBB8_15
; %bb.51:                               ;   in Loop: Header=BB8_49 Depth=1
	cmp	x12, #54
	b.ne	LBB8_48
	b	LBB8_14
	.loh AdrpAdd	Lloh51, Lloh52
	.loh AdrpAdd	Lloh53, Lloh54
	.loh AdrpAdd	Lloh55, Lloh56
	.loh AdrpAdd	Lloh57, Lloh58
	.loh AdrpAdd	Lloh59, Lloh60
	.loh AdrpAdd	Lloh61, Lloh62
                                        ; -- End function
	.p2align	2                               ; -- Begin function header_name
_header_name:                           ; @header_name
; %bb.0:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	x19, x2
	mov	x21, x1
	mov	x20, x0
	mov	x0, x2
	bl	_strlen
	cmp	x21, x0
	b.ls	LBB9_3
; %bb.1:
	mov	x2, x0
	ldrb	w8, [x20, x0]
	cmp	w8, #58
	b.ne	LBB9_3
; %bb.2:
	mov	x0, x20
	mov	x1, x19
	bl	_strncasecmp
	cmp	w0, #0
	cset	w0, eq
	b	LBB9_4
LBB9_3:
	mov	w0, #0                          ; =0x0
LBB9_4:
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	ret
                                        ; -- End function
	.section	__DATA,__data
	.p2align	3, 0x0                          ; @http_once
_http_once:
	.quad	816954554                       ; 0x30b1bcba
	.space	8

.zerofill __DATA,__bss,_http_available,1,2 ; @http_available
	.section	__TEXT,__cstring,cstring_literals
l_.str:                                 ; @.str
	.asciz	"HTTP: cannot load the system libcurl library"

.zerofill __DATA,__bss,_easy_init_fn,8,3 ; @easy_init_fn
l___const.http_request.suffix:          ; @__const.http_request.suffix
	.asciz	".bit-copy-XXXXXX"

l_.str.1:                               ; @.str.1
	.asciz	"wb"

.zerofill __DATA,__bss,_easy_setopt_fn,8,3 ; @easy_setopt_fn
l_.str.2:                               ; @.str.2
	.asciz	"bit/1.0"

l_.str.3:                               ; @.str.3
	.asciz	"https://"

.zerofill __DATA,__bss,_easy_perform_fn,8,3 ; @easy_perform_fn
.zerofill __DATA,__bss,_easy_cleanup_fn,8,3 ; @easy_cleanup_fn
l_.str.4:                               ; @.str.4
	.asciz	"release HTTP body exceeds the size limit"

l_.str.5:                               ; @.str.5
	.asciz	"release HTTP transfer timed out"

l_.str.6:                               ; @.str.6
	.asciz	"HTTP request error"

l_.str.7:                               ; @.str.7
	.asciz	"http://"

l_.str.8:                               ; @.str.8
	.asciz	"/usr/lib/libcurl.4.dylib"

l_.str.9:                               ; @.str.9
	.asciz	"curl_global_init"

l_.str.10:                              ; @.str.10
	.asciz	"curl_easy_init"

l_.str.11:                              ; @.str.11
	.asciz	"curl_easy_setopt"

l_.str.12:                              ; @.str.12
	.asciz	"curl_easy_perform"

l_.str.13:                              ; @.str.13
	.asciz	"curl_easy_cleanup"

l_.str.14:                              ; @.str.14
	.asciz	"HTTP/"

l_.str.15:                              ; @.str.15
	.asciz	"content-length"

l_.str.16:                              ; @.str.16
	.asciz	"transfer-encoding"

l_.str.17:                              ; @.str.17
	.asciz	"chunked"

l_.str.18:                              ; @.str.18
	.asciz	"location"

l_.str.19:                              ; @.str.19
	.asciz	"invalid release HTTP bounds"
// END GENERATED MACOS HTTP BRIDGE

// BEGIN GENERATED CHANNELS
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_chan_destroy               ; -- Begin function bit_chan_destroy
	.p2align	2
_bit_chan_destroy:                      ; @bit_chan_destroy
; %bb.0:
	stp	x20, x19, [sp, #-32]!           ; 16-byte Folded Spill
	stp	x29, x30, [sp, #16]             ; 16-byte Folded Spill
	add	x29, sp, #16
	mov	x19, x0
	ldr	x8, [x0, #48]
	cmp	x8, #3
	b.lo	Lbit_chan_BB0_2
; %bb.1:
	add	x0, x19, #200
	bl	_pthread_cond_destroy
Lbit_chan_BB0_2:
	ldr	x8, [x19, #48]
	cmp	x8, #2
	b.lo	Lbit_chan_BB0_4
; %bb.3:
	add	x0, x19, #136
	bl	_pthread_cond_destroy
Lbit_chan_BB0_4:
	ldr	x8, [x19, #48]
	cbz	x8, Lbit_chan_BB0_6
; %bb.5:
	add	x0, x19, #56
	bl	_pthread_mutex_destroy
Lbit_chan_BB0_6:
	ldr	x0, [x19]
	bl	_free
	mov	x0, x19
	ldp	x29, x30, [sp, #16]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp], #32             ; 16-byte Folded Reload
	b	_free
                                        ; -- End function
	.globl	_bit_chan_new                   ; -- Begin function bit_chan_new
	.p2align	2
_bit_chan_new:                          ; @bit_chan_new
; %bb.0:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	x19, x2
	mov	x8, #-1152921504606846976       ; =0xf000000000000000
	add	x9, x0, x8
	cmp	x9, x8
	b.ls	Lbit_chan_BB1_8
; %bb.1:
	mov	x21, x1
	mov	x22, x0
	mov	w0, #1                          ; =0x1
	mov	w1, #264                        ; =0x108
	bl	_calloc
	cbz	x0, Lbit_chan_BB1_9
; %bb.2:
	mov	x20, x0
	lsl	x0, x22, #3
	bl	_malloc
	str	x0, [x20]
	cbz	x0, Lbit_chan_BB1_10
; %bb.3:
	str	x22, [x20, #8]
	str	x21, [x20, #40]
	add	x0, x20, #56
	mov	x1, #0                          ; =0x0
	bl	_pthread_mutex_init
	cbnz	w0, Lbit_chan_BB1_7
; %bb.4:
	mov	w8, #1                          ; =0x1
	str	x8, [x20, #48]
	add	x0, x20, #136
	mov	x1, #0                          ; =0x0
	bl	_pthread_cond_init
	cbnz	w0, Lbit_chan_BB1_7
; %bb.5:
	mov	w8, #2                          ; =0x2
	str	x8, [x20, #48]
	add	x0, x20, #200
	mov	x1, #0                          ; =0x0
	bl	_pthread_cond_init
	cbnz	w0, Lbit_chan_BB1_7
; %bb.6:
	mov	w8, #3                          ; =0x3
	str	x8, [x20, #48]
	mov	x0, x20
	mov	w1, #6                          ; =0x6
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	b	_bit_mas_register
Lbit_chan_BB1_7:
	mov	x0, x20
	bl	_bit_chan_destroy
Lbit_chan_loh0:
	adrp	x0, l_bit_chan_.str.3@PAGE
Lbit_chan_loh1:
	add	x0, x0, l_bit_chan_.str.3@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_chan_BB1_8:
Lbit_chan_loh2:
	adrp	x0, l_bit_chan_.str@PAGE
Lbit_chan_loh3:
	add	x0, x0, l_bit_chan_.str@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_chan_BB1_9:
Lbit_chan_loh4:
	adrp	x0, l_bit_chan_.str.1@PAGE
Lbit_chan_loh5:
	add	x0, x0, l_bit_chan_.str.1@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_chan_BB1_10:
	mov	x0, x20
	bl	_free
Lbit_chan_loh6:
	adrp	x0, l_bit_chan_.str.2@PAGE
Lbit_chan_loh7:
	add	x0, x0, l_bit_chan_.str.2@PAGEOFF
	mov	x1, x19
	bl	_bit_die
	.loh AdrpAdd	Lbit_chan_loh0, Lbit_chan_loh1
	.loh AdrpAdd	Lbit_chan_loh2, Lbit_chan_loh3
	.loh AdrpAdd	Lbit_chan_loh4, Lbit_chan_loh5
	.loh AdrpAdd	Lbit_chan_loh6, Lbit_chan_loh7
                                        ; -- End function
	.globl	_bit_chan_send                  ; -- Begin function bit_chan_send
	.p2align	2
_bit_chan_send:                         ; @bit_chan_send
; %bb.0:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	x20, x2
	mov	x21, x1
	mov	x19, x0
	add	x0, x0, #56
	bl	_pthread_mutex_lock
Lbit_chan_BB2_1:                                 ; =>This Inner Loop Header: Depth=1
	ldp	x8, x9, [x19, #8]
	cmp	x9, x8
	b.ne	Lbit_chan_BB2_5
; %bb.2:                                ;   in Loop: Header=BB2_1 Depth=1
	ldr	x10, [x19, #32]
	cbnz	x10, Lbit_chan_BB2_5
; %bb.3:                                ;   in Loop: Header=BB2_1 Depth=1
	add	x0, x19, #200
	add	x1, x19, #56
	bl	_pthread_cond_wait
	cbz	w0, Lbit_chan_BB2_1
; %bb.4:
	add	x0, x19, #56
	bl	_unlock
Lbit_chan_loh8:
	adrp	x0, l_bit_chan_.str.4@PAGE
Lbit_chan_loh9:
	add	x0, x0, l_bit_chan_.str.4@PAGEOFF
	mov	x1, x20
	bl	_bit_die
Lbit_chan_BB2_5:
	ldr	x10, [x19, #32]
	cbnz	x10, Lbit_chan_BB2_7
; %bb.6:
	ldr	x10, [x19, #24]
	add	x9, x10, x9
	cmp	x9, x8
	csel	x8, xzr, x8, lo
	sub	x8, x9, x8
	ldr	x9, [x19]
	str	x21, [x9, x8, lsl #3]
	ldr	x8, [x19, #16]
	add	x8, x8, #1
	str	x8, [x19, #16]
	add	x0, x19, #136
	bl	_pthread_cond_signal
	add	x0, x19, #56
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	b	_pthread_mutex_unlock
Lbit_chan_BB2_7:
	add	x0, x19, #56
	bl	_unlock
Lbit_chan_loh10:
	adrp	x0, l_bit_chan_.str.5@PAGE
Lbit_chan_loh11:
	add	x0, x0, l_bit_chan_.str.5@PAGEOFF
	mov	x1, x20
	bl	_bit_die
	.loh AdrpAdd	Lbit_chan_loh8, Lbit_chan_loh9
	.loh AdrpAdd	Lbit_chan_loh10, Lbit_chan_loh11
                                        ; -- End function
	.p2align	2                               ; -- Begin function unlock
_unlock:                                ; @unlock
; %bb.0:
	b	_pthread_mutex_unlock
                                        ; -- End function
	.globl	_bit_chan_recv                  ; -- Begin function bit_chan_recv
	.p2align	2
_bit_chan_recv:                         ; @bit_chan_recv
; %bb.0:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	x21, x1
	mov	x20, x0
	add	x0, x0, #56
	bl	_pthread_mutex_lock
	mov	x19, #0                         ; =0x0
Lbit_chan_loh12:
	adrp	x22, _chan_scalar_kind@PAGE
Lbit_chan_loh13:
	add	x22, x22, _chan_scalar_kind@PAGEOFF
Lbit_chan_BB4_1:                                 ; =>This Inner Loop Header: Depth=1
	ldr	x8, [x20, #16]
	cbnz	x8, Lbit_chan_BB4_4
; %bb.2:                                ;   in Loop: Header=BB4_1 Depth=1
	ldr	x8, [x20, #32]
	cbnz	x8, Lbit_chan_BB4_8
; %bb.3:                                ;   in Loop: Header=BB4_1 Depth=1
	add	x0, x20, #136
	add	x1, x20, #56
	bl	_pthread_cond_wait
	cbz	w0, Lbit_chan_BB4_1
	b	Lbit_chan_BB4_14
Lbit_chan_BB4_4:                                 ;   in Loop: Header=BB4_1 Depth=1
	cbnz	x19, Lbit_chan_BB4_11
; %bb.5:                                ;   in Loop: Header=BB4_1 Depth=1
	ldr	x9, [x20, #40]
	cbnz	x9, Lbit_chan_BB4_11
; %bb.6:                                ;   in Loop: Header=BB4_1 Depth=1
	add	x0, x20, #56
	bl	_pthread_mutex_unlock
	mov	w0, #8                          ; =0x8
	bl	_malloc
	cbz	x0, Lbit_chan_BB4_17
; %bb.7:                                ;   in Loop: Header=BB4_1 Depth=1
	mov	x19, x0
	str	xzr, [x0]
	mov	x1, x22
	bl	_bit_mas_register
	add	x0, x20, #56
	bl	_pthread_mutex_lock
	b	Lbit_chan_BB4_1
Lbit_chan_BB4_8:
	add	x0, x20, #56
	bl	_pthread_mutex_unlock
	cbz	x19, Lbit_chan_BB4_10
; %bb.9:
	mov	x0, x19
	bl	_bit_mas_release
	mov	x19, #0                         ; =0x0
Lbit_chan_BB4_10:
	mov	x0, x19
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	ret
Lbit_chan_BB4_11:
	ldr	x9, [x20, #24]
	ldp	x10, x11, [x20]
	ldr	x21, [x10, x9, lsl #3]
	add	x10, x9, #1
	cmp	x10, x11
	csinc	x9, xzr, x9, eq
	sub	x8, x8, #1
	stp	x8, x9, [x20, #16]
	add	x0, x20, #200
	bl	_pthread_cond_signal
	add	x0, x20, #56
	bl	_pthread_mutex_unlock
	cbz	x19, Lbit_chan_BB4_13
; %bb.12:
	str	x21, [x19]
	b	Lbit_chan_BB4_10
Lbit_chan_BB4_13:
	add	x19, x21, #1
	b	Lbit_chan_BB4_10
Lbit_chan_BB4_14:
	add	x0, x20, #56
	bl	_pthread_mutex_unlock
	cbz	x19, Lbit_chan_BB4_16
; %bb.15:
	mov	x0, x19
	bl	_bit_mas_release
Lbit_chan_BB4_16:
Lbit_chan_loh14:
	adrp	x0, l_bit_chan_.str.6@PAGE
Lbit_chan_loh15:
	add	x0, x0, l_bit_chan_.str.6@PAGEOFF
	mov	x1, x21
	bl	_bit_die
Lbit_chan_BB4_17:
Lbit_chan_loh16:
	adrp	x0, l_bit_chan_.str.7@PAGE
Lbit_chan_loh17:
	add	x0, x0, l_bit_chan_.str.7@PAGEOFF
	mov	x1, x21
	bl	_bit_die
	.loh AdrpAdd	Lbit_chan_loh12, Lbit_chan_loh13
	.loh AdrpAdd	Lbit_chan_loh14, Lbit_chan_loh15
	.loh AdrpAdd	Lbit_chan_loh16, Lbit_chan_loh17
                                        ; -- End function
	.globl	_bit_chan_close                 ; -- Begin function bit_chan_close
	.p2align	2
_bit_chan_close:                        ; @bit_chan_close
; %bb.0:
	stp	x20, x19, [sp, #-32]!           ; 16-byte Folded Spill
	stp	x29, x30, [sp, #16]             ; 16-byte Folded Spill
	add	x29, sp, #16
	mov	x19, x0
	add	x0, x0, #56
	bl	_pthread_mutex_lock
	mov	w8, #1                          ; =0x1
	str	x8, [x19, #32]
	add	x0, x19, #136
	bl	_pthread_cond_broadcast
	add	x0, x19, #200
	bl	_pthread_cond_broadcast
	add	x0, x19, #56
	ldp	x29, x30, [sp, #16]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp], #32             ; 16-byte Folded Reload
	b	_pthread_mutex_unlock
                                        ; -- End function
	.section	__TEXT,__cstring,cstring_literals
l_bit_chan_.str:                                 ; @.str
	.asciz	"channel capacity must be positive and fit in memory"

l_bit_chan_.str.1:                               ; @.str.1
	.asciz	"cannot allocate channel"

l_bit_chan_.str.2:                               ; @.str.2
	.asciz	"cannot allocate channel buffer"

l_bit_chan_.str.3:                               ; @.str.3
	.asciz	"cannot initialize channel synchronization"

l_bit_chan_.str.4:                               ; @.str.4
	.asciz	"channel send wait failed"

l_bit_chan_.str.5:                               ; @.str.5
	.asciz	"cannot send to a closed channel"

l_bit_chan_.str.6:                               ; @.str.6
	.asciz	"channel receive wait failed"

l_bit_chan_.str.7:                               ; @.str.7
	.asciz	"cannot allocate channel result"

	.section	__TEXT,__const
	.p2align	3, 0x0                          ; @chan_scalar_kind
_chan_scalar_kind:
	.quad	1                               ; 0x1
	.quad	0                               ; 0x0
.text
// END GENERATED CHANNELS

// BEGIN GENERATED COMPILER CLI
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_cli_tty                    ; -- Begin function bit_cli_tty
	.p2align	2
_bit_cli_tty:                           ; @bit_cli_tty
; %bb.0:
	stp	x29, x30, [sp, #-16]!           ; 16-byte Folded Spill
	mov	x29, sp
	mov	w0, #1                          ; =0x1
	bl	_isatty
	cmp	w0, #0
	cset	w0, ne
	ldp	x29, x30, [sp], #16             ; 16-byte Folded Reload
	ret
                                        ; -- End function
	.globl	_bit_cli_notice                 ; -- Begin function bit_cli_notice
	.p2align	2
_bit_cli_notice:                        ; @bit_cli_notice
; %bb.0:
	mov	x1, x0
	mov	w8, #0                          ; =0x0
Lbit_cli_0:                                 ; =>This Inner Loop Header: Depth=1
	mov	w2, w8
	ldrb	w9, [x1, x2]
	add	w8, w8, #1
	cbnz	w9, Lbit_cli_0
; %bb.2:
	mov	w0, #2                          ; =0x2
	b	_write
                                        ; -- End function
	.globl	_bit_cli_self                   ; -- Begin function bit_cli_self
	.p2align	2
_bit_cli_self:                          ; @bit_cli_self
; %bb.0:
	sub	sp, sp, #48
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	w19, #65536                     ; =0x10000
	mov	w0, #65536                      ; =0x10000
	bl	_malloc
	cbz	x0, Lbit_cli_1
; %bb.1:
	strb	wzr, [x0]
	str	w19, [sp, #12]
	add	x1, sp, #12
	mov	x19, x0
	bl	__NSGetExecutablePath
	mov	x8, x0
	mov	x0, x19
	cbz	w8, Lbit_cli_1
; %bb.2:
	strb	wzr, [x0]
Lbit_cli_1:
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	add	sp, sp, #48
	ret
                                        ; -- End function
	.globl	_bit_cli_background             ; -- Begin function bit_cli_background
	.p2align	2
_bit_cli_background:                    ; @bit_cli_background
; %bb.0:
	sub	sp, sp, #96
	stp	x22, x21, [sp, #48]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #64]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #80]             ; 16-byte Folded Spill
	add	x29, sp, #80
	mov	x19, x1
	mov	x20, x0
	mov	w8, #384                        ; =0x180
	str	x8, [sp]
	mov	x0, x1
	mov	w1, #2561                       ; =0xa01
	bl	_open
	tbnz	w0, #31, Lbit_cli_3
; %bb.1:
	bl	_close
	bl	_fork
	tbnz	w0, #31, Lbit_cli_2
; %bb.2:
	cbz	w0, Lbit_cli_5
; %bb.3:
	str	wzr, [sp, #16]
	add	x1, sp, #16
	mov	w2, #0                          ; =0x0
	bl	_waitpid
	mov	x0, #0                          ; =0x0
	b	Lbit_cli_4
Lbit_cli_2:
	mov	x0, x19
	bl	_unlink
Lbit_cli_3:
	mov	x0, #-1                         ; =0xffffffffffffffff
Lbit_cli_4:
	ldp	x29, x30, [sp, #80]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #64]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #48]             ; 16-byte Folded Reload
	add	sp, sp, #96
	ret
Lbit_cli_5:
	bl	_setsid
	tbz	w0, #31, Lbit_cli_7
Lbit_cli_6:
	mov	w0, #1                          ; =0x1
	bl	__exit
Lbit_cli_7:
	bl	_fork
	tbz	w0, #31, Lbit_cli_8
; %bb.10:
	mov	x0, x19
	bl	_unlink
	mov	w0, #1                          ; =0x1
	bl	__exit
Lbit_cli_8:
	cbnz	w0, Lbit_cli_14
; %bb.12:
Lbit_cli_9:
	adrp	x0, Lbit_cli_15@PAGE
Lbit_cli_10:
	add	x0, x0, Lbit_cli_15@PAGEOFF
	mov	w1, #2                          ; =0x2
	bl	_open
	tbnz	w0, #31, Lbit_cli_6
; %bb.13:
	mov	x21, x0
	mov	w1, #0                          ; =0x0
	bl	_dup2
	mov	x0, x21
	mov	w1, #1                          ; =0x1
	bl	_dup2
	mov	x0, x21
	mov	w1, #2                          ; =0x2
	bl	_dup2
	cmp	w21, #3
	b.lt	Lbit_cli_11
; %bb.14:
	mov	x0, x21
	bl	_close
Lbit_cli_11:
Lbit_cli_12:
	adrp	x8, Lbit_cli_16@PAGE
Lbit_cli_13:
	add	x8, x8, Lbit_cli_16@PAGEOFF
	stp	x20, x8, [sp, #16]
	stp	x19, xzr, [sp, #32]
	add	x1, sp, #16
	mov	x0, x20
	bl	_execv
	mov	x0, x19
	bl	_unlink
	mov	w0, #127                        ; =0x7f
	bl	__exit
Lbit_cli_14:
	mov	w0, #0                          ; =0x0
	bl	__exit
	.loh AdrpAdd	Lbit_cli_9, Lbit_cli_10
	.loh AdrpAdd	Lbit_cli_12, Lbit_cli_13
                                        ; -- End function
	.section	__TEXT,__cstring,cstring_literals
Lbit_cli_15:                                 ; @.str
	.asciz	"/dev/null"

Lbit_cli_16:                               ; @.str.1
	.asciz	"--internal-update-check"

.text
// END GENERATED COMPILER CLI

// BEGIN GENERATED LOCKS
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_user_lock_new              ; -- Begin function bit_user_lock_new
	.p2align	2
_bit_user_lock_new:                     ; @bit_user_lock_new
; %bb.0:
	stp	x20, x19, [sp, #-32]!           ; 16-byte Folded Spill
	stp	x29, x30, [sp, #16]             ; 16-byte Folded Spill
	add	x29, sp, #16
	mov	w0, #1                          ; =0x1
	mov	w1, #168                        ; =0xa8
	bl	_calloc
	cbz	x0, Lbit_user_lock_BB0_4
; %bb.1:
	mov	x19, x0
	mov	x1, #0                          ; =0x0
	bl	_pthread_mutex_init
	cbnz	w0, Lbit_user_lock_BB0_5
; %bb.2:
	add	x0, x19, #80
	mov	x1, #0                          ; =0x0
	bl	_pthread_mutex_init
	cbnz	w0, Lbit_user_lock_BB0_6
; %bb.3:
	mov	x0, x19
	ldp	x29, x30, [sp, #16]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp], #32             ; 16-byte Folded Reload
	ret
Lbit_user_lock_BB0_4:
Lbit_user_lock_loh0:
	adrp	x0, l_bit_user_lock_.str@PAGE
Lbit_user_lock_loh1:
	add	x0, x0, l_bit_user_lock_.str@PAGEOFF
	mov	x1, #0                          ; =0x0
	bl	_bit_die
Lbit_user_lock_BB0_5:
	mov	x0, x19
	bl	_free
Lbit_user_lock_loh2:
	adrp	x0, l_bit_user_lock_.str.1@PAGE
Lbit_user_lock_loh3:
	add	x0, x0, l_bit_user_lock_.str.1@PAGEOFF
	mov	x1, #0                          ; =0x0
	bl	_bit_die
Lbit_user_lock_BB0_6:
	mov	x0, x19
	bl	_destroy
	mov	x0, x19
	bl	_free
Lbit_user_lock_loh4:
	adrp	x0, l_bit_user_lock_.str.2@PAGE
Lbit_user_lock_loh5:
	add	x0, x0, l_bit_user_lock_.str.2@PAGEOFF
	mov	x1, #0                          ; =0x0
	bl	_bit_die
	.loh AdrpAdd	Lbit_user_lock_loh0, Lbit_user_lock_loh1
	.loh AdrpAdd	Lbit_user_lock_loh2, Lbit_user_lock_loh3
	.loh AdrpAdd	Lbit_user_lock_loh4, Lbit_user_lock_loh5
                                        ; -- End function
	.p2align	2                               ; -- Begin function destroy
_destroy:                               ; @destroy
; %bb.0:
	b	_pthread_mutex_destroy
                                        ; -- End function
	.globl	_bit_user_lock_enter            ; -- Begin function bit_user_lock_enter
	.p2align	2
_bit_user_lock_enter:                   ; @bit_user_lock_enter
; %bb.0:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	x19, x1
	cbz	x0, Lbit_user_lock_BB2_9
; %bb.1:
	mov	x20, x0
	bl	_bit_tstate
	ldr	x8, [x0, #40]
	cbnz	x8, Lbit_user_lock_BB2_4
; %bb.2:
	mov	x21, x0
	bl	_bit_lock
	adrp	x8, _next_owner@PAGE
	ldr	x9, [x8, _next_owner@PAGEOFF]
	adds	x22, x9, #1
	b.hs	Lbit_user_lock_BB2_14
; %bb.3:
	str	x22, [x8, _next_owner@PAGEOFF]
	bl	_bit_unlock
	mov	x0, x21
	str	x22, [x21, #40]
Lbit_user_lock_BB2_4:
	ldr	x21, [x0, #40]
	add	x0, x20, #80
	bl	_pthread_mutex_lock
	cbnz	w0, Lbit_user_lock_BB2_13
; %bb.5:
	ldr	x22, [x20, #160]
	add	x0, x20, #80
	bl	_pthread_mutex_unlock
	cmp	x22, x21
	b.eq	Lbit_user_lock_BB2_10
; %bb.6:
	mov	x0, x20
	bl	_pthread_mutex_lock
	cbnz	w0, Lbit_user_lock_BB2_11
; %bb.7:
	add	x0, x20, #80
	bl	_pthread_mutex_lock
	cbnz	w0, Lbit_user_lock_BB2_12
; %bb.8:
	str	x21, [x20, #160]
	add	x0, x20, #80
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	b	_pthread_mutex_unlock
Lbit_user_lock_BB2_9:
Lbit_user_lock_loh6:
	adrp	x0, l_bit_user_lock_.str.3@PAGE
Lbit_user_lock_loh7:
	add	x0, x0, l_bit_user_lock_.str.3@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_user_lock_BB2_10:
Lbit_user_lock_loh8:
	adrp	x0, l_bit_user_lock_.str.5@PAGE
Lbit_user_lock_loh9:
	add	x0, x0, l_bit_user_lock_.str.5@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_user_lock_BB2_11:
Lbit_user_lock_loh10:
	adrp	x0, l_bit_user_lock_.str.6@PAGE
Lbit_user_lock_loh11:
	add	x0, x0, l_bit_user_lock_.str.6@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_user_lock_BB2_12:
	mov	x0, x20
	bl	_leave
Lbit_user_lock_BB2_13:
Lbit_user_lock_loh12:
	adrp	x0, l_bit_user_lock_.str.4@PAGE
Lbit_user_lock_loh13:
	add	x0, x0, l_bit_user_lock_.str.4@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_user_lock_BB2_14:
	bl	_bit_unlock
Lbit_user_lock_loh14:
	adrp	x0, l_bit_user_lock_.str.10@PAGE
Lbit_user_lock_loh15:
	add	x0, x0, l_bit_user_lock_.str.10@PAGEOFF
	mov	x1, x19
	bl	_bit_die
	.loh AdrpAdd	Lbit_user_lock_loh6, Lbit_user_lock_loh7
	.loh AdrpAdd	Lbit_user_lock_loh8, Lbit_user_lock_loh9
	.loh AdrpAdd	Lbit_user_lock_loh10, Lbit_user_lock_loh11
	.loh AdrpAdd	Lbit_user_lock_loh12, Lbit_user_lock_loh13
	.loh AdrpAdd	Lbit_user_lock_loh14, Lbit_user_lock_loh15
                                        ; -- End function
	.p2align	2                               ; -- Begin function leave
_leave:                                 ; @leave
; %bb.0:
	b	_pthread_mutex_unlock
                                        ; -- End function
	.globl	_bit_user_lock_leave            ; -- Begin function bit_user_lock_leave
	.p2align	2
_bit_user_lock_leave:                   ; @bit_user_lock_leave
; %bb.0:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	x19, x1
	cbz	x0, Lbit_user_lock_BB4_14
; %bb.1:
	mov	x20, x0
	bl	_bit_tstate
	ldr	x8, [x0, #40]
	cbnz	x8, Lbit_user_lock_BB4_4
; %bb.2:
	mov	x21, x0
	bl	_bit_lock
	adrp	x8, _next_owner@PAGE
	ldr	x9, [x8, _next_owner@PAGEOFF]
	adds	x22, x9, #1
	b.hs	Lbit_user_lock_BB4_17
; %bb.3:
	str	x22, [x8, _next_owner@PAGEOFF]
	bl	_bit_unlock
	mov	x0, x21
	str	x22, [x21, #40]
Lbit_user_lock_BB4_4:
	ldr	x21, [x0, #40]
	add	x0, x20, #80
	bl	_pthread_mutex_lock
	cbnz	w0, Lbit_user_lock_BB4_15
; %bb.5:
	ldr	x8, [x20, #160]
	cbz	x8, Lbit_user_lock_BB4_9
; %bb.6:
	cmp	x8, x21
	b.ne	Lbit_user_lock_BB4_10
; %bb.7:
	mov	x0, x20
	bl	_pthread_mutex_unlock
	cbz	w0, Lbit_user_lock_BB4_11
; %bb.8:
	mov	w22, #0                         ; =0x0
Lbit_user_lock_loh16:
	adrp	x21, l_bit_user_lock_.str.9@PAGE
Lbit_user_lock_loh17:
	add	x21, x21, l_bit_user_lock_.str.9@PAGEOFF
	b	Lbit_user_lock_BB4_12
Lbit_user_lock_BB4_9:
	mov	w22, #0                         ; =0x0
Lbit_user_lock_loh18:
	adrp	x21, l_bit_user_lock_.str.7@PAGE
Lbit_user_lock_loh19:
	add	x21, x21, l_bit_user_lock_.str.7@PAGEOFF
	b	Lbit_user_lock_BB4_12
Lbit_user_lock_BB4_10:
	mov	w22, #0                         ; =0x0
Lbit_user_lock_loh20:
	adrp	x21, l_bit_user_lock_.str.8@PAGE
Lbit_user_lock_loh21:
	add	x21, x21, l_bit_user_lock_.str.8@PAGEOFF
	b	Lbit_user_lock_BB4_12
Lbit_user_lock_BB4_11:
	mov	x21, #0                         ; =0x0
	str	xzr, [x20, #160]
	mov	w22, #1                         ; =0x1
Lbit_user_lock_BB4_12:
	add	x0, x20, #80
	bl	_pthread_mutex_unlock
	tbz	w22, #0, Lbit_user_lock_BB4_16
; %bb.13:
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	ret
Lbit_user_lock_BB4_14:
Lbit_user_lock_loh22:
	adrp	x0, l_bit_user_lock_.str.3@PAGE
Lbit_user_lock_loh23:
	add	x0, x0, l_bit_user_lock_.str.3@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_user_lock_BB4_15:
Lbit_user_lock_loh24:
	adrp	x0, l_bit_user_lock_.str.4@PAGE
Lbit_user_lock_loh25:
	add	x0, x0, l_bit_user_lock_.str.4@PAGEOFF
	mov	x1, x19
	bl	_bit_die
Lbit_user_lock_BB4_16:
	mov	x0, x21
	mov	x1, x19
	bl	_bit_die
Lbit_user_lock_BB4_17:
	bl	_bit_unlock
Lbit_user_lock_loh26:
	adrp	x0, l_bit_user_lock_.str.10@PAGE
Lbit_user_lock_loh27:
	add	x0, x0, l_bit_user_lock_.str.10@PAGEOFF
	mov	x1, x19
	bl	_bit_die
	.loh AdrpAdd	Lbit_user_lock_loh16, Lbit_user_lock_loh17
	.loh AdrpAdd	Lbit_user_lock_loh18, Lbit_user_lock_loh19
	.loh AdrpAdd	Lbit_user_lock_loh20, Lbit_user_lock_loh21
	.loh AdrpAdd	Lbit_user_lock_loh22, Lbit_user_lock_loh23
	.loh AdrpAdd	Lbit_user_lock_loh24, Lbit_user_lock_loh25
	.loh AdrpAdd	Lbit_user_lock_loh26, Lbit_user_lock_loh27
                                        ; -- End function
	.section	__TEXT,__cstring,cstring_literals
l_bit_user_lock_.str:                                 ; @.str
	.asciz	"out of memory"

l_bit_user_lock_.str.1:                               ; @.str.1
	.asciz	"cannot create lock"

l_bit_user_lock_.str.2:                               ; @.str.2
	.asciz	"cannot create lock metadata"

l_bit_user_lock_.str.3:                               ; @.str.3
	.asciz	"invalid lock"

l_bit_user_lock_.str.4:                               ; @.str.4
	.asciz	"cannot inspect lock"

l_bit_user_lock_.str.5:                               ; @.str.5
	.asciz	"cannot enter a lock recursively"

l_bit_user_lock_.str.6:                               ; @.str.6
	.asciz	"cannot enter lock"

l_bit_user_lock_.str.7:                               ; @.str.7
	.asciz	"cannot leave an unlocked lock"

l_bit_user_lock_.str.8:                               ; @.str.8
	.asciz	"cannot leave a lock owned by another thread"

l_bit_user_lock_.str.9:                               ; @.str.9
	.asciz	"cannot leave lock"

.zerofill __DATA,__bss,_next_owner,8,3  ; @next_owner
l_bit_user_lock_.str.10:                              ; @.str.10
	.asciz	"lock owner tokens exhausted"
.text
// END GENERATED LOCKS

// BEGIN GENERATED DECIMAL
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_try_dec                    ; -- Begin function bit_try_dec
	.p2align	2
_bit_try_dec:                           ; @bit_try_dec
; %bb.0:
	sub	sp, sp, #64
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	mov	x19, x1
	mov	x21, x0
	bl	___error
	mov	x20, x0
	str	wzr, [x0]
	add	x1, sp, #8
	mov	x0, x21
	bl	_strtod
	ldr	x8, [sp, #8]
	cmp	x8, x21
	b.ne	Lbit_decimal_BB0_2
	b	Lbit_decimal_BB0_6
Lbit_decimal_BB0_1:                                 ;   in Loop: Header=BB0_2 Depth=1
	add	x8, x8, #1
Lbit_decimal_BB0_2:                                 ; =>This Inner Loop Header: Depth=1
	ldrb	w9, [x8]
	cmp	w9, #32
	b.eq	Lbit_decimal_BB0_1
; %bb.3:
	cbnz	w9, Lbit_decimal_BB0_7
; %bb.4:
	str	x8, [sp, #8]
	ldr	w8, [x20]
	cmp	w8, #34
	ccmp	w8, #0, #4, ne
	b.ne	Lbit_decimal_BB0_6
; %bb.5:
	fmov	x8, d0
	and	x8, x8, #0x7fffffffffffffff
	mov	x9, #9218868437227405312        ; =0x7ff0000000000000
	cmp	x8, x9
	b.ls	Lbit_decimal_BB0_8
Lbit_decimal_BB0_6:
	mov	x0, #0                          ; =0x0
	b	Lbit_decimal_BB0_9
Lbit_decimal_BB0_7:
	mov	x0, #0                          ; =0x0
	str	x8, [sp, #8]
	b	Lbit_decimal_BB0_9
Lbit_decimal_BB0_8:
	str	d0, [x19]
	mov	w0, #1                          ; =0x1
Lbit_decimal_BB0_9:
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	add	sp, sp, #64
	ret
                                        ; -- End function
	.globl	_bit_str_dec_checked            ; -- Begin function bit_str_dec_checked
	.p2align	2
_bit_str_dec_checked:                   ; @bit_str_dec_checked
; %bb.0:
	sub	sp, sp, #64
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	mov	x19, x1
	mov	x21, x0
	bl	___error
	mov	x20, x0
	str	wzr, [x0]
	add	x1, sp, #8
	mov	x0, x21
	bl	_strtod
	ldr	x8, [sp, #8]
	cmp	x8, x21
	b.ne	Lbit_decimal_BB1_2
	b	Lbit_decimal_BB1_6
Lbit_decimal_BB1_1:                                 ;   in Loop: Header=BB1_2 Depth=1
	add	x8, x8, #1
Lbit_decimal_BB1_2:                                 ; =>This Inner Loop Header: Depth=1
	ldrb	w9, [x8]
	cmp	w9, #32
	b.eq	Lbit_decimal_BB1_1
; %bb.3:
	cbnz	w9, Lbit_decimal_BB1_5
; %bb.4:
	str	x8, [sp, #8]
	ldr	w8, [x20]
	mov	w9, #1                          ; =0x1
	fmov	x10, d0
	and	x11, x10, #0x7fffffffffffffff
	mov	x12, #9218868437227405312       ; =0x7ff0000000000000
	cmp	x11, x12
	cset	w11, hi
	cmp	w8, #34
	ccmp	w8, #0, #4, ne
	csel	x0, x8, x10, ne
	csel	w8, w9, w11, ne
	b	Lbit_decimal_BB1_7
Lbit_decimal_BB1_5:
	str	x8, [sp, #8]
Lbit_decimal_BB1_6:
	mov	w8, #1                          ; =0x1
                                        ; implicit-def: $x0
Lbit_decimal_BB1_7:
	cbnz	w8, Lbit_decimal_BB1_9
; %bb.8:
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	add	sp, sp, #64
	ret
Lbit_decimal_BB1_9:
Lbit_decimal_loh0:
	adrp	x0, l_bit_decimal_.str@PAGE
Lbit_decimal_loh1:
	add	x0, x0, l_bit_decimal_.str@PAGEOFF
	mov	x1, x19
	bl	_bit_die
	.loh AdrpAdd	Lbit_decimal_loh0, Lbit_decimal_loh1
                                        ; -- End function
	.section	__TEXT,__cstring,cstring_literals
l_bit_decimal_.str:                                 ; @.str
	.asciz	"cannot convert string to dec"
.text
// END GENERATED DECIMAL
