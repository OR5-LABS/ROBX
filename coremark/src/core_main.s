	.file	"core_main.c"
	.option nopic
	.attribute arch, "rv32i2p1_m2p0"
	.attribute unaligned_access, 0
	.attribute stack_align, 16
	.text
	.align	2
	.globl	iterate
	.type	iterate, @function
iterate:
	addi	sp,sp,-16
	sw	s2,0(sp)
	lw	zero, 0(sp)
	nop
	nop
	lw	s2,28(a0)
	sw	ra,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	zero,56(a0)
	lw	zero, 0(sp)
	nop
	nop
	sw	zero,60(a0)
	lw	zero, 0(sp)
	nop
	nop
	beq	s2,zero,.L2
	sw	s0,8(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,4(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s0,a0
	li	s1,0
.L4:
	li	a1,1
	mv	a0,s0
	call	core_bench_list
	lhu	a1,56(s0)
	call	crcu16
	sh	a0,56(s0)
	lw	zero, 0(sp)
	nop
	nop
	li	a1,-1
	mv	a0,s0
	call	core_bench_list
	lhu	a1,56(s0)
	call	crcu16
	sh	a0,56(s0)
	lw	zero, 0(sp)
	nop
	nop
	bne	s1,zero,.L3
	sh	a0,58(s0)
	lw	zero, 0(sp)
	nop
	nop
.L3:
	addi	s1,s1,1
	bne	s2,s1,.L4
	lw	s0,8(sp)
	lw	s1,4(sp)
.L2:
	lw	ra,12(sp)
	lw	s2,0(sp)
	li	a0,0
	addi	sp,sp,16
	jr	ra
	.size	iterate, .-iterate
	.section	.rodata.str1.4,"aMS",@progbits,1
	.align	2
.LC0:
	.string	"6k performance run parameters for coremark.\n"
	.align	2
.LC1:
	.string	"6k validation run parameters for coremark.\n"
	.align	2
.LC2:
	.string	"Profile generation run parameters for coremark.\n"
	.align	2
.LC3:
	.string	"2K performance run parameters for coremark.\n"
	.align	2
.LC4:
	.string	"2K validation run parameters for coremark.\n"
	.align	2
.LC5:
	.string	"[%u]ERROR! list crc 0x%04x - should be 0x%04x\n"
	.align	2
.LC6:
	.string	"[%u]ERROR! matrix crc 0x%04x - should be 0x%04x\n"
	.align	2
.LC7:
	.string	"[%u]ERROR! state crc 0x%04x - should be 0x%04x\n"
	.align	2
.LC8:
	.string	"CoreMark Size    : %lu\n"
	.align	2
.LC9:
	.string	"Total ticks      : %lu\n"
	.align	2
.LC10:
	.string	"Total time (secs): %d\n"
	.align	2
.LC11:
	.string	"Iterations/Sec   : %d\n"
	.align	2
.LC12:
	.string	"Iterations       : %lu\n"
	.align	2
.LC13:
	.string	"GCC 13.2.0"
	.align	2
.LC14:
	.string	"Compiler version : %s\n"
	.align	2
.LC15:
	.string	"-O2 -march=rv32im -mabi=ilp32"
	.align	2
.LC16:
	.string	"Compiler flags   : %s\n"
	.align	2
.LC17:
	.string	"STATIC"
	.align	2
.LC18:
	.string	"Memory location  : %s\n"
	.align	2
.LC19:
	.string	"seedcrc          : 0x%04x\n"
	.align	2
.LC20:
	.string	"[%d]crclist       : 0x%04x\n"
	.align	2
.LC21:
	.string	"[%d]crcmatrix     : 0x%04x\n"
	.align	2
.LC22:
	.string	"[%d]crcstate      : 0x%04x\n"
	.align	2
.LC23:
	.string	"[%d]crcfinal      : 0x%04x\n"
	.align	2
.LC24:
	.string	"Correct operation validated. See README.md for run and reporting rules.\n"
	.globl	__udivdi3
	.align	2
.LC25:
	.string	"\n"
	.align	2
.LC26:
	.string	"Cycles/Iteration:        %d\n"
	.align	2
.LC27:
	.string	"CoreMark/MHz:            %d.%03d\n"
	.align	2
.LC28:
	.string	"Iterations/Sec:          %d\n"
	.align	2
.LC29:
	.string	"Compiler Version:        %s\n"
	.align	2
.LC30:
	.string	"Compiler Flags:          %s\n"
	.align	2
.LC31:
	.string	"CoreMark 1.0 : %d / %s %s"
	.align	2
.LC32:
	.string	" / %s"
	.align	2
.LC33:
	.string	"Cannot validate operation for these seed values, please compare with results on a known platform.\n"
	.align	2
.LC34:
	.string	"Errors detected\n"
	.section	.text.startup,"ax",@progbits
	.align	2
	.globl	main
	.type	main, @function
main:
	addi	sp,sp,-144
	addi	a2,sp,8
	addi	a1,sp,4
	addi	a0,sp,78
	sw	ra,140(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s0,136(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,132(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s2,128(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s3,124(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s4,120(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s5,116(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s6,112(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s7,108(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s8,104(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s9,100(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	zero,4(sp)
	lw	zero, 0(sp)
	nop
	nop
	call	portable_init
	li	a0,1
	call	get_seed_32
	mv	a5,a0
	li	a0,2
	sh	a5,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	call	get_seed_32
	mv	a5,a0
	li	a0,3
	sh	a5,14(sp)
	lw	zero, 0(sp)
	nop
	nop
	call	get_seed_32
	mv	a5,a0
	li	a0,4
	sh	a5,16(sp)
	lw	zero, 0(sp)
	nop
	nop
	call	get_seed_32
	mv	a5,a0
	li	a0,5
	sw	a5,40(sp)
	lw	zero, 0(sp)
	nop
	nop
	call	get_seed_32
	bne	a0,zero,.L12
	li	a0,7
.L12:
	lw	a5,12(sp)
	sw	a0,44(sp)
	lw	zero, 0(sp)
	nop
	nop
	bne	a5,zero,.L13
	lh	a5,16(sp)
	beq	a5,zero,.L100
.L14:
	lui	a6,%hi(.LANCHOR0)
	addi	a6,a6,%lo(.LANCHOR0)
	andi	a5,a0,2
	andi	a4,a0,1
	snez	a5,a5
	sw	a6,20(sp)
	lw	zero, 0(sp)
	nop
	nop
	sh	zero,76(sp)
	lw	zero, 0(sp)
	nop
	nop
	andi	a3,a0,4
	add	a4,a4,a5
	beq	a3,zero,.L16
	addi	a4,a4,1
	slli	a4,a4,16
	srli	a4,a4,16
.L16:
	li	a1,2000
	divu	a1,a1,a4
	addi	a3,sp,12
	li	a5,0
	li	a2,0
	li	t1,1
	li	a7,3
	sw	a1,36(sp)
	lw	zero, 0(sp)
	nop
	nop
.L18:
	sll	a4,t1,a5
	and	a4,a4,a0
	addi	a5,a5,1
	bne	a4,zero,.L102
.L17:
	addi	a3,a3,4
	bne	a5,a7,.L18
	lw	a5,44(sp)
	andi	a4,a5,1
	beq	a4,zero,.L56
	lh	a2,12(sp)
	lw	a1,24(sp)
	lw	a0,36(sp)
	call	core_list_init
	lw	a5,44(sp)
	sw	a0,48(sp)
	lw	zero, 0(sp)
	nop
	nop
.L56:
	andi	a4,a5,2
	bne	a4,zero,.L103
.L20:
	andi	a5,a5,4
	beq	a5,zero,.L21
	lw	a2,32(sp)
	lh	a1,12(sp)
	lw	a0,36(sp)
	call	core_init_state
.L21:
	lw	a5,40(sp)
	bne	a5,zero,.L22
	li	a5,1
	sw	a5,40(sp)
	lw	zero, 0(sp)
	nop
	nop
.L23:
	lw	a4,40(sp)
	slli	a5,a4,2
	add	a5,a5,a4
	slli	a5,a5,1
	sw	a5,40(sp)
	lw	zero, 0(sp)
	nop
	nop
	call	start_time
	addi	a0,sp,12
	call	iterate
	call	stop_time
	call	get_time
	call	time_in_secs
	beq	a0,zero,.L23
	li	a5,10
	divu	a5,a5,a0
	lw	a4,40(sp)
	addi	a5,a5,1
	mul	a5,a4,a5
	sw	a5,40(sp)
	lw	zero, 0(sp)
	nop
	nop
.L22:
	call	start_time
	addi	a0,sp,12
	call	iterate
	call	stop_time
	call	get_time
	mv	s3,a0
	lh	a0,12(sp)
	li	a1,0
	call	crc16
	mv	a1,a0
	lh	a0,14(sp)
	call	crc16
	mv	a1,a0
	lh	a0,16(sp)
	call	crc16
	mv	a1,a0
	lh	a0,36(sp)
	call	crc16
	li	a5,32768
	addi	a5,a5,-1275
	mv	s8,a0
	beq	a0,a5,.L24
	bleu	a0,a5,.L104
	li	a5,36864
	addi	a5,a5,-1534
	beq	a0,a5,.L29
	li	a5,61440
	addi	a5,a5,-1547
	bne	a0,a5,.L101
	lui	a0,%hi(.LC3)
	addi	a0,a0,%lo(.LC3)
	call	ee_printf
	li	s6,3
	j	.L31
.L103:
	lh	a5,14(sp)
	lh	a2,12(sp)
	lw	a1,28(sp)
	lw	a0,36(sp)
	slli	a5,a5,16
	or	a2,a5,a2
	addi	a3,sp,52
	call	core_init_matrix
	lw	a5,44(sp)
	j	.L20
.L102:
	mul	a4,a2,a1
	addi	a2,a2,1
	slli	a2,a2,16
	srli	a2,a2,16
	add	a4,a6,a4
	sw	a4,12(a3)
	lw	zero, 0(sp)
	nop
	nop
	j	.L17
.L13:
	li	a4,1
	bne	a5,a4,.L14
	lh	a5,16(sp)
	bne	a5,zero,.L14
	li	a5,873803776
	addi	a5,a5,1045
	sw	a5,12(sp)
	lw	zero, 0(sp)
	nop
	nop
.L100:
	li	a5,102
	sh	a5,16(sp)
	lw	zero, 0(sp)
	nop
	nop
	j	.L14
.L104:
	li	a5,8192
	addi	a5,a5,-1806
	beq	a0,a5,.L26
	li	a5,20480
	addi	a5,a5,-337
	bne	a0,a5,.L101
	lui	a0,%hi(.LC2)
	addi	a0,a0,%lo(.LC2)
	call	ee_printf
	li	s6,2
.L31:
	lui	s9,%hi(default_num_contexts)
	lw	a5,%lo(default_num_contexts)(s9)
	beq	a5,zero,.L57
	sw	s10,96(sp)
	lw	zero, 0(sp)
	nop
	nop
	lui	s10,%hi(.LANCHOR1)
	slli	a5,s6,1
	addi	s10,s10,%lo(.LANCHOR1)
	sw	s11,92(sp)
	lw	zero, 0(sp)
	nop
	nop
	li	s7,0
	li	s11,0
	add	s10,s10,a5
	lui	s5,%hi(.LC5)
	lui	s4,%hi(.LC6)
	lui	s2,%hi(.LC7)
	j	.L37
.L106:
	addi	a5,s0,80
	add	s0,a5,sp
	lhu	a5,-4(s0)
.L35:
	addi	s7,s7,1
	lw	a4,%lo(default_num_contexts)(s9)
	add	a5,a5,s11
	slli	s7,s7,16
	slli	s0,a5,16
	slli	s11,a5,16
	srli	s7,s7,16
	srli	s0,s0,16
	srai	s11,s11,16
	bgeu	s7,a4,.L105
.L37:
	slli	s0,s7,4
	add	s1,s0,s7
	slli	s1,s1,2
	addi	a5,s1,80
	add	s1,a5,sp
	lw	a5,-36(s1)
	sh	zero,-4(s1)
	lw	zero, 0(sp)
	nop
	nop
	andi	a4,a5,1
	beq	a4,zero,.L32
	lhu	a2,-10(s1)
	lhu	a3,0(s10)
	beq	a2,a3,.L32
	mv	a1,s7
	addi	a0,s5,%lo(.LC5)
	call	ee_printf
	lhu	a4,-4(s1)
	lw	a5,-36(s1)
	addi	a4,a4,1
	sh	a4,-4(s1)
	lw	zero, 0(sp)
	nop
	nop
.L32:
	andi	a4,a5,2
	beq	a4,zero,.L33
	add	s1,s0,s7
	slli	s1,s1,2
	addi	a4,s1,80
	add	s1,a4,sp
	lhu	a2,-8(s1)
	lhu	a3,12(s10)
	beq	a2,a3,.L33
	mv	a1,s7
	addi	a0,s4,%lo(.LC6)
	call	ee_printf
	lhu	a4,-4(s1)
	lw	a5,-36(s1)
	addi	a4,a4,1
	sh	a4,-4(s1)
	lw	zero, 0(sp)
	nop
	nop
.L33:
	add	s0,s0,s7
	andi	a5,a5,4
	slli	s0,s0,2
	beq	a5,zero,.L106
	addi	a5,s0,80
	add	s0,a5,sp
	lhu	a2,-6(s0)
	lhu	a3,24(s10)
	bne	a2,a3,.L36
	lhu	a5,-4(s0)
	j	.L35
.L101:
	li	s0,65536
	addi	s0,s0,-1
	li	s6,-1
	lui	s9,%hi(default_num_contexts)
.L28:
	call	check_data_types
	lw	a1,36(sp)
	add	s2,a0,s0
	lui	a0,%hi(.LC8)
	addi	a0,a0,%lo(.LC8)
	call	ee_printf
	lui	a0,%hi(.LC9)
	mv	a1,s3
	addi	a0,a0,%lo(.LC9)
	call	ee_printf
	mv	a0,s3
	call	time_in_secs
	mv	a1,a0
	lui	a0,%hi(.LC10)
	addi	a0,a0,%lo(.LC10)
	call	ee_printf
	slli	s2,s2,16
	mv	a0,s3
	srai	s2,s2,16
	call	time_in_secs
	bne	a0,zero,.L107
.L38:
	lw	a5,%lo(default_num_contexts)(s9)
	lw	a1,40(sp)
	lui	a0,%hi(.LC12)
	addi	a0,a0,%lo(.LC12)
	mul	a1,a1,a5
	lui	s4,%hi(.LC13)
	lui	s5,%hi(.LC15)
	lui	s7,%hi(.LC17)
	call	ee_printf
	lui	a0,%hi(.LC14)
	addi	a1,s4,%lo(.LC13)
	addi	a0,a0,%lo(.LC14)
	call	ee_printf
	lui	a0,%hi(.LC16)
	addi	a1,s5,%lo(.LC15)
	addi	a0,a0,%lo(.LC16)
	call	ee_printf
	lui	a0,%hi(.LC18)
	addi	a1,s7,%lo(.LC17)
	addi	a0,a0,%lo(.LC18)
	call	ee_printf
	lui	a0,%hi(.LC19)
	mv	a1,s8
	addi	a0,a0,%lo(.LC19)
	call	ee_printf
	lw	a5,44(sp)
	andi	a4,a5,1
	beq	a4,zero,.L42
	lw	a4,%lo(default_num_contexts)(s9)
	beq	a4,zero,.L42
	li	s0,0
	lui	s1,%hi(.LC20)
.L43:
	slli	a5,s0,4
	add	a5,a5,s0
	slli	a5,a5,2
	addi	a5,a5,80
	add	a5,a5,sp
	lhu	a2,-10(a5)
	mv	a1,s0
	addi	a0,s1,%lo(.LC20)
	call	ee_printf
	addi	s0,s0,1
	lw	a5,%lo(default_num_contexts)(s9)
	slli	s0,s0,16
	srli	s0,s0,16
	bltu	s0,a5,.L43
	lw	a5,44(sp)
.L42:
	andi	a4,a5,2
	beq	a4,zero,.L41
	lw	a4,%lo(default_num_contexts)(s9)
	beq	a4,zero,.L46
	li	s0,0
	lui	s1,%hi(.LC21)
.L47:
	slli	a5,s0,4
	add	a5,a5,s0
	slli	a5,a5,2
	addi	a5,a5,80
	add	a5,a5,sp
	lhu	a2,-8(a5)
	mv	a1,s0
	addi	a0,s1,%lo(.LC21)
	call	ee_printf
	addi	s0,s0,1
	lw	a5,%lo(default_num_contexts)(s9)
	slli	s0,s0,16
	srli	s0,s0,16
	bltu	s0,a5,.L47
	lw	a5,44(sp)
.L41:
	andi	a5,a5,4
	lw	a4,%lo(default_num_contexts)(s9)
	beq	a5,zero,.L45
	beq	a4,zero,.L49
	li	s0,0
	lui	s1,%hi(.LC22)
.L50:
	slli	a5,s0,4
	add	a5,a5,s0
	slli	a5,a5,2
	addi	a5,a5,80
	add	a5,a5,sp
	lhu	a2,-6(a5)
	mv	a1,s0
	addi	a0,s1,%lo(.LC22)
	call	ee_printf
	addi	s0,s0,1
	lw	a5,%lo(default_num_contexts)(s9)
	slli	s0,s0,16
	srli	s0,s0,16
	bltu	s0,a5,.L50
.L45:
	lw	a5,%lo(default_num_contexts)(s9)
	li	s0,0
	lui	s1,%hi(.LC23)
	beq	a5,zero,.L49
.L48:
	slli	a5,s0,4
	add	a5,a5,s0
	slli	a5,a5,2
	addi	a5,a5,80
	add	a5,a5,sp
	lhu	a2,-12(a5)
	mv	a1,s0
	addi	a0,s1,%lo(.LC23)
	call	ee_printf
	addi	s0,s0,1
	lw	a5,%lo(default_num_contexts)(s9)
	slli	s0,s0,16
	srli	s0,s0,16
	bltu	s0,a5,.L48
.L49:
	beq	s2,zero,.L108
	bgt	s2,zero,.L54
	lui	a0,%hi(.LC33)
	addi	a0,a0,%lo(.LC33)
	call	ee_printf
.L53:
	addi	a0,sp,78
	call	portable_fini
	lw	ra,140(sp)
	lw	s0,136(sp)
	lw	s1,132(sp)
	lw	s2,128(sp)
	lw	s3,124(sp)
	lw	s4,120(sp)
	lw	s5,116(sp)
	lw	s6,112(sp)
	lw	s7,108(sp)
	lw	s8,104(sp)
	lw	s9,100(sp)
	li	a0,0
	addi	sp,sp,144
	jr	ra
.L36:
	mv	a1,s7
	addi	a0,s2,%lo(.LC7)
	call	ee_printf
	lhu	a5,-4(s0)
	addi	a5,a5,1
	slli	a5,a5,16
	srli	a5,a5,16
	sh	a5,-4(s0)
	lw	zero, 0(sp)
	nop
	nop
	j	.L35
.L105:
	lw	s10,96(sp)
	lw	s11,92(sp)
	j	.L28
.L54:
	lui	a0,%hi(.LC34)
	addi	a0,a0,%lo(.LC34)
	call	ee_printf
	j	.L53
.L108:
	lui	a0,%hi(.LC24)
	addi	a0,a0,%lo(.LC24)
	call	ee_printf
	li	a5,3
	bne	s6,a5,.L53
	lw	a1,40(sp)
	lw	a5,%lo(default_num_contexts)(s9)
	li	a4,49999872
	addi	a4,a4,128
	mul	a0,a5,a1
	li	a3,0
	mv	a2,s3
	lui	s1,%hi(.LC25)
	mulhu	a5,a5,a1
	mulhu	a1,a0,a4
	mul	a5,a5,a4
	mul	a0,a0,a4
	add	a1,a5,a1
	call	__udivdi3
	mv	s0,a0
	addi	a0,s1,%lo(.LC25)
	call	ee_printf
	lw	a5,%lo(default_num_contexts)(s9)
	lw	a1,40(sp)
	lui	a0,%hi(.LC26)
	addi	a0,a0,%lo(.LC26)
	mul	a1,a1,a5
	divu	a1,s3,a1
	call	ee_printf
	li	a5,50
	remu	a2,s0,a5
	li	a4,1000
	lui	a0,%hi(.LC27)
	addi	a0,a0,%lo(.LC27)
	mul	a2,a2,a4
	divu	a1,s0,a5
	divu	a2,a2,a5
	call	ee_printf
	lui	a0,%hi(.LC28)
	mv	a1,s0
	addi	a0,a0,%lo(.LC28)
	call	ee_printf
	lui	a0,%hi(.LC29)
	addi	a1,s4,%lo(.LC13)
	addi	a0,a0,%lo(.LC29)
	call	ee_printf
	lui	a0,%hi(.LC30)
	addi	a1,s5,%lo(.LC15)
	addi	a0,a0,%lo(.LC30)
	call	ee_printf
	addi	a0,s1,%lo(.LC25)
	call	ee_printf
	lui	a0,%hi(.LC31)
	addi	a3,s5,%lo(.LC15)
	addi	a2,s4,%lo(.LC13)
	mv	a1,s0
	addi	a0,a0,%lo(.LC31)
	call	ee_printf
	lui	a0,%hi(.LC32)
	addi	a1,s7,%lo(.LC17)
	addi	a0,a0,%lo(.LC32)
	call	ee_printf
	addi	a0,s1,%lo(.LC25)
	call	ee_printf
	j	.L53
.L107:
	lw	a5,%lo(default_num_contexts)(s9)
	lw	s0,40(sp)
	mv	a0,s3
	mul	s0,s0,a5
	call	time_in_secs
	mv	a1,a0
	lui	a0,%hi(.LC11)
	addi	a0,a0,%lo(.LC11)
	divu	a1,s0,a1
	call	ee_printf
	j	.L38
.L29:
	lui	a0,%hi(.LC0)
	addi	a0,a0,%lo(.LC0)
	call	ee_printf
	li	s6,0
	j	.L31
.L24:
	lui	a0,%hi(.LC1)
	addi	a0,a0,%lo(.LC1)
	call	ee_printf
	li	s6,1
	j	.L31
.L26:
	lui	a0,%hi(.LC4)
	addi	a0,a0,%lo(.LC4)
	call	ee_printf
	li	s6,4
	j	.L31
.L57:
	li	s0,0
	j	.L28
.L46:
	andi	a5,a5,4
	beq	a5,zero,.L45
	j	.L49
	.size	main, .-main
	.globl	mem_name
	.section	.rodata.str1.4
	.align	2
.LC35:
	.string	"Static"
	.align	2
.LC36:
	.string	"Heap"
	.align	2
.LC37:
	.string	"Stack"
	.globl	static_memblk
	.section	.rodata
	.align	2
	.set	.LANCHOR1,. + 0
	.type	list_known_crc, @object
	.size	list_known_crc, 10
list_known_crc:
	.half	-11088
	.half	13120
	.half	27257
	.half	-6380
	.half	-7231
	.zero	2
	.type	matrix_known_crc, @object
	.size	matrix_known_crc, 10
matrix_known_crc:
	.half	-16814
	.half	4505
	.half	22024
	.half	8151
	.half	1863
	.zero	2
	.type	state_known_crc, @object
	.size	state_known_crc, 10
state_known_crc:
	.half	24135
	.half	14783
	.half	-6748
	.half	-29126
	.half	-29308
	.data
	.align	2
	.type	mem_name, @object
	.size	mem_name, 12
mem_name:
	.word	.LC35
	.word	.LC36
	.word	.LC37
	.bss
	.align	2
	.set	.LANCHOR0,. + 0
	.type	static_memblk, @object
	.size	static_memblk, 2000
static_memblk:
	.zero	2000
	.ident	"GCC: (13.2.0-11ubuntu1+12) 13.2.0"
