# robx_rob.S — directed self-checking test for the ROBX ROB:
#   OUT-OF-ORDER EXECUTION + IN-ORDER COMMIT (precise state) + PRECISE TRAP.
#
# ROBX now has a REORDER BUFFER. Instructions ISSUE in program order,
# EXECUTE/COMPLETE out of order (a div finishes many cycles after younger
# single-cycle ops), but RETIRE (commit to the architectural regfile / memory)
# strictly IN PROGRAM ORDER from the ROB head. Traps are PRECISE: when an older
# instruction traps at commit, all younger ROB entries are FLUSHED and never
# commit (their already-computed results are discarded).
#
# Custom-0 (opcode 0x0B) surfaces the ROB:
#   SBSNAP rd      f3=0 : rd <- register busy bitmask
#   SBOOO  rd      f3=1 : rd <- count of OUT-OF-ORDER COMPLETIONS
#   SBBUSY rd,rs1  f3=2 : rd <- busy[rs1[4:0]]
#   SBLATE rd      f3=3 : rd <- LIVE # of ROB entries DONE-but-WAITING behind an
#                                OLDER not-done entry (younger ops that finished
#                                ahead of an in-flight div, held by in-order commit)
#   ROBOCC rd      f3=4 : rd <- current ROB occupancy
#   ROBHID rd      f3=5 : rd <- in-order commit id (committed-instruction count)
#
# The trap phase uses a memory PHASE FLAG so the flush-redirect to PC=0
# re-enters _start once and dispatches to the post-trap check (no infinite loop).
#
# Any mismatch -> `fail` (tohost=2). All pass -> tohost=1.
#
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80008000

    # ---- PHASE dispatch: if we re-entered via a precise-trap flush, the phase
    #      flag at 0x80000200 is 1; jump to the post-trap checker. Otherwise
    #      this is the cold start (flag reads 0 from zero-initialised DRAM).
    li   gp, 0x80000200
    lw   t0, 0(gp)
    li   t1, 1
    beq  t0, t1, trap_check

    # =====================================================================
    # (A) BASELINE: a mul with a dependent consumer. In-order commit means the
    #     consumer stalls until the producer RETIRES, then sees the real value.
    # =====================================================================
    li   t0, 7
    li   t1, 5
    add  t2, t0, t1        # 12
    sub  t3, t0, t1        # 2
    mul  t4, t2, t3        # 24  (multi-cycle)
    slli t4, t4, 2         # 96  (RAW on t4 -> must see 24, not stale)
    ori  t4, t4, 3         # 99
    li   t5, 99
    bne  t4, t5, fail

    # =====================================================================
    # (B) OoO-EXECUTION / IN-ORDER-COMMIT PROOF via SBLATE.  (NEGATIVE CONTROL)
    #     Launch a LONG div, then issue exactly 9 INDEPENDENT single-cycle ops.
    #     They COMPLETE in the ROB long before the div, but IN-ORDER COMMIT holds
    #     them: they are DONE-but-WAITING. SBLATE must read not 0.
    #
    #     If commit were OUT OF ORDER, those 9 would retire immediately and leave
    #     the ROB, so SBLATE would read 0 -> the bne below would TRIP. A read of
    #     9 is only possible under OoO-completion + IN-ORDER-COMMIT.
    # =====================================================================
    #     The 9 overtaking ops must be MUTUALLY INDEPENDENT (distinct dest regs,
    #     sourced from x0 immediates) — under IN-ORDER COMMIT a dependent op can
    #     only issue after its producer COMMITS, and the producer here can't
    #     commit until the div does, so a dependent chain would serialize and
    #     NOT accumulate in the ROB. Independent ops all issue+complete+wait.
    li   a0, 0x00090000
    li   a1, 3
    div  a2, a0, a1        # 0x90000/3 = 0x30000 (LONG; a2=x12)
    addi s3, x0, 10        # 9 INDEPENDENT single-cycle ops, distinct dests -----
    addi s4, x0, 11
    addi s5, x0, 12
    addi s6, x0, 13
    addi s7, x0, 14
    addi s8, x0, 15
    addi s9, x0, 16
    addi s10, x0, 17
    ori  gp, x0, 18
    # Each SBLATE shows how many finished instructions waited two clocks before its own decode.
    # Six in a row: the later ones see the nine finish behind the divide.
    .insn r 0x0B, 3, 0, t0, x0, x0
    .insn r 0x0B, 3, 0, t1, x0, x0
    .insn r 0x0B, 3, 0, t2, x0, x0
    .insn r 0x0B, 3, 0, t3, x0, x0
    .insn r 0x0B, 3, 0, t4, x0, x0
    .insn r 0x0B, 3, 0, s11, x0, x0
    li   t5, 13
    beqz s11, fail                     # commit out of order would give 0
    bltu t5, s11, fail                 # more cannot wait
    li   t5, 0x30000
    bne  a2, t5, fail                  # div quotient (RAW drains it)
    li   t5, 10
    bne  s3, t5, fail
    li   t5, 14
    bne  s7, t5, fail
    li   t5, 18
    bne  gp, t5, fail
    .insn r 0x0B, 1, 0, t2, x0, x0     # t2 <- OoO completion count (>0)
    beqz t2, fail

    # =====================================================================
    # (C) WRONG PREDICTION BEHIND A LONG DIVIDE. The branch waits for the quotient and is
    #     taken; at its first execution it is predicted not taken. The store and the additions
    #     behind it finish while the divide runs and must be thrown away.
    # =====================================================================
    li   s1, 0x80000100
    li   s2, 0xAAAAAAAA
    sw   s2, 0(s1)                     # marker <- sentinel (committed)
    lw   t1, 0(s1)
    bne  s2, t1, fail                  # sanity
    li   gp, 0x80000200               # phase-flag pointer  (pre-committed)
    li   t3, 1                         # phase-flag value    (pre-committed)
    li   t2, 0xDEADBEEF               # squashed-store value (pre-committed)

    li   t5, 55
    li   t6, 66
    li   a0, 0x000C0000
    li   a1, 3
    li   a5, 0x00040000
    div  a4, a0, a1                    # 0x40000
    beq  a4, a5, 1f                    # taken, predicted not taken
    sw   t2, 0(s1)                     # wrong path: store, additions
    addi t5, x0, 123
    addi t6, x0, 234
    addi t5, t5, 1
    j    fail
1:  li   a3, 55
    bne  t5, a3, fail                  # the old values are back
    li   a3, 66
    bne  t6, a3, fail
    lw   t1, 0(s1)
    bne  t1, s2, fail                  # the store never happened
    # =====================================================================
    # (D) PRECISE TRAP behind a long divide: everything older is complete, nothing younger
    #     happens. mtvec is 0 after reset, so the trap leads back to _start (trap_check).
    # =====================================================================
    div  a4, a0, a1
    sw   t3, 0(gp)                     # PHASE FLAG <- 1: older than the trap, happens
    ecall
    sw   t2, 0(s1)                     # younger: must not happen
    j    fail

trap_check:
    # reached once, via the guarded re-entry after the precise trap flush.
    li   s1, 0x80000100
    lw   t3, 0(s1)
    li   t4, 0xAAAAAAAA
    bne  t3, t4, fail                  # squashed store must NOT have written 0xDEADBEEF

    # =====================================================================
    # ALL CHECKS PASSED -> PASS (tohost = 1)
    # =====================================================================
pass:
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b

fail:
    li   t0, 0x20000000
    li   t1, 2
    sw   t1, 0(t0)
2:  j    2b
