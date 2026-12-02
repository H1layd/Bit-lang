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
