	.text
	.globl	_bit_upgrade_lock                # -- Begin function _bit_upgrade_lock
	.p2align	4
	.type	_bit_upgrade_lock,@function
_bit_upgrade_lock:                       # @_bit_upgrade_lock
# %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r14
	push	rbx
	mov	esi, 655426
	mov	edx, 384
	xor	eax, eax
	call	open@PLT
	test	eax, eax
	js	Lbit_upgrade_lock_1
# %bb.1:
	mov	ebx, eax
	.p2align	4
Lbit_upgrade_lock_0:                                # =>This Inner Loop Header: Depth=1
	mov	edi, ebx
	mov	esi, 2
	xor	edx, edx
	call	lockf@PLT
	test	eax, eax
	jns	Lbit_upgrade_lock_2
# %bb.3:                                #   in Loop: Header=BB0_2 Depth=1
	call	__errno_location@PLT
	mov	r14d, dword ptr [rax]
	cmp	r14d, 4
	je	Lbit_upgrade_lock_0
	jmp	Lbit_upgrade_lock_3
Lbit_upgrade_lock_1:
	call	__errno_location@PLT
	movsxd	rax, dword ptr [rax]
	jmp	Lbit_upgrade_lock_4
Lbit_upgrade_lock_2:
	je	Lbit_upgrade_lock_6
# %bb.6:
	call	__errno_location@PLT
	mov	r14d, dword ptr [rax]
Lbit_upgrade_lock_3:
	mov	edi, ebx
	call	close@PLT
	mov	eax, 1
	cmp	r14d, 11
	je	Lbit_upgrade_lock_5
# %bb.8:
	cmp	r14d, 13
	je	Lbit_upgrade_lock_5
# %bb.9:
	movsxd	rax, r14d
Lbit_upgrade_lock_4:
	neg	rax
Lbit_upgrade_lock_5:
	pop	rbx
	pop	r14
	pop	rbp
	ret
Lbit_upgrade_lock_6:
	xor	eax, eax
	jmp	Lbit_upgrade_lock_5
Lbit_upgrade_lock_7:
	.size	_bit_upgrade_lock, Lbit_upgrade_lock_7-_bit_upgrade_lock
                                        # -- End function
.text
