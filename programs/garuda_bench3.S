# garuda_bench3.S — isolates the branch-prediction win on an OoO core where the
# TRUE bottleneck is long-latency (MDU) throughput and branches sit BETWEEN the
# long-latency ops.
#
# Pattern per iteration: several INDEPENDENT divides, each immediately followed
# by a conditional branch that DEPENDS on that divide's result. Without a
# predictor, branch[i] freezes the front-end until div[i] commits, so div[i+1]
# cannot even ISSUE until then -> the divides fully serialize with a branch-
# resolution gap between them. With the predictor, branch[i] issues
# speculatively so div[i+1] issues into the MDU pipeline immediately -> the
# front-end runs ahead and the divides issue back-to-back (MDU-bound, no branch
# gap). Divides target DIFFERENT registers so they are mutually independent.
#
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80008000
    li   s0, 0
    li   s1, 1500          # trip count
    li   a0, 0

loop:
    # div #1 + dependent branch
    li   t0, 900
    li   t1, 4
    div  s2, t0, t1        # s2 = 225 (SLOW; marks s2 busy)
    li   t2, 225
    bne  s2, t2, bad       # depends on s2 (busy) -> stall/speculate
    # div #2 + dependent branch (independent of div #1)
    li   t3, 1000
    li   t4, 8
    div  s3, t3, t4        # s3 = 125
    li   t5, 125
    bne  s3, t5, bad
    # div #3 + dependent branch
    li   t0, 686
    li   t1, 7
    div  s4, t0, t1        # s4 = 98
    li   t2, 98
    bne  s4, t2, bad
    # div #4 + dependent branch
    li   t3, 484
    li   t4, 4
    div  s5, t3, t4        # s5 = 121
    li   t5, 121
    bne  s5, t5, bad

    add  a0, a0, s2
    addi s0, s0, 1
    blt  s0, s1, loop

    # PASS
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b

bad:
    li   t0, 0x20000000
    li   t1, 2
    sw   t1, 0(t0)
2:  j    2b
