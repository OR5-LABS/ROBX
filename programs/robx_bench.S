# robx_bench.S — loop of multiplies, divides and branches; build_perf.sh prints its cycles.
#
# Structure: two nested loops with several strongly biased conditional branches whose operands
# come from a mul or a div just before them.
#
# The inner loop body:
#   * a mul and a div, each feeding a branch condition
#   * a run of independent ALU instructions
#   * a backward branch that is taken 39 of 40 times
# The outer loop repeats the whole thing.
#
# Ends with a store of 1 to tohost (PASS) so the same TB terminates on it.
#
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80008000
    li   s0, 0            # outer counter
    li   s1, 200          # outer trip count

outer:
    li   t0, 0            # inner counter
    li   t1, 40           # inner trip count
    li   a0, 0            # accumulator

inner:
    # ---- long-latency producer feeding a branch condition ----
    li   a1, 1000
    li   a2, 7
    mul  a3, a1, a2       # a3 = 7000 (multi-cycle; marks a3 busy)
    # branch whose operand (a3) is still being computed: fetch goes on as predicted
    li   a4, 7000
    bne  a3, a4, skip1    # never taken (a3 == 7000), operand comes from the mul
    addi a0, a0, 1
skip1:
    # ---- a divide feeding another branch ----
    li   a5, 900
    li   a6, 4
    div  a7, a5, a6       # a7 = 225 (SLOW; marks a7 busy)
    li   t2, 225
    beq  a7, t2, cont1    # taken (a7==225), operand comes from the div
    addi a0, a0, 100      # skipped
cont1:
    # ---- independent ALU stream (fills OoO window regardless) ----
    addi t3, t0, 1
    addi t4, t0, 2
    addi t5, t0, 3
    xor  t6, t3, t4
    add  a0, a0, t6

    # ---- inner loop back-edge (very biased: taken 39/40) ----
    addi t0, t0, 1
    blt  t0, t1, inner    # backward, highly biased taken

    # ---- outer loop back-edge ----
    addi s0, s0, 1
    blt  s0, s1, outer

    # PASS
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b
