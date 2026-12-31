# robx_target_list.S - fills the list of predicted targets of the fetch (tb/tb_robx_target_list.sv).
# Blocks with a single 16-bit branch that is mostly taken, behind a slow divide: one halfword and one
# target for each block. The branches follow random numbers; -DSEED=<n> gives other ones.
    .section .text.init, "ax"
    .globl _start
_start:
    .option norelax
    li   s1, SEED
    li   t0, 1500
    li   t1, 7
    li   s0, 0
1:
    .irp r, a0, a1, a2, a3, a4, a5
    slli t2, s1, 13
    xor  s1, s1, t2
    srli t2, s1, 17
    xor  s1, s1, t2
    slli t2, s1, 5
    xor  s1, s1, t2
    andi \r, s1, 7
    seqz \r, \r                   # 1 in one case of eight, else 0
    .endr
    div  t3, s1, t1
    div  t3, t3, t1
    sltu t3, s0, t3
    beq  t3, s0, 2f               # waits for the divides
2:  j    7f
    .option rvc
    .macro BLK r, kind
    .balign 8
    c.nop
8:  c.beqz \r, 8f
    .if \kind == 0
    c.j  8f
    .else
    c.nop
    c.nop
    c.j  8f
    .endif
    .endm
    .balign 8
7:  .rept 4
    BLK a0, 0
    BLK a1, 1
    BLK a2, 1
    BLK a3, 0
    BLK a4, 1
    BLK a5, 1
    .endr
    .balign 8
    c.nop
8:
    .option norvc
    addi t0, t0, -1
    beqz t0, 5f
    j    1b
5:  li   a0, 1
    li   t0, 0x20000000
    sw   a0, 0(t0)
3:  j    3b
