#!/usr/bin/env python3
# Делает rt/x86_64-windows.s:
#   - ядро (print, число/строка, склейка, память) — написано под Windows ABI вручную;
#   - массивы, bytes, срезы строк, ФАЙЛЫ, ВВОД, ОС — берутся из System V среды
#     (rt/x86_64.s), а вызовы libc в них подменяются на тонкие обёртки _w_*,
#     прячущие Windows ABI. Пара функций (stat, чтение строки, список папки,
#     число ядер) переписаны под Windows API вручную.
import re
src = open("rt/x86_64.s").read()

def octal(s):
    return '"' + "".join(chr(b) if 32 <= b < 127 and b not in (34, 92) else "\\%03o" % b
                         for b in s.encode()) + '"'

# ── функции из System V «как есть» (оборачиваем только libc-вызовы) ──
NEED = ["_bit_fail", "_bit_mas_join_num", "_bit_mas_join_dec", "_bit_mas_join_values", "_bit_fileinfo_from_paths", '_bit_mas_has_refs', '_bit_mas_set_refs', '_bit_mas_add_ref', '_bit_mas_insert_ref', '_bit_mas_set_ref', '_bit_mas_remove_ref', '_bit_mas_pop_ref', '_bit_mas_register_ref_copy', "_bit_value_retain", "_bit_value_release", "_bit_map_entry_release", "_bit_mas_kind", "_bit_mas_register_backed_strings", "_bit_mas_register_adopt_strings", "_bit_mas_register_string_copy", "_bit_mas_add_str", "_bit_mas_insert_str", "_bit_mas_set_str", "_bit_mas_remove_str", "_bit_mas_pop_str", "_bit_mas_set_strings", "_bit_mas_has_strings", "_bit_mas_register", "_bit_mas_retain", "_bit_mas_release", "_bit_str_find", "_bit_str_retain", "_bit_str_adopt", "_bit_str_release", "_bit_to_str", "_bit_mas_new", "_bit_mas_add", "_bit_mas_insert",
        "_bit_mas_remove", "_bit_mas_str",
        "_bit_mas_slice", "_bit_mas_sum", "_bit_mas_sort",
        "_bit_bytes_new", "_bit_bytes_add", "_bit_bytes_slice", "_bit_bytes_text",
        "_bit_bytes_str", "_bit_bytes_num", "_bit_bytes_put", "_bit_bytes_addr",
        "_bit_bytes_free",
        "_bit_str_slice", "_bit_str_num", "_bit_str_lines",
        "_bit_str_starts", "_bit_str_ends", "_bit_str_trim",
        "_bit_substr", "_bit_str_split", "_bit_str_replace",
        "_bit_mas_join", "_bit_mas_text", "_bit_str_bytes", "_bit_hexval_ptr",
        "_bit_ipow", "_bit_str_find_raw",
        "_bit_setjmp", "_bit_longjmp", "_bit_mas_argv", "_bit_procs_add", "_bit_procs_finish",
        "_bit_term_stderr", "_bit_args",
        "_bit_random_seed", "_bit_random_next", "_bit_random_range",
        "_bit_map_find", "_bit_map_set", "_bit_map_remove", "_bit_str_hash", "_bit_map_index_build", "_bit_map_index_drop", "_bit_map_index_add",
        "_bit_map_keys", "_bit_map_values", "_bit_key_cmp", "_bit_mas_sort_by",
        "_bit_str_index", "_bit_str_contains", "_bit_str_upper", "_bit_str_lower",
        "_bit_str_code", "_bit_num_char", "_bit_str_pad", "_bit_str_pad_left",
        "_bit_str_pad_do", "_bit_str_repeat", "_bit_num_hex"]
WRAP = ["calloc", "memcpy", "qsort", "realloc", "strlen", "free", "getentropy"]
# сеть: переносим и оборачиваем вызовы Winsock
NET = ["_bit_tcp_connect", "_bit_udp_connect", "_bit_ip_connect", "_bit_tcp_listen", "_bit_tcp_listen_at",
       "_bit_tcp_accept", "_bit_sock_peer", "_bit_sock_send", "_bit_sock_recv", "_bit_sock_recv_timed", "_bit_sock_recv_bytes",
       "_bit_sock_close", "_bit_resolve"]
SOCK = ["accept", "bind", "connect", "getpeername", "gethostbyname", "inet_ntop", "inet_pton",
        "listen", "setsockopt", "recv", "send", "socket", "strlen", "free"]
# файлы, ввод, ОС — переносим с заменой libc на _w_* обёртки.
# (_bit_kind, _bit_dir_list, _bit_os_cpus, _bit_readline — вручную под Windows)
FILES = ["_bit_file_read", "_bit_file_size", "_bit_file_write", "_bit_file_lines",
         "_bit_dir_exists", "_bit_file_exists", "_bit_file_remove", "_bit_dir_remove",
         "_bit_move", "_bit_copy_temp", "_bit_copy", "_bit_dir_make", "_bit_basename",
         "_bit_file_line", "_bit_file_slice", "_bit_file_load", "_bit_file_save",
         "_bit_file_load_at", "_bit_file_save_at", "_bit_dir_walk", "_bit_walk_into",
         "_bit_errpath", "_bit_dir_walk_info", "_bit_remove_error",
         "_bit_input_num", "_bit_input_dec", "_bit_input_str", "_bit_input_bool",
         "_bit_os_host", "_bit_os_user", "_bit_os_now",
         "_bit_run", "_bit_run_live", "_bit_status",
         "_bit_env", "_bit_str_hex", "_bit_str_num_checked"]

# ── подмена libc-вызовов на обёртки _w_* ──
#   символ-в-исходнике : (имя обёртки, настоящая функция libc, число аргументов)
#   настоящая функция None → обёртка уже есть в ядре (realloc/free) или написана вручную.
LIBC = {
    "_fopen":   ("fopen",   "fopen",   2), "_fclose": ("fclose", "fclose", 1),
    "_fread":   ("fread",   "fread",   4), "_fwrite": ("fwrite", "fwrite", 4),
    "_fseek":   ("fseek",   "fseek",   3), "_ftell":  ("ftell",  "ftell",  1),
    "_fseeko":  ("fseeko",  "_fseeki64", 3), "_fdopen": ("fdopen", "_fdopen", 2),
    "_close":   ("close",   "_close", 1),
    "_ferror":  ("ferror",  "ferror",  1), "_fflush": ("fflush", "fflush", 1),
    "_fputs":   ("fputs",   "fputs",   2), "_strrchr":("strrchr","strrchr",2),
    "_rename":  ("rename",  None, None), "_mkstemp": ("mkstemp", "mkstemp", 1), "_strcmp": ("strcmp", "strcmp", 2),
    "_strtoll": ("strtoll", "strtoll", 3), "_strtod": ("strtod", "strtod", 2),
    "_getenv":  ("getenv",  "getenv",  1), "_time":   ("time",   "time",   1),
    "_unlink":  ("unlink",  "_unlink", 1), "_rmdir":  ("rmdir",  "_rmdir", 1),
    "_mkdir":   ("mkdir",   "_mkdir",  1), "_popen":  ("popen",  "_popen", 2),
    "_pclose":  ("pclose",  "_pclose", 1), "_system": ("system", "system", 1),
    "_realloc": ("realloc", None, None),   "_free":   ("free",   None, None),
    "___error": ("errno",   None, None),   "_gethostname": ("gethostname", None, None),
}

def extract_raw(name):
    i = src.index("\n" + name + ":")
    m = re.search(r"\n(_bit_[a-z_0-9]+:|\.section|\.data)", src[i + 1:])
    return src[i + 1: i + 1 + m.start()].rstrip() + "\n"

def wrapcalls(body, names):
    for w in names:
        body = body.replace("call _" + w + "\n", "call _w_" + w + "\n")
        body = body.replace("call _" + w + " ", "call _w_" + w + " ")
    return body

def extract(name):
    body = wrapcalls(extract_raw(name), WRAP)
    if name == "_bit_fail": body = body.replace("call _malloc", "call _w_malloc")
    # snprintf is C99 and available as such under mingw
    return body.replace("call _snprintf", "call snprintf")

def replace_once(body, old, new):
    if body.count(old) != 1:
        raise ValueError(f"expected one occurrence of {old!r}")
    return body.replace(old, new, 1)

def extract_net(name):
    b = wrapcalls(extract_raw(name), SOCK)
    if name == "_bit_ip_connect":
        b = b.replace("mov word ptr [rdx], 0x210", "mov word ptr [rdx], 2")
    if name == "_bit_tcp_listen_at":
        b = b.replace("mov word ptr [rsp], 0x210", "mov word ptr [rsp], 2")
    # Windows SOCKET is pointer-sized; only INVALID_SOCKET (-1) signals failure.
    if name in ("_bit_ip_connect", "_bit_tcp_listen_at"):
        b = replace_once(b, "    call _w_socket\n    test eax, eax\n    js 9f\n    mov ebx, eax",
                         "    call _w_socket\n    cmp rax, -1\n    je 9f\n    mov rbx, rax")
        b = b.replace("mov edi, ebx", "mov rdi, rbx")
        b = replace_once(b, "mov eax, ebx", "mov rax, rbx")
    if name == "_bit_tcp_accept":
        b = replace_once(b, "    call _w_accept\n    test eax, eax\n    js 9f",
                         "    call _w_accept\n    cmp rax, -1\n    je 9f")
    if name == "_bit_sock_recv":
        b = replace_once(b, "test rax, rax\n    js 9f", "test eax, eax\n    js 9f\n    mov eax, eax")
    b = b.replace("call _close\n", "call _w_closesocket\n")
    b = b.replace("jmp _close\n", "jmp _w_closesocket\n").replace("jmp _close", "jmp _w_closesocket")
    return b

def extract_file(name):
    b = extract_raw(name)
    for sym, (w, _inner, _n) in LIBC.items():
        b = b.replace("call " + sym + "\n", "call _w_" + w + "\n")
        b = b.replace("call " + sym + " ", "call _w_" + w + " ")
    if name == "_bit_dir_make":
        # The POSIX prefix walk only splits '/'. Windows paths from HOME or
        # BIT_HOME can use '\\' or both separators. Preserve each original
        # separator after probing the prefix and skip the bare drive name.
        b = replace_once(b, "    cmp eax, 47\n    jne 2f\n    mov byte ptr [r13], 0",
                         "    cmp eax, 47\n    je 5f\n    cmp eax, 92\n    jne 2f\n"
                         "5:  lea rdx, [rbx + 2]\n    cmp r13, rdx\n    jne 6f\n"
                         "    cmp byte ptr [rbx + 1], 58\n    je 2f\n"
                         "6:  mov r14d, eax\n    mov byte ptr [r13], 0")
        b = replace_once(b, "    mov byte ptr [r13], 47", "    mov byte ptr [r13], r14b")
    return b

transformed = "\n".join(extract(n) for n in NEED) + "\n" + "\n".join(extract_net(n) for n in NET)
files_asm = "\n".join(extract_file(n) for n in FILES)

# Also recognize backslashes and drive-relative names on Windows.
prefix = """    mov esi, 47
    call _w_strrchr
    xor esi, esi
    test rax, rax
    jz 1f
    sub rax, rbx
    lea rsi, [rax + 1]
1:  mov rdi, rbx
    call _bit_substr"""
win_prefix = """    mov esi, 47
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
    call _bit_substr"""
assert files_asm.count(prefix) == 1
files_asm = files_asm.replace(prefix, win_prefix)

# ── printf в вводе: System V (al=кол-во xmm) → Windows x64 (аргументы в rcx,rdx,r8) ──
PRINTF_FIX = [
 ("    lea rdi, [rip + Lrt_numr]\n    mov rsi, r12\n    mov rdx, r13\n    xor eax, eax\n    call _printf\n",
  "    lea rcx, [rip + Lrt_numr]\n    mov rdx, r12\n    mov r8, r13\n    sub rsp, 32\n    call printf\n    add rsp, 32\n"),
 ("6:  lea rdi, [rip + Lrt_num]\n    xor eax, eax\n    call _printf\n",
  "6:  lea rcx, [rip + Lrt_num]\n    sub rsp, 32\n    call printf\n    add rsp, 32\n"),
 ("    lea rdi, [rip + Lrt_decr]\n    movq xmm0, r12\n    movq xmm1, r13\n    mov eax, 2\n    call _printf\n",
  "    lea rcx, [rip + Lrt_decr]\n    mov rdx, r12\n    movq xmm1, r12\n    mov r8, r13\n    movq xmm2, r13\n    sub rsp, 32\n    call printf\n    add rsp, 32\n"),
 ("6:  lea rdi, [rip + Lrt_dec]\n    xor eax, eax\n    call _printf\n",
  "6:  lea rcx, [rip + Lrt_dec]\n    sub rsp, 32\n    call printf\n    add rsp, 32\n"),
 ("    lea rdi, [rip + Lrt_boolm]\n    xor eax, eax\n    call _printf\n",
  "    lea rcx, [rip + Lrt_boolm]\n    sub rsp, 32\n    call printf\n    add rsp, 32\n"),
]
for old, new in PRINTF_FIX:
    assert files_asm.count(old) == 1, ("printf fix", old[:40])
    files_asm = files_asm.replace(old, new)

# ── автоматические обёртки libc: вход по-нашему (rdi,rsi,rdx,rcx), внутри Windows ABI ──
def gw(wname, inner, argc):
    mv = []
    if argc >= 4: mv.append("    mov r9, rcx")
    if argc >= 3: mv.append("    mov r8, rdx")
    if argc >= 2: mv.append("    mov rdx, rsi")
    if argc >= 1: mv.append("    mov rcx, rdi")
    body = "\n".join(mv)
    if body:
        body += "\n"
    # Windows long is 32-bit; file.sz and file.load check the full RAX for -1.
    widen = "    movsxd rax, eax\n" if wname == "ftell" else ""
    return "_w_%s:\n%s    sub rsp, 40\n    call %s\n%s    add rsp, 40\n    ret\n" % (wname, body, inner, widen)

GENW = "".join(gw(w, inner, n) for (w, inner, n) in LIBC.values() if inner is not None)

CORE = r"""// ─────────── среда выполнения bit (Windows x64) ───────────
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

_bit_set_errcode:                    # rdi = pending code for the next raise; word 7 is scratch
    push rbp
    mov rbp, rsp
    push rbx
    and rsp, -16
    sub rsp, 32
    mov rbx, rdi
    call _bit_tstate
    mov [rax + 56], rbx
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
    xor edx, edx
Lrt_die_common:                      # rdx = owned message allocation, or null
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    and rsp, -16
    sub rsp, 32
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
    call _w_free
1:  mov rcx, [rbx + 8]
    cmp rcx, [r13 + 176]
    je 2f
    call _bit_drop_owned
    jmp 1b
2:  mov rdi, r13
    mov esi, 1
    lea rsp, [rbp - 32]
    pop r14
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

"""

# ── обёртки и функции для файлов/ввода/ОС, написанные под Windows вручную ──
WINEXTRA = r"""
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
_bit_readline:                      // rdi = строка программы → буфер: string забирает, num/dec/bool освобождают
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
    mov rdi, rbx
    call _w_free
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

"""

NET_WRAPPERS = r"""
_bit_fetch:                         # rdi=url, rsi=source line
    mov rcx, rsi
    xor esi, esi
    xor edx, edx
    xor r8d, r8d                  # ordinary HTTP: no release limits
    xor r9d, r9d
    jmp _bit_http_native

_bit_http_post:                     # rdi=url, rsi=body, rdx=source line
    mov rcx, rdx
    xor edx, edx
    xor r8d, r8d                  # ordinary HTTP: no release limits
    xor r9d, r9d
    jmp _bit_http_native

_bit_download:                      # rdi=url, rsi=path, rdx=source line
    mov rcx, rdx
    mov rdx, rsi
    xor esi, esi
    xor r8d, r8d                  # ordinary HTTP: no release limits
    xor r9d, r9d
    jmp _bit_http_native

_bit_fetch_bounded:                 # url, cap, timeout ms, source line
    mov r8, rsi
    mov r9, rdx
    xor esi, esi
    xor edx, edx
    jmp Lbit_http_bounded

_bit_download_bounded:              # url, path, cap, timeout ms, source line
    mov r9, rcx
    mov rcx, r8
    mov r8, rdx
    mov rdx, rsi
    xor esi, esi
Lbit_http_bounded:
    cmp r8, 1
    jl Lbit_http_bad_bounds
    cmp r8, 16777216
    jg Lbit_http_bad_bounds
    cmp r9, 1
    jl Lbit_http_bad_bounds
    cmp r9, 60000
    jle _bit_http_native
Lbit_http_bad_bounds:
    lea rdi, [rip + Lrt_ehttp_bounds]
    mov rsi, rcx
    jmp _bit_die

_bit_http_remaining:                # absolute tick -> milliseconds or 0
    sub rsp, 40
    mov [rsp + 32], rdi
    call GetTickCount64
    mov rcx, [rsp + 32]
    sub rcx, rax
    mov eax, 0
    cmova rax, rcx
    add rsp, 40
    ret

# Release requests are asynchronous: WinHTTP's response timeout is checked only
# when the socket delivers data. Events enforce our own monotonic wait budget.
# Context (24 bytes): operation event, close event, status, result/error.
_bit_http_callback:                 # Win64: handle, context, status, data, length
    test rdx, rdx
    jz Lbit_http_callback_return
    cmp r8d, 0x800                 # HANDLE_CLOSING is the final callback
    je Lbit_http_callback_close
    xor eax, eax
    cmp r8d, 0x80000               # READ_COMPLETE
    jne Lbit_http_callback_error
    mov eax, [rsp + 40]            # dwStatusInformationLength is the read size
    jmp Lbit_http_callback_done
Lbit_http_callback_error:
    cmp r8d, 0x200000              # REQUEST_ERROR: WINHTTP_ASYNC_RESULT
    jne Lbit_http_callback_phase
    mov eax, [r9 + 8]              # dwError follows the pointer-sized dwResult
    jmp Lbit_http_callback_done
Lbit_http_callback_phase:
    cmp r8d, 0x400000              # SENDREQUEST_COMPLETE
    je Lbit_http_callback_done
    cmp r8d, 0x20000               # HEADERS_AVAILABLE
    jne Lbit_http_callback_return  # e.g. HANDLE_CREATED
Lbit_http_callback_done:
    mov [rdx + 16], r8d
    mov [rdx + 20], eax
    mov rcx, [rdx]
    jmp Lbit_http_callback_signal
Lbit_http_callback_close:
    mov rcx, [rdx + 8]
Lbit_http_callback_signal:
    # No context access after signaling: waiter owns and may now release it.
    sub rsp, 40
    call SetEvent
    add rsp, 40
Lbit_http_callback_return:
    ret

_bit_http_wait_step:                # context, deadline, expected -> bytes/0, -1 timeout, -2 failure
    sub rsp, 56
    mov [rsp + 32], rdi
    mov [rsp + 40], rsi
    mov [rsp + 48], edx
    mov rdi, rsi
    call _bit_http_remaining
    test eax, eax
    jz Lbit_http_wait_timeout
    mov edx, eax
    mov rcx, [rsp + 32]
    mov rcx, [rcx]
    call WaitForSingleObject
    cmp eax, 258                   # WAIT_TIMEOUT
    je Lbit_http_wait_timeout
    test eax, eax                  # WAIT_OBJECT_0
    jnz Lbit_http_wait_error
    # A completion delivered after the deadline must not commit an output.
    mov rdi, [rsp + 40]
    call _bit_http_remaining
    test eax, eax
    jz Lbit_http_wait_timeout
    mov rcx, [rsp + 32]
    mov eax, [rcx + 16]
    cmp eax, [rsp + 48]
    je Lbit_http_wait_result
    cmp eax, 0x200000              # REQUEST_ERROR
    jne Lbit_http_wait_error
    cmp dword ptr [rcx + 20], 12002 # ERROR_WINHTTP_TIMEOUT
    jne Lbit_http_wait_error
Lbit_http_wait_timeout:
    mov rax, -1
    jmp Lbit_http_wait_return
Lbit_http_wait_error:
    mov rax, -2
    jmp Lbit_http_wait_return
Lbit_http_wait_result:
    mov eax, [rcx + 20]
Lbit_http_wait_return:
    add rsp, 56
    ret

_bit_http_native:                   # url, post or 0, path or 0, line, cap, timeout ms
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 584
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
    mov [rsp + 488], r8          # body cap; zero for ordinary HTTP
    mov [rsp + 496], r9          # release deadline after conversion below
    mov dword ptr [rsp + 512], 0 # release failure: 1 size, 2 timeout
    mov qword ptr [rsp + 520], 0 # auto-reset operation event
    mov qword ptr [rsp + 528], 0 # close event
    mov dword ptr [rsp + 544], 0 # callback registered
    test r9, r9
    jz Lbit_http_url
    call GetTickCount64
    add [rsp + 496], rax
Lbit_http_url:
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
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_utf16
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_timeouts]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 504], rax
    mov rcx, [rsp + 224]
    lea rdx, [rip + Lrt_wh_callback]
    call GetProcAddress
    test rax, rax
    jz 90f
    mov [rsp + 552], rax
    # Pin only this system WinHTTP DLL: its worker may still be returning
    # from our last callback when we balance the LoadLibraryExA reference.
    mov ecx, 5                     # GET_MODULE_HANDLE_EX_FLAG_PIN | FROM_ADDRESS
    mov rdx, [rsp + 288]
    lea r8, [rsp + 568]
    call GetModuleHandleExA
    test eax, eax
    jz 90f
Lbit_http_utf16:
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
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_open
    mov qword ptr [rsp + 32], 0x10000000 # WINHTTP_FLAG_ASYNC; release GET only
Lbit_http_open:
    call qword ptr [rsp + 304]
    test rax, rax
    jz 90f
    mov [rsp + 200], rax
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_connect
    # Also configure WinHTTP's own socket/resolve limits (connect at most 10s).
    mov rdi, [rsp + 496]
    call _bit_http_remaining
    test eax, eax
    jz Lbit_http_timeout
    mov edx, 10000
    cmp eax, edx
    cmovb edx, eax
    mov rcx, [rsp + 200]
    mov r8d, edx
    mov r9d, edx
    mov [rsp + 32], rdx
    call qword ptr [rsp + 504]
    test eax, eax
    jz 90f
Lbit_http_connect:
    mov rcx, [rsp + 200]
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
5:  cmp qword ptr [rsp + 488], 0
    je Lbit_http_send
    xor ecx, ecx
    xor edx, edx                   # auto reset
    xor r8d, r8d                  # initially unsignaled
    xor r9d, r9d
    call CreateEventW
    test rax, rax
    jz 90f
    mov [rsp + 520], rax
    xor ecx, ecx
    xor edx, edx
    xor r8d, r8d
    xor r9d, r9d
    call CreateEventW
    test rax, rax
    jz 90f
    mov [rsp + 528], rax
    lea rax, [rsp + 520]
    mov [rsp + 560], rax
    mov rcx, [rsp + 216]
    mov edx, 45                   # WINHTTP_OPTION_CONTEXT_VALUE
    lea r8, [rsp + 560]
    mov r9d, 8
    call qword ptr [rsp + 456]
    test eax, eax
    jz 90f
    mov rcx, [rsp + 216]
    lea rdx, [rip + _bit_http_callback]
    mov r8d, 0x006a0c00           # HANDLES | HEADERS_AVAILABLE | READ_COMPLETE | REQUEST_ERROR | SENDREQUEST_COMPLETE
    xor r9d, r9d
    call qword ptr [rsp + 552]
    cmp rax, -1                   # WINHTTP_INVALID_STATUS_CALLBACK
    je 90f
    mov dword ptr [rsp + 544], 1
    mov rdi, [rsp + 496]
    call _bit_http_remaining
    test eax, eax
    jz Lbit_http_timeout
Lbit_http_send:
    mov rcx, [rsp + 216]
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
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_send_request
    mov rax, [rsp + 560]
    mov [rsp + 48], rax           # WinHttpSendRequest context
Lbit_http_send_request:
    call qword ptr [rsp + 328]
    test eax, eax
    jz Lbit_http_transfer_error
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_receive
    lea rdi, [rsp + 520]
    mov rsi, [rsp + 496]
    mov edx, 0x400000
    call _bit_http_wait_step
    cmp rax, -1
    je Lbit_http_timeout
    test rax, rax
    js 90f
Lbit_http_receive:
    mov rcx, [rsp + 216]
    xor edx, edx
    call qword ptr [rsp + 336]
    test eax, eax
    jz Lbit_http_transfer_error
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_headers
    lea rdi, [rsp + 520]
    mov rsi, [rsp + 496]
    mov edx, 0x20000
    call _bit_http_wait_step
    cmp rax, -1
    je Lbit_http_timeout
    test rax, rax
    js 90f
Lbit_http_headers:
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
    mov rax, [rsp + 488]
    test rax, rax
    jz 61f
    cmp [rsp + 392], rax
    ja Lbit_http_large
61: cmp qword ptr [rsp + 488], 0
    je Lbit_http_buffer
    mov rdi, [rsp + 496]
    call _bit_http_remaining
    test eax, eax
    jz Lbit_http_timeout
Lbit_http_buffer:
    mov edi, 8192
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
    mov rax, [rsp + 488]
    test rax, rax
    jz Lbit_http_text_alloc
    inc rax
    cmp rax, rdi
    cmovb rdi, rax
Lbit_http_text_alloc:
    mov [rsp + 256], rdi
    call _bit_alloc
    mov [rsp + 240], rax
7:  cmp qword ptr [rsp + 488], 0
    je Lbit_http_read
    mov rdi, [rsp + 496]
    call _bit_http_remaining
    test eax, eax
    jz Lbit_http_timeout
Lbit_http_read:
    mov dword ptr [rsp + 272], 0
    mov rcx, [rsp + 216]
    mov rdx, [rsp + 376]
    mov r8d, 8192
    lea r9, [rsp + 272]
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_read_data
    xor r9d, r9d                  # async WinHttpReadData requires a null count pointer
Lbit_http_read_data:
    call qword ptr [rsp + 344]
    test eax, eax
    jz Lbit_http_transfer_error
    cmp qword ptr [rsp + 488], 0
    je Lbit_http_byte_count
    lea rdi, [rsp + 520]
    mov rsi, [rsp + 496]
    mov edx, 0x80000
    call _bit_http_wait_step
    cmp rax, -1
    je Lbit_http_timeout
    test rax, rax
    js 90f
    cmp eax, 8192
    ja 90f
    mov [rsp + 272], eax
    mov rcx, [rsp + 488]
    sub rcx, [rsp + 248]
    cmp rax, rcx
    ja Lbit_http_large
    test r13, r13
    jnz Lbit_http_byte_count
    # Release metadata is text; reject NUL instead of exposing a partial string.
    mov r10, [rsp + 376]
    xor r11d, r11d
Lbit_http_text_check:
    cmp r11d, eax
    jae Lbit_http_byte_count
    cmp byte ptr [r10 + r11], 0
    je 90f
    inc r11d
    jmp Lbit_http_text_check
Lbit_http_byte_count:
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
    mov rcx, [rsp + 488]
    test rcx, rcx
    jz Lbit_http_text_grow
    inc rcx
    cmp rsi, rcx
    cmova rsi, rcx
Lbit_http_text_grow:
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
    jmp 90f
Lbit_http_transfer_error:
    cmp qword ptr [rsp + 488], 0
    je 90f
    call GetLastError
    cmp eax, 12002               # ERROR_WINHTTP_TIMEOUT
    jne 90f
Lbit_http_timeout:
    mov dword ptr [rsp + 512], 2
    jmp 90f
Lbit_http_teardown_invariant:
    # Only for a rejected close or invalid owned event. No recovery may unwind
    # the stack while WinHTTP can still access our callback context or buffer.
    lea rdi, [rip + Lrt_winhttp_teardown]
    call _bit_print
    call GetCurrentProcess
    mov rcx, rax
    mov edx, 1
    call TerminateProcess
    mov ecx, 1
    call exit
    jmp Lbit_http_teardown_invariant
Lbit_http_large:
    mov dword ptr [rsp + 512], 1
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
    # Cancel an outstanding operation, if any. WinHTTP guarantees that
    # HANDLE_CLOSING is last; the read buffer and stack context must survive it.
    call qword ptr [rsp + 288]
    cmp dword ptr [rsp + 544], 0
    je 92f
    test eax, eax
    jz Lbit_http_teardown_invariant
    mov rcx, [rsp + 528]
    mov edx, -1                  # only for final local callback teardown, not network I/O
    call WaitForSingleObject
    test eax, eax                # WAIT_OBJECT_0
    jnz Lbit_http_teardown_invariant
92: mov rcx, [rsp + 528]
    test rcx, rcx
    jz Lbit_http_close_operation
    call CloseHandle
Lbit_http_close_operation:
    mov rcx, [rsp + 520]
    test rcx, rcx
    jz Lbit_http_close_connection
    call CloseHandle
Lbit_http_close_connection:
    mov rcx, [rsp + 208]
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
    add rsp, 584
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
    mov eax, [rsp + 512]
    cmp eax, 1
    lea rcx, [rip + Lrt_ehttp_large]
    cmove rdi, rcx
    cmp eax, 2
    lea rcx, [rip + Lrt_ehttp_timeout]
    cmove rdi, rcx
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
    push rbx
    and rsp, -16
    sub rsp, 32
    mov rdi, rcx
    call rdi
    # A thread may never have needed state.  TlsGetValue does not create it.
    mov ecx, dword ptr [rip + Lrt_tkey]
    call TlsGetValue
    test rax, rax
    jz 1f
    mov rbx, rax
    mov rdi, [rbx + 48]
    call _w_free
    mov rdi, rbx
    call _w_free
1:  xor eax, eax
    lea rsp, [rbp - 24]
    pop rbx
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

"""

WINPROC = r"""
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
"""

FOOT_HEAD = r"""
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
Lrt_wh_timeouts: .asciz "WinHttpSetTimeouts"
Lrt_wh_callback: .asciz "WinHttpSetStatusCallback"
Lrt_winhttp_teardown: .asciz "internal error: cannot tear down the Windows release HTTP request"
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
Lrt_full: .asciz "the array is full — it already holds as many elements as its limit"
Lrt_ovf: .asciz "perepolnenie num"
Lrt_e8: .asciz "v bytes net 8 bajt s etogo nomera"
Lrt_enet: .asciz "cannot connect"
Lrt_elisten: .asciz "cannot open the port"
Lrt_eaccept: .asciz "error accepting a connection"
Lrt_esend: .asciz "send error"
Lrt_erecv: .asciz "receive error"
Lrt_edns: .asciz "cannot resolve the host address"
"""

NEWSTR = {
    "Lrt_ehttp": "HTTP request error",
    "Lrt_ehttp_large": "release HTTP body exceeds the size limit",
    "Lrt_ehttp_timeout": "release HTTP transfer timed out",
    "Lrt_ehttp_bounds": "invalid release HTTP bounds",
    "Lrt_esignal": "cannot install the signal handler",
    "Lrt_ethread": "cannot create a thread",
    "Lrt_ewait_thread": "cannot wait for the thread",
    "Lrt_elisten_addr": "listen: invalid IPv4 address",
    "Lrt_peer_colon": ":", "Lrt_epeer": "cannot get the peer address",
    "Lrt_remove_home": "HOME", "Lrt_remove_profile": "USERPROFILE",
    "Lrt_ermhome": "remove_all: cannot remove the home folder: ",
    "Lrt_ermroot": "remove_all: cannot remove the root, an empty path, . or ..: ",
    "Lrt_ermtree": "cannot remove the folder with its contents: ",
    "Lrt_epermread": "cannot read permissions: ",
    "Lrt_epermwrite": "cannot change permissions: ",
    "Lrt_ecwd": "cannot get the current folder",
    "Lrt_ego": "cannot change folder: ",
    "Lrt_eenv": "cannot set the environment variable: ",
    "Lrt_wp_exe": ".exe", "Lrt_wp_code": ", error code ",
    "Lrt_wp_eread": "cannot read memory of process ",
    "Lrt_wp_ewrite": "cannot write to memory of process ",
    "Lrt_wp_ekill": "cannot stop process ", "Lrt_wp_espawn": "cannot start: ",
    "Lrt_rb": "rb", "Lrt_wb": "wb", "Lrt_r": "r", "Lrt_star": "\\*",
    "Lrt_userenv": "USERNAME", "Lrt_pspc": " ", "Lrt_pnl": "\n",
    "Lrt_eprocs": "os >> procs: cannot list processes",
    "Lrt_etmp": "cannot create temporary directory",
    "Lrt_tmpalphabet": "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_",
    "Lrt_eof": "input ended while the program was waiting for a value",
    "Lrt_numr": "a whole number from %lld to %lld is needed, try again: ", "Lrt_num": "a whole number is needed, try again: ",
    "Lrt_decr": "a number from %g to %g is needed, try again: ", "Lrt_dec": "a number is needed, try again: ",
    "Lrt_boolm": "true or false (yes/no) is needed, try again: ",
    "Lrt_da": "yes", "Lrt_net": "no", "Lrt_1": "1", "Lrt_0": "0",
    "Lrt_eopen": "cannot open file: ", "Lrt_eread": "cannot read file: ",
    "Lrt_ewrite": "cannot write to file: ", "Lrt_enotfile": "not a file: ",
    "Lrt_echunk": "offset and size must not be negative",
    "Lrt_erecv_timeout": "recv timed out",
    "Lrt_erecv_args": "recv: razmer 1..2147483647, ozhidanie 0..2147483647 ms",
    "Lrt_econn_timeout": "connection timed out",
    "Lrt_econn_args": "connect: timeout from 0 to 2147483647 ms",
    "Lrt_enotdir": "not a folder: ", "Lrt_erm": "cannot delete: ",
    "Lrt_emv": "cannot move: ", "Lrt_emk": "cannot create folder: ",
    "Lrt_edir": "cannot open folder: ", "Lrt_slash": "/",
    "Lrt_w": "wb", "Lrt_a": "ab", "Lrt_erun": "cannot run command: ",
    "Lrt_cls": "\x1b[2J\x1b[H", "Lrt_fmt_s": "%s", "Lrt_dashdash": " -- ", "Lrt_gp": "%.*g",
    "Lrt_fp": "%.*f",
    "Lrt_ecode_empty": "code: empty string",
    "Lrt_echar_range": "char: character code from 0 to 1114111",
    "Lrt_epad_width": "pad: width from 0 to 1000000",
    "Lrt_epad_count": "repeat: count from 0 to 100000000",
    "Lrt_ehex_width": "hex: width from 0 to 64",
    "Lrt_efixed_places": "fixed: digits from 0 to 17",
    "Lrt_cpucmd": "", "Lrt_memsize": "", "Lrt_vmps": "",
    "Lrt_curlget": "curl -sS -L -- ", "Lrt_curlout": "curl -sS -L -o ",
    "Lrt_curlpost": "curl -sS -L -d ", "Lrt_pingcmd": "ping -n 1 ",
    "Lrt_quiet": " >nul 2>&1",
    "Lrt_curl": "curl", "Lrt_sS": "-sS", "Lrt_L": "-L", "Lrt_ddp": "--",
    "Lrt_d": "-d", "Lrt_o": "-o", "Lrt_pingp": "ping", "Lrt_pingc": "-n",
    "Lrt_nul": "NUL",
    "Lrt_copy_suffix": ".bit-copy-XXXXXX",
    "Lrt_badnum": "invalid num: expected a decimal integer in range",
    "Lrt_random_bounds": "random: expected minimum <= maximum",
    "Lrt_random_entropy": "random: cannot read system entropy",
}
# Сообщения среды берём из rt/x86_64.s: те же русские тексты, что на macOS и Linux.
def unesc(v):
    out = bytearray(); i = 0
    while i < len(v):
        c = v[i]
        if c == "\\":
            n = v[i + 1]
            if n in "01234567":
                out.append(int(v[i + 1:i + 4], 8)); i += 4; continue
            out += {"n": b"\n", "t": b"\t", "\\": b"\\", '"': b'"'}[n]; i += 2; continue
        out += c.encode(); i += 1
    return out.decode()
MAC = {k: unesc(v) for k, v in re.findall(r'^(Lrt_\w+): \.asciz "((?:[^"\\]|\\.)*)"$', src, re.M)}
def russian(v):
    return any(ord(ch) > 127 for ch in v)
for k in list(NEWSTR):
    if k in MAC and russian(MAC[k]) and not russian(NEWSTR[k]):
        NEWSTR[k] = MAC[k]
def head_line(m):
    k = m.group(1)
    return "%s: .asciz %s" % (k, octal(MAC[k])) if k in MAC and russian(MAC[k]) else m.group(0)
FOOT_HEAD = re.sub(r'^(Lrt_\w+): \.asciz "[^"\n]*"$', head_line, FOOT_HEAD, flags=re.M)
FOOT = FOOT_HEAD + "".join("%s: .asciz %s\n" % (k, octal(v)) for k, v in NEWSTR.items()) + ".text\n"

out = CORE + GENW + "\n" + WINEXTRA + NET_WRAPPERS + "\n" + transformed + "\n" + files_asm + WINPROC + FOOT
channel_asm = open("rt/channel/windows.s").read()
out += "\n" + channel_asm
lock_asm = open("rt/lock/windows.s").read()
out += "\n" + lock_asm
decimal_asm = open("rt/decimal/windows.s").read()
out += "\n" + decimal_asm
# the window runtime (rt/window/windows.s) is shipped by the ui plugin, not by the core runtime
out += "\n// BEGIN GENERATED COMPILER CLI\n" + open("rt/compiler_cli/x86_64-windows.s").read() + "// END GENERATED COMPILER CLI\n"
open("rt/x86_64-windows.s", "w").write(out)

defined = set(re.findall(r"^(_[a-z_0-9]+):", CORE + GENW + WINEXTRA + NET_WRAPPERS + transformed + files_asm + WINPROC + channel_asm + lock_asm + decimal_asm, re.M))
left = sorted(set(re.findall(r"call ([a-z_][a-z_0-9]*)", transformed + files_asm)) - defined)
print("перенесено: массивы", len(NEED), "| сеть", len(NET), "| файлы/ввод/ОС", len(FILES))
print("неразрешённые вызовы (должны быть только libc/WinAPI):", left)
