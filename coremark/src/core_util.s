	.file	"core_util.c"
	.option nopic
	.attribute arch, "rv32i2p1_m2p0"
	.attribute unaligned_access, 0
	.attribute stack_align, 16
	.text
	.align	2
	.globl	get_seed_32
	.type	get_seed_32, @function
get_seed_32:
	li	a5,5
	bgtu	a0,a5,.L9
	lui	a5,%hi(.L4)
	addi	a5,a5,%lo(.L4)
	slli	a0,a0,2
	add	a0,a0,a5
	lw	a5,0(a0)
	jr	a5
	.section	.rodata
	.align	2
	.align	2
.L4:
	.word	.L9
	.word	.L8
	.word	.L7
	.word	.L6
	.word	.L5
	.word	.L3
	.text
.L3:
	lui	a5,%hi(seed5_volatile)
	lw	a0,%lo(seed5_volatile)(a5)
	ret
.L8:
	lui	a5,%hi(seed1_volatile)
	lw	a0,%lo(seed1_volatile)(a5)
	ret
.L7:
	lui	a5,%hi(seed2_volatile)
	lw	a0,%lo(seed2_volatile)(a5)
	ret
.L6:
	lui	a5,%hi(seed3_volatile)
	lw	a0,%lo(seed3_volatile)(a5)
	ret
.L5:
	lui	a5,%hi(seed4_volatile)
	lw	a0,%lo(seed4_volatile)(a5)
	ret
.L9:
	li	a0,0
	ret
	.size	get_seed_32, .-get_seed_32
	.align	2
	.globl	crcu8
	.type	crcu8, @function
crcu8:
	li	a2,-24576
	mv	a3,a0
	li	a4,8
	mv	a0,a1
	addi	a2,a2,1
.L12:
	xor	a5,a3,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a2
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a3,a3,1
	srli	a0,a0,16
	bne	a4,zero,.L12
	ret
	.size	crcu8, .-crcu8
	.align	2
	.globl	crcu16
	.type	crcu16, @function
crcu16:
	mv	a3,a0
	li	a6,-24576
	mv	a0,a1
	andi	a2,a3,0xff
	li	a4,8
	addi	a6,a6,1
.L15:
	xor	a5,a2,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a6
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a2,a2,1
	srli	a0,a0,16
	bne	a4,zero,.L15
	li	a2,-24576
	srli	a3,a3,8
	li	a4,8
	addi	a2,a2,1
.L16:
	xor	a5,a3,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a2
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a3,a3,1
	srli	a0,a0,16
	bne	a4,zero,.L16
	ret
	.size	crcu16, .-crcu16
	.align	2
	.globl	crcu32
	.type	crcu32, @function
crcu32:
	mv	a3,a0
	li	a6,-24576
	slli	a2,a3,16
	mv	a0,a1
	srli	a2,a2,16
	andi	a1,a3,0xff
	li	a4,8
	addi	a6,a6,1
.L20:
	xor	a5,a1,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a6
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a1,a1,1
	srli	a0,a0,16
	bne	a4,zero,.L20
	li	a1,-24576
	srli	a2,a2,8
	li	a4,8
	addi	a1,a1,1
.L21:
	xor	a5,a2,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a1
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a2,a2,1
	srli	a0,a0,16
	bne	a4,zero,.L21
	srli	a2,a3,16
	li	a1,-24576
	mv	a3,a2
	li	a4,8
	andi	a2,a2,0xff
	addi	a1,a1,1
.L22:
	xor	a5,a2,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a1
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a2,a2,1
	srli	a0,a0,16
	bne	a4,zero,.L22
	li	a2,-24576
	srli	a3,a3,8
	li	a4,8
	addi	a2,a2,1
.L23:
	xor	a5,a3,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a2
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a3,a3,1
	srli	a0,a0,16
	bne	a4,zero,.L23
	ret
	.size	crcu32, .-crcu32
	.align	2
	.globl	crc16
	.type	crc16, @function
crc16:
	mv	a3,a0
	slli	a2,a3,16
	li	a6,-24576
	mv	a0,a1
	srli	a2,a2,16
	andi	a3,a3,0xff
	li	a4,8
	addi	a6,a6,1
.L29:
	xor	a5,a3,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a6
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a3,a3,1
	srli	a0,a0,16
	bne	a4,zero,.L29
	li	a1,-24576
	srli	a3,a2,8
	li	a4,8
	addi	a1,a1,1
.L30:
	xor	a5,a3,a0
	andi	a5,a5,1
	neg	a5,a5
	srli	a0,a0,1
	and	a5,a5,a1
	addi	a4,a4,-1
	xor	a5,a5,a0
	slli	a0,a5,16
	andi	a4,a4,0xff
	srli	a3,a3,1
	srli	a0,a0,16
	bne	a4,zero,.L30
	ret
	.size	crc16, .-crc16
	.align	2
	.globl	check_data_types
	.type	check_data_types, @function
check_data_types:
	li	a0,0
	ret
	.size	check_data_types, .-check_data_types
	.ident	"GCC: (13.2.0-11ubuntu1+12) 13.2.0"
