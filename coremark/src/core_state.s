	.file	"core_state.c"
	.option nopic
	.attribute arch, "rv32i2p1_m2p0"
	.attribute unaligned_access, 0
	.attribute stack_align, 16
	.text
	.align	2
	.globl	core_init_state
	.type	core_init_state, @function
core_init_state:
	addi	a7,a0,-1
	li	a5,1
	bleu	a7,a5,.L12
	addi	a1,a1,1
	slli	a1,a1,16
	srli	a1,a1,16
	addi	sp,sp,-16
	lui	a6,%hi(.LANCHOR0)
	srli	a5,a1,3
	sw	s0,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	li	t1,7
	andi	a3,a1,7
	li	a4,0
	addi	a6,a6,%lo(.LANCHOR0)
	li	t3,4
	li	t4,1
	li	t5,44
	andi	a5,a5,3
	beq	a3,t1,.L5
.L23:
	bgtu	a3,t3,.L6
	addi	a3,a3,-3
	slli	a3,a3,16
	slli	a5,a5,2
	srli	a3,a3,16
	add	a5,a6,a5
	bgtu	a3,t4,.L22
	lw	a5,16(a5)
	li	t0,8
.L8:
	addi	a3,a4,1
	add	s0,a3,t0
	bgeu	s0,a7,.L9
.L24:
	add	a4,a2,a4
	mv	a3,a4
	add	t2,a5,t0
.L4:
	lbu	t6,0(a5)
	addi	a5,a5,1
	addi	a3,a3,1
	sb	t6,-1(a3)
	lw	zero, 0(sp)
	nop
	nop
	bne	t2,a5,.L4
	addi	a1,a1,1
	slli	a1,a1,16
	add	a4,a4,t0
	srli	a1,a1,16
	sb	t5,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	srli	a5,a1,3
	andi	a3,a1,7
	mv	a4,s0
	andi	a5,a5,3
	bne	a3,t1,.L23
.L5:
	slli	a5,a5,2
	li	t0,8
	addi	a3,a4,1
	add	a5,a6,a5
	add	s0,a3,t0
	lw	a5,48(a5)
	bltu	s0,a7,.L24
.L9:
	bltu	a4,a0,.L10
	j	.L1
.L25:
	addi	a3,a3,1
.L10:
	add	a4,a2,a4
	sb	zero,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	mv	a4,a3
	bgtu	a0,a3,.L25
.L1:
	lw	s0,12(sp)
	addi	sp,sp,16
	jr	ra
.L22:
	lw	a5,0(a5)
	li	t0,4
	j	.L8
.L6:
	slli	a5,a5,2
	add	a5,a6,a5
	lw	a5,32(a5)
	li	t0,8
	j	.L8
.L12:
	li	a4,0
	li	a3,1
	j	.L16
.L26:
	addi	a3,a3,1
.L16:
	add	a4,a2,a4
	sb	zero,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	mv	a4,a3
	bgtu	a0,a3,.L26
	ret
	.size	core_init_state, .-core_init_state
	.align	2
	.globl	core_state_transition
	.type	core_state_transition, @function
core_state_transition:
	lw	a5,0(a0)
	mv	a6,a0
	lbu	a4,0(a5)
	beq	a4,zero,.L60
	li	a3,44
	li	a0,0
	beq	a4,a3,.L34
	li	a0,46
	beq	a4,a0,.L30
	bgtu	a4,a0,.L31
	addi	a4,a4,-43
	andi	a4,a4,253
	beq	a4,zero,.L76
.L33:
	lw	a3,4(a1)
	lw	a4,0(a1)
	addi	a5,a5,1
	addi	a3,a3,1
	addi	a4,a4,1
	sw	a3,4(a1)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	li	a0,1
.L28:
	sw	a5,0(a6)
	lw	zero, 0(sp)
	nop
	nop
	ret
.L76:
	lw	a4,0(a1)
	addi	a2,a5,1
	addi	a4,a4,1
	sw	a4,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	lbu	a7,1(a5)
	beq	a7,zero,.L77
	beq	a7,a3,.L78
	lw	a3,8(a1)
	addi	a4,a7,-48
	andi	a4,a4,0xff
	li	t1,9
	addi	a3,a3,1
	bleu	a4,t1,.L38
	beq	a7,a0,.L79
	sw	a3,8(a1)
	lw	zero, 0(sp)
	nop
	nop
	addi	a5,a5,2
	li	a0,1
	sw	a5,0(a6)
	lw	zero, 0(sp)
	nop
	nop
	ret
.L38:
	sw	a3,8(a1)
	lw	zero, 0(sp)
	nop
	nop
.L44:
	lbu	a5,1(a2)
	addi	a2,a2,1
	beq	a5,zero,.L61
	li	a4,44
	beq	a5,a4,.L68
.L35:
	li	a4,46
	beq	a5,a4,.L80
	addi	a5,a5,-48
	andi	a5,a5,0xff
	li	a4,9
	bleu	a5,a4,.L44
	lw	a4,16(a1)
	addi	a5,a2,1
	li	a0,1
	addi	a4,a4,1
	sw	a4,16(a1)
	lw	zero, 0(sp)
	nop
	nop
	sw	a5,0(a6)
	lw	zero, 0(sp)
	nop
	nop
	ret
.L80:
	lw	a5,16(a1)
	addi	a5,a5,1
	sw	a5,16(a1)
	lw	zero, 0(sp)
	nop
	nop
	j	.L42
.L45:
	addi	a5,a5,-48
	andi	a5,a5,0xff
	li	a4,9
	bgtu	a5,a4,.L47
.L42:
	lbu	a5,1(a2)
	addi	a2,a2,1
	beq	a5,zero,.L75
	li	a4,44
	beq	a5,a4,.L67
.L56:
	andi	a4,a5,223
	li	a3,69
	bne	a4,a3,.L45
	lw	a4,20(a1)
	addi	a5,a2,1
	li	a0,3
	addi	a4,a4,1
	sw	a4,20(a1)
	lw	zero, 0(sp)
	nop
	nop
	lbu	a4,1(a2)
	beq	a4,zero,.L28
	li	a3,44
	beq	a4,a3,.L81
	lw	a5,12(a1)
	addi	a4,a4,-43
	andi	a4,a4,253
	addi	a5,a5,1
	sw	a5,12(a1)
	lw	zero, 0(sp)
	nop
	nop
	li	a0,1
	addi	a5,a2,2
	bne	a4,zero,.L28
	lbu	a4,2(a2)
	addi	a5,a2,2
	li	a0,6
	beq	a4,zero,.L28
	beq	a4,a3,.L82
	lw	a3,24(a1)
	addi	a4,a4,-48
	andi	a4,a4,0xff
	addi	a3,a3,1
	li	a0,9
	sw	a3,24(a1)
	lw	zero, 0(sp)
	nop
	nop
	bleu	a4,a0,.L51
	addi	a5,a2,3
	li	a0,1
	sw	a5,0(a6)
	lw	zero, 0(sp)
	nop
	nop
	ret
.L51:
	li	a2,9
.L52:
	lbu	a3,1(a5)
	mv	a0,a5
	li	a7,44
	addi	a4,a3,-48
	addi	a5,a5,1
	andi	a4,a4,0xff
	beq	a3,zero,.L83
	beq	a3,a7,.L84
	bleu	a4,a2,.L52
	lw	a4,4(a1)
	addi	a5,a0,2
	li	a0,1
	addi	a4,a4,1
	sw	a4,4(a1)
	lw	zero, 0(sp)
	nop
	nop
	j	.L28
.L31:
	addi	a4,a4,-48
	andi	a4,a4,0xff
	li	a2,9
	bgtu	a4,a2,.L33
	lw	a4,0(a1)
	addi	a2,a5,1
	addi	a4,a4,1
	sw	a4,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	lbu	a5,1(a5)
	beq	a5,zero,.L61
	bne	a5,a3,.L35
.L68:
	mv	a5,a2
	li	a0,4
.L34:
	addi	a5,a5,1
	j	.L28
.L47:
	lw	a4,20(a1)
	addi	a5,a2,1
	li	a0,1
	addi	a4,a4,1
	sw	a4,20(a1)
	lw	zero, 0(sp)
	nop
	nop
	j	.L28
.L30:
	lw	a4,0(a1)
	addi	a2,a5,1
	addi	a4,a4,1
	sw	a4,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	lbu	a5,1(a5)
	beq	a5,zero,.L75
	bne	a5,a3,.L56
.L67:
	mv	a5,a2
	li	a0,5
	addi	a5,a5,1
	j	.L28
.L79:
	sw	a3,8(a1)
	lw	zero, 0(sp)
	nop
	nop
	j	.L42
.L78:
	mv	a5,a2
	li	a0,2
	addi	a5,a5,1
	j	.L28
.L60:
	li	a0,0
	j	.L28
.L61:
	mv	a5,a2
	li	a0,4
	j	.L28
.L81:
	li	a0,3
	addi	a5,a5,1
	j	.L28
.L82:
	li	a0,6
	addi	a5,a5,1
	j	.L28
.L83:
	li	a0,7
	j	.L28
.L84:
	li	a0,7
	addi	a5,a5,1
	j	.L28
.L75:
	mv	a5,a2
	li	a0,5
	j	.L28
.L77:
	mv	a5,a2
	li	a0,2
	j	.L28
	.size	core_state_transition, .-core_state_transition
	.align	2
	.globl	core_bench_state
	.type	core_bench_state, @function
core_bench_state:
	addi	sp,sp,-128
	sw	s1,116(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s3,108(sp)
	lw	zero, 0(sp)
	nop
	nop
	addi	s1,sp,16
	addi	s3,sp,48
	sw	s0,120(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s2,112(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s4,104(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s6,96(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s7,92(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s8,88(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s6,a3
	mv	s4,a4
	mv	s2,a5
	sw	ra,124(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s5,100(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s0,a1
	mv	s8,a0
	mv	s7,a2
	sw	a1,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	addi	a3,sp,80
	mv	a4,s1
	mv	a5,s3
.L86:
	sw	zero,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	sw	zero,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	addi	a5,a5,4
	addi	a4,a4,4
	bne	a5,a3,.L86
	lbu	a5,0(s0)
	addi	s5,sp,12
	beq	a5,zero,.L113
.L87:
	addi	a1,sp,48
	mv	a0,s5
	call	core_state_transition
	slli	a6,a0,2
	addi	a5,a6,80
	add	a6,a5,sp
	lw	a4,12(sp)
	lw	a5,-64(a6)
	lbu	a4,0(a4)
	addi	a5,a5,1
	sw	a5,-64(a6)
	lw	zero, 0(sp)
	nop
	nop
	bne	a4,zero,.L87
	sw	s0,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	add	s8,s0,s8
	bgeu	s0,s8,.L95
.L88:
	mv	a5,s0
	li	a2,44
.L93:
	lbu	a4,0(a5)
	xor	a3,a4,s7
	beq	a4,a2,.L92
	sb	a3,0(a5)
	lw	zero, 0(sp)
	nop
	nop
.L92:
	add	a5,a5,s4
	bgtu	s8,a5,.L93
	lbu	a5,0(s0)
	addi	s5,sp,12
	beq	a5,zero,.L96
.L95:
	addi	a1,sp,48
	mv	a0,s5
	call	core_state_transition
	slli	a2,a0,2
	addi	a5,a2,80
	add	a2,a5,sp
	lw	a4,12(sp)
	lw	a5,-64(a2)
	lbu	a4,0(a4)
	addi	a5,a5,1
	sw	a5,-64(a2)
	lw	zero, 0(sp)
	nop
	nop
	bne	a4,zero,.L95
.L96:
	sw	s0,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	li	a3,44
	bleu	s8,s0,.L97
.L99:
	lbu	a5,0(s0)
	xor	a4,a5,s6
	beq	a5,a3,.L98
	sb	a4,0(s0)
	lw	zero, 0(sp)
	nop
	nop
.L98:
	add	s0,s0,s4
	bgtu	s8,s0,.L99
.L97:
	addi	s0,s1,32
.L100:
	lw	a0,0(s1)
	mv	a1,s2
	addi	s1,s1,4
	call	crcu32
	mv	a1,a0
	lw	a0,0(s3)
	addi	s3,s3,4
	call	crcu32
	mv	s2,a0
	bne	s0,s1,.L100
	lw	ra,124(sp)
	lw	s0,120(sp)
	lw	s1,116(sp)
	lw	s2,112(sp)
	lw	s3,108(sp)
	lw	s4,104(sp)
	lw	s5,100(sp)
	lw	s6,96(sp)
	lw	s7,92(sp)
	lw	s8,88(sp)
	addi	sp,sp,128
	jr	ra
.L113:
	add	s8,s0,s8
	bltu	s0,s8,.L88
	j	.L97
	.size	core_bench_state, .-core_bench_state
	.section	.rodata.str1.4,"aMS",@progbits,1
	.align	2
.LC0:
	.string	"T0.3e-1F"
	.align	2
.LC1:
	.string	"-T.T++Tq"
	.align	2
.LC2:
	.string	"1T3.4e4z"
	.align	2
.LC3:
	.string	"34.0e-T^"
	.align	2
.LC4:
	.string	"5.500e+3"
	.align	2
.LC5:
	.string	"-.123e-2"
	.align	2
.LC6:
	.string	"-87e+832"
	.align	2
.LC7:
	.string	"+0.6e-12"
	.align	2
.LC8:
	.string	"35.54400"
	.align	2
.LC9:
	.string	".1234500"
	.align	2
.LC10:
	.string	"-110.700"
	.align	2
.LC11:
	.string	"+0.64400"
	.align	2
.LC12:
	.string	"5012"
	.align	2
.LC13:
	.string	"1234"
	.align	2
.LC14:
	.string	"-874"
	.align	2
.LC15:
	.string	"+122"
	.section	.rodata
	.align	2
	.set	.LANCHOR0,. + 0
	.type	intpat, @object
	.size	intpat, 16
intpat:
	.word	.LC12
	.word	.LC13
	.word	.LC14
	.word	.LC15
	.type	floatpat, @object
	.size	floatpat, 16
floatpat:
	.word	.LC8
	.word	.LC9
	.word	.LC10
	.word	.LC11
	.type	scipat, @object
	.size	scipat, 16
scipat:
	.word	.LC4
	.word	.LC5
	.word	.LC6
	.word	.LC7
	.type	errpat, @object
	.size	errpat, 16
errpat:
	.word	.LC0
	.word	.LC1
	.word	.LC2
	.word	.LC3
	.ident	"GCC: (13.2.0-11ubuntu1+12) 13.2.0"
