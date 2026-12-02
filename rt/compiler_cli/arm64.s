	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_cli_tty                    ; -- Begin function bit_cli_tty
	.p2align	2
_bit_cli_tty:                           ; @bit_cli_tty
; %bb.0:
	stp	x29, x30, [sp, #-16]!           ; 16-byte Folded Spill
	mov	x29, sp
	mov	w0, #1                          ; =0x1
	bl	_isatty
	cmp	w0, #0
	cset	w0, ne
	ldp	x29, x30, [sp], #16             ; 16-byte Folded Reload
	ret
                                        ; -- End function
	.globl	_bit_cli_notice                 ; -- Begin function bit_cli_notice
	.p2align	2
_bit_cli_notice:                        ; @bit_cli_notice
; %bb.0:
	mov	x1, x0
	mov	w8, #0                          ; =0x0
Lbit_cli_0:                                 ; =>This Inner Loop Header: Depth=1
	mov	w2, w8
	ldrb	w9, [x1, x2]
	add	w8, w8, #1
	cbnz	w9, Lbit_cli_0
; %bb.2:
	mov	w0, #2                          ; =0x2
	b	_write
                                        ; -- End function
	.globl	_bit_cli_self                   ; -- Begin function bit_cli_self
	.p2align	2
_bit_cli_self:                          ; @bit_cli_self
; %bb.0:
	sub	sp, sp, #48
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	mov	w19, #65536                     ; =0x10000
	mov	w0, #65536                      ; =0x10000
	bl	_malloc
	cbz	x0, Lbit_cli_1
; %bb.1:
	strb	wzr, [x0]
	str	w19, [sp, #12]
	add	x1, sp, #12
	mov	x19, x0
	bl	__NSGetExecutablePath
	mov	x8, x0
	mov	x0, x19
	cbz	w8, Lbit_cli_1
; %bb.2:
	strb	wzr, [x0]
Lbit_cli_1:
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	add	sp, sp, #48
	ret
                                        ; -- End function
	.globl	_bit_cli_background             ; -- Begin function bit_cli_background
	.p2align	2
_bit_cli_background:                    ; @bit_cli_background
; %bb.0:
	sub	sp, sp, #96
	stp	x22, x21, [sp, #48]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #64]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #80]             ; 16-byte Folded Spill
	add	x29, sp, #80
	mov	x19, x1
	mov	x20, x0
	mov	w8, #384                        ; =0x180
	str	x8, [sp]
	mov	x0, x1
	mov	w1, #2561                       ; =0xa01
	bl	_open
	tbnz	w0, #31, Lbit_cli_3
; %bb.1:
	bl	_close
	bl	_fork
	tbnz	w0, #31, Lbit_cli_2
; %bb.2:
	cbz	w0, Lbit_cli_5
; %bb.3:
	str	wzr, [sp, #16]
	add	x1, sp, #16
	mov	w2, #0                          ; =0x0
	bl	_waitpid
	mov	x0, #0                          ; =0x0
	b	Lbit_cli_4
Lbit_cli_2:
	mov	x0, x19
	bl	_unlink
Lbit_cli_3:
	mov	x0, #-1                         ; =0xffffffffffffffff
Lbit_cli_4:
	ldp	x29, x30, [sp, #80]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #64]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #48]             ; 16-byte Folded Reload
	add	sp, sp, #96
	ret
Lbit_cli_5:
	bl	_setsid
	tbz	w0, #31, Lbit_cli_7
Lbit_cli_6:
	mov	w0, #1                          ; =0x1
	bl	__exit
Lbit_cli_7:
	bl	_fork
	tbz	w0, #31, Lbit_cli_8
; %bb.10:
	mov	x0, x19
	bl	_unlink
	mov	w0, #1                          ; =0x1
	bl	__exit
Lbit_cli_8:
	cbnz	w0, Lbit_cli_14
; %bb.12:
Lbit_cli_9:
	adrp	x0, Lbit_cli_15@PAGE
Lbit_cli_10:
	add	x0, x0, Lbit_cli_15@PAGEOFF
	mov	w1, #2                          ; =0x2
	bl	_open
	tbnz	w0, #31, Lbit_cli_6
; %bb.13:
	mov	x21, x0
	mov	w1, #0                          ; =0x0
	bl	_dup2
	mov	x0, x21
	mov	w1, #1                          ; =0x1
	bl	_dup2
	mov	x0, x21
	mov	w1, #2                          ; =0x2
	bl	_dup2
	cmp	w21, #3
	b.lt	Lbit_cli_11
; %bb.14:
	mov	x0, x21
	bl	_close
Lbit_cli_11:
Lbit_cli_12:
	adrp	x8, Lbit_cli_16@PAGE
Lbit_cli_13:
	add	x8, x8, Lbit_cli_16@PAGEOFF
	stp	x20, x8, [sp, #16]
	stp	x19, xzr, [sp, #32]
	add	x1, sp, #16
	mov	x0, x20
	bl	_execv
	mov	x0, x19
	bl	_unlink
	mov	w0, #127                        ; =0x7f
	bl	__exit
Lbit_cli_14:
	mov	w0, #0                          ; =0x0
	bl	__exit
	.loh AdrpAdd	Lbit_cli_9, Lbit_cli_10
	.loh AdrpAdd	Lbit_cli_12, Lbit_cli_13
                                        ; -- End function
	.section	__TEXT,__cstring,cstring_literals
Lbit_cli_15:                                 ; @.str
	.asciz	"/dev/null"

Lbit_cli_16:                               ; @.str.1
	.asciz	"--internal-update-check"

.text
