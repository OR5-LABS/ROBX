# robx_rename.S — loop in which register names are used again while a multiply still computes
# the old value; self-checking, for build_perf.sh robx_rename.
#
# Each iteration:
#   (1) t3 = product of a mul
#   (2) t3 is read once: a true dependency
#   (3) t3 = a value that does not depend on the mul: with renaming this write does not wait
#   (4) more ALU instructions that use t3 and t4 again
# The final sum is compared with a value computed by hand.
#
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80008000
    li   s0, 0            # outer accumulator (checked at the end)
    li   s1, 0            # iteration counter
    li   s2, 300          # trip count

loop:
    # ---- long-latency producer writes t3 (multi-cycle mul) -------------------
    li   t0, 1234
    li   t1, 5
    mul  t3, t0, t1       # t3 = 6170  (multi-cycle; marks t3 busy a long time)
    # ---- ONE real RAW consumer of t3 (unavoidable true dependency) -----------
    add  s0, s0, t3       # s0 += 6170  (RAW on t3)
    # ---- WAW: overwrite t3 with a value INDEPENDENT of the mul ---------------
    #      Renaming lets it start without waiting for the mul.
    addi t3, x0, 7        # WAW on t3 (independent of the mul result)
    add  s0, s0, t3       # s0 += 7
    # ---- a run of INDEPENDENT scratch ops that keep REUSING t3/t4 (more WAW/WAR)
    addi t4, x0, 1
    addi t3, t4, 1        # t3 = 2   (WAW on t3, WAR on t4)
    addi t4, t3, 1        # t4 = 3
    addi t3, t4, 1        # t3 = 4
    addi t4, t3, 1        # t4 = 5
    add  s0, s0, t4       # s0 += 5
    # ---- iterate (trivially-predicted back edge) -----------------------------
    addi s1, s1, 1
    blt  s1, s2, loop

    # =====================================================================
    # SELF-CHECK: each iteration adds 6170 + 7 + 5 = 6182 to s0.
    #   s0 == 300 * 6182 == 1854600 == 0x001C4C88
    # =====================================================================
    li   t0, 0x001C4C88
    bne  s0, t0, fail

    # PASS
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b

fail:
    li   t0, 0x20000000
    li   t1, 2
    sw   t1, 0(t0)
2:  j    2b
