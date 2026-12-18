	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_upgrade_lock               ## -- Begin function _bit_upgrade_lock
	.p2align	4
_bit_upgrade_lock:                      ## @_bit_upgrade_lock
## %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r14
	push	rbx
	mov	esi, 16777986
	mov	edx, 384
	xor	eax, eax
	call	_open
	test	eax, eax
	js	Lbit_upgrade_lock_1
## %bb.1:
	mov	ebx, eax
	.p2align	4
Lbit_upgrade_lock_0:                                 ## =>This Inner Loop Header: Depth=1
	mov	edi, ebx
	mov	esi, 2
	xor	edx, edx
	call	_lockf
	test	eax, eax
	jns	Lbit_upgrade_lock_2
## %bb.3:                               ##   in Loop: Header=BB0_2 Depth=1
	call	___error
	cmp	dword ptr [rax], 4
	je	Lbit_upgrade_lock_0
	jmp	Lbit_upgrade_lock_3
Lbit_upgrade_lock_1:
	call	___error
	movsxd	rax, dword ptr [rax]
	neg	rax
	jmp	Lbit_upgrade_lock_5
Lbit_upgrade_lock_2:
	je	Lbit_upgrade_lock_4
Lbit_upgrade_lock_3:
	call	___error
	movsxd	r14, dword ptr [rax]
	mov	edi, ebx
	call	_close
	mov	eax, 1
	cmp	r14, 13
	je	Lbit_upgrade_lock_5
## %bb.5:
	cmp	r14d, 35
	je	Lbit_upgrade_lock_5
## %bb.6:
	neg	r14
	mov	rax, r14
	jmp	Lbit_upgrade_lock_5
Lbit_upgrade_lock_4:
	xor	eax, eax
Lbit_upgrade_lock_5:
	pop	rbx
	pop	r14
	pop	rbp
	ret
                                        ## -- End function
.text
