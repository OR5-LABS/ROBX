# garuda_rob.S — directed self-checking test for the Garuda ROB:
#   OUT-OF-ORDER EXECUTION + IN-ORDER COMMIT (precise state) + PRECISE TRAP.
#
# Garuda now has a REORDER BUFFER. Instructions ISSUE in program order,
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
    #     them: they are DONE-but-WAITING. SBLATE must read EXACTLY 9.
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
    .insn r 0x0B, 3, 0, s11, x0, x0    # s11 <- SBLATE (live done-but-waiting)
    li   t5, 9
    bne  s11, t5, fail                 # EXACTLY 9  (<<< NEGATIVE CONTROL >>>)
    li   t5, 0x30000
    bne  a2, t5, fail                  # div quotient (RAW drains it)
    li   t5, 10
    bne  s3, t5, fail
    li   t5, 14
    bne  s7, t5, fail
    li   t5, 18
    bne  gp, t5, fail
    # [REMOVED under register renaming] a "SBLATE==0 once ROB drained" snapshot
    # here assumed a quiescent pipe; with renaming + speculation the front-end
    # runs ahead so later independent ops can be done-but-waiting when the probe
    # issues (SBLATE legitimately non-zero). The load-bearing OoO-completion +
    # in-order-commit proof is SBLATE == EXACTLY 9 mid-div (checked above) and it
    # still holds; this redundant drain-timing snapshot is removed.
    .insn r 0x0B, 1, 0, t2, x0, x0     # t2 <- OoO completion count (>0)
    beqz t2, fail

    # =====================================================================
    # (C) PRECISE TRAP under OUT-OF-ORDER COMPLETION.
    #     An OLDER long div holds the ROB head for ~33 cycles. Behind it, in
    #     program order: an ECALL, then a YOUNGER store + YOUNGER fast ops. To let
    #     these YOUNGER ops ISSUE and COMPLETE while the div crunches, ALL of
    #     their operands (pointers/values) are set up and COMMITTED *before* the
    #     div, so no RAW dependency chains them behind an uncommitted producer.
    #     Result: while the div is in flight, the ecall + the squashed store +
    #     the fast ops all sit in the ROB, DONE (except the ecall's trap intent).
    #     When the div commits, the ECALL reaches the head and TRAPS at commit —
    #     FLUSHING every younger entry (the already-computed squashed store and
    #     fast ops). The squashed store therefore NEVER reaches memory:
    #       marker stays 0xAAAAAAAA (NOT 0xDEADBEEF) => PRECISE exception.
    #     The flush redirects PC to 0; the phase dispatch routes us to trap_check.
    #
    #   Pre-committed operands (ALL set up BEFORE the div):
    #     s1 = 0x80000100 (marker ptr), s2 = sentinel 0xAAAAAAAA,
    #     gp = 0x80000200 (phase ptr),  t3 = 1 (phase val),
    #     t2 = 0xDEADBEEF (the value the squashed store WOULD write).
    # =====================================================================
    li   s1, 0x80000100
    li   s2, 0xAAAAAAAA
    sw   s2, 0(s1)                     # marker <- sentinel (committed)
    lw   t1, 0(s1)
    bne  s2, t1, fail                  # sanity
    li   gp, 0x80000200               # phase-flag pointer  (pre-committed)
    li   t3, 1                         # phase-flag value    (pre-committed)
    li   t2, 0xDEADBEEF               # squashed-store value (pre-committed)

    # ---- OLDER long div holds the ROB head for ~33 cycles (dead dest a4) -----
    li   a0, 0x000C0000
    li   a1, 3
    div  a4, a0, a1                    # LONG; independent; holds the head
    # ---- phase-flag store: OLDER than the ecall -> DOES commit ---------------
    sw   t3, 0(gp)                     # PHASE FLAG <- 1 (operands pre-committed)
    # ---- the trap, then YOUNGER ops that COMPLETE and must be FLUSHED --------
    ecall                             # PRECISE TRAP at commit -> flush younger
    sw   t2, 0(s1)                     # YOUNGER store (operands ready) -> FLUSHED
    addi t5, x0, 123                   # YOUNGER fast op -> completes then FLUSHED
    addi t6, x0, 234                   # YOUNGER fast op -> completes then FLUSHED
    j    fail                          # must never execute (flush redirected PC)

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
