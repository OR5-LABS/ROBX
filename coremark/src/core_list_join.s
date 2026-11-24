	.file	"core_list_join.c"
	.option nopic
	.attribute arch, "rv32i2p1_m2p0"
	.attribute unaligned_access, 0
	.attribute stack_align, 16
	.text
	.align	2
	.globl	cmp_idx
	.type	cmp_idx, @function
cmp_idx:
	beq	a2,zero,.L4
	lh	a0,2(a0)
	lh	a5,2(a1)
	sub	a0,a0,a5
	ret
.L4:
	lh	a5,0(a0)
	slli	a4,a5,16
	srli	a4,a4,16
	srli	a4,a4,8
	andi	a5,a5,-256
	or	a5,a5,a4
	sh	a5,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	lh	a5,0(a1)
	lh	a0,2(a0)
	slli	a4,a5,16
	srli	a4,a4,16
	srli	a4,a4,8
	andi	a5,a5,-256
	or	a5,a5,a4
	sh	a5,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	lh	a5,2(a1)
	sub	a0,a0,a5
	ret
	.size	cmp_idx, .-cmp_idx
	.align	2
	.globl	calc_func
	.type	calc_func, @function
calc_func:
	addi	sp,sp,-32
	sw	s0,24(sp)
	lw	zero, 0(sp)
	nop
	nop
	lh	s0,0(a0)
	sw	ra,28(sp)
	lw	zero, 0(sp)
	nop
	nop
	srai	a5,s0,7
	andi	a5,a5,1
	beq	a5,zero,.L6
	lw	ra,28(sp)
	andi	a0,s0,127
	lw	s0,24(sp)
	addi	sp,sp,32
	jr	ra
.L6:
	srai	a4,s0,3
	andi	a4,a4,15
	slli	a3,a4,4
	lhu	a5,56(a1)
	sw	s1,20(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s3,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s1,a1
	sw	s2,16(sp)
	lw	zero, 0(sp)
	nop
	nop
	add	a1,a4,a3
	andi	a2,s0,7
	mv	s3,a0
	mv	a4,a1
	beq	a2,zero,.L8
	li	a3,1
	bne	a2,a3,.L19
	mv	a2,a5
	addi	a0,s1,40
	call	core_bench_matrix
	lhu	a5,60(s1)
	slli	s2,a0,16
	srai	s2,s2,16
	bne	a5,zero,.L18
	lhu	a5,56(s1)
	sh	a0,60(s1)
	lw	zero, 0(sp)
	nop
	nop
.L10:
	mv	a1,a5
	call	crcu16
	mv	a5,a0
	andi	s0,s0,-256
	andi	a0,s2,127
	or	s0,a0,s0
	sh	a5,56(s1)
	lw	zero, 0(sp)
	nop
	nop
	ori	s0,s0,128
	sh	s0,0(s3)
	lw	zero, 0(sp)
	nop
	nop
	lw	ra,28(sp)
	lw	s0,24(sp)
	lw	s1,20(sp)
	lw	s2,16(sp)
	lw	s3,12(sp)
	addi	sp,sp,32
	jr	ra
.L19:
	slli	a0,s0,16
	srli	a0,a0,16
	mv	s2,s0
	j	.L10
.L8:
	li	a3,33
	bgtu	a1,a3,.L11
	li	a4,34
.L11:
	lh	a3,2(s1)
	lh	a2,0(s1)
	lw	a1,20(s1)
	lw	a0,24(s1)
	call	core_bench_state
	lhu	a5,62(s1)
	slli	s2,a0,16
	srai	s2,s2,16
	bne	a5,zero,.L18
	lhu	a5,56(s1)
	sh	a0,62(s1)
	lw	zero, 0(sp)
	nop
	nop
	j	.L10
.L18:
	lhu	a5,56(s1)
	j	.L10
	.size	calc_func, .-calc_func
	.align	2
	.globl	cmp_complex
	.type	cmp_complex, @function
cmp_complex:
	addi	sp,sp,-16
	sw	s1,4(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s1,a1
	mv	a1,a2
	sw	ra,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s0,8(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s0,a2
	call	calc_func
	mv	a5,a0
	mv	a1,s0
	mv	a0,s1
	mv	s0,a5
	call	calc_func
	lw	ra,12(sp)
	sub	a0,s0,a0
	lw	s0,8(sp)
	lw	s1,4(sp)
	addi	sp,sp,16
	jr	ra
	.size	cmp_complex, .-cmp_complex
	.align	2
	.globl	copy_info
	.type	copy_info, @function
copy_info:
	lh	a4,0(a1)
	lh	a5,2(a1)
	sh	a4,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	sh	a5,2(a0)
	lw	zero, 0(sp)
	nop
	nop
	ret
	.size	copy_info, .-copy_info
	.align	2
	.globl	core_list_insert_new
	.type	core_list_insert_new, @function
core_list_insert_new:
	lw	a6,0(a2)
	addi	a7,a6,8
	bgeu	a7,a4,.L26
	lw	a4,0(a3)
	addi	t1,a4,4
	bleu	a5,t1,.L26
	sw	a7,0(a2)
	lw	zero, 0(sp)
	nop
	nop
	lw	a5,0(a0)
	lh	a7,0(a1)
	lh	a2,2(a1)
	sw	a5,0(a6)
	lw	zero, 0(sp)
	nop
	nop
	sw	a6,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,4(a6)
	lw	zero, 0(sp)
	nop
	nop
	lw	a5,0(a3)
	mv	a0,a6
	addi	a5,a5,4
	sw	a5,0(a3)
	lw	zero, 0(sp)
	nop
	nop
	lw	a5,4(a6)
	sh	a7,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	sh	a2,2(a5)
	lw	zero, 0(sp)
	nop
	nop
	ret
.L26:
	li	a6,0
	mv	a0,a6
	ret
	.size	core_list_insert_new, .-core_list_insert_new
	.align	2
	.globl	core_list_remove
	.type	core_list_remove, @function
core_list_remove:
	mv	a5,a0
	lw	a0,0(a0)
	lw	a3,4(a5)
	lw	a2,4(a0)
	lw	a4,0(a0)
	sw	a2,4(a5)
	lw	zero, 0(sp)
	nop
	nop
	sw	a3,4(a0)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	sw	zero,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	ret
	.size	core_list_remove, .-core_list_remove
	.align	2
	.globl	core_list_undo_remove
	.type	core_list_undo_remove, @function
core_list_undo_remove:
	lw	a2,4(a1)
	lw	a3,4(a0)
	lw	a4,0(a1)
	sw	a2,4(a0)
	lw	zero, 0(sp)
	nop
	nop
	sw	a3,4(a1)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	sw	a0,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	ret
	.size	core_list_undo_remove, .-core_list_undo_remove
	.align	2
	.globl	core_list_find
	.type	core_list_find, @function
core_list_find:
	lh	a4,2(a1)
	blt	a4,zero,.L42
	bne	a0,zero,.L33
	ret
.L34:
	lw	a0,0(a0)
	beq	a0,zero,.L37
.L33:
	lw	a5,4(a0)
	lh	a5,2(a5)
	bne	a5,a4,.L34
	ret
.L42:
	beq	a0,zero,.L37
	lh	a4,0(a1)
	j	.L32
.L35:
	lw	a0,0(a0)
	beq	a0,zero,.L29
.L32:
	lw	a5,4(a0)
	lbu	a5,0(a5)
	bne	a5,a4,.L35
	ret
.L37:
	li	a0,0
.L29:
	ret
	.size	core_list_find, .-core_list_find
	.align	2
	.globl	core_list_reverse
	.type	core_list_reverse, @function
core_list_reverse:
	beq	a0,zero,.L44
	li	a4,0
	j	.L45
.L46:
	mv	a0,a5
.L45:
	lw	a5,0(a0)
	sw	a4,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	mv	a4,a0
	bne	a5,zero,.L46
.L44:
	ret
	.size	core_list_reverse, .-core_list_reverse
	.align	2
	.globl	core_list_mergesort
	.type	core_list_mergesort, @function
core_list_mergesort:
	addi	sp,sp,-48
	sw	s3,28(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s5,20(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s7,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s8,8(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s10,0(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	ra,44(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s0,40(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,36(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s2,32(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s4,24(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s6,16(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s9,4(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s3,a0
	mv	s8,a1
	mv	s7,a2
	li	s5,1
	li	s10,1
	beq	s3,zero,.L51
.L81:
	li	s9,0
	li	s1,0
	li	s6,0
.L65:
	addi	s9,s9,1
	mv	a5,s3
	li	s0,0
.L52:
	ble	s5,s0,.L55
	lw	a5,0(a5)
	addi	s0,s0,1
	bne	a5,zero,.L52
.L55:
	mv	s2,s3
	mv	s4,s5
	mv	s3,a5
	ble	s0,zero,.L77
.L61:
	bne	s4,zero,.L78
.L76:
	mv	a5,s2
	lw	s2,0(s2)
	addi	s0,s0,-1
.L57:
	beq	s1,zero,.L68
.L79:
	sw	a5,0(s1)
	lw	zero, 0(sp)
	nop
	nop
	mv	s1,a5
.L80:
	bgt	s0,zero,.L61
.L77:
	ble	s4,zero,.L62
	beq	s3,zero,.L64
	bne	s0,zero,.L56
	mv	a5,s3
	addi	s4,s4,-1
	lw	s3,0(s3)
	bne	s1,zero,.L79
.L68:
	mv	s6,a5
	mv	s1,a5
	j	.L80
.L78:
	beq	s3,zero,.L76
.L56:
	lw	a1,4(s3)
	lw	a0,4(s2)
	mv	a2,s7
	jalr	s8
	ble	a0,zero,.L76
	mv	a5,s3
	addi	s4,s4,-1
	lw	s3,0(s3)
	j	.L57
.L62:
	bne	s3,zero,.L65
.L64:
	sw	zero,0(s1)
	lw	zero, 0(sp)
	nop
	nop
	beq	s9,s10,.L74
	mv	s3,s6
	slli	s5,s5,1
	bne	s3,zero,.L81
.L51:
	sw	zero,0(zero)
	lw	zero, 0(sp)
	nop
	nop
	ebreak
.L74:
	lw	ra,44(sp)
	lw	s0,40(sp)
	lw	s1,36(sp)
	lw	s2,32(sp)
	lw	s3,28(sp)
	lw	s4,24(sp)
	lw	s5,20(sp)
	lw	s7,12(sp)
	lw	s8,8(sp)
	lw	s9,4(sp)
	lw	s10,0(sp)
	mv	a0,s6
	lw	s6,16(sp)
	addi	sp,sp,48
	jr	ra
	.size	core_list_mergesort, .-core_list_mergesort
	.align	2
	.globl	core_bench_list
	.type	core_bench_list, @function
core_bench_list:
	mv	a2,a0
	lh	a0,4(a0)
	addi	sp,sp,-32
	sw	s0,24(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,20(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	ra,28(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s2,16(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s3,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s4,8(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s5,4(sp)
	lw	zero, 0(sp)
	nop
	nop
	lw	s0,36(a2)
	mv	s1,a1
	ble	a0,zero,.L110
	li	a7,0
	li	t3,0
	li	t1,0
	li	a6,0
.L97:
	andi	s4,a7,0xff
	blt	s1,zero,.L143
	beq	s0,zero,.L86
	mv	a5,s0
	j	.L87
.L89:
	lw	a5,0(a5)
	beq	a5,zero,.L88
.L87:
	lw	a4,4(a5)
	lh	a4,2(a4)
	bne	a4,s1,.L89
.L88:
	li	a3,0
	j	.L91
.L113:
	mv	s0,a4
.L91:
	lw	a4,0(s0)
	sw	a3,0(s0)
	lw	zero, 0(sp)
	nop
	nop
	mv	a3,s0
	bne	a4,zero,.L113
	beq	a5,zero,.L144
	lw	a4,4(a5)
	lh	a4,0(a4)
	andi	a3,a4,1
	beq	a3,zero,.L94
	srai	a4,a4,9
	andi	a4,a4,1
	add	a4,a6,a4
	slli	a6,a4,16
	srli	a6,a6,16
.L94:
	lw	a4,0(a5)
	beq	a4,zero,.L95
	lw	a3,0(a4)
	sw	a3,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	lw	a5,0(s0)
	sw	a5,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,0(s0)
	lw	zero, 0(sp)
	nop
	nop
.L95:
	addi	t1,t1,1
	slli	t1,t1,16
	srli	t1,t1,16
.L93:
	blt	s1,zero,.L96
	addi	s1,s1,1
	slli	s1,s1,16
	srai	s1,s1,16
.L96:
	addi	a5,a7,1
	slli	a7,a5,16
	srai	a7,a7,16
	bne	a0,a7,.L97
	slli	a5,t1,2
	sub	a5,a5,t3
	add	a6,a6,a5
	slli	s2,a6,16
	srli	s2,s2,16
.L83:
	ble	a1,zero,.L98
	lui	a1,%hi(cmp_complex)
	mv	a0,s0
	addi	a1,a1,%lo(cmp_complex)
	call	core_list_mergesort
	mv	s0,a0
.L98:
	lw	a5,0(s0)
	mv	s3,s0
	lw	s5,0(a5)
	lw	a4,4(a5)
	lw	a2,4(s5)
	lw	a3,0(s5)
	sw	a2,4(a5)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,4(s5)
	lw	zero, 0(sp)
	nop
	nop
	sw	a3,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	sw	zero,0(s5)
	lw	zero, 0(sp)
	nop
	nop
	bge	s1,zero,.L99
	j	.L100
.L102:
	lw	s3,0(s3)
	beq	s3,zero,.L101
.L99:
	lw	a5,4(s3)
	lh	a5,2(a5)
	bne	a5,s1,.L102
.L105:
	lw	a5,4(s0)
	mv	a1,s2
	lh	a0,0(a5)
	call	crc16
	lw	s3,0(s3)
	mv	s2,a0
	bne	s3,zero,.L105
.L145:
	lw	s3,0(s0)
	lw	a4,4(s5)
.L109:
	lw	a3,4(s3)
	lw	a5,0(s3)
	lui	a1,%hi(cmp_idx)
	sw	a3,4(s5)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,4(s3)
	lw	zero, 0(sp)
	nop
	nop
	sw	a5,0(s5)
	lw	zero, 0(sp)
	nop
	nop
	mv	a0,s0
	sw	s5,0(s3)
	lw	zero, 0(sp)
	nop
	nop
	li	a2,0
	addi	a1,a1,%lo(cmp_idx)
	call	core_list_mergesort
	lw	s0,0(a0)
	mv	s1,a0
	beq	s0,zero,.L115
.L107:
	lw	a5,4(s1)
	mv	a1,s2
	lh	a0,0(a5)
	call	crc16
	lw	s0,0(s0)
	mv	s2,a0
	bne	s0,zero,.L107
.L115:
	lw	ra,28(sp)
	lw	s0,24(sp)
	lw	s1,20(sp)
	lw	s3,12(sp)
	lw	s4,8(sp)
	lw	s5,4(sp)
	mv	a0,s2
	lw	s2,16(sp)
	addi	sp,sp,32
	jr	ra
.L104:
	lw	s3,0(s3)
	beq	s3,zero,.L101
.L100:
	lw	a5,4(s3)
	lbu	a5,0(a5)
	bne	s4,a5,.L104
	j	.L105
.L143:
	beq	s0,zero,.L86
	mv	a5,s0
	j	.L85
.L90:
	lw	a5,0(a5)
	beq	a5,zero,.L88
.L85:
	lw	a4,4(a5)
	lbu	a4,0(a4)
	bne	s4,a4,.L90
	j	.L88
.L144:
	lw	a5,0(s0)
	addi	t3,t3,1
	slli	t3,t3,16
	lw	a5,4(a5)
	srli	t3,t3,16
	lb	a5,1(a5)
	andi	a5,a5,1
	add	a5,a6,a5
	slli	a6,a5,16
	srli	a6,a6,16
	j	.L93
.L101:
	lw	s3,0(s0)
	beq	s3,zero,.L109
	lw	a5,4(s0)
	mv	a1,s2
	lh	a0,0(a5)
	call	crc16
	lw	s3,0(s3)
	mv	s2,a0
	bne	s3,zero,.L105
	j	.L145
.L110:
	li	s2,0
	li	s4,0
	j	.L83
.L86:
	lw	a5,0(zero)
	ebreak
	.size	core_bench_list, .-core_bench_list
	.align	2
	.globl	core_list_init
	.type	core_list_init, @function
core_list_init:
	li	a5,20
	divu	t3,a0,a5
	li	a5,-32768
	sw	zero,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	addi	a5,a5,128
	addi	a3,a1,16
	mv	a0,a1
	addi	t1,a1,8
	addi	t3,t3,-2
	slli	t4,t3,3
	add	t4,a1,t4
	sw	t4,4(a1)
	lw	zero, 0(sp)
	nop
	nop
	slli	t6,t3,2
	sh	a5,0(t4)
	lw	zero, 0(sp)
	nop
	nop
	sh	zero,2(t4)
	lw	zero, 0(sp)
	nop
	nop
	add	t6,t4,t6
	addi	a5,t4,4
	bleu	t4,a3,.L157
	addi	a7,t4,8
	bleu	t6,a7,.L157
	sw	a5,12(a1)
	lw	zero, 0(sp)
	nop
	nop
	li	a5,-32768
	sw	zero,8(a1)
	lw	zero, 0(sp)
	nop
	nop
	sw	t1,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	li	a4,-1
	not	a5,a5
	sh	a4,4(t4)
	lw	zero, 0(sp)
	nop
	nop
	sh	a5,6(t4)
	lw	zero, 0(sp)
	nop
	nop
.L147:
	beq	t3,zero,.L148
	slli	t0,a2,16
	li	t2,-32768
	srli	t0,t0,16
	li	a6,0
	xori	t2,t2,-1
.L150:
	slli	a4,a6,16
	srli	a4,a4,16
	xor	a5,t0,a4
	slli	a5,a5,3
	andi	a4,a4,7
	andi	a5,a5,120
	or	a5,a5,a4
	slli	t5,a5,8
	addi	a4,a3,8
	addi	a6,a6,1
	addi	a1,a7,4
	add	a5,a5,t5
	bleu	t4,a4,.L149
	bleu	t6,a1,.L149
	sw	t1,0(a3)
	lw	zero, 0(sp)
	nop
	nop
	sw	a3,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	sw	a7,4(a3)
	lw	zero, 0(sp)
	nop
	nop
	sh	a5,0(a7)
	lw	zero, 0(sp)
	nop
	nop
	sh	t2,2(a7)
	lw	zero, 0(sp)
	nop
	nop
	mv	t1,a3
	mv	a7,a1
	mv	a3,a4
.L149:
	bne	t3,a6,.L150
.L148:
	lw	a6,0(t1)
	beq	a6,zero,.L155
	li	a5,5
	li	t4,16384
	divu	t3,t3,a5
	li	a4,512
	li	a3,1
	addi	t4,t4,-1
	j	.L154
.L163:
	slli	a5,a3,16
	lw	a7,0(a6)
	srai	a5,a5,16
	addi	a4,a4,256
	slli	a4,a4,16
	sh	a5,2(a1)
	lw	zero, 0(sp)
	nop
	nop
	mv	t1,a6
	addi	a3,a3,1
	srli	a4,a4,16
	beq	a7,zero,.L155
.L158:
	mv	a6,a7
.L154:
	xor	a1,a2,a3
	andi	a5,a4,1792
	or	a5,a5,a1
	and	a5,a5,t4
	lw	a1,4(t1)
	bgtu	t3,a3,.L163
	lw	a7,0(a6)
	slli	a5,a5,16
	srai	a5,a5,16
	addi	a4,a4,256
	slli	a4,a4,16
	sh	a5,2(a1)
	lw	zero, 0(sp)
	nop
	nop
	mv	t1,a6
	addi	a3,a3,1
	srli	a4,a4,16
	bne	a7,zero,.L158
.L155:
	lui	a1,%hi(cmp_idx)
	li	a2,0
	addi	a1,a1,%lo(cmp_idx)
	tail	core_list_mergesort
.L157:
	mv	a3,t1
	mv	a7,a5
	li	t1,0
	j	.L147
	.size	core_list_init, .-core_list_init
	.ident	"GCC: (13.2.0-11ubuntu1+12) 13.2.0"
