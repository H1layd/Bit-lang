	.text
	.globl	_bit_upgrade_lock                # -- Begin function _bit_upgrade_lock
	.p2align	4
_bit_upgrade_lock:                       # @_bit_upgrade_lock
# %bb.0:
	push	rbp
	push	rbx
	sub	rsp, 104
	lea	rbp, [rsp + 96]
	mov	dword ptr [rsp + 40], 0
	mov	qword ptr [rsp + 32], 0
	mov	ecx, 65001
	mov	edx, 8
	mov	r8, rdi
	mov	r9d, -1
	call	qword ptr [rip + __imp_MultiByteToWideChar]
	test	eax, eax
	je	Lbit_upgrade_lock_0
# %bb.2:
	mov	ebx, eax
	movsxd	rcx, eax
	add	rcx, rcx
	call	malloc
	test	rax, rax
	je	Lbit_upgrade_lock_2
# %bb.4:
	mov	rsi, rax
	mov	dword ptr [rsp + 40], ebx
	mov	qword ptr [rsp + 32], rax
	mov	ecx, 65001
	mov	edx, 8
	mov	r8, rdi
	mov	r9d, -1
	call	qword ptr [rip + __imp_MultiByteToWideChar]
	test	eax, eax
	je	Lbit_upgrade_lock_1
# %bb.6:
	mov	qword ptr [rsp + 48], 0
	mov	dword ptr [rsp + 40], 128
	mov	dword ptr [rsp + 32], 4
	mov	rcx, rsi
	mov	edx, -1073741824
	mov	r8d, 3
	xor	r9d, r9d
	call	qword ptr [rip + __imp_CreateFileW]
	cmp	rax, -1
	je	Lbit_upgrade_lock_1
# %bb.7:
	mov	rdi, rax
	mov	rcx, rsi
	call	free
	xorps	xmm0, xmm0
	movaps	xmmword ptr [rbp - 16], xmm0
	movaps	xmmword ptr [rbp - 32], xmm0
	lea	rax, [rbp - 32]
	mov	qword ptr [rsp + 40], rax
	mov	dword ptr [rsp + 32], 0
	mov	rcx, rdi
	mov	edx, 3
	xor	r8d, r8d
	mov	r9d, 1
	call	qword ptr [rip + __imp_LockFileEx]
	test	eax, eax
	je	Lbit_upgrade_lock_4
# %bb.8:
	xor	eax, eax
	jmp	Lbit_upgrade_lock_3
Lbit_upgrade_lock_0:
	call	qword ptr [rip + __imp_GetLastError]
	mov	eax, eax
	neg	rax
	jmp	Lbit_upgrade_lock_3
Lbit_upgrade_lock_1:
	call	qword ptr [rip + __imp_GetLastError]
	mov	edi, eax
	mov	rcx, rsi
	call	free
	mov	eax, edi
	neg	rax
	jmp	Lbit_upgrade_lock_3
Lbit_upgrade_lock_2:
	mov	rax, -14
Lbit_upgrade_lock_3:
	add	rsp, 104
	pop	rbx
	pop	rbp
	ret
Lbit_upgrade_lock_4:
	call	qword ptr [rip + __imp_GetLastError]
	mov	esi, eax
	mov	rcx, rdi
	call	qword ptr [rip + __imp_CloseHandle]
	mov	ecx, esi
	neg	rcx
	cmp	esi, 33
	mov	eax, 1
	cmovne	rax, rcx
	jmp	Lbit_upgrade_lock_3
                                        # -- End function
.text
