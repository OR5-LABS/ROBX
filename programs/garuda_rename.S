# garuda_rename.S — directed microbenchmark isolating REGISTER RENAMING's win:
# removal of the WAW / WAR FALSE dependency that the pre-rename scoreboard
# serialized on.
#
# CONSTRUCTION (the key is a long-latency producer FEEDING a reused name):
#   Each iteration does:
#     (1) t3 = a_long_mul                 # a multi-cycle producer writes t3
#     (2) ... consume t3 once (RAW) ...   # real dependency (unavoidable)
#     (3) t3 = <independent single-cycle> # WAW: OVERWRITE t3 with a value that
#                                         #      does NOT depend on the mul
#     (4) a run of INDEPENDENT ALU ops that also reuse t3/t4 as scratch (more WAW)
#
#   PRE-RENAME scoreboard: busy[t3] is set from the mul's ISSUE until its COMMIT.
#   The step-(3) write to t3 hits dst_hazard=busy[t3] and STALLS in decode until
#   the mul commits — even though its value is totally independent of the mul.
#   Every later scratch reuse of t3/t4 serializes the same way. The front-end
#   crawls at the mul's latency per iteration.
#
#   WITH RENAMING: step (3) renames t3 to a fresh ROB slot and issues immediately
#   (no WAW stall); the independent ALU run flows into the OoO window while the
#   mul is still crunching. Same architectural result, far fewer cycles.
#
# This program is SELF-CHECKING (verifies the final accumulator against a hand-
# computed value) AND is run under tb_garuda_perf to measure the cycle delta.
#
# NEGATIVE CONTROL for the perf claim: run the SAME hex on the pre-rename
# (green) core vs. the rename core. The rename core must retire the SAME
# instruction count with STRICTLY FEWER cycles; if renaming did nothing the two
# cycle counts would be equal. (Also runnable with -DGARUDA_BPRED_OFF to show the
# win is from renaming, not the branch predictor: the back-edge here is trivially
# predicted either way.)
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
    #      Pre-rename this stalls on busy[t3] until the mul commits. Rename issues
    #      it immediately behind the mul.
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
