# garuda_bench2.S — branch-heavy benchmark isolating the BRANCH-PREDICTION win.
#
# Each inner iteration:
#   * ONE mul feeding a branch condition (the long-latency producer that makes
#     the branch's operand busy -> without prediction the front-end FREEZES here)
#   * a LONG run of MUTUALLY-INDEPENDENT ALU ops (no MDU) that can fill the OoO
#     window and RETIRE while the mul is still crunching — this is the work the
#     predictor lets flow past the stalled branch.
#   * a highly-biased conditional branch on the mul result.
# The independent ALU work per iteration (>> mul latency) means: WITHOUT the
# predictor the front-end stalls on the branch and the ALU work cannot start
# until the mul commits; WITH the predictor the branch issues speculatively and
# the ALU work overlaps the mul latency.
#
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80008000
    li   s0, 0
    li   s1, 4000          # outer trip count
    li   a0, 0             # accumulator (kept live)

outer:
    # ---- long-latency producer feeding a branch condition ----
    li   a1, 123
    li   a2, 45
    mul  a3, a1, a2        # a3 = 5535 (multi-cycle; marks a3 busy)
    li   a4, 5535
    bne  a3, a4, skip      # never taken; operand a3 busy => predictor speculates
skip:
    # ---- long run of INDEPENDENT single-cycle ALU ops (fill OoO window) ----
    addi t0, s0, 1
    addi t1, s0, 2
    addi t2, s0, 3
    addi t3, s0, 4
    xor  t4, t0, t1
    xor  t5, t2, t3
    or   t6, t4, t5
    and  a5, t4, t5
    add  a6, t6, a5
    sub  a7, t6, a5
    add  a0, a0, a6
    add  a0, a0, a7
    xor  a0, a0, t0
    xor  a0, a0, t1
    add  a0, a0, t2
    add  a0, a0, t3

    # ---- outer loop back-edge (biased taken) ----
    addi s0, s0, 1
    blt  s0, s1, outer

    # PASS
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b
