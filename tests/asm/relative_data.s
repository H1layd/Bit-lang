.intel_syntax noprefix
.text
.globl main
main:
    lea r8, [rip + relative_table]
    lea r9, [rip + first_string]
    movsxd rax, dword ptr [r8]
    add rax, r8
    cmp rax, r9
    jne .Lbad
    lea r9, [rip + second_string]
    movsxd rax, dword ptr [r8 + 4]
    add rax, r8
    cmp rax, r9
    jne .Lbad
    xor eax, eax
    ret
.Lbad:
    mov eax, 1
    ret

.section .rodata,"a",@progbits
    .long 0x11223344
    .p2align 3
relative_table:
    # Both entries are relative to the table base, not their own addresses.
    .long first_string-relative_table, second_string-relative_table

.section .rodata.str1.1,"aMS",@progbits,1
    .asciz "padding"
first_string:
    .asciz "first"
second_string:
    .asciz "second"
