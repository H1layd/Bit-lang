.intel_syntax noprefix
.text
.globl exported
exported:
    call local
    call external@PLT
    jmp 1f
    .byte 0xcc
    .p2align 4
1:
    cmp dword ptr [rip + counter], 1
    jne exported
    lea rax, [rip + message]
    mov rax, [rip + stdout@GOTPCREL]
    mov eax, [rip + counter + 4]
    jmp 2f
local:
    ret
2:  jmp 1b
.data
counter: .long 0xffffffff, -1
pointers: .quad local, exported, message + 3
message: .asciz "я#\n\"\\", "two"
.ascii "\001\177\377"
.local shared
.comm shared,4,8
.bss
.zero 16
.section .note.GNU-stack,"",@progbits
