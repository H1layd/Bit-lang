	.section	__TEXT,__text,regular,pure_instructions
	.globl	_bit_upgrade_lock               ; -- Begin function _bit_upgrade_lock
	.p2align	2
_bit_upgrade_lock:                      ; @_bit_upgrade_lock
; %bb.0:
	sub	sp, sp, #64
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	mov	w8, #384                        ; =0x180
	str	x8, [sp]
	mov	w1, #770                        ; =0x302
	movk	w1, #256, lsl #16
	bl	_open
	tbnz	w0, #31, Lbit_upgrade_lock_1
; %bb.1:
	mov	x19, x0
Lbit_upgrade_lock_0:                                 ; =>This Inner Loop Header: Depth=1
	mov	x0, x19
	mov	w1, #2                          ; =0x2
	mov	x2, #0                          ; =0x0
	bl	_lockf
	tbz	w0, #31, Lbit_upgrade_lock_2
; %bb.3:                                ;   in Loop: Header=BB0_2 Depth=1
	bl	___error
	ldr	w8, [x0]
	cmp	w8, #4
	b.eq	Lbit_upgrade_lock_0
	b	Lbit_upgrade_lock_3
Lbit_upgrade_lock_1:
	bl	___error
	ldrsw	x8, [x0]
	neg	x0, x8
	b	Lbit_upgrade_lock_4
Lbit_upgrade_lock_2:
	cbz	w0, Lbit_upgrade_lock_5
Lbit_upgrade_lock_3:
	bl	___error
	ldr	w20, [x0]
	sxtw	x21, w20
	mov	x0, x19
	bl	_close
	mov	w8, #1                          ; =0x1
	cmp	w20, #35
	csneg	x9, x8, x21, eq
	cmp	w20, #13
	csel	x0, x8, x9, eq
Lbit_upgrade_lock_4:
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	add	sp, sp, #64
	ret
Lbit_upgrade_lock_5:
	mov	x0, #0                          ; =0x0
	b	Lbit_upgrade_lock_4
                                        ; -- End function
.text
