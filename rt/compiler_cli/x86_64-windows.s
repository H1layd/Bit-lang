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
