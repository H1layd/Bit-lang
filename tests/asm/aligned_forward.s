# Two forward guards and loop alignment must relax together, as GNU as does.
.intel_syntax noprefix
.text
	.globl	aligned_forward                    # -- Begin function aligned_forward
	.p2align	4
	.type	aligned_forward,@function
aligned_forward:                           # @aligned_forward
# %bb.0:
	push	r15
	push	r14
	push	rbx
	mov	r14, rsi
	mov	r15, qword ptr [rdi + 8]
	test	r15, r15
	js	Laligned_BB4_7
# %bb.1:
	add	r15, r15
	js	Laligned_BB4_8
# %bb.2:
	mov	rbx, rdi
	mov	rdi, r15
	or	rdi, 1
	call	malloc@PLT
	test	rax, rax
	je	Laligned_BB4_9
# %bb.3:
	mov	byte ptr [rax + r15], 0
	cmp	qword ptr [rbx + 8], 0
	je	Laligned_BB4_6
# %bb.4:
	xor	ecx, ecx
	lea	rdx, [rip + aligned_forward.digits]
	.p2align	4
Laligned_BB4_5:                                # =>This Inner Loop Header: Depth=1
	mov	rsi, qword ptr [rbx]
	movzx	esi, byte ptr [rsi + rcx]
	mov	edi, esi
	shr	edi, 4
	movzx	edi, byte ptr [rdi + rdx]
	mov	byte ptr [rax + 2*rcx], dil
	and	esi, 15
	movzx	esi, byte ptr [rsi + rdx]
	mov	byte ptr [rax + 2*rcx + 1], sil
	inc	rcx
	cmp	rcx, qword ptr [rbx + 8]
	jb	Laligned_BB4_5
Laligned_BB4_6:
	pop	rbx
	pop	r14
	pop	r15
	ret
Laligned_BB4_7:
	mov	edi, 1
	call	_bit_set_errcode@PLT
	lea	rdi, [rip + Laligned_str.3]
	mov	rsi, r14
	call	_bit_die@PLT
Laligned_BB4_8:
	mov	edi, 1
	call	_bit_set_errcode@PLT
	lea	rdi, [rip + Laligned_str.33]
	mov	rsi, r14
	call	_bit_die@PLT
Laligned_BB4_9:
	mov	edi, 3
	call	_bit_set_errcode@PLT
	lea	rdi, [rip + Laligned_str.34]
	mov	rsi, r14
	call	_bit_die@PLT
Laligned_func_end4:
	.size	aligned_forward, Laligned_func_end4-aligned_forward
                                        # -- End function
