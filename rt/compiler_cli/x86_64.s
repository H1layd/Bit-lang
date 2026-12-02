	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_cli_tty                    ## -- Begin function bit_cli_tty
	.p2align	4
_bit_cli_tty:                           ## @bit_cli_tty
## %bb.0:
	push	rbp
	mov	rbp, rsp
	mov	edi, 1
	call	_isatty
	xor	ecx, ecx
	test	eax, eax
	setne	cl
	mov	rax, rcx
	pop	rbp
	ret
                                        ## -- End function
	.globl	_bit_cli_notice                 ## -- Begin function bit_cli_notice
	.p2align	4
_bit_cli_notice:                        ## @bit_cli_notice
## %bb.0:
	push	rbp
	mov	rbp, rsp
	mov	rsi, rdi
	xor	eax, eax
	.p2align	4
Lbit_cli_0:                                 ## =>This Inner Loop Header: Depth=1
	mov	edx, eax
	inc	eax
	cmp	byte ptr [rsi + rdx], 0
	jne	Lbit_cli_0
## %bb.2:
	mov	edi, 2
	pop	rbp
	jmp	_write                          ## TAILCALL
                                        ## -- End function
	.globl	_bit_cli_self                   ## -- Begin function bit_cli_self
	.p2align	4
_bit_cli_self:                          ## @bit_cli_self
## %bb.0:
	push	rbp
	mov	rbp, rsp
	push	rbx
	push	rax
	mov	edi, 65536
	call	_malloc
	test	rax, rax
	je	Lbit_cli_1
## %bb.2:
	mov	byte ptr [rax], 0
	mov	dword ptr [rbp - 12], 65536
	lea	rsi, [rbp - 12]
	mov	rdi, rax
	mov	rbx, rax
	call	__NSGetExecutablePath
	mov	ecx, eax
	mov	rax, rbx
	test	ecx, ecx
	je	Lbit_cli_2
## %bb.3:
	mov	byte ptr [rax], 0
	jmp	Lbit_cli_2
Lbit_cli_1:
	xor	eax, eax
Lbit_cli_2:
	add	rsp, 8
	pop	rbx
	pop	rbp
	ret
                                        ## -- End function
	.globl	_bit_cli_background             ## -- Begin function bit_cli_background
	.p2align	4
_bit_cli_background:                    ## @bit_cli_background
## %bb.0:
	push	rbp
	mov	rbp, rsp
	push	r15
	push	r14
	push	rbx
	sub	rsp, 40
	mov	rbx, rsi
	mov	r14, rdi
	mov	rdi, rsi
	mov	esi, 2561
	mov	edx, 384
	xor	eax, eax
	call	_open
	mov	r15, -1
	test	eax, eax
	js	Lbit_cli_4
## %bb.1:
	mov	edi, eax
	call	_close
	call	_fork
	test	eax, eax
	js	Lbit_cli_3
## %bb.3:
	je	Lbit_cli_5
## %bb.11:
	mov	dword ptr [rbp - 64], 0
	lea	rsi, [rbp - 64]
	xor	r15d, r15d
	mov	edi, eax
	xor	edx, edx
	call	_waitpid
	jmp	Lbit_cli_4
Lbit_cli_3:
	mov	rdi, rbx
	call	_unlink
Lbit_cli_4:
	mov	rax, r15
	add	rsp, 40
	pop	rbx
	pop	r14
	pop	r15
	pop	rbp
	ret
Lbit_cli_5:
	call	_setsid
	test	eax, eax
	jns	Lbit_cli_7
Lbit_cli_6:
	mov	edi, 1
	call	__exit
Lbit_cli_7:
	call	_fork
	test	eax, eax
	jns	Lbit_cli_8
## %bb.14:
	mov	rdi, rbx
	call	_unlink
	mov	edi, 1
	call	__exit
Lbit_cli_8:
	jne	Lbit_cli_10
## %bb.7:
	lea	rdi, [rip + Lbit_cli_11]
	mov	esi, 2
	xor	eax, eax
	call	_open
	test	eax, eax
	js	Lbit_cli_6
## %bb.8:
	mov	r15d, eax
	mov	edi, eax
	xor	esi, esi
	call	_dup2
	mov	edi, r15d
	mov	esi, 1
	call	_dup2
	mov	edi, r15d
	mov	esi, 2
	call	_dup2
	cmp	r15d, 3
	jl	Lbit_cli_9
## %bb.9:
	mov	edi, r15d
	call	_close
Lbit_cli_9:
	mov	qword ptr [rbp - 64], r14
	lea	rax, [rip + Lbit_cli_12]
	mov	qword ptr [rbp - 56], rax
	mov	qword ptr [rbp - 48], rbx
	mov	qword ptr [rbp - 40], 0
	lea	rsi, [rbp - 64]
	mov	rdi, r14
	call	_execv
	mov	rdi, rbx
	call	_unlink
	mov	edi, 127
	call	__exit
Lbit_cli_10:
	xor	edi, edi
	call	__exit
                                        ## -- End function
	.section	__TEXT,__cstring,cstring_literals
Lbit_cli_11:                                 ## @.str
	.asciz	"/dev/null"

Lbit_cli_12:                               ## @.str.1
	.asciz	"--internal-update-check"

.text
