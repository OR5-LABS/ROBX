	.file	"core_matrix.c"
	.option nopic
	.attribute arch, "rv32i2p1_m2p0"
	.attribute unaligned_access, 0
	.attribute stack_align, 16
	.text
	.align	2
	.globl	core_init_matrix
	.type	core_init_matrix, @function
core_init_matrix:
	addi	sp,sp,-32
	sw	s0,24(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s3,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s0,a2
	sw	ra,28(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,20(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s2,16(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s4,8(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	a2,a0
	mv	s3,a3
	mv	a0,a1
	bne	s0,zero,.L2
	li	s0,1
.L2:
	li	a5,0
	beq	a2,zero,.L16
.L4:
	mv	s2,a5
	addi	a5,a5,1
	mul	a4,a5,a5
	slli	a4,a4,3
	bgtu	a2,a4,.L4
	mul	s4,s2,s2
	call	align_mem
	mv	s1,s2
	slli	s4,s4,1
	add	t0,a0,s4
	beq	s2,zero,.L17
.L5:
	li	t1,65536
	addi	a7,s2,1
	slli	t6,s2,1
	mv	t4,t0
	mv	t3,a0
	li	t5,0
	li	a4,1
	addi	t1,t1,-1
.L7:
	mv	a3,a4
	mv	a6,t3
	mv	a1,t4
.L8:
	mul	s0,s0,a4
	slli	a5,a4,16
	srli	a5,a5,16
	addi	a1,a1,2
	addi	a6,a6,2
	addi	a4,a4,1
	srai	a2,s0,31
	srli	a2,a2,16
	add	s0,s0,a2
	and	s0,s0,t1
	sub	s0,s0,a2
	add	a2,a5,s0
	slli	a2,a2,16
	srli	a2,a2,16
	add	a5,a2,a5
	sh	a2,-2(a1)
	lw	zero, 0(sp)
	nop
	nop
	andi	a5,a5,255
	sh	a5,-2(a6)
	lw	zero, 0(sp)
	nop
	nop
	bne	a4,a7,.L8
	addi	t5,t5,1
	add	a4,s2,a3
	add	a7,a7,s2
	add	t4,t4,t6
	add	t3,t3,t6
	bne	s2,t5,.L7
.L6:
	sw	a0,4(s3)
	lw	zero, 0(sp)
	nop
	nop
	sw	t0,8(s3)
	lw	zero, 0(sp)
	nop
	nop
	add	a0,t0,s4
	call	align_mem
	lw	ra,28(sp)
	lw	s0,24(sp)
	sw	a0,12(s3)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,0(s3)
	lw	zero, 0(sp)
	nop
	nop
	lw	s4,8(sp)
	lw	s1,20(sp)
	lw	s3,12(sp)
	mv	a0,s2
	lw	s2,16(sp)
	addi	sp,sp,32
	jr	ra
.L16:
	call	align_mem
	addi	t0,a0,2
	li	s1,-1
	li	s4,2
	li	s2,-1
	j	.L5
.L17:
	li	s4,0
	j	.L6
	.size	core_init_matrix, .-core_init_matrix
	.align	2
	.globl	matrix_sum
	.type	matrix_sum, @function
matrix_sum:
	mv	t4,a0
	beq	a0,zero,.L24
	slli	t6,a0,2
	neg	t5,a0
	add	a7,a1,t6
	li	t3,0
	li	a0,0
	li	a4,0
	li	a1,0
	slli	t5,t5,3
.L23:
	sub	t1,a7,t6
	mv	a5,t1
	j	.L22
.L28:
	slli	a0,a0,16
	addi	a5,a5,4
	srai	a0,a0,16
	beq	a7,a5,.L27
.L22:
	mv	a3,a4
	lw	a4,0(a5)
	slli	a0,a0,16
	srli	a0,a0,16
	slt	a3,a3,a4
	add	a1,a1,a4
	addi	a6,a0,10
	add	a0,a0,a3
	bge	a2,a1,.L28
	slli	a0,a6,16
	addi	a5,a5,4
	srai	a0,a0,16
	li	a1,0
	bne	a7,a5,.L22
.L27:
	addi	t3,t3,1
	sub	a7,t1,t5
	bne	t4,t3,.L23
	ret
.L24:
	li	a0,0
	ret
	.size	matrix_sum, .-matrix_sum
	.align	2
	.globl	matrix_mul_const
	.type	matrix_mul_const, @function
matrix_mul_const:
	beq	a0,zero,.L29
	slli	t5,a0,1
	neg	t4,a0
	add	a6,a2,t5
	li	t1,0
	li	t3,0
	slli	t4,t4,2
.L31:
	sub	a7,a6,t5
	slli	a2,t1,2
	add	a2,a1,a2
	mv	a5,a7
.L32:
	lh	a4,0(a5)
	addi	a2,a2,4
	addi	a5,a5,2
	mul	a4,a4,a3
	sw	a4,-4(a2)
	lw	zero, 0(sp)
	nop
	nop
	bne	a5,a6,.L32
	addi	t3,t3,1
	add	t1,t1,a0
	sub	a6,a7,t4
	bne	a0,t3,.L31
.L29:
	ret
	.size	matrix_mul_const, .-matrix_mul_const
	.align	2
	.globl	matrix_add_const
	.type	matrix_add_const, @function
matrix_add_const:
	beq	a0,zero,.L37
	slli	t1,a0,1
	neg	a7,a0
	slli	a2,a2,16
	srli	a2,a2,16
	add	a3,a1,t1
	li	a6,0
	slli	a7,a7,2
.L39:
	sub	a1,a3,t1
	mv	a5,a1
.L40:
	lhu	a4,0(a5)
	addi	a5,a5,2
	add	a4,a2,a4
	sh	a4,-2(a5)
	lw	zero, 0(sp)
	nop
	nop
	bne	a3,a5,.L40
	addi	a6,a6,1
	sub	a3,a1,a7
	bne	a0,a6,.L39
.L37:
	ret
	.size	matrix_add_const, .-matrix_add_const
	.align	2
	.globl	matrix_mul_vect
	.type	matrix_mul_vect, @function
matrix_mul_vect:
	beq	a0,zero,.L45
	slli	t5,a0,2
	slli	t3,a0,1
	add	t5,a1,t5
	add	t3,a3,t3
	li	t4,0
.L48:
	slli	a6,t4,1
	add	a6,a2,a6
	mv	a5,a3
	li	a7,0
.L47:
	lh	a4,0(a6)
	lh	t1,0(a5)
	addi	a5,a5,2
	addi	a6,a6,2
	mul	a4,a4,t1
	add	a7,a7,a4
	bne	t3,a5,.L47
	sw	a7,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	addi	a1,a1,4
	add	t4,t4,a0
	bne	t5,a1,.L48
.L45:
	ret
	.size	matrix_mul_vect, .-matrix_mul_vect
	.align	2
	.globl	matrix_mul_matrix
	.type	matrix_mul_matrix, @function
matrix_mul_matrix:
	beq	a0,zero,.L63
	addi	sp,sp,-16
	mv	t5,a0
	slli	a0,a0,1
	sw	s0,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	t2,a1
	mv	s0,a3
	mv	t4,a2
	add	a6,a2,a0
	li	t6,0
	li	t0,0
.L54:
	slli	a7,t6,2
	add	a7,t2,a7
	mv	t1,s0
	li	t3,0
.L56:
	mv	a3,t1
	mv	a5,t4
	li	a2,0
.L55:
	lh	a4,0(a5)
	lh	a1,0(a3)
	addi	a5,a5,2
	add	a3,a3,a0
	mul	a4,a4,a1
	add	a2,a2,a4
	bne	a6,a5,.L55
	sw	a2,0(a7)
	lw	zero, 0(sp)
	nop
	nop
	addi	a5,t3,1
	addi	a7,a7,4
	addi	t1,t1,2
	beq	t5,a5,.L66
	mv	t3,a5
	j	.L56
.L66:
	addi	a5,t0,1
	add	t4,t4,a0
	add	t6,t6,t5
	add	a6,a6,a0
	beq	t0,t3,.L52
	mv	t0,a5
	j	.L54
.L52:
	lw	s0,12(sp)
	addi	sp,sp,16
	jr	ra
.L63:
	ret
	.size	matrix_mul_matrix, .-matrix_mul_matrix
	.align	2
	.globl	matrix_mul_matrix_bitextract
	.type	matrix_mul_matrix_bitextract, @function
matrix_mul_matrix_bitextract:
	beq	a0,zero,.L78
	addi	sp,sp,-16
	mv	t5,a0
	slli	a0,a0,1
	sw	s0,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	t2,a1
	mv	s0,a3
	mv	t4,a2
	add	a6,a2,a0
	li	t6,0
	li	t0,0
.L69:
	slli	a7,t6,2
	add	a7,t2,a7
	mv	t1,s0
	li	t3,0
.L71:
	mv	a2,t1
	mv	a3,t4
	li	a1,0
.L70:
	lh	a4,0(a2)
	lh	a5,0(a3)
	addi	a3,a3,2
	add	a2,a2,a0
	mul	a5,a5,a4
	srai	a4,a5,2
	srai	a5,a5,5
	andi	a4,a4,15
	andi	a5,a5,127
	mul	a5,a4,a5
	add	a1,a1,a5
	bne	a6,a3,.L70
	sw	a1,0(a7)
	lw	zero, 0(sp)
	nop
	nop
	addi	a5,t3,1
	addi	a7,a7,4
	addi	t1,t1,2
	beq	t5,a5,.L81
	mv	t3,a5
	j	.L71
.L81:
	addi	a5,t0,1
	add	t4,t4,a0
	add	t6,t6,t5
	add	a6,a6,a0
	beq	t0,t3,.L67
	mv	t0,a5
	j	.L69
.L67:
	lw	s0,12(sp)
	addi	sp,sp,16
	jr	ra
.L78:
	ret
	.size	matrix_mul_matrix_bitextract, .-matrix_mul_matrix_bitextract
	.align	2
	.globl	matrix_test
	.type	matrix_test, @function
matrix_test:
	addi	sp,sp,-64
	sw	s0,56(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,52(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s6,32(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	ra,60(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s2,48(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s6,a1
	mv	s0,a2
	mv	s1,a3
	beq	a0,zero,.L83
	slli	t5,a0,1
	sw	s3,44(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s9,20(sp)
	lw	zero, 0(sp)
	nop
	nop
	add	a1,a2,t5
	neg	s9,a0
	slli	s3,a4,16
	sw	s11,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s4,40(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s5,36(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s7,28(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s8,24(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s10,16(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s11,a0
	srli	s3,s3,16
	mv	a2,a1
	li	a6,0
	slli	a7,s9,2
.L84:
	sub	t1,a2,t5
	mv	a5,t1
.L85:
	lhu	a3,0(a5)
	addi	a5,a5,2
	add	a3,s3,a3
	sh	a3,-2(a5)
	lw	zero, 0(sp)
	nop
	nop
	bne	a5,a2,.L85
	addi	a0,a6,1
	sub	a2,t1,a7
	beq	s11,a0,.L86
	mv	a6,a0
	j	.L84
.L86:
	li	t3,0
	li	t4,0
.L88:
	sub	t1,a1,t5
	slli	a2,t3,2
	add	a2,a2,s6
	mv	a5,t1
.L87:
	lh	a3,0(a5)
	addi	a2,a2,4
	addi	a5,a5,2
	mul	a3,a3,a4
	sw	a3,-4(a2)
	lw	zero, 0(sp)
	nop
	nop
	bne	a5,a1,.L87
	addi	a5,t4,1
	add	t3,t3,a0
	sub	a1,t1,a7
	beq	t4,a6,.L125
	mv	t4,a5
	j	.L88
.L125:
	neg	t3,a0
	li	a5,-4096
	or	s2,a4,a5
	sub	t1,s6,a7
	li	a0,0
	li	a4,0
	li	a2,0
	li	t5,0
	slli	t3,t3,3
.L89:
	add	t4,t1,a7
	mv	a5,t4
	j	.L92
.L127:
	slli	a0,a0,16
	addi	a5,a5,4
	srai	a0,a0,16
	beq	a5,t1,.L126
.L92:
	mv	a3,a4
	lw	a4,0(a5)
	slli	a0,a0,16
	srli	a0,a0,16
	slt	a3,a3,a4
	add	a2,a2,a4
	addi	a1,a0,10
	add	a0,a0,a3
	bge	s2,a2,.L127
	slli	a0,a1,16
	addi	a5,a5,4
	srai	a0,a0,16
	li	a2,0
	bne	a5,t1,.L92
.L126:
	addi	a5,t5,1
	sub	t1,t4,t3
	beq	a6,t5,.L128
	mv	t5,a5
	j	.L89
.L128:
	li	a1,0
	call	crc16
	mv	a2,s0
	mv	s7,a0
	mv	a3,s1
	mv	a0,s11
	mv	a1,s6
	slli	s4,s11,2
	call	matrix_mul_vect
	add	s4,s6,s4
	slli	s8,s9,2
	mv	a6,s4
	li	a0,0
	li	a4,0
	li	a2,0
	li	s5,0
	slli	s9,s9,3
.L97:
	add	a7,s8,a6
	mv	a5,a7
	j	.L96
.L130:
	slli	a0,a0,16
	addi	a5,a5,4
	srai	a0,a0,16
	beq	a5,a6,.L129
.L96:
	mv	a3,a4
	lw	a4,0(a5)
	slli	a0,a0,16
	srli	a0,a0,16
	slt	a3,a3,a4
	add	a2,a2,a4
	addi	a1,a0,10
	add	a0,a0,a3
	bge	s2,a2,.L130
	slli	a0,a1,16
	addi	a5,a5,4
	srai	a0,a0,16
	li	a2,0
	bne	a5,a6,.L96
.L129:
	addi	s10,s5,1
	sub	a6,a7,s9
	beq	s11,s10,.L131
	mv	s5,s10
	j	.L97
.L131:
	mv	a1,s7
	call	crc16
	mv	a2,s0
	mv	s7,a0
	mv	a3,s1
	mv	a0,s10
	mv	a1,s6
	call	matrix_mul_matrix
	mv	a6,s4
	li	a0,0
	li	a4,0
	li	a2,0
	li	t1,0
.L101:
	add	a7,a6,s8
	mv	a5,a7
	j	.L100
.L133:
	slli	a0,a0,16
	addi	a5,a5,4
	srai	a0,a0,16
	beq	a6,a5,.L132
.L100:
	mv	a3,a4
	lw	a4,0(a5)
	slli	a0,a0,16
	srli	a0,a0,16
	sgt	a3,a4,a3
	add	a2,a2,a4
	addi	a1,a0,10
	add	a0,a0,a3
	ble	a2,s2,.L133
	slli	a0,a1,16
	addi	a5,a5,4
	srai	a0,a0,16
	li	a2,0
	bne	a6,a5,.L100
.L132:
	addi	a5,t1,1
	sub	a6,a7,s9
	beq	t1,s5,.L134
	mv	t1,a5
	j	.L101
.L134:
	mv	a1,s7
	call	crc16
	mv	a5,a0
	mv	a3,s1
	mv	a2,s0
	mv	a0,s10
	mv	a1,s6
	mv	s1,a5
	call	matrix_mul_matrix_bitextract
	li	a0,0
	li	a4,0
	li	a2,0
	li	a7,0
.L105:
	add	a6,s8,s4
	mv	a5,a6
	j	.L104
.L136:
	slli	a0,a0,16
	addi	a5,a5,4
	srai	a0,a0,16
	beq	s4,a5,.L135
.L104:
	mv	a3,a4
	lw	a4,0(a5)
	slli	a0,a0,16
	srli	a0,a0,16
	sgt	a3,a4,a3
	add	a2,a2,a4
	addi	a1,a0,10
	add	a0,a0,a3
	ble	a2,s2,.L136
	slli	a0,a1,16
	addi	a5,a5,4
	srai	a0,a0,16
	li	a2,0
	bne	s4,a5,.L104
.L135:
	addi	a5,a7,1
	sub	s4,a6,s9
	beq	a7,s5,.L137
	mv	a7,a5
	j	.L105
.L137:
	mv	a1,s1
	call	crc16
	slli	s10,s10,1
	add	s0,s0,s10
	li	a2,0
.L106:
	sub	a3,s0,s10
	mv	a5,a3
.L107:
	lhu	a4,0(a5)
	addi	a5,a5,2
	sub	a4,a4,s3
	sh	a4,-2(a5)
	lw	zero, 0(sp)
	nop
	nop
	bne	a5,s0,.L107
	addi	a5,a2,1
	sub	s0,a3,s8
	beq	a2,s5,.L124
	mv	a2,a5
	j	.L106
.L124:
	lw	s3,44(sp)
	lw	s4,40(sp)
	lw	s5,36(sp)
	lw	s7,28(sp)
	lw	s8,24(sp)
	lw	s9,20(sp)
	lw	s10,16(sp)
	lw	s11,12(sp)
.L108:
	lw	ra,60(sp)
	lw	s0,56(sp)
	slli	a0,a0,16
	lw	s1,52(sp)
	lw	s2,48(sp)
	lw	s6,32(sp)
	srai	a0,a0,16
	addi	sp,sp,64
	jr	ra
.L83:
	li	a1,0
	call	crc16
	mv	a3,s1
	mv	a2,s0
	mv	s2,a0
	mv	a1,s6
	li	a0,0
	call	matrix_mul_vect
	mv	a1,s2
	li	a0,0
	call	crc16
	mv	a3,s1
	mv	a2,s0
	mv	s2,a0
	mv	a1,s6
	li	a0,0
	call	matrix_mul_matrix
	mv	a1,s2
	li	a0,0
	call	crc16
	mv	a5,a0
	mv	a2,s0
	mv	a1,s6
	mv	a3,s1
	li	a0,0
	mv	s0,a5
	call	matrix_mul_matrix_bitextract
	mv	a1,s0
	li	a0,0
	call	crc16
	j	.L108
	.size	matrix_test, .-matrix_test
	.align	2
	.globl	core_bench_matrix
	.type	core_bench_matrix, @function
core_bench_matrix:
	addi	sp,sp,-16
	sw	s0,8(sp)
	lw	zero, 0(sp)
	nop
	nop
	lw	a3,8(a0)
	mv	s0,a2
	mv	a4,a1
	lw	a2,4(a0)
	lw	a1,12(a0)
	lw	a0,0(a0)
	sw	ra,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	call	matrix_test
	mv	a1,s0
	lw	s0,8(sp)
	lw	ra,12(sp)
	addi	sp,sp,16
	tail	crc16
	.size	core_bench_matrix, .-core_bench_matrix
	.ident	"GCC: (13.2.0-11ubuntu1+12) 13.2.0"
