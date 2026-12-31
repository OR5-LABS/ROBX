# robx_predict.S - branches that the tagged predictor tables learn and the 2-bit counters do not.
#
# The program checks its own results; tb/tb_robx_predict.sv counts how the fetch corrected
# itself. A branch stands in the first word of a fetch block, a call or a return in the second,
# so a correction to "taken" must also undo what the return stack did for the second word.
# Another branch ends, as a 16-bit instruction, in the upper half of the first word.
# The branches follow a pattern of 24 bits, repeated 60 times. Four versions: 32-bit and 16-bit
# instructions, each without and with a random branch in the loop. The random branch is often
# predicted wrongly, so corrections by the core and by the tables meet.
#
# tohost: 1 = right, 2 to 5 = wrong result in that version, 6 = not all versions have run.
    .equ ROUNDS, 60
    .equ PATTERN, 0x5E3A96        # 13 of 24 bits set
    .equ ONES, 13

    .macro VERSION code, random
    li   s0, ROUNDS
    li   s1, 0x1D872B41           # random numbers (xorshift)
    li   s3, 0                    # counted by calls
    li   s4, 0                    # counted by the random branch
    li   s5, 0                    # counted behind the early return
    li   s6, 0                    # what s4 must be, without a branch
    li   s7, 0                    # counted by the code behind the branch in the upper half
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
    beqz a0, 12f                  # first word: the pattern
    jal  ra, 20f                  # second word: a call
12: .balign 8
    nop
    beqz a0, 14f                  # 16-bit version: upper half of the first word
    addi s7, s7, 1
    addi s7, s7, 2
    addi s7, s7, 4                # 16-bit version: the next block
    addi s7, s7, 8
14:
    .if \random
    andi t3, s1, 1
    seqz t4, t3
    add  s6, s6, t4
    bnez t3, 13f                  # as good as random
    addi s4, s4, 1
13:
    .endif
    jal  ra, 21f
    addi t0, t0, -1
    bnez t0, 11b
    addi s0, s0, -1
    bnez s0, 10b
    li   a0, \code
    li   t0, ROUNDS * ONES
    bne  s3, t0, fail
    bne  s5, t0, fail
    bne  s4, s6, fail
    li   t0, ROUNDS * ONES * 15
    bne  s7, t0, fail
    add  s8, s8, a0
    j    30f

    .balign 8
20: addi s3, s3, 1                # leaf that is called for a set bit
    ret
    .balign 8
21: bnez a0, 22f                  # first word: the pattern again
    ret                           # second word: a return
    .balign 4
22: mv   a5, ra                   # a call inside the call, to use the return stack at once
    jal  ra, 23f
    mv   ra, a5
    ret
23: addi s5, s5, 1
    ret
    .balign 8
30:
    .endm

    .section .text.init, "ax"
    .option norelax               # the assembler places every branch, not the linker
    .option norvc
    .globl _start
_start:
    li   sp, 0x80008000
    li   s8, 0                    # sum of the numbers of the versions that were right
    VERSION 2, 0
    VERSION 3, 1
    .option rvc
    VERSION 4, 0
    VERSION 5, 1
    li   a0, 6
    li   t0, 2 + 3 + 4 + 5
    bne  s8, t0, fail
    li   a0, 1
fail:
    li   t0, 0x20000000
    sw   a0, 0(t0)
1:  j    1b
