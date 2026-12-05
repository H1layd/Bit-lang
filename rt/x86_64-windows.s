// ─────────── среда выполнения bit (Windows x64) ───────────
// Внутри bit всё по своему соглашению (rdi, rsi, rdx...), а соглашение Windows
// (rcx, rdx, r8, r9 + 32 байта «теневого» места) спрятано в обёртках _w_* и ядре.
.intel_syntax noprefix
.text

// ── обёртки libc: вход по-нашему (rdi,rsi,rdx,rcx), внутри — Windows ABI ──
_w_getentropy:
    sub rsp, 40
    xor ecx, ecx
    mov rdx, rdi
    mov r8d, esi
    mov r9d, 2
    call BCryptGenRandom
    add rsp, 40
    ret
_w_rename:
    sub rsp, 40
    mov rcx, rdi
    mov rdx, rsi
    // MOVEFILE_REPLACE_EXISTING
    mov r8d, 1
    call MoveFileExA
    test eax, eax
    jnz 1f
    call GetLastError
    mov dword ptr [rsp + 32], eax
    mov rcx, rdi
    mov rdx, rsi
    call strcmp
    test eax, eax
    jnz 2f
    mov rcx, rdi
    call GetFileAttributesA
    cmp eax, -1
    jne 1f
2:  mov eax, dword ptr [rsp + 32]
    // ERROR_NOT_SAME_DEVICE -> EXDEV
    mov ecx, 5
    mov edx, 18
    cmp eax, 17
    cmove ecx, edx
    mov dword ptr [rsp + 32], ecx
    call _errno
    mov ecx, dword ptr [rsp + 32]
    mov dword ptr [rax], ecx
    mov eax, -1
    add rsp, 40
    ret
1:  xor eax, eax
    add rsp, 40
    ret
_w_malloc:
    sub rsp, 40
    mov rcx, rdi
    call malloc
    add rsp, 40
    ret
_w_calloc:
    sub rsp, 40
    mov rcx, rdi
    mov rdx, rsi
    call calloc
    add rsp, 40
    ret
_w_realloc:
    sub rsp, 40
    mov rcx, rdi
    mov rdx, rsi
    call realloc
    add rsp, 40
    ret
_w_free:
    sub rsp, 40
    mov rcx, rdi
    call free
    add rsp, 40
    ret
_w_strlen:
    sub rsp, 40
    mov rcx, rdi
    call strlen
    add rsp, 40
    ret
_w_memcpy:
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call memcpy
    add rsp, 40
    ret
_w_qsort:
    mov r9, rcx
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call qsort
    add rsp, 40
    ret

// ── ядро ──
_bit_alloc:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov rcx, rdi
    call malloc
    add rsp, 32
    pop rbp
    test rax, rax
    jz _bit_oom
    ret

_bit_oom:
    and rsp, -16
    sub rsp, 32
    lea rcx, [rip + Lrt_oom]
    call puts
    mov ecx, 1
    call exit

_bit_signal_handler:                 # Windows console control callback
    cmp ecx, 0                       # CTRL_C_EVENT
    je 1f
    cmp ecx, 1                       # CTRL_BREAK_EVENT
    je 1f
    cmp ecx, 2                       # CTRL_CLOSE_EVENT
    je 2f
    xor eax, eax
    ret
1:  mov dword ptr [rip + Lrt_signalled], 1
    mov eax, 1
    ret
2:  mov dword ptr [rip + Lrt_signalled], 1
    # Returning from a close handler ends the process immediately. Keep this
    # handler alive while the main thread performs cleanup; Windows may still
    # terminate the process when its console-close timeout expires.
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
3:  mov ecx, 500
    call Sleep
    jmp 3b

_bit_signalled:
    xor eax, eax
    cmp dword ptr [rip + Lrt_signalled], 0
    setne al
    ret

_bit_signal_init:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    # Explicit opt-in also enables CTRL+C inherited as ignored from a parent.
    xor ecx, ecx
    xor edx, edx
    call SetConsoleCtrlHandler
    lea rcx, [rip + _bit_signal_handler]
    mov edx, 1
    call SetConsoleCtrlHandler
    test eax, eax
    jz 9f
    mov rsp, rbp
    pop rbp
    ret
9:  mov rsp, rbp
    pop rbp
    lea rdi, [rip + Lrt_esignal]
    xor esi, esi
    jmp _bit_die

_bit_rt_ensure:                      # подготовка ключа потока и замка строк
    cmp byte ptr [rip + Lrt_ready], 0
    jne 9f
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    call TlsAlloc
    mov [rip + Lrt_tkey], rax
    lea rcx, [rip + Lrt_slock]
    call InitializeCriticalSection
    mov byte ptr [rip + Lrt_ready], 1
    mov rsp, rbp
    pop rbp
9:  ret

_bit_lock:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    call _bit_rt_ensure
    lea rcx, [rip + Lrt_slock]
    call EnterCriticalSection
    mov rsp, rbp
    pop rbp
    ret

_bit_unlock:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    lea rcx, [rip + Lrt_slock]
    call LeaveCriticalSection
    mov rsp, rbp
    pop rbp
    ret

_bit_tstate:                         # → блок состояния этого потока
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    call _bit_rt_ensure
    mov rcx, [rip + Lrt_tkey]
    call TlsGetValue
    test rax, rax
    jnz 9f
    mov edi, 64
    call _bit_alloc
    mov rbx, rax
    xor ecx, ecx
1:  mov qword ptr [rbx + rcx*8], 0
    inc rcx
    cmp rcx, 8
    jl 1b
    mov rcx, [rip + Lrt_tkey]
    mov rdx, rbx
    call TlsSetValue
    mov rax, rbx
9:  lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    ret

_bit_recover_enter:                  # rdi = frame
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    and rsp, -16
    sub rsp, 32
    mov r12, rdi
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx]
    mov [r12 + 168], rax
    mov [rbx], r12
    mov rax, [rbx + 8]
    mov [r12 + 176], rax
    mov qword ptr [rbx + 32], 0
    mov rax, r12
    lea rsp, [rbp - 16]
    pop r12
    pop rbx
    pop rbp
    ret

_bit_recover_leave:
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx]
    mov rax, [rax + 168]
    mov [rbx], rax
    lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    ret

_bit_own_str:                        # rdi = запись со строкой и ссылкой на прежнюю
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    mov rbx, rdi
    call _bit_tstate
    mov rcx, [rax + 8]
    mov [rbx + 8], rcx
    mov [rax + 8], rbx
    lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    ret

_bit_own_mas:                        # rdi = запись со строкой и ссылкой на прежнюю
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    mov rbx, rdi
    call _bit_tstate
    mov rcx, [rax + 8]
    or rcx, 1
    mov [rbx + 8], rcx
    mov [rax + 8], rbx
    lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    ret

_bit_drop_owned:
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx + 8]
    mov rcx, [rax + 8]
    mov rdx, rcx
    and rcx, -2
    mov [rbx + 8], rcx
    mov rdi, [rax]
    lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    test rdx, 1
    jnz _bit_mas_release
    jmp _bit_drop_str

_bit_set_errcode:                    # rdi = код для этого потока
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    mov rbx, rdi
    call _bit_tstate
    mov [rax + 32], rbx
    lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    ret

_bit_term_errcode:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    call _bit_tstate
    mov rax, [rax + 32]
    mov rsp, rbp
    pop rbp
    ret

_bit_term_error:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    and rsp, -16
    sub rsp, 32
    call _bit_tstate
    mov rbx, [rax + 16]
    test rbx, rbx
    jnz 1f
    mov edi, 1
    call _bit_alloc
    mov byte ptr [rax], 0
    jmp 2f
1:  mov rdi, rbx
    call _w_strlen
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
2:  lea rsp, [rbp - 16]
    pop r12
    pop rbx
    pop rbp
    ret

_bit_die:                            # rdi = сообщение, rsi = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    and rsp, -16
    sub rsp, 32
    mov r12, rdi
    mov r13, rsi
    call _bit_tstate
    mov rbx, rax
    mov rax, [rbx]
    test rax, rax
    jz 5f
    mov [rbx + 16], r12
    mov [rbx + 24], r13
    mov rcx, [rax + 168]
    mov [rbx], rcx
    mov r13, rax
1:  mov rcx, [rbx + 8]
    cmp rcx, [r13 + 176]
    je 2f
    call _bit_drop_owned
    jmp 1b
2:  mov rdi, r13
    mov esi, 1
    lea rsp, [rbp - 24]
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_longjmp
5:  mov r8, r12
    mov rdx, r13
    lea rcx, [rip + Lrt_die]
    call printf
    mov ecx, 1
    call exit

_bit_print:
    sub rsp, 40
    mov rcx, rdi
    call puts
    add rsp, 40
    ret

_bit_drop_str:
    jmp _bit_str_release

_bit_string_str:
    mov rax, rdi
    ret

_bit_dec_fixed:                       # rdi=биты dec, rsi=знаков после точки, rdx=строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    and rsp, -16
    sub rsp, 64
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test r12, r12
    js 9f
    cmp r12, 17
    jg 9f
    lea r8, [rsp + 32]
    mov byte ptr [r8], 37
    mov byte ptr [r8 + 1], 46
    mov rax, r12
    cmp rax, 10
    jl 1f
    mov byte ptr [r8 + 2], 49
    sub rax, 10
    add al, 48
    mov byte ptr [r8 + 3], al
    mov byte ptr [r8 + 4], 102
    mov byte ptr [r8 + 5], 0
    jmp 2f
1:  add al, 48
    mov byte ptr [r8 + 2], al
    mov byte ptr [r8 + 3], 102
    mov byte ptr [r8 + 4], 0
2:  mov edi, 512
    call _bit_alloc
    mov r14, rax
    mov rcx, rax
    mov edx, 512
    lea r8, [rsp + 32]
    mov r9, rbx
    movq xmm3, rbx
    mov eax, 1
    call snprintf
    mov rcx, r14
    call strlen
    mov rsi, rax
    mov rdi, r14
    call _bit_substr
    lea rsp, [rbp - 32]
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_efixed_places]
    mov rsi, r13
    lea rsp, [rbp - 32]
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_bool_str:
    lea rax, [rip + Lrt_true]
    test rdi, rdi
    jnz 1f
    lea rax, [rip + Lrt_false]
1:  ret

_bit_num_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 32
    mov r12, rdi
    mov edi, 32
    call _bit_alloc
    mov rbx, rax
    mov rcx, rax
    mov edx, 32
    lea r8, [rip + Lrt_lld]
    mov r9, r12
    call snprintf
    mov rax, rbx
    add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret

_bit_dec_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 32
    mov r12, rdi
    mov edi, 48
    call _bit_alloc
    mov rbx, rax
    mov rcx, rax
    mov edx, 48
    lea r8, [rip + Lrt_g]
    mov r9, r12
    movq xmm3, r12
    call snprintf
    mov rcx, rbx
    lea rdx, [rip + Lrt_decch]
    call strpbrk
    test rax, rax
    jnz 1f
    mov rcx, rbx
    lea rdx, [rip + Lrt_dot0]
    call strcat
1:  mov rax, rbx
    add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret

_bit_cat:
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
    mov rcx, rbx
    call strlen
    mov r13, rax
    mov rcx, r12
    call strlen
    mov r14, rax
    lea rdi, [r13 + r14 + 1]
    call _bit_alloc
    mov r15, rax
    mov rcx, r15
    mov rdx, rbx
    mov r8, r13
    call memcpy
    lea rcx, [r15 + r13]
    mov rdx, r12
    lea r8, [r14 + 1]
    call memcpy
    mov rax, r15
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_eq:
    sub rsp, 40
    mov rcx, rdi
    mov rdx, rsi
    call strcmp
    add rsp, 40
    test eax, eax
    sete al
    movzx eax, al
    ret

_bit_str_sz:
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

// ── сравнения для сортировки: вход по Windows ABI (rcx, rdx) — их зовёт qsort ──
_bit_cmp_num:
    mov rax, [rcx]
    mov r8, [rdx]
    cmp rax, r8
    setg al
    setl r8b
    movzx eax, al
    movzx r8d, r8b
    sub eax, r8d
    ret
_bit_cmp_dec:
    movsd xmm0, [rcx]
    movsd xmm1, [rdx]
    xor eax, eax
    xor r8d, r8d
    ucomisd xmm0, xmm1
    seta al
    ucomisd xmm1, xmm0
    seta r8b
    movzx r8d, r8b
    sub eax, r8d
    ret
_bit_strptr_cmp:
    mov rax, [rcx]
    mov rdx, [rdx]
    mov rcx, rax
    sub rsp, 40
    call strcmp
    add rsp, 40
    ret

// ── память компьютера (Windows API) ──
_bit_mem_total:
    push rbp
    mov rbp, rsp
    sub rsp, 96
    lea rcx, [rsp + 32]
    mov dword ptr [rsp + 32], 64
    call GlobalMemoryStatusEx
    mov rax, [rsp + 40]
    add rsp, 96
    pop rbp
    ret
_bit_mem_free:
    push rbp
    mov rbp, rsp
    sub rsp, 96
    lea rcx, [rsp + 32]
    mov dword ptr [rsp + 32], 64
    call GlobalMemoryStatusEx
    mov rax, [rsp + 48]
    add rsp, 96
    pop rbp
    ret
_bit_mem_used:
    push rbp
    mov rbp, rsp
    sub rsp, 96
    lea rcx, [rsp + 32]
    mov dword ptr [rsp + 32], 64
    call GlobalMemoryStatusEx
    mov rax, [rsp + 40]
    sub rax, [rsp + 48]
    add rsp, 96
    pop rbp
    ret

_w_fopen:
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call fopen
    add rsp, 40
    ret
_w_fclose:
    mov rcx, rdi
    sub rsp, 40
    call fclose
    add rsp, 40
    ret
_w_fread:
    mov r9, rcx
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call fread
    add rsp, 40
    ret
_w_fwrite:
    mov r9, rcx
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call fwrite
    add rsp, 40
    ret
_w_fseek:
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call fseek
    add rsp, 40
    ret
_w_ftell:
    mov rcx, rdi
    sub rsp, 40
    call ftell
    add rsp, 40
    ret
_w_fseeko:
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call _fseeki64
    add rsp, 40
    ret
_w_fdopen:
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call _fdopen
    add rsp, 40
    ret
_w_close:
    mov rcx, rdi
    sub rsp, 40
    call _close
    add rsp, 40
    ret
_w_ferror:
    mov rcx, rdi
    sub rsp, 40
    call ferror
    add rsp, 40
    ret
_w_fflush:
    mov rcx, rdi
    sub rsp, 40
    call fflush
    add rsp, 40
    ret
_w_fputs:
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call fputs
    add rsp, 40
    ret
_w_strrchr:
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call strrchr
    add rsp, 40
    ret
_w_mkstemp:
    mov rcx, rdi
    sub rsp, 40
    call mkstemp
    add rsp, 40
    ret
_w_strcmp:
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call strcmp
    add rsp, 40
    ret
_w_strtoll:
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call strtoll
    add rsp, 40
    ret
_w_strtod:
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call strtod
    add rsp, 40
    ret
_w_getenv:
    mov rcx, rdi
    sub rsp, 40
    call getenv
    add rsp, 40
    ret
_w_time:
    mov rcx, rdi
    sub rsp, 40
    call time
    add rsp, 40
    ret
_w_unlink:
    mov rcx, rdi
    sub rsp, 40
    call _unlink
    add rsp, 40
    ret
_w_rmdir:
    mov rcx, rdi
    sub rsp, 40
    call _rmdir
    add rsp, 40
    ret
_w_mkdir:
    mov rcx, rdi
    sub rsp, 40
    call _mkdir
    add rsp, 40
    ret
_w_popen:
    mov rdx, rsi
    mov rcx, rdi
    sub rsp, 40
    call _popen
    add rsp, 40
    ret
_w_pclose:
    mov rcx, rdi
    sub rsp, 40
    call _pclose
    add rsp, 40
    ret
_w_system:
    mov rcx, rdi
    sub rsp, 40
    call system
    add rsp, 40
    ret


_bit_os_clock:                      # monotonic milliseconds since boot
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    call GetTickCount64
    mov rsp, rbp
    pop rbp
    ret


_bit_remove_is_home:                // canonical target -> bool
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    lea rdi, [rip + Lrt_remove_profile]
    call _w_getenv
    test rax, rax
    jz 1f
    mov rsi, rax
    mov rdi, rbx
    call _bit_remove_same_home
    test rax, rax
    jnz 2f
1:  lea rdi, [rip + Lrt_remove_home]
    call _w_getenv
    test rax, rax
    jz 2f
    mov rsi, rax
    mov rdi, rbx
    call _bit_remove_same_home
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_remove_canonical:              // path -> owned resolved Windows path or 0
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 56
    mov rcx, rdi
    xor edx, edx
    mov r8d, 7
    xor r9d, r9d
    mov qword ptr [rsp + 32], 3
    mov qword ptr [rsp + 40], 0x02000000
    mov qword ptr [rsp + 48], 0
    call CreateFileA
    cmp rax, -1
    je 7f
    mov rbx, rax
    mov rcx, rax
    xor edx, edx
    xor r8d, r8d
    xor r9d, r9d
    call GetFinalPathNameByHandleA
    test eax, eax
    jz 6f
    lea r13d, [eax + 1]
    mov edi, r13d
    call _bit_alloc
    mov r12, rax
    mov rcx, rbx
    mov rdx, r12
    mov r8d, r13d
    xor r9d, r9d
    call GetFinalPathNameByHandleA
    test eax, eax
    jz 5f
    cmp eax, r13d
    jae 5f
    mov rcx, rbx
    call CloseHandle
    mov rax, r12
    jmp 8f
5:  mov rdi, r12
    call _w_free
6:  mov rcx, rbx
    call CloseHandle
7:  xor eax, eax
8:  add rsp, 56
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_remove_same_home:              // target, HOME value -> HOME equals/is inside target
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 48
    mov r14, rsi
    cmp byte ptr [rsi], 0
    je 7f
    call _bit_remove_canonical
    test rax, rax
    jz 7f
    mov rbx, rax
    mov rdi, r14
    call _bit_remove_canonical
    test rax, rax
    jz 6f
    mov r13, rax
    xor r12d, r12d
    mov rcx, rbx
    mov rdx, r13
    call lstrcmpiA
    test eax, eax
    sete r12b
    test r12d, r12d
    jnz 5f
    mov rdi, rbx
    call _w_strlen
    mov [rsp + 32], rax
    mov rdi, r13
    call _w_strlen
    cmp rax, [rsp + 32]
    jbe 5f
    mov rax, [rsp + 32]
    cmp byte ptr [rbx + rax - 1], 92
    je 1f
    cmp byte ptr [r13 + rax], 92
    jne 5f
1:  mov byte ptr [r13 + rax], 0
    mov rcx, rbx
    mov rdx, r13
    call lstrcmpiA
    test eax, eax
    sete r12b
5:  mov rdi, r13
    call _w_free
    mov rdi, rbx
    call _w_free
    mov rax, r12
    jmp 8f
6:  mov rdi, rbx
    call _w_free
7:  xor eax, eax
8:  add rsp, 48
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret


_bit_dir_remove_all:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 64
    mov r12, rsi
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov rbx, rax
    mov rdi, rax
    call _w_strlen
    test rax, rax
    jz 8f
1:  cmp rax, 1
    jbe 2f
    cmp rax, 3
    jne 12f
    cmp byte ptr [rbx + 1], 58
    je 2f
12: mov cl, byte ptr [rbx + rax - 1]
    cmp cl, 47
    je 11f
    cmp cl, 92
    jne 2f
11: dec rax
    mov byte ptr [rbx + rax], 0
    jmp 1b
2:  cmp byte ptr [rbx + rax - 1], 58
    je 8f
    cmp byte ptr [rbx + rax - 1], 46
    je 8f
    cmp byte ptr [rbx + rax - 1], 32
    je 8f
    cmp byte ptr [rbx], 92
    jne 24f
    cmp byte ptr [rbx + 1], 92
    jne 24f
    cmp byte ptr [rbx + 2], 63
    je 8f
    cmp byte ptr [rbx + 2], 46
    je 8f
24:
    mov rcx, rbx
    mov rdx, rbx
31: mov al, [rcx]
    test al, al
    jz 32f
    cmp al, 47
    je 33f
    cmp al, 92
    jne 34f
33: lea rdx, [rcx + 1]
34: inc rcx
    jmp 31b
32: cmp byte ptr [rdx], 46
    jne 35f
    cmp byte ptr [rdx + 1], 0
    je 8f
    cmp byte ptr [rdx + 1], 46
    jne 35f
    cmp byte ptr [rdx + 2], 0
    je 8f
35: mov rcx, rbx
    xor edx, edx
    xor r8d, r8d
    xor r9d, r9d
    call GetFullPathNameA
    test eax, eax
    jz 9f
    mov [rsp + 40], eax
    mov edi, eax
    call _bit_alloc
    mov r13, rax
    mov rcx, rbx
    mov edx, [rsp + 40]
    mov r8, r13
    lea r9, [rsp + 32]
    call GetFullPathNameA
    test eax, eax
    jz 7f
    cmp eax, [rsp + 40]
    jae 7f
    cmp qword ptr [rsp + 32], 0
    je 6f
    cmp byte ptr [r13], 92
    jne 3f
    cmp byte ptr [r13 + 1], 92
    jne 3f
    lea rcx, [r13 + 2]
    xor edx, edx
21: mov al, [rcx]
    test al, al
    jz 22f
    cmp al, 92
    jne 23f
    inc edx
23: inc rcx
    jmp 21b
22: cmp edx, 2
    jb 6f
3:  mov rdi, r13
    call _bit_remove_is_home
    test rax, rax
    jnz 36f
    mov rdi, r13
    mov esi, 1
    call _bit_win_remove_tree
    mov r14, rax
    mov rdi, r13
    call _w_free
    mov rdi, rbx
    call _w_free
    test r14, r14
    jnz 10f
    add rsp, 64
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
6:  mov rdi, r13
    call _w_free
    jmp 8f
7:  mov rdi, r13
    call _w_free
9:  lea rdi, [rip + Lrt_ermtree]
    mov rsi, rbx
    mov rdx, r12
    call _bit_remove_error
10: lea rdi, [rip + Lrt_ermtree]
    mov rsi, r14
    mov rdx, r12
    call _bit_remove_error
36: mov rdi, r13
    call _w_free
    lea rdi, [rip + Lrt_ermhome]
    mov rsi, rbx
    mov rdx, r12
    call _bit_remove_error
8:  lea rdi, [rip + Lrt_ermroot]
    mov rsi, rbx
    mov rdx, r12
    call _bit_remove_error

_bit_win_remove_tree:               // path, require directory -> 0/owned error path
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 408
    mov rbx, rdi
    mov [rsp + 392], rsi
    mov qword ptr [rsp + 400], 0
    mov rcx, rdi
    xor edx, edx
    mov r8d, 3
    xor r9d, r9d
    mov qword ptr [rsp + 32], 3
    mov qword ptr [rsp + 40], 0x02200000
    mov qword ptr [rsp + 48], 0
    call CreateFileA
    cmp rax, -1
    je 9f
    mov r12, rax
    mov rcx, r12
    lea rdx, [rsp + 64]
    call GetFileInformationByHandle
    test eax, eax
    jz 8f
    mov r13d, [rsp + 64]
    cmp qword ptr [rsp + 392], 0
    je 1f
    test r13d, 16
    jz 8f
1:  test r13d, 16
    jz 6f
    test r13d, 0x400
    jnz 6f
    mov rdi, rbx
    lea rsi, [rip + Lrt_star]
    call _bit_cat
    mov r15, rax
    mov rcx, rax
    lea rdx, [rsp + 64]
    call FindFirstFileA
    mov r14, rax
    mov rdi, r15
    call _w_free
    cmp r14, -1
    je 8f
2:  lea rsi, [rsp + 108]
    cmp byte ptr [rsi], 46
    jne 3f
    cmp byte ptr [rsi + 1], 0
    je 4f
    cmp byte ptr [rsi + 1], 46
    jne 3f
    cmp byte ptr [rsi + 2], 0
    je 4f
3:  mov rdi, rbx
    lea rsi, [rip + Lrt_slash]
    call _bit_cat
    mov r15, rax
    mov rdi, rax
    lea rsi, [rsp + 108]
    call _bit_cat
    mov [rsp + 384], rax
    mov rdi, r15
    call _w_free
    mov rdi, [rsp + 384]
    xor esi, esi
    call _bit_win_remove_tree
    mov r15, rax
    mov rdi, [rsp + 384]
    call _w_free
    test r15, r15
    jnz 11f
4:  mov rcx, r14
    lea rdx, [rsp + 64]
    call FindNextFileA
    test eax, eax
    jnz 2b
    call GetLastError
    cmp eax, 18
    jne 7f
    mov rcx, r14
    call FindClose
6:  mov rcx, r12
    call CloseHandle
    mov rcx, rbx
    test r13d, 16
    jz 61f
    call RemoveDirectoryA
    jmp 62f
61: call DeleteFileA
62: test eax, eax
    jz 9f
    xor eax, eax
    jmp 10f
11: mov [rsp + 400], r15
7:  mov rcx, r14
    call FindClose
8:  mov rcx, r12
    call CloseHandle
9:  mov rax, [rsp + 400]
    test rax, rax
    jnz 10f
    mov rdi, rbx
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
10: add rsp, 408
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret




_bit_follow_file_info:              // FileInfo pointer -> pointer/0, only for reparse-point files
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 120
    mov rbx, rdi
    mov rcx, [rdi]
    xor edx, edx
    mov r8d, 7
    xor r9d, r9d
    mov qword ptr [rsp + 32], 3
    mov qword ptr [rsp + 40], 0x02000000
    mov qword ptr [rsp + 48], 0
    call CreateFileA
    cmp rax, -1
    je 8f
    mov r12, rax
    mov rcx, rax
    lea rdx, [rsp + 64]
    call GetFileInformationByHandle
    test eax, eax
    jz 7f
    test dword ptr [rsp + 64], 16
    jnz 7f
    mov eax, [rsp + 96]
    shl rax, 32
    mov edx, [rsp + 100]
    or rax, rdx
    mov [rbx + 8], rax
    mov rax, [rsp + 84]
    xor edx, edx
    mov rcx, 10000000
    div rcx
    mov rcx, 11644473600
    sub rax, rcx
    mov [rbx + 16], rax
    mov rcx, r12
    call CloseHandle
    mov rax, rbx
    jmp 9f
7:  mov rcx, r12
    call CloseHandle
8:  xor eax, eax
9:  add rsp, 120
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_path_info:                     // path, source line -> unmanaged FileInfo
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov [rsp], rdi
    mov qword ptr [rsp + 24], 1
    mov rdi, rsp
    call _bit_follow_file_info
    test rax, rax
    jz 9f
    mov edi, 32
    call _bit_alloc
    mov rcx, [rsp]
    mov [rax], rcx
    mov rcx, [rsp + 8]
    mov [rax + 8], rcx
    mov rcx, [rsp + 16]
    mov [rax + 16], rcx
    mov rcx, [rsp + 24]
    mov [rax + 24], rcx
    add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_info_cmp:                     // qsort callback uses Win64 ABI
    mov rcx, [rcx]
    mov rdx, [rdx]
    mov rcx, [rcx]
    mov rdx, [rdx]
    sub rsp, 40
    call strcmp
    add rsp, 40
    ret

_bit_dir_entries_info:              // path, line -> sorted entries, metadata from enumeration
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 376
    mov rbx, rdi
    mov r12, rsi
    lea rsi, [rip + Lrt_star]
    call _bit_cat
    mov [rsp + 352], rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    mov rcx, [rsp + 352]
    lea rdx, [rsp + 32]
    call FindFirstFileA
    cmp rax, -1
    je 9f
    mov r13, rax
1:  lea rdi, [rsp + 76]
    cmp byte ptr [rdi], 46
    jne 2f
    cmp byte ptr [rdi + 1], 0
    je 5f
    cmp byte ptr [rdi + 1], 46
    jne 2f
    cmp byte ptr [rdi + 2], 0
    je 5f
2:  mov eax, [rsp + 32]
    and eax, 0x410
    cmp eax, 0x410
    je 5f
    mov rdi, rbx
    lea rsi, [rip + Lrt_slash]
    call _bit_cat
    mov [rsp + 360], rax
    mov rdi, rax
    lea rsi, [rsp + 76]
    call _bit_cat
    mov r15, rax
    mov rdi, [rsp + 360]
    call _w_free
    mov edi, 32
    call _bit_alloc
    mov [rsp + 360], rax
    mov [rax], r15
    mov edx, [rsp + 60]
    shl rdx, 32
    mov ecx, [rsp + 64]
    or rdx, rcx
    mov [rax + 8], rdx
    mov rax, [rsp + 52]
    xor edx, edx
    mov rcx, 10000000
    div rcx
    mov rcx, 11644473600
    sub rax, rcx
    mov r15, [rsp + 360]
    mov [r15 + 16], rax
    mov eax, 1
    test dword ptr [rsp + 32], 16
    jz 3f
    mov eax, 2
3:  mov [r15 + 24], rax
    test dword ptr [rsp + 32], 0x400
    jz 4f
    mov rdi, r15
    call _bit_follow_file_info
    test rax, rax
    jnz 4f
    mov rdi, [r15]
    call _w_free
    mov rdi, r15
    call _w_free
    jmp 5f
4:  mov rdi, r14
    mov rsi, r15
    mov rdx, r12
    call _bit_mas_add
5:  mov rcx, r13
    lea rdx, [rsp + 32]
    call FindNextFileA
    test eax, eax
    jnz 1b
    call GetLastError
    cmp eax, 18
    jne 8f
    mov rcx, r13
    call FindClose
    mov rdi, [rsp + 352]
    call _w_free
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov edx, 8
    lea rcx, [rip + _bit_info_cmp]
    call _w_qsort
    mov rax, r14
    add rsp, 376
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov rcx, r13
    call FindClose
9:  mov rdi, [rsp + 352]
    call _w_free
    lea rdi, [rip + Lrt_edir]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_walk_info_into:                // path, output array, line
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
    mov rsi, rdx
    call _bit_dir_entries_info
    mov r14, rax
    xor r15d, r15d
1:  cmp r15, [r14 + 8]
    jge 5f
    mov rax, [r14]
    mov rbx, [rax + r15*8]
    cmp qword ptr [rbx + 24], 2
    jne 2f
    mov rdi, [rbx]
    mov rsi, r12
    mov rdx, r13
    call _bit_walk_info_into
    mov rdi, [rbx]
    call _w_free
    mov rdi, rbx
    call _w_free
    jmp 4f
2:  mov rdi, r12
    mov rsi, rbx
    mov rdx, r13
    call _bit_mas_add
4:  inc r15
    jmp 1b
5:  mov rdi, [r14]
    call _w_free
    mov rdi, r14
    call _w_free
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret


_bit_read_only_get:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov rcx, rdi
    call GetFileAttributesA
    cmp eax, -1
    je 9f
    and eax, 1
    add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_epermread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_read_only_set:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rcx, rdi
    call GetFileAttributesA
    cmp eax, -1
    je 9f
    test r12, r12
    jz 1f
    and eax, -129
    or eax, 1
    jmp 2f
1:  and eax, -2
    jnz 2f
    mov eax, 128
2:  mov rcx, rbx
    mov edx, eax
    call SetFileAttributesA
    test eax, eax
    jz 9f
    add rsp, 40
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_epermwrite]
    mov rsi, rbx
    mov rdx, r13
    call _bit_errpath

// system()/pclose() return the exit code itself on Windows, not a POSIX wait status.
_bit_wstatus:
    mov eax, edi
    cmp eax, -1
    jne 1f
    mov eax, 127
1:  mov [rip + Lrt_status], rax
    ret

_bit_term_folder:                   // rdi = строка программы → новая строка с текущей папкой
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 48
    mov rbx, rdi
    xor ecx, ecx
    xor edx, edx
    call GetCurrentDirectoryA
    test eax, eax
    jz 9f
    mov [rsp + 32], eax
    mov edi, eax
    call _bit_alloc
    mov r12, rax
    mov ecx, [rsp + 32]
    mov rdx, r12
    call GetCurrentDirectoryA
    test eax, eax
    jz 8f
    cmp eax, [rsp + 32]
    jae 8f
    mov rax, r12
    add rsp, 48
    pop r12
    pop rbx
    pop rbp
    ret
8:  mov rcx, r12
    call free
9:  lea rdi, [rip + Lrt_ecwd]
    mov rsi, rbx
    call _bit_die

_bit_term_go:                       // rdi = путь, rsi = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov rcx, rdi
    call SetCurrentDirectoryA
    test eax, eax
    jz 9f
    add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ego]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_env_set:                       // rdi = имя, rsi = значение, rdx = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp byte ptr [rbx], 0
    je 9f
    mov rax, rbx
1:  movzx ecx, byte ptr [rax]
    test ecx, ecx
    jz 2f
    cmp ecx, 61
    je 9f
    inc rax
    jmp 1b
2:  mov rcx, rbx
    mov rdx, r12
    call _putenv_s
    test eax, eax
    jnz 9f
    mov rcx, rbx
    mov rdx, r12
    call SetEnvironmentVariableA
    test eax, eax
    jz 9f
    add rsp, 40
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eenv]
    mov rsi, rbx
    mov rdx, r13
    call _bit_errpath

// ── запуск: консоль в UTF-8, как терминал macOS и Linux; при выходе вернуть как было ──
_bit_win_init:
    sub rsp, 40
    call GetConsoleOutputCP
    mov [rip + Lrt_oldocp], rax
    call GetConsoleCP
    mov [rip + Lrt_oldicp], rax
    mov ecx, 65001
    call SetConsoleOutputCP
    mov ecx, 65001
    call SetConsoleCP
    lea rcx, [rip + _bit_win_restore]
    call atexit
    add rsp, 40
    ret
_bit_win_restore:
    sub rsp, 40
    mov rcx, [rip + Lrt_oldocp]
    test ecx, ecx
    jz 1f
    call SetConsoleOutputCP
    mov rcx, [rip + Lrt_oldicp]
    call SetConsoleCP
1:  add rsp, 40
    ret

// ── манифест: системные вызовы *A (пути, команды, аргументы) понимают UTF-8 ──
.section .rsrc,"dr"
.p2align 2
Lrsrc_root:
    .long 0, 0
    .short 0, 0, 0, 1
    .long 24, 0x80000000 + (Lrsrc_name - Lrsrc_root)
Lrsrc_name:
    .long 0, 0
    .short 0, 0, 0, 1
    .long 1, 0x80000000 + (Lrsrc_lang - Lrsrc_root)
Lrsrc_lang:
    .long 0, 0
    .short 0, 0, 0, 1
    .long 0x409, Lrsrc_data - Lrsrc_root
Lrsrc_data:
    .rva Lrsrc_manifest
    .long Lrsrc_end - Lrsrc_manifest
    .long 0, 0
Lrsrc_manifest:
    .ascii "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    .ascii "<assembly manifestVersion=\"1.0\" xmlns=\"urn:schemas-microsoft-com:asm.v1\">\n"
    .ascii "<application xmlns=\"urn:schemas-microsoft-com:asm.v3\"><windowsSettings>\n"
    .ascii "<activeCodePage xmlns=\"http://schemas.microsoft.com/SMI/2019/WindowsSettings\">UTF-8</activeCodePage>\n"
    .ascii "</windowsSettings></application>\n"
    .ascii "</assembly>\n"
Lrsrc_end:
.text

// ── ещё обёртки libc (без аргументов / особые) ──
_w_getchar:
    sub rsp, 40
    call getchar
    add rsp, 40
    ret
_w_errno:
    sub rsp, 40
    call _errno
    add rsp, 40
    ret
_w_gethostname:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call _bit_wsa_init
    mov rcx, rbx
    mov rdx, r12
    sub rsp, 32
    call gethostname
    add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret

// ── чтение строки из консоли (через getchar, без POSIX getline) ──
_bit_readline:                      // rdi = строка программы → введённый текст
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov r14, rdi
    xor edi, edi
    call _w_fflush
    mov edi, 16
    call _bit_alloc
    mov rbx, rax
    mov r12, 16
    xor r13, r13
1:  call _w_getchar
    cmp eax, -1
    je 8f
    cmp eax, 13
    je 1b
    cmp eax, 10
    je 3f
    mov r15d, eax
    lea rax, [r13 + 1]
    cmp rax, r12
    jb 2f
    shl r12, 1
    mov rdi, rbx
    mov rsi, r12
    call _w_realloc
    test rax, rax
    jz _bit_oom
    mov rbx, rax
2:  mov byte ptr [rbx + r13], r15b
    inc r13
    jmp 1b
3:  mov byte ptr [rbx + r13], 0
    mov rax, rbx
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  test r13, r13
    jnz 3b
    lea rdi, [rip + Lrt_eof]
    mov rsi, r14
    call _bit_die

// ── тип пути: 0 нет, 1 файл, 2 папка (через GetFileAttributes) ──
_bit_kind:                          // rdi = путь → 0/1/2
    sub rsp, 40
    mov rcx, rdi
    call GetFileAttributesA
    add rsp, 40
    cmp eax, -1
    je 0f
    test eax, 16
    jnz 2f
    mov eax, 1
    ret
2:  mov eax, 2
    ret
0:  xor eax, eax
    ret

// ── как _bit_kind, но ссылка/точка соединения — 3: обход по ней не заходит ──
_bit_lkind:                         // rdi = путь → 0/1/2/3
    sub rsp, 40
    mov rcx, rdi
    call GetFileAttributesA
    add rsp, 40
    cmp eax, -1
    je 0f
    test eax, 0x400
    jnz 3f
    test eax, 16
    jnz 2f
    mov eax, 1
    ret
2:  mov eax, 2
    ret
3:  mov eax, 3
    ret
0:  xor eax, eax
    ret

// ── время изменения файла (GetFileAttributesEx, FILETIME → секунды с 1970) ──
_bit_file_mtime:                    // rdi = путь, rsi = строка → секунды
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 112
    mov rbx, rdi
    mov r12, rsi
    mov rcx, rdi
    xor edx, edx
    lea r8, [rsp + 32]
    call GetFileAttributesExA
    test eax, eax
    jz 9f
    test dword ptr [rsp + 32], 0x400
    jz 1f
    mov [rsp + 80], rbx
    lea rdi, [rsp + 80]
    call _bit_follow_file_info
    test rax, rax
    jz 9f
    mov rax, [rsp + 96]
    jmp 2f
1:  mov rax, qword ptr [rsp + 52]
    xor edx, edx
    mov rcx, 10000000
    div rcx
    mov rcx, 11644473600
    sub rax, rcx
2:  add rsp, 112
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

// ── список папки (через FindFirstFile/FindNextFile) ──
_bit_dir_list:                      // rdi = путь, rsi = строка → mas имён по алфавиту
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 360
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rbx
    lea rsi, [rip + Lrt_star]
    call _bit_cat
    mov r15, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    lea rdx, [rsp]
    mov rcx, r15
    sub rsp, 32
    call FindFirstFileA
    add rsp, 32
    cmp rax, -1
    je 9f
    mov r13, rax
1:  lea rdi, [rsp + 44]
    cmp byte ptr [rdi], 46
    jne 2f
    movzx eax, byte ptr [rdi + 1]
    test eax, eax
    jz 5f
    cmp eax, 46
    jne 2f
    cmp byte ptr [rdi + 2], 0
    je 5f
2:  lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov rdi, r14
    mov rsi, rax
    mov rdx, r12
    call _bit_mas_add
5:  lea rdx, [rsp]
    mov rcx, r13
    sub rsp, 32
    call FindNextFileA
    add rsp, 32
    test eax, eax
    jnz 1b
    mov rcx, r13
    sub rsp, 32
    call FindClose
    add rsp, 32
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov rdx, 8
    lea rcx, [rip + _bit_strptr_cmp]
    call _w_qsort
    mov rax, r14
    add rsp, 360
    pop r15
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

// ── число ядер (через GetSystemInfo) ──
_bit_os_cpus:                       // rdi = строка (не нужна) → число ядер
    sub rsp, 88
    lea rcx, [rsp + 32]
    call GetSystemInfo
    mov eax, dword ptr [rsp + 64]
    add rsp, 88
    ret

// ── терминал/процесс (Windows) ──
_bit_clear:                         // очистить экран (ANSI)
    push rbp
    mov rbp, rsp
    sub rsp, 32
    lea rcx, [rip + Lrt_cls]
    call printf
    add rsp, 32
    xor edi, edi
    call _w_fflush
    pop rbp
    ret

_bit_term_write:                    // rdi = строка → терминал без перевода строки, со сбросом буфера
    push rbp
    mov rbp, rsp
    sub rsp, 32
    lea rcx, [rip + Lrt_fmt_s]
    mov rdx, rdi
    call printf
    add rsp, 32
    xor edi, edi
    call _w_fflush
    pop rbp
    ret

_bit_wait:                          // rdi = миллисекунды
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    xor edi, edi
    call _w_fflush
    mov rcx, rbx
    sub rsp, 32
    call Sleep
    add rsp, 32
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_exit:                          // rdi = код выхода
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    xor edi, edi
    call _w_fflush
    mov rcx, rbx
    sub rsp, 32
    call exit

_bit_eof:                           // → 1 если ввод закончился
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    xor edi, edi
    call _w_fflush
    call _w_getchar
    cmp eax, -1
    je 1f
    mov ebx, eax
    xor ecx, ecx
    sub rsp, 32
    call __acrt_iob_func
    add rsp, 32
    mov rdx, rax
    mov ecx, ebx
    sub rsp, 32
    call ungetc
    add rsp, 32
    xor eax, eax
    jmp 2f
1:  mov eax, 1
2:  add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_self_pid:                      // → pid текущего процесса
    sub rsp, 40
    call GetCurrentProcessId
    add rsp, 40
    mov eax, eax
    ret

// ── аргументы для _spawnvp: CRT склеивает их через пробел без кавычек, поэтому
//    каждый аргумент берём в кавычки сами — по правилам разбора командной строки MSVC ──
_bit_win_quote:                     // rdi = аргумент → rax = он же или копия в кавычках
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    xor ecx, ecx
    xor r8d, r8d
1:  movzx eax, byte ptr [rbx + rcx]
    test al, al
    jz 2f
    cmp al, 32
    je 11f
    cmp al, 9
    je 11f
    cmp al, 10
    je 11f
    cmp al, 11
    je 11f
    cmp al, 34
    jne 12f
11: mov r8d, 1
12: inc rcx
    jmp 1b
2:  test rcx, rcx
    jnz 21f
    mov r8d, 1
21: test r8d, r8d
    jnz 3f
    mov rax, rbx
    jmp 9f
3:  mov r12, rcx
    lea rdi, [rcx*2 + 3]
    call _bit_alloc
    mov r13, rax
    mov r14, rax
    mov byte ptr [r14], 34
    inc r14
    xor ecx, ecx
    xor edx, edx
4:  movzx eax, byte ptr [rbx + rcx]
    test al, al
    jz 6f
    cmp al, 92
    jne 41f
    inc rdx
    inc rcx
    jmp 4b
41: cmp al, 34
    jne 43f
    lea r8, [rdx*2 + 1]
42: test r8, r8
    jz 421f
    mov byte ptr [r14], 92
    inc r14
    dec r8
    jmp 42b
421: mov byte ptr [r14], 34
    inc r14
    xor edx, edx
    inc rcx
    jmp 4b
43: mov r8, rdx
44: test r8, r8
    jz 441f
    mov byte ptr [r14], 92
    inc r14
    dec r8
    jmp 44b
441: mov byte ptr [r14], al
    inc r14
    xor edx, edx
    inc rcx
    jmp 4b
6:  lea r8, [rdx*2]
61: test r8, r8
    jz 62f
    mov byte ptr [r14], 92
    inc r14
    dec r8
    jmp 61b
62: mov byte ptr [r14], 34
    mov byte ptr [r14 + 1], 0
    mov rax, r13
9:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_win_quote_argv:                // rdi = argv → rax = новый argv, каждый аргумент в кавычках
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    xor r12d, r12d
1:  cmp qword ptr [rbx + r12*8], 0
    je 2f
    inc r12
    jmp 1b
2:  lea rdi, [r12*8 + 8]
    call _bit_alloc
    mov r13, rax
    xor r14d, r14d
3:  cmp r14, r12
    jge 4f
    mov rdi, [rbx + r14*8]
    call _bit_win_quote
    mov [r13 + r14*8], rax
    inc r14
    jmp 3b
4:  mov qword ptr [r13 + r12*8], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_win_drain:                     // edi = fd, rsi = буфер (ptr, len, cap) → читает до конца и закрывает
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov ebx, edi
    mov r12, rsi
1:  mov rax, [r12 + 8]
    lea rax, [rax + 1]
    cmp rax, [r12 + 16]
    jb 2f
    mov rsi, [r12 + 16]
    shl rsi, 1
    js 4f
    mov [r12 + 16], rsi
    mov rdi, [r12]
    call _w_realloc
    test rax, rax
    jz 4f
    mov [r12], rax
2:  mov ecx, ebx
    mov rdx, [r12]
    add rdx, [r12 + 8]
    mov r8, [r12 + 16]
    sub r8, [r12 + 8]
    dec r8
    mov eax, 65536
    cmp r8, rax
    cmova r8, rax
    sub rsp, 32
    call _read
    add rsp, 32
    test eax, eax
    js 6f
    jz 3f
    movsxd rax, eax
    add [r12 + 8], rax
    jmp 1b
6:  call _w_errno
    cmp dword ptr [rax], 32
    jne 4f
3:  xor r13d, r13d
    jmp 5f
4:  mov r13d, 1
5:  mov ecx, ebx
    sub rsp, 32
    call _close
    add rsp, 32
    mov eax, r13d
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_win_reader:                    // Windows thread entry: fd and buffer pointer.
    push rdi
    push rsi
    sub rsp, 8
    mov edi, [rcx]
    mov rsi, [rcx + 8]
    call _bit_win_drain
    add rsp, 8
    pop rsi
    pop rdi
    ret

_bit_win_reader_start:              // rdi = context -> thread handle (0 on failure)
    sub rsp, 56
    xor ecx, ecx
    xor edx, edx
    lea r8, [rip + _bit_win_reader]
    mov r9, rdi
    mov qword ptr [rsp + 32], 0
    mov qword ptr [rsp + 40], 0
    call _beginthreadex
    add rsp, 56
    ret

_bit_win_reader_join:               // rdi = handle -> 0 on success, 1 on error
    push rbx
    sub rsp, 48
    mov rbx, rdi
    mov rcx, rbx
    mov edx, -1
    call WaitForSingleObject
    mov dword ptr [rsp + 32], 1
    test eax, eax
    jne 1f
    mov rcx, rbx
    lea rdx, [rsp + 32]
    call GetExitCodeThread
    test eax, eax
    jnz 1f
    mov dword ptr [rsp + 32], 1
1:  mov rcx, rbx
    call CloseHandle
    mov eax, [rsp + 32]
    add rsp, 48
    pop rbx
    ret

_bit_win_finish:                    // rdi = буфер → строка (без последнего перевода строки \r\n)
    mov rax, [rdi + 8]
    mov rdx, [rdi]
    test rax, rax
    jz 1f
    cmp byte ptr [rdx + rax - 1], 10
    jne 1f
    dec rax
    test rax, rax
    jz 1f
    cmp byte ptr [rdx + rax - 1], 13
    jne 1f
    dec rax
1:  mov byte ptr [rdx + rax], 0
    mov rax, rdx
    ret

// mas >> run: каналы с _O_NOINHERIT, чтобы ребёнок не унаследовал наш конец stdin
// (иначе он не увидит конец входа); наследуются только копии на 0/1/2.
// Both readers drain their pipes while the main thread writes stdin.
_bit_exec:                          // rdi = mas строк, rsi = stdin (или 0), rdx = строка → stdout
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 168
    mov r12, rsi
    mov r13, rdx
    cmp qword ptr [rdi + 8], 0
    je 99f
    call _bit_mas_argv
    mov [rsp + 104], rax
    mov rdi, rax
    call _bit_win_quote_argv
    mov rbx, rax
    xor ecx, ecx
    sub rsp, 32
    call fflush
    add rsp, 32
    lea rcx, [rsp]
    mov edx, 1048576
    mov r8d, 0x8080
    sub rsp, 32
    call _pipe
    add rsp, 32
    test eax, eax
    js 99f
    lea rcx, [rsp + 8]
    mov edx, 1048576
    mov r8d, 0x8080
    sub rsp, 32
    call _pipe
    add rsp, 32
    test eax, eax
    js 99f
    test r12, r12
    jz 1f
    lea rcx, [rsp + 16]
    mov edx, 1048576
    mov r8d, 0x8080
    sub rsp, 32
    call _pipe
    add rsp, 32
    test eax, eax
    js 99f
    xor ecx, ecx
    sub rsp, 32
    call _dup
    add rsp, 32
    mov dword ptr [rsp + 24], eax
    mov ecx, dword ptr [rsp + 16]
    xor edx, edx
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 16]
    sub rsp, 32
    call _close
    add rsp, 32
1:  mov ecx, 1
    sub rsp, 32
    call _dup
    add rsp, 32
    mov dword ptr [rsp + 28], eax
    mov ecx, 2
    sub rsp, 32
    call _dup
    add rsp, 32
    mov dword ptr [rsp + 32], eax
    mov ecx, dword ptr [rsp + 4]
    mov edx, 1
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 12]
    mov edx, 2
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 4]
    sub rsp, 32
    call _close
    add rsp, 32
    mov ecx, dword ptr [rsp + 12]
    sub rsp, 32
    call _close
    add rsp, 32
    mov ecx, 1
    mov rax, [rsp + 104]
    mov rdx, [rax]
    mov r8, rbx
    sub rsp, 32
    call _spawnvp
    add rsp, 32
    mov [rsp + 40], rax
    mov rdi, rbx
    call _w_free
    mov rdi, [rsp + 104]
    call _w_free
    mov ecx, dword ptr [rsp + 28]
    mov edx, 1
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 28]
    sub rsp, 32
    call _close
    add rsp, 32
    mov ecx, dword ptr [rsp + 32]
    mov edx, 2
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 32]
    sub rsp, 32
    call _close
    add rsp, 32
    test r12, r12
    jz 2f
    mov ecx, dword ptr [rsp + 24]
    xor edx, edx
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 24]
    sub rsp, 32
    call _close
    add rsp, 32
2:  cmp qword ptr [rsp + 40], -1
    jne 3f
    mov ecx, dword ptr [rsp]
    sub rsp, 32
    call _close
    add rsp, 32
    mov ecx, dword ptr [rsp + 8]
    sub rsp, 32
    call _close
    add rsp, 32
    test r12, r12
    jz 21f
    mov ecx, dword ptr [rsp + 20]
    sub rsp, 32
    call _close
    add rsp, 32
21: mov qword ptr [rip + Lrt_status], 127
    mov rdi, [rip + Lrt_stderr]
    call _w_free
    mov edi, 1
    call _bit_alloc
    mov byte ptr [rax], 0
    mov [rip + Lrt_stderr], rax
    mov edi, 1
    call _bit_alloc
    mov byte ptr [rax], 0
    jmp 98f
3:  mov qword ptr [rsp + 48], 0
    mov qword ptr [rsp + 72], 0
    mov qword ptr [rsp + 144], 0
    mov qword ptr [rsp + 152], 0
    mov edi, 4096
    call _w_malloc
    test rax, rax
    jz 95f
    mov [rsp + 48], rax
    mov qword ptr [rsp + 56], 0
    mov qword ptr [rsp + 64], 4096
    mov edi, 4096
    call _w_malloc
    test rax, rax
    jz 95f
    mov [rsp + 72], rax
    mov qword ptr [rsp + 80], 0
    mov qword ptr [rsp + 88], 4096
    mov eax, [rsp]
    mov [rsp + 112], eax
    lea rax, [rsp + 48]
    mov [rsp + 120], rax
    mov eax, [rsp + 8]
    mov [rsp + 128], eax
    lea rax, [rsp + 72]
    mov [rsp + 136], rax
    lea rdi, [rsp + 112]
    call _bit_win_reader_start
    mov [rsp + 144], rax
    test rax, rax
    jz 95f
    lea rdi, [rsp + 128]
    call _bit_win_reader_start
    mov [rsp + 152], rax
    test rax, rax
    jz 95f
    test r12, r12
    jz 5f
    mov rdi, r12
    call _w_strlen
    mov r14, rax
    mov r15, r12
4:  test r14, r14
    jz 41f
    mov ecx, dword ptr [rsp + 20]
    mov rdx, r15
    mov r8, r14
    mov eax, 65536
    cmp r8, rax
    cmova r8, rax
    sub rsp, 32
    call _write
    add rsp, 32
    test eax, eax
    jle 41f
    movsxd rax, eax
    add r15, rax
    sub r14, rax
    jmp 4b
41: mov ecx, dword ptr [rsp + 20]
    sub rsp, 32
    call _close
    add rsp, 32
5:  mov rdi, [rsp + 144]
    call _bit_win_reader_join
    mov r14d, eax
    mov rdi, [rsp + 152]
    call _bit_win_reader_join
    or r14d, eax
    mov dword ptr [rsp + 96], 127
    lea rcx, [rsp + 96]
    mov rdx, [rsp + 40]
    xor r8d, r8d
    sub rsp, 32
    call _cwait
    add rsp, 32
    cmp rax, -1
    je 97f
    test r14d, r14d
    jnz 97f
    mov eax, dword ptr [rsp + 96]
    mov [rip + Lrt_status], rax
    mov rdi, [rip + Lrt_stderr]
    call _w_free
    lea rdi, [rsp + 72]
    call _bit_win_finish
    mov [rip + Lrt_stderr], rax
    lea rdi, [rsp + 48]
    call _bit_win_finish
    jmp 98f
95: mov rcx, [rsp + 40]
    mov edx, 1
    sub rsp, 32
    call TerminateProcess
    add rsp, 32
    test r12, r12
    jz 951f
    mov ecx, [rsp + 20]
    sub rsp, 32
    call _close
    add rsp, 32
951: mov rdi, [rsp + 144]
    test rdi, rdi
    jz 952f
    call _bit_win_reader_join
    jmp 953f
952: mov ecx, [rsp]
    sub rsp, 32
    call _close
    add rsp, 32
953: mov rdi, [rsp + 152]
    test rdi, rdi
    jz 954f
    call _bit_win_reader_join
    jmp 955f
954: mov ecx, [rsp + 8]
    sub rsp, 32
    call _close
    add rsp, 32
955: lea rcx, [rsp + 96]
    mov rdx, [rsp + 40]
    xor r8d, r8d
    sub rsp, 32
    call _cwait
    add rsp, 32
97: mov rdi, [rsp + 48]
    call _w_free
    mov rdi, [rsp + 72]
    call _w_free
    jmp 99f
98: add rsp, 168
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
99: lea rdi, [rip + Lrt_erun]
    mov rsi, r13
    call _bit_die

// ── запуск программы напрямую (без шелла): CRT _spawnvp + argv ──
// Как в обычных языках: аргументы передаём массивом, строку команды собирает CRT.
_bit_spawn_capture:                 // rdi = argv (char**), rsi = строка → вывод stdout
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rbx
    call _bit_win_quote_argv
    mov [rsp + 40], rax
    xor ecx, ecx
    sub rsp, 32
    call fflush
    add rsp, 32
    lea rcx, [rsp]
    mov edx, 65536
    mov r8d, 0x8000
    sub rsp, 32
    call _pipe
    add rsp, 32
    test eax, eax
    js 9f
    mov ecx, 1
    sub rsp, 32
    call _dup
    add rsp, 32
    mov dword ptr [rsp + 8], eax
    mov ecx, dword ptr [rsp + 4]
    mov edx, 1
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 4]
    sub rsp, 32
    call _close
    add rsp, 32
    mov ecx, 1
    mov rdx, [rbx]
    mov r8, [rsp + 40]
    sub rsp, 32
    call _spawnvp
    add rsp, 32
    mov [rsp + 32], rax
    mov ecx, dword ptr [rsp + 8]
    mov edx, 1
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 8]
    sub rsp, 32
    call _close
    add rsp, 32
    cmp qword ptr [rsp + 32], -1
    je 9f
    mov r13d, dword ptr [rsp]
    mov edi, 4096
    call _bit_alloc
    mov r14, rax
    mov r15, 4096
    mov qword ptr [rsp + 16], 0
3:  mov rax, [rsp + 16]
    lea rax, [rax + 1]
    cmp rax, r15
    jb 4f
    shl r15, 1
    mov rdi, r14
    mov rsi, r15
    call _w_realloc
    test rax, rax
    jz _bit_oom
    mov r14, rax
4:  mov ecx, r13d
    mov rdx, r14
    add rdx, [rsp + 16]
    mov r8, r15
    sub r8, [rsp + 16]
    dec r8
    sub rsp, 32
    call _read
    add rsp, 32
    test eax, eax
    jle 5f
    movsxd rax, eax
    add [rsp + 16], rax
    jmp 3b
5:  mov ecx, r13d
    sub rsp, 32
    call _close
    add rsp, 32
    lea rcx, [rsp + 24]
    mov rdx, [rsp + 32]
    xor r8d, r8d
    sub rsp, 32
    call _cwait
    add rsp, 32
    mov eax, dword ptr [rsp + 24]
    mov [rip + Lrt_status], rax
    mov rax, [rsp + 16]
6:  test rax, rax
    jz 7f
    movzx ecx, byte ptr [r14 + rax - 1]
    cmp ecx, 10
    je 61f
    cmp ecx, 13
    jne 7f
61: dec rax
    jmp 6b
7:  mov [rsp + 16], rax
    mov byte ptr [r14 + rax], 0
    mov rax, r14
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_erun]
    mov rsi, r12
    call _bit_die

_bit_spawn_status:                  // rdi = argv, rsi = тихо(0/1), rdx = строка → код выхода
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rbx
    call _bit_win_quote_argv
    mov [rsp + 16], rax
    xor ecx, ecx
    sub rsp, 32
    call fflush
    add rsp, 32
    test r12, r12
    jz 2f
    mov ecx, 1
    sub rsp, 32
    call _dup
    add rsp, 32
    mov dword ptr [rsp], eax
    mov ecx, 2
    sub rsp, 32
    call _dup
    add rsp, 32
    mov dword ptr [rsp + 4], eax
    lea rcx, [rip + Lrt_nul]
    mov edx, 1
    sub rsp, 32
    call _open
    add rsp, 32
    mov dword ptr [rsp + 8], eax
    mov ecx, eax
    mov edx, 1
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 8]
    mov edx, 2
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 8]
    sub rsp, 32
    call _close
    add rsp, 32
2:  xor ecx, ecx
    mov rdx, [rbx]
    mov r8, [rsp + 16]
    sub rsp, 32
    call _spawnvp
    add rsp, 32
    mov r13, rax
    cmp r13, -1
    jne 22f
    mov r13, 127
22: test r12, r12
    jz 3f
    mov ecx, dword ptr [rsp]
    mov edx, 1
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp]
    sub rsp, 32
    call _close
    add rsp, 32
    mov ecx, dword ptr [rsp + 4]
    mov edx, 2
    sub rsp, 32
    call _dup2
    add rsp, 32
    mov ecx, dword ptr [rsp + 4]
    sub rsp, 32
    call _close
    add rsp, 32
3:  mov [rip + Lrt_status], r13
    mov rax, r13
    add rsp, 24
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret


_bit_fetch:                         # rdi=url, rsi=source line
    mov rcx, rsi
    xor esi, esi
    xor edx, edx
    jmp _bit_http_native

_bit_http_post:                     # rdi=url, rsi=body, rdx=source line
    mov rcx, rdx
    xor edx, edx
    jmp _bit_http_native

_bit_download:                      # rdi=url, rsi=path, rdx=source line
    mov rcx, rdx
    mov rdx, rsi
    xor esi, esi
    jmp _bit_http_native

_bit_http_native:                   # url, post body or 0, file path or 0, source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 488
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    xor r15d, r15d
    pxor xmm0, xmm0
    movdqu [rsp + 64], xmm0
    movdqu [rsp + 80], xmm0
    movdqu [rsp + 96], xmm0
    movdqu [rsp + 112], xmm0
    movdqu [rsp + 128], xmm0
    movdqu [rsp + 144], xmm0
    mov qword ptr [rsp + 160], 0
    mov qword ptr [rsp + 176], 0  # wide URL
    mov qword ptr [rsp + 184], 0  # wide host
    mov qword ptr [rsp + 192], 0  # wide request target
    mov qword ptr [rsp + 200], 0  # session
    mov qword ptr [rsp + 208], 0  # connection
    mov qword ptr [rsp + 216], 0  # request
    mov qword ptr [rsp + 224], 0  # module
    mov qword ptr [rsp + 232], 0  # output file
    mov qword ptr [rsp + 240], 0  # result buffer
    mov qword ptr [rsp + 248], 0  # bytes in result
    mov qword ptr [rsp + 256], 0  # result capacity
    mov qword ptr [rsp + 264], 1  # failure until complete
    mov qword ptr [rsp + 376], 0  # read buffer
    mov qword ptr [rsp + 424], 0  # sibling temporary path
    mov dword ptr [rsp + 432], -1 # temporary file descriptor
    mov dword ptr [rsp + 448], 0  # temporary file exists
    test rbx, rbx
    jz 90f
    cmp byte ptr [rbx], 0
    je 90f
    lea rcx, [rip + Lrt_winhttp_dll]
    xor edx, edx
    mov r8d, 0x800                # LOAD_LIBRARY_SEARCH_SYSTEM32
    call LoadLibraryExA
    test rax, rax
    jz 90f
    mov [rsp + 224], rax
    mov rcx, rax
    lea rdx, [rip + Lrt_wh_close]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 288], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_crack]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 296], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_open]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 304], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_connect]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 312], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_openrequest]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 320], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_send]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 328], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_receive]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 336], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_read]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 344], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_query]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 384], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_setoption]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 456], rax
    # Convert the UTF-8 URL to UTF-16 without accepting invalid sequences.
    mov ecx, 65001
    mov edx, 8                     # MB_ERR_INVALID_CHARS
    mov r8, rbx
    mov r9d, -1
    mov qword ptr [rsp + 32], 0
    mov qword ptr [rsp + 40], 0
    call MultiByteToWideChar
    test eax, eax
    jz 90f
    mov [rsp + 280], eax
    mov edi, eax
    shl rdi, 1
    call _bit_alloc
    mov [rsp + 176], rax
    mov ecx, 65001
    mov edx, 8
    mov r8, rbx
    mov r9d, -1
    mov [rsp + 32], rax
    mov eax, [rsp + 280]
    mov [rsp + 40], rax
    call MultiByteToWideChar
    test eax, eax
    jz 90f
    mov dword ptr [rsp + 64], 104  # sizeof URL_COMPONENTS
    mov dword ptr [rsp + 80], -1   # scheme length
    mov dword ptr [rsp + 96], -1   # host length
    mov dword ptr [rsp + 112], -1  # user length
    mov dword ptr [rsp + 128], -1  # password length
    mov dword ptr [rsp + 144], -1  # path length
    mov dword ptr [rsp + 160], -1  # extra length
    mov rcx, [rsp + 176]
    xor edx, edx
    xor r8d, r8d
    lea r9, [rsp + 64]
    call qword ptr [rsp + 296]
    test eax, eax
    jz 90f
    # Do not silently ignore URL credentials. Authentication is not supported yet.
    cmp dword ptr [rsp + 112], 0
    jne 90f
    cmp dword ptr [rsp + 128], 0
    jne 90f
    mov eax, [rsp + 84]            # INTERNET_SCHEME_HTTP=1 / HTTPS=2
    cmp eax, 1
    je 1f
    cmp eax, 2
    jne 90f
1:  mov eax, [rsp + 96]
    test eax, eax
    jz 90f
    lea rdi, [rax * 2 + 2]
    call _bit_alloc
    mov [rsp + 184], rax
    mov rdi, rax
    mov rsi, [rsp + 88]
    mov edx, [rsp + 96]
    shl rdx, 1
    call _w_memcpy
    mov rax, [rsp + 184]
    mov ecx, [rsp + 96]
    mov word ptr [rax + rcx * 2], 0
    # Trim URL fragment from the extra part; fragments are never sent to servers.
    mov eax, [rsp + 160]
    mov [rsp + 360], rax
    mov rdx, [rsp + 152]
    xor ecx, ecx
2:  cmp rcx, [rsp + 360]
    jae 3f
    cmp word ptr [rdx + rcx * 2], 35
    je 21f
    inc rcx
    jmp 2b
21: mov [rsp + 360], rcx
3:  mov eax, [rsp + 144]
    mov [rsp + 352], rax
    test eax, eax
    jnz 31f
    mov qword ptr [rsp + 352], 1
31: mov rax, [rsp + 352]
    add rax, [rsp + 360]
    jc 90f
    lea rdi, [rax * 2 + 2]
    call _bit_alloc
    mov [rsp + 192], rax
    cmp dword ptr [rsp + 144], 0
    jne 32f
    mov word ptr [rax], 47
    jmp 33f
32: mov rdi, rax
    mov rsi, [rsp + 136]
    mov edx, [rsp + 144]
    shl rdx, 1
    call _w_memcpy
33: mov rdi, [rsp + 192]
    mov rax, [rsp + 352]
    lea rdi, [rdi + rax * 2]
    mov rsi, [rsp + 152]
    mov rdx, [rsp + 360]
    shl rdx, 1
    test rdx, rdx
    jz 34f
    call _w_memcpy
34: mov rax, [rsp + 352]
    add rax, [rsp + 360]
    mov rdx, [rsp + 192]
    mov word ptr [rdx + rax * 2], 0
    lea rcx, [rip + Lrt_wh_agent]
    xor edx, edx                   # system default proxy
    xor r8d, r8d
    xor r9d, r9d
    mov qword ptr [rsp + 32], 0
    call qword ptr [rsp + 304]
    test rax, rax
    jz 90f
    mov [rsp + 200], rax
    mov rcx, rax
    mov rdx, [rsp + 184]
    movzx r8d, word ptr [rsp + 100] # port
    xor r9d, r9d
    call qword ptr [rsp + 312]
    test rax, rax
    jz 90f
    mov [rsp + 208], rax
    mov rcx, rax
    lea rdx, [rip + Lrt_wh_get]
    test r12, r12
    jz 4f
    lea rdx, [rip + Lrt_wh_post]
4:  mov r8, [rsp + 192]
    xor r9d, r9d
    mov qword ptr [rsp + 32], 0
    mov qword ptr [rsp + 40], 0
    mov qword ptr [rsp + 48], 0
    cmp dword ptr [rsp + 84], 2
    jne 41f
    mov qword ptr [rsp + 48], 0x00800000 # WINHTTP_FLAG_SECURE
41: call qword ptr [rsp + 320]
    test rax, rax
    jz 90f
    mov [rsp + 216], rax
    # Never send the current Windows account's credentials implicitly.
    mov dword ptr [rsp + 464], 2  # WINHTTP_AUTOLOGON_SECURITY_LEVEL_HIGH
    mov rcx, rax
    mov edx, 77                   # WINHTTP_OPTION_AUTOLOGON_POLICY
    lea r8, [rsp + 464]
    mov r9d, 4
    call qword ptr [rsp + 456]
    test eax, eax
    jz 90f
    mov qword ptr [rsp + 280], 0  # POST size; r15 remains an owned result pointer
    test r12, r12
    jz 5f
    mov rdi, r12
    call _w_strlen
    mov ecx, 0xffffffff
    cmp rax, rcx
    ja 90f
    mov [rsp + 280], rax
5:  mov rcx, [rsp + 216]
    xor edx, edx
    xor r8d, r8d
    test r12, r12
    jz 51f
    lea rdx, [rip + Lrt_wh_content_type]
    mov r8d, -1
51: mov r9, r12
    mov rax, [rsp + 280]
    mov [rsp + 32], rax
    mov [rsp + 40], rax
    mov qword ptr [rsp + 48], 0
    call qword ptr [rsp + 328]
    test eax, eax
    jz 90f
    mov rcx, [rsp + 216]
    xor edx, edx
    call qword ptr [rsp + 336]
    test eax, eax
    jz 90f
    # WinHttpReadData can report EOF without detecting a truncated response.
    # Record the advertised length and verify it after reading the body.
    mov dword ptr [rsp + 404], 0  # has content length
    mov dword ptr [rsp + 416], 0  # has transfer encoding
    mov dword ptr [rsp + 400], 4
    mov rcx, [rsp + 216]
    mov edx, 0x20000013          # STATUS_CODE | FLAG_NUMBER
    xor r8d, r8d
    lea r9, [rsp + 408]
    lea rax, [rsp + 400]
    mov [rsp + 32], rax
    mov qword ptr [rsp + 40], 0
    call qword ptr [rsp + 384]
    test eax, eax
    jz 90f
    mov dword ptr [rsp + 420], 0  # bodyless status; still validate framing
    cmp dword ptr [rsp + 408], 204
    je 65f
    cmp dword ptr [rsp + 408], 304
    jne 66f
65: mov dword ptr [rsp + 420], 1
66: mov dword ptr [rsp + 400], 0
    mov rcx, [rsp + 216]
    mov edx, 63                  # TRANSFER_ENCODING
    xor r8d, r8d
    xor r9d, r9d
    lea rax, [rsp + 400]
    mov [rsp + 32], rax
    mov qword ptr [rsp + 40], 0
    call qword ptr [rsp + 384]
    test eax, eax
    jnz 62f
    call GetLastError
    cmp eax, 12150              # ERROR_WINHTTP_HEADER_NOT_FOUND
    je 63f
    cmp eax, 122                # ERROR_INSUFFICIENT_BUFFER => header present
    jne 90f
62: mov dword ptr [rsp + 416], 1
63: mov dword ptr [rsp + 400], 8
    mov dword ptr [rsp + 468], 0 # enumerate Content-Length headers
    mov rcx, [rsp + 216]
    mov edx, 0x08000005         # CONTENT_LENGTH | FLAG_NUMBER64
    xor r8d, r8d
    lea r9, [rsp + 392]
    lea rax, [rsp + 400]
    mov [rsp + 32], rax
    lea rax, [rsp + 468]
    mov [rsp + 40], rax
    call qword ptr [rsp + 384]
    test eax, eax
    jnz 64f
    call GetLastError
    cmp eax, 12150
    jne 90f
    jmp 61f
64: cmp dword ptr [rsp + 416], 0
    jne 90f                     # reject ambiguous Transfer-Encoding + Content-Length
    mov dword ptr [rsp + 400], 8
    mov rcx, [rsp + 216]
    mov edx, 0x08000005
    xor r8d, r8d
    lea r9, [rsp + 472]
    lea rax, [rsp + 400]
    mov [rsp + 32], rax
    lea rax, [rsp + 468]
    mov [rsp + 40], rax
    call qword ptr [rsp + 384]
    test eax, eax
    jnz 90f                     # repeated Content-Length is ambiguous
    call GetLastError
    cmp eax, 12150              # no second header
    jne 90f
    cmp dword ptr [rsp + 420], 0
    jne 61f                     # 204/304 never carry a body
    mov dword ptr [rsp + 404], 1
61: mov edi, 8192
    call _bit_alloc
    mov [rsp + 376], rax
    test r13, r13
    jz 6f
    # Write to a fresh sibling; replace the destination only after complete receipt.
    mov rdi, r13
    call _bit_copy_temp
    mov [rsp + 424], rax
    mov rdi, rax
    call _w_mkstemp
    test eax, eax
    js 90f
    mov [rsp + 432], eax
    mov dword ptr [rsp + 448], 1
    mov edi, eax
    lea rsi, [rip + Lrt_wb]
    call _w_fdopen
    test rax, rax
    jz 90f
    mov [rsp + 232], rax
    mov dword ptr [rsp + 432], -1
    jmp 7f
6:  mov edi, 8192
    call _bit_alloc
    mov [rsp + 240], rax
    mov qword ptr [rsp + 256], 8192
7:  mov dword ptr [rsp + 272], 0
    mov rcx, [rsp + 216]
    mov rdx, [rsp + 376]
    mov r8d, 8192
    lea r9, [rsp + 272]
    call qword ptr [rsp + 344]
    test eax, eax
    jz 90f
    mov eax, [rsp + 272]
    test eax, eax
    jz 8f
    test r13, r13
    jz 71f
    mov rdi, [rsp + 376]
    mov esi, 1
    mov edx, eax
    mov rcx, [rsp + 232]
    call _w_fwrite
    mov ecx, [rsp + 272]
    cmp rax, rcx
    jne 90f
    add [rsp + 248], rax
    jc 90f
    jmp 7b
71: mov rax, [rsp + 248]
    mov ecx, [rsp + 272]
    add rax, rcx
    jc 90f
    inc rax
    jz 90f
    cmp rax, [rsp + 256]
    jbe 73f
    mov rsi, [rsp + 256]
72: add rsi, rsi
    jc 90f
    cmp rsi, rax
    jb 72b
    mov [rsp + 256], rsi
    mov rdi, [rsp + 240]
    call _w_realloc
    test rax, rax
    jz 90f
    mov [rsp + 240], rax
73: mov rdi, [rsp + 240]
    add rdi, [rsp + 248]
    mov rsi, [rsp + 376]
    mov edx, [rsp + 272]
    call _w_memcpy
    mov eax, [rsp + 272]
    add [rsp + 248], rax
    jmp 7b
8:  cmp dword ptr [rsp + 404], 0
    je 82f
    mov rax, [rsp + 248]
    cmp rax, [rsp + 392]
    jne 90f
82: test r13, r13
    jz 83f
    mov rdi, [rsp + 232]
    mov qword ptr [rsp + 232], 0
    call _w_fclose
    test eax, eax
    jnz 90f
    mov rdi, [rsp + 424]
    mov rsi, r13
    call _w_rename
    test eax, eax
    jnz 90f
    mov dword ptr [rsp + 448], 0
    jmp 81f
83: mov rax, [rsp + 240]
    mov rcx, [rsp + 248]
    mov byte ptr [rax + rcx], 0
    mov r15, rax
    mov qword ptr [rsp + 240], 0
81: mov qword ptr [rsp + 264], 0
90: mov rdi, [rsp + 232]
    test rdi, rdi
    jz 91f
    call _w_fclose
    test eax, eax
    jz 91f
    mov qword ptr [rsp + 264], 1
91: mov edi, [rsp + 432]
    test edi, edi
    js 911f
    call _w_close
911: cmp dword ptr [rsp + 448], 0
    je 912f
    mov rdi, [rsp + 424]
    call _w_unlink
912: mov rcx, [rsp + 216]
    test rcx, rcx
    jz 92f
    call qword ptr [rsp + 288]
92: mov rcx, [rsp + 208]
    test rcx, rcx
    jz 93f
    call qword ptr [rsp + 288]
93: mov rcx, [rsp + 200]
    test rcx, rcx
    jz 94f
    call qword ptr [rsp + 288]
94: mov rcx, [rsp + 224]
    test rcx, rcx
    jz 95f
    call FreeLibrary
95: mov rdi, [rsp + 176]
    call _w_free
    mov rdi, [rsp + 184]
    call _w_free
    mov rdi, [rsp + 192]
    call _w_free
    mov rdi, [rsp + 240]
    call _w_free
    mov rdi, [rsp + 376]
    call _w_free
    mov rdi, [rsp + 424]
    call _w_free
    cmp qword ptr [rsp + 264], 0
    jne 99f
    mov qword ptr [rip + Lrt_status], 0
    mov rax, r15
    add rsp, 488
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
99: mov qword ptr [rip + Lrt_status], 1
    mov rdi, r15                   # free result if close failed
    call _w_free
    # URLs can contain credentials or tokens; do not include them in an error.
    lea rdi, [rip + Lrt_ehttp]
    mov rsi, r14
    call _bit_die

_bit_ping:                          # host -> IPv4 ICMP echo; no subprocess
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 936                   # 64 bytes call area, hints, reply, WSADATA
    mov rbx, rdi
    xor r12d, r12d                 # resolved IPv4
    xor r13d, r13d                 # iphlpapi module
    mov r14, -1                    # ICMP handle
    xor r15d, r15d                 # result
    mov dword ptr [rsp + 832], 0   # WSAStartup succeeded
    test rbx, rbx
    jz 9f
    cmp byte ptr [rbx], 0
    je 9f
    mov ecx, 0x0202
    lea rdx, [rsp + 384]
    call WSAStartup
    test eax, eax
    jnz 9f
    mov dword ptr [rsp + 832], 1
    pxor xmm0, xmm0
    movdqu [rsp + 64], xmm0
    movdqu [rsp + 80], xmm0
    movdqu [rsp + 96], xmm0
    mov dword ptr [rsp + 72], 2    # SOCK_DGRAM; any IP family
    mov rcx, rbx
    xor edx, edx
    lea r8, [rsp + 64]
    lea r9, [rsp + 112]
    call getaddrinfo
    test eax, eax
    jnz 9f
    mov rbx, [rsp + 112]
    test rbx, rbx
    jz 9f
    mov eax, [rbx + 4]             # ai_family
    mov [rsp + 836], eax
    mov rax, [rbx + 32]            # ai_addr on Windows x64
    test rax, rax
    jz 1f
    cmp dword ptr [rsp + 836], 2
    jne 11f
    mov r12d, [rax + 4]            # sockaddr_in address (network order)
    jmp 1f
11: cmp dword ptr [rsp + 836], 23  # AF_INET6 on Windows
    jne 1f
    mov rcx, [rax]
    mov [rsp + 864], rcx
    mov rcx, [rax + 8]
    mov [rsp + 872], rcx
    mov rcx, [rax + 16]
    mov [rsp + 880], rcx
    mov ecx, [rax + 24]
    mov [rsp + 888], ecx           # sockaddr_in6: 28 bytes including scope
    xor ecx, ecx
    mov [rsp + 896], rcx
    mov [rsp + 904], rcx
    mov [rsp + 912], rcx
    mov [rsp + 920], rcx
    mov word ptr [rsp + 896], 23  # unspecified source, AF_INET6
    mov r12d, 1
1:  mov rcx, rbx
    call freeaddrinfo
    test r12d, r12d
    jz 9f
    lea rcx, [rip + Lrt_iphlpapi]
    xor edx, edx
    mov r8d, 0x800                 # LOAD_LIBRARY_SEARCH_SYSTEM32
    call LoadLibraryExA
    test rax, rax
    jz 9f
    mov r13, rax
    mov rcx, r13
    lea rdx, [rip + Lrt_icmp_create]
    cmp dword ptr [rsp + 836], 2
    je 12f
    lea rdx, [rip + Lrt_icmp6_create]
12: call GetProcAddress
    test rax, rax
    jz 9f
    mov [rsp + 800], rax
    mov rcx, r13
    lea rdx, [rip + Lrt_icmp_send]
    cmp dword ptr [rsp + 836], 2
    je 13f
    lea rdx, [rip + Lrt_icmp6_send]
13: call GetProcAddress
    test rax, rax
    jz 9f
    mov [rsp + 808], rax
    mov rcx, r13
    lea rdx, [rip + Lrt_icmp_close]
    call GetProcAddress
    test rax, rax
    jz 9f
    mov [rsp + 816], rax
    call qword ptr [rsp + 800]
    cmp rax, -1
    je 9f
    mov r14, rax
    movabs rax, 0x676e69702d746962 # "bit-ping"
    mov [rsp + 120], rax
    cmp dword ptr [rsp + 836], 2
    jne 14f
    mov rcx, r14
    mov edx, r12d
    lea r8, [rsp + 120]
    mov r9d, 8
    mov qword ptr [rsp + 32], 0
    lea rax, [rsp + 128]
    mov [rsp + 40], rax
    mov qword ptr [rsp + 48], 256
    mov qword ptr [rsp + 56], 1000
    call qword ptr [rsp + 808]
    test eax, eax
    jz 9f
    cmp dword ptr [rsp + 132], 0   # ICMP_ECHO_REPLY.Status
    jne 9f
    jmp 15f
14: mov rcx, r14                   # Icmp6SendEcho2 (synchronous)
    xor edx, edx
    xor r8d, r8d
    xor r9d, r9d
    lea rax, [rsp + 896]
    mov [rsp + 32], rax
    lea rax, [rsp + 864]
    mov [rsp + 40], rax
    lea rax, [rsp + 120]
    mov [rsp + 48], rax
    mov qword ptr [rsp + 56], 8
    mov qword ptr [rsp + 64], 0
    lea rax, [rsp + 128]
    mov [rsp + 72], rax
    mov qword ptr [rsp + 80], 256
    mov qword ptr [rsp + 88], 1000
    call qword ptr [rsp + 808]
    test eax, eax
    jz 9f
    cmp dword ptr [rsp + 156], 0   # ICMPV6_ECHO_REPLY.Status
    jne 9f
15: mov r15d, 1
9:  cmp r14, -1
    je 2f
    mov rcx, r14
    call qword ptr [rsp + 816]
2:  test r13, r13
    jz 3f
    mov rcx, r13
    call FreeLibrary
3:  cmp dword ptr [rsp + 832], 0
    je 4f
    call WSACleanup
4:  mov rax, r15
    add rsp, 936
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

# ── Winsock: обёртки сокетов (вход по-нашему, внутри Windows ABI + ленивый старт) ──
_bit_wsa_init:
    mov rax, [rip + Lrt_wsa]
    test rax, rax
    jnz 1f
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 448
    mov ecx, 0x0202
    lea rdx, [rsp + 32]
    call WSAStartup
    mov qword ptr [rip + Lrt_wsa], 1
    mov rsp, rbp
    pop rbp
1:  ret

_w_socket:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    and rsp, -16
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call _bit_wsa_init
    mov rcx, rbx
    mov rdx, r12
    mov r8, r13
    call socket
    lea rsp, [rbp - 24]
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_w_gethostbyname:
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    mov rbx, rdi
    call _bit_wsa_init
    mov rcx, rbx
    call gethostbyname
    lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    ret

_w_connect:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call connect
    mov rsp, rbp
    pop rbp
    ret
_w_setsockopt:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 48
    mov [rsp + 32], r8
    mov r9, rcx
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call setsockopt
    mov rsp, rbp
    pop rbp
    ret
_w_getpeername:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call getpeername
    mov rsp, rbp
    pop rbp
    ret
_w_bind:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call bind
    mov rsp, rbp
    pop rbp
    ret
_w_listen:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov rdx, rsi
    mov rcx, rdi
    call listen
    mov rsp, rbp
    pop rbp
    ret
_w_accept:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call accept
    mov rsp, rbp
    pop rbp
    ret
_w_send:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r9, rcx
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call send
    mov rsp, rbp
    pop rbp
    ret
_w_recv:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r9, rcx
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call recv
    mov rsp, rbp
    pop rbp
    ret
_bit_socket_wait:                   // WSAPOLLFD: SOCKET, events, revents
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 48
    mov [rsp + 32], rdi
    // POLLRDNORM
    mov dword ptr [rsp + 40], 256
    lea rcx, [rsp + 32]
    mov edx, 1
    mov r8d, esi
    call WSAPoll
    mov rsp, rbp
    pop rbp
    ret

_bit_errno_map:                     // edi = код ошибки системы → 1 отказ, 2 таймаут, 3 нет маршрута, 0 без кода
    cmp edi, 10061                  # WSAECONNREFUSED
    je 1f
    cmp edi, 10060                  # WSAETIMEDOUT
    je 2f
    cmp edi, 10051                  # WSAENETUNREACH
    je 3f
    cmp edi, 10065                  # WSAEHOSTUNREACH
    je 3f
    xor eax, eax
    ret
1:  mov eax, 1
    ret
2:  mov eax, 2
    ret
3:  mov eax, 3
    ret

_bit_errno_code:                    // → код ошибки системы из WSAGetLastError
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    call WSAGetLastError
    mov edi, eax
    call _bit_errno_map
    mov rsp, rbp
    pop rbp
    ret

_bit_tcp_connect_timed:               // rdi = "ip:port", rsi = таймаут мс, rdx = строка -> TCP conn
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    and rsp, -16
    sub rsp, 128
    mov r13, rdx                      # строка исходника
    mov r14, rdi                      # адрес
    mov r12d, esi                     # таймаут мс
    test rsi, rsi
    js 10f
    cmp rsi, 2147483647
    jg 10f
    call _bit_wsa_init
    mov rbx, r14                      # обходчик адреса
    lea r14, [rsp + 40]               # буфер адреса
1:  movzx eax, byte ptr [rbx]
    test eax, eax
    jz 9f                             # пустой адрес
    cmp eax, 58
    je 2f
    lea r9, [rsp + 55]
    cmp r14, r9
    jae 9f
    mov [r14], al
    inc rbx
    inc r14
    jmp 1b
2:  mov byte ptr [r14], 0
    inc rbx
    xor r8d, r8d
    cmp byte ptr [rbx], 0
    je 9f
3:  movzx eax, byte ptr [rbx]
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
    inc rbx
    jmp 3b
4:  lea rdx, [rsp + 88]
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
    mov rcx, 2
    lea rdx, [rsp + 40]
    lea r8, [rsp + 92]
    call inet_pton
    cmp eax, 1
    jne 9f
    mov rcx, 2
    mov edx, 1
    xor r8d, r8d
    call socket
    cmp rax, -1                       # INVALID_SOCKET
    je 9f
    mov rbx, rax                      # pointer-sized SOCKET
    mov eax, r12d
    test eax, eax
    jnz 5f
    mov eax, 1                        # 0 мс значит системный лимит; для мгновенной проверки — 1 мс
5:  mov [rsp + 112], eax
    mov qword ptr [rsp + 32], 4       # optlen = 4 (пятый аргумент setsockopt)
    mov rcx, rbx
    mov edx, 0xFFFF                   # SOL_SOCKET
    mov r8d, 0x3006                   # SO_CONNECT_TIMEOUT
    lea r9, [rsp + 112]
    call setsockopt
    test eax, eax
    jnz 8f
    mov rcx, rbx
    lea rdx, [rsp + 88]
    mov r8d, 16
    call connect
    test eax, eax
    jz 12f                            # подключился
7:  call WSAGetLastError
    mov edi, eax
    mov r14d, eax                     # запомнить код для выбора текста
    call _bit_errno_map
    mov rdi, rax
    call _bit_set_errcode
    mov rcx, rbx
    call closesocket
    cmp r14d, 10060                   # WSAETIMEDOUT
    jne 72f
    lea rdi, [rip + Lrt_econn_timeout]
    jmp 71f
8:  xor edi, edi
    call _bit_set_errcode
    mov rcx, rbx
    call closesocket
72: lea rdi, [rip + Lrt_enet]
    jmp 71f
12: mov rax, rbx
    lea rsp, [rbp - 32]
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  xor edi, edi
    call _bit_set_errcode
    lea rdi, [rip + Lrt_enet]
    jmp 71f
10: xor edi, edi
    call _bit_set_errcode
    lea rdi, [rip + Lrt_econn_args]
71: mov rsi, r13
    lea rsp, [rbp - 32]
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die
# Checked user locks are generated from rt/lock/native.c.
_bit_thread_start:                   # rdi = код → rax = поток
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    and rsp, -16
    sub rsp, 64
    mov rbx, rdi
    # Initialize TLS and the registry lock before any bit thread can run.
    call _bit_rt_ensure
    xor ecx, ecx
    xor edx, edx
    lea r8, [rip + _bit_thread_run]
    mov r9, rbx
    mov qword ptr [rsp + 32], 0
    mov qword ptr [rsp + 40], 0
    call CreateThread
    test rax, rax
    jz 9f
    mov r12, rax
    # A monotonically increasing token avoids reusing a closed Windows handle.
    # The node is removed after the last concurrent waiter returns.
    mov edi, 32
    call _bit_alloc
    mov rbx, rax
    mov [rbx + 16], r12
    mov qword ptr [rbx + 24], 0
    call _bit_lock
    mov rax, [rip + Lrt_thread_next]
    lea rcx, [rax + 1]
    mov [rip + Lrt_thread_next], rcx
    mov [rbx + 8], rax
    mov rcx, [rip + Lrt_thread_list]
    mov [rbx], rcx
    mov [rip + Lrt_thread_list], rbx
    call _bit_unlock
    mov rax, [rbx + 8]
    lea rsp, [rbp - 16]
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ethread]
    xor esi, esi
    lea rsp, [rbp - 16]
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_thread_run:                     # rcx = параметр (Win64)
    push rbp
    mov rbp, rsp
    push rdi
    push rsi
    and rsp, -16
    sub rsp, 32
    mov rdi, rcx
    call rdi
    # A thread may never have needed state.  TlsGetValue does not create it.
    mov ecx, dword ptr [rip + Lrt_tkey]
    call TlsGetValue
    mov rdi, rax
    call _w_free
    xor eax, eax
    lea rsp, [rbp - 16]
    pop rsi
    pop rdi
    pop rbp
    ret

_bit_thread_wait:                    # rdi = thread token; repeat wait is harmless
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    and rsp, -16
    sub rsp, 32
    mov rbx, rdi
    call _bit_lock
    mov r12, [rip + Lrt_thread_list]
1:  test r12, r12
    jz 5f
    cmp [r12 + 8], rbx
    je 2f
    mov r12, [r12]
    jmp 1b
2:  inc qword ptr [r12 + 24]
    mov r13, [r12 + 16]
    call _bit_unlock
    mov rcx, r13
    mov edx, -1
    call WaitForSingleObject
    mov r14d, eax
    call _bit_lock
    dec qword ptr [r12 + 24]
    jnz 4f
    lea rbx, [rip + Lrt_thread_list]
3:  mov rax, [rbx]
    cmp rax, r12
    je 31f
    lea rbx, [rax]
    jmp 3b
31: mov rax, [r12]
    mov [rbx], rax
    call _bit_unlock
    mov rcx, r13
    call CloseHandle
    mov rdi, r12
    call _w_free
    jmp 6f
4:  call _bit_unlock
6:  test r14d, r14d
    jnz 9f
    jmp 7f
5:  call _bit_unlock
7:  xor eax, eax
    lea rsp, [rbp - 32]
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ewait_thread]
    xor esi, esi
    lea rsp, [rbp - 32]
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_term_raw:                       # rdi = 1 сырой режим, 0 обычный
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 64
    and rsp, -16
    sub rsp, 32
    mov [rsp + 16], rdi
    mov rcx, -10
    call GetStdHandle
    mov rbx, rax
    mov rcx, rbx
    lea rdx, [rsp]
    call GetConsoleMode
    test eax, eax
    jz 9f
    mov eax, [rsp]
    mov rcx, [rsp + 16]
    test ecx, ecx
    jz 1f
    and eax, -7
    jmp 2f
1:  or eax, 6
2:  mov rcx, rbx
    mov edx, eax
    call SetConsoleMode
9:  lea rsp, [rbp - 8]
    pop rbx
    pop rbp
    ret

_bit_term_key:                       # → строка из одного символа
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    and rsp, -16
    sub rsp, 32
    mov edi, 8
    call _bit_alloc
    mov rbx, rax
    xor ecx, ecx
    mov rdx, rbx
    mov r8d, 1
    call _read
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
    xor ecx, ecx
    lea rdx, [rbx + r12]
    mov r8d, 1
    call _read
    cmp eax, 1
    jl 8f
    inc r12d
    jmp 4b
8:  mov byte ptr [rbx + r12], 0
    mov rax, rbx
    jmp 10f
9:  mov byte ptr [rbx], 0
    mov rax, rbx
10: lea rsp, [rbp - 24]
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_open_update:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov rcx, rdi
    // _O_BINARY | _O_CREAT | _O_WRONLY, _S_IREAD | _S_IWRITE
    mov edx, 33025
    mov r8d, 384
    call _open
    mov rsp, rbp
    pop rbp
    ret
_w_closesocket:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov rcx, rdi
    call closesocket
    mov rsp, rbp
    pop rbp
    ret
_w_inet_pton:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call inet_pton
    mov rsp, rbp
    pop rbp
    ret
_w_inet_ntop:
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    mov r9, rcx
    mov r8, rdx
    mov rdx, rsi
    mov rcx, rdi
    call inet_ntop
    mov rsp, rbp
    pop rbp
    ret


_bit_fail:                          // rdi = текст ошибки (строка bit), rsi = строка программы; копия живёт до конца программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    call _w_strlen
    lea r13, [rax + 1]
    mov rdi, r13
    call _w_malloc
    test rax, rax
    jz 1f
    mov r14, rax
    mov rdi, rax
    mov rsi, rbx
    mov rdx, r13
    call _w_memcpy
    mov rbx, r14
1:  mov rdi, rbx
    mov rsi, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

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

_bit_value_retain:                   // value, kind: 0 scalar, 1 string, 2 managed object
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

_bit_map_entry_release:              // registry kind, entry (outside registry lock)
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
    call _w_free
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
    call _w_free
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
    call _w_free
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
    call _w_free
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
    call _w_free
    mov rdi, rbx
    call _w_free
    jmp 6f
2:  call _bit_unlock
6:  pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_find:                      // rdi = указатель → запись реестра или 0 (под замком)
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
    call _w_calloc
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
    // Conservative bounds never shrink: pointers outside them cannot be owned strings.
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
    call _w_free
    mov rdi, rbx
    call _w_free
2:  call _bit_unlock
    pop r12
    pop rbx
    pop rbp
3:  ret

_bit_to_str:                        // rdi = значение, rsi = вид (0 num, 1 dec, 2 string, 3 bool)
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

_bit_mas_new:                       // rdi = лимит, rsi = сколько элементов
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

_bit_mas_add:                       // rdi = массив, rsi = значение, rdx = строка программы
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
    call _w_realloc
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

_bit_mas_insert:                    // rdi=массив, rsi=i, rdx=значение, rcx=строка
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
    call _w_realloc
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

_bit_mas_remove:                    // rdi=массив, rsi=i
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

_bit_mas_str:                       // rdi = массив, rsi = вид элементов → "(1, 2, 3)"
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

_bit_mas_slice:                     // rdi = массив, rsi = от, rdx = до (включительно) → новый массив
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

_bit_mas_sum:                       // rdi = массив, rsi = вид (0 num, 1 dec), rdx = строка программы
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

_bit_mas_sort:                      // rdi = массив, rsi = вид элементов: сортирует на месте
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
2:  call _w_qsort
    pop rbp
    ret

// bytes: [0] данные, [8] длина, [16] ёмкость, [24] лимит; один байт на элемент

_bit_bytes_new:                     // rdi = сколько байт (нулями) → bytes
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
    call _w_calloc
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

_bit_bytes_add:                     // rdi = bytes, rsi = значение (младший байт)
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
    call _w_realloc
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

_bit_bytes_slice:                   // rdi = bytes, rsi = от, rdx = до (включительно) → новые bytes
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
    call _w_memcpy
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_bytes_text:                    // rdi = bytes → строка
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
    call _w_memcpy
    mov byte ptr [r13 + r12], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_bytes_str:                     // rdi = bytes → "<01 a0 ff>"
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

_bit_bytes_num:                     // rdi = bytes, rsi = номер, rdx = строка -> 8 байт как число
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

_bit_bytes_put:                     // rdi = bytes, rsi = номер, rdx = число, rcx = строка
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

_bit_bytes_addr:                    // rdi = bytes → адрес данных
    mov rax, [rdi]
    ret

_bit_bytes_free:                    // rdi = bytes (или 0) -> освободить буфер и описатель
    test rdi, rdi
    jz 1f
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rdi
    mov rdi, [rbx]
    call _w_free
    mov rdi, rbx
    call _w_free
    add rsp, 8
    pop rbx
    pop rbp
1:  ret

_bit_str_slice:                     // rdi = строка, rsi = от, rdx = до (символы, включительно) → строка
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
    call _w_memcpy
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

_bit_str_num:                       // rdi = строка -> число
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

_bit_str_lines:                     // rdi = строка -> mas строк
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call _w_strlen
    mov r12, rax
    lea rdi, [rax + 1]
    call _bit_alloc
    mov r13, rax
    mov rdi, rax
    mov rsi, rbx
    lea rdx, [r12 + 1]
    call _w_memcpy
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

_bit_str_starts:                    // rdi=строка, rsi=начало → 1/0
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

_bit_str_ends:                      // rdi=строка, rsi=конец → 1/0
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rsi
    call _w_strlen
    mov r13, rax
    mov rdi, rbx
    call _w_strlen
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

_bit_str_trim:                      // rdi=строка → новая строка без краёв-пробелов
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
    call _w_strlen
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
    call _w_memcpy
    mov byte ptr [r14 + r13], 0
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_substr:                        // rdi=указатель, rsi=длина → новая строка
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
    call _w_memcpy
    mov byte ptr [r13 + r12], 0
    mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_str_split:                     // rdi=строка, rsi=разделитель → mas строк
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
    call _w_strlen
    mov r13, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    test r13, r13
    jnz 10f
    mov rdi, rbx
    call _w_strlen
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

_bit_str_replace:                   // rdi=строка, rsi=что, rdx=на что → новая строка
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
    call _w_strlen
    mov r14, rax
    test r14, r14
    jnz 1f
    mov rdi, rbx
    call _w_strlen
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
    jmp 9f
1:  mov rdi, r13
    call _w_strlen
    mov r15, rax
    mov rdi, rbx
    call _w_strlen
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

_bit_mas_join:                      // rdi = mas строк, rsi = разделитель → одна строка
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
    call _w_strlen
    mov r13, rax
    xor r14d, r14d
    xor r15d, r15d
1:  cmp r15, [rbx + 8]
    jge 2f
    mov rax, [rbx]
    mov rdi, [rax + r15*8]
    call _w_strlen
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
    call _w_memcpy
    add r14, r13
4:  mov rax, [rbx]
    mov rdi, [rax + r15*8]
    call _w_strlen
    mov [rsp + 8], rax
    mov rdx, rax
    mov rax, [rbx]
    mov rsi, [rax + r15*8]
    mov rdi, r14
    call _w_memcpy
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

_bit_mas_text:                      // rdi = mas байтов, rsi = от, rdx = до → строка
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

_bit_str_bytes:                     // rdi = строка → mas из байтов
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call _w_strlen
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

_bit_hexval_ptr:                    // rdi = указатель -> rax = число, rdx = конец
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

_bit_ipow:                          // rdi=основание, rsi=степень → rax (целая степень; отриц. → 0)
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

_bit_setjmp:                        // rdi = буфер → 0; сохраняет callee-saved, sp и адрес возврата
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

_bit_longjmp:                       // rdi = буфер, rsi = значение → возврат из _bit_setjmp
    mov rbx, [rdi]
    mov rbp, [rdi + 8]
    mov r12, [rdi + 16]
    mov r13, [rdi + 24]
    mov r14, [rdi + 32]
    mov r15, [rdi + 40]
    mov rsp, [rdi + 48]
    mov rax, rsi
    jmp qword ptr [rdi + 56]

_bit_mas_argv:                      // rdi = mas строк → rax = char** (NULL в конце)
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

_bit_procs_add:                    // array, pid, name, source line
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
    call _w_free
    mov rdi, r12
    mov rsi, r13
    call _bit_cat
    mov r15, rax
    mov rdi, r12
    call _w_free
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

_bit_procs_finish:                 // array -> joined string; free temporary entries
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
    call _w_free
    inc r13
    jmp 1b
2:  mov rdi, [rbx]
    call _w_free
    mov rdi, rbx
    call _w_free
    mov rax, r12
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_term_stderr:                   // → копия stderr последнего mas >> run ("" если не было)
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
    call _w_strlen
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_args:                          // → mas из аргументов командной строки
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

_bit_random_seed:                   // Hash a UTF-8 seed word with FNV-1a.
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

_bit_random_next:                   // SplitMix64 with unsigned wrapping arithmetic.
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

_bit_random_range:                  // Inclusive signed bounds, source line.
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
    call _w_getentropy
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
    // Rejection avoids modulo bias. A zero width denotes the entire num range.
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


// String ownership registry. Unknown pointers (literals and borrowed values) are ignored.
// Node layout: payload, references, next. Ownership adoption is explicit and idempotent.

_bit_map_find:                      // map, key -> index or -1; от 8 записей — через хеш-индекс в [map+24]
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

_bit_map_set:                       // map, key, value, source line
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

_bit_str_hash:                      // rdi = строка → 64-битный хеш FNV-1a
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

_bit_map_index_build:               // rdi = словарь → новый хеш-индекс: [маска, позиция+1 …]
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
    call _w_calloc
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

_bit_map_index_drop:                // rdi = словарь: выбросить хеш-индекс, он построится заново
    mov rax, [rdi + 24]
    test rax, rax
    js 1f
    push rbp
    mov rbp, rsp
    mov qword ptr [rdi + 24], -1
    mov rdi, rax
    call _w_free
    pop rbp
1:  ret

_bit_map_index_add:                 // rdi = словарь: последняя запись — новая, добавить её в индекс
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

_bit_map_keys:                      // rdi=словарь, rsi=строка → mas строк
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

_bit_map_values:                    // rdi=словарь, rsi=вид значения, rdx=строка → mas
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

_bit_key_cmp:                       // rdi=a, rsi=b, rdx=вид → eax (-1, 0, 1)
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

_bit_mas_sort_by:                   // rdi=значения, rsi=ключи, rdx=вид, rcx=убывание, r8=строка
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

_bit_str_index:                     // rdi=строка, rsi=подстрока → номер символа или -1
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

_bit_str_contains:                  // rdi=строка, rsi=подстрока → 1/0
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

_bit_str_upper:                     // rdi=строка → новая строка в верхнем регистре
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call _w_strlen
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

_bit_str_lower:                     // rdi=строка → новая строка в нижнем регистре
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    call _w_strlen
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

_bit_str_code:                      // rdi=строка, rsi=строка программы → код первого символа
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

_bit_num_char:                      // rdi=код, rsi=строка программы → строка из одного символа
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

_bit_str_pad:                       // rdi=строка, rsi=ширина, rdx=заполнитель, rcx=строка → строка
    mov r8d, 1
    jmp _bit_str_pad_do

_bit_str_pad_left:                  // rdi=строка, rsi=ширина, rdx=заполнитель, rcx=строка
    xor r8d, r8d
    jmp _bit_str_pad_do

_bit_str_pad_do:                    // rdi=строка, rsi=ширина в символах, rdx=заполнитель, rcx=строка, r8=направление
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
    call _w_strlen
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
    call _w_memcpy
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
    call _w_memcpy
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

_bit_str_repeat:                    // rdi=строка, rsi=раз, rdx=строка → строка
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
    call _w_strlen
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
    call _w_memcpy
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

_bit_num_hex:                       // rdi=число, rsi=ширина, rdx=строка → строка в hex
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

_bit_tcp_connect:                   // rdi = "ip:port", rsi = строка -> TCP conn
    mov edx, 1
    jmp _bit_ip_connect

_bit_udp_connect:                   // rdi = "ip:port", rsi = строка -> UDP conn
    mov edx, 2
    jmp _bit_ip_connect

_bit_ip_connect:                    // rdi = адрес, rsi = строка, rdx = тип сокета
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
    call _w_inet_pton
    cmp eax, 1
    jne 9f
    mov edi, 2
    mov esi, [rsp + 96]
    xor edx, edx
    call _w_socket
    cmp rax, -1
    je 9f
    mov rbx, rax
    mov rdi, rbx
    lea rsi, [rsp + 80]
    mov edx, 16
    call _w_connect
    test eax, eax
    jnz 8f
    mov rax, rbx
    add rsp, 120
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  call _bit_errno_code
    mov rdi, rax
    call _bit_set_errcode
    mov rdi, rbx
    call _w_closesocket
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

_bit_tcp_listen:                    // port, line -> server
    mov rdx, rsi
    xor esi, esi
    jmp _bit_tcp_listen_at

_bit_tcp_listen_at:                 // port, IPv4 address or null, line -> server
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
    call _w_inet_pton
    cmp eax, 1
    jne 8f
1:  mov edi, 2
    mov esi, 1
    xor edx, edx
    call _w_socket
    cmp rax, -1
    je 9f
    mov rbx, rax
    mov dword ptr [rsp + 16], 1
    mov rdi, rbx
    mov esi, 0xffff                 # Darwin SOL_SOCKET
    mov edx, 4                      # Darwin SO_REUSEADDR
    lea rcx, [rsp + 16]
    mov r8d, 4
    call _w_setsockopt
    test eax, eax
    jnz 7f
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 16
    call _w_bind
    test eax, eax
    jnz 7f
    mov rdi, rbx
    mov esi, 16
    call _w_listen
    test eax, eax
    jnz 7f
    mov rax, rbx
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  mov rdi, rbx
    call _w_closesocket
9:  lea rdi, [rip + Lrt_elisten]
    jmp 6f
8:  lea rdi, [rip + Lrt_elisten_addr]
6:  mov rsi, r14
    call _bit_die

_bit_tcp_accept:                    // rdi = server, rsi = строка -> conn
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov rbx, rsi
    xor esi, esi
    xor edx, edx
    call _w_accept
    cmp rax, -1
    je 9f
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

_bit_sock_peer:                     // socket, source line -> owned "IPv4:port"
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
    call _w_getpeername
    test eax, eax
    jnz 9f
    movzx ebx, word ptr [rsp + 2]
    rol bx, 8
    mov edi, 2
    lea rsi, [rsp + 4]
    lea rdx, [rsp + 32]
    mov ecx, 16
    call _w_inet_ntop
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
    call _w_free
    mov rdi, r14
    call _w_free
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

_bit_sock_send:                     // rdi = conn, rsi = строка, rdx = строка программы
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
    call _w_strlen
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

_bit_sock_recv:                     // rdi = conn, rsi = строка -> строка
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
    call _w_recv
    test eax, eax
    js 9f
    mov eax, eax
    mov byte ptr [r12 + rax], 0
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  mov rdi, r12
    call _w_free
    lea rdi, [rip + Lrt_erecv]
    mov rsi, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    jmp _bit_die

_bit_sock_recv_timed:               // socket, count, timeout in ms, source line -> string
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
    call _w_recv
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
    call _w_free
7:  lea rdi, [rip + Lrt_erecv]
    jmp 5f
8:  mov edi, 2
    call _bit_set_errcode
    lea rdi, [rip + Lrt_erecv_timeout]
    jmp 5f
9:  lea rdi, [rip + Lrt_erecv_args]
5:  mov rsi, r13
    call _bit_die

_bit_sock_recv_bytes:               // socket, count, timeout ms, source line -> bytes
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
    call _w_recv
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

_bit_sock_close:                    // rdi = conn/server
    jmp _w_closesocket

_bit_resolve:                       // rdi = имя хоста, rsi = строка -> IP-адрес строкой
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov r12, rsi
    call _w_gethostbyname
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
    call _w_inet_ntop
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

_bit_file_read:                     // rdi = путь, rsi = строка -> весь текст (до конца, размер не нужен)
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
    call _w_fopen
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
    call _w_realloc
    test rax, rax
    jz _bit_oom
    mov r14, rax
2:  mov rdi, r14
    add rdi, [rsp]
    mov esi, 1
    mov rdx, r15
    sub rdx, [rsp]
    mov rcx, r13
    call _w_fread
    add [rsp], rax
    test rax, rax
    jnz 1b
    mov rdi, r13
    call _w_ferror
    test eax, eax
    jnz 8f
    mov rax, [rsp]
    cmp rax, r15
    jne 3f
    mov rdi, r14
    lea rsi, [r15 + 1]
    call _w_realloc
    test rax, rax
    jz _bit_oom
    mov r14, rax
3:  mov rax, [rsp]
    mov byte ptr [r14 + rax], 0
    mov rdi, r13
    call _w_fclose
    mov rax, r14
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:  lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_file_size:                     // rdi = путь, rsi = строка → байты
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    lea rsi, [rip + Lrt_rb]
    call _w_fopen
    test rax, rax
    jz 9f
    mov r13, rax
    mov rdi, r13
    xor esi, esi
    mov edx, 2
    call _w_fseek
    test eax, eax
    jnz 8f
    mov rdi, r13
    call _w_ftell
    test rax, rax
    js 8f
    mov r14, rax
    mov rdi, r13
    call _w_fclose
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:
    lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:
    lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_file_write:                    // rdi = путь, rsi = текст, rdx = строка, rcx = режим ("w"/"a")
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
    call _w_fopen
    test rax, rax
    jz 9f
    mov r14, rax
    mov rdi, r12
    mov rsi, r14
    call _w_fputs
    cmp eax, -1
    je 9f
    mov rdi, r14
    call _w_fclose
    test eax, eax
    jnz 9f
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:
    lea rdi, [rip + Lrt_ewrite]
    mov rsi, rbx
    mov rdx, r13
    call _bit_errpath

_bit_file_lines:                    // rdi = путь, rsi = строка → mas из строк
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
    call _w_free
5:  mov rax, r13
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_dir_exists:                    // rdi = путь → 1 если это папка
    push rbp
    mov rbp, rsp
    call _bit_kind
    cmp rax, 2
    sete al
    movzx eax, al
    pop rbp
    ret

_bit_file_exists:                   // rdi = путь → 1 если это файл
    push rbp
    mov rbp, rsp
    call _bit_kind
    cmp rax, 1
    sete al
    movzx eax, al
    pop rbp
    ret

_bit_file_remove:                   // rdi = путь, rsi = строка: удаляет только файл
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
    call _w_unlink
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

_bit_dir_remove:                    // rdi = путь, rsi = строка: удаляет только пустую папку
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
    call _w_rmdir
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

_bit_move:                          // rdi = from, rsi = to, rdx = source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call _w_rename
    test eax, eax
    jz 1f
    call _w_errno
    // EXDEV
    cmp dword ptr [rax], 18
    jne 9f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _bit_copy
    mov rdi, rbx
    call _w_unlink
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

_bit_copy_temp:                     // rdi = destination path; returns a sibling template
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov esi, 47
    call _w_strrchr
    mov r12, rax
    mov rdi, rbx
    mov esi, 92
    call _w_strrchr
    cmp rax, r12
    cmovb rax, r12
    xor esi, esi
    test rax, rax
    jnz 1f
    cmp byte ptr [rbx], 0
    je 2f
    cmp byte ptr [rbx + 1], 58
    jne 2f
    mov esi, 2
    jmp 2f
1:  sub rax, rbx
    lea rsi, [rax + 1]
2:  mov rdi, rbx
    call _bit_substr
    mov rbx, rax
    mov rdi, rax
    lea rsi, [rip + Lrt_copy_suffix]
    call _bit_cat
    mov r12, rax
    mov rdi, rbx
    call _w_free
    mov rax, r12
    pop r12
    pop rbx
    pop rbp
    ret

_bit_copy:                          // Copy through a temporary sibling; replace only on success.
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
    call _w_fopen
    test rax, rax
    jz 9f
    mov r14, rax
    mov rdi, rbx
    mov rsi, r12
    call _w_strcmp
    test eax, eax
    jnz 1f
    mov rdi, r14
    call _w_fclose
    jmp 4f
1:  mov edi, 65536
    call _bit_alloc
    mov [rsp + 8], rax
    mov rdi, r12
    call _bit_copy_temp
    mov [rsp], rax
    mov rdi, rax
    call _w_mkstemp
    test eax, eax
    js 6f
    mov [rsp + 16], eax
    mov edi, eax
    lea rsi, [rip + Lrt_wb]
    call _w_fdopen
    test rax, rax
    jz 5f
    mov r15, rax
    mov dword ptr [rsp + 16], -1
2:  mov rdi, [rsp + 8]
    mov esi, 1
    mov edx, 65536
    mov rcx, r14
    call _w_fread
    test rax, rax
    jz 3f
    mov [rsp + 16], rax
    mov rdx, rax
    mov rdi, [rsp + 8]
    mov esi, 1
    mov rcx, r15
    call _w_fwrite
    cmp rax, [rsp + 16]
    mov dword ptr [rsp + 16], -1
    jne 5f
    jmp 2b
3:  mov rdi, r14
    call _w_ferror
    test eax, eax
    jnz 5f
    mov rdi, r15
    xor r15d, r15d
    call _w_fclose
    test eax, eax
    jnz 5f
    mov rdi, r14
    xor r14d, r14d
    call _w_fclose
    test eax, eax
    jnz 5f
    mov rdi, [rsp]
    mov rsi, r12
    call _w_rename
    test eax, eax
    jnz 5f
    mov rdi, [rsp]
    call _w_free
    mov rdi, [rsp + 8]
    call _w_free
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
    call _w_fclose
51: mov edi, [rsp + 16]
    test edi, edi
    js 52f
    call _w_close
52: mov rdi, [rsp]
    call _w_unlink
6:  test r14, r14
    jz 7f
    mov rdi, r14
    call _w_fclose
7:  mov rdi, [rsp]
    call _w_free
    mov rdi, [rsp + 8]
    call _w_free
    lea rdi, [rip + Lrt_ewrite]
    mov rsi, r12
    jmp 8f
9:  lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
8:  mov rdx, r13
    call _bit_errpath

_bit_dir_make:                      // rdi = путь, rsi = строка; создаёт и все папки на пути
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
    call _w_mkdir
    mov byte ptr [r13], 47
2:  inc r13
    jmp 1b
3:  mov rdi, rbx
    mov esi, 493
    call _w_mkdir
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

_bit_basename:                      // rdi = путь → имя после последнего /
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov esi, 47
    call _w_strrchr
    test rax, rax
    jz 1f
    inc rax
    jmp 2f
1:  mov rax, rbx
2:  pop r12
    pop rbx
    pop rbp
    ret

_bit_file_line:                     // path, index, source line -> independent copy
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
    call _w_free
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_file_slice:                    // path, from, to, line -> owned mas:string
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

_bit_file_load:                     // rdi = путь, rsi = строка → bytes (всё содержимое как есть)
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
    call _w_fopen
    test rax, rax
    jz 9f
    mov r13, rax
    mov rdi, r13
    xor esi, esi
    mov edx, 2
    call _w_fseek
    test eax, eax
    jnz 8f
    mov rdi, r13
    call _w_ftell
    test rax, rax
    js 8f
    mov r14, rax
    mov rdi, r13
    xor esi, esi
    xor edx, edx
    call _w_fseek
    test eax, eax
    jnz 8f
    mov rdi, r14
    call _bit_bytes_new
    mov r15, rax
    mov rdi, [r15]
    mov esi, 1
    mov rdx, r14
    mov rcx, r13
    call _w_fread
    cmp rax, r14
    jne 8f
    mov rdi, r13
    call _w_fclose
    mov rax, r15
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:  lea rdi, [rip + Lrt_eopen]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_file_save:                     // rdi = путь, rsi = bytes, rdx = строка: записывает байты как есть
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
    call _w_fopen
    test rax, rax
    jz 9f
    mov r14, rax
    mov rdi, [r12]
    mov esi, 1
    mov rdx, [r12 + 8]
    mov rcx, r14
    call _w_fwrite
    cmp rax, [r12 + 8]
    jne 9f
    mov rdi, r14
    call _w_fclose
    test eax, eax
    jnz 9f
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_ewrite]
    mov rsi, rbx
    mov rdx, r13
    call _bit_errpath

_bit_file_load_at:                  // path, offset, count, source line -> bytes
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
    call _w_fopen
    test rax, rax
    jz 8f
    mov [rsp], rax
    mov rdi, rax
    mov rsi, r13
    xor edx, edx
    call _w_fseeko
    test eax, eax
    jnz 7f
    mov rdi, [r15]
    mov esi, 1
    mov rdx, r14
    mov rcx, [rsp]
    call _w_fread
    mov [r15 + 8], rax
    mov rdi, [rsp]
    call _w_ferror
    test eax, eax
    jnz 7f
    mov rdi, [rsp]
    call _w_fclose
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
    call _w_fclose
8:  mov rdi, r15
    call _bit_bytes_free
    lea rdi, [rip + Lrt_eread]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath
9:  lea rdi, [rip + Lrt_echunk]
    mov rsi, r12
    call _bit_die

_bit_file_save_at:                  // path, bytes, offset, source line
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
    // fdopen does not truncate an existing descriptor
    call _w_fdopen
    test rax, rax
    jz 6f
    mov r15, rax
    mov rdi, rax
    mov rsi, r13
    xor edx, edx
    call _w_fseeko
    test eax, eax
    jnz 7f
    mov rdi, [r12]
    mov esi, 1
    mov rdx, [r12 + 8]
    mov rcx, r15
    call _w_fwrite
    cmp rax, [r12 + 8]
    jne 7f
    mov rdi, r15
    call _w_fclose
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
    call _w_close
    jmp 8f
7:  mov rdi, r15
    call _w_fclose
8:  lea rdi, [rip + Lrt_ewrite]
    mov rsi, rbx
    mov rdx, r14
    call _bit_errpath
9:  lea rdi, [rip + Lrt_echunk]
    mov rsi, r14
    call _bit_die

_bit_dir_walk:                      // path, line -> owned array of file paths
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

_bit_walk_into:                     // path, result array, line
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

_bit_errpath:                       // rdi = текст, rsi = путь, rdx = строка программы
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdx
    call _bit_cat
    mov rdi, rax
    mov rsi, rbx
    call _bit_die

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

_bit_remove_error:                  // message, owned path, line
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
    call _w_free
    pop rdi
    pop rax
    mov rsi, r12
    call _bit_die

_bit_input_num:                     // rdi = есть границы, rsi = от, rdx = до, rcx = строка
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
    call _w_errno
    mov dword ptr [rax], 0
    mov rdi, r15
    mov rsi, rsp
    mov edx, 10
    call _w_strtoll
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
    call _w_errno
    cmp dword ptr [rax], 0
    jne 5f
    mov rax, [rsp + 8]
    test rbx, rbx
    jz 4f
    cmp rax, r12
    jl 5f
    cmp rax, r13
    jg 5f
4:  mov rax, [rsp + 8]
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
5:  test rbx, rbx
    jz 6f
    lea rcx, [rip + Lrt_numr]
    mov rdx, r12
    mov r8, r13
    sub rsp, 32
    call printf
    add rsp, 32
    jmp 1b
6:  lea rcx, [rip + Lrt_num]
    sub rsp, 32
    call printf
    add rsp, 32
    jmp 1b

_bit_input_dec:                     // rdi = есть границы, rsi = от, rdx = до (биты dec), rcx = строка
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
4:  mov rax, [rsp + 8]
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
5:  test rbx, rbx
    jz 6f
    lea rcx, [rip + Lrt_decr]
    mov rdx, r12
    movq xmm1, r12
    mov r8, r13
    movq xmm2, r13
    sub rsp, 32
    call printf
    add rsp, 32
    jmp 1b
6:  lea rcx, [rip + Lrt_dec]
    sub rsp, 32
    call printf
    add rsp, 32
    jmp 1b

_bit_input_str:                     // rdi = строка программы
    jmp _bit_readline

_bit_input_bool:                    // rdi = строка программы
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
    call _w_strcmp
    test eax, eax
    jz 2f
    mov rdi, r12
    lea rsi, [rip + Lrt_da]
    call _w_strcmp
    test eax, eax
    jz 2f
    mov rdi, r12
    lea rsi, [rip + Lrt_1]
    call _w_strcmp
    test eax, eax
    jz 2f
    mov rdi, r12
    lea rsi, [rip + Lrt_false]
    call _w_strcmp
    test eax, eax
    jz 3f
    mov rdi, r12
    lea rsi, [rip + Lrt_net]
    call _w_strcmp
    test eax, eax
    jz 3f
    mov rdi, r12
    lea rsi, [rip + Lrt_0]
    call _w_strcmp
    test eax, eax
    jz 3f
    lea rcx, [rip + Lrt_boolm]
    sub rsp, 32
    call printf
    add rsp, 32
    jmp 1b
2:  mov eax, 1
    jmp 4f
3:  xor eax, eax
4:  pop r12
    pop rbx
    pop rbp
    ret

_bit_os_host:                       // -> имя компьютера
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 8
    mov edi, 256
    call _bit_alloc
    mov rbx, rax
    mov rdi, rbx
    mov esi, 256
    call _w_gethostname
    mov rax, rbx
    add rsp, 8
    pop rbx
    pop rbp
    ret

_bit_os_user:                       // -> имя пользователя
    push rbp
    mov rbp, rsp
    lea rdi, [rip + Lrt_userenv]
    call _w_getenv
    test rax, rax
    jnz 1f
    lea rax, [rip + Lrt_empty]
1:  pop rbp
    ret

_bit_os_now:                        // -> время (секунды)
    push rbp
    mov rbp, rsp
    xor edi, edi
    call _w_time
    pop rbp
    ret

_bit_run:                           // rdi = команда, rsi = строка → её вывод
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
    call _w_fflush
    mov rdi, rbx
    lea rsi, [rip + Lrt_r]
    call _w_popen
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
    call _w_fread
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
    call _w_realloc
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
    call _w_pclose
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

_bit_run_live:                      // rdi = команда: вывод сразу в терминал
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    xor edi, edi
    call _w_fflush
    mov rdi, rbx
    call _w_system
    mov edi, eax
    call _bit_wstatus
    pop r12
    pop rbx
    pop rbp
    ret

_bit_status:                        // → код выхода последней команды
    mov rax, [rip + Lrt_status]
    ret

_bit_env:                           // rdi = имя → значение или ""
    push rbp
    mov rbp, rsp
    call _w_getenv
    test rax, rax
    jnz 1f
    lea rax, [rip + Lrt_empty]
1:  mov rdi, rax
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    pop rbp
    ret

_bit_str_hex:                       // rdi = строка -> число (hex, можно с 0x)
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

_bit_str_num_checked:               // rdi = string, rsi = source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    call _w_errno
    mov r13, rax
    mov dword ptr [r13], 0
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 10
    call _w_strtoll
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

// ───── чужие процессы (Windows): WinAPI внутри рантайма, в языке — тот же proc, что на Linux ─────
// Вход — System V (rdi, rsi, rdx, rcx), к WinAPI — Win64 (rcx, rdx, r8, r9, стек) с теневой областью.
// proc — это pid; каждая операция открывает процесс по pid и закрывает его.

_bit_wp_fail:                       // rdi = текст, rsi = pid, rdx = строка программы, rcx = handle или 0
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
    mov r14, rcx
    call GetLastError
    mov r15d, eax
    test r14, r14
    jz 1f
    mov rcx, r14
    call CloseHandle
1:  mov rdi, r12
    call _bit_num_str
    mov rsi, rax
    mov rdi, rbx
    call _bit_cat
    mov rdi, rax
    lea rsi, [rip + Lrt_wp_code]
    call _bit_cat
    mov rbx, rax
    mov rdi, r15
    call _bit_num_str
    mov rsi, rax
    mov rdi, rbx
    call _bit_cat
    mov rdi, rax
    mov rsi, r13
    call _bit_die

_bit_wp_hex:                        // rdi = куда, rsi = число → rax = конец (шестнадцатерично, без ведущих нулей)
    mov rax, rsi
    mov ecx, 1
1:  shr rax, 4
    jz 2f
    inc ecx
    jmp 1b
2:  lea rax, [rdi + rcx]
    mov r8, rax
3:  dec r8
    mov rdx, rsi
    and edx, 15
    cmp edx, 10
    jb 4f
    add edx, 87
    jmp 5f
4:  add edx, 48
5:  mov byte ptr [r8], dl
    shr rsi, 4
    dec ecx
    jnz 3b
    ret

_bit_wp_mapline:                    // rdi = начало, rsi = конец, edx = защита → "начало-конец rwxp"
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    mov r14d, edx
    mov edi, 48
    call _bit_alloc
    mov rbx, rax
    mov rdi, rbx
    mov rsi, r12
    call _bit_wp_hex
    mov byte ptr [rax], 45
    lea rdi, [rax + 1]
    mov rsi, r13
    call _bit_wp_hex
    mov byte ptr [rax], 32
    mov ecx, r14d
    and ecx, 0xFF
    test r14d, 0x100
    jz 1f
    xor ecx, ecx
1:  mov dl, 45
    test ecx, 0xEE
    jz 2f
    mov dl, 114
2:  mov byte ptr [rax + 1], dl
    mov dl, 45
    test ecx, 0xCC
    jz 3f
    mov dl, 119
3:  mov byte ptr [rax + 2], dl
    mov dl, 45
    test ecx, 0xF0
    jz 4f
    mov dl, 120
4:  mov byte ptr [rax + 3], dl
    mov byte ptr [rax + 4], 112
    mov byte ptr [rax + 5], 0
    mov rax, rbx
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_sock_send_bytes:               # socket, bytes, source line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    mov r12, [rsi]
    mov r13, [rsi + 8]
    mov r14, rdx
1:  mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    cmp rdx, 2147483647
    jbe 2f
    mov edx, 2147483647
2:  xor ecx, ecx
    call _w_send
    test eax, eax
    jg 4f
    jz 5f
    call WSAGetLastError
    cmp eax, 10004
    je 1b
    jmp 9f
4:  mov eax, eax
    add r12, rax
    sub r13, rax
    jnz 1b
    jmp 3f
5:  test r13, r13
    jz 3f
    jmp 9f
3:  add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_esend]
    mov rsi, r14
    call _bit_die

_bit_compiler_run_direct:                  # argv array -> status
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rsi
    cmp qword ptr [rdi + 8], 0
    je 1f
    call _bit_mas_argv
    mov r12, rax
    mov rdi, rax
    xor esi, esi
    mov rdx, rbx
    call _bit_spawn_status
    mov rbx, rax
    mov rdi, r12
    call _w_free
    mov rax, rbx
    jmp 2f
1:  mov edi, -1
    call _bit_wstatus
2:  add rsp, 32
    pop r12
    pop rbx
    pop rbp
    ret

_bit_mkdtemp:                      # template, source line -> owned directory path
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    mov rbx, rsi
    lea rsi, [rip + Lrt_empty]
    call _bit_cat
    mov r12, rax
    mov rdi, rax
    call _w_strlen
    cmp rax, 6
    jb 9f
    lea r13, [r12 + rax - 6]
    xor r15d, r15d
1:  cmp byte ptr [r13 + r15], 88
    jne 9f
    inc r15
    cmp r15, 6
    jb 1b
    xor r14d, r14d
2:  lea rdi, [rsp + 32]
    mov esi, 6
    call _w_getentropy
    test eax, eax
    jnz 9f
    xor r15d, r15d
    lea rdx, [rip + Lrt_tmpalphabet]
3:  movzx eax, byte ptr [rsp + r15 + 32]
    and eax, 63
    mov al, byte ptr [rdx + rax]
    mov byte ptr [r13 + r15], al
    inc r15
    cmp r15, 6
    jb 3b
    mov rcx, r12
    xor edx, edx
    call CreateDirectoryA
    test eax, eax
    jnz 6f
    call GetLastError
    cmp eax, 183                  # ERROR_ALREADY_EXISTS
    jne 9f
    inc r14
    cmp r14, 128
    jb 2b
9:  mov rdi, r12
    call _w_free
    lea rdi, [rip + Lrt_etmp]
    mov rsi, rbx
    call _bit_die
6:  mov rax, r12
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_os_procs:                     // source line -> PID and process name per line
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 360
    mov rbx, rdi
    mov ecx, 2
    xor edx, edx
    call CreateToolhelp32Snapshot
    cmp rax, -1
    je 8f
    mov r12, rax
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r13, rax
    mov dword ptr [rsp + 32], 304
    mov rcx, r12
    lea rdx, [rsp + 32]
    call Process32First
1:  test eax, eax
    jnz 11f
    call GetLastError
    cmp eax, 18                    # ERROR_NO_MORE_FILES
    je 6f
    mov rcx, r12
    call CloseHandle
    mov rdi, r13
    call _bit_procs_finish
    mov rdi, rax
    call _w_free
    jmp 8f
11: mov esi, dword ptr [rsp + 40]
    test esi, esi
    jz 2f
    mov rdi, r13
    lea rdx, [rsp + 76]
    mov rcx, rbx
    call _bit_procs_add
2:  mov rcx, r12
    lea rdx, [rsp + 32]
    call Process32Next
    jmp 1b
6:  mov rcx, r12
    call CloseHandle
    mov rdi, r13
    call _bit_procs_finish
    add rsp, 360
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_eprocs]
    mov rsi, rbx
    call _bit_die

_bit_proc_find:                     // rdi = имя, rsi = строка → pid первого процесса с таким именем (с .exe или без) или -1
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    lea rsi, [rip + Lrt_wp_exe]
    call _bit_cat
    mov r12, rax
    mov edi, 320
    call _bit_alloc
    mov r13, rax
    mov dword ptr [r13], 304
    mov ecx, 2
    xor edx, edx
    call CreateToolhelp32Snapshot
    cmp rax, -1
    je 8f
    mov r14, rax
    mov rcx, r14
    mov rdx, r13
    call Process32First
1:  test eax, eax
    jz 7f
    lea rcx, [r13 + 44]
    mov rdx, rbx
    call _stricmp
    test eax, eax
    jz 5f
    lea rcx, [r13 + 44]
    mov rdx, r12
    call _stricmp
    test eax, eax
    jz 5f
    mov rcx, r14
    mov rdx, r13
    call Process32Next
    jmp 1b
5:  mov ebx, dword ptr [r13 + 8]
    mov rcx, r14
    call CloseHandle
    mov eax, ebx
    jmp 9f
7:  mov rcx, r14
    call CloseHandle
8:  mov rax, -1
9:  add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_start:                    // rdi = команда, rsi = строка → pid запущенного процесса
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 88
    mov rbx, rdi
    mov r12, rsi
    cmp dword ptr [rbx], 0x63657865
    jne 1f
    cmp byte ptr [rbx + 4], 32
    jne 1f
    add rbx, 5
1:  mov rdi, rbx
    call _w_strlen
    mov rsi, rax
    mov rdi, rbx
    call _bit_substr
    mov r13, rax
    mov edi, 136
    call _bit_alloc
    mov rdx, rax
    xor ecx, ecx
2:  mov qword ptr [rdx + rcx*8], 0
    inc rcx
    cmp rcx, 17
    jl 2b
    mov dword ptr [rdx], 104
    mov [rsp + 80], rdx
    mov [rsp + 64], rdx
    lea rax, [rdx + 104]
    mov [rsp + 72], rax
    xor ecx, ecx
    mov rdx, r13
    xor r8d, r8d
    xor r9d, r9d
    mov qword ptr [rsp + 32], 0
    mov qword ptr [rsp + 40], 0
    mov qword ptr [rsp + 48], 0
    mov qword ptr [rsp + 56], 0
    call CreateProcessA
    test eax, eax
    jz 9f
    mov rdx, [rsp + 80]
    mov rcx, [rdx + 112]
    call CloseHandle
    mov rdx, [rsp + 80]
    mov eax, dword ptr [rdx + 120]
    add rsp, 88
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
9:  lea rdi, [rip + Lrt_wp_espawn]
    mov rsi, rbx
    mov rdx, r12
    call _bit_errpath

_bit_proc_alive:                    // rdi = pid → 1, если процесс работает
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 40
    mov ecx, 0x1000
    xor edx, edx
    mov r8d, edi
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rcx, rax
    lea rdx, [rsp + 32]
    call GetExitCodeProcess
    test eax, eax
    jz 7f
    mov rcx, rbx
    call CloseHandle
    xor eax, eax
    cmp dword ptr [rsp + 32], 259
    sete al
    jmp 9f
7:  mov rcx, rbx
    call CloseHandle
8:  xor eax, eax
9:  add rsp, 40
    pop rbx
    pop rbp
    ret

_bit_proc_name:                     // rdi = pid → имя файла без .exe или ""
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 40
    mov r12d, edi
    mov edi, 300
    call _bit_alloc
    mov r13, rax
    mov byte ptr [r13], 0
    mov ecx, 0x1000
    xor edx, edx
    mov r8d, r12d
    call OpenProcess
    test rax, rax
    jz 9f
    mov rbx, rax
    mov dword ptr [rsp + 32], 290
    mov rcx, rbx
    xor edx, edx
    mov r8, r13
    lea r9, [rsp + 32]
    call QueryFullProcessImageNameA
    mov r12d, eax
    mov rcx, rbx
    call CloseHandle
    test r12d, r12d
    jnz 1f
    mov byte ptr [r13], 0
    jmp 9f
1:  mov rax, r13
    mov rcx, r13
2:  movzx edx, byte ptr [rcx]
    test dl, dl
    jz 4f
    cmp dl, 92
    je 3f
    cmp dl, 47
    jne 31f
3:  lea rax, [rcx + 1]
31: inc rcx
    jmp 2b
4:  mov rdx, rcx
    sub rdx, rax
    cmp rdx, 4
    jl 6f
    mov r8d, dword ptr [rcx - 4]
    or r8d, 0x20202020
    cmp r8d, 0x6578652e
    jne 6f
    mov byte ptr [rcx - 4], 0
6:  mov rcx, r13
7:  movzx edx, byte ptr [rax]
    mov byte ptr [rcx], dl
    inc rax
    inc rcx
    test dl, dl
    jnz 7b
9:  mov rax, r13
    add rsp, 40
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

_bit_proc_wait:                     // rdi = pid → код выхода (ждёт завершения), -1 если процесс не открыть
    push rbp
    mov rbp, rsp
    push rbx
    sub rsp, 40
    mov ecx, 0x101000
    xor edx, edx
    mov r8d, edi
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rcx, rbx
    mov edx, -1
    call WaitForSingleObject
    mov rcx, rbx
    lea rdx, [rsp + 32]
    call GetExitCodeProcess
    mov rcx, rbx
    call CloseHandle
    mov eax, dword ptr [rsp + 32]
    mov [rip + Lrt_status], rax
    jmp 9f
8:  mov rax, -1
9:  add rsp, 40
    pop rbx
    pop rbp
    ret

_bit_proc_kill:                     // rdi = pid, rsi = строка: завершить процесс (код 143, как SIGTERM на Linux)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 40
    mov r12, rdi
    mov r13, rsi
    mov ecx, 1
    xor edx, edx
    mov r8d, r12d
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rcx, rbx
    mov edx, 143
    call TerminateProcess
    test eax, eax
    jz 7f
    mov rcx, rbx
    call CloseHandle
    add rsp, 40
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  lea rdi, [rip + Lrt_wp_ekill]
    mov rsi, r12
    mov rdx, r13
    mov rcx, rbx
    call _bit_wp_fail
8:  lea rdi, [rip + Lrt_wp_ekill]
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    call _bit_wp_fail

_bit_proc_read:                     // rdi = pid, rsi = адрес, rdx = сколько байт, rcx = строка → bytes
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov rdi, r14
    call _bit_bytes_new
    mov rbx, rax
    mov ecx, 0x10
    xor edx, edx
    mov r8d, r12d
    call OpenProcess
    test rax, rax
    jz 8f
    mov [rsp + 48], rax
    mov rcx, rax
    mov rdx, r13
    mov r8, [rbx]
    mov r9, [rbx + 8]
    lea rax, [rsp + 40]
    mov [rsp + 32], rax
    call ReadProcessMemory
    test eax, eax
    jz 7f
    mov rcx, [rsp + 48]
    call CloseHandle
    mov rax, rbx
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  lea rdi, [rip + Lrt_wp_eread]
    mov rsi, r12
    mov rdx, r15
    mov rcx, [rsp + 48]
    call _bit_wp_fail
8:  lea rdi, [rip + Lrt_wp_eread]
    mov rsi, r12
    mov rdx, r15
    xor ecx, ecx
    call _bit_wp_fail

_bit_proc_write:                    // rdi = pid, rsi = адрес, rdx = bytes, rcx = строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov ecx, 0x28
    xor edx, edx
    mov r8d, r12d
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rcx, rbx
    mov rdx, r13
    mov r8, [r14]
    mov r9, [r14 + 8]
    lea rax, [rsp + 40]
    mov [rsp + 32], rax
    call WriteProcessMemory
    test eax, eax
    jz 7f
    mov rcx, rbx
    call CloseHandle
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  lea rdi, [rip + Lrt_wp_ewrite]
    mov rsi, r12
    mov rdx, r15
    mov rcx, rbx
    call _bit_wp_fail
8:  lea rdi, [rip + Lrt_wp_ewrite]
    mov rsi, r12
    mov rdx, r15
    xor ecx, ecx
    call _bit_wp_fail

_bit_proc_read_num:                 // rdi = pid, rsi = адрес, rdx = строка → число (8 байт)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 64
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov ecx, 0x10
    xor edx, edx
    mov r8d, r12d
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rcx, rbx
    mov rdx, r13
    lea r8, [rsp + 48]
    mov r9d, 8
    lea rax, [rsp + 40]
    mov [rsp + 32], rax
    call ReadProcessMemory
    test eax, eax
    jz 7f
    mov rcx, rbx
    call CloseHandle
    mov rax, [rsp + 48]
    add rsp, 64
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  lea rdi, [rip + Lrt_wp_eread]
    mov rsi, r12
    mov rdx, r14
    mov rcx, rbx
    call _bit_wp_fail
8:  lea rdi, [rip + Lrt_wp_eread]
    mov rsi, r12
    mov rdx, r14
    xor ecx, ecx
    call _bit_wp_fail

_bit_proc_write_num:                // rdi = pid, rsi = адрес, rdx = число, rcx = строка
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    mov r12, rdi
    mov r13, rsi
    mov [rsp + 48], rdx
    mov r15, rcx
    mov ecx, 0x28
    xor edx, edx
    mov r8d, r12d
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rcx, rbx
    mov rdx, r13
    lea r8, [rsp + 48]
    mov r9d, 8
    lea rax, [rsp + 40]
    mov [rsp + 32], rax
    call WriteProcessMemory
    test eax, eax
    jz 7f
    mov rcx, rbx
    call CloseHandle
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
7:  lea rdi, [rip + Lrt_wp_ewrite]
    mov rsi, r12
    mov rdx, r15
    mov rcx, rbx
    call _bit_wp_fail
8:  lea rdi, [rip + Lrt_wp_ewrite]
    mov rsi, r12
    mov rdx, r15
    xor ecx, ecx
    call _bit_wp_fail

_bit_proc_maps:                     // rdi = pid, rsi = строка → mas строк "начало-конец rwxp" (выделенные регионы)
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120
    mov r12, rdi
    mov r13, rsi
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    mov ecx, 0x410
    xor edx, edx
    mov r8d, r12d
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    xor r15d, r15d
1:  mov rcx, rbx
    mov rdx, r15
    lea r8, [rsp + 48]
    mov r9d, 48
    call VirtualQueryEx
    test rax, rax
    jz 9f
    cmp dword ptr [rsp + 80], 0x1000
    jne 5f
    mov rdi, [rsp + 48]
    mov rsi, rdi
    add rsi, [rsp + 72]
    mov edx, dword ptr [rsp + 84]
    call _bit_wp_mapline
    mov rsi, rax
    mov rdi, r14
    mov rdx, r13
    call _bit_mas_add
5:  mov rax, [rsp + 48]
    add rax, [rsp + 72]
    cmp rax, r15
    jbe 9f
    mov r15, rax
    jmp 1b
9:  mov rcx, rbx
    call CloseHandle
    mov rax, r14
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_wp_eread]
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    call _bit_wp_fail

_bit_proc_scan:                     // rdi = pid, rsi = число, rdx = строка → mas адресов, где лежит это 8-байтное число
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120
    mov [rsp + 104], rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, -1
    xor esi, esi
    call _bit_mas_new
    mov r14, rax
    mov edi, 1048584
    call _bit_alloc
    mov [rsp + 96], rax
    mov ecx, 0x410
    xor edx, edx
    mov r8d, dword ptr [rsp + 104]
    call OpenProcess
    test rax, rax
    jz 8f
    mov rbx, rax
    xor r15d, r15d
1:  mov rcx, rbx
    mov rdx, r15
    lea r8, [rsp + 48]
    mov r9d, 48
    call VirtualQueryEx
    test rax, rax
    jz 9f
    mov rax, [rsp + 48]
    add rax, [rsp + 72]
    cmp rax, r15
    jbe 9f
    mov [rsp + 112], rax
    cmp dword ptr [rsp + 80], 0x1000
    jne 6f
    mov eax, dword ptr [rsp + 84]
    test eax, 0x100
    jnz 6f
    test eax, 0xEE
    jz 6f
    mov r15, [rsp + 48]
2:  mov rax, [rsp + 112]
    sub rax, r15
    jbe 6f
    cmp rax, 1048576
    jbe 21f
    mov rax, 1048576
21: mov [rsp + 56], rax
    mov rcx, rbx
    mov rdx, r15
    mov r8, [rsp + 96]
    mov r9, rax
    lea rax, [rsp + 40]
    mov [rsp + 32], rax
    call ReadProcessMemory
    test eax, eax
    jz 5f
    mov r9, [rsp + 40]
    cmp r9, 8
    jb 5f
    sub r9, 8
    mov r8, [rsp + 96]
    xor r10d, r10d
3:  cmp r10, r9
    ja 5f
    mov rax, [r8 + r10]
    cmp rax, r12
    jne 4f
    mov [rsp + 64], r10
    mov [rsp + 72], r9
    mov rsi, r15
    add rsi, r10
    mov rdi, r14
    mov rdx, r13
    call _bit_mas_add
    mov r10, [rsp + 64]
    mov r9, [rsp + 72]
    mov r8, [rsp + 96]
4:  inc r10
    jmp 3b
5:  mov rax, [rsp + 56]
    mov rcx, r15
    add rcx, rax
    cmp rcx, [rsp + 112]
    jae 6f
    cmp rax, 8
    jbe 51f
    sub rax, 7
51: add r15, rax
    jmp 2b
6:  mov r15, [rsp + 112]
    jmp 1b
9:  mov rcx, rbx
    call CloseHandle
    mov rax, r14
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
8:  lea rdi, [rip + Lrt_wp_eread]
    mov rsi, [rsp + 104]
    mov rdx, r13
    xor ecx, ecx
    call _bit_wp_fail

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
.p2align 2
Lrt_signalled: .long 0
Lrt_ready: .byte 0
.p2align 3
Lrt_tkey: .quad 0
.p2align 3
Lrt_slock: .zero 80
Lrt_thread_list: .quad 0
Lrt_thread_next: .quad 1
Lrt_recover: .quad 0
Lrt_owned: .quad 0
Lrt_errmsg: .quad 0
Lrt_errline: .quad 0
Lrt_errcode: .quad 0
Lrt_stderr: .quad 0
Lrt_wsa: .quad 0
Lrt_oldocp: .quad 0
Lrt_oldicp: .quad 0
.p2align 4
.p2align 3

.section .rdata
Lrt_oom: .asciz "ne hvataet pamyati"
Lrt_winhttp_dll: .asciz "winhttp.dll"
Lrt_wh_crack: .asciz "WinHttpCrackUrl"
Lrt_wh_open: .asciz "WinHttpOpen"
Lrt_wh_connect: .asciz "WinHttpConnect"
Lrt_wh_openrequest: .asciz "WinHttpOpenRequest"
Lrt_wh_send: .asciz "WinHttpSendRequest"
Lrt_wh_receive: .asciz "WinHttpReceiveResponse"
Lrt_wh_read: .asciz "WinHttpReadData"
Lrt_wh_query: .asciz "WinHttpQueryHeaders"
Lrt_wh_setoption: .asciz "WinHttpSetOption"
Lrt_wh_close: .asciz "WinHttpCloseHandle"
.p2align 1
Lrt_wh_agent: .short 98,105,116,47,49,46,48,0
Lrt_wh_get: .short 71,69,84,0
Lrt_wh_post: .short 80,79,83,84,0
Lrt_wh_content_type: .short 67,111,110,116,101,110,116,45,84,121,112,101,58,32,97,112,112,108,105,99,97,116,105,111,110,47,120,45,119,119,119,45,102,111,114,109,45,117,114,108,101,110,99,111,100,101,100,13,10,0
Lrt_iphlpapi: .asciz "iphlpapi.dll"
Lrt_icmp_create: .asciz "IcmpCreateFile"
Lrt_icmp_send: .asciz "IcmpSendEcho"
Lrt_icmp_close: .asciz "IcmpCloseHandle"
Lrt_icmp6_create: .asciz "Icmp6CreateFile"
Lrt_icmp6_send: .asciz "Icmp6SendEcho2"
Lrt_die: .asciz "\nRuntime error (line %lld): %s\n"
Lrt_lld: .asciz "%lld"
Lrt_g: .asciz "%.17g"
Lrt_decch: .asciz ".eni"
Lrt_dot0: .asciz ".0"
Lrt_true: .asciz "true"
Lrt_false: .asciz "false"
Lrt_lpar: .asciz "("
Lrt_rpar: .asciz ")"
Lrt_comma: .asciz ", "
Lrt_hex: .asciz "0123456789abcdef"
Lrt_empty: .asciz ""
Lrt_full: .asciz "the array is full \342\200\224 it already holds as many elements as its limit"
Lrt_ovf: .asciz "num overflow \342\200\224 the number does not fit"
Lrt_e8: .asciz "v bytes net 8 bajt s etogo nomera"
Lrt_enet: .asciz "cannot connect"
Lrt_elisten: .asciz "cannot open the port"
Lrt_eaccept: .asciz "error accepting a connection"
Lrt_esend: .asciz "send error"
Lrt_erecv: .asciz "receive error"
Lrt_edns: .asciz "cannot resolve the host address"
Lrt_ehttp: .asciz "HTTP request error"
Lrt_esignal: .asciz "cannot install the signal handler"
Lrt_ethread: .asciz "cannot create a thread"
Lrt_ewait_thread: .asciz "cannot wait for the thread"
Lrt_elisten_addr: .asciz "listen: invalid IPv4 address"
Lrt_peer_colon: .asciz ":"
Lrt_epeer: .asciz "cannot get the peer address"
Lrt_remove_home: .asciz "HOME"
Lrt_remove_profile: .asciz "USERPROFILE"
Lrt_ermhome: .asciz "remove_all: cannot remove the home folder: "
Lrt_ermroot: .asciz "remove_all: cannot remove the root, an empty path, . or ..: "
Lrt_ermtree: .asciz "cannot remove the folder with its contents: "
Lrt_epermread: .asciz "cannot read permissions: "
Lrt_epermwrite: .asciz "cannot change permissions: "
Lrt_ecwd: .asciz "cannot get the current folder"
Lrt_ego: .asciz "cannot change folder: "
Lrt_eenv: .asciz "cannot set the environment variable: "
Lrt_wp_exe: .asciz ".exe"
Lrt_wp_code: .asciz ", error code "
Lrt_wp_eread: .asciz "cannot read memory of process "
Lrt_wp_ewrite: .asciz "cannot write to memory of process "
Lrt_wp_ekill: .asciz "cannot stop process "
Lrt_wp_espawn: .asciz "cannot start: "
Lrt_rb: .asciz "rb"
Lrt_wb: .asciz "wb"
Lrt_r: .asciz "r"
Lrt_star: .asciz "\134*"
Lrt_userenv: .asciz "USERNAME"
Lrt_pspc: .asciz " "
Lrt_pnl: .asciz "\012"
Lrt_eprocs: .asciz "os >> procs: cannot list processes"
Lrt_etmp: .asciz "cannot create temporary directory"
Lrt_tmpalphabet: .asciz "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
Lrt_eof: .asciz "input ended while the program was waiting for a value"
Lrt_numr: .asciz "a whole number from %lld to %lld is needed, try again: "
Lrt_num: .asciz "a whole number is needed, try again: "
Lrt_decr: .asciz "a number from %g to %g is needed, try again: "
Lrt_dec: .asciz "a number is needed, try again: "
Lrt_boolm: .asciz "true or false (yes/no) is needed, try again: "
Lrt_da: .asciz "yes"
Lrt_net: .asciz "no"
Lrt_1: .asciz "1"
Lrt_0: .asciz "0"
Lrt_eopen: .asciz "cannot open file: "
Lrt_eread: .asciz "cannot read file: "
Lrt_ewrite: .asciz "cannot write to file: "
Lrt_enotfile: .asciz "not a file: "
Lrt_echunk: .asciz "offset and size must not be negative"
Lrt_erecv_timeout: .asciz "recv timed out"
Lrt_erecv_args: .asciz "recv: razmer 1..2147483647, ozhidanie 0..2147483647 ms"
Lrt_econn_timeout: .asciz "connection timed out"
Lrt_econn_args: .asciz "connect: timeout from 0 to 2147483647 ms"
Lrt_enotdir: .asciz "not a folder: "
Lrt_erm: .asciz "cannot delete: "
Lrt_emv: .asciz "cannot move: "
Lrt_emk: .asciz "cannot create folder: "
Lrt_edir: .asciz "cannot open folder: "
Lrt_slash: .asciz "/"
Lrt_w: .asciz "wb"
Lrt_a: .asciz "ab"
Lrt_erun: .asciz "cannot run command: "
Lrt_cls: .asciz "\033[2J\033[H"
Lrt_fmt_s: .asciz "%s"
Lrt_dashdash: .asciz " -- "
Lrt_gp: .asciz "%.*g"
Lrt_fp: .asciz "%.*f"
Lrt_ecode_empty: .asciz "code: empty string"
Lrt_echar_range: .asciz "char: character code from 0 to 1114111"
Lrt_epad_width: .asciz "pad: width from 0 to 1000000"
Lrt_epad_count: .asciz "repeat: count from 0 to 100000000"
Lrt_ehex_width: .asciz "hex: width from 0 to 64"
Lrt_efixed_places: .asciz "fixed: digits from 0 to 17"
Lrt_cpucmd: .asciz ""
Lrt_memsize: .asciz ""
Lrt_vmps: .asciz ""
Lrt_curlget: .asciz "curl -sS -L -- "
Lrt_curlout: .asciz "curl -sS -L -o "
Lrt_curlpost: .asciz "curl -sS -L -d "
Lrt_pingcmd: .asciz "ping -n 1 "
Lrt_quiet: .asciz " >nul 2>&1"
Lrt_curl: .asciz "curl"
Lrt_sS: .asciz "-sS"
Lrt_L: .asciz "-L"
Lrt_ddp: .asciz "--"
Lrt_d: .asciz "-d"
Lrt_o: .asciz "-o"
Lrt_pingp: .asciz "ping"
Lrt_pingc: .asciz "-n"
Lrt_nul: .asciz "NUL"
Lrt_copy_suffix: .asciz ".bit-copy-XXXXXX"
Lrt_badnum: .asciz "invalid num: expected a decimal integer in range"
Lrt_random_bounds: .asciz "random: expected minimum <= maximum"
Lrt_random_entropy: .asciz "random: cannot read system entropy"
.text

# Generated by tools/make_channels.py; do not edit.
	.def	@feat.00;
	.scl	3;
	.type	0;
	.endef
	.globl	@feat.00
@feat.00 = 0
	.def	_bit_chan_destroy;
	.scl	2;
	.type	32;
	.endef
	.text
	.globl	_bit_chan_destroy               # -- Begin function _bit_chan_destroy
	.p2align	4
_bit_chan_destroy:                      # @_bit_chan_destroy
# %bb.0:
	sub	rsp, 40
	cmp	qword ptr [rdi + 48], 0
	je	.Lbit_chan_BB0_2
# %bb.1:
	lea	rcx, [rdi + 56]
	call	DeleteCriticalSection
.Lbit_chan_BB0_2:
	mov	rcx, qword ptr [rdi]
	call	free
	mov	rcx, rdi
	call	free
	add	rsp, 40
	ret
                                        # -- End function
	.def	_bit_chan_new;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_chan_new                   # -- Begin function _bit_chan_new
	.p2align	4
_bit_chan_new:                          # @_bit_chan_new
# %bb.0:
	push	r14
	push	rbx
	sub	rsp, 40
	mov	rbx, rdx
	movabs	rax, -1152921504606846976
	lea	rcx, [rdi + rax]
	inc	rax
	cmp	rcx, rax
	jb	.Lbit_chan_BB1_5
# %bb.1:
	mov	ecx, 1
	mov	edx, 264
	call	calloc
	test	rax, rax
	je	.Lbit_chan_BB1_6
# %bb.2:
	mov	r14, rax
	lea	rcx, [8*rdi]
	call	malloc
	mov	qword ptr [r14], rax
	test	rax, rax
	je	.Lbit_chan_BB1_7
# %bb.3:
	mov	qword ptr [r14 + 8], rdi
	mov	qword ptr [r14 + 40], rsi
	lea	rcx, [r14 + 56]
	xor	edx, edx
	xor	r8d, r8d
	call	InitializeCriticalSectionEx
	test	eax, eax
	je	.Lbit_chan_BB1_4
# %bb.8:
	mov	qword ptr [r14 + 48], 1
	lea	rcx, [r14 + 136]
	call	InitializeConditionVariable
	mov	qword ptr [r14 + 48], 2
	mov	rcx, r14
	add	rcx, 200
	call	InitializeConditionVariable
	mov	qword ptr [r14 + 48], 3
	mov	esi, 6
	mov	rdi, r14
	add	rsp, 40
	pop	rbx
	pop	r14
	jmp	_bit_mas_register               # TAILCALL
.Lbit_chan_BB1_5:
	lea	rdi, [rip + .Lbit_chan_.str]
	mov	rsi, rbx
	call	_bit_die
.Lbit_chan_BB1_6:
	lea	rdi, [rip + .Lbit_chan_.str.1]
	mov	rsi, rbx
	call	_bit_die
.Lbit_chan_BB1_7:
	mov	rcx, r14
	call	free
	lea	rdi, [rip + .Lbit_chan_.str.2]
	mov	rsi, rbx
	call	_bit_die
.Lbit_chan_BB1_4:
	mov	rdi, r14
	call	_bit_chan_destroy
	lea	rdi, [rip + .Lbit_chan_.str.3]
	mov	rsi, rbx
	call	_bit_die
                                        # -- End function
	.def	_bit_chan_send;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_chan_send                  # -- Begin function _bit_chan_send
	.p2align	4
_bit_chan_send:                         # @_bit_chan_send
# %bb.0:
	push	r15
	push	r14
	push	rbx
	sub	rsp, 32
	mov	rbx, rdx
	lea	r14, [rdi + 56]
	mov	rcx, r14
	call	EnterCriticalSection
	lea	r15, [rdi + 200]
	.p2align	4
.Lbit_chan_BB2_1:                                # =>This Inner Loop Header: Depth=1
	mov	rcx, qword ptr [rdi + 8]
	mov	rax, qword ptr [rdi + 16]
	cmp	rax, rcx
	jne	.Lbit_chan_BB2_5
# %bb.2:                                #   in Loop: Header=BB2_1 Depth=1
	cmp	qword ptr [rdi + 32], 0
	jne	.Lbit_chan_BB2_5
# %bb.3:                                #   in Loop: Header=BB2_1 Depth=1
	mov	rcx, r15
	mov	rdx, r14
	mov	r8d, -1
	call	SleepConditionVariableCS
	test	eax, eax
	jne	.Lbit_chan_BB2_1
# %bb.4:
	mov	rcx, r14
	call	unlock
	lea	rdi, [rip + .Lbit_chan_.str.4]
	mov	rsi, rbx
	call	_bit_die
.Lbit_chan_BB2_5:
	cmp	qword ptr [rdi + 32], 0
	jne	.Lbit_chan_BB2_7
# %bb.6:
	add	rax, qword ptr [rdi + 24]
	xor	edx, edx
	cmp	rax, rcx
	cmovae	rdx, rcx
	sub	rax, rdx
	mov	rcx, qword ptr [rdi]
	mov	qword ptr [rcx + 8*rax], rsi
	inc	qword ptr [rdi + 16]
	add	rdi, 136
	mov	rcx, rdi
	call	WakeConditionVariable
	mov	rcx, r14
	call	LeaveCriticalSection
	add	rsp, 32
	pop	rbx
	pop	r14
	pop	r15
	ret
.Lbit_chan_BB2_7:
	mov	rcx, r14
	call	unlock
	lea	rdi, [rip + .Lbit_chan_.str.5]
	mov	rsi, rbx
	call	_bit_die
                                        # -- End function
	.def	unlock;
	.scl	3;
	.type	32;
	.endef
	.p2align	4                               # -- Begin function unlock
unlock:                                 # @unlock
# %bb.0:
	jmp	LeaveCriticalSection            # TAILCALL
                                        # -- End function
	.def	_bit_chan_recv;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_chan_recv                  # -- Begin function _bit_chan_recv
	.p2align	4
_bit_chan_recv:                         # @_bit_chan_recv
# %bb.0:
	push	rbp
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	sub	rsp, 40
	mov	r15, rsi
	mov	r12, rdi
	lea	r14, [rdi + 56]
	mov	rcx, r14
	call	EnterCriticalSection
	lea	r13, [rdi + 136]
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
	mov	rcx, r13
	mov	rdx, r14
	mov	r8d, -1
	call	SleepConditionVariableCS
	test	eax, eax
	jne	.Lbit_chan_BB4_1
	jmp	.Lbit_chan_BB4_15
.Lbit_chan_BB4_4:                                #   in Loop: Header=BB4_1 Depth=1
	test	rbx, rbx
	jne	.Lbit_chan_BB4_12
# %bb.5:                                #   in Loop: Header=BB4_1 Depth=1
	cmp	qword ptr [r12 + 40], 0
	jne	.Lbit_chan_BB4_12
# %bb.6:                                #   in Loop: Header=BB4_1 Depth=1
	mov	rcx, r14
	call	LeaveCriticalSection
	mov	ecx, 8
	call	malloc
	test	rax, rax
	je	.Lbit_chan_BB4_18
# %bb.7:                                #   in Loop: Header=BB4_1 Depth=1
	mov	rbx, rax
	mov	qword ptr [rax], 0
	mov	rdi, rax
	mov	rsi, rbp
	call	_bit_mas_register
	mov	rcx, r14
	call	EnterCriticalSection
	jmp	.Lbit_chan_BB4_1
.Lbit_chan_BB4_8:
	mov	rcx, r14
	call	LeaveCriticalSection
	test	rbx, rbx
	je	.Lbit_chan_BB4_10
# %bb.9:
	mov	rdi, rbx
	call	_bit_mas_release
.Lbit_chan_BB4_10:
	xor	eax, eax
.Lbit_chan_BB4_11:
	add	rsp, 40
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
	mov	rsi, qword ptr [rcx + 8*rdx]
	inc	rdx
	xor	ecx, ecx
	cmp	rdx, qword ptr [r12 + 8]
	cmovne	rcx, rdx
	mov	qword ptr [r12 + 24], rcx
	dec	rax
	mov	qword ptr [r12 + 16], rax
	add	r12, 200
	mov	rcx, r12
	call	WakeConditionVariable
	mov	rcx, r14
	call	LeaveCriticalSection
	test	rbx, rbx
	je	.Lbit_chan_BB4_14
# %bb.13:
	mov	qword ptr [rbx], rsi
	mov	rax, rbx
	jmp	.Lbit_chan_BB4_11
.Lbit_chan_BB4_14:
	mov	rax, rsi
	inc	rax
	jmp	.Lbit_chan_BB4_11
.Lbit_chan_BB4_15:
	mov	rcx, r14
	call	LeaveCriticalSection
	test	rbx, rbx
	je	.Lbit_chan_BB4_17
# %bb.16:
	mov	rdi, rbx
	call	_bit_mas_release
.Lbit_chan_BB4_17:
	lea	rdi, [rip + .Lbit_chan_.str.6]
	mov	rsi, r15
	call	_bit_die
.Lbit_chan_BB4_18:
	lea	rdi, [rip + .Lbit_chan_.str.7]
	mov	rsi, r15
	call	_bit_die
                                        # -- End function
	.def	_bit_chan_close;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_chan_close                 # -- Begin function _bit_chan_close
	.p2align	4
_bit_chan_close:                        # @_bit_chan_close
# %bb.0:
	sub	rsp, 40
	lea	rsi, [rdi + 56]
	mov	rcx, rsi
	call	EnterCriticalSection
	mov	qword ptr [rdi + 32], 1
	lea	rcx, [rdi + 136]
	call	WakeAllConditionVariable
	lea	rcx, [rdi + 200]
	call	WakeAllConditionVariable
	mov	rcx, rsi
	call	LeaveCriticalSection
	add	rsp, 40
	ret
                                        # -- End function
	.section	.rdata,"dr"
.Lbit_chan_.str:                                 # @.str
	.asciz	"channel capacity must be positive and fit in memory"

.Lbit_chan_.str.1:                               # @.str.1
	.asciz	"cannot allocate channel"

.Lbit_chan_.str.2:                               # @.str.2
	.asciz	"cannot allocate channel buffer"

.Lbit_chan_.str.3:                               # @.str.3
	.asciz	"cannot initialize channel synchronization"

.Lbit_chan_.str.4:                               # @.str.4
	.asciz	"channel send wait failed"

.Lbit_chan_.str.5:                               # @.str.5
	.asciz	"cannot send to a closed channel"

.Lbit_chan_.str.6:                               # @.str.6
	.asciz	"channel receive wait failed"

.Lbit_chan_.str.7:                               # @.str.7
	.asciz	"cannot allocate channel result"

	.p2align	4, 0x0                          # @chan_scalar_kind
chan_scalar_kind:
	.quad	1                               # 0x1
	.quad	0                               # 0x0

	.section	.debug$S,"dr"
	.p2align	2, 0x0
	.long	4                               # Debug section magic
	.long	241
	.long	.Lbit_chan_tmp1-.Lbit_chan_tmp0                   # Subsection size
.Lbit_chan_tmp0:
	.short	.Lbit_chan_tmp3-.Lbit_chan_tmp2                   # Record length
.Lbit_chan_tmp2:
	.short	4353                            # Record kind: S_OBJNAME
	.long	0                               # Signature
	.byte	0                               # Object name
	.p2align	2, 0x0
.Lbit_chan_tmp3:
	.short	.Lbit_chan_tmp5-.Lbit_chan_tmp4                   # Record length
.Lbit_chan_tmp4:
	.short	4412                            # Record kind: S_COMPILE3
	.long	0                               # Flags and language
	.short	208                             # CPUType
	.short	0                               # Frontend version
	.short	0
	.short	0
	.short	0
	.short	65535                           # Backend version
	.short	0
	.short	0
	.short	0
	.byte	0                               # Null-terminated compiler version string
	.p2align	2, 0x0
.Lbit_chan_tmp5:
.Lbit_chan_tmp1:
	.p2align	2, 0x0
.text

# Generated by tools/make_locks.py; do not edit.
	.def	@feat.00;
	.scl	3;
	.type	0;
	.endef
	.globl	@feat.00
@feat.00 = 0
	.def	_bit_user_lock_new;
	.scl	2;
	.type	32;
	.endef
	.text
	.globl	_bit_user_lock_new              # -- Begin function _bit_user_lock_new
	.p2align	4
_bit_user_lock_new:                     # @_bit_user_lock_new
# %bb.0:
	sub	rsp, 40
	mov	ecx, 1
	mov	edx, 168
	call	calloc
	test	rax, rax
	je	.Lbit_user_lock_BB0_4
# %bb.1:
	mov	rsi, rax
	mov	rcx, rax
	xor	edx, edx
	xor	r8d, r8d
	call	InitializeCriticalSectionEx
	test	eax, eax
	je	.Lbit_user_lock_BB0_5
# %bb.2:
	mov	rcx, rsi
	add	rcx, 80
	xor	edx, edx
	xor	r8d, r8d
	call	InitializeCriticalSectionEx
	test	eax, eax
	je	.Lbit_user_lock_BB0_6
# %bb.3:
	mov	rax, rsi
	add	rsp, 40
	ret
.Lbit_user_lock_BB0_4:
	lea	rdi, [rip + .Lbit_user_lock_.str]
	xor	esi, esi
	call	_bit_die
.Lbit_user_lock_BB0_5:
	mov	rcx, rsi
	call	free
	lea	rdi, [rip + .Lbit_user_lock_.str.1]
	xor	esi, esi
	call	_bit_die
.Lbit_user_lock_BB0_6:
	mov	rcx, rsi
	call	destroy
	mov	rcx, rsi
	call	free
	lea	rdi, [rip + .Lbit_user_lock_.str.2]
	xor	esi, esi
	call	_bit_die
                                        # -- End function
	.def	destroy;
	.scl	3;
	.type	32;
	.endef
	.p2align	4                               # -- Begin function destroy
destroy:                                # @destroy
# %bb.0:
	jmp	DeleteCriticalSection           # TAILCALL
                                        # -- End function
	.def	_bit_user_lock_enter;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_user_lock_enter            # -- Begin function _bit_user_lock_enter
	.p2align	4
_bit_user_lock_enter:                   # @_bit_user_lock_enter
# %bb.0:
	push	r15
	push	r14
	push	r12
	push	rbx
	sub	rsp, 40
	mov	rbx, rsi
	test	rdi, rdi
	je	.Lbit_user_lock_BB2_6
# %bb.1:
	mov	r14, rdi
	call	_bit_tstate
	cmp	qword ptr [rax + 40], 0
	jne	.Lbit_user_lock_BB2_4
# %bb.2:
	mov	r15, rax
	call	_bit_lock
	mov	r12, qword ptr [rip + next_owner]
	inc	r12
	je	.Lbit_user_lock_BB2_7
# %bb.3:
	mov	qword ptr [rip + next_owner], r12
	call	_bit_unlock
	mov	rax, r15
	mov	qword ptr [r15 + 40], r12
.Lbit_user_lock_BB2_4:
	mov	rdi, qword ptr [rax + 40]
	lea	rsi, [r14 + 80]
	mov	rcx, rsi
	call	EnterCriticalSection
	mov	r15, qword ptr [r14 + 160]
	mov	rcx, rsi
	call	LeaveCriticalSection
	cmp	r15, rdi
	je	.Lbit_user_lock_BB2_8
# %bb.5:
	mov	rcx, r14
	call	EnterCriticalSection
	mov	rcx, rsi
	call	EnterCriticalSection
	mov	qword ptr [r14 + 160], rdi
	mov	rcx, rsi
	call	LeaveCriticalSection
	add	rsp, 40
	pop	rbx
	pop	r12
	pop	r14
	pop	r15
	ret
.Lbit_user_lock_BB2_6:
	lea	rdi, [rip + .Lbit_user_lock_.str.3]
	mov	rsi, rbx
	call	_bit_die
.Lbit_user_lock_BB2_8:
	lea	rdi, [rip + .Lbit_user_lock_.str.5]
	mov	rsi, rbx
	call	_bit_die
.Lbit_user_lock_BB2_7:
	call	_bit_unlock
	lea	rdi, [rip + .Lbit_user_lock_.str.10]
	mov	rsi, rbx
	call	_bit_die
                                        # -- End function
	.def	_bit_user_lock_leave;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_user_lock_leave            # -- Begin function _bit_user_lock_leave
	.p2align	4
_bit_user_lock_leave:                   # @_bit_user_lock_leave
# %bb.0:
	push	rbp
	push	r15
	push	r14
	push	r12
	push	rbx
	sub	rsp, 32
	mov	rbx, rsi
	test	rdi, rdi
	je	.Lbit_user_lock_BB3_12
# %bb.1:
	mov	r14, rdi
	call	_bit_tstate
	cmp	qword ptr [rax + 40], 0
	jne	.Lbit_user_lock_BB3_4
# %bb.2:
	mov	r15, rax
	call	_bit_lock
	mov	r12, qword ptr [rip + next_owner]
	inc	r12
	je	.Lbit_user_lock_BB3_13
# %bb.3:
	mov	qword ptr [rip + next_owner], r12
	call	_bit_unlock
	mov	rax, r15
	mov	qword ptr [r15 + 40], r12
.Lbit_user_lock_BB3_4:
	mov	rdi, qword ptr [rax + 40]
	lea	rsi, [r14 + 80]
	mov	rcx, rsi
	call	EnterCriticalSection
	mov	rax, qword ptr [r14 + 160]
	test	rax, rax
	je	.Lbit_user_lock_BB3_7
# %bb.5:
	cmp	rax, rdi
	jne	.Lbit_user_lock_BB3_8
# %bb.6:
	mov	rcx, r14
	call	LeaveCriticalSection
	mov	qword ptr [r14 + 160], 0
	mov	bpl, 1
	xor	edi, edi
	jmp	.Lbit_user_lock_BB3_10
.Lbit_user_lock_BB3_7:
	lea	rdi, [rip + .Lbit_user_lock_.str.7]
	jmp	.Lbit_user_lock_BB3_9
.Lbit_user_lock_BB3_8:
	lea	rdi, [rip + .Lbit_user_lock_.str.8]
.Lbit_user_lock_BB3_9:
	xor	ebp, ebp
.Lbit_user_lock_BB3_10:
	mov	rcx, rsi
	call	LeaveCriticalSection
	test	bpl, bpl
	je	.Lbit_user_lock_BB3_14
# %bb.11:
	add	rsp, 32
	pop	rbx
	pop	r12
	pop	r14
	pop	r15
	pop	rbp
	ret
.Lbit_user_lock_BB3_12:
	lea	rdi, [rip + .Lbit_user_lock_.str.3]
	mov	rsi, rbx
	call	_bit_die
.Lbit_user_lock_BB3_13:
	call	_bit_unlock
	lea	rdi, [rip + .Lbit_user_lock_.str.10]
.Lbit_user_lock_BB3_14:
	mov	rsi, rbx
	call	_bit_die
                                        # -- End function
	.section	.rdata,"dr"
.Lbit_user_lock_.str:                                 # @.str
	.asciz	"out of memory"

.Lbit_user_lock_.str.1:                               # @.str.1
	.asciz	"cannot create lock"

.Lbit_user_lock_.str.2:                               # @.str.2
	.asciz	"cannot create lock metadata"

.Lbit_user_lock_.str.3:                               # @.str.3
	.asciz	"invalid lock"

.Lbit_user_lock_.str.5:                               # @.str.5
	.asciz	"cannot enter a lock recursively"

.Lbit_user_lock_.str.7:                               # @.str.7
	.asciz	"cannot leave an unlocked lock"

.Lbit_user_lock_.str.8:                               # @.str.8
	.asciz	"cannot leave a lock owned by another thread"

	.lcomm	next_owner,8,8                  # @next_owner
.Lbit_user_lock_.str.10:                              # @.str.10
	.asciz	"lock owner tokens exhausted"

	.section	.debug$S,"dr"
	.p2align	2, 0x0
	.long	4                               # Debug section magic
	.long	241
	.long	.Lbit_user_lock_tmp1-.Lbit_user_lock_tmp0                   # Subsection size
.Lbit_user_lock_tmp0:
	.short	.Lbit_user_lock_tmp3-.Lbit_user_lock_tmp2                   # Record length
.Lbit_user_lock_tmp2:
	.short	4353                            # Record kind: S_OBJNAME
	.long	0                               # Signature
	.byte	0                               # Object name
	.p2align	2, 0x0
.Lbit_user_lock_tmp3:
	.short	.Lbit_user_lock_tmp5-.Lbit_user_lock_tmp4                   # Record length
.Lbit_user_lock_tmp4:
	.short	4412                            # Record kind: S_COMPILE3
	.long	0                               # Flags and language
	.short	208                             # CPUType
	.short	0                               # Frontend version
	.short	0
	.short	0
	.short	0
	.short	65535                           # Backend version
	.short	0
	.short	0
	.short	0
	.byte	0                               # Null-terminated compiler version string
	.p2align	2, 0x0
.Lbit_user_lock_tmp5:
.Lbit_user_lock_tmp1:
	.p2align	2, 0x0
.text

# Generated by tools/make_decimal.py; do not edit.
	.def	@feat.00;
	.scl	3;
	.type	0;
	.endef
	.globl	@feat.00
@feat.00 = 0
	.def	_bit_try_dec;
	.scl	2;
	.type	32;
	.endef
	.text
	.globl	_bit_try_dec                    # -- Begin function _bit_try_dec
	.p2align	4
_bit_try_dec:                           # @_bit_try_dec
# %bb.0:
	push	rbx
	sub	rsp, 48
	mov	rbx, rdi
	call	_errno
	mov	rdi, rax
	mov	dword ptr [rax], 0
	lea	rdx, [rsp + 40]
	mov	rcx, rbx
	call	strtod
	mov	rax, qword ptr [rsp + 40]
	cmp	rax, rbx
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
	mov	qword ptr [rsp + 40], rax
	mov	eax, dword ptr [rdi]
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
	movq	qword ptr [rsi], xmm0
	mov	eax, 1
	jmp	.Lbit_decimal_BB0_9
.Lbit_decimal_BB0_7:
	mov	qword ptr [rsp + 40], rax
.Lbit_decimal_BB0_8:
	xor	eax, eax
.Lbit_decimal_BB0_9:
	add	rsp, 48
	pop	rbx
	ret
                                        # -- End function
	.def	_bit_str_dec_checked;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_str_dec_checked            # -- Begin function _bit_str_dec_checked
	.p2align	4
_bit_str_dec_checked:                   # @_bit_str_dec_checked
# %bb.0:
	push	rbx
	sub	rsp, 48
	mov	rbx, rdi
	call	_errno
	mov	rdi, rax
	mov	dword ptr [rax], 0
	lea	rdx, [rsp + 40]
	mov	rcx, rbx
	call	strtod
	mov	rax, qword ptr [rsp + 40]
	mov	cl, 1
	cmp	rax, rbx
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
	mov	qword ptr [rsp + 40], rax
	mov	edx, dword ptr [rdi]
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
	mov	qword ptr [rsp + 40], rax
.Lbit_decimal_BB1_7:
                                        # implicit-def: $rax
.Lbit_decimal_BB1_8:
	test	cl, cl
	jne	.Lbit_decimal_BB1_11
# %bb.9:
	add	rsp, 48
	pop	rbx
	ret
.Lbit_decimal_BB1_11:
	lea	rdi, [rip + .Lbit_decimal_.str]
	call	_bit_die
                                        # -- End function
	.section	.rdata,"dr"
.Lbit_decimal_.str:                                 # @.str
	.asciz	"cannot convert string to dec"

	.section	.debug$S,"dr"
	.p2align	2, 0x0
	.long	4                               # Debug section magic
	.long	241
	.long	.Lbit_decimal_tmp1-.Lbit_decimal_tmp0                   # Subsection size
.Lbit_decimal_tmp0:
	.short	.Lbit_decimal_tmp3-.Lbit_decimal_tmp2                   # Record length
.Lbit_decimal_tmp2:
	.short	4353                            # Record kind: S_OBJNAME
	.long	0                               # Signature
	.byte	0                               # Object name
	.p2align	2, 0x0
.Lbit_decimal_tmp3:
	.short	.Lbit_decimal_tmp5-.Lbit_decimal_tmp4                   # Record length
.Lbit_decimal_tmp4:
	.short	4412                            # Record kind: S_COMPILE3
	.long	0                               # Flags and language
	.short	208                             # CPUType
	.short	0                               # Frontend version
	.short	0
	.short	0
	.short	0
	.short	65535                           # Backend version
	.short	0
	.short	0
	.short	0
	.byte	0                               # Null-terminated compiler version string
	.p2align	2, 0x0
.Lbit_decimal_tmp5:
.Lbit_decimal_tmp1:
	.p2align	2, 0x0
.text

# Generated by tools/make_windows_window.py; do not edit.
	.text
	.def	"font_done";	.scl	3;	.type	32;	.endef
"font_done":
	push	rbx
	sub	rsp, 32
	mov	rbx, rcx
	mov	rdx, QWORD PTR 16[rcx]
	test	rdx, rdx
	je	.Lbit_window_2
	mov	rcx, QWORD PTR [rcx]
	call	[QWORD PTR "api"[rip+232]]
.Lbit_window_2:
	mov	rcx, QWORD PTR 8[rbx]
	test	rcx, rcx
	je	.Lbit_window_3
	call	[QWORD PTR "api"[rip+240]]
.Lbit_window_3:
	mov	rcx, QWORD PTR [rbx]
	test	rcx, rcx
	je	.Lbit_window_1
	call	[QWORD PTR "api"[rip+248]]
.Lbit_window_1:
	add	rsp, 32
	pop	rbx
	ret
	.def	"size_of";	.scl	3;	.type	32;	.endef
"size_of":
	push	rdi
	push	rsi
	push	rbx
	sub	rsp, 48
	mov	rbx, rcx
	mov	rdi, rdx
	mov	rsi, r8
	lea	rdx, 32[rsp]
	mov	rcx, QWORD PTR [rcx]
	call	[QWORD PTR "api"[rip]]
	test	eax, eax
	je	.Lbit_window_14
	mov	rcx, QWORD PTR [rbx]
	call	[QWORD PTR "api"[rip+8]]
	mov	edx, eax
	mov	eax, 0
	test	edx, edx
	jne	.Lbit_window_9
	mov	eax, DWORD PTR 40[rsp]
	sub	eax, DWORD PTR 32[rsp]
.Lbit_window_9:
	mov	DWORD PTR [rdi], eax
	mov	rcx, QWORD PTR [rbx]
	call	[QWORD PTR "api"[rip+8]]
	mov	edx, eax
	mov	eax, 0
	test	edx, edx
	jne	.Lbit_window_10
	mov	eax, DWORD PTR 44[rsp]
	sub	eax, DWORD PTR 36[rsp]
.Lbit_window_10:
	mov	DWORD PTR [rsi], eax
.Lbit_window_6:
	add	rsp, 48
	pop	rbx
	pop	rsi
	pop	rdi
	ret
.Lbit_window_14:
	mov	DWORD PTR [rsi], 0
	mov	DWORD PTR [rdi], 0
	jmp	.Lbit_window_6
	.def	"typed_repeat";	.scl	3;	.type	32;	.endef
"typed_repeat":
	push	r12
	push	rbp
	push	rdi
	push	rsi
	push	rbx
	mov	rax, rcx
	mov	r11d, 257
	cmp	r8d, r11d
	cmovbe	r11d, r8d
	test	r8d, r8d
	mov	ecx, 1
	cmove	r11d, ecx
	lea	ecx, -55296[rdx]
	cmp	ecx, 2047
	setbe	cl
	cmp	edx, 1114111
	seta	r8b
	cmp	edx, 31
	setbe	sil
	cmp	edx, 9
	setne	r9b
	and	esi, r9d
	cmp	edx, 13
	mov	ebp, 10
	cmovne	ebp, edx
	mov	ebx, ecx
	or	bl, r8b
	mov	ecx, 65533
	cmovne	edx, ecx
	lea	edi, -127[rdx]
	mov	ecx, 0
	jmp	.Lbit_window_25
.Lbit_window_17:
	cmp	edi, 32
	jbe	.Lbit_window_19
	mov	r8d, DWORD PTR 2648[rax]
	cmp	r8d, 255
	ja	.Lbit_window_27
	mov	r10d, DWORD PTR 2644[rax]
	cmp	edx, 127
	jbe	.Lbit_window_34
	cmp	edx, 2047
	ja	.Lbit_window_23
	mov	r12d, r10d
	mov	r9d, edx
	shr	r9d, 6
	or	r9d, -64
	mov	BYTE PTR 1617[rax+r12], r9b
	lea	r9d, 2[r10]
	lea	r12d, 1[r10]
	mov	r10d, edx
	and	r10d, 63
	or	r10d, -128
	mov	BYTE PTR 1617[rax+r12], r10b
	jmp	.Lbit_window_22
.Lbit_window_27:
	mov	DWORD PTR 2660[rax], 1
	jmp	.Lbit_window_19
.Lbit_window_34:
	mov	r12d, edx
	jmp	.Lbit_window_26
.Lbit_window_23:
	cmp	edx, 65535
	ja	.Lbit_window_24
	mov	r12d, r10d
	mov	r9d, edx
	shr	r9d, 12
	or	r9d, -32
	mov	BYTE PTR 1617[rax+r12], r9b
	lea	r12d, 1[r10]
	mov	r9d, edx
	shr	r9d, 6
	and	r9d, 63
	or	r9d, -128
	mov	BYTE PTR 1617[rax+r12], r9b
	lea	r9d, 3[r10]
	lea	r12d, 2[r10]
	mov	r10d, edx
	and	r10d, 63
	or	r10d, -128
	mov	BYTE PTR 1617[rax+r12], r10b
	jmp	.Lbit_window_22
.Lbit_window_24:
	mov	r12d, r10d
	mov	r9d, edx
	shr	r9d, 18
	or	r9d, -16
	mov	BYTE PTR 1617[rax+r12], r9b
	lea	r12d, 1[r10]
	mov	r9d, edx
	shr	r9d, 12
	and	r9d, 63
	or	r9d, -128
	mov	BYTE PTR 1617[rax+r12], r9b
	lea	r12d, 2[r10]
	mov	r9d, edx
	shr	r9d, 6
	and	r9d, 63
	or	r9d, -128
	mov	BYTE PTR 1617[rax+r12], r9b
	lea	r9d, 4[r10]
	lea	r12d, 3[r10]
	mov	r10d, edx
	and	r10d, 63
	or	r10d, -128
	mov	BYTE PTR 1617[rax+r12], r10b
	jmp	.Lbit_window_22
.Lbit_window_18:
	mov	r8d, DWORD PTR 2648[rax]
	cmp	r8d, 255
	ja	.Lbit_window_27
	mov	r10d, DWORD PTR 2644[rax]
	mov	r12d, ebp
.Lbit_window_26:
	lea	r9d, 1[r10]
	mov	r10d, r10d
	mov	BYTE PTR 1617[rax+r10], r12b
.Lbit_window_22:
	mov	DWORD PTR 2644[rax], r9d
	mov	r9d, r9d
	mov	BYTE PTR 1617[rax+r9], 0
	add	r8d, 1
	mov	DWORD PTR 2648[rax], r8d
.Lbit_window_19:
	add	ecx, 1
	cmp	r11d, ecx
	je	.Lbit_window_35
.Lbit_window_25:
	test	bl, bl
	jne	.Lbit_window_17
	cmp	edx, 13
	je	.Lbit_window_18
	test	sil, sil
	je	.Lbit_window_17
	cmp	edx, 10
	jne	.Lbit_window_19
	jmp	.Lbit_window_18
.Lbit_window_35:
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	ret
	.section .rdata,"dr"
	.align 2
.Lbit_window_C0:
	.ascii "u\0s\0e\0r\0"
	.ascii "3\0"
	.ascii "2\0.\0d\0l\0l\0\0\0"
	.align 2
.Lbit_window_C1:
	.ascii "g\0d\0i\0"
	.ascii "3\0"
	.ascii "2\0.\0d\0l\0l\0\0\0"
.Lbit_window_C2:
	.ascii "GetClientRect\0"
.Lbit_window_C3:
	.ascii "IsIconic\0"
.Lbit_window_C4:
	.ascii "FillRect\0"
.Lbit_window_C5:
	.ascii "GetWindowLongPtrW\0"
.Lbit_window_C6:
	.ascii "SetWindowLongPtrW\0"
.Lbit_window_C7:
	.ascii "DefWindowProcW\0"
.Lbit_window_C8:
	.ascii "SetCapture\0"
.Lbit_window_C9:
	.ascii "ReleaseCapture\0"
.Lbit_window_C10:
	.ascii "BeginPaint\0"
.Lbit_window_C11:
	.ascii "EndPaint\0"
.Lbit_window_C12:
	.ascii "RegisterClassExW\0"
.Lbit_window_C13:
	.ascii "LoadCursorW\0"
.Lbit_window_C14:
	.ascii "AdjustWindowRectEx\0"
.Lbit_window_C15:
	.ascii "CreateWindowExW\0"
.Lbit_window_C16:
	.ascii "ShowWindow\0"
.Lbit_window_C17:
	.ascii "UpdateWindow\0"
.Lbit_window_C18:
	.ascii "PeekMessageW\0"
.Lbit_window_C19:
	.ascii "TranslateMessage\0"
.Lbit_window_C20:
	.ascii "DispatchMessageW\0"
.Lbit_window_C21:
	.ascii "SetThreadDpiAwarenessContext\0"
.Lbit_window_C22:
	.ascii "GetDC\0"
.Lbit_window_C23:
	.ascii "ReleaseDC\0"
.Lbit_window_C24:
	.ascii "DestroyWindow\0"
.Lbit_window_C25:
	.ascii "SetDIBitsToDevice\0"
.Lbit_window_C26:
	.ascii "GetStockObject\0"
.Lbit_window_C27:
	.ascii "CreateCompatibleDC\0"
.Lbit_window_C28:
	.ascii "CreateFontW\0"
.Lbit_window_C29:
	.ascii "GetTextMetricsW\0"
.Lbit_window_C30:
	.ascii "GetTextFaceW\0"
.Lbit_window_C31:
	.ascii "SelectObject\0"
.Lbit_window_C32:
	.ascii "DeleteObject\0"
.Lbit_window_C33:
	.ascii "DeleteDC\0"
.Lbit_window_C34:
	.ascii "CreateDIBSection\0"
.Lbit_window_C35:
	.ascii "SetTextColor\0"
.Lbit_window_C36:
	.ascii "SetBkColor\0"
.Lbit_window_C37:
	.ascii "SetBkMode\0"
.Lbit_window_C38:
	.ascii "GdiFlush\0"
.Lbit_window_C39:
	.ascii "DrawTextW\0"
	.align 2
.Lbit_window_C40:
	.ascii "k\0e\0r\0n\0e\0l\0"
	.ascii "3\0"
	.ascii "2\0.\0d\0l\0l\0\0\0"
.Lbit_window_C41:
	.ascii "CompareStringOrdinal\0"
	.text
	.def	"initialize_api";	.scl	3;	.type	32;	.endef
"initialize_api":
	push	rsi
	push	rbx
	sub	rsp, 40
	lea	rcx, .Lbit_window_C0[rip]
	mov	rsi, QWORD PTR __imp_LoadLibraryW[rip]
	call	rsi
	mov	rbx, rax
	lea	rcx, .Lbit_window_C1[rip]
	call	rsi
	mov	rsi, rax
	test	rbx, rbx
	je	.Lbit_window_37
	test	rax, rax
	je	.Lbit_window_37
	lea	rdx, .Lbit_window_C2[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C3[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+8], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C4[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+16], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C5[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+24], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C6[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+32], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C7[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+40], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C8[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+48], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C9[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+56], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C10[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+64], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C11[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+72], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C12[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+80], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C13[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+88], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C14[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+96], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C15[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+104], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C16[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+112], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C17[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+120], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C18[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+128], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C19[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+136], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C20[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+144], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C21[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+152], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C22[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+160], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C23[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+168], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C24[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+176], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C25[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+184], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C26[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+192], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C27[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+200], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C28[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+208], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C29[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+216], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C30[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+224], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C31[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+232], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C32[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+240], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C33[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+248], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C34[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+256], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C35[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+264], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C36[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+272], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C37[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+280], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C38[rip]
	mov	rcx, rsi
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+288], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rdx, .Lbit_window_C39[rip]
	mov	rcx, rbx
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+296], rax
	test	rax, rax
	je	.Lbit_window_38
	lea	rcx, .Lbit_window_C40[rip]
	call	[QWORD PTR __imp_GetModuleHandleW[rip]]
	mov	rcx, rax
	lea	rdx, .Lbit_window_C41[rip]
	call	[QWORD PTR __imp_GetProcAddress[rip]]
	mov	QWORD PTR "api"[rip+304], rax
	test	rax, rax
	je	.Lbit_window_38
	mov	DWORD PTR "api_ready"[rip], 1
	jmp	.Lbit_window_39
.Lbit_window_37:
	test	rbx, rbx
	je	.Lbit_window_40
.Lbit_window_38:
	mov	rcx, rbx
	call	[QWORD PTR __imp_FreeLibrary[rip]]
.Lbit_window_40:
	test	rsi, rsi
	je	.Lbit_window_39
	mov	rcx, rsi
	call	[QWORD PTR __imp_FreeLibrary[rip]]
.Lbit_window_39:
	mov	eax, 1
	add	rsp, 40
	pop	rbx
	pop	rsi
	ret
	.def	"draw";	.scl	3;	.type	32;	.endef
"draw":
	sub	rsp, 152
	lea	rax, 96[rsp]
	pxor	xmm0, xmm0
	movaps	XMMWORD PTR 112[rsp], xmm0
	movups	XMMWORD PTR 124[rsp], xmm0
	mov	DWORD PTR 96[rsp], 40
	mov	DWORD PTR 100[rsp], edx
	mov	r10d, r8d
	neg	r10d
	mov	DWORD PTR 104[rsp], r10d
	mov	WORD PTR 108[rsp], 1
	mov	WORD PTR 110[rsp], 32
	mov	DWORD PTR 88[rsp], 0
	mov	QWORD PTR 80[rsp], rax
	mov	QWORD PTR 72[rsp], r9
	mov	DWORD PTR 64[rsp], r8d
	mov	DWORD PTR 56[rsp], 0
	mov	DWORD PTR 48[rsp], 0
	mov	DWORD PTR 40[rsp], 0
	mov	DWORD PTR 32[rsp], r8d
	mov	r9d, edx
	mov	r8d, 0
	mov	edx, 0
	call	[QWORD PTR "api"[rip+184]]
	add	rsp, 152
	ret
	.def	"repaint";	.scl	3;	.type	32;	.endef
"repaint":
	lea	rsp, -88[rsp]
	mov	QWORD PTR 72[rsp], rbx
	mov	rbx, rcx
	mov	QWORD PTR 104[rsp], rdx
	lea	rdx, 60[rsp]
	lea	r8, 56[rsp]
	call	"size_of"
	mov	r9, QWORD PTR 2664[rbx]
	test	r9, r9
	je	.Lbit_window_45
	mov	edx, DWORD PTR 60[rsp]
	cmp	DWORD PTR 2680[rbx], edx
	je	.Lbit_window_48
.Lbit_window_45:
	mov	QWORD PTR 80[rsp], rsi
	lea	rsi, 32[rsp]
	mov	rcx, QWORD PTR [rbx]
	mov	rdx, rsi
	call	[QWORD PTR "api"[rip]]
	mov	rbx, QWORD PTR "api"[rip+16]
	mov	ecx, 4
	call	[QWORD PTR "api"[rip+192]]
	mov	r8, rax
	mov	rdx, rsi
	mov	rcx, QWORD PTR 104[rsp]
	call	rbx
	mov	rsi, QWORD PTR 80[rsp]
.Lbit_window_44:
	mov	rbx, QWORD PTR 72[rsp]
	lea	rsp, 88[rsp]
	ret
.Lbit_window_48:
	mov	r8d, DWORD PTR 56[rsp]
	cmp	DWORD PTR 2684[rbx], r8d
	jne	.Lbit_window_45
	mov	rcx, QWORD PTR 104[rsp]
	call	"draw"
	jmp	.Lbit_window_44
	.section .rdata,"dr"
.Lbit_window_C42:
	.ascii "Segoe UI\0"
.Lbit_window_C43:
	.ascii "Consolas\0"
.Lbit_window_C44:
	.ascii "Times New Roman\0"
.Lbit_window_C45:
	.ascii "sans\0"
.Lbit_window_C46:
	.ascii "mono\0"
.Lbit_window_C47:
	.ascii "serif\0"
	.text
	.def	"font_open";	.scl	3;	.type	32;	.endef
"font_open":
	push	rdi
	push	rsi
	push	rbx
	sub	rsp, 240
	mov	rbx, rcx
	mov	rsi, rdx
	mov	rdi, r8
	lea	rdx, .Lbit_window_C45[rip]
	mov	rcx, rsi
	call	"strcmp"
	test	eax, eax
	je	.Lbit_window_57
	lea	rdx, .Lbit_window_C46[rip]
	mov	rcx, rsi
	call	"strcmp"
	test	eax, eax
	je	.Lbit_window_58
	lea	rdx, .Lbit_window_C47[rip]
	mov	rcx, rsi
	call	"strcmp"
	test	eax, eax
	lea	rax, .Lbit_window_C44[rip]
	cmove	rsi, rax
	jmp	.Lbit_window_50
.Lbit_window_57:
	lea	rsi, .Lbit_window_C42[rip]
.Lbit_window_50:
	pxor	xmm0, xmm0
	movups	XMMWORD PTR [rbx], xmm0
	mov	QWORD PTR 16[rbx], 0
	lea	rax, -6[rdi]
	cmp	rax, 250
	jbe	.Lbit_window_51
.Lbit_window_53:
	mov	eax, 0
.Lbit_window_49:
	add	rsp, 240
	pop	rbx
	pop	rsi
	pop	rdi
	ret
.Lbit_window_58:
	lea	rsi, .Lbit_window_C43[rip]
	jmp	.Lbit_window_50
.Lbit_window_51:
	mov	DWORD PTR 40[rsp], 32
	lea	rax, 176[rsp]
	mov	QWORD PTR 32[rsp], rax
	mov	r9d, -1
	mov	r8, rsi
	mov	edx, 8
	mov	ecx, 65001
	call	[QWORD PTR __imp_MultiByteToWideChar[rip]]
	cmp	eax, 1
	jle	.Lbit_window_53
	mov	ecx, 0
	call	[QWORD PTR "api"[rip+200]]
	mov	QWORD PTR [rbx], rax
	test	rax, rax
	je	.Lbit_window_53
	mov	ecx, edi
	neg	ecx
	lea	rax, 176[rsp]
	mov	QWORD PTR 104[rsp], rax
	mov	DWORD PTR 96[rsp], 0
	mov	DWORD PTR 88[rsp], 4
	mov	DWORD PTR 80[rsp], 0
	mov	DWORD PTR 72[rsp], 0
	mov	DWORD PTR 64[rsp], 1
	mov	DWORD PTR 56[rsp], 0
	mov	DWORD PTR 48[rsp], 0
	mov	DWORD PTR 40[rsp], 0
	mov	DWORD PTR 32[rsp], 400
	mov	r9d, 0
	mov	r8d, 0
	mov	edx, 0
	call	[QWORD PTR "api"[rip+208]]
	mov	rdx, rax
	mov	QWORD PTR 8[rbx], rax
	test	rax, rax
	je	.Lbit_window_62
	mov	rcx, QWORD PTR [rbx]
	call	[QWORD PTR "api"[rip+232]]
	mov	QWORD PTR 16[rbx], rax
	sub	rax, 1
	cmp	rax, -3
	ja	.Lbit_window_55
	mov	rcx, QWORD PTR [rbx]
	lea	r8, 112[rsp]
	mov	edx, 32
	call	[QWORD PTR "api"[rip+224]]
	test	eax, eax
	je	.Lbit_window_55
	lea	rcx, 176[rsp]
	mov	DWORD PTR 32[rsp], 1
	mov	r9d, -1
	lea	r8, 112[rsp]
	mov	edx, -1
	call	[QWORD PTR "api"[rip+304]]
	mov	edx, eax
	mov	eax, 1
	cmp	edx, 2
	je	.Lbit_window_49
.Lbit_window_55:
	cmp	QWORD PTR 16[rbx], -1
	je	.Lbit_window_63
.Lbit_window_56:
	mov	rcx, rbx
	call	"font_done"
	jmp	.Lbit_window_53
.Lbit_window_62:
	mov	rcx, rbx
	call	"font_done"
	jmp	.Lbit_window_53
.Lbit_window_63:
	mov	QWORD PTR 16[rbx], 0
	jmp	.Lbit_window_56
	.section .rdata,"dr"
	.align 8
.Lbit_window_C48:
	.ascii "window operation must run on its creator thread\0"
	.align 8
.Lbit_window_C49:
	.ascii "window is closed or its token is stale\0"
	.text
	.def	"lookup";	.scl	3;	.type	32;	.endef
"lookup":
	push	rdi
	push	rsi
	push	rbx
	sub	rsp, 192
	movaps	XMMWORD PTR 32[rsp], xmm6
	movaps	XMMWORD PTR 48[rsp], xmm7
	movaps	XMMWORD PTR 64[rsp], xmm8
	movaps	XMMWORD PTR 80[rsp], xmm9
	movaps	XMMWORD PTR 96[rsp], xmm10
	movaps	XMMWORD PTR 112[rsp], xmm11
	movaps	XMMWORD PTR 128[rsp], xmm12
	movaps	XMMWORD PTR 144[rsp], xmm13
	movaps	XMMWORD PTR 160[rsp], xmm14
	movaps	XMMWORD PTR 176[rsp], xmm15
	mov	QWORD PTR 224[rsp], rcx
	mov	QWORD PTR 232[rsp], rdx
	mov	DWORD PTR 240[rsp], r8d
	mov	ebx, DWORD PTR 224[rsp]
	call	_bit_lock
	test	rbx, rbx
	je	.Lbit_window_65
	cmp	QWORD PTR "slot_count"[rip], rbx
	jb	.Lbit_window_65
	sub	rbx, 1
	sal	rbx, 4
	add	rbx, QWORD PTR "slots"[rip]
	mov	rax, QWORD PTR 224[rsp]
	shr	rax, 32
	cmp	DWORD PTR 8[rbx], eax
	jne	.Lbit_window_65
	mov	rbx, QWORD PTR [rbx]
	test	rbx, rbx
	je	.Lbit_window_65
	mov	esi, DWORD PTR 8[rbx]
	call	[QWORD PTR __imp_GetCurrentThreadId[rip]]
	cmp	esi, eax
	jne	.Lbit_window_70
	call	_bit_unlock
	jmp	.Lbit_window_64
.Lbit_window_70:
	call	_bit_unlock
	mov	rsi, QWORD PTR 232[rsp]
	lea	rdi, .Lbit_window_C48[rip]
	call	_bit_die
.Lbit_window_65:
	call	_bit_unlock
	cmp	DWORD PTR 240[rsp], 0
	je	.Lbit_window_71
	mov	ebx, 0
.Lbit_window_64:
	mov	rax, rbx
	movaps	xmm6, XMMWORD PTR 32[rsp]
	movaps	xmm7, XMMWORD PTR 48[rsp]
	movaps	xmm8, XMMWORD PTR 64[rsp]
	movaps	xmm9, XMMWORD PTR 80[rsp]
	movaps	xmm10, XMMWORD PTR 96[rsp]
	movaps	xmm11, XMMWORD PTR 112[rsp]
	movaps	xmm12, XMMWORD PTR 128[rsp]
	movaps	xmm13, XMMWORD PTR 144[rsp]
	movaps	xmm14, XMMWORD PTR 160[rsp]
	movaps	xmm15, XMMWORD PTR 176[rsp]
	add	rsp, 192
	pop	rbx
	pop	rsi
	pop	rdi
	ret
.Lbit_window_71:
	mov	rsi, QWORD PTR 232[rsp]
	lea	rdi, .Lbit_window_C49[rip]
	call	_bit_die
	.def	"window_proc";	.scl	3;	.type	32;	.endef
"window_proc":
	lea	rsp, -152[rsp]
	mov	QWORD PTR 112[rsp], rbx
	mov	QWORD PTR 136[rsp], rbp
	mov	QWORD PTR 144[rsp], r12
	mov	rbp, rcx
	mov	ebx, edx
	mov	QWORD PTR 176[rsp], r8
	mov	r12, r9
	mov	edx, -21
	call	[QWORD PTR "api"[rip+24]]
	cmp	ebx, 129
	je	.Lbit_window_150
	mov	QWORD PTR 120[rsp], rsi
	mov	rsi, rax
	test	rax, rax
	je	.Lbit_window_151
	mov	QWORD PTR 128[rsp], rdi
	mov	rdi, rax
	lea	eax, -512[rbx]
	cmp	eax, 14
	ja	.Lbit_window_77
	cmp	ebx, 522
	je	.Lbit_window_77
	cmp	ebx, 526
	je	.Lbit_window_137
	movsx	eax, r12w
	mov	DWORD PTR 52[rsi], eax
	mov	rax, r12
	shr	rax, 16
	cwde
	mov	DWORD PTR 56[rsi], eax
.Lbit_window_79:
	lea	eax, -512[rbx]
	cmp	eax, 21
	ja	.Lbit_window_138
	mov	eax, eax
	lea	rdx, .Lbit_window_85[rip]
	movsxd	rax, DWORD PTR [rdx+rax*4]
	add	rax, rdx
	jmp	rax
	.section .rdata,"dr"
	.align 4
.Lbit_window_85:
	.long	.Lbit_window_93-.Lbit_window_85
	.long	.Lbit_window_92-.Lbit_window_85
	.long	.Lbit_window_91-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_90-.Lbit_window_85
	.long	.Lbit_window_89-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_88-.Lbit_window_85
	.long	.Lbit_window_87-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_86-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_139-.Lbit_window_85
	.long	.Lbit_window_84-.Lbit_window_85
	.text
.Lbit_window_150:
	mov	QWORD PTR 128[rsp], rdi
	mov	rdi, QWORD PTR [r12]
	mov	QWORD PTR [rdi], rbp
	mov	r8, rdi
	mov	edx, -21
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+32]]
.Lbit_window_74:
	lea	eax, -5[rbx]
	cmp	eax, 15
	ja	.Lbit_window_78
	lea	eax, -5[rbx]
	cmp	eax, 15
	ja	.Lbit_window_78
	mov	eax, eax
	lea	rdx, .Lbit_window_100[rip]
	movsxd	rax, DWORD PTR [rdx+rax*4]
	add	rax, rdx
	jmp	rax
	.section .rdata,"dr"
	.align 4
.Lbit_window_100:
	.long	.Lbit_window_104-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_103-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_102-.Lbit_window_100
	.long	.Lbit_window_101-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_78-.Lbit_window_100
	.long	.Lbit_window_99-.Lbit_window_100
	.text
.Lbit_window_151:
	mov	r9, r12
	mov	r8, QWORD PTR 176[rsp]
	mov	edx, ebx
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+40]]
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_72
.Lbit_window_77:
	cmp	ebx, 533
	ja	.Lbit_window_80
	cmp	ebx, 511
	ja	.Lbit_window_79
	cmp	ebx, 130
	je	.Lbit_window_81
	jbe	.Lbit_window_152
	lea	eax, -256[rbx]
	cmp	eax, 9
	ja	.Lbit_window_153
	lea	eax, -256[rbx]
	cmp	eax, 9
	ja	.Lbit_window_140
	mov	eax, eax
	lea	rdx, .Lbit_window_95[rip]
	movsxd	rax, DWORD PTR [rdx+rax*4]
	add	rax, rdx
	jmp	rax
	.section .rdata,"dr"
	.align 4
.Lbit_window_95:
	.long	.Lbit_window_97-.Lbit_window_95
	.long	.Lbit_window_96-.Lbit_window_95
	.long	.Lbit_window_98-.Lbit_window_95
	.long	.Lbit_window_141-.Lbit_window_95
	.long	.Lbit_window_97-.Lbit_window_95
	.long	.Lbit_window_96-.Lbit_window_95
	.long	.Lbit_window_141-.Lbit_window_95
	.long	.Lbit_window_141-.Lbit_window_95
	.long	.Lbit_window_141-.Lbit_window_95
	.long	.Lbit_window_94-.Lbit_window_95
	.text
.Lbit_window_152:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_74
.Lbit_window_153:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_80:
	cmp	ebx, 792
	jne	.Lbit_window_154
	mov	rdx, QWORD PTR 176[rsp]
	mov	rcx, rsi
	call	"repaint"
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_154:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_98:
	movzx	r12d, r12w
	cmp	QWORD PTR 176[rsp], 65535
	ja	.Lbit_window_107
	mov	ebx, DWORD PTR 176[rsp]
	movzx	eax, WORD PTR 2652[rsi]
	test	ax, ax
	je	.Lbit_window_108
	mov	WORD PTR 2652[rsi], 0
	lea	edx, -56320[rbx]
	cmp	edx, 1023
	ja	.Lbit_window_109
	movzx	eax, ax
	sub	eax, 55296
	sal	eax, 10
	mov	rdi, QWORD PTR 176[rsp]
	lea	edx, 9216[rax+rdi]
	mov	r8d, DWORD PTR 2656[rsi]
	cmp	r12d, r8d
	cmovnb	r8d, r12d
	mov	rcx, rsi
	call	"typed_repeat"
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_142:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_143:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_144:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_145:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_146:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_147:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_111:
	mov	r8d, r12d
	mov	edx, ebx
	mov	rcx, rsi
	call	"typed_repeat"
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_94:
	cmp	QWORD PTR 176[rsp], 65535
	je	.Lbit_window_155
	cmp	WORD PTR 2652[rsi], 0
	jne	.Lbit_window_156
.Lbit_window_113:
	cmp	QWORD PTR 176[rsp], 1114112
	movzx	r8d, r12w
	mov	edx, 65533
	cmovb	rdx, QWORD PTR 176[rsp]
	mov	rcx, rsi
	call	"typed_repeat"
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_155:
	mov	rsi, QWORD PTR 120[rsp]
.Lbit_window_99:
	mov	eax, 1
	mov	rdi, QWORD PTR 128[rsp]
	jmp	.Lbit_window_72
.Lbit_window_156:
	mov	WORD PTR 2652[rsi], 0
	mov	r8d, DWORD PTR 2656[rsi]
	mov	edx, 65533
	mov	rcx, rsi
	call	"typed_repeat"
	jmp	.Lbit_window_113
.Lbit_window_101:
	mov	DWORD PTR 68[rdi], 1
.Lbit_window_110:
	mov	eax, 0
	mov	rdi, QWORD PTR 128[rsp]
.Lbit_window_72:
	mov	rbx, QWORD PTR 112[rsp]
	mov	rbp, QWORD PTR 136[rsp]
	mov	r12, QWORD PTR 144[rsp]
	lea	rsp, 152[rsp]
	ret
.Lbit_window_81:
	mov	r8d, 0
	mov	edx, -21
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+32]]
	mov	QWORD PTR [rsi], 0
	mov	r9, r12
	mov	r8, QWORD PTR 176[rsp]
	mov	edx, 130
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+40]]
	mov	rsi, QWORD PTR 120[rsp]
	mov	rdi, QWORD PTR 128[rsp]
	jmp	.Lbit_window_72
.Lbit_window_104:
	mov	DWORD PTR 64[rdi], 1
	jmp	.Lbit_window_110
.Lbit_window_93:
	movsx	eax, r12w
	mov	DWORD PTR 52[rsi], eax
	shr	r12, 16
	movsx	eax, r12w
	mov	DWORD PTR 56[rsi], eax
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_92:
	cmp	BYTE PTR 1608[rsi], 0
	jne	.Lbit_window_115
	mov	BYTE PTR 1611[rsi], 1
.Lbit_window_115:
	mov	BYTE PTR 1608[rsi], 1
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+48]]
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_91:
	cmp	BYTE PTR 1608[rsi], 0
	je	.Lbit_window_116
	mov	BYTE PTR 1614[rsi], 1
.Lbit_window_116:
	mov	BYTE PTR 1608[rsi], 0
	cmp	BYTE PTR 1609[rsi], 0
	jne	.Lbit_window_142
	cmp	BYTE PTR 1610[rsi], 0
	jne	.Lbit_window_143
	call	[QWORD PTR "api"[rip+56]]
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_90:
	cmp	BYTE PTR 1609[rsi], 0
	jne	.Lbit_window_117
	mov	BYTE PTR 1612[rsi], 1
.Lbit_window_117:
	mov	BYTE PTR 1609[rsi], 1
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+48]]
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_89:
	cmp	BYTE PTR 1609[rsi], 0
	je	.Lbit_window_118
	mov	BYTE PTR 1615[rsi], 1
.Lbit_window_118:
	mov	BYTE PTR 1609[rsi], 0
	cmp	BYTE PTR 1608[rsi], 0
	jne	.Lbit_window_144
	cmp	BYTE PTR 1610[rsi], 0
	jne	.Lbit_window_145
	call	[QWORD PTR "api"[rip+56]]
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_88:
	cmp	BYTE PTR 1610[rsi], 0
	jne	.Lbit_window_119
	mov	BYTE PTR 1613[rsi], 1
.Lbit_window_119:
	mov	BYTE PTR 1610[rsi], 1
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+48]]
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_87:
	cmp	BYTE PTR 1610[rsi], 0
	je	.Lbit_window_120
	mov	BYTE PTR 1616[rsi], 1
.Lbit_window_120:
	mov	BYTE PTR 1610[rsi], 0
	cmp	BYTE PTR 1608[rsi], 0
	jne	.Lbit_window_146
	cmp	BYTE PTR 1609[rsi], 0
	jne	.Lbit_window_147
	call	[QWORD PTR "api"[rip+56]]
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_86:
	mov	r8d, DWORD PTR 176[rsp]
	sar	r8d, 16
	add	DWORD PTR 60[rsi], r8d
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_84:
	lea	rax, 1608[rsi]
	add	rsi, 1611
	jmp	.Lbit_window_122
	.p2align 5
.Lbit_window_121:
	mov	BYTE PTR [rdx], 0
	add	rax, 1
	cmp	rax, rsi
	je	.Lbit_window_157
.Lbit_window_122:
	mov	rdx, rax
	cmp	BYTE PTR [rax], 0
	je	.Lbit_window_121
	mov	BYTE PTR 6[rax], 1
	jmp	.Lbit_window_121
.Lbit_window_157:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
.Lbit_window_103:
	cmp	WORD PTR 2652[rdi], 0
	jne	.Lbit_window_158
.Lbit_window_123:
	mov	rcx, rdi
	lea	rax, 72[rdi]
	lea	rdx, 328[rdi]
	jmp	.Lbit_window_125
.Lbit_window_158:
	mov	WORD PTR 2652[rdi], 0
	mov	r8d, DWORD PTR 2656[rdi]
	mov	edx, 65533
	mov	rcx, rdi
	call	"typed_repeat"
	jmp	.Lbit_window_123
	.p2align 4
.Lbit_window_124:
	add	rax, 1
	cmp	rax, rdx
	je	.Lbit_window_159
.Lbit_window_125:
	cmp	BYTE PTR [rax], 0
	je	.Lbit_window_124
	mov	BYTE PTR 512[rax], 1
	mov	BYTE PTR [rax], 0
	jmp	.Lbit_window_124
.Lbit_window_159:
	lea	rax, 1608[rcx]
	lea	rdx, 1611[rcx]
	jmp	.Lbit_window_127
	.p2align 5
.Lbit_window_126:
	mov	BYTE PTR [rcx], 0
	add	rax, 1
	cmp	rax, rdx
	je	.Lbit_window_110
.Lbit_window_127:
	mov	rcx, rax
	cmp	BYTE PTR [rax], 0
	je	.Lbit_window_126
	mov	BYTE PTR 6[rax], 1
	jmp	.Lbit_window_126
.Lbit_window_97:
	cmp	QWORD PTR 176[rsp], 255
	ja	.Lbit_window_148
	mov	rax, QWORD PTR 176[rsp]
	cmp	BYTE PTR 72[rsi+rax], 0
	jne	.Lbit_window_128
	mov	BYTE PTR 328[rsi+rax], 1
.Lbit_window_128:
	mov	rax, QWORD PTR 176[rsp]
	mov	BYTE PTR 72[rsi+rax], 1
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_96:
	cmp	QWORD PTR 176[rsp], 255
	ja	.Lbit_window_149
	mov	rax, QWORD PTR 176[rsp]
	cmp	BYTE PTR 72[rsi+rax], 0
	je	.Lbit_window_129
	mov	BYTE PTR 584[rsi+rax], 1
.Lbit_window_129:
	mov	rax, QWORD PTR 176[rsp]
	mov	BYTE PTR 72[rsi+rax], 0
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_102:
	lea	rbx, 32[rsp]
	mov	rdx, rbx
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+64]]
	mov	rdx, rax
	mov	rcx, rdi
	call	"repaint"
	mov	rdx, rbx
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+72]]
	jmp	.Lbit_window_110
.Lbit_window_137:
	mov	rsi, QWORD PTR 120[rsp]
.Lbit_window_78:
	mov	r9, r12
	mov	r8, QWORD PTR 176[rsp]
	mov	edx, ebx
	mov	rcx, rbp
	call	[QWORD PTR "api"[rip+40]]
	mov	rdi, QWORD PTR 128[rsp]
	jmp	.Lbit_window_72
.Lbit_window_138:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_139:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_140:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_141:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_148:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_149:
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_78
.Lbit_window_107:
	mov	ebx, 65533
	cmp	WORD PTR 2652[rsi], 0
	je	.Lbit_window_111
	mov	WORD PTR 2652[rsi], 0
	mov	ebx, 65533
	mov	QWORD PTR 176[rsp], 65533
.Lbit_window_109:
	mov	r8d, DWORD PTR 2656[rsi]
	mov	edx, 65533
	mov	rcx, rsi
	call	"typed_repeat"
.Lbit_window_108:
	lea	eax, -55296[rbx]
	cmp	eax, 1023
	ja	.Lbit_window_111
	movzx	eax, WORD PTR 176[rsp]
	mov	WORD PTR 2652[rsi], ax
	mov	DWORD PTR 2656[rsi], r12d
	mov	rsi, QWORD PTR 120[rsp]
	jmp	.Lbit_window_110
	.section .rdata,"dr"
	.align 8
.Lbit_window_C50:
	.ascii "Windows font APIs are unavailable\0"
	.align 8
.Lbit_window_C51:
	.ascii "font size must be in 6..256 pixels\0"
	.align 8
.Lbit_window_C52:
	.ascii "font family is invalid or not installed\0"
.Lbit_window_C53:
	.ascii "cannot measure font\0"
	.text
	.globl	_bit_ui_font_height
	.def	_bit_ui_font_height;	.scl	2;	.type	32;	.endef
_bit_ui_font_height:
	push	r15
	push	r14
	push	rbx
	add	rsp, -128
	mov	r14, rdi
	mov	rbx, rsi
	mov	r15, rdx
	mov	r9d, 0
	mov	r8d, 0
	lea	rdx, "initialize_api"[rip]
	lea	rcx, "api_once"[rip]
	call	[QWORD PTR __imp_InitOnceExecuteOnce[rip]]
	cmp	DWORD PTR "api_ready"[rip], 0
	je	.Lbit_window_166
	lea	rax, -6[rbx]
	cmp	rax, 250
	ja	.Lbit_window_167
	lea	rcx, 96[rsp]
	mov	r8, rbx
	mov	rdx, r14
	call	"font_open"
	test	eax, eax
	je	.Lbit_window_168
	lea	rdx, 32[rsp]
	mov	rcx, QWORD PTR 96[rsp]
	call	[QWORD PTR "api"[rip+216]]
	mov	ebx, eax
	lea	rcx, 96[rsp]
	call	"font_done"
	test	ebx, ebx
	je	.Lbit_window_169
	movsxd	rax, DWORD PTR 32[rsp]
	sub	rsp, -128
	pop	rbx
	pop	r14
	pop	r15
	ret
.Lbit_window_166:
	mov	rsi, r15
	lea	rdi, .Lbit_window_C50[rip]
	call	_bit_die
.Lbit_window_167:
	mov	rsi, r15
	lea	rdi, .Lbit_window_C51[rip]
	call	_bit_die
.Lbit_window_168:
	mov	rsi, r15
	lea	rdi, .Lbit_window_C52[rip]
	call	_bit_die
.Lbit_window_169:
	mov	rsi, r15
	lea	rdi, .Lbit_window_C53[rip]
	call	_bit_die
	.section .rdata,"dr"
.Lbit_window_C54:
	.ascii "text exceeds one MiB of UTF-8\0"
	.align 8
.Lbit_window_C55:
	.ascii "font family or size is invalid\0"
.Lbit_window_C56:
	.ascii "text must be valid UTF-8\0"
.Lbit_window_C57:
	.ascii "cannot allocate text\0"
.Lbit_window_C58:
	.ascii "cannot measure text\0"
	.text
	.globl	_bit_ui_text_width
	.def	_bit_ui_text_width;	.scl	2;	.type	32;	.endef
_bit_ui_text_width:
	lea	rsp, -152[rsp]
	mov	QWORD PTR 112[rsp], rbp
	mov	QWORD PTR 120[rsp], r12
	mov	QWORD PTR 128[rsp], r13
	mov	QWORD PTR 144[rsp], r15
	mov	rbp, rdi
	mov	r12, rsi
	mov	r13, rdx
	mov	r15, rcx
	mov	r9d, 0
	mov	r8d, 0
	lea	rdx, "initialize_api"[rip]
	lea	rcx, "api_once"[rip]
	call	[QWORD PTR __imp_InitOnceExecuteOnce[rip]]
	cmp	DWORD PTR "api_ready"[rip], 0
	je	.Lbit_window_181
	mov	QWORD PTR 104[rsp], rbx
	mov	rcx, rbp
	call	"strlen"
	mov	rbx, rax
	cmp	rax, 1048576
	ja	.Lbit_window_182
	lea	rcx, 64[rsp]
	mov	r8, r13
	mov	rdx, r12
	call	"font_open"
	test	eax, eax
	je	.Lbit_window_183
	test	rbx, rbx
	je	.Lbit_window_184
	mov	QWORD PTR 136[rsp], r14
	mov	DWORD PTR 40[rsp], 0
	mov	QWORD PTR 32[rsp], 0
	mov	r9d, ebx
	mov	r8, rbp
	mov	edx, 8
	mov	ecx, 65001
	call	[QWORD PTR __imp_MultiByteToWideChar[rip]]
	mov	r13d, eax
	test	eax, eax
	je	.Lbit_window_185
	movsxd	r14, eax
	lea	rcx, 2[r14+r14]
	call	"malloc"
	mov	r12, rax
	test	rax, rax
	je	.Lbit_window_186
	mov	DWORD PTR 40[rsp], r13d
	mov	QWORD PTR 32[rsp], rax
	mov	r9d, ebx
	mov	r8, rbp
	mov	edx, 8
	mov	ecx, 65001
	call	[QWORD PTR __imp_MultiByteToWideChar[rip]]
	test	eax, eax
	je	.Lbit_window_187
	mov	WORD PTR [r12+r14*2], 0
	mov	QWORD PTR 48[rsp], 0
	mov	QWORD PTR 56[rsp], 0
	mov	DWORD PTR 32[rsp], 3136
	lea	r9, 48[rsp]
	mov	r8d, r13d
	mov	rdx, r12
	mov	rcx, QWORD PTR 64[rsp]
	call	[QWORD PTR "api"[rip+296]]
	mov	ebx, eax
	mov	rcx, r12
	call	"free"
	lea	rcx, 64[rsp]
	call	"font_done"
	test	ebx, ebx
	je	.Lbit_window_188
	movsxd	rax, DWORD PTR 56[rsp]
	mov	r14, QWORD PTR 136[rsp]
.Lbit_window_170:
	mov	rbx, QWORD PTR 104[rsp]
	mov	rbp, QWORD PTR 112[rsp]
	mov	r12, QWORD PTR 120[rsp]
	mov	r13, QWORD PTR 128[rsp]
	mov	r15, QWORD PTR 144[rsp]
	lea	rsp, 152[rsp]
	ret
.Lbit_window_181:
	mov	QWORD PTR 104[rsp], rbx
	mov	QWORD PTR 136[rsp], r14
	mov	rsi, r15
	lea	rdi, .Lbit_window_C50[rip]
	call	_bit_die
.Lbit_window_182:
	mov	QWORD PTR 136[rsp], r14
	mov	rsi, r15
	lea	rdi, .Lbit_window_C54[rip]
	call	_bit_die
.Lbit_window_183:
	mov	QWORD PTR 136[rsp], r14
	mov	rsi, r15
	lea	rdi, .Lbit_window_C55[rip]
	call	_bit_die
.Lbit_window_184:
	lea	rcx, 64[rsp]
	call	"font_done"
	mov	eax, 0
	jmp	.Lbit_window_170
.Lbit_window_185:
	lea	rcx, 64[rsp]
	call	"font_done"
	mov	rsi, r15
	lea	rdi, .Lbit_window_C56[rip]
	call	_bit_die
.Lbit_window_186:
	lea	rcx, 64[rsp]
	call	"font_done"
	mov	rsi, r15
	lea	rdi, .Lbit_window_C57[rip]
	call	_bit_die
.Lbit_window_187:
	mov	rcx, r12
	call	"free"
	lea	rcx, 64[rsp]
	call	"font_done"
	mov	rsi, r15
	lea	rdi, .Lbit_window_C56[rip]
	call	_bit_die
.Lbit_window_188:
	mov	rsi, r15
	lea	rdi, .Lbit_window_C58[rip]
	call	_bit_die
	.section .rdata,"dr"
.Lbit_window_C59:
	.ascii "cannot render text\0"
.Lbit_window_C60:
	.ascii "cannot allocate text mask\0"
.Lbit_window_C61:
	.ascii "cannot select text mask\0"
	.align 8
.Lbit_window_C62:
	.ascii "text geometry requires width, height, x, y and color\0"
	.align 8
.Lbit_window_C63:
	.ascii "text buffer dimensions do not match its byte length\0"
	.align 8
.Lbit_window_C64:
	.ascii "text coordinates are outside the supported range\0"
	.align 8
.Lbit_window_C65:
	.ascii "text color must be in 0x00000000..0xFFFFFFFF\0"
	.text
	.globl	_bit_ui_text
	.def	_bit_ui_text;	.scl	2;	.type	32;	.endef
_bit_ui_text:
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbp
	push	rbx
	sub	rsp, 280
	mov	r15, rdi
	mov	rbx, rsi
	mov	QWORD PTR 64[rsp], rdx
	mov	QWORD PTR 56[rsp], rcx
	mov	r12, r8
	mov	QWORD PTR 88[rsp], r9
	mov	r9d, 0
	mov	r8d, 0
	lea	rdx, "initialize_api"[rip]
	lea	rcx, "api_once"[rip]
	call	[QWORD PTR __imp_InitOnceExecuteOnce[rip]]
	cmp	DWORD PTR "api_ready"[rip], 0
	je	.Lbit_window_230
	test	r15, r15
	je	.Lbit_window_191
	test	rbx, rbx
	je	.Lbit_window_191
	cmp	QWORD PTR 8[rbx], 5
	jne	.Lbit_window_191
	mov	rax, QWORD PTR [rbx]
	mov	r14, QWORD PTR [rax]
	mov	r13, QWORD PTR 8[rax]
	cmp	r13, 32768
	ja	.Lbit_window_193
	cmp	r14, 32768
	ja	.Lbit_window_193
	mov	rcx, QWORD PTR 8[r15]
	mov	rdx, r14
	imul	rdx, r13
	sal	rdx, 2
	cmp	rcx, rdx
	jne	.Lbit_window_193
	test	rcx, rcx
	je	.Lbit_window_194
	cmp	QWORD PTR [r15], 0
	je	.Lbit_window_193
.Lbit_window_194:
	mov	rsi, QWORD PTR 16[rax]
	mov	QWORD PTR 72[rsp], rsi
	lea	rdx, 1000000000[rsi]
	cmp	rdx, 2000000000
	ja	.Lbit_window_195
	mov	rdi, QWORD PTR 24[rax]
	mov	QWORD PTR 80[rsp], rdi
	lea	rdx, 1000000000[rdi]
	cmp	rdx, 2000000000
	ja	.Lbit_window_195
	mov	rbp, QWORD PTR 32[rax]
	mov	rax, rbp
	shr	rax, 32
	jne	.Lbit_window_231
	lea	rax, -6[r12]
	cmp	rax, 250
	ja	.Lbit_window_232
	mov	rcx, QWORD PTR 64[rsp]
	call	"strlen"
	mov	rbx, rax
	cmp	rax, 1048576
	ja	.Lbit_window_233
	lea	rcx, 240[rsp]
	mov	r8, r12
	mov	rdx, QWORD PTR 56[rsp]
	call	"font_open"
	test	eax, eax
	je	.Lbit_window_234
	mov	QWORD PTR 232[rsp], 0
	mov	DWORD PTR 40[rsp], 0
	mov	QWORD PTR 32[rsp], 0
	mov	r9d, ebx
	mov	r8, QWORD PTR 64[rsp]
	mov	edx, 8
	mov	ecx, 65001
	call	[QWORD PTR __imp_MultiByteToWideChar[rip]]
	mov	r12d, eax
	test	rbx, rbx
	je	.Lbit_window_216
	test	eax, eax
	jne	.Lbit_window_235
	mov	QWORD PTR 56[rsp], 0
	lea	rbx, .Lbit_window_C56[rip]
.Lbit_window_202:
	mov	rcx, QWORD PTR 56[rsp]
	call	"free"
	lea	rcx, 240[rsp]
	call	"font_done"
.Lbit_window_214:
	mov	rsi, QWORD PTR 88[rsp]
	mov	rdi, rbx
	call	_bit_die
.Lbit_window_230:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C50[rip]
	call	_bit_die
.Lbit_window_191:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C62[rip]
	call	_bit_die
.Lbit_window_193:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C63[rip]
	call	_bit_die
.Lbit_window_195:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C64[rip]
	call	_bit_die
.Lbit_window_231:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C65[rip]
	call	_bit_die
.Lbit_window_232:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C51[rip]
	call	_bit_die
.Lbit_window_233:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C54[rip]
	call	_bit_die
.Lbit_window_234:
	mov	rsi, QWORD PTR 88[rsp]
	lea	rdi, .Lbit_window_C52[rip]
	call	_bit_die
.Lbit_window_235:
	cdqe
	mov	QWORD PTR 96[rsp], rax
	lea	rcx, 2[rax+rax]
	call	"malloc"
	mov	QWORD PTR 56[rsp], rax
	test	rax, rax
	je	.Lbit_window_218
	mov	DWORD PTR 40[rsp], r12d
	mov	QWORD PTR 32[rsp], rax
	mov	r9d, ebx
	mov	r8, QWORD PTR 64[rsp]
	mov	edx, 8
	mov	ecx, 65001
	call	[QWORD PTR __imp_MultiByteToWideChar[rip]]
	test	eax, eax
	je	.Lbit_window_219
	mov	rax, QWORD PTR 56[rsp]
	mov	rsi, QWORD PTR 96[rsp]
	mov	WORD PTR [rax+rsi*2], 0
	mov	DWORD PTR 208[rsp], 0
	mov	DWORD PTR 212[rsp], 0
	mov	DWORD PTR 216[rsp], 0
	mov	DWORD PTR 220[rsp], 0
	mov	rbx, QWORD PTR 240[rsp]
	mov	DWORD PTR 32[rsp], 3136
	lea	r9, 208[rsp]
	mov	r8d, r12d
	mov	rdx, rax
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+296]]
	test	eax, eax
	je	.Lbit_window_220
	mov	rcx, QWORD PTR 72[rsp]
	test	rcx, rcx
	mov	eax, 0
	mov	rdi, rax
	cmovns	rdi, rcx
	mov	r10, QWORD PTR 80[rsp]
	test	r10, r10
	mov	rsi, rax
	cmovns	rsi, r10
	movsxd	rax, DWORD PTR 216[rsp]
	add	rax, rcx
	cmp	rax, r14
	mov	r11, rax
	cmovg	r11, r14
	movsxd	rax, DWORD PTR 220[rsp]
	add	rax, r10
	cmp	rax, r13
	cmovg	rax, r13
	cmp	r11, rdi
	jle	.Lbit_window_201
	cmp	rax, rsi
	jle	.Lbit_window_201
	mov	QWORD PTR 64[rsp], rdi
	mov	r9d, DWORD PTR 64[rsp]
	sub	r11d, r9d
	mov	r9d, eax
	sub	r9d, esi
	mov	DWORD PTR 108[rsp], r9d
	lea	rdx, 160[rsp]
	pxor	xmm0, xmm0
	movaps	XMMWORD PTR 176[rsp], xmm0
	movups	XMMWORD PTR 188[rsp], xmm0
	mov	DWORD PTR 160[rsp], 40
	mov	DWORD PTR 96[rsp], r11d
	mov	DWORD PTR 164[rsp], r11d
	mov	QWORD PTR 112[rsp], rsi
	mov	r8d, DWORD PTR 112[rsp]
	sub	r8d, eax
	mov	DWORD PTR 168[rsp], r8d
	mov	WORD PTR 172[rsp], 1
	mov	WORD PTR 174[rsp], 32
	mov	DWORD PTR 40[rsp], 0
	mov	QWORD PTR 32[rsp], 0
	lea	r9, 232[rsp]
	mov	r8d, 0
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+256]]
	mov	r13, rax
	test	rax, rax
	je	.Lbit_window_221
	cmp	QWORD PTR 232[rsp], 0
	je	.Lbit_window_222
	mov	rdx, rax
	mov	QWORD PTR 120[rsp], rbx
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+232]]
	mov	QWORD PTR 136[rsp], rax
	lea	rax, -1[rax]
	lea	rbx, .Lbit_window_C61[rip]
	cmp	rax, -3
	ja	.Lbit_window_203
	movsxd	r11, DWORD PTR 96[rsp]
	mov	QWORD PTR 128[rsp], r11
	movsxd	rax, DWORD PTR 108[rsp]
	imul	rax, r11
	lea	r8, 0[0+rax*4]
	mov	edx, 0
	mov	rcx, QWORD PTR 232[rsp]
	call	"memset"
	mov	edx, 16777215
	mov	rbx, QWORD PTR 120[rsp]
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+264]]
	mov	edx, 0
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+272]]
	mov	edx, 1
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+280]]
	mov	ecx, DWORD PTR 72[rsp]
	mov	edi, DWORD PTR 64[rsp]
	sub	ecx, edi
	mov	edx, ecx
	mov	DWORD PTR 144[rsp], ecx
	mov	edi, DWORD PTR 80[rsp]
	mov	esi, DWORD PTR 112[rsp]
	sub	edi, esi
	mov	eax, edi
	mov	DWORD PTR 148[rsp], edi
	add	edx, DWORD PTR 216[rsp]
	mov	DWORD PTR 152[rsp], edx
	add	eax, DWORD PTR 220[rsp]
	mov	DWORD PTR 156[rsp], eax
	mov	DWORD PTR 32[rsp], 2112
	lea	r9, 144[rsp]
	mov	r8d, r12d
	mov	rdx, QWORD PTR 56[rsp]
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+296]]
	test	eax, eax
	je	.Lbit_window_204
	call	[QWORD PTR "api"[rip+288]]
	test	eax, eax
	je	.Lbit_window_204
	cmp	DWORD PTR 108[rsp], 0
	jle	.Lbit_window_207
	mov	rdi, QWORD PTR 128[rsp]
	lea	rsi, 0[0+rdi*4]
	mov	eax, DWORD PTR 96[rsp]
	lea	eax, -1[rax]
	lea	rbx, 4[0+rax*4]
	mov	rax, r14
	sub	rax, rdi
	lea	r9, 0[0+rax*4]
	mov	rax, QWORD PTR 112[rsp]
	imul	rax, r14
	mov	r11, QWORD PTR 64[rsp]
	add	r11, rax
	sal	r11, 2
	mov	eax, 0
	mov	edx, 0
	mov	r10d, 2155905153
	mov	rdi, rbp
	shr	rdi, 24
	mov	QWORD PTR 112[rsp], r13
	mov	QWORD PTR 80[rsp], r9
	mov	r13, rdi
	jmp	.Lbit_window_208
.Lbit_window_204:
	lea	rbx, .Lbit_window_C59[rip]
.Lbit_window_206:
	mov	rdx, QWORD PTR 136[rsp]
	mov	rcx, QWORD PTR 120[rsp]
	call	[QWORD PTR "api"[rip+232]]
.Lbit_window_203:
	mov	rcx, r13
	call	[QWORD PTR "api"[rip+240]]
	mov	rcx, QWORD PTR 56[rsp]
	call	"free"
	lea	rcx, 240[rsp]
	call	"font_done"
	test	rbx, rbx
	jne	.Lbit_window_214
.Lbit_window_189:
	add	rsp, 280
	pop	rbx
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	ret
	.p2align 5
.Lbit_window_209:
	add	rdi, 4
	cmp	rdi, rbx
	je	.Lbit_window_236
.Lbit_window_211:
	mov	rdx, QWORD PTR 232[rsp]
	movzx	r9d, BYTE PTR [rdx+rdi]
	test	r9d, r9d
	je	.Lbit_window_209
	lea	r8, [rdi+r11]
	add	r8, QWORD PTR [r15]
	mov	edx, 0
	mov	r14d, 255
	sub	r14d, r9d
	mov	r12d, r14d
	mov	QWORD PTR 64[rsp], rdi
.Lbit_window_210:
	movzx	edi, BYTE PTR [r8+rdx]
	imul	edi, r12d
	lea	ecx, 0[0+rdx*8]
	mov	r14, rbp
	shr	r14, cl
	movzx	ecx, r14b
	imul	ecx, r9d
	lea	ecx, 127[rdi+rcx]
	imul	rcx, r10
	shr	rcx, 39
	mov	BYTE PTR [r8+rdx], cl
	add	rdx, 1
	cmp	rdx, 3
	jne	.Lbit_window_210
	mov	rdi, QWORD PTR 64[rsp]
	mov	BYTE PTR 3[r8], r13b
	jmp	.Lbit_window_209
.Lbit_window_236:
	mov	edx, DWORD PTR 72[rsp]
.Lbit_window_213:
	add	edx, 1
	add	rbx, rsi
	mov	rdi, QWORD PTR 80[rsp]
	add	r11, rdi
	mov	rdi, QWORD PTR 128[rsp]
	add	rax, rdi
	cmp	DWORD PTR 108[rsp], edx
	je	.Lbit_window_227
.Lbit_window_208:
	lea	rdi, 0[0+rax*4]
	cmp	DWORD PTR 96[rsp], 0
	jle	.Lbit_window_213
	mov	DWORD PTR 72[rsp], edx
	jmp	.Lbit_window_211
.Lbit_window_227:
	mov	r13, QWORD PTR 112[rsp]
.Lbit_window_207:
	mov	ebx, 0
	jmp	.Lbit_window_206
.Lbit_window_222:
	lea	rbx, .Lbit_window_C60[rip]
	jmp	.Lbit_window_203
.Lbit_window_218:
	lea	rbx, .Lbit_window_C57[rip]
	jmp	.Lbit_window_202
.Lbit_window_219:
	lea	rbx, .Lbit_window_C56[rip]
	jmp	.Lbit_window_202
.Lbit_window_220:
	lea	rbx, .Lbit_window_C58[rip]
	jmp	.Lbit_window_202
.Lbit_window_221:
	lea	rbx, .Lbit_window_C60[rip]
	jmp	.Lbit_window_202
.Lbit_window_216:
	mov	QWORD PTR 56[rsp], 0
.Lbit_window_201:
	mov	rcx, QWORD PTR 56[rsp]
	call	"free"
	lea	rcx, 240[rsp]
	call	"font_done"
	jmp	.Lbit_window_189
	.section .rdata,"dr"
	.align 8
.Lbit_window_C66:
	.ascii "window APIs unavailable (Windows 10 or later is required)\0"
	.align 8
.Lbit_window_C67:
	.ascii "window dimensions must be in 1..32768\0"
	.align 8
.Lbit_window_C68:
	.ascii "window title must be valid UTF-8\0"
.Lbit_window_C69:
	.ascii "cannot allocate window\0"
.Lbit_window_C70:
	.ascii "cannot register window class\0"
.Lbit_window_C71:
	.ascii "window registry exhausted\0"
	.align 8
.Lbit_window_C72:
	.ascii "cannot allocate window registry\0"
.Lbit_window_C73:
	.ascii "cannot create window\0"
	.text
	.globl	_bit_window_new
	.def	_bit_window_new;	.scl	2;	.type	32;	.endef
_bit_window_new:
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbp
	push	rbx
	sub	rsp, 216
	mov	r15, rdi
	mov	r14, rsi
	mov	r13, rdx
	mov	QWORD PTR 104[rsp], rcx
	mov	r9d, 0
	mov	r8d, 0
	lea	rdx, "initialize_api"[rip]
	lea	rcx, "api_once"[rip]
	call	[QWORD PTR __imp_InitOnceExecuteOnce[rip]]
	cmp	DWORD PTR "api_ready"[rip], 0
	je	.Lbit_window_258
	lea	rax, -1[r14]
	cmp	rax, 32767
	ja	.Lbit_window_254
	lea	rax, -1[r13]
	cmp	rax, 32767
	ja	.Lbit_window_254
	mov	DWORD PTR 40[rsp], 0
	mov	QWORD PTR 32[rsp], 0
	mov	r9d, -1
	mov	r8, r15
	mov	edx, 8
	mov	ecx, 65001
	call	[QWORD PTR __imp_MultiByteToWideChar[rip]]
	mov	ebx, eax
	test	eax, eax
	je	.Lbit_window_259
	movsxd	rcx, eax
	add	rcx, rcx
	call	"malloc"
	mov	r12, rax
	mov	edx, 2688
	mov	ecx, 1
	call	"calloc"
	mov	rbp, rax
	test	r12, r12
	je	.Lbit_window_255
	test	rax, rax
	je	.Lbit_window_255
	mov	DWORD PTR 40[rsp], ebx
	mov	QWORD PTR 32[rsp], r12
	mov	r9d, -1
	mov	r8, r15
	mov	edx, 8
	mov	ecx, 65001
	call	[QWORD PTR __imp_MultiByteToWideChar[rip]]
	lea	rbx, 128[rsp]
	pxor	xmm0, xmm0
	movups	XMMWORD PTR 132[rsp], xmm0
	movups	XMMWORD PTR 148[rsp], xmm0
	movups	XMMWORD PTR 164[rsp], xmm0
	movups	XMMWORD PTR 180[rsp], xmm0
	movups	XMMWORD PTR 192[rsp], xmm0
	mov	DWORD PTR 128[rsp], 80
	lea	rax, "window_proc"[rip]
	mov	QWORD PTR 136[rsp], rax
	mov	ecx, 0
	call	[QWORD PTR __imp_GetModuleHandleW[rip]]
	mov	QWORD PTR 152[rsp], rax
	mov	edx, 32512
	mov	ecx, 0
	call	[QWORD PTR "api"[rip+88]]
	mov	QWORD PTR 168[rsp], rax
	lea	rax, "class_name"[rip]
	mov	QWORD PTR 192[rsp], rax
	mov	rcx, rbx
	call	[QWORD PTR "api"[rip+80]]
	test	ax, ax
	je	.Lbit_window_260
.Lbit_window_244:
	mov	rcx, -4
	call	[QWORD PTR "api"[rip+152]]
	call	[QWORD PTR __imp_GetCurrentThreadId[rip]]
	mov	DWORD PTR 8[rbp], eax
	call	_bit_lock
	mov	rbx, QWORD PTR "slot_count"[rip]
	test	rbx, rbx
	je	.Lbit_window_245
	mov	rdx, QWORD PTR "slots"[rip]
	mov	eax, 0
	jmp	.Lbit_window_246
.Lbit_window_258:
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C66[rip]
	call	_bit_die
.Lbit_window_254:
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C67[rip]
	call	_bit_die
.Lbit_window_259:
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C68[rip]
	call	_bit_die
.Lbit_window_255:
	mov	rcx, r12
	call	"free"
	mov	rcx, rbp
	call	"free"
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C69[rip]
	call	_bit_die
.Lbit_window_260:
	call	[QWORD PTR __imp_GetLastError[rip]]
	cmp	eax, 1410
	je	.Lbit_window_244
	mov	rcx, r12
	call	"free"
	mov	rcx, rbp
	call	"free"
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C70[rip]
	call	_bit_die
	.p2align 5
.Lbit_window_248:
	add	rax, 1
	add	rdx, 16
	cmp	rax, rbx
	je	.Lbit_window_247
.Lbit_window_246:
	cmp	QWORD PTR [rdx], 0
	jne	.Lbit_window_248
	cmp	DWORD PTR 8[rdx], 2147483646
	ja	.Lbit_window_248
	cmp	rbx, rax
	je	.Lbit_window_261
.Lbit_window_249:
	mov	rbx, rax
	sal	rbx, 4
	mov	rcx, rbx
	add	rcx, QWORD PTR "slots"[rip]
	mov	edi, DWORD PTR 8[rcx]
	lea	edx, 1[rdi]
	mov	DWORD PTR 8[rcx], edx
	mov	QWORD PTR [rcx], rbp
	sal	rdx, 32
	add	rax, 1
	or	rdx, rax
	mov	QWORD PTR 16[rbp], rdx
	call	_bit_unlock
	mov	DWORD PTR 112[rsp], 0
	mov	DWORD PTR 116[rsp], 0
	mov	DWORD PTR 120[rsp], r14d
	mov	DWORD PTR 124[rsp], r13d
	lea	rcx, 112[rsp]
	mov	r9d, 0
	mov	r8d, 0
	mov	edx, 13565952
	call	[QWORD PTR "api"[rip+96]]
	mov	QWORD PTR 88[rsp], rbp
	mov	rax, QWORD PTR 152[rsp]
	mov	QWORD PTR 80[rsp], rax
	mov	QWORD PTR 72[rsp], 0
	mov	QWORD PTR 64[rsp], 0
	mov	eax, DWORD PTR 124[rsp]
	sub	eax, DWORD PTR 116[rsp]
	mov	DWORD PTR 56[rsp], eax
	mov	eax, DWORD PTR 120[rsp]
	sub	eax, DWORD PTR 112[rsp]
	mov	DWORD PTR 48[rsp], eax
	mov	DWORD PTR 40[rsp], -2147483648
	mov	DWORD PTR 32[rsp], -2147483648
	mov	r9d, 13565952
	mov	r8, r12
	lea	rdx, "class_name"[rip]
	mov	ecx, 0
	call	[QWORD PTR "api"[rip+104]]
	mov	r13, rax
	mov	rcx, r12
	call	"free"
	test	r13, r13
	je	.Lbit_window_262
	mov	edx, 5
	mov	rcx, r13
	call	[QWORD PTR "api"[rip+112]]
	mov	rcx, r13
	call	[QWORD PTR "api"[rip+120]]
	mov	rax, QWORD PTR 16[rbp]
	add	rsp, 216
	pop	rbx
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	ret
.Lbit_window_261:
	mov	rbx, rax
.Lbit_window_247:
	cmp	rbx, 268435438
	ja	.Lbit_window_263
.Lbit_window_245:
	lea	r15, 16[rbx]
	mov	rdx, r15
	sal	rdx, 4
	mov	rcx, QWORD PTR "slots"[rip]
	call	"realloc"
	test	rax, rax
	je	.Lbit_window_264
	mov	rdx, rbx
	sal	rdx, 4
	add	rdx, rax
	pxor	xmm0, xmm0
	movups	XMMWORD PTR 192[rdx], xmm0
	movups	XMMWORD PTR 208[rdx], xmm0
	movups	XMMWORD PTR 224[rdx], xmm0
	movups	XMMWORD PTR 240[rdx], xmm0
	mov	edi, 192
	mov	ecx, 0
.Lbit_window_251:
	mov	esi, ecx
	movups	XMMWORD PTR [rdx+rsi], xmm0
	movups	XMMWORD PTR 16[rdx+rsi], xmm0
	movups	XMMWORD PTR 32[rdx+rsi], xmm0
	movups	XMMWORD PTR 48[rdx+rsi], xmm0
	add	ecx, 64
	cmp	ecx, edi
	jb	.Lbit_window_251
	mov	QWORD PTR "slots"[rip], rax
	mov	QWORD PTR "slot_count"[rip], r15
	mov	rax, rbx
	jmp	.Lbit_window_249
.Lbit_window_263:
	call	_bit_unlock
	mov	rcx, r12
	call	"free"
	mov	rcx, rbp
	call	"free"
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C71[rip]
	call	_bit_die
.Lbit_window_264:
	call	_bit_unlock
	mov	rcx, r12
	call	"free"
	mov	rcx, rbp
	call	"free"
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C72[rip]
	call	_bit_die
.Lbit_window_262:
	call	_bit_lock
	mov	rax, QWORD PTR "slots"[rip]
	mov	QWORD PTR [rax+rbx], 0
	call	_bit_unlock
	mov	rcx, rbp
	call	"free"
	mov	rsi, QWORD PTR 104[rsp]
	lea	rdi, .Lbit_window_C73[rip]
	call	_bit_die
	.globl	_bit_window_alive
	.def	_bit_window_alive;	.scl	2;	.type	32;	.endef
_bit_window_alive:
	sub	rsp, 40
	mov	rcx, rdi
	mov	rdx, rsi
	mov	r8d, 1
	call	"lookup"
	mov	edx, 0
	test	rax, rax
	je	.Lbit_window_266
	cmp	QWORD PTR [rax], 0
	setne	dl
	movzx	edx, dl
.Lbit_window_266:
	movsxd	rax, edx
	add	rsp, 40
	ret
	.section .rdata,"dr"
.Lbit_window_C74:
	.ascii "window is closed\0"
.Lbit_window_C75:
	.ascii "cannot allocate window frame\0"
.Lbit_window_C76:
	.ascii "cannot allocate window text\0"
.Lbit_window_C77:
	.ascii "\0"
	.text
	.globl	_bit_window_poll
	.def	_bit_window_poll;	.scl	2;	.type	32;	.endef
_bit_window_poll:
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbp
	push	rbx
	sub	rsp, 136
	mov	rcx, rdi
	mov	QWORD PTR 56[rsp], rsi
	mov	r8d, 0
	mov	rdx, rsi
	call	"lookup"
	cmp	QWORD PTR [rax], 0
	je	.Lbit_window_293
	mov	rbx, rax
	mov	ebp, 4096
	lea	r12, 80[rsp]
	jmp	.Lbit_window_270
.Lbit_window_293:
	mov	rsi, QWORD PTR 56[rsp]
	lea	rdi, .Lbit_window_C74[rip]
	call	_bit_die
.Lbit_window_294:
	call	_bit_lock
	cmp	QWORD PTR "slot_count"[rip], 0
	je	.Lbit_window_272
	mov	r13d, 0
	jmp	.Lbit_window_274
	.p2align 6
.Lbit_window_273:
	add	r13, 1
	cmp	r13, QWORD PTR "slot_count"[rip]
	jnb	.Lbit_window_272
.Lbit_window_274:
	mov	r14, r13
	sal	r14, 4
	mov	rax, QWORD PTR "slots"[rip]
	mov	rax, QWORD PTR [rax+r14]
	test	rax, rax
	je	.Lbit_window_273
	mov	r15d, DWORD PTR 8[rax]
	call	[QWORD PTR __imp_GetCurrentThreadId[rip]]
	cmp	r15d, eax
	jne	.Lbit_window_273
	mov	rax, QWORD PTR "slots"[rip]
	mov	rax, QWORD PTR [rax+r14]
	mov	DWORD PTR 68[rax], 1
	jmp	.Lbit_window_273
.Lbit_window_272:
	call	_bit_unlock
.Lbit_window_275:
	sub	ebp, 1
	je	.Lbit_window_276
.Lbit_window_270:
	mov	DWORD PTR 32[rsp], 1
	mov	r9d, 0
	mov	r8d, 0
	mov	edx, 0
	mov	rcx, r12
	call	[QWORD PTR "api"[rip+128]]
	test	eax, eax
	je	.Lbit_window_276
	cmp	DWORD PTR 88[rsp], 18
	je	.Lbit_window_294
	mov	rcx, r12
	call	[QWORD PTR "api"[rip+136]]
	mov	rcx, r12
	call	[QWORD PTR "api"[rip+144]]
	jmp	.Lbit_window_275
.Lbit_window_276:
	lea	rdx, 76[rsp]
	lea	r8, 72[rsp]
	mov	rcx, rbx
	call	"size_of"
	mov	r12d, DWORD PTR 76[rsp]
	cmp	DWORD PTR 32[rbx], r12d
	je	.Lbit_window_295
.Lbit_window_278:
	mov	DWORD PTR 64[rbx], 1
.Lbit_window_279:
	mov	DWORD PTR 32[rbx], r12d
	mov	r13d, DWORD PTR 72[rsp]
	mov	DWORD PTR 36[rbx], r13d
	mov	edx, 8
	mov	ecx, 19
	call	"calloc"
	mov	rbp, rax
	test	rax, rax
	je	.Lbit_window_296
	movsxd	rax, r12d
	mov	QWORD PTR 0[rbp], rax
	movsxd	rax, r13d
	mov	QWORD PTR 8[rbp], rax
	movsxd	rax, DWORD PTR 52[rbx]
	mov	QWORD PTR 16[rbp], rax
	movsxd	rax, DWORD PTR 56[rbx]
	mov	QWORD PTR 24[rbp], rax
	movsxd	rax, DWORD PTR 60[rbx]
	mov	QWORD PTR 32[rbp], rax
	movzx	eax, BYTE PTR 1608[rbx]
	mov	QWORD PTR 40[rbp], rax
	movzx	eax, BYTE PTR 1611[rbx]
	mov	QWORD PTR 48[rbp], rax
	movzx	eax, BYTE PTR 1614[rbx]
	mov	QWORD PTR 56[rbp], rax
	movzx	eax, BYTE PTR 1609[rbx]
	mov	QWORD PTR 64[rbp], rax
	movzx	eax, BYTE PTR 1612[rbx]
	mov	QWORD PTR 72[rbp], rax
	movzx	eax, BYTE PTR 1615[rbx]
	mov	QWORD PTR 80[rbp], rax
	movzx	eax, BYTE PTR 1610[rbx]
	mov	QWORD PTR 88[rbp], rax
	movzx	eax, BYTE PTR 1613[rbx]
	mov	QWORD PTR 96[rbp], rax
	movzx	eax, BYTE PTR 1616[rbx]
	mov	QWORD PTR 104[rbp], rax
	movsxd	rax, DWORD PTR 64[rbx]
	mov	QWORD PTR 112[rbp], rax
	movsxd	rax, DWORD PTR 68[rbx]
	mov	QWORD PTR 120[rbp], rax
	mov	rax, QWORD PTR 24[rbx]
	add	rax, 1
	mov	QWORD PTR 24[rbx], rax
	mov	QWORD PTR 128[rbp], rax
	mov	edx, DWORD PTR 2644[rbx]
	lea	rax, .Lbit_window_C77[rip]
	test	edx, edx
	jne	.Lbit_window_297
.Lbit_window_283:
	pxor	xmm1, xmm1
	mov	QWORD PTR 136[rbp], rax
	movsxd	rax, DWORD PTR 2660[rbx]
	mov	QWORD PTR 144[rbp], rax
	mov	DWORD PTR 2648[rbx], 0
	mov	DWORD PTR 2644[rbx], 0
	mov	BYTE PTR 1617[rbx], 0
	mov	DWORD PTR 2660[rbx], 0
	movdqu	xmm2, XMMWORD PTR 72[rbx]
	movups	XMMWORD PTR 840[rbx], xmm2
	movdqu	xmm3, XMMWORD PTR 88[rbx]
	movups	XMMWORD PTR 856[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 104[rbx]
	movups	XMMWORD PTR 872[rbx], xmm4
	movdqu	xmm5, XMMWORD PTR 120[rbx]
	movups	XMMWORD PTR 888[rbx], xmm5
	movdqu	xmm6, XMMWORD PTR 136[rbx]
	movups	XMMWORD PTR 904[rbx], xmm6
	movdqu	xmm7, XMMWORD PTR 152[rbx]
	movups	XMMWORD PTR 920[rbx], xmm7
	movdqu	xmm2, XMMWORD PTR 168[rbx]
	movups	XMMWORD PTR 936[rbx], xmm2
	movdqu	xmm3, XMMWORD PTR 184[rbx]
	movups	XMMWORD PTR 952[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 200[rbx]
	movups	XMMWORD PTR 968[rbx], xmm4
	movdqu	xmm5, XMMWORD PTR 216[rbx]
	movups	XMMWORD PTR 984[rbx], xmm5
	movdqu	xmm6, XMMWORD PTR 232[rbx]
	movups	XMMWORD PTR 1000[rbx], xmm6
	movdqu	xmm7, XMMWORD PTR 248[rbx]
	movups	XMMWORD PTR 1016[rbx], xmm7
	movdqu	xmm2, XMMWORD PTR 264[rbx]
	movups	XMMWORD PTR 1032[rbx], xmm2
	movdqu	xmm3, XMMWORD PTR 280[rbx]
	movups	XMMWORD PTR 1048[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 296[rbx]
	movups	XMMWORD PTR 1064[rbx], xmm4
	mov	rsi, QWORD PTR 312[rbx]
	mov	rdi, QWORD PTR 320[rbx]
	mov	QWORD PTR 1080[rbx], rsi
	mov	QWORD PTR 1088[rbx], rdi
	lea	rax, 328[rbx]
	movdqu	xmm5, XMMWORD PTR 328[rbx]
	movups	XMMWORD PTR 1096[rbx], xmm5
	movdqu	xmm6, XMMWORD PTR 16[rax]
	movups	XMMWORD PTR 1112[rbx], xmm6
	movdqu	xmm7, XMMWORD PTR 32[rax]
	movups	XMMWORD PTR 1128[rbx], xmm7
	movdqu	xmm2, XMMWORD PTR 48[rax]
	movups	XMMWORD PTR 1144[rbx], xmm2
	movdqu	xmm3, XMMWORD PTR 64[rax]
	movups	XMMWORD PTR 1160[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 80[rax]
	movups	XMMWORD PTR 1176[rbx], xmm4
	movdqu	xmm5, XMMWORD PTR 96[rax]
	movups	XMMWORD PTR 1192[rbx], xmm5
	movdqu	xmm6, XMMWORD PTR 112[rax]
	movups	XMMWORD PTR 1208[rbx], xmm6
	movdqu	xmm7, XMMWORD PTR 128[rax]
	movups	XMMWORD PTR 1224[rbx], xmm7
	movdqu	xmm2, XMMWORD PTR 144[rax]
	movups	XMMWORD PTR 1240[rbx], xmm2
	movdqu	xmm3, XMMWORD PTR 160[rax]
	movups	XMMWORD PTR 1256[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 176[rax]
	movups	XMMWORD PTR 1272[rbx], xmm4
	movdqu	xmm5, XMMWORD PTR 192[rax]
	movups	XMMWORD PTR 1288[rbx], xmm5
	movdqu	xmm6, XMMWORD PTR 208[rax]
	movups	XMMWORD PTR 1304[rbx], xmm6
	movdqu	xmm7, XMMWORD PTR 224[rax]
	movups	XMMWORD PTR 1320[rbx], xmm7
	movdqu	xmm2, XMMWORD PTR 240[rax]
	movups	XMMWORD PTR 1336[rbx], xmm2
	lea	rdx, 584[rbx]
	movdqu	xmm3, XMMWORD PTR 584[rbx]
	movups	XMMWORD PTR 1352[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 16[rdx]
	movups	XMMWORD PTR 1368[rbx], xmm4
	movdqu	xmm5, XMMWORD PTR 32[rdx]
	movups	XMMWORD PTR 1384[rbx], xmm5
	movdqu	xmm6, XMMWORD PTR 48[rdx]
	movups	XMMWORD PTR 1400[rbx], xmm6
	movdqu	xmm7, XMMWORD PTR 64[rdx]
	movups	XMMWORD PTR 1416[rbx], xmm7
	movdqu	xmm0, XMMWORD PTR 80[rdx]
	movups	XMMWORD PTR 1432[rbx], xmm0
	movdqu	xmm2, XMMWORD PTR 96[rdx]
	movups	XMMWORD PTR 1448[rbx], xmm2
	movdqu	xmm3, XMMWORD PTR 112[rdx]
	movups	XMMWORD PTR 1464[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 128[rdx]
	movups	XMMWORD PTR 1480[rbx], xmm4
	movdqu	xmm5, XMMWORD PTR 144[rdx]
	movups	XMMWORD PTR 1496[rbx], xmm5
	movdqu	xmm6, XMMWORD PTR 160[rdx]
	movups	XMMWORD PTR 1512[rbx], xmm6
	movdqu	xmm7, XMMWORD PTR 176[rdx]
	movups	XMMWORD PTR 1528[rbx], xmm7
	movdqu	xmm0, XMMWORD PTR 192[rdx]
	movups	XMMWORD PTR 1544[rbx], xmm0
	movdqu	xmm2, XMMWORD PTR 208[rdx]
	movups	XMMWORD PTR 1560[rbx], xmm2
	movdqu	xmm3, XMMWORD PTR 224[rdx]
	movups	XMMWORD PTR 1576[rbx], xmm3
	movdqu	xmm4, XMMWORD PTR 240[rdx]
	movups	XMMWORD PTR 1592[rbx], xmm4
	movdqa	xmm0, xmm1
	movups	XMMWORD PTR 192[rax], xmm1
	movups	XMMWORD PTR 208[rax], xmm1
	movups	XMMWORD PTR 224[rax], xmm1
	movups	XMMWORD PTR 240[rax], xmm1
	mov	edi, 192
	mov	ecx, 0
.Lbit_window_284:
	mov	esi, ecx
	movups	XMMWORD PTR [rax+rsi], xmm0
	movups	XMMWORD PTR 16[rax+rsi], xmm0
	movups	XMMWORD PTR 32[rax+rsi], xmm0
	movups	XMMWORD PTR 48[rax+rsi], xmm0
	add	ecx, 64
	cmp	ecx, edi
	jb	.Lbit_window_284
	movdqa	xmm0, xmm1
	movups	XMMWORD PTR 192[rdx], xmm1
	movups	XMMWORD PTR 208[rdx], xmm1
	movups	XMMWORD PTR 224[rdx], xmm1
	movups	XMMWORD PTR 240[rdx], xmm1
	mov	esi, 192
	mov	eax, 0
.Lbit_window_286:
	mov	ecx, eax
	movups	XMMWORD PTR [rdx+rcx], xmm0
	movups	XMMWORD PTR 16[rdx+rcx], xmm0
	movups	XMMWORD PTR 32[rdx+rcx], xmm0
	movups	XMMWORD PTR 48[rdx+rcx], xmm0
	add	eax, 64
	cmp	eax, esi
	jb	.Lbit_window_286
	mov	WORD PTR 1611[rbx], 0
	mov	BYTE PTR 1613[rbx], 0
	mov	WORD PTR 1614[rbx], 0
	mov	BYTE PTR 1616[rbx], 0
	mov	DWORD PTR 64[rbx], 0
	mov	DWORD PTR 60[rbx], 0
	mov	DWORD PTR 68[rbx], 0
	mov	DWORD PTR 48[rbx], 1
	mov	DWORD PTR 40[rbx], r12d
	mov	DWORD PTR 44[rbx], r13d
	lea	rsi, "frame_kind"[rip]
	mov	rdi, rbp
	call	_bit_mas_register
	add	rsp, 136
	pop	rbx
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	ret
.Lbit_window_295:
	mov	eax, DWORD PTR 72[rsp]
	cmp	DWORD PTR 36[rbx], eax
	jne	.Lbit_window_278
	jmp	.Lbit_window_279
.Lbit_window_296:
	mov	rsi, QWORD PTR 56[rsp]
	lea	rdi, .Lbit_window_C75[rip]
	call	_bit_die
.Lbit_window_297:
	lea	r15d, 1[rdx]
	mov	rcx, r15
	call	"malloc"
	mov	r14, rax
	test	rax, rax
	je	.Lbit_window_298
	lea	rdx, 1617[rbx]
	mov	r8, r15
	mov	rcx, rax
	call	"memcpy"
	mov	rdi, r14
	call	_bit_str_adopt
	jmp	.Lbit_window_283
.Lbit_window_298:
	mov	rcx, rbp
	call	"free"
	mov	rsi, QWORD PTR 56[rsp]
	lea	rdi, .Lbit_window_C76[rip]
	call	_bit_die
	.section .rdata,"dr"
.Lbit_window_C78:
	.ascii "key code must be in 0..255\0"
	.align 8
.Lbit_window_C79:
	.ascii "poll window before reading keys\0"
	.text
	.globl	_bit_window_key
	.def	_bit_window_key;	.scl	2;	.type	32;	.endef
_bit_window_key:
	push	r14
	push	rbp
	push	rbx
	sub	rsp, 32
	mov	rbx, rsi
	mov	rbp, rdx
	mov	rdx, rcx
	mov	r14, rcx
	mov	r8d, 0
	mov	rcx, rdi
	call	"lookup"
	cmp	rbx, 255
	ja	.Lbit_window_306
	cmp	DWORD PTR 48[rax], 0
	je	.Lbit_window_307
	test	rbp, rbp
	jne	.Lbit_window_302
	movzx	eax, BYTE PTR 840[rax+rbx]
.Lbit_window_299:
	add	rsp, 32
	pop	rbx
	pop	rbp
	pop	r14
	ret
.Lbit_window_306:
	mov	rsi, r14
	lea	rdi, .Lbit_window_C78[rip]
	call	_bit_die
.Lbit_window_307:
	mov	rsi, r14
	lea	rdi, .Lbit_window_C79[rip]
	call	_bit_die
.Lbit_window_302:
	cmp	rbp, 1
	je	.Lbit_window_308
	movzx	eax, BYTE PTR 1352[rax+rbx]
	jmp	.Lbit_window_299
.Lbit_window_308:
	movzx	eax, BYTE PTR 1096[rax+rbx]
	jmp	.Lbit_window_299
	.section .rdata,"dr"
	.align 8
.Lbit_window_C80:
	.ascii "poll a live window before present\0"
	.align 8
.Lbit_window_C81:
	.ascii "window resized after poll; poll again and recreate the frame buffer\0"
	.align 8
.Lbit_window_C82:
	.ascii "frame buffer size must equal width*height*4\0"
	.align 8
.Lbit_window_C83:
	.ascii "cannot allocate window repaint buffer\0"
	.align 8
.Lbit_window_C84:
	.ascii "cannot obtain window device context\0"
.Lbit_window_C85:
	.ascii "cannot present window frame\0"
	.text
	.globl	_bit_window_present
	.def	_bit_window_present;	.scl	2;	.type	32;	.endef
_bit_window_present:
	lea	rsp, -120[rsp]
	mov	QWORD PTR 72[rsp], rbx
	mov	QWORD PTR 88[rsp], r12
	mov	rcx, rdi
	mov	r12, rsi
	mov	QWORD PTR 40[rsp], rdx
	mov	r8d, 0
	call	"lookup"
	cmp	QWORD PTR [rax], 0
	je	.Lbit_window_310
	mov	rbx, rax
	cmp	DWORD PTR 48[rax], 0
	je	.Lbit_window_310
	mov	QWORD PTR 96[rsp], r13
	mov	QWORD PTR 104[rsp], r14
	lea	rdx, 60[rsp]
	lea	r8, 56[rsp]
	mov	rcx, rax
	call	"size_of"
	mov	r13d, DWORD PTR 60[rsp]
	cmp	DWORD PTR 40[rbx], r13d
	jne	.Lbit_window_312
	mov	r14d, DWORD PTR 56[rsp]
	cmp	DWORD PTR 44[rbx], r14d
	jne	.Lbit_window_312
	mov	QWORD PTR 80[rsp], rbp
	test	r12, r12
	je	.Lbit_window_314
	movsxd	rbp, r13d
	movsxd	rax, r14d
	imul	rbp, rax
	sal	rbp, 2
	cmp	QWORD PTR 8[r12], rbp
	jne	.Lbit_window_314
	test	rbp, rbp
	jne	.Lbit_window_321
.Lbit_window_309:
	mov	rbp, QWORD PTR 80[rsp]
	mov	r13, QWORD PTR 96[rsp]
	mov	r14, QWORD PTR 104[rsp]
	mov	rbx, QWORD PTR 72[rsp]
	mov	r12, QWORD PTR 88[rsp]
	lea	rsp, 120[rsp]
	ret
.Lbit_window_310:
	mov	QWORD PTR 80[rsp], rbp
	mov	QWORD PTR 96[rsp], r13
	mov	QWORD PTR 104[rsp], r14
	mov	QWORD PTR 112[rsp], r15
	mov	rsi, QWORD PTR 40[rsp]
	lea	rdi, .Lbit_window_C80[rip]
	call	_bit_die
.Lbit_window_312:
	mov	QWORD PTR 80[rsp], rbp
	mov	QWORD PTR 112[rsp], r15
	mov	rsi, QWORD PTR 40[rsp]
	lea	rdi, .Lbit_window_C81[rip]
	call	_bit_die
.Lbit_window_314:
	mov	QWORD PTR 112[rsp], r15
	mov	rsi, QWORD PTR 40[rsp]
	lea	rdi, .Lbit_window_C82[rip]
	call	_bit_die
.Lbit_window_321:
	mov	QWORD PTR 112[rsp], r15
	mov	rcx, QWORD PTR 2664[rbx]
	mov	rdx, rbp
	call	"realloc"
	mov	r15, rax
	test	rax, rax
	je	.Lbit_window_322
	mov	QWORD PTR 2664[rbx], rax
	mov	QWORD PTR 2672[rbx], rbp
	mov	DWORD PTR 2680[rbx], r13d
	mov	DWORD PTR 2684[rbx], r14d
	mov	rdx, QWORD PTR [r12]
	mov	r8, rbp
	mov	rcx, rax
	call	"memcpy"
	mov	rcx, QWORD PTR [rbx]
	call	[QWORD PTR "api"[rip+160]]
	mov	rbp, rax
	test	rax, rax
	je	.Lbit_window_323
	mov	r9, r15
	mov	r8d, r14d
	mov	edx, r13d
	mov	rcx, rax
	call	"draw"
	mov	r12d, eax
	mov	rcx, QWORD PTR [rbx]
	mov	rdx, rbp
	call	[QWORD PTR "api"[rip+168]]
	test	r12d, r12d
	je	.Lbit_window_324
	mov	r15, QWORD PTR 112[rsp]
	jmp	.Lbit_window_309
.Lbit_window_322:
	mov	rsi, QWORD PTR 40[rsp]
	lea	rdi, .Lbit_window_C83[rip]
	call	_bit_die
.Lbit_window_323:
	mov	rsi, QWORD PTR 40[rsp]
	lea	rdi, .Lbit_window_C84[rip]
	call	_bit_die
.Lbit_window_324:
	mov	rsi, QWORD PTR 40[rsp]
	lea	rdi, .Lbit_window_C85[rip]
	call	_bit_die
	.section .rdata,"dr"
.Lbit_window_C86:
	.ascii "cannot close window\0"
	.text
	.globl	_bit_window_close
	.def	_bit_window_close;	.scl	2;	.type	32;	.endef
_bit_window_close:
	lea	rsp, -56[rsp]
	mov	QWORD PTR 40[rsp], rbp
	mov	QWORD PTR 48[rsp], r14
	mov	rbp, rdi
	mov	rdx, rsi
	mov	r14, rsi
	mov	r8d, 1
	mov	rcx, rdi
	call	"lookup"
	test	rax, rax
	je	.Lbit_window_325
	mov	QWORD PTR 32[rsp], rbx
	mov	rbx, rax
	mov	rcx, QWORD PTR [rax]
	test	rcx, rcx
	je	.Lbit_window_327
	call	[QWORD PTR "api"[rip+176]]
	test	eax, eax
	je	.Lbit_window_329
.Lbit_window_327:
	call	_bit_lock
	lea	eax, -1[rbp]
	sal	rax, 4
	add	rax, QWORD PTR "slots"[rip]
	mov	QWORD PTR [rax], 0
	call	_bit_unlock
	mov	rcx, QWORD PTR 2664[rbx]
	call	"free"
	mov	rcx, rbx
	call	"free"
	mov	rbx, QWORD PTR 32[rsp]
.Lbit_window_325:
	mov	rbp, QWORD PTR 40[rsp]
	mov	r14, QWORD PTR 48[rsp]
	lea	rsp, 56[rsp]
	ret
.Lbit_window_329:
	mov	rsi, r14
	lea	rdi, .Lbit_window_C86[rip]
	call	_bit_die
	.section .rdata,"dr"
	.align 32
"frame_kind":
	.quad	19
	.space 136
	.quad	1
	.space 8
	.align 32
"class_name":
	.ascii "b\0i\0t\0.\0n\0a\0t\0i\0v\0e\0.\0w\0i\0n\0d\0o\0w\0.\0v\0"
	.ascii "1\0\0\0"
.lcomm "slot_count",8,8
.lcomm "slots",8,8
.lcomm "api_ready",4,4
.lcomm "api_once",8,8
.lcomm "api",312,32
	.def	"strcmp";	.scl	2;	.type	32;	.endef
	.def	"strlen";	.scl	2;	.type	32;	.endef
	.def	"malloc";	.scl	2;	.type	32;	.endef
	.def	"free";	.scl	2;	.type	32;	.endef
	.def	"memset";	.scl	2;	.type	32;	.endef
	.def	"calloc";	.scl	2;	.type	32;	.endef
	.def	"realloc";	.scl	2;	.type	32;	.endef
	.def	"memcpy";	.scl	2;	.type	32;	.endef

.text

// BEGIN GENERATED COMPILER CLI
	.def	@feat.00;
	.scl	3;
	.type	0;
	.endef
	.globl	@feat.00
@feat.00 = 0
	.def	_bit_cli_tty;
	.scl	2;
	.type	32;
	.endef
	.text
	.globl	_bit_cli_tty                     # -- Begin function _bit_cli_tty
	.p2align	4
_bit_cli_tty:                            # @_bit_cli_tty
# %bb.0:
	sub	rsp, 40
	mov	ecx, 1
	call	_isatty
	xor	ecx, ecx
	test	eax, eax
	setne	cl
	mov	rax, rcx
	add	rsp, 40
	ret
                                        # -- End function
	.def	_bit_cli_notice;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_cli_notice                  # -- Begin function _bit_cli_notice
	.p2align	4
_bit_cli_notice:                         # @_bit_cli_notice
# %bb.0:
	sub	rsp, 40
	mov	r8d, -1
	.p2align	4
L_bit_cli_0:                                # =>This Inner Loop Header: Depth=1
	inc	r8d
	cmp	byte ptr [rdi + r8], 0
	jne	L_bit_cli_0
# %bb.2:
	mov	ecx, 2
	mov	rdx, rdi
                                        # kill: def $r8d killed $r8d killed $r8
	call	_write
	add	rsp, 40
	ret
                                        # -- End function
	.def	_bit_cli_self;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_cli_self                    # -- Begin function _bit_cli_self
	.p2align	4
_bit_cli_self:                           # @_bit_cli_self
# %bb.0:
	sub	rsp, 72
	mov	ecx, 65536
	call	malloc
	test	rax, rax
	je	L_bit_cli_2
# %bb.2:
	mov	rsi, rax
	mov	byte ptr [rax], 0
	mov	ecx, 65536
	call	malloc
	test	rax, rax
	je	L_bit_cli_3
# %bb.4:
	mov	rdi, rax
	xor	ecx, ecx
	mov	rdx, rax
	mov	r8d, 32768
	call	qword ptr [rip + __imp_GetModuleFileNameW]
	add	eax, -32768
	cmp	eax, -32767
	jb	L_bit_cli_1
# %bb.5:
	xorps	xmm0, xmm0
	movups	xmmword ptr [rsp + 48], xmm0
	mov	qword ptr [rsp + 32], rsi
	mov	dword ptr [rsp + 40], 65536
	mov	ecx, 65001
	xor	edx, edx
	mov	r8, rdi
	mov	r9d, -1
	call	qword ptr [rip + __imp_WideCharToMultiByte]
	test	eax, eax
	jne	L_bit_cli_4
L_bit_cli_1:
	mov	byte ptr [rsi], 0
	jmp	L_bit_cli_4
L_bit_cli_2:
	xor	esi, esi
	jmp	L_bit_cli_5
L_bit_cli_3:
	mov	rdi, rsi
	xor	esi, esi
L_bit_cli_4:
	mov	rcx, rdi
	call	free
L_bit_cli_5:
	mov	rax, rsi
	add	rsp, 72
	ret
                                        # -- End function
	.def	_bit_cli_background;
	.scl	2;
	.type	32;
	.endef
	.globl	_bit_cli_background              # -- Begin function _bit_cli_background
	.p2align	4
_bit_cli_background:                     # @_bit_cli_background
# %bb.0:
	push	r14
	push	rbx
	sub	rsp, 216
	mov	rcx, rsi
	mov	edx, 1281
	mov	r8d, 384
	call	_open
	mov	rbx, -1
	test	eax, eax
	js	L_bit_cli_17
# %bb.1:
	mov	ecx, eax
	call	_close
	mov	ecx, 131072
	call	malloc
	test	rax, rax
	je	L_bit_cli_11
# %bb.2:
	mov	r14, rax
	mov	ecx, 65536
	call	malloc
	test	rax, rax
	je	L_bit_cli_10
# %bb.3:
	mov	rbx, rax
	mov	byte ptr [rax], 34
	movzx	r8d, byte ptr [rdi]
	mov	ecx, 1
	mov	edx, 1
	test	r8b, r8b
	je	L_bit_cli_7
# %bb.4:
	mov	r9d, 1
	.p2align	4
L_bit_cli_6:                                # =>This Inner Loop Header: Depth=1
	mov	byte ptr [rbx + r9], r8b
	movzx	r8d, byte ptr [rdi + r9]
	lea	rdx, [r9 + 1]
	test	r8b, r8b
	je	L_bit_cli_7
# %bb.6:                                #   in Loop: Header=BB3_5 Depth=1
	cmp	r9d, 29999
	mov	r9, rdx
	jb	L_bit_cli_6
L_bit_cli_7:
	add	rax, rdx
	mov	byte ptr [rbx + rdx], 34
	neg	rdx
	mov	r8b, 32
	lea	rdi, [rip + L_bit_cli_18]
	.p2align	4
L_bit_cli_8:                                # =>This Inner Loop Header: Depth=1
	mov	byte ptr [rax + rcx], r8b
	movzx	r8d, byte ptr [rcx + rdi]
	dec	rdx
	inc	rcx
	cmp	rcx, 27
	jne	L_bit_cli_8
# %bb.9:
	movzx	ecx, byte ptr [rsi]
	mov	eax, 1
	sub	rax, rdx
	test	cl, cl
	je	L_bit_cli_12
# %bb.10:
	neg	rdx
	cmp	rdx, 64998
	ja	L_bit_cli_12
# %bb.11:
	lea	rdi, [rsi + 1]
	.p2align	4
L_bit_cli_9:                               # =>This Inner Loop Header: Depth=1
	lea	rdx, [rax + 1]
	mov	byte ptr [rbx + rax], cl
	movzx	ecx, byte ptr [rdi]
	test	cl, cl
	je	L_bit_cli_13
# %bb.13:                               #   in Loop: Header=BB3_12 Depth=1
	inc	rdi
	cmp	rax, 64999
	mov	rax, rdx
	jb	L_bit_cli_9
	jmp	L_bit_cli_13
L_bit_cli_10:
	mov	rcx, r14
	call	free
L_bit_cli_11:
	mov	rcx, rsi
	call	_unlink
	jmp	L_bit_cli_17
L_bit_cli_12:
	mov	rdx, rax
L_bit_cli_13:
	mov	eax, edx
	inc	edx
	mov	byte ptr [rbx + rax], 34
	mov	byte ptr [rbx + rdx], 0
	xorps	xmm6, xmm6
	movaps	xmmword ptr [rsp + 192], xmm6
	movaps	xmmword ptr [rsp + 176], xmm6
	movaps	xmmword ptr [rsp + 160], xmm6
	movaps	xmmword ptr [rsp + 144], xmm6
	movaps	xmmword ptr [rsp + 128], xmm6
	movaps	xmmword ptr [rsp + 112], xmm6
	mov	qword ptr [rsp + 208], 0
	movaps	xmmword ptr [rsp + 80], xmm6
	mov	qword ptr [rsp + 96], 0
	mov	qword ptr [rsp + 112], 104
	mov	qword ptr [rsp + 32], r14
	mov	dword ptr [rsp + 40], 65536
	xor	edi, edi
	mov	ecx, 65001
	xor	edx, edx
	mov	r8, rbx
	mov	r9d, -1
	call	qword ptr [rip + __imp_MultiByteToWideChar]
	test	eax, eax
	je	L_bit_cli_14
# %bb.19:
	lea	rax, [rsp + 80]
	mov	qword ptr [rsp + 72], rax
	lea	rax, [rsp + 112]
	mov	qword ptr [rsp + 64], rax
	movups	xmmword ptr [rsp + 48], xmm6
	mov	dword ptr [rsp + 40], 134217728
	mov	dword ptr [rsp + 32], 0
	xor	ecx, ecx
	mov	rdx, r14
	xor	r8d, r8d
	xor	r9d, r9d
	call	qword ptr [rip + __imp_CreateProcessW]
	test	eax, eax
	setne	dil
L_bit_cli_14:
	test	dil, dil
	je	L_bit_cli_15
# %bb.21:
	mov	rcx, qword ptr [rsp + 80]
	mov	rsi, qword ptr [rip + __imp_CloseHandle]
	call	rsi
	mov	rcx, qword ptr [rsp + 88]
	call	rsi
	jmp	L_bit_cli_16
L_bit_cli_15:
	mov	rcx, rsi
	call	_unlink
L_bit_cli_16:
	mov	rcx, rbx
	call	free
	mov	rcx, r14
	call	free
	movzx	ebx, dil
	dec	rbx
L_bit_cli_17:
	mov	rax, rbx
	add	rsp, 216
	pop	rbx
	pop	r14
	ret
                                        # -- End function
	.section	.rdata,"dr"
L_bit_cli_18:                                 # @.str
	.asciz	" --internal-update-check \""

	.section	.debug$S,"dr"
	.p2align	2, 0x0
	.long	4                               # Debug section magic
	.long	241
	.long	L_bit_cli_24-L_bit_cli_19                   # Subsection size
L_bit_cli_19:
	.short	L_bit_cli_21-L_bit_cli_20                   # Record length
L_bit_cli_20:
	.short	4353                            # Record kind: S_OBJNAME
	.long	0                               # Signature
	.byte	0                               # Object name
	.p2align	2, 0x0
L_bit_cli_21:
	.short	L_bit_cli_23-L_bit_cli_22                   # Record length
L_bit_cli_22:
	.short	4412                            # Record kind: S_COMPILE3
	.long	0                               # Flags and language
	.short	208                             # CPUType
	.short	0                               # Frontend version
	.short	0
	.short	0
	.short	0
	.short	65535                           # Backend version
	.short	0
	.short	0
	.short	0
	.byte	0                               # Null-terminated compiler version string
	.p2align	2, 0x0
L_bit_cli_23:
L_bit_cli_24:
	.p2align	2, 0x0

.text
// END GENERATED COMPILER CLI
