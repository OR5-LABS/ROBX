# robx_halt_predict.S - branches that the tagged predictor tables correct, to be halted at random moments.
# (tb: tb_robx_halt_predict.sv). Every round has an atomic increment, a multiply, a divide, a
# misaligned store and load and a trap, so that a lost or a repeated instruction changes a sum.
# A branch with a pattern of 24 steps stands in the first word of a fetch block, a call or a return
# in the second. 32-bit code, then 16-bit code. tohost: 1 = right, else the number of the check.
    .equ ROUNDS, 12
    .equ PATTERN, 0x5E3A96
    .equ ONES, 13
    .equ STEPS, ROUNDS * 24

    .macro VERSION code
    li   s0, ROUNDS
    li   s1, 0x1D872B41
    li   s3, 0
    li   s4, 0
    li   s5, 0
    li   s6, 0
    li   s7, 0
    li   s8, 0
    li   s9, 0
    li   s10, 0
    li   s11, 3
    li   a4, 1
    li   a3, 0x80000100
    sw   x0, 0(a3)
10: li   t1, PATTERN
    li   t0, 24
11: andi a0, t1, 1
    srli t1, t1, 1
    slli t2, s1, 13
    xor  s1, s1, t2
    srli t2, s1, 17
    xor  s1, s1, t2
    slli t2, s1, 5
    xor  s1, s1, t2
    .balign 8
    beqz a0, 12f                  # first word: the pattern; second word: a call
    jal  ra, 20f
12: amoadd.w x0, a4, (a3)
    .balign 8
    nop
    beqz a0, 14f                  # 16-bit code: upper half of the first word
    addi s7, s7, 1
    addi s7, s7, 2
    addi s7, s7, 4
    addi s7, s7, 8
14: andi t3, s1, 1
    seqz t4, t3
    add  s6, s6, t4
    bnez t3, 13f                  # as good as random
    addi s4, s4, 1
13: jal  ra, 21f
    mul  t3, s11, t0
    divu t4, t3, s11
    add  s8, s8, t4               # 24 + ... + 1 in every round
    sw   t3, 6(a3)
    lw   t4, 6(a3)
    add  s9, s9, t4               # three times that
    bnez a0, 15f                  # the pattern once more: a trap on one side
    ecall
15: addi t0, t0, -1
    bnez t0, 11b
    addi s0, s0, -1
    bnez s0, 10b
    li   a0, \code
    li   t0, ROUNDS * ONES
    bne  s3, t0, fail
    addi a0, a0, 1
    bne  s5, t0, fail
    addi a0, a0, 1
    bne  s4, s6, fail
    addi a0, a0, 1
    li   t0, ROUNDS * ONES * 15
    bne  s7, t0, fail
    addi a0, a0, 1
    li   t0, ROUNDS * 300
    bne  s8, t0, fail
    addi a0, a0, 1
    li   t0, ROUNDS * 900
    bne  s9, t0, fail
    addi a0, a0, 1
    li   t0, STEPS - ROUNDS * ONES
    bne  s10, t0, fail
    addi a0, a0, 1
    lw   t1, 0(a3)
    li   t0, STEPS
    bne  t1, t0, fail
    j    30f
    .balign 8
20: addi s3, s3, 1
    ret
    .balign 8
21: bnez a0, 22f                  # first word: the pattern; second word: a return
    ret
    .balign 4
22: mv   a5, ra
    jal  ra, 23f
    mv   ra, a5
    ret
23: addi s5, s5, 1
    ret
    .balign 8
30:
    .endm

    .section .text.init, "ax"
    .globl _start
_start:
    .option norelax
    .option norvc
    la   t0, handler
    csrw mtvec, t0
    VERSION 10
    .option rvc
    VERSION 20
    li   a0, 1
fail:
    li   t0, 0x20000000
    sw   a0, 0(t0)
1:  j    1b
    .option norvc
    .balign 4
handler:                          # ecall is a 32-bit instruction
    addi s10, s10, 1
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    mret
