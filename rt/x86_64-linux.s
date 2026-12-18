.intel_syntax noprefix
.text

# ─────────── среда выполнения bit (x86_64) ───────────
# аргументы: rdi, rsi, rdx, rcx, r8, r9; результат: rax
.p2align 4
_bit_ui_text_width:
    mov rsi, rcx
    jmp Lrt_no_system_font
_bit_ui_font_height:
    mov rsi, rdx
    jmp Lrt_no_system_font
_bit_ui_text:
    mov rsi, r9
Lrt_no_system_font:
    lea rdi, [rip + Lrt_efont]
    jmp _bit_die
.section .rodata
Lrt_colon: .asciz ": "
Lrt_sh: .asciz "sh"
Lrt_dashc: .asciz "-c"
Lrt_binsh: .asciz "/bin/sh"
Lrt_procdir: .asciz "/proc"
Lrt_fcomm: .asciz "/proc/%lld/comm"
Lrt_fmaps: .asciz "/proc/%lld/maps"
Lrt_fmem: .asciz "/proc/%lld/mem"
Lrt_fpid: .asciz "/proc/%lld"
Lrt_nl: .asciz "\012"
Lrt_espawn: .asciz "cannot start: "
Lrt_epread: .asciz "cannot read memory "
Lrt_epwrite: .asciz "cannot write to memory "
Lrt_ekill: .asciz "cannot stop "
Lrt_efont: .asciz "system fonts are available on macOS and Windows; use font(\"pixel\", size)"
.text
_bit_signal_handler:                 # async-signal-safe: set one aligned flag
    mov dword ptr [rip + Lrt_signalled], 1
    ret

_bit_signalled:
    xor eax, eax
    cmp dword ptr [rip + Lrt_signalled], 0
    setne al
    ret

_bit_signal_init:                    # Linux/glibc sigaction with SA_RESTART
    push rbp
    mov rbp, rsp
    sub rsp, 160
    mov rdi, rsp
    xor esi, esi
    mov edx, 152
    call memset@PLT
    lea rax, [rip + _bit_signal_handler]
    mov [rsp], rax
    mov dword ptr [rsp + 136], 0x10000000
    mov edi, 2                       # SIGINT
    mov rsi, rsp
    xor edx, edx
    call sigaction@PLT
    test eax, eax
    jnz 9f
    mov edi, 15                      # SIGTERM
    mov rsi, rsp
    xor edx, edx
    call sigaction@PLT
    test eax, eax
    jnz 9f
    add rsp, 160
    pop rbp
    ret
9:  add rsp, 160
    pop rbp
    lea rdi, [rip + Lrt_esignal]
    xor esi, esi
    jmp _bit_die

_bit_rt_ensure:                     # однократная подготовка ключа потока и замка строк
    cmp byte ptr [rip + Lrt_ready], 0
    jne 9f
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + Lrt_tkey]
    xor esi, esi
    call pthread_key_create@PLT
    lea rdi, [rip + Lrt_slock]
    xor esi, esi
    call pthread_mutex_init@PLT
    mov byte ptr [rip + Lrt_ready], 1
    add rsp, 16
    pop rbp
9:  ret

_bit_lock:
    push rbp
    mov rbp, rsp
    call _bit_rt_ensure
    lea rdi, [rip + Lrt_slock]
    call pthread_mutex_lock@PLT
    pop rbp
    ret

_bit_unlock:
    push rbp
    mov rbp, rsp
    lea rdi, [rip + Lrt_slock]
    call pthread_mutex_unlock@PLT
    pop rbp
    ret

_bit_tstate:                        # → блок состояния этого потока
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    call _bit_rt_ensure
    mov rdi, [rip + Lrt_tkey]
    call pthread_getspecific@PLT
    test rax, rax
    jnz 9f
    mov edi, 64
    call _bit_alloc
    mov rbx, rax
    mov rdi, rax
    xor esi, esi
    mov edx, 64
    call memset@PLT
    mov rdi, [rip + Lrt_tkey]
    mov rsi, rbx
    call pthread_setspecific@PLT
    mov rax, rbx
9:  add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_recover_enter:                 # rdi = frame allocated by the compiler
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov r12, rdi
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx]
    mov [r12 + 168], rax
    mov [rbx], r12
    mov rax, [rbx + 8]
    mov [r12 + 176], rax
    mov rax, r12
    pop r12
    pop rbx
    pop rbp
    ret

_bit_recover_leave:
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx]
    mov rax, [rax + 168]
    mov [rbx], rax
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_own_str:                       # rdi = stack record with string and previous pointer
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_tstate
    mov rcx, [rax + 8]
    mov [rbx + 8], rcx
    mov [rax + 8], rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_own_mas:                       # rdi = stack record with string and previous pointer
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_tstate
    mov rcx, [rax + 8]
    or rcx, 1
    mov [rbx + 8], rcx
    mov [rax + 8], rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_drop_owned:
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx + 8]
    mov rcx, [rax + 8]
    mov rdx, rcx
    and rcx, -2
    mov [rbx + 8], rcx
    mov rdi, [rax]
    add rsp, 8
    pop rbx
    pop rbp
    test rdx, 1
    jnz _bit_mas_release
    jmp _bit_drop_str

_bit_setjmp:                        # rdi = буфер → 0; сохраняет callee-saved, sp и адрес возврата
    mov [rdi], rbx
    mov [rdi + 8], rbp
    mov [rdi + 16], r12
    mov [rdi + 24], r13
    mov [rdi + 32], r14
    mov [rdi + 40], r15
    lea rdx, [rsp + 8]
    mov [rdi + 48], rdx
    mov rdx, [rsp]
    mov [rdi + 56], rdx
    xor eax, eax
    ret

_bit_longjmp:                       # rdi = буфер, rsi = значение → возврат из _bit_setjmp
    mov rbx, [rdi]
    mov rbp, [rdi + 8]
    mov r12, [rdi + 16]
    mov r13, [rdi + 24]
    mov r14, [rdi + 32]
    mov r15, [rdi + 40]
    mov rsp, [rdi + 48]
    mov rax, rsi
    jmp qword ptr [rdi + 56]

_bit_set_errcode:                   # rdi = pending code for the next raise; word 7 is scratch
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_tstate
    mov [rax + 56], rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_term_errcode:                  # → код последней пойманной ошибки (0 = без кода)
    push rbp
    mov rbp, rsp
    call _bit_tstate
    mov rax, [rax + 32]
    pop rbp
    ret

_bit_errno_map:                     # edi = код ошибки системы → 1 отказ, 2 таймаут, 3 нет маршрута, 0 без кода
    cmp edi, 111                     # ECONNREFUSED (Linux)
    je 1f
    cmp edi, 110                     # ETIMEDOUT (Linux)
    je 2f
    cmp edi, 101                     # ENETUNREACH (Linux)
    je 3f
    cmp edi, 113                     # EHOSTUNREACH (Linux)
    je 3f
    xor eax, eax
    ret
1:  mov eax, 1
    ret
2:  mov eax, 2
    ret
3:  mov eax, 3
    ret

_bit_errno_code:                    # → код ошибки системы из errno
    push rbp
    mov rbp, rsp
    call __errno_location@PLT
    mov edi, dword ptr [rax]
    pop rbp
    jmp _bit_errno_map

# Checked user locks are generated from rt/lock/native.c.
_bit_thread_start:                  # rdi = code -> stable thread token
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    # No bit thread can start before the shared registry and TLS key exist.
    call _bit_rt_ensure
    mov edi, 128
    call _bit_alloc
    mov r12, rax
    mov qword ptr [r12 + 24], 0
    mov qword ptr [r12 + 32], 0
    mov qword ptr [r12 + 120], 0
    lea rdi, [r12 + 40]
    xor esi, esi
    call pthread_cond_init@PLT
    test eax, eax
    jnz 8f
    lea rdi, [r12 + 16]
    xor esi, esi
    lea rdx, [rip + _bit_thread_run]
    mov rcx, rbx
    call pthread_create@PLT
    test eax, eax
    jnz 9f
    call _bit_lock
    mov r13, [rip + Lrt_thread_next]
    lea rax, [r13 + 1]
    mov [rip + Lrt_thread_next], rax
    mov [r12 + 8], r13
    mov rax, [rip + Lrt_thread_list]
    mov [r12], rax
    mov [rip + Lrt_thread_list], r12
    call _bit_unlock
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [r12 + 40]
    call pthread_cond_destroy@PLT
8:  mov rdi, r12
    call free@PLT
    lea rdi, [rip + Lrt_ethread]
    xor esi, esi
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_thread_run:                    # rdi = код потока
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    call rdi
    # State is optional: do not allocate it just to destroy it.
    mov rdi, [rip + Lrt_tkey]
    call pthread_getspecific@PLT
    test rax, rax
    jz 1f
    mov rbx, rax
    mov rdi, [rbx + 48]
    call free@PLT
    mov rdi, rbx
    call free@PLT
1:
    xor eax, eax
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_thread_wait:                   # rdi = stable token; completed tokens are no-ops
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call _bit_lock
    mov r12, [rip + Lrt_thread_list]
1:  test r12, r12
    jz 8f
    cmp [r12 + 8], rbx
    je 2f
    mov r12, [r12]
    jmp 1b
2:  inc qword ptr [r12 + 24]
    xor r13d, r13d
    cmp qword ptr [r12 + 32], 0
    jne 4f
    mov qword ptr [r12 + 32], 1
    call _bit_unlock
    mov rdi, [r12 + 16]
    xor esi, esi
    call pthread_join@PLT
    mov r13d, eax
    call _bit_lock
    mov [r12 + 120], r13
    mov qword ptr [r12 + 32], 2
    lea rdi, [r12 + 40]
    call pthread_cond_broadcast@PLT
    jmp 6f
4:  cmp qword ptr [r12 + 32], 2
    je 5f
    lea rdi, [r12 + 40]
    lea rsi, [rip + Lrt_slock]
    call pthread_cond_wait@PLT
    test eax, eax
    jz 4b
    mov r13d, eax
    jmp 6f
5:  mov r13, [r12 + 120]
6:  dec qword ptr [r12 + 24]
    jnz 7f
    lea r14, [rip + Lrt_thread_list]
61: mov rax, [r14]
    cmp rax, r12
    je 62f
    mov r14, rax
    jmp 61b
62: mov rax, [r12]
    mov [r14], rax
    call _bit_unlock
    lea rdi, [r12 + 40]
    call pthread_cond_destroy@PLT
    mov rdi, r12
    call free@PLT
    jmp 9f
7:  call _bit_unlock
    jmp 9f
8:  call _bit_unlock
    xor r13d, r13d
9:  test r13, r13
    jnz 10f
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
10: lea rdi, [rip + Lrt_ewait_thread]
    xor esi, esi
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_term_raw:                      # rdi = 1 сырой режим, 0 обычный
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 136
    mov ebx, edi
    xor edi, edi
    lea rsi, [rsp]
    call tcgetattr@PLT
    test eax, eax
    js 9f
    mov eax, [rsp + 12]              # c_lflag (Linux)
    test ebx, ebx
    jz 1f
    and eax, -11                    # снять ICANON|ECHO (Linux)
    jmp 2f
1:  or eax, 10                      # вернуть ICANON|ECHO (Linux)
2:  mov [rsp + 12], eax
    xor edi, edi
    xor esi, esi
    lea rdx, [rsp]
    call tcsetattr@PLT
9:  add rsp, 136
    pop rbx
    pop rbp
    ret

_bit_term_key:                      # → строка из одного символа
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov edi, 8
    call _bit_alloc
    mov rbx, rax
    xor edi, edi
    mov rsi, rbx
    mov edx, 1
    call read@PLT
    cmp eax, 1
    jl 9f
    movzx ecx, byte ptr [rbx]
    mov r13d, 1
    cmp ecx, 0xF0
    jb 1f
    mov r13d, 4
    jmp 3f
1:  cmp ecx, 0xE0
    jb 2f
    mov r13d, 3
    jmp 3f
2:  cmp ecx, 0xC0
    jb 3f
    mov r13d, 2
3:  mov r12d, 1
4:  cmp r12d, r13d
    jge 8f
    xor edi, edi
    lea rsi, [rbx + r12]
    mov edx, 1
    call read@PLT
    cmp eax, 1
    jl 8f
    inc r12d
    jmp 4b
8:  mov byte ptr [rbx + r12], 0
    mov rax, rbx
    jmp 10f
9:  mov byte ptr [rbx], 0
    mov rax, rbx
10: add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_term_error:                    # → копия текста последней пойманной ошибки ("" если не было)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    call _bit_tstate
    mov rbx, [rax + 16]
    test rbx, rbx
    jnz 1f
    mov edi, 1
    call _bit_alloc
    mov byte ptr [rax], 0
    jmp 2f
1:  mov rdi, rbx
    call strlen@PLT
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_die:                           # rdi = сообщение, rsi = строка программы
    xor edx, edx
Lrt_die_common:                     # rdx = owned message allocation, or null
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx]
    test rax, rax
    jz 5f
    mov [rbx + 16], r12
    mov [rbx + 24], r13
    mov rcx, [rbx + 56]
    mov [rbx + 32], rcx
    mov qword ptr [rbx + 56], 0
    mov rcx, [rax + 168]
    mov [rbx], rcx
    mov r13, rax
    # Install the new error before unwinding the argument's managed reference.
    mov rdi, [rbx + 48]
    mov [rbx + 48], r14
    test rdi, rdi
    jz 1f
    call free@PLT
1:  mov rcx, [rbx + 8]
    cmp rcx, [r13 + 176]
    je 2f
    call _bit_drop_owned
    jmp 1b
2:  mov rdi, r13
    mov esi, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_longjmp
5:  xor edi, edi
    call fflush@PLT
    mov rax, [rip + stderr@GOTPCREL]
    mov rdi, [rax]
    lea rsi, [rip + Lrt_die]
    mov rdx, r13
    mov rcx, r12
    xor eax, eax
    call fprintf@PLT
    mov edi, 1
    call exit@PLT

_bit_fail:                          # rdi = текст ошибки (строка bit), rsi = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    call strlen@PLT
    lea r13, [rax + 1]
    mov rdi, r13
    call malloc@PLT
    test rax, rax
    jz 1f
    mov r14, rax
    mov rdi, rax
    mov rsi, rbx
    mov rdx, r13
    call memcpy@PLT
    mov rbx, r14
    mov rdx, r14
    jmp 2f
1:  lea rbx, [rip + Lrt_oom]
    xor edx, edx
2:  mov rdi, rbx
    mov rsi, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp Lrt_die_common

_bit_oom:
    and rsp, -16
    lea rdi, [rip + Lrt_oom]
    xor esi, esi
    call _bit_die

_bit_key_cmp:                       # rdi=a, rsi=b, rdx=вид → eax (-1, 0, 1)
    cmp rdx, 2
    je 1f
    cmp rdi, rsi
    jl 3f
    jg 4f
    xor eax, eax
    ret
1:  movzx eax, byte ptr [rdi]
    movzx ecx, byte ptr [rsi]
    cmp eax, ecx
    jl 3f
    jg 4f
    test eax, eax
    jz 5f
    inc rdi
    inc rsi
    jmp 1b
5:  xor eax, eax
    ret
3:  mov eax, -1
    ret
4:  mov eax, 1
    ret

_bit_mas_sort_by:                   # rdi=значения, rsi=ключи, rdx=вид, rcx=убывание, r8=строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72
    mov rbx, rdi
    mov r12, rsi
    mov [rsp], rdx
    mov [rsp + 8], rcx
    mov r14, [rbx + 8]
    mov rax, [r12 + 8]
    cmp r14, rax
    jle 1f
    mov r14, rax
1:  mov r15, 1
2:  cmp r15, r14
    jge 9f
    mov rax, [rbx]
    mov rdx, [rax + r15*8]
    mov [rsp + 16], rdx
    mov rax, [r12]
    mov rdx, [rax + r15*8]
    mov [rsp + 24], rdx
    mov rcx, r15
3:  test rcx, rcx
    jz 6f
    dec rcx
    mov [rsp + 32], rcx
    mov rax, [r12]
    mov rdi, [rax + rcx*8]
    mov rsi, [rsp + 24]
    mov rdx, [rsp]
    call _bit_key_cmp
    cmp qword ptr [rsp + 8], 0
    je 31f
    neg eax
31: test eax, eax
    jle 7f
    mov rcx, [rsp + 32]
    mov rax, [r12]
    mov rdx, [rax + rcx*8]
    mov [rax + rcx*8 + 8], rdx
    mov rax, [rbx]
    mov rdx, [rax + rcx*8]
    mov [rax + rcx*8 + 8], rdx
    jmp 3b
6:  xor ecx, ecx
    jmp 52f
7:  inc rcx
52: mov rax, [r12]
    mov rdx, [rsp + 24]
    mov [rax + rcx*8], rdx
    mov rax, [rbx]
    mov rdx, [rsp + 16]
    mov [rax + rcx*8], rdx
    inc r15
    jmp 2b
9:  add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_map_keys:                      # rdi=словарь, rsi=строка → mas строк
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r13, rsi
    mov r12, [rbx + 8]
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    xor r15d, r15d
1:  cmp r15, r12
    jge 2f
    mov rax, [rbx]
    mov rax, [rax + r15*8]
    mov rax, [rbx]
    mov rax, [rax + r15*8]
    mov rsi, [rax]
    mov rdi, r14
    mov rdx, r13
    call _bit_mas_add
    inc r15
    jmp 1b
2:  mov rax, r14
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_map_values:                    # rdi=словарь, rsi=вид значения, rdx=строка → mas
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov [rsp], rsi                  # вид значения
    mov r13, rdx
    mov r12, [rbx + 8]
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    xor r15d, r15d
1:  cmp r15, r12
    jge 2f
    mov rax, [rbx]
    mov rax, [rax + r15*8]
    mov rsi, [rax + 8]
    mov [rsp + 8], rsi
3:  mov rdi, r14
    mov rdx, r13
    call _bit_mas_add
    inc r15
    jmp 1b
2:  mov rax, r14
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_map_find:                      # map, key -> index or -1; от 8 записей — через хеш-индекс в [map+24]
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov r15, rdi
    mov rbx, [rdi]
    mov r12, [rdi + 8]
    mov r13, rsi
    cmp r12, 8
    jge 5f
    xor r14d, r14d
1:  cmp r14, r12
    jge 2f
    mov rdi, [rbx + r14*8]
    mov rdi, [rdi]
    mov rsi, r13
    call _bit_str_eq
    test rax, rax
    jnz 3f
    inc r14
    jmp 1b
2:  mov r14, -1
3:  mov rax, r14
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
5:  mov rax, [r15 + 24]
    test rax, rax
    jns 6f
    mov rdi, r15
    call _bit_map_index_build
6:  mov r15, rax
    mov rdi, r13
    call _bit_str_hash
    and rax, [r15]
    mov r14, rax
7:  mov rcx, [r15 + r14*8 + 8]
    test rcx, rcx
    jz 2b
    dec rcx
    mov [rsp], rcx
    mov rdi, [rbx + rcx*8]
    mov rdi, [rdi]
    mov rsi, r13
    call _bit_str_eq
    test rax, rax
    jnz 8f
    inc r14
    and r14, [r15]
    jmp 7b
8:  mov r14, [rsp]
    jmp 3b

_bit_str_hash:                      # rdi = строка → 64-битный хеш FNV-1a
    mov rax, 0xcbf29ce484222325
    mov rcx, 0x100000001b3
1:  movzx edx, byte ptr [rdi]
    test edx, edx
    jz 2f
    xor rax, rdx
    imul rax, rcx
    inc rdi
    jmp 1b
2:  mov rdx, rax
    shr rdx, 29
    xor rax, rdx
    ret

_bit_map_index_build:               # rdi = словарь → новый хеш-индекс: [маска, позиция+1 …]
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, [rbx + 8]
    mov r13, 16
    lea rax, [r12 + r12 + 2]
1:  cmp r13, rax
    jae 2f
    shl r13, 1
    jmp 1b
2:  lea rdi, [r13 + 1]
    mov esi, 8
    call calloc@PLT
    test rax, rax
    jnz 3f
    call _bit_oom
3:  mov r14, rax
    lea rcx, [r13 - 1]
    mov [r14], rcx
    mov [rbx + 24], r14
    xor r15d, r15d
4:  cmp r15, r12
    jae 7f
    mov rax, [rbx]
    mov rdi, [rax + r15*8]
    mov rdi, [rdi]
    call _bit_str_hash
5:  and rax, [r14]
    cmp qword ptr [r14 + rax*8 + 8], 0
    je 6f
    inc rax
    jmp 5b
6:  lea rcx, [r15 + 1]
    mov [r14 + rax*8 + 8], rcx
    inc r15
    jmp 4b
7:  mov rax, r14
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_map_index_drop:                # rdi = словарь: выбросить хеш-индекс, он построится заново
    mov rax, [rdi + 24]
    test rax, rax
    js 1f
    push rbp
    mov rbp, rsp
    mov qword ptr [rdi + 24], -1
    mov rdi, rax
    call free@PLT
    pop rbp
1:  ret

_bit_map_index_add:                 # rdi = словарь: последняя запись — новая, добавить её в индекс
    mov rax, [rdi + 24]
    test rax, rax
    js 9f
    mov rcx, [rdi + 8]
    lea rdx, [rcx + rcx]
    cmp rdx, [rax]
    ja _bit_map_index_drop
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rax
    lea r12, [rcx - 1]
    mov rax, [rdi]
    mov rdi, [rax + r12*8]
    mov rdi, [rdi]
    call _bit_str_hash
1:  and rax, [rbx]
    cmp qword ptr [rbx + rax*8 + 8], 0
    je 2f
    inc rax
    jmp 1b
2:  lea rcx, [r12 + 1]
    mov [rbx + rax*8 + 8], rcx
    pop r12
    pop rbx
    pop rbp
9:  ret

_bit_value_retain:                   # value, kind: 0 scalar, 1 string, 2 managed object
    cmp rsi, 1
    je _bit_str_retain
    cmp rsi, 2
    je _bit_mas_retain
    mov rax, rdi
    ret

_bit_value_release:
    cmp rsi, 1
    je _bit_str_release
    cmp rsi, 2
    je _bit_mas_release
    ret

_bit_map_entry_release:              # registry kind, entry (outside registry lock)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, [r12]
    call _bit_str_release
    mov rdi, [r12 + 8]
    lea rsi, [rbx - 2]
    call _bit_value_release
    mov rdi, r12
    call free@PLT
    pop r12
    pop rbx
    pop rbp
    ret

_bit_map_set:                       # map, key, value, source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call _bit_mas_kind
    mov r15, rax
    mov rdi, rbx
    mov rsi, r12
    call _bit_map_find
    test rax, rax
    js 1f
    mov rcx, [rbx]
    mov rcx, [rcx + rax*8]
    mov [rsp], rcx
    mov rdi, r13
    lea rsi, [r15 - 2]
    call _bit_value_retain
    mov rcx, [rsp]
    mov rdi, [rcx + 8]
    mov [rcx + 8], r13
    lea rsi, [r15 - 2]
    call _bit_value_release
    jmp 2f
1:  mov edi, 16
    call _bit_alloc
    mov [rsp], rax
    mov [rax], r12
    mov [rax + 8], r13
    mov rdi, r12
    call _bit_str_retain
    mov rdi, r13
    lea rsi, [r15 - 2]
    call _bit_value_retain
    mov rdi, rbx
    mov rsi, [rsp]
    mov rdx, r14
    call _bit_mas_add
    mov rdi, rbx
    call _bit_map_index_add
2:  mov rax, rbx
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_map_remove:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    call _bit_map_find
    test rax, rax
    js 1f
    mov rcx, [rbx]
    mov r12, [rcx + rax*8]
    mov rdi, rbx
    mov rsi, rax
    call _bit_mas_remove
    mov rdi, rbx
    call _bit_map_index_drop
    mov rdi, rbx
    call _bit_mas_kind
    mov rdi, rax
    mov rsi, r12
    call _bit_map_entry_release
1:  mov rax, rbx
    pop r12
    pop rbx
    pop rbp
    ret

_bit_random_seed:                   # Hash a UTF-8 seed word with FNV-1a.
    mov rax, 0xcbf29ce484222325
    mov rcx, 0x100000001b3
1:  movzx edx, byte ptr [rdi]
    test edx, edx
    jz 2f
    xor rax, rdx
    imul rax, rcx
    inc rdi
    jmp 1b
2:  mov [rip + Lrt_random_state], rax
    mov qword ptr [rip + Lrt_random_ready], 1
    ret

_bit_random_next:                   # SplitMix64 with unsigned wrapping arithmetic.
    mov rcx, 0x9e3779b97f4a7c15
    add rcx, [rip + Lrt_random_state]
    mov [rip + Lrt_random_state], rcx
    mov rax, rcx
    shr rax, 30
    xor rax, rcx
    mov rcx, 0xbf58476d1ce4e5b9
    imul rax, rcx
    mov rcx, rax
    shr rcx, 27
    xor rax, rcx
    mov rcx, 0x94d049bb133111eb
    imul rax, rcx
    mov rcx, rax
    shr rcx, 31
    xor rax, rcx
    ret

_bit_random_range:                  # Inclusive signed bounds, source line.
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    mov r13, rdx
    cmp rdi, rsi
    jg 9f
    mov r12, rsi
    sub r12, rdi
    inc r12
    cmp qword ptr [rip + Lrt_random_ready], 0
    jne 2f
    mov rdi, rsp
    mov esi, 16
    call getentropy@PLT
    test eax, eax
    jnz 8f
    xor ecx, ecx
1:  movzx eax, byte ptr [rsp + rcx]
    and eax, 15
    add eax, 97
    mov [rsp + rcx], al
    inc ecx
    cmp ecx, 16
    jne 1b
    mov byte ptr [rsp + 16], 0
    mov rdi, rsp
    call _bit_random_seed
2:  test r12, r12
    jz 4f
    # Rejection avoids modulo bias. A zero width denotes the entire num range.
    mov rax, r12
    neg rax
    xor edx, edx
    div r12
    mov r14, rdx
3:  call _bit_random_next
    cmp rax, r14
    jb 3b
    xor edx, edx
    div r12
    mov rax, rdx
    jmp 5f
4:  call _bit_random_next
5:  add rax, rbx
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_random_entropy]
    jmp 7f
9:  lea rdi, [rip + Lrt_random_bounds]
7:  mov rsi, r13
    call _bit_die


# String ownership registry. Unknown pointers (literals and borrowed values) are ignored.
# Node layout: payload, references, next. Ownership adoption is explicit and idempotent.
_bit_str_find_raw:
    xor eax, eax
    cmp rdi, [rip + Lrt_str_low]
    jb 2f
    cmp rdi, [rip + Lrt_str_high]
    ja 2f
    mov rax, [rip + Lrt_str_registry]
    test rax, rax
    jz 2f
    mov rcx, rdi
    shr rcx, 4
    mov rdx, rdi
    shr rdx, 20
    xor rcx, rdx
    and ecx, 1048575
    mov rax, [rax + rcx*8]
1:  test rax, rax
    jz 2f
    cmp [rax], rdi
    je 2f
    mov rax, [rax + 16]
    jmp 1b
2:  ret

_bit_str_find:                      # rdi = указатель → запись реестра или 0 (под замком)
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_lock
    mov rdi, rbx
    call _bit_str_find_raw
    mov [rsp], rax
    call _bit_unlock
    mov rax, [rsp]
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_str_retain:
    mov rax, rdi
    cmp rdi, [rip + Lrt_str_low]
    jb 3f
    cmp rdi, [rip + Lrt_str_high]
    ja 3f
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_str_find
    test rax, rax
    jz 1f
    mov rdi, rbx
    call _bit_lock
    mov rdi, rbx
    call _bit_str_find_raw
    test rax, rax
    jz 4f
    inc qword ptr [rax + 8]
4:  call _bit_unlock
1:  mov rax, rbx
    add rsp, 8
    pop rbx
    pop rbp
3:  ret

_bit_str_adopt:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    test rdi, rdi
    jz 2f
    call _bit_lock
    mov rdi, rbx
    call _bit_str_find_raw
    test rax, rax
    jnz 3f
    mov r12, [rip + Lrt_str_registry]
    test r12, r12
    jnz 1f
    mov edi, 1048576
    mov esi, 8
    call calloc@PLT
    test rax, rax
    jz _bit_oom
    mov r12, rax
    mov [rip + Lrt_str_registry], rax
1:  mov r13, rbx
    shr r13, 4
    mov rax, rbx
    shr rax, 20
    xor r13, rax
    and r13d, 1048575
    mov edi, 24
    call _bit_alloc
    mov [rax], rbx
    mov qword ptr [rax + 8], 1
    mov rcx, [r12 + r13*8]
    mov [rax + 16], rcx
    mov [r12 + r13*8], rax
    # Conservative bounds never shrink: pointers outside them cannot be owned strings.
    mov rax, [rip + Lrt_str_low]
    cmp rbx, rax
    cmovb rax, rbx
    mov [rip + Lrt_str_low], rax
    mov rax, [rip + Lrt_str_high]
    cmp rbx, rax
    cmova rax, rbx
    mov [rip + Lrt_str_high], rax
3:  call _bit_unlock
2:  mov rax, rbx
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_release:
    cmp rdi, [rip + Lrt_str_low]
    jb 3f
    cmp rdi, [rip + Lrt_str_high]
    ja 3f
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    call _bit_lock
    mov r12, [rip + Lrt_str_registry]
    test r12, r12
    jz 2f
    mov rcx, rbx
    shr rcx, 4
    mov rax, rbx
    shr rax, 20
    xor rcx, rax
    and ecx, 1048575
    lea r12, [r12 + rcx*8]
1:  mov rax, [r12]
    test rax, rax
    jz 2f
    cmp [rax], rbx
    je 4f
    lea r12, [rax + 16]
    jmp 1b
4:  dec qword ptr [rax + 8]
    jnz 2f
    mov rcx, [rax + 16]
    mov [r12], rcx
    mov rdi, rax
    call free@PLT
    mov rdi, rbx
    call free@PLT
2:  call _bit_unlock
    pop r12
    pop rbx
    pop rbp
3:  ret

_bit_alloc:                         # rdi = байты → rax = память
    push rbp
    mov rbp, rsp
    call malloc@PLT
    test rax, rax
    jz _bit_oom
    pop rbp
    ret

_bit_print:                         # rdi = строка
    push rbp
    mov rbp, rsp
    call puts@PLT
    pop rbp
    ret

_bit_num_str:                       # rdi = num → строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov edi, 32
    call _bit_alloc
    mov r12, rax
    mov rdi, rax
    mov esi, 32
    lea rdx, [rip + Lrt_lld]
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rax, r12
    pop r12
    pop rbx
    pop rbp
    ret

_bit_dec_str:                       # rdi = биты dec → самая короткая точная запись
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov edi, 48
    call _bit_alloc
    mov r12, rax
    mov r13d, 15
1:  mov rdi, r12
    mov esi, 44
    lea rdx, [rip + Lrt_gp]
    mov ecx, r13d
    movq xmm0, rbx
    mov eax, 1
    call snprintf@PLT
    cmp r13d, 17
    jge 2f
    mov rdi, r12
    xor esi, esi
    call strtod@PLT
    movq rax, xmm0
    cmp rax, rbx
    je 2f
    inc r13d
    jmp 1b
2:  mov rdi, r12
    lea rsi, [rip + Lrt_decch]
    call strpbrk@PLT
    test rax, rax
    jnz 3f
    mov rdi, r12
    lea rsi, [rip + Lrt_dot0]
    call strcat@PLT
3:  mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_bool_str:                      # rdi = bool → строка
    lea rax, [rip + Lrt_true]
    test rdi, rdi
    jnz 1f
    lea rax, [rip + Lrt_false]
1:  ret

_bit_string_str:
    mov rax, rdi
    ret

_bit_to_str:                        # rdi = значение, rsi = вид (0 num, 1 dec, 2 string, 3 bool)
    cmp rsi, 16
    jae Lto_str_enum
    cmp rsi, 0
    je _bit_num_str
    cmp rsi, 1
    je _bit_dec_str
    cmp rsi, 3
    je _bit_bool_str
    mov rax, rdi
    ret
Lto_str_enum:
    mov rax, [rsi + rdi*8]
    ret

_bit_cat:                           # rdi = a, rsi = b → новая строка a+b
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call strlen@PLT
    mov r13, rax
    mov rdi, r12
    call strlen@PLT
    mov r14, rax
    lea rdi, [r13 + r14 + 1]
    call _bit_alloc
    mov r15, rax
    mov rdi, r15
    mov rsi, rbx
    mov rdx, r13
    call memcpy@PLT
    lea rdi, [r15 + r13]
    mov rsi, r12
    lea rdx, [r14 + 1]
    call memcpy@PLT
    mov rax, r15
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_eq:                        # rdi, rsi = строки → 1 если равны
    push rbp
    mov rbp, rsp
    call strcmp@PLT
    test eax, eax
    sete al
    movzx eax, al
    pop rbp
    ret

_bit_str_starts:                    # rdi=строка, rsi=начало → 1/0
1:  movzx eax, byte ptr [rsi]
    test al, al
    jz 2f
    movzx ecx, byte ptr [rdi]
    cmp al, cl
    jne 3f
    inc rdi
    inc rsi
    jmp 1b
2:  mov eax, 1
    ret
3:  xor eax, eax
    ret

_bit_str_ends:                      # rdi=строка, rsi=конец → 1/0
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rsi
    call strlen@PLT
    mov r13, rax
    mov rdi, rbx
    call strlen@PLT
    cmp r13, rax
    jg 3f
    lea rdi, [rbx + rax]
    sub rdi, r13
    mov rsi, r12
    mov rcx, r13
1:  test rcx, rcx
    jz 2f
    movzx edx, byte ptr [rdi]
    movzx r8d, byte ptr [rsi]
    cmp dl, r8b
    jne 3f
    inc rdi
    inc rsi
    dec rcx
    jmp 1b
2:  mov eax, 1
    jmp 4f
3:  xor eax, eax
4:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_trim:                      # rdi=строка → новая строка без краёв-пробелов
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
1:  movzx eax, byte ptr [r12]
    cmp al, 0x20
    je 2f
    cmp al, 0x09
    je 2f
    cmp al, 0x0A
    je 2f
    cmp al, 0x0D
    je 2f
    jmp 3f
2:  inc r12
    jmp 1b
3:  mov rdi, r12
    call strlen@PLT
    mov r13, rax
4:  test r13, r13
    jz 6f
    movzx eax, byte ptr [r12 + r13 - 1]
    cmp al, 0x20
    je 5f
    cmp al, 0x09
    je 5f
    cmp al, 0x0A
    je 5f
    cmp al, 0x0D
    je 5f
    jmp 6f
5:  dec r13
    jmp 4b
6:  lea rdi, [r13 + 1]
    call _bit_alloc
    mov r14, rax
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call memcpy@PLT
    mov byte ptr [r14 + r13], 0
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_substr:                        # rdi=указатель, rsi=длина → новая строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [r12 + 1]
    call _bit_alloc
    mov r13, rax
    mov rdi, rax
    mov rsi, rbx
    mov rdx, r12
    call memcpy@PLT
    mov byte ptr [r13 + r12], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_index:                     # rdi=строка, rsi=подстрока → номер символа или -1
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rsi                    # подстрока
    xor r14d, r14d                  # счётчик символов
    movzx eax, byte ptr [r12]
    test eax, eax
    jz 8f                           # пустая подстрока — вхождение с нуля
1:  movzx eax, byte ptr [rdi]
    test eax, eax
    jz 7f                           # конец строки — нет вхождения
    mov rbx, rdi
    mov r13, r12
2:  movzx eax, byte ptr [r13]
    test eax, eax
    jz 6f                           # подстрока кончилась — нашли
    movzx ecx, byte ptr [rbx]
    cmp al, cl
    jne 3f
    inc rbx
    inc r13
    jmp 2b
3:  movzx eax, byte ptr [rdi]
    and eax, 0xC0
    cmp eax, 0x80
    je 4f                           # продолжение символа — не считаем
    inc r14
4:  inc rdi
    jmp 1b
6:  mov rax, r14
    jmp 9f
7:  mov rax, -1
    jmp 9f
8:  xor eax, eax
9:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_contains:                  # rdi=строка, rsi=подстрока → 1/0
    push rbp
    mov rbp, rsp
    call _bit_str_index
    cmp rax, -1
    jne 1f
    xor eax, eax
    pop rbp
    ret
1:  mov eax, 1
    pop rbp
    ret

_bit_str_upper:                     # rdi=строка → новая строка в верхнем регистре
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call strlen@PLT
    mov r12, rax
    lea rdi, [r12 + 1]
    call _bit_alloc
    mov r13, rax
    xor r14d, r14d
1:  cmp r14, r12
    jge 3f
    movzx eax, byte ptr [rbx + r14]
    cmp al, 97                      # 'a'
    jb 2f
    cmp al, 122                     # 'z'
    ja 2f
    sub al, 32
2:  mov [r13 + r14], al
    inc r14
    jmp 1b
3:  mov byte ptr [r13 + r12], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_lower:                     # rdi=строка → новая строка в нижнем регистре
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call strlen@PLT
    mov r12, rax
    lea rdi, [r12 + 1]
    call _bit_alloc
    mov r13, rax
    xor r14d, r14d
1:  cmp r14, r12
    jge 3f
    movzx eax, byte ptr [rbx + r14]
    cmp al, 65                      # 'A'
    jb 2f
    cmp al, 90                      # 'Z'
    ja 2f
    add al, 32
2:  mov [r13 + r14], al
    inc r14
    jmp 1b
3:  mov byte ptr [r13 + r12], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_code:                      # rdi=строка, rsi=строка программы → код первого символа
    push rbp
    mov rbp, rsp
    push rbx
    mov rbx, rsi
    movzx eax, byte ptr [rdi]
    test eax, eax
    jz 9f
    cmp eax, 0x80
    jae 1f
    pop rbx
    pop rbp
    ret
1:  and eax, 0xE0
    cmp eax, 0xC0
    jne 2f
    movzx eax, byte ptr [rdi]
    and eax, 0x1F
    shl eax, 6
    movzx ecx, byte ptr [rdi + 1]
    and ecx, 0x3F
    or eax, ecx
    pop rbx
    pop rbp
    ret
2:  movzx eax, byte ptr [rdi]
    and eax, 0xF0
    cmp eax, 0xE0
    jne 3f
    movzx eax, byte ptr [rdi]
    and eax, 0x0F
    shl eax, 12
    movzx ecx, byte ptr [rdi + 1]
    and ecx, 0x3F
    shl ecx, 6
    or eax, ecx
    movzx ecx, byte ptr [rdi + 2]
    and ecx, 0x3F
    or eax, ecx
    pop rbx
    pop rbp
    ret
3:  movzx eax, byte ptr [rdi]
    and eax, 0x07
    shl eax, 18
    movzx ecx, byte ptr [rdi + 1]
    and ecx, 0x3F
    shl ecx, 12
    or eax, ecx
    movzx ecx, byte ptr [rdi + 2]
    and ecx, 0x3F
    shl ecx, 6
    or eax, ecx
    movzx ecx, byte ptr [rdi + 3]
    and ecx, 0x3F
    or eax, ecx
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ecode_empty]
    mov rsi, rbx
    pop rbx
    pop rbp
    jmp _bit_die

_bit_num_char:                      # rdi=код, rsi=строка программы → строка из одного символа
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov r13, rsi
    mov rbx, rdi
    test rbx, rbx
    js 9f
    mov rax, 1114111
    cmp rbx, rax
    jg 9f
    mov edi, 5
    call _bit_alloc
    mov r12, rax
    cmp rbx, 0x80
    jb 1f
    cmp rbx, 0x800
    jb 2f
    cmp rbx, 0x10000
    jb 3f
    mov rax, rbx
    shr rax, 18
    or al, 0xF0
    mov [r12], al
    mov rax, rbx
    shr rax, 12
    and al, 0x3F
    or al, 0x80
    mov [r12 + 1], al
    mov rax, rbx
    shr rax, 6
    and al, 0x3F
    or al, 0x80
    mov [r12 + 2], al
    mov rax, rbx
    and al, 0x3F
    or al, 0x80
    mov [r12 + 3], al
    mov byte ptr [r12 + 4], 0
    jmp 8f
1:  mov [r12], bl
    mov byte ptr [r12 + 1], 0
    jmp 8f
2:  mov rax, rbx
    shr rax, 6
    or al, 0xC0
    mov [r12], al
    mov rax, rbx
    and al, 0x3F
    or al, 0x80
    mov [r12 + 1], al
    mov byte ptr [r12 + 2], 0
    jmp 8f
3:  mov rax, rbx
    shr rax, 12
    or al, 0xE0
    mov [r12], al
    mov rax, rbx
    shr rax, 6
    and al, 0x3F
    or al, 0x80
    mov [r12 + 1], al
    mov rax, rbx
    and al, 0x3F
    or al, 0x80
    mov [r12 + 2], al
    mov byte ptr [r12 + 3], 0
8:  mov rax, r12
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_echar_range]
    mov rsi, r13
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_str_pad:                       # rdi=строка, rsi=ширина, rdx=заполнитель, rcx=строка → строка
    mov r8d, 1
    jmp _bit_str_pad_do

_bit_str_pad_left:                  # rdi=строка, rsi=ширина, rdx=заполнитель, rcx=строка
    xor r8d, r8d
    jmp _bit_str_pad_do

_bit_str_pad_do:                    # rdi=строка, rsi=ширина в символах, rdx=заполнитель, rcx=строка, r8=направление
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72
    mov rbx, rdi
    mov r12, rsi
    mov r13, rcx
    mov r14d, r8d
    mov r15, rdx
    test r12, r12
    js 99f
    mov rax, 1000000
    cmp r12, rax
    jg 99f
    mov rdi, rbx
    call strlen@PLT
    mov [rsp], rax
    xor rcx, rcx
    xor rax, rax
1:  cmp rcx, [rsp]
    jge 2f
    movzx edx, byte ptr [rbx + rcx]
    and edx, 0xC0
    cmp edx, 0x80
    je 11f
    inc rax
11: inc rcx
    jmp 1b
2:  mov [rsp + 8], rax
    mov byte ptr [rsp + 32], 32
    mov qword ptr [rsp + 16], 1
    test r15, r15
    jz 5f
    movzx eax, byte ptr [r15]
    test eax, eax
    jz 5f
    mov byte ptr [rsp + 32], al
    mov ecx, 1
    cmp eax, 0xC0
    jb 52f
    and eax, 0xF0
    cmp eax, 0xE0
    je 53f
    cmp eax, 0xF0
    je 54f
    mov ecx, 2
    jmp 52f
53: mov ecx, 3
    jmp 52f
54: mov ecx, 4
52: mov [rsp + 16], rcx
    cmp rcx, 1
    jbe 5f
    mov rdx, 1
55: movzx eax, byte ptr [r15 + rdx]
    mov [rsp + 32 + rdx], al
    inc rdx
    cmp rdx, rcx
    jb 55b
5:  mov rax, [rsp + 8]
    cmp r12, rax
    jg 6f
    mov rdi, rbx
    mov rsi, [rsp]
    call _bit_substr
    jmp 8f
6:  mov rax, r12
    sub rax, [rsp + 8]
    mov [rsp + 48], rax
    imul rax, [rsp + 16]
    add rax, [rsp]
    mov [rsp + 24], rax
    lea rdi, [rax + 1]
    call _bit_alloc
    mov r15, rax
    test r14d, r14d
    jz 20f
    mov rdi, r15
    mov rsi, rbx
    mov rdx, [rsp]
    call memcpy@PLT
    mov r9, [rsp + 48]
    mov r10, [rsp + 16]
    mov r8, [rsp]
    xor r11, r11
10: cmp r11, r9
    jge 30f
    xor rcx, rcx
12: cmp rcx, r10
    jge 13f
    movzx eax, byte ptr [rsp + 32 + rcx]
    mov [r15 + r8], al
    inc r8
    inc rcx
    jmp 12b
13: inc r11
    jmp 10b
20: mov r9, [rsp + 48]
    mov r10, [rsp + 16]
    xor r8, r8
    xor r11, r11
21: cmp r11, r9
    jge 22f
    xor rcx, rcx
23: cmp rcx, r10
    jge 24f
    movzx eax, byte ptr [rsp + 32 + rcx]
    mov [r15 + r8], al
    inc r8
    inc rcx
    jmp 23b
24: inc r11
    jmp 21b
22: mov rdi, r15
    add rdi, r8
    mov rsi, rbx
    mov rdx, [rsp]
    call memcpy@PLT
30: mov rax, [rsp + 24]
    mov byte ptr [r15 + rax], 0
    mov rax, r15
8:  add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
99: lea rdi, [rip + Lrt_epad_width]
    mov rsi, r13
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_str_repeat:                    # rdi=строка, rsi=раз, rdx=строка → строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test r12, r12
    js 9f
    mov rax, 100000000
    cmp r12, rax
    jg 9f
    call strlen@PLT
    mov r14, rax
    test r12, r12
    jz 5f
    mov rax, r14
    mul r12
    jc 9f
    mov r15, rax
    cmp r15, 100000000
    jg 9f
    lea rdi, [r15 + 1]
    call _bit_alloc
    mov r8, rax
    xor r9d, r9d
1:  cmp r9, r12
    jge 3f
    mov rdi, r8
    mov rax, r9
    imul rax, r14
    add rdi, rax
    mov rsi, rbx
    mov rdx, r14
    push r8
    push r9
    call memcpy@PLT
    pop r9
    pop r8
    inc r9
    jmp 1b
3:  mov byte ptr [r8 + r15], 0
    mov rax, r8
    jmp 8f
5:  mov edi, 1
    call _bit_alloc
    mov byte ptr [rax], 0
8:  add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_epad_count]
    mov rsi, r13
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_num_hex:                       # rdi=число, rsi=ширина, rdx=строка → строка в hex
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test r12, r12
    js 9f
    cmp r12, 64
    jg 9f
    lea r14, [rip + Lrt_hex]
    mov rax, rbx
    mov ecx, 1
1:  mov rdx, rax
    shr rdx, 4
    jz 2f
    mov rax, rdx
    inc ecx
    jmp 1b
2:  mov r8, rcx
    cmp r8, r12
    jge 3f
    mov r8, r12
3:  lea rdi, [r8 + 1]
    mov [rsp + 16], r8
    call _bit_alloc
    mov r9, rax
    mov r8, [rsp + 16]
    mov rcx, r8
    mov rax, rbx
4:  test rcx, rcx
    jz 6f
    dec rcx
    mov rdx, rax
    and rdx, 0x0F
    movzx edx, byte ptr [r14 + rdx]
    mov [r9 + rcx], dl
    shr rax, 4
    jmp 4b
6:  mov byte ptr [r9 + r8], 0
    mov rax, r9
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ehex_width]
    mov rsi, r13
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_dec_fixed:                     # rdi=биты dec, rsi=знаков после точки, rdx=строка → строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test r12, r12
    js 9f
    cmp r12, 17
    jg 9f
    mov edi, 512
    call _bit_alloc
    mov r14, rax
    mov rdi, rax
    xor eax, eax
    mov esi, 512
    lea rdx, [rip + Lrt_fp]
    mov ecx, r12d
    movq xmm0, rbx
    mov eax, 1
    call snprintf@PLT
    mov rdi, r14
    call strlen@PLT
    mov rsi, rax
    mov rdi, r14
    call _bit_substr
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_efixed_places]
    mov rsi, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_str_split:                     # rdi=строка, rsi=разделитель → mas строк
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rsi
    call strlen@PLT
    mov r13, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    test r13, r13
    jnz 10f
    mov rdi, rbx
    call strlen@PLT
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
    mov rsi, rax
    mov rdi, r14
    xor edx, edx
    call _bit_mas_add
    jmp 9f
10: mov r15, rbx
11: movzx eax, byte ptr [r15]
    test al, al
    jz 15f
    xor ecx, ecx
12: cmp rcx, r13
    jge 16f
    movzx eax, byte ptr [r15 + rcx]
    movzx edx, byte ptr [r12 + rcx]
    cmp al, dl
    jne 17f
    inc rcx
    jmp 12b
17: inc r15
    jmp 11b
16: mov rdi, rbx
    mov rsi, r15
    sub rsi, rbx
    call _bit_substr
    mov rsi, rax
    mov rdi, r14
    xor edx, edx
    call _bit_mas_add
    lea rbx, [r15 + r13]
    jmp 10b
15: mov rdi, rbx
    mov rsi, r15
    sub rsi, rbx
    call _bit_substr
    mov rsi, rax
    mov rdi, r14
    xor edx, edx
    call _bit_mas_add
9:  mov rax, r14
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_replace:                   # rdi=строка, rsi=что, rdx=на что → новая строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, r12
    call strlen@PLT
    mov r14, rax
    test r14, r14
    jnz 1f
    mov rdi, rbx
    call strlen@PLT
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
    jmp 9f
1:  mov rdi, r13
    call strlen@PLT
    mov r15, rax
    mov rdi, rbx
    call strlen@PLT
    mov [rsp], rax
    mov r8, rbx
    xor r9d, r9d
2:  movzx eax, byte ptr [r8]
    test al, al
    jz 5f
    xor ecx, ecx
3:  cmp rcx, r14
    jge 4f
    movzx eax, byte ptr [r8 + rcx]
    movzx edx, byte ptr [r12 + rcx]
    cmp al, dl
    jne 6f
    inc rcx
    jmp 3b
4:  inc r9
    add r8, r14
    jmp 2b
6:  inc r8
    jmp 2b
5:  mov rax, r15
    sub rax, r14
    imul rax, r9
    add rax, [rsp]
    lea rdi, [rax + 1]
    call _bit_alloc
    mov r10, rax
    mov r11, rax
    mov r8, rbx
7:  movzx eax, byte ptr [r8]
    test al, al
    jz 11f
    xor ecx, ecx
8:  cmp rcx, r14
    jge 10f
    movzx eax, byte ptr [r8 + rcx]
    movzx edx, byte ptr [r12 + rcx]
    cmp al, dl
    jne 12f
    inc rcx
    jmp 8b
10: xor ecx, ecx
13: cmp rcx, r15
    jge 14f
    movzx eax, byte ptr [r13 + rcx]
    mov [r11], al
    inc r11
    inc rcx
    jmp 13b
14: add r8, r14
    jmp 7b
12: movzx eax, byte ptr [r8]
    mov [r11], al
    inc r11
    inc r8
    jmp 7b
11: mov byte ptr [r11], 0
    mov rax, r10
9:  add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_sz:                        # rdi = строка → сколько символов (UTF-8)
    xor eax, eax
1:  movzx ecx, byte ptr [rdi]
    test ecx, ecx
    jz 2f
    inc rdi
    and ecx, 0xC0
    cmp ecx, 0x80
    je 1b
    inc rax
    jmp 1b
2:  ret

# массив: [0] данные, [8] длина, [16] ёмкость, [24] лимит (-1 = нет)
# Array registry: pointer, element kind, reference count, next node.
_bit_mas_register:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov edi, 32
    call _bit_alloc
    mov r13, rax
    call _bit_lock
    lea r14, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rcx, rbx
    shr rcx, 20
    xor rax, rcx
    and eax, 65535
    lea r14, [r14 + rax*8]
    mov rcx, [r14]
1:  test rcx, rcx
    jz 2f
    cmp [rcx], rbx
    je 3f
    mov rcx, [rcx + 24]
    jmp 1b
2:  mov [r13], rbx
    mov [r13 + 8], r12
    mov qword ptr [r13 + 16], 1
    mov rcx, [r14]
    mov [r13 + 24], rcx
    mov [r14], r13
    call _bit_unlock
    jmp 4f
3:  call _bit_unlock
    mov rdi, r13
    call free@PLT
4:  mov rax, rbx
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_retain:
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_lock
    lea rcx, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rdx, rbx
    shr rdx, 20
    xor rax, rdx
    and eax, 65535
    mov rcx, [rcx + rax*8]
1:  test rcx, rcx
    jz 2f
    cmp [rcx], rbx
    je 3f
    mov rcx, [rcx + 24]
    jmp 1b
3:  inc qword ptr [rcx + 16]
2:  call _bit_unlock
    mov rax, rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_mas_release:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call _bit_lock
    lea r12, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rdx, rbx
    shr rdx, 20
    xor rax, rdx
    and eax, 65535
    lea r12, [r12 + rax*8]
1:  mov r13, [r12]
    test r13, r13
    jz 2f
    cmp [r13], rbx
    je 3f
    lea r12, [r13 + 24]
    jmp 1b
3:  dec qword ptr [r13 + 16]
    jnz 2f
    mov rax, [r13 + 24]
    mov [r12], rax
    mov r14, [r13 + 8]
    call _bit_unlock
    mov rdi, r13
    call free@PLT
    cmp r14, 6
    je Lmas_release_channel
    cmp r14, 16
    jae Lmas_release_record
    cmp r14, 2
    jb Lmas_release_array
    cmp r14, 4
    ja Lmas_release_array
    xor r12d, r12d
Lmas_release_map_loop:
    cmp r12, [rbx + 8]
    jae Lmas_release_map_done
    mov rax, [rbx]
    mov rsi, [rax + r12*8]
    mov rdi, r14
    call _bit_map_entry_release
    inc r12
    jmp Lmas_release_map_loop
Lmas_release_map_done:
    mov rdi, rbx
    call _bit_map_index_drop
    jmp 5f
Lmas_release_channel:
    mov rdi, rbx
    call _bit_chan_destroy
    jmp 6f
Lmas_release_record:
    mov r13, [r14]
    xor r12d, r12d
Lmas_release_record_loop:
    cmp r12, r13
    jae Lmas_release_record_done
    mov rsi, [r14 + r12*8 + 8]
    mov rdi, [rbx + r12*8]
    call _bit_value_release
    inc r12
    jmp Lmas_release_record_loop
Lmas_release_record_done:
    mov rdi, rbx
    call free@PLT
    jmp 6f
Lmas_release_array:
    cmp r14, 5
    je Lmas_release_ref_array
    cmp r14, 1
    jne 5f
    xor r12d, r12d
4:  cmp r12, [rbx + 8]
    jae 5f
    mov rax, [rbx]
    mov rdi, [rax + r12*8]
    call _bit_str_release
    inc r12
    jmp 4b
Lmas_release_ref_array:
    xor r12d, r12d
Lmas_release_ref_loop:
    cmp r12, [rbx + 8]
    jae 5f
    mov rax, [rbx]
    mov rdi, [rax + r12*8]
    call _bit_mas_release
    inc r12
    jmp Lmas_release_ref_loop
5:  mov rdi, [rbx]
    call free@PLT
    mov rdi, rbx
    call free@PLT
    jmp 6f
2:  call _bit_unlock
6:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_kind:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    xor r12d, r12d
    call _bit_lock
    lea rcx, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rdx, rbx
    shr rdx, 20
    xor rax, rdx
    and eax, 65535
    mov rcx, [rcx + rax*8]
1:  test rcx, rcx
    jz 2f
    cmp [rcx], rbx
    je 3f
    mov rcx, [rcx + 24]
    jmp 1b
3:  mov r12, [rcx + 8]
2:  call _bit_unlock
    mov rax, r12
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_has_strings:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    xor r12d, r12d
    call _bit_lock
    lea rcx, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rdx, rbx
    shr rdx, 20
    xor rax, rdx
    and eax, 65535
    mov rcx, [rcx + rax*8]
1:  test rcx, rcx
    jz 2f
    cmp [rcx], rbx
    je 3f
    mov rcx, [rcx + 24]
    jmp 1b
3:  mov r12, [rcx + 8]
2:  call _bit_unlock
    xor eax, eax
    cmp r12, 1
    sete al
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_add_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call _bit_mas_set_strings
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _bit_mas_add
    mov rdi, r12
    call _bit_str_retain
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_insert_str:
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdx
    call _bit_mas_insert
    mov rdi, rbx
    call _bit_str_retain
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_mas_set_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, r13
    call _bit_str_retain
    mov rax, [rbx]
    mov r14, [rax + r12*8]
    mov [rax + r12*8], r13
    mov rdi, rbx
    call _bit_mas_has_strings
    test rax, rax
    jz 1f
    mov rdi, r14
    call _bit_str_release
1:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_remove_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov rax, [rbx]
    mov r12, [rax + rsi*8]
    call _bit_mas_remove
    mov rdi, rbx
    call _bit_mas_has_strings
    test rax, rax
    jz 1f
    mov rdi, r12
    call _bit_str_release
1:  pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_pop_str:
    mov rsi, [rdi + 8]
    test rsi, rsi
    jz 1f
    dec rsi
    jmp _bit_mas_remove_str
1:  ret

_bit_mas_register_string_copy:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov esi, 1
    call _bit_mas_register
    xor r12d, r12d
1:  cmp r12, [rbx + 8]
    jae 2f
    mov rax, [rbx]
    mov rdi, [rax + r12*8]
    call _bit_str_retain
    inc r12
    jmp 1b
2:  mov rax, rbx
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_set_strings:
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_lock
    lea rcx, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rdx, rbx
    shr rdx, 20
    xor rax, rdx
    and eax, 65535
    mov rcx, [rcx + rax*8]
1:  test rcx, rcx
    jz 2f
    cmp [rcx], rbx
    je 3f
    mov rcx, [rcx + 24]
    jmp 1b
3:  mov qword ptr [rcx + 8], 1
2:  call _bit_unlock
    mov rax, rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_mas_register_adopt_strings:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    xor r12d, r12d
1:  cmp r12, [rbx + 8]
    jae 2f
    mov rax, [rbx]
    mov rdi, [rax + r12*8]
    call _bit_str_adopt
    inc r12
    jmp 1b
2:  mov rdi, rbx
    mov esi, 1
    call _bit_mas_register
    mov rax, rbx
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_register_backed_strings:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    xor r13d, r13d
    cmp qword ptr [rbx + 8], 0
    je 1f
    mov rax, [rbx]
    mov r13, [rax]
    mov rdi, r13
    call _bit_str_adopt
    mov [rsp], r13
    mov rdi, rsp
    call _bit_own_str
1:  mov rdi, rbx
    mov esi, 1
    call _bit_mas_register
    test r13, r13
    jz 2f
    mov rdi, r13
    call _bit_str_retain
2:  mov [rsp + 16], rbx
    lea rdi, [rsp + 16]
    call _bit_own_mas
    xor r12d, r12d
3:  cmp r12, [rbx + 8]
    jae 4f
    mov rax, [rbx]
    mov rdi, [rax + r12*8]
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov rdi, rax
    call _bit_str_adopt
    mov rcx, [rbx]
    mov [rcx + r12*8], rax
    test r12, r12
    jnz 5f
    mov rdi, r13
    call _bit_str_release
5:  inc r12
    jmp 3b
4:  mov rdi, rbx
    call _bit_mas_retain
    call _bit_drop_owned
    test r13, r13
    jz 6f
    call _bit_drop_owned
6:  mov rax, rbx
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_has_refs:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    xor r12d, r12d
    call _bit_lock
    lea rcx, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rdx, rbx
    shr rdx, 20
    xor rax, rdx
    and eax, 65535
    mov rcx, [rcx + rax*8]
1:  test rcx, rcx
    jz 2f
    cmp [rcx], rbx
    je 3f
    mov rcx, [rcx + 24]
    jmp 1b
3:  mov r12, [rcx + 8]
2:  call _bit_unlock
    xor eax, eax
    cmp r12, 5
    sete al
    pop r12
    pop rbx
    pop rbp
    ret


_bit_mas_set_refs:
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    call _bit_lock
    lea rcx, [rip + Lrt_mas_registry]
    mov rax, rbx
    shr rax, 4
    mov rdx, rbx
    shr rdx, 20
    xor rax, rdx
    and eax, 65535
    mov rcx, [rcx + rax*8]
1:  test rcx, rcx
    jz 2f
    cmp [rcx], rbx
    je 3f
    mov rcx, [rcx + 24]
    jmp 1b
3:  mov qword ptr [rcx + 8], 5
2:  call _bit_unlock
    mov rax, rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret


_bit_mas_add_ref:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call _bit_mas_set_refs
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _bit_mas_add
    mov rdi, r12
    call _bit_mas_retain
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret


_bit_mas_insert_ref:
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdx
    call _bit_mas_insert
    mov rdi, rbx
    call _bit_mas_retain
    add rsp, 8
    pop rbx
    pop rbp
    ret


_bit_mas_set_ref:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, r13
    call _bit_mas_retain
    mov rax, [rbx]
    mov r14, [rax + r12*8]
    mov [rax + r12*8], r13
    mov rdi, rbx
    call _bit_mas_has_refs
    test rax, rax
    jz 1f
    mov rdi, r14
    call _bit_mas_release
1:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret


_bit_mas_remove_ref:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov rax, [rbx]
    mov r12, [rax + rsi*8]
    call _bit_mas_remove
    mov rdi, rbx
    call _bit_mas_has_refs
    test rax, rax
    jz 1f
    mov rdi, r12
    call _bit_mas_release
1:  pop r12
    pop rbx
    pop rbp
    ret


_bit_mas_pop_ref:
    mov rsi, [rdi + 8]
    test rsi, rsi
    jz 1f
    dec rsi
    jmp _bit_mas_remove_ref
1:  ret


_bit_mas_register_ref_copy:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov esi, 5
    call _bit_mas_register
    xor r12d, r12d
1:  cmp r12, [rbx + 8]
    jae 2f
    mov rax, [rbx]
    mov rdi, [rax + r12*8]
    call _bit_mas_retain
    inc r12
    jmp 1b
2:  mov rax, rbx
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_new:                       # rdi = лимит, rsi = сколько элементов
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov edi, 32
    call _bit_alloc
    mov r13, rax
    mov r14, 4
    cmp r12, r14
    cmovg r14, r12
    lea rdi, [r14*8]
    call _bit_alloc
    mov [r13], rax
    mov [r13 + 8], r12
    mov [r13 + 16], r14
    mov [r13 + 24], rbx
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_add:                       # rdi = массив, rsi = значение, rdx = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rax, [rbx + 24]
    mov rcx, [rbx + 8]
    test rax, rax
    js 1f
    cmp rcx, rax
    jl 1f
    lea rdi, [rip + Lrt_full]
    mov rsi, r13
    call _bit_die
1:  mov rdx, [rbx + 16]
    cmp rcx, rdx
    jl 2f
    shl rdx, 1
    mov [rbx + 16], rdx
    mov rdi, [rbx]
    lea rsi, [rdx*8]
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov [rbx], rax
2:  mov rax, [rbx]
    mov rcx, [rbx + 8]
    mov [rax + rcx*8], r12
    inc rcx
    mov [rbx + 8], rcx
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_insert:                    # rdi=массив, rsi=i, rdx=значение, rcx=строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov rax, [rbx + 24]
    mov rcx, [rbx + 8]
    test rax, rax
    js 1f
    cmp rcx, rax
    jl 1f
    lea rdi, [rip + Lrt_full]
    mov rsi, r14
    call _bit_die
1:  mov rdx, [rbx + 16]
    cmp rcx, rdx
    jl 2f
    shl rdx, 1
    mov [rbx + 16], rdx
    mov rdi, [rbx]
    lea rsi, [rdx*8]
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov [rbx], rax
2:  mov rax, [rbx]
    mov rcx, [rbx + 8]
3:  cmp rcx, r12
    jle 4f
    mov rdx, [rax + rcx*8 - 8]
    mov [rax + rcx*8], rdx
    dec rcx
    jmp 3b
4:  mov [rax + r12*8], r13
    mov rcx, [rbx + 8]
    inc rcx
    mov [rbx + 8], rcx
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_remove:                    # rdi=массив, rsi=i
    mov rax, [rdi]
    mov rcx, rsi
    mov rdx, [rdi + 8]
    dec rdx
1:  cmp rcx, rdx
    jge 2f
    mov r8, [rax + rcx*8 + 8]
    mov [rax + rcx*8], r8
    inc rcx
    jmp 1b
2:  mov rcx, [rdi + 8]
    dec rcx
    mov [rdi + 8], rcx
    ret

_bit_ipow:                          # rdi=основание, rsi=степень → rax (целая степень; отриц. → 0)
    mov rax, 1
    test rsi, rsi
    js 2f
    mov rcx, rsi
1:  test rcx, rcx
    jz 3f
    imul rax, rdi
    dec rcx
    jmp 1b
2:  xor eax, eax
3:  ret

_bit_mas_str:                       # rdi = массив, rsi = вид элементов → "(1, 2, 3)"
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    xor r13d, r13d
    lea r14, [rip + Lrt_lpar]
1:  cmp r13, [rbx + 8]
    jge 3f
    test r13, r13
    jz 2f
    mov rdi, r14
    lea rsi, [rip + Lrt_comma]
    call _bit_cat
    mov r14, rax
2:  mov rax, [rbx]
    mov rdi, [rax + r13*8]
    mov rsi, r12
    call _bit_to_str
    mov rsi, rax
    mov rdi, r14
    call _bit_cat
    mov r14, rax
    inc r13
    jmp 1b
3:  mov rdi, r14
    lea rsi, [rip + Lrt_rpar]
    call _bit_cat
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_readline:                      # rdi = строка программы → буфер: string забирает, num/dec/bool освобождают
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 16
    mov rbx, rdi
    xor edi, edi
    call fflush@PLT
    mov qword ptr [rsp], 0
    mov qword ptr [rsp + 8], 0
    mov rdi, rsp
    lea rsi, [rsp + 8]
    mov rax, [rip + stdin@GOTPCREL]
    mov rdx, [rax]
    call getline@PLT
    test rax, rax
    js 9f
    mov r12, [rsp]
    lea rcx, [r12 + rax]
1:  cmp rcx, r12
    je 2f
    movzx edx, byte ptr [rcx - 1]
    cmp edx, 10
    je 3f
    cmp edx, 13
    jne 2f
3:  dec rcx
    mov byte ptr [rcx], 0
    jmp 1b
2:  mov rax, r12
    add rsp, 16
    pop r12
    pop rbx
    pop rbp
    ret
9:  mov rdi, [rsp]
    call free@PLT
    lea rdi, [rip + Lrt_eof]
    mov rsi, rbx
    call _bit_die

_bit_input_num:                     # rdi = есть границы, rsi = от, rdx = до, rcx = строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
1:  mov rdi, r14
    call _bit_readline
    mov r15, rax
    call __errno_location@PLT
    mov dword ptr [rax], 0
    mov rdi, r15
    mov rsi, rsp
    mov edx, 10
    call strtoll@PLT
    mov [rsp + 8], rax
    mov rcx, [rsp]
    cmp rcx, r15
    je 5f
2:  movzx edx, byte ptr [rcx]
    cmp edx, 32
    jne 3f
    inc rcx
    jmp 2b
3:  test edx, edx
    jnz 5f
    call __errno_location@PLT
    cmp dword ptr [rax], 0
    jne 5f
    mov rax, [rsp + 8]
    test rbx, rbx
    jz 4f
    cmp rax, r12
    jl 5f
    cmp rax, r13
    jg 5f
4:  mov rdi, r15
    call free@PLT
    mov rax, [rsp + 8]
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
5:  mov rdi, r15
    call free@PLT
    test rbx, rbx
    jz 6f
    lea rdi, [rip + Lrt_numr]
    mov rsi, r12
    mov rdx, r13
    xor eax, eax
    call printf@PLT
    jmp 1b
6:  lea rdi, [rip + Lrt_num]
    xor eax, eax
    call printf@PLT
    jmp 1b

_bit_input_dec:                     # rdi = есть границы, rsi = от, rdx = до (биты dec), rcx = строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
1:  mov rdi, r14
    call _bit_readline
    mov r15, rax
    mov rdi, rax
    lea rsi, [rsp + 8]
    call _bit_try_dec
    test rax, rax
    jz 5f
    test rbx, rbx
    jz 4f
    movq xmm0, [rsp + 8]
    movq xmm1, r12
    ucomisd xmm0, xmm1
    jb 5f
    movq xmm1, r13
    ucomisd xmm0, xmm1
    ja 5f
4:  mov rdi, r15
    call free@PLT
    mov rax, [rsp + 8]
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
5:  mov rdi, r15
    call free@PLT
    test rbx, rbx
    jz 6f
    lea rdi, [rip + Lrt_decr]
    movq xmm0, r12
    movq xmm1, r13
    mov eax, 2
    call printf@PLT
    jmp 1b
6:  lea rdi, [rip + Lrt_dec]
    xor eax, eax
    call printf@PLT
    jmp 1b

_bit_input_str:                     # rdi = строка программы
    jmp _bit_readline

_bit_input_bool:                    # rdi = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
1:  mov rdi, rbx
    call _bit_readline
    mov r12, rax
    mov rdi, r12
    lea rsi, [rip + Lrt_true]
    call strcmp@PLT
    test eax, eax
    jz 2f
    mov rdi, r12
    lea rsi, [rip + Lrt_da]
    call strcmp@PLT
    test eax, eax
    jz 2f
    mov rdi, r12
    lea rsi, [rip + Lrt_1]
    call strcmp@PLT
    test eax, eax
    jz 2f
    mov rdi, r12
    lea rsi, [rip + Lrt_false]
    call strcmp@PLT
    test eax, eax
    jz 3f
    mov rdi, r12
    lea rsi, [rip + Lrt_net]
    call strcmp@PLT
    test eax, eax
    jz 3f
    mov rdi, r12
    lea rsi, [rip + Lrt_0]
    call strcmp@PLT
    test eax, eax
    jz 3f
    mov rdi, r12
    call free@PLT
    lea rdi, [rip + Lrt_boolm]
    xor eax, eax
    call printf@PLT
    jmp 1b
2:  mov ebx, 1
    jmp 4f
3:  xor ebx, ebx
4:  mov rdi, r12
    call free@PLT
    mov eax, ebx
    pop r12
    pop rbx
    pop rbp
    ret

_bit_errpath:                       # rdi = текст, rsi = путь, rdx = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdx
    call _bit_cat
    mov rdi, rax
    mov rsi, rbx
    call _bit_die

_bit_file_read:                     # rdi = путь, rsi = строка -> весь текст (до конца, размер не нужен)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    lea rsi, [rip + Lrt_rb]
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r13, rax
    mov r15, 4096
    mov rdi, r15
    call _bit_alloc
    mov r14, rax
    mov qword ptr [rsp], 0
1:  mov rax, r15
    sub rax, [rsp]
    jnz 2f
    shl r15, 1
    mov rdi, r14
    mov rsi, r15
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov r14, rax
2:  mov rdi, r14
    add rdi, [rsp]
    mov esi, 1
    mov rdx, r15
    sub rdx, [rsp]
    mov rcx, r13
    call fread@PLT
    add [rsp], rax
    test rax, rax
    jnz 1b
    mov rdi, r13
    call ferror@PLT
    test eax, eax
    jnz 8f
    mov rax, [rsp]
    cmp rax, r15
    jne 3f
    mov rdi, r14
    lea rsi, [r15 + 1]
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov r14, rax
3:  mov rax, [rsp]
    mov byte ptr [r14 + rax], 0
    mov rdi, r13
    call fclose@PLT
    test eax, eax
    jnz 7f
    mov rax, r14
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov rdi, r13
    call fclose@PLT
7:  mov rdi, r14
    call free@PLT
    lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:  lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_file_size:                     # rdi = путь, rsi = строка → байты
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    lea rsi, [rip + Lrt_rb]
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r13, rax
    mov rdi, r13
    xor esi, esi
    mov edx, 2
    call fseek@PLT
    test eax, eax
    jnz 8f
    mov rdi, r13
    call ftell@PLT
    test rax, rax
    js 8f
    mov r14, rax
    mov rdi, r13
    call fclose@PLT
    test eax, eax
    jnz 7f
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov rdi, r13
    call fclose@PLT
7:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:
    lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_file_write:                    # rdi = путь, rsi = текст, rdx = строка, rcx = режим ("w"/"a")
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rsi, rcx
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r14, rax
    mov rdi, r12
    mov rsi, r14
    call fputs@PLT
    cmp eax, -1
    je 8f
    mov rdi, r14
    call fclose@PLT
    test eax, eax
    jnz 9f
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov rdi, r14
    call fclose@PLT
9:  lea rdi, [rip + Lrt_ewrite]
    mov rsi, rbx
    mov rdx, r13
    call _bit_errpath

_bit_file_lines:                    # rdi = путь, rsi = строка → mas из строк
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rsi
    call _bit_file_read
    mov rbx, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r13, rax
    mov r14, rbx
1:  movzx eax, byte ptr [rbx]
    test eax, eax
    jz 3f
    cmp eax, 10
    jne 2f
    mov byte ptr [rbx], 0
    mov rdi, r13
    mov rsi, r14
    mov rdx, r12
    call _bit_mas_add
    inc rbx
    mov r14, rbx
    jmp 1b
2:  inc rbx
    jmp 1b
3:  cmp rbx, r14
    je 4f
    mov rdi, r13
    mov rsi, r14
    mov rdx, r12
    call _bit_mas_add
4:  cmp qword ptr [r13 + 8], 0
    jne 5f
    mov rdi, r14
    call free@PLT
5:  mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_kind:                          # rdi = путь → 0 нет, 1 файл, 2 папка, 3 другое
    push rbp
    mov rbp, rsp
    sub rsp, 160
    mov rsi, rsp
    call stat@PLT
    test eax, eax
    jnz 1f
    mov ecx, dword ptr [rsp + 24]
    and ecx, 0xF000
    mov eax, 3
    cmp ecx, 0x8000
    jne 2f
    mov eax, 1
    jmp 3f
2:  cmp ecx, 0x4000
    jne 3f
    mov eax, 2
    jmp 3f
1:  xor eax, eax
3:  mov rsp, rbp
    pop rbp
    ret

_bit_dir_exists:                    # rdi = путь → 1 если это папка
    push rbp
    mov rbp, rsp
    call _bit_kind
    cmp rax, 2
    sete al
    movzx eax, al
    pop rbp
    ret

_bit_file_exists:                   # rdi = путь → 1 если это файл
    push rbp
    mov rbp, rsp
    call _bit_kind
    cmp rax, 1
    sete al
    movzx eax, al
    pop rbp
    ret

_bit_file_remove:                   # rdi = путь, rsi = строка: удаляет только файл
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call _bit_kind
    cmp rax, 1
    jne 8f
    mov rdi, rbx
    call unlink@PLT
    test eax, eax
    jnz 9f
    pop r12
    pop rbx
    pop rbp
    ret
8:
    lea rdi, [rip + Lrt_enotfile]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:
    lea rdi, [rip + Lrt_erm]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_dir_remove:                    # rdi = путь, rsi = строка: удаляет только пустую папку
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call _bit_kind
    cmp rax, 2
    jne 8f
    mov rdi, rbx
    call rmdir@PLT
    test eax, eax
    jnz 9f
    pop r12
    pop rbx
    pop rbp
    ret
8:
    lea rdi, [rip + Lrt_enotdir]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:
    lea rdi, [rip + Lrt_erm]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_move:                          # rdi = from, rsi = to, rdx = source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call rename@PLT
    test eax, eax
    jz 1f
    call __errno_location@PLT
    # EXDEV
    cmp dword ptr [rax], 18
    jne 9f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _bit_copy
    mov rdi, rbx
    call unlink@PLT
    test eax, eax
    jnz 9f
1:  add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_emv]
    mov rsi, rbx
    mov rdx, r13
    call _bit_errpath

_bit_copy_temp:                     # rdi = destination path; returns a sibling template
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov esi, 47
    call strrchr@PLT
    xor esi, esi
    test rax, rax
    jz 1f
    sub rax, rbx
    lea rsi, [rax + 1]
1:  mov rdi, rbx
    call _bit_substr
    mov rbx, rax
    mov rdi, rax
    lea rsi, [rip + Lrt_copy_suffix]
    call _bit_cat
    mov r12, rax
    mov rdi, rbx
    call free@PLT
    mov rax, r12
    pop r12
    pop rbx
    pop rbp
    ret

_bit_copy:                          # Copy through a temporary sibling; replace only on success.
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor r15d, r15d
    mov qword ptr [rsp], 0
    mov qword ptr [rsp + 8], 0
    mov dword ptr [rsp + 16], -1
    lea rsi, [rip + Lrt_rb]
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r14, rax
    mov rdi, rbx
    mov rsi, r12
    call strcmp@PLT
    test eax, eax
    jnz 1f
    mov rdi, r14
    call fclose@PLT
    jmp 4f
1:  mov edi, 65536
    call _bit_alloc
    mov [rsp + 8], rax
    mov rdi, r12
    call _bit_copy_temp
    mov [rsp], rax
    mov rdi, rax
    call mkstemp@PLT
    test eax, eax
    js 6f
    mov [rsp + 16], eax
    mov edi, eax
    lea rsi, [rip + Lrt_wb]
    call fdopen@PLT
    test rax, rax
    jz 5f
    mov r15, rax
    mov dword ptr [rsp + 16], -1
2:  mov rdi, [rsp + 8]
    mov esi, 1
    mov edx, 65536
    mov rcx, r14
    call fread@PLT
    test rax, rax
    jz 3f
    mov [rsp + 16], rax
    mov rdx, rax
    mov rdi, [rsp + 8]
    mov esi, 1
    mov rcx, r15
    call fwrite@PLT
    cmp rax, [rsp + 16]
    mov dword ptr [rsp + 16], -1
    jne 5f
    jmp 2b
3:  mov rdi, r14
    call ferror@PLT
    test eax, eax
    jnz 5f
    mov rdi, r15
    xor r15d, r15d
    call fclose@PLT
    test eax, eax
    jnz 5f
    mov rdi, r14
    xor r14d, r14d
    call fclose@PLT
    test eax, eax
    jnz 5f
    mov rdi, [rsp]
    mov rsi, r12
    call rename@PLT
    test eax, eax
    jnz 5f
    mov rdi, [rsp]
    call free@PLT
    mov rdi, [rsp + 8]
    call free@PLT
4:  add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
5:  test r15, r15
    jz 51f
    mov rdi, r15
    call fclose@PLT
51: mov edi, [rsp + 16]
    test edi, edi
    js 52f
    call close@PLT
52: mov rdi, [rsp]
    call unlink@PLT
6:  test r14, r14
    jz 7f
    mov rdi, r14
    call fclose@PLT
7:  mov rdi, [rsp]
    call free@PLT
    mov rdi, [rsp + 8]
    call free@PLT
    lea rdi, [rip + Lrt_ewrite]
    mov rsi, r12
    jmp 8f
9:  lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
8:  mov rdx, r13
    call _bit_errpath

_bit_dir_make:                      # rdi = путь, rsi = строка; создаёт и все папки на пути
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rsi
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov rbx, rax
    mov r13, rax
    cmp byte ptr [r13], 0
    je 3f
    inc r13
1:  movzx eax, byte ptr [r13]
    test eax, eax
    jz 3f
    cmp eax, 47
    jne 2f
    mov byte ptr [r13], 0
    mov rdi, rbx
    mov esi, 493
    call mkdir@PLT
    mov byte ptr [r13], 47
2:  inc r13
    jmp 1b
3:  mov rdi, rbx
    mov esi, 493
    call mkdir@PLT
    test eax, eax
    jz 4f
    mov rdi, rbx
    call _bit_dir_exists
    test rax, rax
    jz 9f
4:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_emk]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_strptr_cmp:
    mov rdi, [rdi]
    mov rsi, [rsi]
    jmp strcmp@PLT

_bit_dir_list:                      # rdi = путь, rsi = строка → mas имён по алфавиту
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    call opendir@PLT
    test rax, rax
    jz 9f
    mov r13, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
1:  mov rdi, r13
    call readdir@PLT
    test rax, rax
    jz 3f
    lea rdi, [rax + 19]
    cmp byte ptr [rdi], 46
    jne 2f
    movzx eax, byte ptr [rdi + 1]
    test eax, eax
    jz 1b
    cmp eax, 46
    jne 2f
    cmp byte ptr [rdi + 2], 0
    je 1b
2:  lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov rdi, r14
    mov rsi, rax
    mov rdx, r12
    call _bit_mas_add
    jmp 1b
3:  mov rdi, r13
    call closedir@PLT
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov edx, 8
    lea rcx, [rip + _bit_strptr_cmp]
    call qsort@PLT
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_edir]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath




_bit_remove_is_home:                # path -> bool, compare canonical HOME paths
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    lea rdi, [rip + Lrt_remove_home]
    call getenv@PLT
    test rax, rax
    jz 7f
    cmp byte ptr [rax], 0
    je 7f
    mov rdi, rax
    xor esi, esi
    call realpath@PLT
    test rax, rax
    jz 7f
    mov r12, rax
    mov rdi, rbx
    xor esi, esi
    call realpath@PLT
    mov r13, rax
    xor ebx, ebx
    test rax, rax
    jz 1f
    xor ecx, ecx
2:  mov al, [r13 + rcx]
    test al, al
    jz 3f
    cmp al, [r12 + rcx]
    jne 1f
    inc rcx
    jmp 2b
3:  cmp byte ptr [r13 + rcx - 1], 47
    je 4f
    cmp byte ptr [r12 + rcx], 0
    je 4f
    cmp byte ptr [r12 + rcx], 47
    jne 1f
4:  mov ebx, 1
1:  mov rdi, r12
    call free@PLT
    mov rdi, r13
    call free@PLT
    mov rax, rbx
    jmp 8f
7:  xor eax, eax
8:  add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_remove_error:                  # message, owned path, line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rsi
    mov r12, rdx
    call _bit_cat
    push rax
    push rax
    mov rdi, rbx
    call free@PLT
    pop rdi
    pop rax
    mov rsi, r12
    call _bit_die

_bit_remove_prefix:                 # parent name, owned child error path -> owned full path
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rsi
    lea rsi, [rip + Lrt_slash]
    call _bit_cat
    mov r12, rax
    mov rdi, rax
    mov rsi, rbx
    call _bit_cat
    push rax
    push rax
    mov rdi, r12
    call free@PLT
    mov rdi, rbx
    call free@PLT
    pop rax
    pop rcx
    pop r12
    pop rbx
    pop rbp
    ret

_bit_dir_remove_all:                # path, line; never descend through symbolic links
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov r12, rsi
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov rbx, rax
    mov rdi, rax
    call strlen@PLT
    test rax, rax
    jz 8f
1:  cmp rax, 1
    jbe 2f
    cmp byte ptr [rbx + rax - 1], 47
    jne 2f
    dec rax
    mov byte ptr [rbx + rax], 0
    jmp 1b
2:  cmp byte ptr [rbx], 47
    jne 3f
    cmp byte ptr [rbx + 1], 0
    je 8f
3:  mov rdi, rbx
    mov esi, 47
    call strrchr@PLT
    test rax, rax
    jnz 4f
    lea rax, [rbx - 1]
4:  inc rax
    cmp byte ptr [rax], 46
    jne 5f
    cmp byte ptr [rax + 1], 0
    je 8f
    cmp byte ptr [rax + 1], 46
    jne 5f
    cmp byte ptr [rax + 2], 0
    je 8f
5:  mov rdi, rbx
    call _bit_remove_is_home
    test rax, rax
    jnz 11f
    mov rdi, -100
    mov rsi, rbx
    mov rdx, r12
    mov ecx, 1
    call _bit_remove_at
    mov r13, rax
    mov rdi, rbx
    call free@PLT
    test r13, r13
    jnz 9f
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_ermroot]
    mov rsi, rbx
    mov rdx, r12
    call _bit_remove_error
11: lea rdi, [rip + Lrt_ermhome]
    mov rsi, rbx
    mov rdx, r12
    call _bit_remove_error
9:  lea rdi, [rip + Lrt_ermtree]
    mov rsi, r13
    mov rdx, r12
    call _bit_remove_error

_bit_remove_at:                     # parent fd, name, line, require directory -> 0/owned error path
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 184
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov [rsp + 160], rcx
    mov rdx, rsp
    mov ecx, 256
    call fstatat@PLT
    test eax, eax
    jnz 9f
    mov ecx, dword ptr [rsp + 24]
    and ecx, 0xf000
    cmp ecx, 0x4000
    je 2f
    cmp qword ptr [rsp + 160], 0
    je 1f
    cmp ecx, 0xa000
    jne 9f
1:  mov rdi, rbx
    mov rsi, r12
    xor edx, edx
    call unlinkat@PLT
    test eax, eax
    jnz 9f
    jmp 7f
2:  mov rdi, rbx
    mov rsi, r12
    mov edx, 0x30000
    xor eax, eax
    call openat@PLT
    test eax, eax
    js 9f
    mov r15d, eax
    mov edi, eax
    call fdopendir@PLT
    test rax, rax
    jz 6f
    mov r14, rax
3:  call __errno_location@PLT
    mov dword ptr [rax], 0
    mov rdi, r14
    call readdir@PLT
    test rax, rax
    jz 5f
    lea rsi, [rax + 19]
    cmp byte ptr [rsi], 46
    jne 4f
    cmp byte ptr [rsi + 1], 0
    je 3b
    cmp byte ptr [rsi + 1], 46
    jne 4f
    cmp byte ptr [rsi + 2], 0
    je 3b
4:  mov edi, r15d
    mov rdx, r13
    xor ecx, ecx
    call _bit_remove_at
    test rax, rax
    jnz 8f
    jmp 3b
5:  call __errno_location@PLT
    cmp dword ptr [rax], 0
    jne 11f
    mov rdi, r14
    call closedir@PLT
    test eax, eax
    jnz 9f
    mov rdi, rbx
    mov rsi, r12
    mov edx, 512
    call unlinkat@PLT
    test eax, eax
    jnz 9f
    jmp 7f
6:  mov edi, r15d
    call close@PLT
    jmp 9f
7:  xor eax, eax
    jmp 10f
8:  mov [rsp + 168], rax
    mov rdi, r14
    call closedir@PLT
    mov rdi, r12
    mov rsi, [rsp + 168]
    call _bit_remove_prefix
    jmp 10f
11: mov rdi, r14
    call closedir@PLT
9:  mov rdi, r12
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
10: add rsp, 184
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_path_mode:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 160
    mov rbx, rdi
    mov r12, rsi
    mov rsi, rsp
    call stat@PLT
    test eax, eax
    jnz 9f
    mov eax, dword ptr [rsp + 24]
    add rsp, 160
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_epermread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_mode_set:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rdx
    call chmod@PLT
    test eax, eax
    jnz 9f
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_epermwrite]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_permissions_parse:             # text, line -> permission bits
    xor eax, eax
    xor ecx, ecx
    mov r8d, 256
    lea r9, [rip + Lrt_permchars]
1:  movzx edx, byte ptr [rdi + rcx]
    cmp dl, 45
    je 2f
    cmp dl, byte ptr [r9 + rcx]
    jne 9f
    or eax, r8d
2:  shr r8d, 1
    inc ecx
    cmp ecx, 9
    jne 1b
    cmp byte ptr [rdi + 9], 0
    jne 9f
    ret
9:  lea rdi, [rip + Lrt_epermissions]
    jmp _bit_die

_bit_permissions_text:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov edi, 10
    call _bit_alloc
    xor ecx, ecx
    mov edx, 256
    lea r8, [rip + Lrt_permchars]
1:  mov r9b, 45
    test ebx, edx
    jz 2f
    mov r9b, byte ptr [r8 + rcx]
2:  mov byte ptr [rax + rcx], r9b
    shr edx, 1
    inc ecx
    cmp ecx, 9
    jne 1b
    mov byte ptr [rax + 9], 0
    pop r12
    pop rbx
    pop rbp
    ret

_bit_permissions_get:
    push rbp
    mov rbp, rsp
    call _bit_path_mode
    mov rdi, rax
    call _bit_permissions_text
    pop rbp
    ret

_bit_permissions_set:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rdx
    mov rdi, rsi
    mov rsi, rdx
    call _bit_permissions_parse
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    call _bit_mode_set
    pop r12
    pop rbx
    pop rbp
    ret

_bit_read_only_get:
    push rbp
    mov rbp, rsp
    call _bit_path_mode
    test eax, 146
    sete al
    movzx eax, al
    pop rbp
    ret

_bit_read_only_set:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rsi, rdx
    call _bit_path_mode
    and eax, 4095
    test r12, r12
    jz 1f
    and eax, -147
    jmp 2f
1:  or eax, 146
2:  mov rdi, rbx
    mov rsi, rax
    mov rdx, r13
    call _bit_mode_set
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_lkind:                         # rdi = путь → как _bit_kind, но ссылка — 3 (не заходим по ней)
    push rbp
    mov rbp, rsp
    sub rsp, 160
    mov rsi, rsp
    call lstat@PLT
    test eax, eax
    jnz 1f
    mov ecx, dword ptr [rsp + 24]
    and ecx, 0xF000
    mov eax, 3
    cmp ecx, 0x8000
    jne 2f
    mov eax, 1
    jmp 3f
2:  cmp ecx, 0x4000
    jne 3f
    mov eax, 2
    jmp 3f
1:  xor eax, eax
3:  mov rsp, rbp
    pop rbp
    ret

_bit_file_mtime:                    # rdi = путь, rsi = строка → время изменения (секунды с 1970)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 160
    mov rbx, rdi
    mov r12, rsi
    mov rsi, rsp
    call stat@PLT
    test eax, eax
    jnz 9f
    mov rax, qword ptr [rsp + 88]       # st_mtime
    add rsp, 160
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_dir_walk:                      # path, line -> owned array of file paths
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov rdi, rax
    mov esi, 1
    call _bit_mas_register
    mov r13, rax
    mov [rsp], r13
    mov rdi, rsp
    call _bit_own_mas
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    call _bit_walk_into
    mov rdi, r13
    call _bit_mas_retain
    call _bit_drop_owned
    mov rax, r13
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_walk_into:                     # path, result array, line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rsi, r13
    call _bit_dir_list
    mov rdi, rax
    call _bit_mas_register_adopt_strings
    mov r14, rax
    mov [rsp], r14
    mov rdi, rsp
    call _bit_own_mas
    xor r15d, r15d
1:  cmp r15, [r14 + 8]
    jge 5f
    mov rdi, rbx
    lea rsi, [rip + Lrt_slash]
    call _bit_cat
    mov rdi, rax
    call _bit_str_adopt
    mov [rsp + 16], rax
    lea rdi, [rsp + 16]
    call _bit_own_str
    mov rdi, [rsp + 16]
    mov rcx, [r14]
    mov rsi, [rcx + r15*8]
    call _bit_cat
    mov [rsp + 32], rax
    call _bit_drop_owned
    mov rdi, [rsp + 32]
    call _bit_str_adopt
    mov [rsp + 16], rax
    lea rdi, [rsp + 16]
    call _bit_own_str
    mov rdi, [rsp + 16]
    call _bit_lkind
    cmp rax, 2
    jne 2f
    mov rdi, [rsp + 16]
    mov rsi, r12
    mov rdx, r13
    call _bit_walk_into
    jmp 4f
2:  mov rdi, [rsp + 16]
    call _bit_kind
    cmp rax, 1
    jne 4f
    mov rdi, r12
    mov rsi, [rsp + 16]
    mov rdx, r13
    call _bit_mas_add_str
4:  call _bit_drop_owned
    inc r15
    jmp 1b
5:  call _bit_drop_owned
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_path_info:                     # path, line -> path, size, modified, kind
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 160
    mov rbx, rdi
    mov r12, rsi
    mov rsi, rsp
    call lstat@PLT
    test eax, eax
    jnz 9f
    mov ecx, dword ptr [rsp + 24]
    and ecx, 0xf000
    cmp ecx, 0xa000
    jne 1f
    mov rdi, rbx
    mov rsi, rsp
    call stat@PLT
    test eax, eax
    jnz 7f
    mov ecx, dword ptr [rsp + 24]
    and ecx, 0xf000
    cmp ecx, 0x8000
    jne 7f
1:  mov r13d, 1
    cmp ecx, 0x8000
    je 2f
    mov r13d, 2
    cmp ecx, 0x4000
    jne 7f
2:  mov edi, 32
    call _bit_alloc
    mov [rax], rbx
    mov rdx, qword ptr [rsp + 48]
    mov [rax + 8], rdx
    mov rdx, qword ptr [rsp + 88]
    mov [rax + 16], rdx
    mov [rax + 24], r13
    jmp 8f
7:  xor eax, eax
8:  add rsp, 160
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_fileinfo_from_paths:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov rdi, rax
    mov esi, 5
    call _bit_mas_register
    mov r14, rax
    mov [rsp], rax
    mov rdi, rsp
    call _bit_own_mas
    xor r15d, r15d
1:  cmp r15, [rbx + 8]
    jae 3f
    mov rax, [rbx]
    mov rdi, [rax + r15*8]
    mov rsi, r13
    call _bit_path_info
    test rax, rax
    jz 2f
    mov rdi, rax
    mov rsi, r12
    call _bit_mas_register
    mov [rsp + 16], rax
    mov rdi, [rax]
    call _bit_str_retain
    lea rdi, [rsp + 16]
    call _bit_own_mas
    mov rdi, r14
    mov rsi, [rsp + 16]
    mov rdx, r13
    call _bit_mas_add_ref
    call _bit_drop_owned
2:  inc r15
    jmp 1b
3:  mov rdi, r14
    call _bit_mas_retain
    call _bit_drop_owned
    mov rax, r14
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_dir_walk_info:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r13, rax
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    call _bit_walk_info_into
    mov rax, r13
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_walk_info_into:                # path, output array, line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rsi, rdx
    call _bit_dir_list
    mov r14, rax
    xor r15d, r15d
1:  cmp r15, [r14 + 8]
    jge 5f
    mov rdi, rbx
    lea rsi, [rip + Lrt_slash]
    call _bit_cat
    mov [rsp + 8], rax
    mov rdi, rax
    mov rcx, [r14]
    mov rsi, [rcx + r15*8]
    call _bit_cat
    mov [rsp], rax
    mov rdi, [rsp + 8]
    call free@PLT
    mov rdi, [rsp]
    mov rsi, r13
    call _bit_path_info
    test rax, rax
    jz 4f
    cmp qword ptr [rax + 24], 2
    jne 2f
    mov [rsp + 8], rax
    mov rdi, [rsp]
    mov rsi, r12
    mov rdx, r13
    call _bit_walk_info_into
    mov rdi, [rsp + 8]
    call free@PLT
    jmp 4f
2:  mov rdi, r12
    mov rsi, rax
    mov rdx, r13
    call _bit_mas_add
    jmp 3f
4:  mov rdi, [rsp]
    call free@PLT
3:  mov rax, [r14]
    mov rdi, [rax + r15*8]
    call free@PLT
    inc r15
    jmp 1b
5:  mov rdi, [r14]
    call free@PLT
    mov rdi, r14
    call free@PLT
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret


_bit_basename:                      # rdi = путь → имя после последнего /
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov esi, 47
    call strrchr@PLT
    test rax, rax
    jz 1f
    inc rax
    jmp 2f
1:  mov rax, rbx
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_wstatus:                       # edi = статус wait → код выхода (сигнал → 128+номер), запоминает его
    mov eax, edi
    cmp eax, -1
    je 2f
    mov ecx, eax
    and ecx, 0x7f
    jnz 1f
    shr eax, 8
    and eax, 0xff
    jmp 3f
1:  lea eax, [rcx + 128]
    jmp 3f
2:  mov eax, 127
3:  mov [rip + Lrt_status], rax
    ret

_bit_status:                        # → код выхода последней команды
    mov rax, [rip + Lrt_status]
    ret

_bit_eof:                           # → 1 если ввод закончился
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    xor edi, edi
    call fflush@PLT
    mov rax, [rip + stdin@GOTPCREL]
    mov rbx, [rax]
    mov rdi, rbx
    call getc@PLT
    cmp eax, -1
    je 1f
    mov edi, eax
    mov rsi, rbx
    call ungetc@PLT
    xor eax, eax
    jmp 2f
1:  mov eax, 1
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_run_live:                      # rdi = команда: вывод сразу в терминал
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    xor edi, edi
    call fflush@PLT
    mov rdi, rbx
    call system@PLT
    mov edi, eax
    call _bit_wstatus
    pop r12
    pop rbx
    pop rbp
    ret

_bit_run:                           # rdi = команда, rsi = строка → её вывод
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    xor edi, edi
    call fflush@PLT
    mov rdi, rbx
    lea rsi, [rip + Lrt_r]
    call popen@PLT
    test rax, rax
    jz 9f
    mov r13, rax
    mov r14, 4096
    mov rdi, r14
    call _bit_alloc
    mov r15, rax
    mov qword ptr [rsp], 0
1:  mov rax, [rsp]
    lea rdi, [r15 + rax]
    mov esi, 1
    mov rdx, r14
    sub rdx, rax
    dec rdx
    mov rcx, r13
    call fread@PLT
    test rax, rax
    jz 3f
    add [rsp], rax
    mov rax, [rsp]
    lea rdx, [r14 - 1]
    cmp rax, rdx
    jl 1b
    shl r14, 1
    mov rdi, r15
    mov rsi, r14
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov r15, rax
    jmp 1b
3:  mov rax, [rsp]
    test rax, rax
    jz 4f
    cmp byte ptr [r15 + rax - 1], 10
    jne 4f
    dec rax
    mov [rsp], rax
4:  mov rax, [rsp]
    mov byte ptr [r15 + rax], 0
    mov rdi, r13
    call pclose@PLT
    mov edi, eax
    call _bit_wstatus
    mov rax, r15
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_erun]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_args:                          # → mas из аргументов командной строки
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov rbx, rax
    mov r12, [rip + Lrt_argc]
    mov r13, [rip + Lrt_argv]
    mov r14, 1
1:  cmp r14, r12
    jge 2f
    mov rdi, rbx
    mov rsi, [r13 + r14*8]
    xor edx, edx
    call _bit_mas_add
    inc r14
    jmp 1b
2:  mov rax, rbx
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_env:                           # rdi = имя → значение или ""
    push rbp
    mov rbp, rsp
    call getenv@PLT
    test rax, rax
    jnz 1f
    lea rax, [rip + Lrt_empty]
1:  mov rdi, rax
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    pop rbp
    ret

_bit_mkdtemp:                      # template, source line -> owned directory path
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rsi
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov r12, rax
    mov rdi, rax
    call strlen@PLT
    cmp rax, 6
    jb 9f
    lea rcx, [r12 + rax - 6]
    xor edx, edx
1:  cmp byte ptr [rcx + rdx], 88
    jne 9f
    inc rdx
    cmp rdx, 6
    jb 1b
    mov rdi, r12
    call mkdtemp@PLT
    test rax, rax
    jz 9f
    mov rax, r12
    pop r12
    pop rbx
    pop rbp
    ret
9:  mov rdi, r12
    call free@PLT
    lea rdi, [rip + Lrt_etmp]
    mov rsi, rbx
    call _bit_die

_bit_term_folder:                   # rdi = строка программы → текущая папка (новая строка)
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    xor edi, edi
    xor esi, esi
    call getcwd@PLT
    test rax, rax
    jz 9f
    add rsp, 8
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ecwd]
    mov rsi, rbx
    call _bit_die

_bit_term_go:                       # rdi = путь, rsi = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call chdir@PLT
    test eax, eax
    jnz 9f
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ego]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_env_set:                       # rdi = имя, rsi = значение, rdx = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rdx
    mov edx, 1
    call setenv@PLT
    test eax, eax
    jnz 9f
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eenv]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_clear:
    push rbp
    mov rbp, rsp
    lea rdi, [rip + Lrt_cls]
    xor eax, eax
    call printf@PLT
    xor edi, edi
    call fflush@PLT
    pop rbp
    ret

_bit_term_write:                    # rdi = string -> terminal, no newline, flushed
    push rbp
    mov rbp, rsp
    mov rsi, rdi
    lea rdi, [rip + Lrt_fmt_s]
    xor eax, eax
    call printf@PLT
    xor edi, edi
    call fflush@PLT
    pop rbp
    ret

_bit_wait:                          # rdi = milliseconds
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 32                    # timespec request and remainder
    mov rbx, rdi
    xor edi, edi
    call fflush@PLT
1:  test rbx, rbx
    jle 3f
    mov r12, 1000
    cmp rbx, r12
    cmovl r12, rbx
    sub rbx, r12
    mov rax, r12
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov [rsp], rax
    imul rdx, rdx, 1000000
    mov [rsp + 8], rdx
2:  mov rdi, rsp
    lea rsi, [rsp + 16]
    call nanosleep@PLT
    test eax, eax
    jz 1b
    call __errno_location@PLT
    cmp dword ptr [rax], 4         # EINTR
    jne 3f
    mov rax, [rsp + 16]
    mov rdx, [rsp + 24]
    mov [rsp], rax
    mov [rsp + 8], rdx
    jmp 2b
3:  add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret

_bit_exit:                          # rdi = код выхода
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    xor edi, edi
    call fflush@PLT
    mov rdi, rbx
    call exit@PLT

_bit_mem_used:                      # → пик памяти программы (Linux отдаёт в КБ)
    push rbp
    mov rbp, rsp
    sub rsp, 160
    xor edi, edi
    mov rsi, rsp
    call getrusage@PLT
    mov rax, [rsp + 32]
    shl rax, 10
    mov rsp, rbp
    pop rbp
    ret

_bit_mem_total:                     # → сколько байт памяти в компьютере (sysinfo)
    push rbp
    mov rbp, rsp
    sub rsp, 128
    mov rdi, rsp
    call sysinfo@PLT
    mov rax, [rsp + 32]
    mov ecx, dword ptr [rsp + 104]
    imul rax, rcx
    mov rsp, rbp
    pop rbp
    ret

_bit_str_bytes:                     # rdi = строка → mas из байтов
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call strlen@PLT
    mov r12, rax
    mov rdi, -1
    mov rsi, r12
    call _bit_mas_new
    mov r13, rax
    mov rdx, [r13]
    xor ecx, ecx
1:  cmp rcx, r12
    jge 2f
    movzx eax, byte ptr [rbx + rcx]
    mov [rdx + rcx*8], rax
    inc rcx
    jmp 1b
2:  mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_text:                      # rdi = mas байтов, rsi = от, rdx = до → строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    xor eax, eax
    test rsi, rsi
    cmovl rsi, rax
    mov rax, [rbx + 8]
    cmp rdx, rax
    cmovg rdx, rax
    cmp rdx, rsi
    cmovl rdx, rsi
    mov r12, rsi
    mov r13, rdx
    sub r13, rsi
    lea rdi, [r13 + 1]
    call _bit_alloc
    mov r14, rax
    mov rdx, [rbx]
    xor ecx, ecx
1:  cmp rcx, r13
    jge 2f
    lea rax, [r12 + rcx]
    mov rax, [rdx + rax*8]
    mov [r14 + rcx], al
    inc rcx
    jmp 1b
2:  mov byte ptr [r14 + r13], 0
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_join_num:
    xor edx, edx
    jmp _bit_mas_join_values

_bit_mas_join_dec:
    mov edx, 1
    jmp _bit_mas_join_values

_bit_mas_join_values:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov rdi, rax
    mov esi, 1
    call _bit_mas_register
    mov r14, rax
    mov [rsp], rax
    mov rdi, rsp
    call _bit_own_mas
    xor r15d, r15d
1:  cmp r15, [rbx + 8]
    jae 2f
    mov rax, [rbx]
    mov rdi, [rax + r15*8]
    mov rsi, r13
    call _bit_to_str
    mov rdi, rax
    call _bit_str_adopt
    mov [rsp + 16], rax
    lea rdi, [rsp + 16]
    call _bit_own_str
    mov rdi, r14
    mov rsi, [rsp + 16]
    xor edx, edx
    call _bit_mas_add_str
    call _bit_drop_owned
    inc r15
    jmp 1b
2:  mov rdi, r14
    mov rsi, r12
    call _bit_mas_join
    mov [rsp + 32], rax
    call _bit_drop_owned
    mov rax, [rsp + 32]
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_join:                      # rdi = mas строк, rsi = разделитель → одна строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov rdi, r12
    call strlen@PLT
    mov r13, rax
    xor r14d, r14d
    xor r15d, r15d
1:  cmp r15, [rbx + 8]
    jge 2f
    mov rax, [rbx]
    mov rdi, [rax + r15*8]
    call strlen@PLT
    add r14, rax
    add r14, r13
    inc r15
    jmp 1b
2:  lea rdi, [r14 + 1]
    call _bit_alloc
    mov [rsp], rax
    mov r14, rax
    xor r15d, r15d
3:  cmp r15, [rbx + 8]
    jge 5f
    test r15, r15
    jz 4f
    mov rdi, r14
    mov rsi, r12
    mov rdx, r13
    call memcpy@PLT
    add r14, r13
4:  mov rax, [rbx]
    mov rdi, [rax + r15*8]
    call strlen@PLT
    mov [rsp + 8], rax
    mov rdx, rax
    mov rax, [rbx]
    mov rsi, [rax + r15*8]
    mov rdi, r14
    call memcpy@PLT
    add r14, [rsp + 8]
    inc r15
    jmp 3b
5:  mov byte ptr [r14], 0
    mov rax, [rsp]
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_slice:                     # rdi = массив, rsi = от, rdx = до (включительно) → новый массив
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    xor eax, eax
    test rsi, rsi
    cmovl rsi, rax
    mov rax, [rbx + 8]
    dec rax
    cmp rdx, rax
    cmovg rdx, rax
    mov r13, rdx
    sub r13, rsi
    inc r13
    xor eax, eax
    test r13, r13
    cmovl r13, rax
    mov r12, rsi
    mov rdi, -1
    mov rsi, r13
    call _bit_mas_new
    mov r14, rax
    mov rdx, [rbx]
    mov r8, [r14]
    xor ecx, ecx
1:  cmp rcx, r13
    jge 2f
    lea rax, [r12 + rcx]
    mov rax, [rdx + rax*8]
    mov [r8 + rcx*8], rax
    inc rcx
    jmp 1b
2:  mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_slice:                     # rdi = строка, rsi = от, rdx = до (символы, включительно) → строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    xor eax, eax
    test rsi, rsi
    cmovl rsi, rax
    cmp rdx, rsi
    jl 8f
    mov r12, rdx
    sub r12, rsi
    xor ecx, ecx
1:  cmp rcx, rsi
    jge 2f
    movzx eax, byte ptr [rbx]
    test eax, eax
    jz 2f
    inc rbx
3:  movzx eax, byte ptr [rbx]
    and eax, 0xC0
    cmp eax, 0x80
    jne 4f
    inc rbx
    jmp 3b
4:  inc rcx
    jmp 1b
2:  mov r13, rbx
5:  test r12, r12
    js 6f
    movzx eax, byte ptr [rbx]
    test eax, eax
    jz 6f
    inc rbx
7:  movzx eax, byte ptr [rbx]
    and eax, 0xC0
    cmp eax, 0x80
    jne 9f
    inc rbx
    jmp 7b
9:  dec r12
    jmp 5b
6:  mov r14, rbx
    sub r14, r13
    lea rdi, [r14 + 1]
    call _bit_alloc
    mov r12, rax
    mov rdi, rax
    mov rsi, r13
    mov rdx, r14
    call memcpy@PLT
    mov byte ptr [r12 + r14], 0
    mov rax, r12
    jmp 10f
8:  lea rdi, [rip + Lrt_empty]
    xor esi, esi
    call _bit_substr
10: pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_file_line:                     # path, index, source line -> independent copy
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rsi
    mov rsi, rdx
    call _bit_file_read
    mov rbx, rax
    mov r13, rax
    test r12, r12
    js 4f
1:  test r12, r12
    jz 2f
    movzx eax, byte ptr [r13]
    inc r13
    test al, al
    jz 4f
    cmp al, 10
    jne 1b
    dec r12
    jmp 1b
2:  mov r14, r13
3:  mov al, [r13]
    test al, al
    jz 5f
    cmp al, 10
    je 5f
    inc r13
    jmp 3b
4:  lea r14, [rip + Lrt_empty]
    mov r13, r14
5:  mov rdi, r14
    mov rsi, r13
    sub rsi, r14
    call _bit_substr
    mov r12, rax
    mov rdi, rbx
    call free@PLT
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_file_slice:                    # path, from, to, line -> owned mas:string
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov rbx, rsi
    mov r12, rdx
    mov rsi, rcx
    call _bit_file_lines
    mov rdi, rax
    call _bit_mas_register_backed_strings
    mov r13, rax
    mov [rsp], r13
    mov rdi, rsp
    call _bit_own_mas
    mov rdi, r13
    mov rsi, rbx
    mov rdx, r12
    call _bit_mas_slice
    mov rdi, rax
    call _bit_mas_register_string_copy
    mov r14, rax
    call _bit_drop_owned
    mov rax, r14
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mas_sum:                       # rdi = массив, rsi = вид (0 num, 1 dec), rdx = строка программы
    mov r8, [rdi]
    mov r9, [rdi + 8]
    xor ecx, ecx
    cmp rsi, 1
    je 5f
    xor eax, eax
1:  cmp rcx, r9
    jge 8f
    add rax, [r8 + rcx*8]
    jo 9f
    inc rcx
    jmp 1b
5:  xorpd xmm0, xmm0
6:  cmp rcx, r9
    jge 7f
    addsd xmm0, [r8 + rcx*8]
    inc rcx
    jmp 6b
7:  movq rax, xmm0
8:  ret
9:  and rsp, -16
    lea rdi, [rip + Lrt_ovf]
    mov rsi, rdx
    call _bit_die

_bit_cmp_num:
    mov rax, [rdi]
    mov rcx, [rsi]
    cmp rax, rcx
    setg al
    setl cl
    movzx eax, al
    movzx ecx, cl
    sub eax, ecx
    ret

_bit_cmp_dec:
    movsd xmm0, [rdi]
    movsd xmm1, [rsi]
    xor eax, eax
    xor ecx, ecx
    ucomisd xmm0, xmm1
    seta al
    ucomisd xmm1, xmm0
    seta cl
    sub eax, ecx
    ret

_bit_mas_sort:                      # rdi = массив, rsi = вид элементов: сортирует на месте
    push rbp
    mov rbp, rsp
    mov r9, rsi
    mov rsi, [rdi + 8]
    mov rdi, [rdi]
    mov edx, 8
    lea rcx, [rip + _bit_cmp_num]
    cmp r9, 2
    jne 1f
    lea rcx, [rip + _bit_strptr_cmp]
    jmp 2f
1:  cmp r9, 1
    jne 2f
    lea rcx, [rip + _bit_cmp_dec]
2:  call qsort@PLT
    pop rbp
    ret

# bytes: [0] данные, [8] длина, [16] ёмкость, [24] лимит; один байт на элемент
_bit_bytes_new:                     # rdi = сколько байт (нулями) → bytes
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    xor eax, eax
    test rdi, rdi
    cmovl rdi, rax
    mov rbx, rdi
    mov edi, 32
    call _bit_alloc
    mov r12, rax
    mov r13, 16
    cmp rbx, r13
    cmovg r13, rbx
    mov rdi, r13
    mov esi, 1
    call calloc@PLT
    test rax, rax
    jz _bit_oom
    mov [r12], rax
    mov [r12 + 8], rbx
    mov [r12 + 16], r13
    mov qword ptr [r12 + 24], -1
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_bytes_add:                     # rdi = bytes, rsi = значение (младший байт)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rax, [rbx + 8]
    mov rcx, [rbx + 16]
    cmp rax, rcx
    jl 1f
    shl rcx, 1
    mov [rbx + 16], rcx
    mov rdi, [rbx]
    mov rsi, rcx
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov [rbx], rax
1:  mov rax, [rbx]
    mov rcx, [rbx + 8]
    mov [rax + rcx], r12b
    inc rcx
    mov [rbx + 8], rcx
    pop r12
    pop rbx
    pop rbp
    ret

_bit_bytes_slice:                   # rdi = bytes, rsi = от, rdx = до (включительно) → новые bytes
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    xor eax, eax
    test rsi, rsi
    cmovl rsi, rax
    mov rax, [rbx + 8]
    dec rax
    cmp rdx, rax
    cmovg rdx, rax
    mov r13, rdx
    sub r13, rsi
    inc r13
    xor eax, eax
    test r13, r13
    cmovl r13, rax
    mov r12, rsi
    mov rdi, r13
    call _bit_bytes_new
    mov r14, rax
    mov rdi, [r14]
    mov rsi, [rbx]
    add rsi, r12
    mov rdx, r13
    call memcpy@PLT
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_bytes_text:                    # rdi = bytes → строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, [rbx + 8]
    lea rdi, [r12 + 1]
    call _bit_alloc
    mov r13, rax
    mov rdi, rax
    mov rsi, [rbx]
    mov rdx, r12
    call memcpy@PLT
    mov byte ptr [r13 + r12], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_bytes_str:                     # rdi = bytes → "<01 a0 ff>"
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, [rbx + 8]
    lea rdi, [r12 + r12*2 + 3]
    call _bit_alloc
    mov r13, rax
    mov byte ptr [r13], 60
    mov r14, 1
    xor ecx, ecx
    lea r8, [rip + Lrt_hex]
1:  cmp rcx, r12
    jge 2f
    test rcx, rcx
    jz 3f
    mov byte ptr [r13 + r14], 32
    inc r14
3:  mov rax, [rbx]
    movzx edx, byte ptr [rax + rcx]
    mov eax, edx
    shr eax, 4
    movzx eax, byte ptr [r8 + rax]
    mov [r13 + r14], al
    inc r14
    and edx, 15
    movzx eax, byte ptr [r8 + rdx]
    mov [r13 + r14], al
    inc r14
    inc rcx
    jmp 1b
2:  mov byte ptr [r13 + r14], 62
    mov byte ptr [r13 + r14 + 1], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_file_load:                     # rdi = путь, rsi = строка → bytes (всё содержимое как есть)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    lea rsi, [rip + Lrt_rb]
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r13, rax
    mov rdi, r13
    xor esi, esi
    mov edx, 2
    call fseek@PLT
    test eax, eax
    jnz 8f
    mov rdi, r13
    call ftell@PLT
    test rax, rax
    js 8f
    mov r14, rax
    mov rdi, r13
    xor esi, esi
    xor edx, edx
    call fseek@PLT
    test eax, eax
    jnz 8f
    mov rdi, r14
    call _bit_bytes_new
    mov r15, rax
    mov rdi, [r15]
    mov esi, 1
    mov rdx, r14
    mov rcx, r13
    call fread@PLT
    cmp rax, r14
    jne 7f
    mov rdi, r13
    call fclose@PLT
    test eax, eax
    jnz 6f
    mov rax, r15
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  mov rdi, r13
    call fclose@PLT
6:  mov rdi, r15
    call _bit_bytes_free
    jmp 5f
8:  mov rdi, r13
    call fclose@PLT
5:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:  lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_file_save:                     # rdi = путь, rsi = bytes, rdx = строка: записывает байты как есть
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    lea rsi, [rip + Lrt_wb]
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r14, rax
    mov rdi, [r12]
    mov esi, 1
    mov rdx, [r12 + 8]
    mov rcx, r14
    call fwrite@PLT
    cmp rax, [r12 + 8]
    jne 8f
    mov rdi, r14
    call fclose@PLT
    test eax, eax
    jnz 9f
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov rdi, r14
    call fclose@PLT
9:  lea rdi, [rip + Lrt_ewrite]
    mov rsi, rbx
    mov rdx, r13
    call _bit_errpath

_bit_file_load_at:                  # path, offset, count, source line -> bytes
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rcx
    mov r13, rsi
    mov r14, rdx
    test r13, r13
    js 9f
    test r14, r14
    js 9f
    mov rdi, r14
    call _bit_bytes_new
    mov r15, rax
    mov rdi, rbx
    lea rsi, [rip + Lrt_rb]
    call fopen@PLT
    test rax, rax
    jz 8f
    mov [rsp], rax
    mov rdi, rax
    mov rsi, r13
    xor edx, edx
    call fseeko@PLT
    test eax, eax
    jnz 7f
    mov rdi, [r15]
    mov esi, 1
    mov rdx, r14
    mov rcx, [rsp]
    call fread@PLT
    mov [r15 + 8], rax
    mov rdi, [rsp]
    call ferror@PLT
    test eax, eax
    jnz 7f
    mov rdi, [rsp]
    call fclose@PLT
    test eax, eax
    jnz 8f
    mov rax, r15
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  mov rdi, [rsp]
    call fclose@PLT
8:  mov rdi, r15
    call _bit_bytes_free
    lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:  lea rdi, [rip + Lrt_echunk]
    mov rsi, r12
    call _bit_die

_bit_open_update:
    # O_WRONLY | O_CREAT (Linux), mode 0666 filtered by umask
    mov esi, 65
    mov edx, 438
    xor eax, eax
    jmp open@PLT

_bit_file_save_at:                  # path, bytes, offset, source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    test r13, r13
    js 9f
    call _bit_open_update
    test eax, eax
    js 8f
    mov r15d, eax
    mov edi, eax
    lea rsi, [rip + Lrt_wb]
    # fdopen does not truncate an existing descriptor
    call fdopen@PLT
    test rax, rax
    jz 6f
    mov r15, rax
    mov rdi, rax
    mov rsi, r13
    xor edx, edx
    call fseeko@PLT
    test eax, eax
    jnz 7f
    mov rdi, [r12]
    mov esi, 1
    mov rdx, [r12 + 8]
    mov rcx, r15
    call fwrite@PLT
    cmp rax, [r12 + 8]
    jne 7f
    mov rdi, r15
    call fclose@PLT
    test eax, eax
    jnz 8f
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
6:  mov edi, r15d
    call close@PLT
    jmp 8f
7:  mov rdi, r15
    call fclose@PLT
8:  lea rdi, [rip + Lrt_ewrite]
    mov rsi, rbx
    mov rdx, r14
    call _bit_errpath
9:  lea rdi, [rip + Lrt_echunk]
    mov rsi, r14
    call _bit_die

_bit_mem_free:                      # → свободно + буферы (sysinfo)
    push rbp
    mov rbp, rsp
    sub rsp, 128
    mov rdi, rsp
    call sysinfo@PLT
    mov rax, [rsp + 40]
    add rax, [rsp + 56]
    mov ecx, dword ptr [rsp + 104]
    imul rax, rcx
    mov rsp, rbp
    pop rbp
    ret

_bit_self_pid:                      # → pid текущего процесса
    push rbp
    mov rbp, rsp
    call getpid@PLT
    movsxd rax, eax
    pop rbp
    ret

_bit_bytes_addr:                    # rdi = bytes → адрес данных
    mov rax, [rdi]
    ret

_bit_bytes_num:                     # rdi = bytes, rsi = номер, rdx = строка -> 8 байт как число
    test rsi, rsi
    js 9f
    lea rax, [rsi + 8]
    cmp rax, [rdi + 8]
    jg 9f
    mov rax, [rdi]
    mov rax, [rax + rsi]
    ret
9:  and rsp, -16
    lea rdi, [rip + Lrt_e8]
    mov rsi, rdx
    call _bit_die

_bit_bytes_put:                     # rdi = bytes, rsi = номер, rdx = число, rcx = строка
    test rsi, rsi
    js 9f
    lea rax, [rsi + 8]
    cmp rax, [rdi + 8]
    jg 9f
    mov rax, [rdi]
    mov [rax + rsi], rdx
    ret
9:  and rsp, -16
    lea rdi, [rip + Lrt_e8]
    mov rsi, rcx
    call _bit_die

_bit_hexval_ptr:                    # rdi = указатель -> rax = число, rdx = конец
    xor eax, eax
1:  movzx r8d, byte ptr [rdi]
    lea r9d, [r8 - 48]
    cmp r9d, 9
    jbe 3f
    or r8d, 0x20
    lea r9d, [r8 - 97]
    cmp r9d, 5
    ja 2f
    add r9d, 10
3:  shl rax, 4
    or rax, r9
    inc rdi
    jmp 1b
2:  mov rdx, rdi
    ret

_bit_str_hex:                       # rdi = строка -> число (hex, можно с 0x)
    push rbp
    mov rbp, rsp
1:  movzx eax, byte ptr [rdi]
    cmp eax, 32
    jne 2f
    inc rdi
    jmp 1b
2:  cmp byte ptr [rdi], 48
    jne 3f
    movzx eax, byte ptr [rdi + 1]
    or eax, 0x20
    cmp eax, 120
    jne 3f
    add rdi, 2
3:  call _bit_hexval_ptr
    pop rbp
    ret

_bit_drop_str:                      # release an adopted string reference
    jmp _bit_str_release

_bit_bytes_free:                    # rdi = bytes (или 0) -> освободить буфер и описатель
    test rdi, rdi
    jz 1f
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    mov rdi, [rbx]
    call free@PLT
    mov rdi, rbx
    call free@PLT
    add rsp, 8
    pop rbx
    pop rbp
1:  ret

_bit_tcp_connect:                   # rdi = "ip:port", rsi = строка -> TCP conn
    mov edx, 1
    jmp _bit_ip_connect

_bit_udp_connect:                   # rdi = "ip:port", rsi = строка -> UDP conn
    mov edx, 2
    jmp _bit_ip_connect

_bit_ip_connect:                    # rdi = адрес, rsi = строка, rdx = тип сокета
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 120
    mov [rsp + 96], rdx
    mov rbx, rdi
    mov r12, rsi
    lea r13, [rsp]
    mov rcx, rbx
    mov rdx, r13
1:  movzx eax, byte ptr [rcx]
    test eax, eax
    jz 9f
    cmp eax, 58
    je 2f
    lea r9, [rsp + 15]
    cmp rdx, r9
    jae 9f
    mov [rdx], al
    inc rcx
    inc rdx
    jmp 1b
2:  mov byte ptr [rdx], 0
    inc rcx
    xor r8d, r8d
    cmp byte ptr [rcx], 0
    je 9f
3:  movzx eax, byte ptr [rcx]
    test eax, eax
    jz 4f
    sub eax, 48
    cmp eax, 9
    ja 9f
    cmp r8d, 6553
    ja 9f
    jne 5f
    cmp eax, 5
    ja 9f
5:  imul r8d, r8d, 10
    add r8d, eax
    inc rcx
    jmp 3b
4:  lea rdx, [rsp + 80]
    xor eax, eax
    mov [rdx], rax
    mov [rdx + 8], rax
    mov word ptr [rdx], 2
    mov eax, r8d
    mov ecx, eax
    shl eax, 8
    shr ecx, 8
    or eax, ecx
    mov [rdx + 2], ax
    mov edi, 2
    lea rsi, [rsp]
    lea rdx, [rsp + 84]
    call inet_pton@PLT
    cmp eax, 1
    jne 9f
    mov edi, 2
    mov esi, [rsp + 96]
    xor edx, edx
    call socket@PLT
    test eax, eax
    js 9f
    mov ebx, eax
    mov edi, ebx
    lea rsi, [rsp + 80]
    mov edx, 16
    call connect@PLT
    test eax, eax
    jnz 8f
    mov eax, ebx
    add rsp, 120
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  call _bit_errno_code
    mov rdi, rax
    call _bit_set_errcode
    mov edi, ebx
    call close@PLT
    jmp 10f
9:  xor edi, edi
    call _bit_set_errcode
10: add rsp, 120
    lea rdi, [rip + Lrt_enet]
    mov rsi, r12
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_tcp_connect_timed:               # rdi = "ip:port", rsi = таймаут мс, rdx = строка -> TCP conn
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 112
    mov r13, rdx                      # строка исходника
    mov r12d, esi                     # таймаут мс
    test rsi, rsi
    js 10f
    cmp rsi, 2147483647
    jg 10f
    mov rcx, rdi
    lea rdx, [rsp]
1:  movzx eax, byte ptr [rcx]
    test eax, eax
    jz 9f                             # пустой адрес
    cmp eax, 58
    je 2f
    lea r9, [rsp + 15]
    cmp rdx, r9
    jae 9f
    mov [rdx], al
    inc rcx
    inc rdx
    jmp 1b
2:  mov byte ptr [rdx], 0
    inc rcx
    xor r8d, r8d
    cmp byte ptr [rcx], 0
    je 9f
3:  movzx eax, byte ptr [rcx]
    test eax, eax
    jz 4f
    sub eax, 48
    cmp eax, 9
    ja 9f
    cmp r8d, 6553
    ja 9f
    jne 5f
    cmp eax, 5
    ja 9f
5:  imul r8d, r8d, 10
    add r8d, eax
    inc rcx
    jmp 3b
4:  lea rdx, [rsp + 80]
    xor eax, eax
    mov [rdx], rax
    mov [rdx + 8], rax
    mov word ptr [rdx], 2
    mov eax, r8d
    mov ecx, eax
    shl eax, 8
    shr ecx, 8
    or eax, ecx
    mov [rdx + 2], ax
    mov edi, 2
    lea rsi, [rsp]
    lea rdx, [rsp + 84]
    call inet_pton@PLT
    cmp eax, 1
    jne 9f
    mov edi, 2
    mov esi, 1
    xor edx, edx
    call socket@PLT
    test eax, eax
    js 9f
    mov ebx, eax
    mov edi, ebx
    mov esi, 3                       # F_GETFL
    call fcntl@PLT
    test eax, eax
    js 8f
    or eax, 2048                   # O_NONBLOCK (Linux)
    mov r14d, eax
    mov edi, ebx
    mov esi, 4                       # F_SETFL
    mov edx, r14d
    call fcntl@PLT
    test eax, eax
    js 8f
    mov edi, ebx
    lea rsi, [rsp + 80]
    mov edx, 16
    call connect@PLT
    test eax, eax
    jz 11f                            # подключился сразу
    call __errno_location@PLT
    mov eax, dword ptr [rax]
    cmp eax, 115                       # EINPROGRESS (Linux)
    jne 7f
    mov [rsp + 32], ebx
    mov dword ptr [rsp + 36], 4       # POLLOUT; revents = 0
    lea rdi, [rsp + 32]
    mov esi, 1
    mov edx, r12d
    call poll@PLT
    test eax, eax
    jz 6f                             # истёк таймаут
    js 7f                             # ошибка poll
11: mov edi, ebx
    mov esi, 1                    # SOL_SOCKET (Linux)
    mov edx, 4                     # SO_ERROR
    lea rcx, [rsp + 96]
    mov dword ptr [rsp + 100], 4
    lea r8, [rsp + 100]
    call getsockopt@PLT
    test eax, eax
    jnz 7f
    mov edi, dword ptr [rsp + 96]
    test edi, edi
    jz 12f                            # ошибки нет — подключён
    call _bit_errno_map
    mov rdi, rax
    call _bit_set_errcode
    mov edi, ebx
    call close@PLT
    lea rdi, [rip + Lrt_enet]
    jmp 71f
12: mov edi, ebx
    mov esi, 3                       # F_GETFL
    call fcntl@PLT
    test eax, eax
    js 8f
    and eax, -2049                  # снять O_NONBLOCK (Linux)
    mov edi, ebx
    mov esi, 4                       # F_SETFL
    mov edx, eax
    call fcntl@PLT
    test eax, eax
    js 8f
    mov eax, ebx
    add rsp, 112
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
6:  mov edi, 2
    call _bit_set_errcode
    mov edi, ebx
    call close@PLT
    lea rdi, [rip + Lrt_econn_timeout]
    jmp 71f
7:  call _bit_errno_code
    mov rdi, rax
    call _bit_set_errcode
    mov edi, ebx
    call close@PLT
    lea rdi, [rip + Lrt_enet]
    jmp 71f
8:  xor edi, edi
    call _bit_set_errcode
    mov edi, ebx
    call close@PLT
    lea rdi, [rip + Lrt_enet]
    jmp 71f
9:  xor edi, edi
    call _bit_set_errcode
    lea rdi, [rip + Lrt_enet]
    jmp 71f
10: xor edi, edi
    call _bit_set_errcode
    lea rdi, [rip + Lrt_econn_args]
71: mov rsi, r13
    add rsp, 112
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_tcp_listen:                    # port, line -> server
    mov rdx, rsi
    xor esi, esi
    jmp _bit_tcp_listen_at

_bit_tcp_listen_at:                 # port, IPv4 address or null, line -> server
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov rbx, -1
    test r12, r12
    js 9f
    cmp r12, 65535
    ja 9f
    xor eax, eax
    mov [rsp], rax
    mov [rsp + 8], rax
    mov word ptr [rsp], 2       # Darwin sockaddr_in: length 16, AF_INET 2
    mov eax, r12d
    rol ax, 8
    mov [rsp + 2], ax
    test r13, r13
    jz 1f
    mov edi, 2
    mov rsi, r13
    lea rdx, [rsp + 4]
    call inet_pton@PLT
    cmp eax, 1
    jne 8f
1:  mov edi, 2
    mov esi, 1
    xor edx, edx
    call socket@PLT
    test eax, eax
    js 9f
    mov ebx, eax
    mov dword ptr [rsp + 16], 1
    mov edi, ebx
    mov esi, 1                 # Darwin SOL_SOCKET
    mov edx, 2                      # Linux SO_REUSEADDR
    lea rcx, [rsp + 16]
    mov r8d, 4
    call setsockopt@PLT
    test eax, eax
    jnz 7f
    mov edi, ebx
    mov rsi, rsp
    mov edx, 16
    call bind@PLT
    test eax, eax
    jnz 7f
    mov edi, ebx
    mov esi, 16
    call listen@PLT
    test eax, eax
    jnz 7f
    mov eax, ebx
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  mov edi, ebx
    call close@PLT
9:  lea rdi, [rip + Lrt_elisten]
    jmp 6f
8:  lea rdi, [rip + Lrt_elisten_addr]
6:  mov rsi, r14
    call _bit_die

_bit_tcp_accept:                    # rdi = server, rsi = строка -> conn
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rsi
    xor esi, esi
    xor edx, edx
    call accept@PLT
    test eax, eax
    js 9f
    add rsp, 8
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eaccept]
    mov rsi, rbx
    add rsp, 8
    pop rbx
    pop rbp
    jmp _bit_die

_bit_sock_peer:                     # socket, source line -> owned "IPv4:port"
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72
    mov r12, rsi
    mov dword ptr [rsp + 16], 16
    mov rsi, rsp
    lea rdx, [rsp + 16]
    call getpeername@PLT
    test eax, eax
    jnz 9f
    movzx ebx, word ptr [rsp + 2]
    rol bx, 8
    mov edi, 2
    lea rsi, [rsp + 4]
    lea rdx, [rsp + 32]
    mov ecx, 16
    call inet_ntop@PLT
    test rax, rax
    jz 9f
    lea rdi, [rsp + 32]
    lea rsi, [rip + Lrt_peer_colon]
    call _bit_cat
    mov r13, rax
    mov edi, ebx
    call _bit_num_str
    mov r14, rax
    mov rdi, r13
    mov rsi, r14
    call _bit_cat
    mov r15, rax
    mov rdi, r13
    call free@PLT
    mov rdi, r14
    call free@PLT
    mov rax, r15
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_epeer]
    mov rsi, r12
    call _bit_die

_bit_sock_send_bytes:               # socket, bytes, source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov rbx, rdi
    mov r12, [rsi]
    mov r13, [rsi + 8]
    mov r14, rdx
1:  mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 16384
    call send@PLT
    test rax, rax
    jg 2f
    jz 5f
    call __errno_location@PLT
    cmp dword ptr [rax], 4
    je 1b
    jmp 9f
2:  add r12, rax
    sub r13, rax
    jnz 1b
    jmp 3f
5:  test r13, r13
    jz 3f
    jmp 9f
3:  add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_esend]
    mov rsi, r14
    call _bit_die

_bit_sock_send:                     # rdi = conn, rsi = строка, rdx = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, r12
    call strlen@PLT
    mov [rsp], r12
    mov [rsp + 8], rax
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call _bit_sock_send_bytes
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_sock_recv:                     # rdi = conn, rsi = строка -> строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r13, rsi
    mov edi, 65536
    call _bit_alloc
    mov r12, rax
    mov rdi, rbx
    mov rsi, r12
    mov edx, 65535
    xor ecx, ecx
    call recv@PLT
    test rax, rax
    js 9f
    mov byte ptr [r12 + rax], 0
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  mov rdi, r12
    call free@PLT
    lea rdi, [rip + Lrt_erecv]
    mov rsi, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_socket_wait:                   # socket, timeout in ms -> poll result
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov dword ptr [rsp], edi
    mov r12d, esi
    xor edi, edi
    call _bit_os_clock
    lea r13, [rax + r12]           # absolute deadline
    mov r14, r12
1:  mov dword ptr [rsp + 4], 1     # POLLIN; clear revents
    mov rdi, rsp
    mov esi, 1
    mov edx, r14d
    call poll@PLT
    test eax, eax
    jns 3f
    call __errno_location@PLT
    cmp dword ptr [rax], 4         # EINTR
    jne 2f
    xor edi, edi
    call _bit_os_clock
    mov r14, r13
    sub r14, rax
    jg 1b
    xor eax, eax
    jmp 3f
2:  mov eax, -1
3:  add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_sock_recv_timed:               # socket, count, timeout in ms, source line -> string
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rcx
    cmp r12, 1
    jl 9f
    cmp r12, 2147483647
    jg 9f
    test rdx, rdx
    js 9f
    cmp rdx, 2147483647
    jg 9f
    mov rsi, rdx
    call _bit_socket_wait
    test eax, eax
    jz 8f
    js 7f
    lea rdi, [r12 + 1]
    call _bit_alloc
    mov r14, rax
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r12
    xor ecx, ecx
    call recv@PLT
    test eax, eax
    js 6f
    mov eax, eax
    mov byte ptr [r14 + rax], 0
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
6:  mov rdi, r14
    call free@PLT
7:  lea rdi, [rip + Lrt_erecv]
    jmp 5f
8:  mov edi, 2
    call _bit_set_errcode
    lea rdi, [rip + Lrt_erecv_timeout]
    jmp 5f
9:  lea rdi, [rip + Lrt_erecv_args]
5:  mov rsi, r13
    call _bit_die

_bit_sock_recv_bytes:               # socket, count, timeout ms, source line -> bytes
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rcx
    cmp r12, 1
    jl 9f
    cmp r12, 2147483647
    jg 9f
    test rdx, rdx
    js 9f
    cmp rdx, 2147483647
    jg 9f
    mov rsi, rdx
    call _bit_socket_wait
    test eax, eax
    jz 8f
    js 7f
    mov rdi, r12
    call _bit_bytes_new
    mov r14, rax
    mov rdi, rbx
    mov rsi, [r14]
    mov rdx, r12
    xor ecx, ecx
    call recv@PLT
    test eax, eax
    js 6f
    mov eax, eax
    mov [r14 + 8], rax
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
6:  mov rdi, r14
    call _bit_bytes_free
7:  lea rdi, [rip + Lrt_erecv]
    jmp 5f
8:  mov edi, 2
    call _bit_set_errcode
    lea rdi, [rip + Lrt_erecv_timeout]
    jmp 5f
9:  lea rdi, [rip + Lrt_erecv_args]
5:  mov rsi, r13
    call _bit_die

_bit_sock_close:                    # rdi = conn/server
    jmp close@PLT

_bit_shquote:                       # rdi = строка -> 'строка' с экранированием
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call strlen@PLT
    lea rdi, [rax*4 + 3]
    call _bit_alloc
    mov r12, rax
    mov r13, rbx
    mov r14, rax
    mov byte ptr [r14], 39
    inc r14
1:  movzx eax, byte ptr [r13]
    test eax, eax
    jz 3f
    inc r13
    cmp eax, 39
    jne 2f
    mov byte ptr [r14], 39
    mov byte ptr [r14 + 1], 92
    mov byte ptr [r14 + 2], 39
    mov byte ptr [r14 + 3], 39
    add r14, 4
    jmp 1b
2:  mov [r14], al
    inc r14
    jmp 1b
3:  mov byte ptr [r14], 39
    mov byte ptr [r14 + 1], 0
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_spawn_capture:                 # rdi = argv (char**, NULL-терм), rsi = строка → вывод stdout
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    xor edi, edi
    call fflush@PLT
    lea rdi, [rsp]
    call pipe@PLT
    test eax, eax
    js 9f
    call fork@PLT
    test eax, eax
    js 8f
    jnz 2f
    mov edi, dword ptr [rsp + 4]
    mov esi, 1
    call dup2@PLT
    mov edi, dword ptr [rsp]
    call close@PLT
    mov edi, dword ptr [rsp + 4]
    call close@PLT
    mov rdi, [rbx]
    mov rsi, rbx
    call execvp@PLT
    mov edi, 127
    call exit@PLT
2:  mov r13d, eax
    mov edi, dword ptr [rsp + 4]
    call close@PLT
    mov edi, 4096
    call _bit_alloc
    mov r14, rax
    mov r15, 4096
    mov qword ptr [rsp + 8], 0
3:  mov rax, [rsp + 8]
    lea rax, [rax + 1]
    cmp rax, r15
    jb 4f
    shl r15, 1
    mov rdi, r14
    mov rsi, r15
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov r14, rax
4:  mov edi, dword ptr [rsp]
    mov rsi, r14
    add rsi, [rsp + 8]
    mov rdx, r15
    sub rdx, [rsp + 8]
    dec rdx
    call read@PLT
    test rax, rax
    jle 5f
    add [rsp + 8], rax
    jmp 3b
5:  mov edi, dword ptr [rsp]
    call close@PLT
    mov edi, r13d
    lea rsi, [rsp + 16]
    xor edx, edx
    call waitpid@PLT
    mov edi, dword ptr [rsp + 16]
    call _bit_wstatus
    mov rax, [rsp + 8]
    test rax, rax
    jz 6f
    cmp byte ptr [r14 + rax - 1], 10
    jne 6f
    dec rax
    mov [rsp + 8], rax
6:  mov rax, [rsp + 8]
    mov byte ptr [r14 + rax], 0
    mov rax, r14
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov edi, dword ptr [rsp]
    call close@PLT
    mov edi, dword ptr [rsp + 4]
    call close@PLT
9:  lea rdi, [rip + Lrt_erun]
    mov rsi, r12
    call _bit_die

_bit_compiler_run_direct:                  # argv array -> status, preserving Ctrl+C cleanup
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    cmp qword ptr [rdi + 8], 0
    je 8f
    call _bit_mas_argv
    mov r12, rax
    mov edi, 2
    mov esi, 1                    # SIG_IGN in the compiler
    call signal@PLT
    cmp rax, -1
    je 7f
    mov r13, rax
    mov edi, 3
    mov esi, 1
    call signal@PLT
    cmp rax, -1
    je 6f
    mov r14, rax
    xor edi, edi
    call fflush@PLT
    call fork@PLT
    test eax, eax
    js 5f
    jnz 2f
    mov edi, 2
    mov rsi, r13
    call signal@PLT
    mov edi, 3
    mov rsi, r14
    call signal@PLT
    mov rdi, [r12]
    mov rsi, r12
    call execvp@PLT
    mov edi, 127
    call exit@PLT
2:  movsxd r15, eax
3:  mov rdi, r15
    mov rsi, rsp
    xor edx, edx
    call waitpid@PLT
    test eax, eax
    jns 4f
    call __errno_location@PLT
    cmp dword ptr [rax], 4        # EINTR
    je 3b
5:  mov edi, -1
    call _bit_wstatus
    mov r15, rax
    jmp 9f
4:  mov edi, dword ptr [rsp]
    call _bit_wstatus
    mov r15, rax
9:  mov edi, 3
    mov rsi, r14
    call signal@PLT
    mov edi, 2
    mov rsi, r13
    call signal@PLT
    mov rdi, r12
    call free@PLT
    mov rax, r15
    jmp 10f
6:  mov edi, 2
    mov rsi, r13
    call signal@PLT
7:  mov rdi, r12
    call free@PLT
8:  mov edi, -1
    call _bit_wstatus
10: add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_spawn_status:                  # rdi = argv, rsi = тихо(0/1), rdx = строка → код выхода
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor edi, edi
    call fflush@PLT
    call fork@PLT
    test eax, eax
    js 9f
    jnz 2f
    test r12, r12
    jz 1f
    lea rdi, [rip + Lrt_devnull]
    mov esi, 1
    xor eax, eax
    call open@PLT
    test eax, eax
    js 1f
    mov r12d, eax
    mov edi, r12d
    mov esi, 1
    call dup2@PLT
    mov edi, r12d
    mov esi, 2
    call dup2@PLT
1:  mov rdi, [rbx]
    mov rsi, rbx
    call execvp@PLT
    mov edi, 127
    call exit@PLT
2:  mov edi, eax
    lea rsi, [rsp]
    xor edx, edx
    call waitpid@PLT
    mov edi, dword ptr [rsp]
    call _bit_wstatus
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_erun]
    mov rsi, r13
    call _bit_die

_bit_resolve:                       # rdi = имя хоста, rsi = строка -> IP-адрес строкой
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov r12, rsi
    call gethostbyname@PLT
    test rax, rax
    jz 9f
    mov rcx, [rax + 24]
    mov rbx, [rcx]
    mov edi, 32
    call _bit_alloc
    mov rdx, rax
    mov edi, 2
    mov rsi, rbx
    mov ecx, 32
    call inet_ntop@PLT
    test rax, rax
    jz 9f
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_edns]
    mov rsi, r12
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_ping_clock:                    # monotonic milliseconds, -1 on failure
    sub rsp, 24
    mov edi, 1                      # CLOCK_MONOTONIC on Linux
    mov rsi, rsp
    call clock_gettime@PLT
    test eax, eax
    jnz 1f
    imul rcx, qword ptr [rsp], 1000
    mov rax, [rsp + 8]
    xor edx, edx
    mov esi, 1000000
    div rsi
    add rax, rcx
    jmp 2f
1:  mov rax, -1
2:  add rsp, 24
    ret

_bit_ping:                          # host -> ICMP echo reply, without a subprocess
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 344
    mov rbx, rdi
    mov r12, -1                    # socket
    xor r13d, r13d                 # addrinfo list
    test rbx, rbx
    jz 9f
    cmp byte ptr [rbx], 0
    je 9f
    pxor xmm0, xmm0
    movdqu [rsp], xmm0
    movdqu [rsp + 16], xmm0
    movdqu [rsp + 32], xmm0
    mov dword ptr [rsp + 8], 2     # SOCK_DGRAM, any IP family
    mov rdi, rbx
    xor esi, esi
    mov rdx, rsp
    lea rcx, [rsp + 48]
    call getaddrinfo@PLT
    test eax, eax
    jnz 9f
    mov r13, [rsp + 48]
    test r13, r13
    jz 9f
    mov r14, r13
11: mov eax, [r14 + 4]            # ai_family
    cmp eax, 2
    je 12f
    cmp eax, 10                   # AF_INET6 on Linux
    je 12f
    mov r14, [r14 + 40]
    test r14, r14
    jnz 11b
    jmp 9f
12: mov [rsp + 4], eax            # retain family after freeaddrinfo
    mov r15d, [r14 + 16]          # ai_addrlen
    mov r14, [r14 + 24]           # ai_addr on Linux
    test r14, r14
    jz 9f
    mov edi, eax
    mov esi, 2                    # SOCK_DGRAM
    mov edx, 1                    # IPPROTO_ICMP
    cmp eax, 2
    je 13f
    mov edx, 58                   # IPPROTO_ICMPV6
13: call socket@PLT
    test eax, eax
    js 9f
    mov r12d, eax
    mov edi, eax
    mov rsi, r14
    mov edx, r15d
    call connect@PLT
    mov r14d, eax
    mov rdi, r13
    call freeaddrinfo@PLT
    xor r13d, r13d
    test r14d, r14d
    jnz 9f
    movabs rax, 0x6251000035f10008
    cmp dword ptr [rsp + 4], 2
    je 14f
    movabs rax, 0x6251000000000080 # ICMPv6 echo; OS supplies checksum
14: mov [rsp + 56], rax
    movabs rax, 0x676e69702d746962
    mov [rsp + 64], rax
    mov edi, r12d
    lea rsi, [rsp + 56]
    mov edx, 16
    xor ecx, ecx
    call send@PLT
    cmp rax, 16
    jne 9f
    call _bit_ping_clock
    test rax, rax
    js 9f
    lea r15, [rax + 1000]         # one-second deadline
    mov r14, 1000
1:  mov [rsp + 72], r12d
    mov dword ptr [rsp + 76], 1  # POLLIN; clear revents
    lea rdi, [rsp + 72]
    mov esi, 1
    mov edx, r14d
    call poll@PLT
    test eax, eax
    jz 9f
    js 6f
    mov edi, r12d
    lea rsi, [rsp + 80]
    mov edx, 256
    xor ecx, ecx
    call recv@PLT
    test rax, rax
    js 6f
    cmp rax, 16
    jl 7f
    xor ecx, ecx
    movzx edx, byte ptr [rsp + 80]
    mov r8d, edx
    shr r8d, 4
    cmp r8d, 4
    jne 2f
    and edx, 15                   # Darwin includes IPv4 header
    lea rcx, [rdx * 4]
    cmp rcx, 20
    jb 7f
2:  lea rdx, [rcx + 16]
    cmp rax, rdx
    jb 7f
    lea rdx, [rsp + 80]
    add rdx, rcx
    cmp byte ptr [rdx + 1], 0
    jne 7f
    cmp dword ptr [rsp + 4], 2
    jne 15f
    cmp byte ptr [rdx], 0          # ICMP echo reply
    jne 7f
    jmp 16f
15: cmp byte ptr [rdx], 129        # ICMPv6 echo reply
    jne 7f
16: cmp word ptr [rdx + 6], 0x6251
    jne 7f
    movabs rax, 0x676e69702d746962
    cmp qword ptr [rdx + 8], rax
    jne 7f
    mov r14d, 1
    jmp 8f
6:  call __errno_location@PLT
    cmp dword ptr [rax], 4       # EINTR
    jne 9f
7:  call _bit_ping_clock
    test rax, rax
    js 9f
    mov r14, r15
    sub r14, rax
    jg 1b
9:  xor r14d, r14d
8:  cmp r12, -1
    je 3f
    mov edi, r12d
    call close@PLT
3:  test r13, r13
    jz 4f
    mov rdi, r13
    call freeaddrinfo@PLT
4:  mov rax, r14
    add rsp, 344
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_num:                       # rdi = строка -> число
    mov rcx, rdi
    xor r8d, r8d
1:  movzx eax, byte ptr [rcx]
    cmp eax, 32
    jne 2f
    inc rcx
    jmp 1b
2:  cmp eax, 45
    jne 3f
    mov r8d, 1
    inc rcx
3:  xor eax, eax
4:  movzx edx, byte ptr [rcx]
    sub edx, 48
    cmp edx, 9
    ja 5f
    imul rax, rax, 10
    add rax, rdx
    inc rcx
    jmp 4b
5:  test r8d, r8d
    jz 6f
    neg rax
6:  ret

_bit_str_num_checked:               # rdi = string, rsi = source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    call __errno_location@PLT
    mov r13, rax
    mov dword ptr [r13], 0
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 10
    call strtoll@PLT
    mov r14, rax
    cmp dword ptr [r13], 0
    jne 9f
    mov rcx, [rsp]
    cmp rcx, rbx
    je 9f
1:  movzx eax, byte ptr [rcx]
    inc rcx
    test eax, eax
    jz 2f
    cmp eax, 32
    je 1b
    sub eax, 9
    cmp eax, 4
    jbe 1b
    jmp 9f
2:  mov rax, r14
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_badnum]
    mov rsi, r12
    call _bit_die

_bit_str_lines:                     # rdi = строка -> mas строк
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call strlen@PLT
    mov r12, rax
    lea rdi, [rax + 1]
    call _bit_alloc
    mov r13, rax
    mov rdi, rax
    mov rsi, rbx
    lea rdx, [r12 + 1]
    call memcpy@PLT
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    mov rbx, r13
    mov r12, r13
1:  movzx eax, byte ptr [r12]
    test eax, eax
    jz 3f
    cmp eax, 10
    jne 2f
    mov byte ptr [r12], 0
    mov rdi, r14
    mov rsi, rbx
    xor edx, edx
    call _bit_mas_add
    inc r12
    mov rbx, r12
    jmp 1b
2:  inc r12
    jmp 1b
3:  mov rdi, r14
    mov rsi, rbx
    xor edx, edx
    call _bit_mas_add
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_os_host:                       # -> имя компьютера
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov edi, 256
    call _bit_alloc
    mov rbx, rax
    mov rdi, rbx
    mov esi, 256
    call gethostname@PLT
    mov rax, rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_os_user:                       # -> имя пользователя
    push rbp
    mov rbp, rsp
    lea rdi, [rip + Lrt_userenv]
    call getenv@PLT
    test rax, rax
    jnz 1f
    lea rax, [rip + Lrt_empty]
1:  pop rbp
    ret

_bit_os_clock:                      # rdi = source line -> monotonic milliseconds
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 24
    mov rbx, rdi
    mov edi, 1                       # CLOCK_MONOTONIC on Linux
    mov rsi, rsp
    call clock_gettime@PLT
    test eax, eax
    jnz 9f
    imul rcx, qword ptr [rsp], 1000
    mov rax, [rsp + 8]
    xor edx, edx
    mov esi, 1000000
    div rsi
    add rax, rcx
    add rsp, 24
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eclock]
    mov rsi, rbx
    call _bit_die

_bit_os_now:                        # -> время (секунды)
    push rbp
    mov rbp, rsp
    xor edi, edi
    call time@PLT
    pop rbp
    ret

_bit_os_cpus:                       # source line -> online logical processors
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    mov edi, 84                    # glibc _SC_NPROCESSORS_ONLN
    call sysconf@PLT
    cmp rax, 1
    jl 9f
    add rsp, 8
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ecpus]
    mov rsi, rbx
    call _bit_die

_bit_procs_add:                    # array, pid, name, source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov rdi, r12
    call _bit_num_str
    mov r15, rax
    mov rdi, rax
    lea rsi, [rip + Lrt_pspc]
    call _bit_cat
    mov r12, rax
    mov rdi, r15
    call free@PLT
    mov rdi, r12
    mov rsi, r13
    call _bit_cat
    mov r15, rax
    mov rdi, r12
    call free@PLT
    mov rdi, rbx
    mov rsi, r15
    mov rdx, r14
    call _bit_mas_add
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_procs_finish:                 # array -> joined string; free temporary entries
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    lea rsi, [rip + Lrt_pnl]
    call _bit_mas_join
    mov r12, rax
    xor r13d, r13d
1:  cmp r13, [rbx + 8]
    jge 2f
    mov rax, [rbx]
    mov rdi, [rax + r13*8]
    call free@PLT
    inc r13
    jmp 1b
2:  mov rdi, [rbx]
    call free@PLT
    mov rdi, rbx
    call free@PLT
    mov rax, r12
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_os_procs:                     # source line -> PID and process name per line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 408
    mov rbx, rdi
    lea rdi, [rip + Lrt_procdir]
    call opendir@PLT
    test rax, rax
    jz 8f
    mov r12, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r13, rax
1:  call __errno_location@PLT
    mov dword ptr [rax], 0
    mov rdi, r12
    call readdir@PLT
    test rax, rax
    jz 7f
    lea rdi, [rax + 19]
    movzx eax, byte ptr [rdi]
    sub eax, 48
    cmp eax, 9
    ja 1b
    lea rsi, [rsp + 384]
    mov edx, 10
    call strtoll@PLT
    cmp rax, 0
    jle 1b
    mov rdx, [rsp + 384]
    cmp byte ptr [rdx], 0
    jne 1b
    mov r14, rax
    mov rdi, rsp
    mov esi, 128
    lea rdx, [rip + Lrt_fcomm]
    mov rcx, r14
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    lea rsi, [rip + Lrt_rb]
    call fopen@PLT
    test rax, rax
    jz 1b
    mov r15, rax
    lea rdi, [rsp + 128]
    mov esi, 256
    mov rdx, r15
    call fgets@PLT
    mov [rsp + 392], rax
    mov rdi, r15
    call fclose@PLT
    cmp qword ptr [rsp + 392], 0
    je 1b
    lea rdi, [rsp + 128]
    lea rsi, [rip + Lrt_nl]
    call strcspn@PLT
    mov byte ptr [rsp + rax + 128], 0
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rsp + 128]
    mov rcx, rbx
    call _bit_procs_add
    jmp 1b
7:  call __errno_location@PLT
    cmp dword ptr [rax], 0
    je 6f
    mov rdi, r12
    call closedir@PLT
    mov rdi, r13
    call _bit_procs_finish
    mov rdi, rax
    call free@PLT
    jmp 8f
6:  mov rdi, r12
    call closedir@PLT
    mov rdi, r13
    call _bit_procs_finish
    add rsp, 408
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_eprocs]
    mov rsi, rbx
    call _bit_die

_bit_mas_argv:                      # rdi = mas строк → rax = char** (NULL в конце)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov rax, [rbx + 8]
    lea rdi, [rax*8 + 8]
    call _bit_alloc
    mov r12, rax
    mov rcx, [rbx + 8]
    mov rdx, [rbx]
    xor r8d, r8d
1:  cmp r8, rcx
    jge 2f
    mov r9, [rdx + r8*8]
    mov [r12 + r8*8], r9
    inc r8
    jmp 1b
2:  mov qword ptr [r12 + rcx*8], 0
    mov rax, r12
    pop r12
    pop rbx
    pop rbp
    ret

_bit_buf_read:                      # edi = fd, rsi = буфер (ptr, len, cap) → rax = прочитано
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov ebx, edi
    mov r12, rsi
    mov rax, [r12 + 8]
    lea rax, [rax + 1]
    cmp rax, [r12 + 16]
    jb 1f
    mov rsi, [r12 + 16]
    shl rsi, 1
    mov [r12 + 16], rsi
    mov rdi, [r12]
    call realloc@PLT
    test rax, rax
    jz _bit_oom
    mov [r12], rax
1:  mov edi, ebx
    mov rsi, [r12]
    add rsi, [r12 + 8]
    mov rdx, [r12 + 16]
    sub rdx, [r12 + 8]
    dec rdx
    call read@PLT
    test rax, rax
    jle 2f
    add [r12 + 8], rax
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_buf_finish:                    # rdi = буфер → строка (без последнего \n)
    mov rax, [rdi + 8]
    mov rdx, [rdi]
    test rax, rax
    jz 1f
    cmp byte ptr [rdx + rax - 1], 10
    jne 1f
    dec rax
1:  mov byte ptr [rdx + rax], 0
    mov rax, rdx
    ret

_bit_exec:                          # rdi = mas строк, rsi = stdin (или 0), rdx = строка → stdout
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 152
    xor ebx, ebx
    mov r12, rsi
    mov r13, rdx
    mov qword ptr [rsp], -1
    mov qword ptr [rsp + 8], -1
    mov qword ptr [rsp + 16], -1
    cmp qword ptr [rdi + 8], 0
    je 9f
    call _bit_mas_argv
    mov rbx, rax
    xor edi, edi
    call fflush@PLT
    lea rdi, [rsp]
    call pipe@PLT
    test eax, eax
    js 9f
    lea rdi, [rsp + 8]
    call pipe@PLT
    test eax, eax
    js 9f
    test r12, r12
    jz 1f
    lea rdi, [rsp + 16]
    call pipe@PLT
    test eax, eax
    js 9f
    mov edi, dword ptr [rsp + 20]
    # F_GETFL
    mov esi, 3
    xor eax, eax
    call fcntl@PLT
    test eax, eax
    js 9f
    mov edx, eax
    # O_NONBLOCK
    or edx, 2048
    mov edi, dword ptr [rsp + 20]
    # F_SETFL
    mov esi, 4
    xor eax, eax
    call fcntl@PLT
    test eax, eax
    js 9f
1:  call fork@PLT
    test eax, eax
    js 9f
    jnz 3f
    mov edi, dword ptr [rsp + 4]
    mov esi, 1
    call dup2@PLT
    mov edi, dword ptr [rsp + 12]
    mov esi, 2
    call dup2@PLT
    test r12, r12
    jz 2f
    mov edi, dword ptr [rsp + 16]
    xor esi, esi
    call dup2@PLT
    mov edi, dword ptr [rsp + 16]
    call close@PLT
    mov edi, dword ptr [rsp + 20]
    call close@PLT
2:  mov edi, dword ptr [rsp]
    call close@PLT
    mov edi, dword ptr [rsp + 4]
    call close@PLT
    mov edi, dword ptr [rsp + 8]
    call close@PLT
    mov edi, dword ptr [rsp + 12]
    call close@PLT
    mov rdi, [rbx]
    mov rsi, rbx
    call execvp@PLT
    mov edi, 127
    call exit@PLT
3:  mov dword ptr [rsp + 24], eax
    mov rdi, rbx
    call free@PLT
    mov edi, dword ptr [rsp + 4]
    call close@PLT
    mov edi, dword ptr [rsp + 12]
    call close@PLT
    mov dword ptr [rsp + 144], -1
    mov qword ptr [rsp + 104], 2
    test r12, r12
    jz 5f
    mov edi, dword ptr [rsp + 16]
    call close@PLT
    mov rdi, r12
    call strlen@PLT
    mov r14, rax
    mov r15, r12
    test r14, r14
    jz 6f
    mov edi, 13
    # SIG_IGN
    mov esi, 1
    call signal@PLT
    mov [rsp + 112], rax
    mov eax, dword ptr [rsp + 20]
    mov dword ptr [rsp + 144], eax
    # POLLOUT
    mov dword ptr [rsp + 148], 4
    mov qword ptr [rsp + 104], 3
    jmp 5f
6:  mov edi, dword ptr [rsp + 20]
    call close@PLT
5:  mov edi, 4096
    call _bit_alloc
    mov [rsp + 48], rax
    mov qword ptr [rsp + 56], 0
    mov qword ptr [rsp + 64], 4096
    mov edi, 4096
    call _bit_alloc
    mov [rsp + 72], rax
    mov qword ptr [rsp + 80], 0
    mov qword ptr [rsp + 88], 4096
    mov eax, dword ptr [rsp]
    mov dword ptr [rsp + 128], eax
    mov dword ptr [rsp + 132], 1
    mov eax, dword ptr [rsp + 8]
    mov dword ptr [rsp + 136], eax
    mov dword ptr [rsp + 140], 1
7:  cmp qword ptr [rsp + 104], 0
    je 8f
    lea rdi, [rsp + 128]
    mov esi, 3
    mov edx, -1
    call poll@PLT
    test eax, eax
    js 7b
    mov eax, dword ptr [rsp + 128]
    test eax, eax
    js 71f
    movzx ecx, word ptr [rsp + 134]
    test ecx, ecx
    jz 71f
    mov edi, eax
    lea rsi, [rsp + 48]
    call _bit_buf_read
    test rax, rax
    jg 71f
    mov edi, dword ptr [rsp + 128]
    call close@PLT
    mov dword ptr [rsp + 128], -1
    dec qword ptr [rsp + 104]
71: mov eax, dword ptr [rsp + 136]
    test eax, eax
    js 72f
    movzx ecx, word ptr [rsp + 142]
    test ecx, ecx
    jz 72f
    mov edi, eax
    lea rsi, [rsp + 72]
    call _bit_buf_read
    test rax, rax
    jg 72f
    mov edi, dword ptr [rsp + 136]
    call close@PLT
    mov dword ptr [rsp + 136], -1
    dec qword ptr [rsp + 104]
    jmp 72f
72: mov edi, dword ptr [rsp + 144]
    test edi, edi
    js 7b
    cmp word ptr [rsp + 150], 0
    je 7b
    mov rsi, r15
    mov edx, 65536
    cmp r14, rdx
    cmovb rdx, r14
    call write@PLT
    test rax, rax
    jg 73f
    call __errno_location@PLT
    mov eax, dword ptr [rax]
    # EINTR
    cmp eax, 4
    je 7b
    # EAGAIN
    cmp eax, 11
    je 7b
    jmp 74f
73: add r15, rax
    sub r14, rax
    jnz 7b
74: mov edi, dword ptr [rsp + 144]
    call close@PLT
    mov dword ptr [rsp + 144], -1
    mov edi, 13
    mov rsi, [rsp + 112]
    call signal@PLT
    dec qword ptr [rsp + 104]
    jmp 7b
8:  mov edi, dword ptr [rsp + 24]
    lea rsi, [rsp + 96]
    xor edx, edx
    call waitpid@PLT
    test eax, eax
    js 81f
    mov edi, dword ptr [rsp + 96]
    call _bit_wstatus
    jmp 82f
81: call __errno_location@PLT
    # EINTR
    cmp dword ptr [rax], 4
    je 8b
    mov qword ptr [rip + Lrt_status], 127
82: mov rdi, [rip + Lrt_stderr]
    call free@PLT
    lea rdi, [rsp + 72]
    call _bit_buf_finish
    mov [rip + Lrt_stderr], rax
    lea rdi, [rsp + 48]
    call _bit_buf_finish
    add rsp, 152
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  mov rdi, rbx
    call free@PLT
    xor r14d, r14d
91: mov edi, dword ptr [rsp + r14]
    test edi, edi
    js 92f
    call close@PLT
92: add r14, 4
    cmp r14, 24
    jne 91b
    lea rdi, [rip + Lrt_erun]
    mov rsi, r13
    call _bit_die
# BEGIN GENERATED COMPILER CAPTURE
_bit_compiler_capture_direct:                          # rdi = mas строк, rsi = stdin (или 0), rdx = строка → stdout
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 152
    xor ebx, ebx
    mov r12, rsi
    mov r13, rdx
    mov qword ptr [rsp], -1
    mov qword ptr [rsp + 8], -1
    mov qword ptr [rsp + 16], -1
    cmp qword ptr [rdi + 8], 0
    je 9f
    call _bit_mas_argv
    mov rbx, rax
    xor edi, edi
    call fflush@PLT
    lea rdi, [rsp]
    call pipe@PLT
    test eax, eax
    js 9f
    lea rdi, [rsp + 8]
    call pipe@PLT
    test eax, eax
    js 9f
    test r12, r12
    jz 1f
    lea rdi, [rsp + 16]
    call pipe@PLT
    test eax, eax
    js 9f
    mov edi, dword ptr [rsp + 20]
    # F_GETFL
    mov esi, 3
    xor eax, eax
    call fcntl@PLT
    test eax, eax
    js 9f
    mov edx, eax
    # O_NONBLOCK
    or edx, 2048
    mov edi, dword ptr [rsp + 20]
    # F_SETFL
    mov esi, 4
    xor eax, eax
    call fcntl@PLT
    test eax, eax
    js 9f
1:  call fork@PLT
    test eax, eax
    js 9f
    jnz 3f
    mov edi, dword ptr [rsp + 4]
    mov esi, 1
    call dup2@PLT
    mov edi, dword ptr [rsp + 12]
    mov esi, 2
    call dup2@PLT
    test r12, r12
    jz 2f
    mov edi, dword ptr [rsp + 16]
    xor esi, esi
    call dup2@PLT
    mov edi, dword ptr [rsp + 16]
    call close@PLT
    mov edi, dword ptr [rsp + 20]
    call close@PLT
2:  mov edi, dword ptr [rsp]
    call close@PLT
    mov edi, dword ptr [rsp + 4]
    call close@PLT
    mov edi, dword ptr [rsp + 8]
    call close@PLT
    mov edi, dword ptr [rsp + 12]
    call close@PLT
    mov rdi, [rbx]
    mov rsi, rbx
    call execv@PLT
    mov edi, 127
    call exit@PLT
3:  mov dword ptr [rsp + 24], eax
    mov rdi, rbx
    call free@PLT
    mov edi, dword ptr [rsp + 4]
    call close@PLT
    mov edi, dword ptr [rsp + 12]
    call close@PLT
    mov dword ptr [rsp + 144], -1
    mov qword ptr [rsp + 104], 2
    test r12, r12
    jz 5f
    mov edi, dword ptr [rsp + 16]
    call close@PLT
    mov rdi, r12
    call strlen@PLT
    mov r14, rax
    mov r15, r12
    test r14, r14
    jz 6f
    mov edi, 13
    # SIG_IGN
    mov esi, 1
    call signal@PLT
    mov [rsp + 112], rax
    mov eax, dword ptr [rsp + 20]
    mov dword ptr [rsp + 144], eax
    # POLLOUT
    mov dword ptr [rsp + 148], 4
    mov qword ptr [rsp + 104], 3
    jmp 5f
6:  mov edi, dword ptr [rsp + 20]
    call close@PLT
5:  mov edi, 4096
    call _bit_alloc
    mov [rsp + 48], rax
    mov qword ptr [rsp + 56], 0
    mov qword ptr [rsp + 64], 4096
    mov edi, 4096
    call _bit_alloc
    mov [rsp + 72], rax
    mov qword ptr [rsp + 80], 0
    mov qword ptr [rsp + 88], 4096
    mov eax, dword ptr [rsp]
    mov dword ptr [rsp + 128], eax
    mov dword ptr [rsp + 132], 1
    mov eax, dword ptr [rsp + 8]
    mov dword ptr [rsp + 136], eax
    mov dword ptr [rsp + 140], 1
7:  cmp qword ptr [rsp + 104], 0
    je 8f
    lea rdi, [rsp + 128]
    mov esi, 3
    mov edx, -1
    call poll@PLT
    test eax, eax
    js 7b
    mov eax, dword ptr [rsp + 128]
    test eax, eax
    js 71f
    movzx ecx, word ptr [rsp + 134]
    test ecx, ecx
    jz 71f
    mov edi, eax
    lea rsi, [rsp + 48]
    call _bit_buf_read
    test rax, rax
    jg 71f
    mov edi, dword ptr [rsp + 128]
    call close@PLT
    mov dword ptr [rsp + 128], -1
    dec qword ptr [rsp + 104]
71: mov eax, dword ptr [rsp + 136]
    test eax, eax
    js 72f
    movzx ecx, word ptr [rsp + 142]
    test ecx, ecx
    jz 72f
    mov edi, eax
    lea rsi, [rsp + 72]
    call _bit_buf_read
    test rax, rax
    jg 72f
    mov edi, dword ptr [rsp + 136]
    call close@PLT
    mov dword ptr [rsp + 136], -1
    dec qword ptr [rsp + 104]
    jmp 72f
72: mov edi, dword ptr [rsp + 144]
    test edi, edi
    js 7b
    cmp word ptr [rsp + 150], 0
    je 7b
    mov rsi, r15
    mov edx, 65536
    cmp r14, rdx
    cmovb rdx, r14
    call write@PLT
    test rax, rax
    jg 73f
    call __errno_location@PLT
    mov eax, dword ptr [rax]
    # EINTR
    cmp eax, 4
    je 7b
    # EAGAIN
    cmp eax, 11
    je 7b
    jmp 74f
73: add r15, rax
    sub r14, rax
    jnz 7b
74: mov edi, dword ptr [rsp + 144]
    call close@PLT
    mov dword ptr [rsp + 144], -1
    mov edi, 13
    mov rsi, [rsp + 112]
    call signal@PLT
    dec qword ptr [rsp + 104]
    jmp 7b
8:  mov edi, dword ptr [rsp + 24]
    lea rsi, [rsp + 96]
    xor edx, edx
    call waitpid@PLT
    test eax, eax
    js 81f
    mov edi, dword ptr [rsp + 96]
    call _bit_wstatus
    jmp 82f
81: call __errno_location@PLT
    # EINTR
    cmp dword ptr [rax], 4
    je 8b
    mov qword ptr [rip + Lrt_status], 127
82: mov rdi, [rip + Lrt_stderr]
    call free@PLT
    lea rdi, [rsp + 72]
    call _bit_buf_finish
    mov [rip + Lrt_stderr], rax
    lea rdi, [rsp + 48]
    call _bit_buf_finish
    add rsp, 152
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  mov rdi, rbx
    call free@PLT
    xor r14d, r14d
91: mov edi, dword ptr [rsp + r14]
    test edi, edi
    js 92f
    call close@PLT
92: add r14, 4
    cmp r14, 24
    jne 91b
    lea rdi, [rip + Lrt_erun]
    mov rsi, r13
    call _bit_die
# END GENERATED COMPILER CAPTURE

_bit_term_stderr:                   # → копия stderr последнего mas >> run ("" если не было)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, [rip + Lrt_stderr]
    test rbx, rbx
    jnz 1f
    mov edi, 1
    call _bit_alloc
    mov byte ptr [rax], 0
    jmp 2f
1:  mov rdi, rbx
    call strlen@PLT
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
2:  pop r12
    pop rbx
    pop rbp
    ret


# ───── чужие процессы (Linux): /proc/<pid>/mem ─────
_bit_proc_path:                     # rdi = pid, rsi = формат → строка "/proc/<pid>/..."
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov edi, 64
    call _bit_alloc
    push rax
    push rax
    mov rdi, rax
    mov esi, 64
    mov rdx, r12
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    pop rax
    pop rax
    pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_fail:                     # rdi = текст, rsi = путь, rdx = строка программы: текст + путь + причина
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call __errno_location@PLT
    mov edi, dword ptr [rax]
    call strerror@PLT
    mov r14, rax
    mov rdi, rbx
    mov rsi, r12
    call _bit_cat
    mov rdi, rax
    lea rsi, [rip + Lrt_colon]
    call _bit_cat
    mov rdi, rax
    mov rsi, r14
    call _bit_cat
    mov rdi, rax
    mov rsi, r13
    call _bit_die

_bit_proc_start:                    # rdi = команда, rsi = строка → pid запущенного процесса (наш ребёнок)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 48
    mov rbx, rdi
    mov r12, rsi
    xor edi, edi
    call fflush@PLT
    lea rax, [rip + Lrt_sh]
    mov [rsp + 8], rax
    lea rax, [rip + Lrt_dashc]
    mov [rsp + 16], rax
    mov [rsp + 24], rbx
    mov qword ptr [rsp + 32], 0
    mov rdi, rsp
    lea rsi, [rip + Lrt_binsh]
    xor edx, edx
    xor ecx, ecx
    lea r8, [rsp + 8]
    mov rax, [rip + environ@GOTPCREL]
    mov r9, [rax]
    call posix_spawn@PLT
    test eax, eax
    jnz 9f
    movsxd rax, dword ptr [rsp]
    add rsp, 48
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_espawn]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_proc_find:                     # rdi = имя, rsi = строка → pid первого процесса с таким именем или -1
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rip + Lrt_procdir]
    call opendir@PLT
    test rax, rax
    jz 8f
    mov r13, rax
1:  mov rdi, r13
    call readdir@PLT
    test rax, rax
    jz 7f
    lea r14, [rax + 19]
    movzx eax, byte ptr [r14]
    sub eax, 48
    cmp eax, 9
    ja 1b
    mov rdi, r14
    xor esi, esi
    mov edx, 10
    call strtoll@PLT
    mov r15, rax
    mov rdi, r15
    lea rsi, [rip + Lrt_fcomm]
    call _bit_proc_path
    mov rdi, rax
    lea rsi, [rip + Lrt_rb]
    call fopen@PLT
    test rax, rax
    jz 1b
    mov r14, rax
    mov edi, 64
    call _bit_alloc
    mov [rsp], rax
    mov rdi, rax
    mov esi, 64
    mov rdx, r14
    call fgets@PLT
    mov rdi, r14
    call fclose@PLT
    mov rdi, [rsp]
    lea rsi, [rip + Lrt_nl]
    call strcspn@PLT
    mov rdi, [rsp]
    mov byte ptr [rdi + rax], 0
    mov rsi, rbx
    call strcmp@PLT
    test eax, eax
    jnz 1b
    mov rdi, r13
    call closedir@PLT
    mov rax, r15
    jmp 9f
7:  mov rdi, r13
    call closedir@PLT
8:  mov rax, -1
9:  add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_alive:                    # rdi = pid → 1 если процесс есть
    push rbp
    mov rbp, rsp
    test rdi, rdi
    jle 2f
    xor esi, esi
    call kill@PLT
    test eax, eax
    jz 1f
    call __errno_location@PLT
    cmp dword ptr [rax], 1
    je 1f
2:  xor eax, eax
    pop rbp
    ret
1:  mov eax, 1
    pop rbp
    ret

_bit_proc_name:                     # rdi = pid → имя процесса или ""
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    lea rsi, [rip + Lrt_fcomm]
    call _bit_proc_path
    mov rbx, rax
    mov rdi, rax
    call _bit_file_exists
    test rax, rax
    jz 1f
    mov rdi, rbx
    xor esi, esi
    call _bit_file_read
    mov rbx, rax
    mov rdi, rax
    lea rsi, [rip + Lrt_nl]
    call strcspn@PLT
    mov byte ptr [rbx + rax], 0
    mov rax, rbx
    jmp 2f
1:  lea rax, [rip + Lrt_empty]
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_maps:                     # rdi = pid, rsi = строка → mas строк /proc/<pid>/maps
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov r12, rsi
    lea rsi, [rip + Lrt_fmaps]
    call _bit_proc_path
    mov rdi, rax
    mov rsi, r12
    call _bit_file_lines
    pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_read:                     # rdi = pid, rsi = адрес, rdx = сколько байт, rcx = строка → bytes
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    lea rsi, [rip + Lrt_fmem]
    call _bit_proc_path
    mov rbx, rax
    mov rdi, r13
    call _bit_bytes_new
    mov r15, rax
    mov rdi, rbx
    xor esi, esi
    xor eax, eax
    call open@PLT
    test eax, eax
    js 9f
    mov [rsp], rax
    mov edi, eax
    mov rsi, [r15]
    mov rdx, r13
    mov rcx, r12
    call pread@PLT
    cmp rax, r13
    jne 8f
    mov edi, dword ptr [rsp]
    call close@PLT
    mov rax, r15
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov edi, dword ptr [rsp]
    call close@PLT
9:  lea rdi, [rip + Lrt_epread]
    mov rsi, rbx
    mov rdx, r14
    call _bit_proc_fail

_bit_proc_write:                    # rdi = pid, rsi = адрес, rdx = bytes, rcx = строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    lea rsi, [rip + Lrt_fmem]
    call _bit_proc_path
    mov rbx, rax
    mov rdi, rbx
    mov esi, 2
    xor eax, eax
    call open@PLT
    test eax, eax
    js 9f
    mov r15, rax
    mov edi, eax
    mov rsi, [r13]
    mov rdx, [r13 + 8]
    mov rcx, r12
    call pwrite@PLT
    cmp rax, [r13 + 8]
    jne 8f
    mov edi, r15d
    call close@PLT
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov edi, r15d
    call close@PLT
9:  lea rdi, [rip + Lrt_epwrite]
    mov rsi, rbx
    mov rdx, r14
    call _bit_proc_fail

_bit_proc_kill:                     # rdi = pid, rsi = строка: просит процесс завершиться (SIGTERM)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    # pid <= 0 у kill значит «группа» или «все процессы» — не трогаем
    test rdi, rdi
    jle 8f
    mov esi, 15
    call kill@PLT
    test eax, eax
    jnz 9f
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov rdi, rbx
    call _bit_num_str
    lea rdi, [rip + Lrt_mekill]
    mov rsi, rax
    mov rdx, r12
    call _bit_errpath
9:  mov rdi, rbx
    lea rsi, [rip + Lrt_fpid]
    call _bit_proc_path
    lea rdi, [rip + Lrt_ekill]
    mov rsi, rax
    mov rdx, r12
    call _bit_proc_fail

_bit_proc_wait:                     # rdi = pid → код выхода
    push rbp
    mov rbp, rsp
    sub rsp, 16
    # pid <= 0 у waitpid значит «любой ребёнок» — это не наш процесс
    test rdi, rdi
    jle 1f
    mov rsi, rsp
    xor edx, edx
    call waitpid@PLT
    test eax, eax
    js 1f
    mov edi, dword ptr [rsp]
    call _bit_wstatus
    jmp 2f
1:  mov rax, -1
2:  mov rsp, rbp
    pop rbp
    ret

_bit_proc_read_num:                 # rdi = pid, rsi = адрес, rdx = строка -> число (8 байт)
    push rbp
    mov rbp, rsp
    mov rcx, rdx
    mov edx, 8
    call _bit_proc_read
    mov rax, [rax]
    mov rax, [rax]
    pop rbp
    ret

_bit_proc_write_num:                # rdi = pid, rsi = адрес, rdx = число, rcx = строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov edi, 8
    call _bit_bytes_new
    mov rcx, [rax]
    mov [rcx], r13
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    mov rcx, r14
    call _bit_proc_write
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_try:                      # rdi=pid, rsi=адрес, rdx=сколько -> bytes или 0 (без ошибки)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rsi
    mov r13, rdx
    lea rsi, [rip + Lrt_fmem]
    call _bit_proc_path
    mov rbx, rax
    mov rdi, r13
    call _bit_bytes_new
    mov r14, rax
    mov rdi, rbx
    xor esi, esi
    xor eax, eax
    call open@PLT
    test eax, eax
    js 8f
    mov ebx, eax
    mov edi, ebx
    mov rsi, [r14]
    mov rdx, r13
    mov rcx, r12
    call pread@PLT
    cmp rax, r13
    jne 7f
    mov edi, ebx
    call close@PLT
    mov rax, r14
    jmp 9f
7:  mov edi, ebx
    call close@PLT
8:  xor eax, eax
9:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_scan:                     # rdi=pid, rsi=число, rdx=строка -> mas:num адресов
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rbx
    mov rsi, r13
    call _bit_proc_maps
    mov r15, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    mov qword ptr [rbp - 48], 0
.Ls_loop:
    mov rax, [rbp - 48]
    cmp rax, [r15 + 8]
    jge .Ls_done
    mov rcx, [r15]
    mov rdi, [rcx + rax*8]
    call _bit_hexval_ptr
    mov [rbp - 56], rax
    cmp byte ptr [rdx], 45
    jne .Ls_next
    lea rdi, [rdx + 1]
    call _bit_hexval_ptr
    mov [rbp - 64], rax
    mov rdi, rdx
.Ls_sp:
    movzx eax, byte ptr [rdi]
    test eax, eax
    je .Ls_next
    cmp eax, 32
    je .Ls_perm
    inc rdi
    jmp .Ls_sp
.Ls_perm:
    inc rdi
    cmp byte ptr [rdi], 114
    jne .Ls_next
    mov rax, [rbp - 64]
    sub rax, [rbp - 56]
    test rax, rax
    jle .Ls_next
    mov rcx, 0x10000000
    cmp rax, rcx
    ja .Ls_next
    mov [rbp - 72], rax
    mov rdi, rbx
    mov rsi, [rbp - 56]
    mov rdx, [rbp - 72]
    call _bit_proc_try
    test rax, rax
    jz .Ls_next
    mov [rbp - 104], rax
    mov rcx, [rax]
    mov [rbp - 80], rcx
    mov qword ptr [rbp - 88], 0
    mov rax, [rbp - 72]
    sub rax, 8
    mov [rbp - 96], rax
.Ls_scan:
    mov r10, [rbp - 88]
    cmp r10, [rbp - 96]
    jg .Ls_region
    mov r8, [rbp - 80]
    mov rax, [r8 + r10]
    cmp rax, r12
    jne .Ls_sn
    mov rsi, [rbp - 56]
    add rsi, r10
    mov rdi, r14
    mov rdx, r13
    call _bit_mas_add
.Ls_sn:
    mov r10, [rbp - 88]
    inc r10
    mov [rbp - 88], r10
    jmp .Ls_scan
.Ls_region:
    mov rdi, [rbp - 80]
    call free@PLT
    mov rdi, [rbp - 104]
    call free@PLT
.Ls_next:
    mov rax, [rbp - 48]
    inc rax
    mov [rbp - 48], rax
    jmp .Ls_loop
.Ls_done:
    mov rax, r14
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

.data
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
Lrt_recover: .quad 0
Lrt_owned: .quad 0
Lrt_errmsg: .quad 0
Lrt_errline: .quad 0
.p2align 2
Lrt_signalled: .long 0
Lrt_ready: .byte 0
.p2align 3
Lrt_tkey: .quad 0
Lrt_thread_list: .quad 0
Lrt_thread_next: .quad 1
Lrt_slock: .zero 80
.p2align 3
Lrt_stderr: .quad 0
.p2align 4
.section .rodata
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
.text

# Generated by tools/make_linux_http.py; do not edit.
	.text
	.globl	_bit_fetch                      # -- Begin function _bit_fetch
	.p2align	4
	.type	_bit_fetch,@function
_bit_fetch:                             # @_bit_fetch
# %bb.0:
	push	rbp
	mov	rbp, rsp
	mov	rcx, rsi
	xor	esi, esi
	xor	edx, edx
	xor	r8d, r8d
	xor	r9d, r9d
	pop	rbp
	jmp	http_request                    # TAILCALL
.Lbit_http_func_end0:
	.size	_bit_fetch, .Lbit_http_func_end0-_bit_fetch
                                        # -- End function
	.p2align	4                               # -- Begin function http_request
	.type	http_request,@function
http_request:                           # @http_request
# %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	sub	rsp, 120
	mov	qword ptr [rbp - 152], r9       # 8-byte Spill
	mov	r15, rcx
	mov	r13, rdx
	mov	r12, rsi
	mov	r14, rdi
	xorps	xmm0, xmm0
	movaps	xmmword ptr [rbp - 112], xmm0
	movaps	xmmword ptr [rbp - 96], xmm0
	movaps	xmmword ptr [rbp - 128], xmm0
	movaps	xmmword ptr [rbp - 144], xmm0
	mov	qword ptr [rbp - 72], r8        # 8-byte Spill
	mov	qword ptr [rbp - 112], r8
	lea	rsi, [rip + .Lbit_http_.str.3]
	mov	ebx, 8
	mov	edx, 8
	call	strncasecmp@PLT
	test	eax, eax
	mov	qword ptr [rbp - 64], r15       # 8-byte Spill
	je	.Lbit_http_BB1_2
# %bb.1:
	lea	rsi, [rip + .Lbit_http_.str.7]
	mov	ebx, 7
	mov	edx, 7
	mov	rdi, r14
	call	strncasecmp@PLT
	test	eax, eax
	jne	.Lbit_http_BB1_73
.Lbit_http_BB1_2:
	movzx	edx, byte ptr [r14 + rbx]
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	cmp	rdx, 63
	ja	.Lbit_http_BB1_4
# %bb.3:
	movabs	rax, -9223231265006682111
	bt	rax, rdx
	jb	.Lbit_http_BB1_25
.Lbit_http_BB1_4:
	cmp	dl, 33
	jae	.Lbit_http_BB1_11
.Lbit_http_BB1_5:
	test	dl, dl
	jne	.Lbit_http_BB1_25
# %bb.6:
	mov	qword ptr [rbp - 80], r12       # 8-byte Spill
	lea	rdi, [rip + http_once]
	lea	rsi, [rip + http_initialize]
	call	pthread_once@PLT
	cmp	byte ptr [rip + http_available], 0
	je	.Lbit_http_BB1_72
# %bb.7:
	call	qword ptr [rip + easy_init_fn]
	test	rax, rax
	je	.Lbit_http_BB1_25
# %bb.8:
	mov	r12, rax
	test	r13, r13
	je	.Lbit_http_BB1_27
# %bb.9:
	mov	rdi, r13
	mov	esi, 47
	call	strrchr@PLT
	mov	rbx, rax
	sub	rbx, r13
	add	rbx, 1
	test	rax, rax
	cmove	rbx, rax
	mov	al, 1
	mov	dword ptr [rbp - 52], eax       # 4-byte Spill
	mov	dword ptr [rbp - 56], -1        # 4-byte Folded Spill
	cmp	rbx, -18
	jbe	.Lbit_http_BB1_40
# %bb.10:
	xor	r15d, r15d
	xor	ebx, ebx
	jmp	.Lbit_http_BB1_29
.Lbit_http_BB1_11:
	add	rbx, r14
	mov	ecx, 1
	movabs	rax, -9223231265006682112
	jmp	.Lbit_http_BB1_14
	.p2align	4
.Lbit_http_BB1_12:                               #   in Loop: Header=BB1_14 Depth=1
	add	rbx, 2
.Lbit_http_BB1_13:                               #   in Loop: Header=BB1_14 Depth=1
	movzx	edx, byte ptr [rbx + 1]
	add	rbx, 1
	cmp	dl, 32
	jbe	.Lbit_http_BB1_5
.Lbit_http_BB1_14:                               # =>This Inner Loop Header: Depth=1
	cmp	dl, 92
	je	.Lbit_http_BB1_25
# %bb.15:                               #   in Loop: Header=BB1_14 Depth=1
	movzx	esi, dl
	cmp	esi, 127
	je	.Lbit_http_BB1_25
# %bb.16:                               #   in Loop: Header=BB1_14 Depth=1
	test	ecx, ecx
	setne	dil
	cmp	dl, 64
	sete	r8b
	test	r8b, dil
	jne	.Lbit_http_BB1_25
# %bb.17:                               #   in Loop: Header=BB1_14 Depth=1
	cmp	dl, 63
	ja	.Lbit_http_BB1_20
# %bb.18:                               #   in Loop: Header=BB1_14 Depth=1
	bt	rax, rsi
	jae	.Lbit_http_BB1_20
# %bb.19:                               #   in Loop: Header=BB1_14 Depth=1
	xor	ecx, ecx
.Lbit_http_BB1_20:                               #   in Loop: Header=BB1_14 Depth=1
	cmp	dl, 37
	jne	.Lbit_http_BB1_13
# %bb.21:                               #   in Loop: Header=BB1_14 Depth=1
	movzx	esi, byte ptr [rbx + 1]
	test	sil, sil
	je	.Lbit_http_BB1_25
# %bb.22:                               #   in Loop: Header=BB1_14 Depth=1
	movzx	edx, byte ptr [rbx + 2]
	test	dl, dl
	je	.Lbit_http_BB1_25
# %bb.23:                               #   in Loop: Header=BB1_14 Depth=1
	or	sil, 32
	lea	edi, [rsi - 48]
	cmp	dil, 10
	setae	dil
	add	sil, -97
	cmp	sil, 6
	setae	sil
	test	dil, sil
	jne	.Lbit_http_BB1_25
# %bb.24:                               #   in Loop: Header=BB1_14 Depth=1
	or	dl, 32
	lea	esi, [rdx - 48]
	cmp	sil, 10
	setae	sil
	add	dl, -97
	cmp	dl, 6
	setae	dl
	test	sil, dl
	je	.Lbit_http_BB1_12
.Lbit_http_BB1_25:
	mov	rdi, qword ptr [rbp - 144]
	call	free@PLT
	cmp	qword ptr [rbp - 72], 0         # 8-byte Folded Reload
	jne	.Lbit_http_BB1_67
.Lbit_http_BB1_26:
	lea	rdi, [rip + .Lbit_http_.str.6]
	mov	rsi, qword ptr [rbp - 64]       # 8-byte Reload
	call	_bit_die@PLT
.Lbit_http_BB1_27:
	xor	r15d, r15d
	xor	ebx, ebx
.Lbit_http_BB1_28:
	mov	rdi, r12
	mov	esi, 10002
	mov	rdx, r14
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	mov	cl, 1
	mov	dword ptr [rbp - 52], ecx       # 4-byte Spill
	mov	dword ptr [rbp - 56], -1        # 4-byte Folded Spill
	test	eax, eax
	je	.Lbit_http_BB1_43
.Lbit_http_BB1_29:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	jmp	.Lbit_http_BB1_30
.Lbit_http_BB1_40:
	lea	rdi, [rbx + 17]
	call	malloc@PLT
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	test	rax, rax
	je	.Lbit_http_BB1_65
# %bb.41:
	mov	r15, rax
	mov	rdi, rax
	mov	rsi, r13
	mov	rdx, rbx
	call	memcpy@PLT
	movaps	xmm0, xmmword ptr [rip + .Lbit_http___const.http_request.suffix]
	movups	xmmword ptr [r15 + rbx], xmm0
	mov	byte ptr [r15 + rbx + 16], 0
	mov	rdi, r15
	call	mkstemp@PLT
	test	eax, eax
	mov	dword ptr [rbp - 56], eax       # 4-byte Spill
	js	.Lbit_http_BB1_66
# %bb.42:
	lea	rsi, [rip + .Lbit_http_.str.1]
	mov	edi, eax
	call	fdopen@PLT
	mov	qword ptr [rbp - 104], rax
	mov	ebx, 1
	test	rax, rax
	jne	.Lbit_http_BB1_28
	jmp	.Lbit_http_BB1_30
.Lbit_http_BB1_43:
	lea	rdx, [rip + .Lbit_http_.str.2]
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	rdi, r12
	mov	esi, 10018
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.44:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	edx, 1
	mov	rdi, r12
	mov	esi, 52
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.45:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	edx, 20
	mov	rdi, r12
	mov	esi, 68
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.46:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	edx, 3
	mov	rdi, r12
	mov	esi, 181
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.47:
	mov	rcx, qword ptr [rip + easy_setopt_fn]
	cmp	qword ptr [rbp - 72], 0         # 8-byte Folded Reload
	mov	edx, 3
	je	.Lbit_http_BB1_49
# %bb.48:
	lea	rsi, [rip + .Lbit_http_.str.3]
	mov	edx, 8
	mov	rdi, r14
	mov	r14, rcx
	call	strncasecmp@PLT
	mov	rcx, r14
	cmp	eax, 1
	mov	edx, 3
	sbb	rdx, 0
.Lbit_http_BB1_49:
	mov	rdi, r12
	mov	esi, 182
	xor	eax, eax
	call	rcx
	test	eax, eax
	jne	.Lbit_http_BB1_29
# %bb.50:
	mov	edx, 1
	mov	rdi, r12
	mov	esi, 99
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_29
# %bb.51:
	cmp	qword ptr [rbp - 72], 0         # 8-byte Folded Reload
	je	.Lbit_http_BB1_55
# %bb.52:
	mov	r14, qword ptr [rbp - 152]      # 8-byte Reload
	cmp	r14, 10000
	mov	edx, 10000
	cmovl	rdx, r14
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	rdi, r12
	mov	esi, 156
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.53:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	rdi, r12
	mov	esi, 155
	mov	rdx, r14
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.54:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	rdi, r12
	mov	esi, 30117
	mov	rdx, qword ptr [rbp - 72]       # 8-byte Reload
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
.Lbit_http_BB1_55:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	edx, 1
	mov	rdi, r12
	mov	esi, 64
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.56:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	edx, 2
	mov	rdi, r12
	mov	esi, 81
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.57:
	lea	rdx, [rip + http_body]
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	rdi, r12
	mov	esi, 20011
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.58:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	lea	rdx, [rbp - 144]
	mov	rdi, r12
	mov	esi, 10001
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.59:
	lea	rdx, [rip + http_header]
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	mov	rdi, r12
	mov	esi, 20079
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.60:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	lea	rdx, [rbp - 144]
	mov	rdi, r12
	mov	esi, 10029
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.61:
	cmp	qword ptr [rbp - 80], 0         # 8-byte Folded Reload
	je	.Lbit_http_BB1_63
# %bb.62:
	mov	rdi, r12
	mov	esi, 10015
	mov	rdx, qword ptr [rbp - 80]       # 8-byte Reload
	xor	eax, eax
	call	qword ptr [rip + easy_setopt_fn]
	test	eax, eax
	jne	.Lbit_http_BB1_29
.Lbit_http_BB1_63:
	mov	rdi, r12
	call	qword ptr [rip + easy_perform_fn]
	test	eax, eax
	je	.Lbit_http_BB1_74
# %bb.64:
                                        # kill: def $eax killed $eax def $rax
	mov	qword ptr [rbp - 48], rax       # 8-byte Spill
	jmp	.Lbit_http_BB1_30
.Lbit_http_BB1_65:
	xor	r15d, r15d
.Lbit_http_BB1_66:
	xor	ebx, ebx
.Lbit_http_BB1_30:
	mov	rdi, r12
	call	qword ptr [rip + easy_cleanup_fn]
	mov	rdi, qword ptr [rbp - 104]
	test	rdi, rdi
	je	.Lbit_http_BB1_32
# %bb.31:
	call	fclose@PLT
.Lbit_http_BB1_32:
	mov	edi, dword ptr [rbp - 56]       # 4-byte Reload
	test	edi, edi
	js	.Lbit_http_BB1_34
# %bb.33:
	call	close@PLT
.Lbit_http_BB1_34:
	test	r15, r15
	je	.Lbit_http_BB1_38
# %bb.35:
	test	ebx, ebx
	sete	al
	mov	ebx, dword ptr [rbp - 52]       # 4-byte Reload
	mov	ecx, ebx
	xor	cl, 1
	or	cl, al
	jne	.Lbit_http_BB1_37
# %bb.36:
	mov	rdi, r15
	call	unlink@PLT
.Lbit_http_BB1_37:
	mov	rdi, r15
	call	free@PLT
	test	bl, bl
	je	.Lbit_http_BB1_39
	jmp	.Lbit_http_BB1_25
.Lbit_http_BB1_38:
	cmp	byte ptr [rbp - 52], 0          # 1-byte Folded Reload
	jne	.Lbit_http_BB1_25
.Lbit_http_BB1_39:
	mov	rax, qword ptr [rbp - 144]
	add	rsp, 120
	pop	rbx
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	pop	rbp
	ret
.Lbit_http_BB1_67:
	cmp	dword ptr [rbp - 48], 63        # 4-byte Folded Reload
	je	.Lbit_http_BB1_71
# %bb.68:
	cmp	dword ptr [rbp - 96], 0
	jne	.Lbit_http_BB1_71
# %bb.69:
	cmp	dword ptr [rbp - 48], 28        # 4-byte Folded Reload
	jne	.Lbit_http_BB1_26
# %bb.70:
	lea	rdi, [rip + .Lbit_http_.str.5]
	mov	rsi, qword ptr [rbp - 64]       # 8-byte Reload
	call	_bit_die@PLT
.Lbit_http_BB1_71:
	lea	rdi, [rip + .Lbit_http_.str.4]
	mov	rsi, qword ptr [rbp - 64]       # 8-byte Reload
	call	_bit_die@PLT
.Lbit_http_BB1_72:
	lea	rdi, [rip + .Lbit_http_.str]
	mov	rsi, qword ptr [rbp - 64]       # 8-byte Reload
	call	_bit_die@PLT
.Lbit_http_BB1_73:
	mov	qword ptr [rbp - 48], 0         # 8-byte Folded Spill
	jmp	.Lbit_http_BB1_25
.Lbit_http_BB1_74:
	mov	rdi, qword ptr [rbp - 104]
	test	rdi, rdi
	je	.Lbit_http_BB1_77
# %bb.75:
	call	fclose@PLT
	mov	qword ptr [rbp - 104], 0
	test	eax, eax
	jne	.Lbit_http_BB1_30
# %bb.76:
	mov	rdi, r15
	mov	rsi, r13
	call	rename@PLT
	test	eax, eax
	jne	.Lbit_http_BB1_30
	jmp	.Lbit_http_BB1_79
.Lbit_http_BB1_77:
	cmp	qword ptr [rbp - 144], 0
	jne	.Lbit_http_BB1_79
# %bb.78:
	mov	edi, 1
	mov	esi, 1
	call	calloc@PLT
	mov	qword ptr [rbp - 144], rax
	test	rax, rax
	je	.Lbit_http_BB1_30
.Lbit_http_BB1_79:
	mov	dword ptr [rbp - 52], 0         # 4-byte Folded Spill
	jmp	.Lbit_http_BB1_29
.Lbit_http_func_end1:
	.size	http_request, .Lbit_http_func_end1-http_request
                                        # -- End function
	.globl	_bit_http_post                  # -- Begin function _bit_http_post
	.p2align	4
	.type	_bit_http_post,@function
_bit_http_post:                         # @_bit_http_post
# %bb.0:
	push	rbp
	mov	rbp, rsp
	mov	rcx, rdx
	xor	edx, edx
	xor	r8d, r8d
	xor	r9d, r9d
	pop	rbp
	jmp	http_request                    # TAILCALL
.Lbit_http_func_end2:
	.size	_bit_http_post, .Lbit_http_func_end2-_bit_http_post
                                        # -- End function
	.globl	_bit_download                   # -- Begin function _bit_download
	.p2align	4
	.type	_bit_download,@function
_bit_download:                          # @_bit_download
# %bb.0:
	push	rbp
	mov	rbp, rsp
	mov	rcx, rdx
	mov	rdx, rsi
	xor	esi, esi
	xor	r8d, r8d
	xor	r9d, r9d
	pop	rbp
	jmp	http_request                    # TAILCALL
.Lbit_http_func_end3:
	.size	_bit_download, .Lbit_http_func_end3-_bit_download
                                        # -- End function
	.globl	_bit_fetch_bounded              # -- Begin function _bit_fetch_bounded
	.p2align	4
	.type	_bit_fetch_bounded,@function
_bit_fetch_bounded:                     # @_bit_fetch_bounded
# %bb.0:
	lea	rax, [rsi - 16777217]
	cmp	rax, -16777216
	jb	.Lbit_http_BB4_2
# %bb.1:
	mov	r9, rdx
	lea	rax, [rdx - 60001]
	cmp	rax, -60001
	jbe	.Lbit_http_BB4_2
# %bb.3:
	mov	r8, rsi
	xor	esi, esi
	xor	edx, edx
	jmp	http_request                    # TAILCALL
.Lbit_http_BB4_2:
	push	rbp
	mov	rbp, rsp
	lea	rdi, [rip + .Lbit_http_.str.19]
	mov	rsi, rcx
	call	_bit_die@PLT
.Lbit_http_func_end4:
	.size	_bit_fetch_bounded, .Lbit_http_func_end4-_bit_fetch_bounded
                                        # -- End function
	.globl	_bit_download_bounded           # -- Begin function _bit_download_bounded
	.p2align	4
	.type	_bit_download_bounded,@function
_bit_download_bounded:                  # @_bit_download_bounded
# %bb.0:
	mov	r9, rcx
	mov	rax, rdx
	lea	rcx, [rdx - 16777217]
	cmp	rcx, -16777216
	jb	.Lbit_http_BB5_2
# %bb.1:
	lea	rcx, [r9 - 60001]
	cmp	rcx, -60001
	jbe	.Lbit_http_BB5_2
# %bb.3:
	mov	rdx, rsi
	xor	esi, esi
	mov	rcx, r8
	mov	r8, rax
	jmp	http_request                    # TAILCALL
.Lbit_http_BB5_2:
	push	rbp
	mov	rbp, rsp
	lea	rdi, [rip + .Lbit_http_.str.19]
	mov	rsi, r8
	call	_bit_die@PLT
.Lbit_http_func_end5:
	.size	_bit_download_bounded, .Lbit_http_func_end5-_bit_download_bounded
                                        # -- End function
	.p2align	4                               # -- Begin function http_initialize
	.type	http_initialize,@function
http_initialize:                        # @http_initialize
# %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r14
	push	rbx
	lea	rdi, [rip + .Lbit_http_.str.8]
	mov	esi, 2
	call	dlopen@PLT
	test	rax, rax
	je	.Lbit_http_BB6_4
# %bb.1:
	mov	r14, rax
	lea	rsi, [rip + .Lbit_http_.str.9]
	mov	rdi, rax
	call	dlsym@PLT
	mov	rbx, rax
	lea	rsi, [rip + .Lbit_http_.str.10]
	mov	rdi, r14
	call	dlsym@PLT
	mov	qword ptr [rip + easy_init_fn], rax
	lea	rsi, [rip + .Lbit_http_.str.11]
	mov	rdi, r14
	call	dlsym@PLT
	mov	qword ptr [rip + easy_setopt_fn], rax
	lea	rsi, [rip + .Lbit_http_.str.12]
	mov	rdi, r14
	call	dlsym@PLT
	mov	qword ptr [rip + easy_perform_fn], rax
	lea	rsi, [rip + .Lbit_http_.str.13]
	mov	rdi, r14
	call	dlsym@PLT
	mov	qword ptr [rip + easy_cleanup_fn], rax
	movq	xmm0, rbx
	movq	xmm1, qword ptr [rip + easy_init_fn] # xmm1 = mem[0],zero
	punpcklqdq	xmm0, xmm1              # xmm0 = xmm0[0],xmm1[0]
	movq	xmm1, qword ptr [rip + easy_perform_fn] # xmm1 = mem[0],zero
	movq	xmm2, qword ptr [rip + easy_setopt_fn] # xmm2 = mem[0],zero
	punpcklqdq	xmm2, xmm1              # xmm2 = xmm2[0],xmm1[0]
	test	rax, rax
	setne	al
	pxor	xmm1, xmm1
	pcmpeqd	xmm2, xmm1
	pcmpeqd	xmm0, xmm1
	movdqa	xmm1, xmm0
	shufps	xmm1, xmm2, 221                 # xmm1 = xmm1[1,3],xmm2[1,3]
	shufps	xmm0, xmm2, 136                 # xmm0 = xmm0[0,2],xmm2[0,2]
	andps	xmm0, xmm1
	movmskps	ecx, xmm0
	test	ecx, ecx
	sete	cl
	and	cl, al
	cmp	cl, 1
	jne	.Lbit_http_BB6_4
# %bb.2:
	mov	edi, 3
	call	rbx
	test	eax, eax
	jne	.Lbit_http_BB6_4
# %bb.3:
	mov	byte ptr [rip + http_available], 1
.Lbit_http_BB6_4:
	pop	rbx
	pop	r14
	pop	rbp
	ret
.Lbit_http_func_end6:
	.size	http_initialize, .Lbit_http_func_end6-http_initialize
                                        # -- End function
	.p2align	4                               # -- Begin function http_body
	.type	http_body,@function
http_body:                              # @http_body
# %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	push	rax
	mov	r14, rcx
	mov	rbx, rdx
	test	rdx, rdx
	je	.Lbit_http_BB7_3
# %bb.1:
	mov	rax, rbx
	mul	rsi
	jno	.Lbit_http_BB7_3
.Lbit_http_BB7_2:
	xor	ebx, ebx
	jmp	.Lbit_http_BB7_24
.Lbit_http_BB7_3:
	imul	rbx, rsi
	mov	r13, qword ptr [r14 + 32]
	test	r13, r13
	je	.Lbit_http_BB7_6
# %bb.4:
	mov	r15, qword ptr [r14 + 8]
	mov	rax, r13
	sub	rax, r15
	cmp	rbx, rax
	jbe	.Lbit_http_BB7_8
# %bb.5:
	mov	dword ptr [r14 + 48], 1
	xor	ebx, ebx
	jmp	.Lbit_http_BB7_24
.Lbit_http_BB7_6:
	mov	rcx, qword ptr [r14 + 40]
	test	rcx, rcx
	jne	.Lbit_http_BB7_9
# %bb.7:
	mov	r15, qword ptr [r14 + 8]
	jmp	.Lbit_http_BB7_13
.Lbit_http_BB7_8:
	mov	rcx, qword ptr [r14 + 40]
	test	rcx, rcx
	je	.Lbit_http_BB7_11
.Lbit_http_BB7_9:
	mov	esi, 1
	mov	rdx, rbx
	call	fwrite@PLT
	mov	rbx, rax
	cmp	qword ptr [r14 + 32], 0
	je	.Lbit_http_BB7_24
# %bb.10:
	add	qword ptr [r14 + 8], rbx
	jmp	.Lbit_http_BB7_24
.Lbit_http_BB7_11:
	mov	r12, rdi
	xor	esi, esi
	mov	rdx, rbx
	call	memchr@PLT
	mov	rdi, r12
	test	rax, rax
	jne	.Lbit_http_BB7_2
.Lbit_http_BB7_13:
	mov	rax, -2
	sub	rax, r15
	cmp	rbx, rax
	ja	.Lbit_http_BB7_2
# %bb.15:
	lea	rcx, [rbx + r15]
	add	rcx, 1
	mov	rdx, qword ptr [r14 + 16]
	cmp	rcx, rdx
	jbe	.Lbit_http_BB7_19
# %bb.16:
	test	rdx, rdx
	mov	eax, 4096
	cmovne	rax, rdx
	cmp	rax, rcx
	jae	.Lbit_http_BB7_21
	.p2align	4
.Lbit_http_BB7_17:                               # =>This Inner Loop Header: Depth=1
	test	rax, rax
	js	.Lbit_http_BB7_20
# %bb.18:                               #   in Loop: Header=BB7_17 Depth=1
	add	rax, rax
	cmp	rax, rcx
	jb	.Lbit_http_BB7_17
	jmp	.Lbit_http_BB7_21
.Lbit_http_BB7_19:
	mov	r12, rdi
	mov	rax, qword ptr [r14]
	jmp	.Lbit_http_BB7_23
.Lbit_http_BB7_20:
	mov	rax, rcx
.Lbit_http_BB7_21:
	mov	r12, rdi
	lea	r15, [r13 + 1]
	cmp	rax, r15
	cmovb	r15, rax
	test	r13, r13
	cmove	r15, rax
	mov	rdi, qword ptr [r14]
	mov	rsi, r15
	call	realloc@PLT
	test	rax, rax
	je	.Lbit_http_BB7_2
# %bb.22:
	mov	qword ptr [r14], rax
	mov	qword ptr [r14 + 16], r15
	mov	r15, qword ptr [r14 + 8]
.Lbit_http_BB7_23:
	add	r15, rax
	mov	rdi, r15
	mov	rsi, r12
	mov	rdx, rbx
	call	memcpy@PLT
	mov	rax, qword ptr [r14 + 8]
	add	rax, rbx
	mov	qword ptr [r14 + 8], rax
	mov	rcx, qword ptr [r14]
	mov	byte ptr [rcx + rax], 0
.Lbit_http_BB7_24:
	mov	rax, rbx
	add	rsp, 8
	pop	rbx
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	pop	rbp
	ret
.Lbit_http_func_end7:
	.size	http_body, .Lbit_http_func_end7-http_body
                                        # -- End function
	.p2align	4                               # -- Begin function http_header
	.type	http_header,@function
http_header:                            # @http_header
# %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r15
	push	r14
	push	r12
	push	rbx
	mov	rbx, rdx
	test	rdx, rdx
	je	.Lbit_http_BB8_2
# %bb.1:
	mov	rax, rbx
	mul	rsi
	jo	.Lbit_http_BB8_12
.Lbit_http_BB8_2:
	imul	rbx, rsi
	cmp	rbx, 8192
	ja	.Lbit_http_BB8_12
# %bb.3:
	mov	rax, qword ptr [rcx + 24]
	mov	edx, 65536
	sub	rdx, rax
	cmp	rbx, rdx
	ja	.Lbit_http_BB8_12
# %bb.4:
	add	rax, rbx
	mov	qword ptr [rcx + 24], rax
	cmp	rbx, 5
	jb	.Lbit_http_BB8_30
# %bb.5:
	mov	eax, 1347703880
	xor	eax, dword ptr [rdi]
	movzx	edx, byte ptr [rdi + 4]
	xor	edx, 47
	or	edx, eax
	je	.Lbit_http_BB8_6
# %bb.7:
	cmp	rbx, 15
	jb	.Lbit_http_BB8_30
# %bb.8:
	cmp	byte ptr [rdi + 14], 58
	jne	.Lbit_http_BB8_13
# %bb.9:
	lea	rsi, [rip + .Lbit_http_.str.15]
	mov	edx, 14
	mov	r14, rdi
	mov	r15, rcx
	call	strncasecmp@PLT
	mov	rcx, r15
	mov	rdi, r14
	test	eax, eax
	je	.Lbit_http_BB8_10
.Lbit_http_BB8_13:
	cmp	rbx, 18
	jb	.Lbit_http_BB8_30
# %bb.14:
	cmp	byte ptr [rdi + 17], 58
	jne	.Lbit_http_BB8_30
# %bb.15:
	lea	rsi, [rip + .Lbit_http_.str.16]
	mov	edx, 17
	mov	r14, rdi
	mov	r15, rcx
	call	strncasecmp@PLT
	mov	rcx, r15
	mov	rdi, r14
	test	eax, eax
	je	.Lbit_http_BB8_16
.Lbit_http_BB8_30:
	mov	r15, rcx
	lea	rdx, [rip + .Lbit_http_.str.18]
	mov	r14, rdi
	mov	rsi, rbx
	call	header_name
	test	eax, eax
	je	.Lbit_http_BB8_53
# %bb.31:
	mov	eax, dword ptr [r15 + 60]
	lea	ecx, [rax + 1]
	mov	dword ptr [r15 + 60], ecx
	test	eax, eax
	je	.Lbit_http_BB8_32
.Lbit_http_BB8_12:
	xor	ebx, ebx
.Lbit_http_BB8_53:
	mov	rax, rbx
	pop	rbx
	pop	r12
	pop	r14
	pop	r15
	pop	rbp
	ret
.Lbit_http_BB8_6:
	mov	qword ptr [rcx + 24], rbx
	mov	dword ptr [rcx + 60], 0
	mov	qword ptr [rcx + 52], 0
	jmp	.Lbit_http_BB8_53
.Lbit_http_BB8_32:
	mov	rax, r14
	add	r14, 9
	add	rax, rbx
	cmp	rbx, 10
	jae	.Lbit_http_BB8_33
	jmp	.Lbit_http_BB8_36
	.p2align	4
.Lbit_http_BB8_35:                               #   in Loop: Header=BB8_33 Depth=1
	add	r14, 1
	cmp	r14, rax
	jae	.Lbit_http_BB8_36
.Lbit_http_BB8_33:                               # =>This Inner Loop Header: Depth=1
	movzx	ecx, byte ptr [r14]
	cmp	ecx, 32
	je	.Lbit_http_BB8_35
# %bb.34:                               #   in Loop: Header=BB8_33 Depth=1
	cmp	ecx, 9
	je	.Lbit_http_BB8_35
.Lbit_http_BB8_36:
	mov	r12, rax
	sub	r12, r14
	cmp	r12, 2
	jl	.Lbit_http_BB8_53
# %bb.37:
	cmp	byte ptr [r14], 47
	jne	.Lbit_http_BB8_40
# %bb.38:
	cmp	byte ptr [r14 + 1], 47
	jne	.Lbit_http_BB8_40
# %bb.39:
	add	r14, 2
	jmp	.Lbit_http_BB8_47
.Lbit_http_BB8_40:
	cmp	r12, 7
	jb	.Lbit_http_BB8_53
# %bb.41:
	mov	r15, rax
	lea	rsi, [rip + .Lbit_http_.str.7]
	mov	edx, 7
	mov	rdi, r14
	call	strncasecmp@PLT
	test	eax, eax
	je	.Lbit_http_BB8_42
# %bb.43:
	cmp	r12, 7
	je	.Lbit_http_BB8_53
# %bb.44:
	lea	rsi, [rip + .Lbit_http_.str.3]
	mov	edx, 8
	mov	rdi, r14
	call	strncasecmp@PLT
	test	eax, eax
	jne	.Lbit_http_BB8_53
# %bb.45:
	add	r14, 8
	jmp	.Lbit_http_BB8_46
.Lbit_http_BB8_10:
	mov	eax, dword ptr [rcx + 52]
	lea	edx, [rax + 1]
	mov	dword ptr [rcx + 52], edx
	test	eax, eax
	jne	.Lbit_http_BB8_12
# %bb.11:
	cmp	dword ptr [rcx + 56], 0
	jne	.Lbit_http_BB8_12
	jmp	.Lbit_http_BB8_53
.Lbit_http_BB8_42:
	add	r14, 7
.Lbit_http_BB8_46:
	mov	rax, r15
.Lbit_http_BB8_47:
	cmp	r14, rax
	jae	.Lbit_http_BB8_53
# %bb.48:
	movabs	rcx, 9007336727248905
	jmp	.Lbit_http_BB8_49
.Lbit_http_BB8_52:                               #   in Loop: Header=BB8_49 Depth=1
	add	r14, 1
	cmp	r14, rax
	jae	.Lbit_http_BB8_53
.Lbit_http_BB8_49:                               # =>This Inner Loop Header: Depth=1
	movzx	edx, byte ptr [r14]
	add	edx, -10
	cmp	edx, 54
	ja	.Lbit_http_BB8_52
# %bb.50:                               #   in Loop: Header=BB8_49 Depth=1
	bt	rcx, rdx
	jb	.Lbit_http_BB8_53
# %bb.51:                               #   in Loop: Header=BB8_49 Depth=1
	cmp	rdx, 54
	jne	.Lbit_http_BB8_52
	jmp	.Lbit_http_BB8_12
.Lbit_http_BB8_16:
	mov	eax, dword ptr [rcx + 56]
	lea	edx, [rax + 1]
	mov	dword ptr [rcx + 56], edx
	test	eax, eax
	jne	.Lbit_http_BB8_12
# %bb.17:
	cmp	dword ptr [rcx + 52], 0
	jne	.Lbit_http_BB8_12
# %bb.18:
	lea	rax, [rdi + 18]
	add	rdi, rbx
	cmp	rbx, 18
	jne	.Lbit_http_BB8_19
	jmp	.Lbit_http_BB8_22
.Lbit_http_BB8_21:                               #   in Loop: Header=BB8_19 Depth=1
	add	rax, 1
	cmp	rax, rdi
	jae	.Lbit_http_BB8_22
.Lbit_http_BB8_19:                               # =>This Inner Loop Header: Depth=1
	movzx	ecx, byte ptr [rax]
	cmp	ecx, 32
	je	.Lbit_http_BB8_21
# %bb.20:                               #   in Loop: Header=BB8_19 Depth=1
	cmp	ecx, 9
	je	.Lbit_http_BB8_21
.Lbit_http_BB8_22:
	cmp	rdi, rax
	jbe	.Lbit_http_BB8_28
# %bb.23:
	movabs	rcx, 4294977024
.Lbit_http_BB8_24:                               # =>This Inner Loop Header: Depth=1
	movzx	edx, byte ptr [rdi - 1]
	cmp	rdx, 32
	ja	.Lbit_http_BB8_28
# %bb.25:                               #   in Loop: Header=BB8_24 Depth=1
	bt	rcx, rdx
	jae	.Lbit_http_BB8_28
# %bb.26:                               #   in Loop: Header=BB8_24 Depth=1
	add	rdi, -1
	cmp	rdi, rax
	ja	.Lbit_http_BB8_24
# %bb.27:
	mov	rdi, rax
.Lbit_http_BB8_28:
	sub	rdi, rax
	cmp	rdi, 7
	jne	.Lbit_http_BB8_12
# %bb.29:
	lea	rsi, [rip + .Lbit_http_.str.17]
	mov	edx, 7
	mov	rdi, rax
	call	strncasecmp@PLT
	test	eax, eax
	jne	.Lbit_http_BB8_12
	jmp	.Lbit_http_BB8_53
.Lbit_http_func_end8:
	.size	http_header, .Lbit_http_func_end8-http_header
                                        # -- End function
	.p2align	4                               # -- Begin function header_name
	.type	header_name,@function
header_name:                            # @header_name
# %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r15
	push	r14
	push	rbx
	push	rax
	mov	rbx, rdx
	mov	r15, rsi
	mov	r14, rdi
	mov	rdi, rdx
	call	strlen@PLT
	mov	rdx, rax
	xor	eax, eax
	cmp	r15, rdx
	jbe	.Lbit_http_BB9_3
# %bb.1:
	cmp	byte ptr [r14 + rdx], 58
	jne	.Lbit_http_BB9_3
# %bb.2:
	mov	rdi, r14
	mov	rsi, rbx
	call	strncasecmp@PLT
	mov	ecx, eax
	xor	eax, eax
	test	ecx, ecx
	sete	al
.Lbit_http_BB9_3:
	add	rsp, 8
	pop	rbx
	pop	r14
	pop	r15
	pop	rbp
	ret
.Lbit_http_func_end9:
	.size	header_name, .Lbit_http_func_end9-header_name
                                        # -- End function
	.type	http_once,@object               # @http_once
	.local	http_once
	.comm	http_once,4,4
	.type	http_available,@object          # @http_available
	.local	http_available
	.comm	http_available,1,4
	.type	.Lbit_http_.str,@object                  # @.str
	.section	.rodata.str1.1,"aMS",@progbits,1
.Lbit_http_.str:
	.asciz	"HTTP: cannot load the system libcurl.so.4 library"
	.size	.Lbit_http_.str, 50

	.type	easy_init_fn,@object            # @easy_init_fn
	.local	easy_init_fn
	.comm	easy_init_fn,8,8
	.type	.Lbit_http___const.http_request.suffix,@object # @__const.http_request.suffix
	.section	.rodata.str1.16,"aMS",@progbits,1
	.p2align	4, 0x0
.Lbit_http___const.http_request.suffix:
	.asciz	".bit-copy-XXXXXX"
	.size	.Lbit_http___const.http_request.suffix, 17

	.type	.Lbit_http_.str.1,@object                # @.str.1
	.section	.rodata.str1.1,"aMS",@progbits,1
.Lbit_http_.str.1:
	.asciz	"wb"
	.size	.Lbit_http_.str.1, 3

	.type	easy_setopt_fn,@object          # @easy_setopt_fn
	.local	easy_setopt_fn
	.comm	easy_setopt_fn,8,8
	.type	.Lbit_http_.str.2,@object                # @.str.2
.Lbit_http_.str.2:
	.asciz	"bit/1.0"
	.size	.Lbit_http_.str.2, 8

	.type	.Lbit_http_.str.3,@object                # @.str.3
.Lbit_http_.str.3:
	.asciz	"https://"
	.size	.Lbit_http_.str.3, 9

	.type	easy_perform_fn,@object         # @easy_perform_fn
	.local	easy_perform_fn
	.comm	easy_perform_fn,8,8
	.type	easy_cleanup_fn,@object         # @easy_cleanup_fn
	.local	easy_cleanup_fn
	.comm	easy_cleanup_fn,8,8
	.type	.Lbit_http_.str.4,@object                # @.str.4
.Lbit_http_.str.4:
	.asciz	"release HTTP body exceeds the size limit"
	.size	.Lbit_http_.str.4, 41

	.type	.Lbit_http_.str.5,@object                # @.str.5
.Lbit_http_.str.5:
	.asciz	"release HTTP transfer timed out"
	.size	.Lbit_http_.str.5, 32

	.type	.Lbit_http_.str.6,@object                # @.str.6
.Lbit_http_.str.6:
	.asciz	"HTTP request error"
	.size	.Lbit_http_.str.6, 19

	.type	.Lbit_http_.str.7,@object                # @.str.7
.Lbit_http_.str.7:
	.asciz	"http://"
	.size	.Lbit_http_.str.7, 8

	.type	.Lbit_http_.str.8,@object                # @.str.8
.Lbit_http_.str.8:
	.asciz	"libcurl.so.4"
	.size	.Lbit_http_.str.8, 13

	.type	.Lbit_http_.str.9,@object                # @.str.9
.Lbit_http_.str.9:
	.asciz	"curl_global_init"
	.size	.Lbit_http_.str.9, 17

	.type	.Lbit_http_.str.10,@object               # @.str.10
.Lbit_http_.str.10:
	.asciz	"curl_easy_init"
	.size	.Lbit_http_.str.10, 15

	.type	.Lbit_http_.str.11,@object               # @.str.11
.Lbit_http_.str.11:
	.asciz	"curl_easy_setopt"
	.size	.Lbit_http_.str.11, 17

	.type	.Lbit_http_.str.12,@object               # @.str.12
.Lbit_http_.str.12:
	.asciz	"curl_easy_perform"
	.size	.Lbit_http_.str.12, 18

	.type	.Lbit_http_.str.13,@object               # @.str.13
.Lbit_http_.str.13:
	.asciz	"curl_easy_cleanup"
	.size	.Lbit_http_.str.13, 18

	.type	.Lbit_http_.str.14,@object               # @.str.14
.Lbit_http_.str.14:
	.asciz	"HTTP/"
	.size	.Lbit_http_.str.14, 6

	.type	.Lbit_http_.str.15,@object               # @.str.15
.Lbit_http_.str.15:
	.asciz	"content-length"
	.size	.Lbit_http_.str.15, 15

	.type	.Lbit_http_.str.16,@object               # @.str.16
.Lbit_http_.str.16:
	.asciz	"transfer-encoding"
	.size	.Lbit_http_.str.16, 18

	.type	.Lbit_http_.str.17,@object               # @.str.17
.Lbit_http_.str.17:
	.asciz	"chunked"
	.size	.Lbit_http_.str.17, 8

	.type	.Lbit_http_.str.18,@object               # @.str.18
.Lbit_http_.str.18:
	.asciz	"location"
	.size	.Lbit_http_.str.18, 9

	.type	.Lbit_http_.str.19,@object               # @.str.19
.Lbit_http_.str.19:
	.asciz	"invalid release HTTP bounds"
	.size	.Lbit_http_.str.19, 28
.text


# Generated by tools/make_channels.py; do not edit.
	.text
	.globl	_bit_chan_destroy               # -- Begin function _bit_chan_destroy
	.p2align	4
	.type	_bit_chan_destroy,@function
_bit_chan_destroy:                      # @_bit_chan_destroy
# %bb.0:
	push	rbx
	mov	rbx, rdi
	cmp	qword ptr [rdi + 48], 3
	jae	.Lbit_chan_BB0_1
# %bb.2:
	cmp	qword ptr [rbx + 48], 2
	jae	.Lbit_chan_BB0_3
.Lbit_chan_BB0_4:
	cmp	qword ptr [rbx + 48], 0
	je	.Lbit_chan_BB0_6
.Lbit_chan_BB0_5:
	lea	rdi, [rbx + 56]
	call	pthread_mutex_destroy@PLT
.Lbit_chan_BB0_6:
	mov	rdi, qword ptr [rbx]
	call	free@PLT
	mov	rdi, rbx
	pop	rbx
	jmp	free@PLT                        # TAILCALL
.Lbit_chan_BB0_1:
	lea	rdi, [rbx + 200]
	call	pthread_cond_destroy@PLT
	cmp	qword ptr [rbx + 48], 2
	jb	.Lbit_chan_BB0_4
.Lbit_chan_BB0_3:
	lea	rdi, [rbx + 136]
	call	pthread_cond_destroy@PLT
	cmp	qword ptr [rbx + 48], 0
	jne	.Lbit_chan_BB0_5
	jmp	.Lbit_chan_BB0_6
.Lbit_chan_func_end0:
	.size	_bit_chan_destroy, .Lbit_chan_func_end0-_bit_chan_destroy
                                        # -- End function
	.globl	_bit_chan_new                   # -- Begin function _bit_chan_new
	.p2align	4
	.type	_bit_chan_new,@function
_bit_chan_new:                          # @_bit_chan_new
# %bb.0:
	push	r15
	push	r14
	push	r12
	push	rbx
	push	rax
	mov	rbx, rdx
	movabs	rax, -1152921504606846976
	lea	rcx, [rdi + rax]
	inc	rax
	cmp	rcx, rax
	jb	.Lbit_chan_BB1_7
# %bb.1:
	mov	r15, rsi
	mov	r12, rdi
	mov	edi, 1
	mov	esi, 264
	call	calloc@PLT
	test	rax, rax
	je	.Lbit_chan_BB1_8
# %bb.2:
	mov	r14, rax
	lea	rdi, [8*r12]
	call	malloc@PLT
	mov	qword ptr [r14], rax
	test	rax, rax
	je	.Lbit_chan_BB1_9
# %bb.3:
	mov	qword ptr [r14 + 8], r12
	mov	qword ptr [r14 + 40], r15
	lea	rdi, [r14 + 56]
	xor	esi, esi
	call	pthread_mutex_init@PLT
	test	eax, eax
	jne	.Lbit_chan_BB1_6
# %bb.4:
	mov	qword ptr [r14 + 48], 1
	lea	rdi, [r14 + 136]
	xor	esi, esi
	call	pthread_cond_init@PLT
	test	eax, eax
	jne	.Lbit_chan_BB1_6
# %bb.5:
	mov	qword ptr [r14 + 48], 2
	mov	rdi, r14
	add	rdi, 200
	xor	esi, esi
	call	pthread_cond_init@PLT
	test	eax, eax
	jne	.Lbit_chan_BB1_6
# %bb.10:
	mov	qword ptr [r14 + 48], 3
	mov	esi, 6
	mov	rdi, r14
	add	rsp, 8
	pop	rbx
	pop	r12
	pop	r14
	pop	r15
	jmp	_bit_mas_register@PLT           # TAILCALL
.Lbit_chan_BB1_6:
	mov	rdi, r14
	call	_bit_chan_destroy
	lea	rdi, [rip + .Lbit_chan_.str.3]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_chan_BB1_7:
	lea	rdi, [rip + .Lbit_chan_.str]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_chan_BB1_8:
	lea	rdi, [rip + .Lbit_chan_.str.1]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_chan_BB1_9:
	mov	rdi, r14
	call	free@PLT
	lea	rdi, [rip + .Lbit_chan_.str.2]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_chan_func_end1:
	.size	_bit_chan_new, .Lbit_chan_func_end1-_bit_chan_new
                                        # -- End function
	.globl	_bit_chan_send                  # -- Begin function _bit_chan_send
	.p2align	4
	.type	_bit_chan_send,@function
_bit_chan_send:                         # @_bit_chan_send
# %bb.0:
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	mov	r14, rdx
	mov	r12, rsi
	mov	r15, rdi
	lea	rbx, [rdi + 56]
	mov	rdi, rbx
	call	pthread_mutex_lock@PLT
	lea	r13, [r15 + 200]
	.p2align	4
.Lbit_chan_BB2_1:                                # =>This Inner Loop Header: Depth=1
	mov	rcx, qword ptr [r15 + 8]
	mov	rax, qword ptr [r15 + 16]
	cmp	rax, rcx
	jne	.Lbit_chan_BB2_5
# %bb.2:                                #   in Loop: Header=BB2_1 Depth=1
	cmp	qword ptr [r15 + 32], 0
	jne	.Lbit_chan_BB2_5
# %bb.3:                                #   in Loop: Header=BB2_1 Depth=1
	mov	rdi, r13
	mov	rsi, rbx
	call	pthread_cond_wait@PLT
	test	eax, eax
	je	.Lbit_chan_BB2_1
# %bb.4:
	mov	rdi, rbx
	call	unlock
	lea	rdi, [rip + .Lbit_chan_.str.4]
	mov	rsi, r14
	call	_bit_die@PLT
.Lbit_chan_BB2_5:
	cmp	qword ptr [r15 + 32], 0
	jne	.Lbit_chan_BB2_6
# %bb.7:
	add	rax, qword ptr [r15 + 24]
	xor	edx, edx
	cmp	rax, rcx
	cmovae	rdx, rcx
	sub	rax, rdx
	mov	rcx, qword ptr [r15]
	mov	qword ptr [rcx + 8*rax], r12
	inc	qword ptr [r15 + 16]
	add	r15, 136
	mov	rdi, r15
	call	pthread_cond_signal@PLT
	mov	rdi, rbx
	pop	rbx
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	jmp	pthread_mutex_unlock@PLT        # TAILCALL
.Lbit_chan_BB2_6:
	mov	rdi, rbx
	call	unlock
	lea	rdi, [rip + .Lbit_chan_.str.5]
	mov	rsi, r14
	call	_bit_die@PLT
.Lbit_chan_func_end2:
	.size	_bit_chan_send, .Lbit_chan_func_end2-_bit_chan_send
                                        # -- End function
	.p2align	4                               # -- Begin function unlock
	.type	unlock,@function
unlock:                                 # @unlock
# %bb.0:
	jmp	pthread_mutex_unlock@PLT        # TAILCALL
.Lbit_chan_func_end3:
	.size	unlock, .Lbit_chan_func_end3-unlock
                                        # -- End function
	.globl	_bit_chan_recv                  # -- Begin function _bit_chan_recv
	.p2align	4
	.type	_bit_chan_recv,@function
_bit_chan_recv:                         # @_bit_chan_recv
# %bb.0:
	push	rbp
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	push	rax
	mov	r15, rsi
	mov	r12, rdi
	lea	r14, [rdi + 56]
	mov	rdi, r14
	call	pthread_mutex_lock@PLT
	lea	r13, [r12 + 136]
	xor	ebx, ebx
	lea	rbp, [rip + chan_scalar_kind]
	.p2align	4
.Lbit_chan_BB4_1:                                # =>This Inner Loop Header: Depth=1
	mov	rax, qword ptr [r12 + 16]
	test	rax, rax
	jne	.Lbit_chan_BB4_4
# %bb.2:                                #   in Loop: Header=BB4_1 Depth=1
	cmp	qword ptr [r12 + 32], 0
	jne	.Lbit_chan_BB4_8
# %bb.3:                                #   in Loop: Header=BB4_1 Depth=1
	mov	rdi, r13
	mov	rsi, r14
	call	pthread_cond_wait@PLT
	test	eax, eax
	je	.Lbit_chan_BB4_1
	jmp	.Lbit_chan_BB4_15
.Lbit_chan_BB4_4:                                #   in Loop: Header=BB4_1 Depth=1
	test	rbx, rbx
	jne	.Lbit_chan_BB4_12
# %bb.5:                                #   in Loop: Header=BB4_1 Depth=1
	cmp	qword ptr [r12 + 40], 0
	jne	.Lbit_chan_BB4_12
# %bb.6:                                #   in Loop: Header=BB4_1 Depth=1
	mov	rdi, r14
	call	pthread_mutex_unlock@PLT
	mov	edi, 8
	call	malloc@PLT
	test	rax, rax
	je	.Lbit_chan_BB4_18
# %bb.7:                                #   in Loop: Header=BB4_1 Depth=1
	mov	rbx, rax
	mov	qword ptr [rax], 0
	mov	rdi, rax
	mov	rsi, rbp
	call	_bit_mas_register@PLT
	mov	rdi, r14
	call	pthread_mutex_lock@PLT
	jmp	.Lbit_chan_BB4_1
.Lbit_chan_BB4_8:
	mov	rdi, r14
	call	pthread_mutex_unlock@PLT
	test	rbx, rbx
	je	.Lbit_chan_BB4_10
# %bb.9:
	mov	rdi, rbx
	call	_bit_mas_release@PLT
.Lbit_chan_BB4_10:
	xor	eax, eax
.Lbit_chan_BB4_11:
	add	rsp, 8
	pop	rbx
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	pop	rbp
	ret
.Lbit_chan_BB4_12:
	mov	rcx, qword ptr [r12]
	mov	rdx, qword ptr [r12 + 24]
	mov	r15, qword ptr [rcx + 8*rdx]
	inc	rdx
	xor	ecx, ecx
	cmp	rdx, qword ptr [r12 + 8]
	cmovne	rcx, rdx
	mov	qword ptr [r12 + 24], rcx
	dec	rax
	mov	qword ptr [r12 + 16], rax
	add	r12, 200
	mov	rdi, r12
	call	pthread_cond_signal@PLT
	mov	rdi, r14
	call	pthread_mutex_unlock@PLT
	test	rbx, rbx
	je	.Lbit_chan_BB4_14
# %bb.13:
	mov	qword ptr [rbx], r15
	mov	rax, rbx
	jmp	.Lbit_chan_BB4_11
.Lbit_chan_BB4_14:
	mov	rax, r15
	inc	rax
	jmp	.Lbit_chan_BB4_11
.Lbit_chan_BB4_15:
	mov	rdi, r14
	call	pthread_mutex_unlock@PLT
	test	rbx, rbx
	je	.Lbit_chan_BB4_17
# %bb.16:
	mov	rdi, rbx
	call	_bit_mas_release@PLT
.Lbit_chan_BB4_17:
	lea	rdi, [rip + .Lbit_chan_.str.6]
	mov	rsi, r15
	call	_bit_die@PLT
.Lbit_chan_BB4_18:
	lea	rdi, [rip + .Lbit_chan_.str.7]
	mov	rsi, r15
	call	_bit_die@PLT
.Lbit_chan_func_end4:
	.size	_bit_chan_recv, .Lbit_chan_func_end4-_bit_chan_recv
                                        # -- End function
	.globl	_bit_chan_close                 # -- Begin function _bit_chan_close
	.p2align	4
	.type	_bit_chan_close,@function
_bit_chan_close:                        # @_bit_chan_close
# %bb.0:
	push	r14
	push	rbx
	push	rax
	mov	rbx, rdi
	lea	r14, [rdi + 56]
	mov	rdi, r14
	call	pthread_mutex_lock@PLT
	mov	qword ptr [rbx + 32], 1
	lea	rdi, [rbx + 136]
	call	pthread_cond_broadcast@PLT
	add	rbx, 200
	mov	rdi, rbx
	call	pthread_cond_broadcast@PLT
	mov	rdi, r14
	add	rsp, 8
	pop	rbx
	pop	r14
	jmp	pthread_mutex_unlock@PLT        # TAILCALL
.Lbit_chan_func_end5:
	.size	_bit_chan_close, .Lbit_chan_func_end5-_bit_chan_close
                                        # -- End function
	.type	.Lbit_chan_.str,@object                  # @.str
	.section	.rodata.str1.1,"aMS",@progbits,1
.Lbit_chan_.str:
	.asciz	"channel capacity must be positive and fit in memory"
	.size	.Lbit_chan_.str, 52

	.type	.Lbit_chan_.str.1,@object                # @.str.1
.Lbit_chan_.str.1:
	.asciz	"cannot allocate channel"
	.size	.Lbit_chan_.str.1, 24

	.type	.Lbit_chan_.str.2,@object                # @.str.2
.Lbit_chan_.str.2:
	.asciz	"cannot allocate channel buffer"
	.size	.Lbit_chan_.str.2, 31

	.type	.Lbit_chan_.str.3,@object                # @.str.3
.Lbit_chan_.str.3:
	.asciz	"cannot initialize channel synchronization"
	.size	.Lbit_chan_.str.3, 42

	.type	.Lbit_chan_.str.4,@object                # @.str.4
.Lbit_chan_.str.4:
	.asciz	"channel send wait failed"
	.size	.Lbit_chan_.str.4, 25

	.type	.Lbit_chan_.str.5,@object                # @.str.5
.Lbit_chan_.str.5:
	.asciz	"cannot send to a closed channel"
	.size	.Lbit_chan_.str.5, 32

	.type	.Lbit_chan_.str.6,@object                # @.str.6
.Lbit_chan_.str.6:
	.asciz	"channel receive wait failed"
	.size	.Lbit_chan_.str.6, 28

	.type	.Lbit_chan_.str.7,@object                # @.str.7
.Lbit_chan_.str.7:
	.asciz	"cannot allocate channel result"
	.size	.Lbit_chan_.str.7, 31

	.type	chan_scalar_kind,@object        # @chan_scalar_kind
	.section	.rodata,"a",@progbits
	.p2align	4, 0x0
chan_scalar_kind:
	.quad	1                               # 0x1
	.quad	0                               # 0x0
	.size	chan_scalar_kind, 16
.text




# Generated by tools/make_locks.py; do not edit.
	.text
	.globl	_bit_user_lock_new              # -- Begin function _bit_user_lock_new
	.p2align	4
	.type	_bit_user_lock_new,@function
_bit_user_lock_new:                     # @_bit_user_lock_new
# %bb.0:
	push	rbx
	mov	edi, 1
	mov	esi, 168
	call	calloc@PLT
	test	rax, rax
	je	.Lbit_user_lock_BB0_4
# %bb.1:
	mov	rbx, rax
	mov	rdi, rax
	xor	esi, esi
	call	pthread_mutex_init@PLT
	test	eax, eax
	jne	.Lbit_user_lock_BB0_5
# %bb.2:
	mov	rdi, rbx
	add	rdi, 80
	xor	esi, esi
	call	pthread_mutex_init@PLT
	test	eax, eax
	jne	.Lbit_user_lock_BB0_6
# %bb.3:
	mov	rax, rbx
	pop	rbx
	ret
.Lbit_user_lock_BB0_4:
	lea	rdi, [rip + .Lbit_user_lock_.str]
	xor	esi, esi
	call	_bit_die@PLT
.Lbit_user_lock_BB0_5:
	mov	rdi, rbx
	call	free@PLT
	lea	rdi, [rip + .Lbit_user_lock_.str.1]
	xor	esi, esi
	call	_bit_die@PLT
.Lbit_user_lock_BB0_6:
	mov	rdi, rbx
	call	destroy
	mov	rdi, rbx
	call	free@PLT
	lea	rdi, [rip + .Lbit_user_lock_.str.2]
	xor	esi, esi
	call	_bit_die@PLT
.Lbit_user_lock_func_end0:
	.size	_bit_user_lock_new, .Lbit_user_lock_func_end0-_bit_user_lock_new
                                        # -- End function
	.p2align	4                               # -- Begin function destroy
	.type	destroy,@function
destroy:                                # @destroy
# %bb.0:
	jmp	pthread_mutex_destroy@PLT       # TAILCALL
.Lbit_user_lock_func_end1:
	.size	destroy, .Lbit_user_lock_func_end1-destroy
                                        # -- End function
	.globl	_bit_user_lock_enter            # -- Begin function _bit_user_lock_enter
	.p2align	4
	.type	_bit_user_lock_enter,@function
_bit_user_lock_enter:                   # @_bit_user_lock_enter
# %bb.0:
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	mov	rbx, rsi
	test	rdi, rdi
	je	.Lbit_user_lock_BB2_11
# %bb.1:
	mov	r14, rdi
	call	_bit_tstate@PLT
	cmp	qword ptr [rax + 40], 0
	jne	.Lbit_user_lock_BB2_4
# %bb.2:
	mov	r15, rax
	call	_bit_lock@PLT
	mov	r12, qword ptr [rip + next_owner]
	inc	r12
	je	.Lbit_user_lock_BB2_12
# %bb.3:
	mov	qword ptr [rip + next_owner], r12
	call	_bit_unlock@PLT
	mov	rax, r15
	mov	qword ptr [r15 + 40], r12
.Lbit_user_lock_BB2_4:
	mov	r12, qword ptr [rax + 40]
	lea	r15, [r14 + 80]
	mov	rdi, r15
	call	pthread_mutex_lock@PLT
	test	eax, eax
	jne	.Lbit_user_lock_BB2_9
# %bb.5:
	mov	r13, qword ptr [r14 + 160]
	mov	rdi, r15
	call	pthread_mutex_unlock@PLT
	cmp	r13, r12
	je	.Lbit_user_lock_BB2_13
# %bb.6:
	mov	rdi, r14
	call	pthread_mutex_lock@PLT
	test	eax, eax
	jne	.Lbit_user_lock_BB2_14
# %bb.7:
	mov	rdi, r15
	call	pthread_mutex_lock@PLT
	test	eax, eax
	jne	.Lbit_user_lock_BB2_8
# %bb.10:
	mov	qword ptr [r14 + 160], r12
	mov	rdi, r15
	pop	rbx
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	jmp	pthread_mutex_unlock@PLT        # TAILCALL
.Lbit_user_lock_BB2_11:
	lea	rdi, [rip + .Lbit_user_lock_.str.3]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_BB2_13:
	lea	rdi, [rip + .Lbit_user_lock_.str.5]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_BB2_14:
	lea	rdi, [rip + .Lbit_user_lock_.str.6]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_BB2_8:
	mov	rdi, r14
	call	leave
.Lbit_user_lock_BB2_9:
	lea	rdi, [rip + .Lbit_user_lock_.str.4]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_BB2_12:
	call	_bit_unlock@PLT
	lea	rdi, [rip + .Lbit_user_lock_.str.10]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_func_end2:
	.size	_bit_user_lock_enter, .Lbit_user_lock_func_end2-_bit_user_lock_enter
                                        # -- End function
	.p2align	4                               # -- Begin function leave
	.type	leave,@function
leave:                                  # @leave
# %bb.0:
	jmp	pthread_mutex_unlock@PLT        # TAILCALL
.Lbit_user_lock_func_end3:
	.size	leave, .Lbit_user_lock_func_end3-leave
                                        # -- End function
	.globl	_bit_user_lock_leave            # -- Begin function _bit_user_lock_leave
	.p2align	4
	.type	_bit_user_lock_leave,@function
_bit_user_lock_leave:                   # @_bit_user_lock_leave
# %bb.0:
	push	rbp
	push	r15
	push	r14
	push	r12
	push	rbx
	mov	rbx, rsi
	test	rdi, rdi
	je	.Lbit_user_lock_BB4_14
# %bb.1:
	mov	r15, rdi
	call	_bit_tstate@PLT
	cmp	qword ptr [rax + 40], 0
	jne	.Lbit_user_lock_BB4_4
# %bb.2:
	mov	r14, rax
	call	_bit_lock@PLT
	mov	r12, qword ptr [rip + next_owner]
	inc	r12
	je	.Lbit_user_lock_BB4_15
# %bb.3:
	mov	qword ptr [rip + next_owner], r12
	call	_bit_unlock@PLT
	mov	rax, r14
	mov	qword ptr [r14 + 40], r12
.Lbit_user_lock_BB4_4:
	mov	r12, qword ptr [rax + 40]
	lea	r14, [r15 + 80]
	mov	rdi, r14
	call	pthread_mutex_lock@PLT
	test	eax, eax
	jne	.Lbit_user_lock_BB4_16
# %bb.5:
	mov	rax, qword ptr [r15 + 160]
	test	rax, rax
	je	.Lbit_user_lock_BB4_6
# %bb.7:
	cmp	rax, r12
	jne	.Lbit_user_lock_BB4_8
# %bb.9:
	mov	rdi, r15
	call	pthread_mutex_unlock@PLT
	test	eax, eax
	je	.Lbit_user_lock_BB4_11
# %bb.10:
	lea	r15, [rip + .Lbit_user_lock_.str.9]
	xor	ebp, ebp
	jmp	.Lbit_user_lock_BB4_12
.Lbit_user_lock_BB4_6:
	lea	r15, [rip + .Lbit_user_lock_.str.7]
	xor	ebp, ebp
	jmp	.Lbit_user_lock_BB4_12
.Lbit_user_lock_BB4_8:
	lea	r15, [rip + .Lbit_user_lock_.str.8]
	xor	ebp, ebp
	jmp	.Lbit_user_lock_BB4_12
.Lbit_user_lock_BB4_11:
	mov	qword ptr [r15 + 160], 0
	mov	bpl, 1
	xor	r15d, r15d
.Lbit_user_lock_BB4_12:
	mov	rdi, r14
	call	pthread_mutex_unlock@PLT
	test	bpl, bpl
	je	.Lbit_user_lock_BB4_17
# %bb.13:
	pop	rbx
	pop	r12
	pop	r14
	pop	r15
	pop	rbp
	ret
.Lbit_user_lock_BB4_14:
	lea	rdi, [rip + .Lbit_user_lock_.str.3]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_BB4_16:
	lea	rdi, [rip + .Lbit_user_lock_.str.4]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_BB4_17:
	mov	rdi, r15
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_BB4_15:
	call	_bit_unlock@PLT
	lea	rdi, [rip + .Lbit_user_lock_.str.10]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_user_lock_func_end4:
	.size	_bit_user_lock_leave, .Lbit_user_lock_func_end4-_bit_user_lock_leave
                                        # -- End function
	.type	.Lbit_user_lock_.str,@object                  # @.str
	.section	.rodata.str1.1,"aMS",@progbits,1
.Lbit_user_lock_.str:
	.asciz	"out of memory"
	.size	.Lbit_user_lock_.str, 14

	.type	.Lbit_user_lock_.str.1,@object                # @.str.1
.Lbit_user_lock_.str.1:
	.asciz	"cannot create lock"
	.size	.Lbit_user_lock_.str.1, 19

	.type	.Lbit_user_lock_.str.2,@object                # @.str.2
.Lbit_user_lock_.str.2:
	.asciz	"cannot create lock metadata"
	.size	.Lbit_user_lock_.str.2, 28

	.type	.Lbit_user_lock_.str.3,@object                # @.str.3
.Lbit_user_lock_.str.3:
	.asciz	"invalid lock"
	.size	.Lbit_user_lock_.str.3, 13

	.type	.Lbit_user_lock_.str.4,@object                # @.str.4
.Lbit_user_lock_.str.4:
	.asciz	"cannot inspect lock"
	.size	.Lbit_user_lock_.str.4, 20

	.type	.Lbit_user_lock_.str.5,@object                # @.str.5
.Lbit_user_lock_.str.5:
	.asciz	"cannot enter a lock recursively"
	.size	.Lbit_user_lock_.str.5, 32

	.type	.Lbit_user_lock_.str.6,@object                # @.str.6
.Lbit_user_lock_.str.6:
	.asciz	"cannot enter lock"
	.size	.Lbit_user_lock_.str.6, 18

	.type	.Lbit_user_lock_.str.7,@object                # @.str.7
.Lbit_user_lock_.str.7:
	.asciz	"cannot leave an unlocked lock"
	.size	.Lbit_user_lock_.str.7, 30

	.type	.Lbit_user_lock_.str.8,@object                # @.str.8
.Lbit_user_lock_.str.8:
	.asciz	"cannot leave a lock owned by another thread"
	.size	.Lbit_user_lock_.str.8, 44

	.type	.Lbit_user_lock_.str.9,@object                # @.str.9
.Lbit_user_lock_.str.9:
	.asciz	"cannot leave lock"
	.size	.Lbit_user_lock_.str.9, 18

	.type	next_owner,@object              # @next_owner
	.local	next_owner
	.comm	next_owner,8,8
	.type	.Lbit_user_lock_.str.10,@object               # @.str.10
.Lbit_user_lock_.str.10:
	.asciz	"lock owner tokens exhausted"
	.size	.Lbit_user_lock_.str.10, 28
.text


# Generated by tools/make_decimal.py; do not edit.
	.text
	.globl	_bit_try_dec                    # -- Begin function _bit_try_dec
	.p2align	4
	.type	_bit_try_dec,@function
_bit_try_dec:                           # @_bit_try_dec
# %bb.0:
	push	r15
	push	r14
	push	rbx
	sub	rsp, 16
	mov	rbx, rsi
	mov	r15, rdi
	call	__errno_location@PLT
	mov	r14, rax
	mov	dword ptr [rax], 0
	lea	rsi, [rsp + 8]
	mov	rdi, r15
	call	strtod@PLT
	mov	rax, qword ptr [rsp + 8]
	cmp	rax, r15
	jne	.Lbit_decimal_BB0_1
	jmp	.Lbit_decimal_BB0_8
	.p2align	4
.Lbit_decimal_BB0_10:                               #   in Loop: Header=BB0_1 Depth=1
	inc	rax
.Lbit_decimal_BB0_1:                                # =>This Inner Loop Header: Depth=1
	movzx	ecx, byte ptr [rax]
	cmp	ecx, 32
	je	.Lbit_decimal_BB0_10
# %bb.2:
	test	ecx, ecx
	jne	.Lbit_decimal_BB0_7
# %bb.3:
	mov	qword ptr [rsp + 8], rax
	mov	eax, dword ptr [r14]
	cmp	eax, 34
	je	.Lbit_decimal_BB0_5
# %bb.4:
	test	eax, eax
	jne	.Lbit_decimal_BB0_8
.Lbit_decimal_BB0_5:
	movq	rax, xmm0
	movabs	rcx, 9223372036854775807
	and	rcx, rax
	movabs	rax, 9218868437227405312
	cmp	rcx, rax
	ja	.Lbit_decimal_BB0_8
# %bb.6:
	movq	qword ptr [rbx], xmm0
	mov	eax, 1
	jmp	.Lbit_decimal_BB0_9
.Lbit_decimal_BB0_7:
	mov	qword ptr [rsp + 8], rax
.Lbit_decimal_BB0_8:
	xor	eax, eax
.Lbit_decimal_BB0_9:
	add	rsp, 16
	pop	rbx
	pop	r14
	pop	r15
	ret
.Lbit_decimal_func_end0:
	.size	_bit_try_dec, .Lbit_decimal_func_end0-_bit_try_dec
                                        # -- End function
	.globl	_bit_str_dec_checked            # -- Begin function _bit_str_dec_checked
	.p2align	4
	.type	_bit_str_dec_checked,@function
_bit_str_dec_checked:                   # @_bit_str_dec_checked
# %bb.0:
	push	r15
	push	r14
	push	rbx
	sub	rsp, 16
	mov	rbx, rsi
	mov	r15, rdi
	call	__errno_location@PLT
	mov	r14, rax
	mov	dword ptr [rax], 0
	lea	rsi, [rsp + 8]
	mov	rdi, r15
	call	strtod@PLT
	mov	rax, qword ptr [rsp + 8]
	mov	cl, 1
	cmp	rax, r15
	jne	.Lbit_decimal_BB1_1
	jmp	.Lbit_decimal_BB1_7
	.p2align	4
.Lbit_decimal_BB1_10:                               #   in Loop: Header=BB1_1 Depth=1
	inc	rax
.Lbit_decimal_BB1_1:                                # =>This Inner Loop Header: Depth=1
	movzx	edx, byte ptr [rax]
	cmp	edx, 32
	je	.Lbit_decimal_BB1_10
# %bb.2:
	test	edx, edx
	jne	.Lbit_decimal_BB1_6
# %bb.3:
	mov	qword ptr [rsp + 8], rax
	mov	edx, dword ptr [r14]
	cmp	edx, 34
	je	.Lbit_decimal_BB1_5
# %bb.4:
                                        # implicit-def: $rax
	test	edx, edx
	jne	.Lbit_decimal_BB1_8
.Lbit_decimal_BB1_5:
	movq	rax, xmm0
	movabs	rcx, 9223372036854775807
	and	rcx, rax
	movabs	rdx, 9218868437227405312
	cmp	rcx, rdx
	seta	cl
	jmp	.Lbit_decimal_BB1_8
.Lbit_decimal_BB1_6:
	mov	qword ptr [rsp + 8], rax
.Lbit_decimal_BB1_7:
                                        # implicit-def: $rax
.Lbit_decimal_BB1_8:
	test	cl, cl
	jne	.Lbit_decimal_BB1_11
# %bb.9:
	add	rsp, 16
	pop	rbx
	pop	r14
	pop	r15
	ret
.Lbit_decimal_BB1_11:
	lea	rdi, [rip + .Lbit_decimal_.str]
	mov	rsi, rbx
	call	_bit_die@PLT
.Lbit_decimal_func_end1:
	.size	_bit_str_dec_checked, .Lbit_decimal_func_end1-_bit_str_dec_checked
                                        # -- End function
	.type	.Lbit_decimal_.str,@object                  # @.str
	.section	.rodata.str1.1,"aMS",@progbits,1
.Lbit_decimal_.str:
	.asciz	"cannot convert string to dec"
	.size	.Lbit_decimal_.str, 29
.text


.section .note.GNU-stack,"",@progbits

# BEGIN GENERATED COMPILER CLI
	.text
	.globl	_bit_cli_tty                     # -- Begin function _bit_cli_tty
	.p2align	4
	.type	_bit_cli_tty,@function
_bit_cli_tty:                            # @_bit_cli_tty
# %bb.0:
	push	rax
	mov	edi, 1
	call	isatty@PLT
	xor	ecx, ecx
	test	eax, eax
	setne	cl
	mov	rax, rcx
	pop	rcx
	ret
L_bit_cli_0:
	.size	_bit_cli_tty, L_bit_cli_0-_bit_cli_tty
                                        # -- End function
	.globl	_bit_cli_notice                  # -- Begin function _bit_cli_notice
	.p2align	4
	.type	_bit_cli_notice,@function
_bit_cli_notice:                         # @_bit_cli_notice
# %bb.0:
	mov	rsi, rdi
	xor	eax, eax
	.p2align	4
L_bit_cli_1:                                # =>This Inner Loop Header: Depth=1
	mov	edx, eax
	inc	eax
	cmp	byte ptr [rsi + rdx], 0
	jne	L_bit_cli_1
# %bb.2:
	mov	edi, 2
	jmp	write@PLT                       # TAILCALL
L_bit_cli_2:
	.size	_bit_cli_notice, L_bit_cli_2-_bit_cli_notice
                                        # -- End function
	.globl	_bit_cli_self                    # -- Begin function _bit_cli_self
	.p2align	4
	.type	_bit_cli_self,@function
_bit_cli_self:                           # @_bit_cli_self
# %bb.0:
	push	rbx
	mov	edi, 65536
	call	malloc@PLT
	test	rax, rax
	je	L_bit_cli_3
# %bb.2:
	mov	byte ptr [rax], 0
	lea	rdi, [rip + L_bit_cli_15]
	mov	edx, 65535
	mov	rbx, rax
	mov	rsi, rax
	call	readlink@PLT
	test	rax, rax
	js	L_bit_cli_4
# %bb.4:
	mov	rcx, rax
	mov	rax, rbx
	mov	byte ptr [rbx + rcx], 0
	pop	rbx
	ret
L_bit_cli_3:
	xor	eax, eax
	pop	rbx
	ret
L_bit_cli_4:
	mov	rax, rbx
	mov	byte ptr [rbx], 0
	pop	rbx
	ret
L_bit_cli_5:
	.size	_bit_cli_self, L_bit_cli_5-_bit_cli_self
                                        # -- End function
	.globl	_bit_cli_background              # -- Begin function _bit_cli_background
	.p2align	4
	.type	_bit_cli_background,@function
_bit_cli_background:                     # @_bit_cli_background
# %bb.0:
	push	rbp
	push	r15
	push	r14
	push	rbx
	sub	rsp, 40
	mov	rbx, rsi
	mov	r14, rdi
	mov	rdi, rsi
	mov	esi, 193
	mov	edx, 384
	xor	eax, eax
	call	open@PLT
	mov	r15, -1
	test	eax, eax
	js	L_bit_cli_7
# %bb.1:
	mov	edi, eax
	call	close@PLT
	call	fork@PLT
	test	eax, eax
	js	L_bit_cli_6
# %bb.3:
	je	L_bit_cli_8
# %bb.11:
	mov	dword ptr [rsp], 0
	mov	rsi, rsp
	xor	r15d, r15d
	mov	edi, eax
	xor	edx, edx
	call	waitpid@PLT
	jmp	L_bit_cli_7
L_bit_cli_6:
	mov	rdi, rbx
	call	unlink@PLT
L_bit_cli_7:
	mov	rax, r15
	add	rsp, 40
	pop	rbx
	pop	r14
	pop	r15
	pop	rbp
	ret
L_bit_cli_8:
	call	setsid@PLT
	test	eax, eax
	jns	L_bit_cli_10
L_bit_cli_9:
	mov	edi, 1
	call	_exit@PLT
L_bit_cli_10:
	call	fork@PLT
	test	eax, eax
	jns	L_bit_cli_11
# %bb.14:
	mov	rdi, rbx
	call	unlink@PLT
	mov	edi, 1
	call	_exit@PLT
L_bit_cli_11:
	jne	L_bit_cli_13
# %bb.7:
	lea	rdi, [rip + L_bit_cli_16]
	mov	esi, 2
	xor	eax, eax
	call	open@PLT
	test	eax, eax
	js	L_bit_cli_9
# %bb.8:
	mov	ebp, eax
	mov	edi, eax
	xor	esi, esi
	call	dup2@PLT
	mov	edi, ebp
	mov	esi, 1
	call	dup2@PLT
	mov	edi, ebp
	mov	esi, 2
	call	dup2@PLT
	cmp	ebp, 3
	jl	L_bit_cli_12
# %bb.9:
	mov	edi, ebp
	call	close@PLT
L_bit_cli_12:
	mov	qword ptr [rsp], r14
	lea	rax, [rip + L_bit_cli_17]
	mov	qword ptr [rsp + 8], rax
	mov	qword ptr [rsp + 16], rbx
	mov	qword ptr [rsp + 24], 0
	mov	rsi, rsp
	mov	rdi, r14
	call	execv@PLT
	mov	rdi, rbx
	call	unlink@PLT
	mov	edi, 127
	call	_exit@PLT
L_bit_cli_13:
	xor	edi, edi
	call	_exit@PLT
L_bit_cli_14:
	.size	_bit_cli_background, L_bit_cli_14-_bit_cli_background
                                        # -- End function
	.type	L_bit_cli_15,@object                  # @.str
	.section	.rodata.str1.1,"aMS",@progbits,1
L_bit_cli_15:
	.asciz	"/proc/self/exe"
	.size	L_bit_cli_15, 15

	.type	L_bit_cli_16,@object                # @.str.1
L_bit_cli_16:
	.asciz	"/dev/null"
	.size	L_bit_cli_16, 10

	.type	L_bit_cli_17,@object                # @.str.2
L_bit_cli_17:
	.asciz	"--internal-update-check"
	.size	L_bit_cli_17, 24

.text
# END GENERATED COMPILER CLI
