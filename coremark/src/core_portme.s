	.file	"core_portme.c"
	.option nopic
	.attribute arch, "rv32i2p1_m2p0"
	.attribute unaligned_access, 0
	.attribute stack_align, 16
	.text
	.align	2
	.type	_print_uint.part.0, @function
_print_uint.part.0:
	beq	a0,zero,.L13
	addi	sp,sp,-32
	li	a4,0
	addi	a2,sp,12
	li	a1,10
	li	t1,9
.L3:
	remu	a3,a0,a1
	mv	a5,a4
	addi	a4,a4,1
	add	a7,a2,a4
	mv	a6,a0
	addi	a3,a3,48
	sb	a3,-1(a7)
	lw	zero, 0(sp)
	nop
	nop
	divu	a0,a0,a1
	bgtu	a6,t1,.L3
	add	a5,a2,a5
	li	a0,10
	li	a1,268435456
	li	a6,13
	j	.L6
.L5:
	sw	a4,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	beq	a2,a5,.L17
.L7:
	mv	a5,a3
.L6:
	lbu	a4,0(a5)
	addi	a3,a5,-1
	bne	a4,a0,.L5
	sw	a6,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	sw	a4,0(a1)
	lw	zero, 0(sp)
	nop
	nop
	bne	a2,a5,.L7
.L17:
	addi	sp,sp,32
	jr	ra
.L13:
	ret
	.size	_print_uint.part.0, .-_print_uint.part.0
	.align	2
	.globl	start_time
	.type	start_time, @function
start_time:
	li	a5,-2147450880
	lw	a4,-4(a5)
	lui	a5,%hi(_start_tick)
	sw	a4,%lo(_start_tick)(a5)
	lw	zero, 0(sp)
	nop
	nop
	ret
	.size	start_time, .-start_time
	.align	2
	.globl	stop_time
	.type	stop_time, @function
stop_time:
	li	a5,-2147450880
	lw	a4,-4(a5)
	lui	a5,%hi(_stop_tick)
	sw	a4,%lo(_stop_tick)(a5)
	lw	zero, 0(sp)
	nop
	nop
	ret
	.size	stop_time, .-stop_time
	.align	2
	.globl	get_time
	.type	get_time, @function
get_time:
	lui	a5,%hi(_stop_tick)
	lw	a0,%lo(_stop_tick)(a5)
	lui	a5,%hi(_start_tick)
	lw	a5,%lo(_start_tick)(a5)
	sub	a0,a0,a5
	ret
	.size	get_time, .-get_time
	.align	2
	.globl	time_in_secs
	.type	time_in_secs, @function
time_in_secs:
	li	a5,49999872
	addi	a5,a5,128
	divu	a0,a0,a5
	ret
	.size	time_in_secs, .-time_in_secs
	.align	2
	.globl	baremetal_start_time
	.type	baremetal_start_time, @function
baremetal_start_time:
	li	a5,-2147450880
	lw	a0,-4(a5)
	ret
	.size	baremetal_start_time, .-baremetal_start_time
	.align	2
	.globl	baremetal_stop_time
	.type	baremetal_stop_time, @function
baremetal_stop_time:
	li	a5,-2147450880
	lw	a0,-4(a5)
	ret
	.size	baremetal_stop_time, .-baremetal_stop_time
	.align	2
	.globl	align_mem
	.type	align_mem, @function
align_mem:
	addi	a0,a0,3
	andi	a0,a0,-4
	ret
	.size	align_mem, .-align_mem
	.align	2
	.globl	memset
	.type	memset, @function
memset:
	andi	a1,a1,0xff
	add	a4,a0,a2
	mv	a5,a0
	beq	a2,zero,.L31
.L27:
	addi	a5,a5,1
	sb	a1,-1(a5)
	lw	zero, 0(sp)
	nop
	nop
	bne	a4,a5,.L27
.L31:
	ret
	.size	memset, .-memset
	.align	2
	.globl	memcpy
	.type	memcpy, @function
memcpy:
	beq	a2,zero,.L33
	add	a2,a0,a2
	mv	a5,a0
.L34:
	lbu	a4,0(a1)
	addi	a5,a5,1
	addi	a1,a1,1
	sb	a4,-1(a5)
	lw	zero, 0(sp)
	nop
	nop
	bne	a2,a5,.L34
.L33:
	ret
	.size	memcpy, .-memcpy
	.section	.rodata.str1.4,"aMS",@progbits,1
	.align	2
.LC0:
	.string	"0123456789abcdef"
	.text
	.align	2
	.globl	ee_printf
	.type	ee_printf, @function
ee_printf:
	addi	sp,sp,-112
	sw	a4,96(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	ra,76(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	a1,84(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	a2,88(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	a3,92(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	a5,100(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	a6,104(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	a7,108(sp)
	lw	zero, 0(sp)
	nop
	nop
	lbu	a5,0(a0)
	addi	a4,sp,84
	sw	a4,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	beq	a5,zero,.L79
	sw	s5,52(sp)
	lw	zero, 0(sp)
	nop
	nop
	lui	s5,%hi(.L77)
	sw	s0,72(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s1,68(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s2,64(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s3,60(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s4,56(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s6,48(sp)
	lw	zero, 0(sp)
	nop
	nop
	sw	s7,44(sp)
	lw	zero, 0(sp)
	nop
	nop
	mv	s0,a0
	li	s1,1
	li	s3,37
	li	s2,9
	li	s6,108
	li	s7,32
	addi	s5,s5,%lo(.L77)
	li	s4,10
.L76:
	beq	a5,s3,.L41
	beq	a5,s4,.L98
.L75:
	li	a4,268435456
	sw	a5,0(a4)
	lw	zero, 0(sp)
	nop
	nop
.L55:
	lbu	a5,1(s0)
	mv	a0,s1
	addi	s0,s0,1
	addi	s1,s1,1
	bne	a5,zero,.L76
	lw	s0,72(sp)
	lw	ra,76(sp)
	lw	s1,68(sp)
	lw	s2,64(sp)
	lw	s3,60(sp)
	lw	s4,56(sp)
	lw	s5,52(sp)
	lw	s6,48(sp)
	lw	s7,44(sp)
	addi	sp,sp,112
	jr	ra
.L41:
	lbu	a2,1(s0)
	li	a3,0
	addi	s0,s0,1
	addi	a4,a2,-48
	andi	a5,a4,0xff
	bgtu	a5,s2,.L44
.L45:
	lbu	a2,1(s0)
	slli	a5,a3,2
	add	a5,a5,a3
	slli	a5,a5,1
	add	a3,a4,a5
	addi	a4,a2,-48
	andi	a5,a4,0xff
	addi	s0,s0,1
	bleu	a5,s2,.L45
.L44:
	beq	a2,s6,.L99
	lbu	a5,0(s0)
	beq	a5,s3,.L47
	addi	a5,a5,-88
	andi	a5,a5,0xff
	bgtu	a5,s7,.L74
	slli	a5,a5,2
	add	a5,a5,s5
	lw	a5,0(a5)
	jr	a5
	.section	.rodata
	.align	2
	.align	2
.L77:
	.word	.L49
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L54
	.word	.L61
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L61
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L74
	.word	.L52
	.word	.L74
	.word	.L66
	.word	.L74
	.word	.L74
	.word	.L49
	.text
.L74:
	li	a5,268435456
	li	a4,37
	sw	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
.L78:
	lbu	a5,0(s0)
	li	a4,10
	bne	a5,a4,.L75
.L98:
	li	a4,268435456
	li	a3,13
	sw	a3,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	j	.L75
.L99:
	lbu	a5,1(s0)
	li	a4,37
	addi	s0,s0,1
	beq	a5,a4,.L47
	addi	a5,a5,-88
	andi	a5,a5,0xff
	li	a4,32
	bgtu	a5,a4,.L48
	lui	a4,%hi(.L50)
	slli	a5,a5,2
	addi	a4,a4,%lo(.L50)
	add	a5,a5,a4
	lw	a5,0(a5)
	jr	a5
	.section	.rodata
	.align	2
	.align	2
.L50:
	.word	.L49
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L54
	.word	.L53
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L53
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L48
	.word	.L52
	.word	.L48
	.word	.L66
	.word	.L48
	.word	.L48
	.word	.L49
	.text
.L49:
	lw	a5,12(sp)
	lui	a7,%hi(.LC0)
	li	a2,0
	lw	a1,0(a5)
	addi	a5,a5,4
	sw	a5,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	addi	a0,sp,16
	addi	a7,a7,%lo(.LC0)
.L69:
	andi	a5,a1,15
	add	a5,a7,a5
	lbu	a6,0(a5)
	mv	a4,a2
	addi	a2,a2,1
	add	a5,a0,a2
	sb	a6,-1(a5)
	lw	zero, 0(sp)
	nop
	nop
	srli	a1,a1,4
	bne	a1,zero,.L69
	bge	a2,a3,.L70
	add	a2,a0,a3
	li	a4,48
.L71:
	sb	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	addi	a5,a5,1
	bne	a2,a5,.L71
	addi	a4,a3,-1
.L70:
	add	a5,a0,a4
	li	a2,10
	li	a3,268435456
	li	a1,13
	j	.L73
.L72:
	sw	a4,0(a3)
	lw	zero, 0(sp)
	nop
	nop
	addi	a4,a5,-1
	beq	a0,a5,.L55
	mv	a5,a4
.L73:
	lbu	a4,0(a5)
	bne	a4,a2,.L72
	sw	a1,0(a3)
	lw	zero, 0(sp)
	nop
	nop
	j	.L72
.L54:
	lw	a4,12(sp)
	li	a3,10
	lw	a5,0(a4)
	addi	a4,a4,4
	sw	a4,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	andi	a4,a5,0xff
	beq	a4,a3,.L100
.L56:
	andi	a5,a5,255
	li	a4,268435456
	sw	a5,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	j	.L55
.L52:
	lw	a5,12(sp)
	lw	a4,0(a5)
	addi	a5,a5,4
	sw	a5,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	lbu	a5,0(a4)
	beq	a5,zero,.L55
	li	a2,10
	li	a3,268435456
	li	a1,13
	j	.L59
.L58:
	sw	a5,0(a3)
	lw	zero, 0(sp)
	nop
	nop
	lbu	a5,0(a4)
	beq	a5,zero,.L55
.L59:
	addi	a4,a4,1
	bne	a5,a2,.L58
	sw	a1,0(a3)
	lw	zero, 0(sp)
	nop
	nop
	j	.L58
.L66:
	lw	a5,12(sp)
	lw	a0,0(a5)
	addi	a5,a5,4
	sw	a5,12(sp)
	lw	zero, 0(sp)
	nop
	nop
.L97:
	beq	a0,zero,.L101
	call	_print_uint.part.0
	j	.L55
.L47:
	li	a5,268435456
	li	a4,37
	sw	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	j	.L55
.L48:
	li	a5,268435456
	li	a4,37
	sw	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	li	a4,108
	sw	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	j	.L78
.L61:
	lw	a5,12(sp)
	lw	a0,0(a5)
	addi	a5,a5,4
	sw	a5,12(sp)
	lw	zero, 0(sp)
	nop
	nop
.L60:
	bge	a0,zero,.L97
	li	a5,268435456
	li	a4,45
	sw	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	neg	a0,a0
	call	_print_uint.part.0
	j	.L55
.L53:
	lw	a5,12(sp)
	addi	a4,a5,4
	lw	a0,0(a5)
	sw	a4,12(sp)
	lw	zero, 0(sp)
	nop
	nop
	j	.L60
.L101:
	li	a5,268435456
	li	a4,48
	sw	a4,0(a5)
	lw	zero, 0(sp)
	nop
	nop
	j	.L55
.L79:
	lw	ra,76(sp)
	li	a0,0
	addi	sp,sp,112
	jr	ra
.L100:
	li	a4,268435456
	li	a3,13
	sw	a3,0(a4)
	lw	zero, 0(sp)
	nop
	nop
	j	.L56
	.size	ee_printf, .-ee_printf
	.align	2
	.globl	portable_init
	.type	portable_init, @function
portable_init:
	li	a5,1
	sb	a5,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	ret
	.size	portable_init, .-portable_init
	.align	2
	.globl	portable_fini
	.type	portable_fini, @function
portable_fini:
	sb	zero,0(a0)
	lw	zero, 0(sp)
	nop
	nop
	ret
	.size	portable_fini, .-portable_fini
	.globl	default_num_contexts
	.globl	seed5_volatile
	.globl	seed4_volatile
	.globl	seed3_volatile
	.globl	seed2_volatile
	.globl	seed1_volatile
	.section	.sbss,"aw",@nobits
	.align	2
	.type	_stop_tick, @object
	.size	_stop_tick, 4
_stop_tick:
	.zero	4
	.type	_start_tick, @object
	.size	_start_tick, 4
_start_tick:
	.zero	4
	.type	seed5_volatile, @object
	.size	seed5_volatile, 4
seed5_volatile:
	.zero	4
	.type	seed2_volatile, @object
	.size	seed2_volatile, 4
seed2_volatile:
	.zero	4
	.type	seed1_volatile, @object
	.size	seed1_volatile, 4
seed1_volatile:
	.zero	4
	.section	.sdata,"aw"
	.align	2
	.type	default_num_contexts, @object
	.size	default_num_contexts, 4
default_num_contexts:
	.word	1
	.type	seed4_volatile, @object
	.size	seed4_volatile, 4
seed4_volatile:
	.word	10
	.type	seed3_volatile, @object
	.size	seed3_volatile, 4
seed3_volatile:
	.word	102
	.ident	"GCC: (13.2.0-11ubuntu1+12) 13.2.0"
