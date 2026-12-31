# robx_smoke.S — self-checking smoke test for ROBX (out-of-order execution, commit in
# program order). It checks, against values computed by hand:
#   (1) arithmetic, branches, loads and stores
#   (2) an instruction that needs the result of a mul or div gets the right value
#   (3) independent ALU instructions behind a slow div, and the quotient, are right
#   (4) reorder buffer instructions (custom-0, opcode 0x0B):
#         SBSNAP rd        (funct3=0): rd <- mask of the registers whose newest value is being computed
#         SBOOO  rd        (funct3=1): rd <- number of instructions that finished before an older one
#         SBBUSY rd, rs1   (funct3=2): rd <- 1 if register rs1[4:0] is in that mask, else 0
#         SBLATE rd        (funct3=3): rd <- finished instructions that wait behind an unfinished older one
#
# Any mismatch branches to `fail` (tohost=2). Only if every check holds do we
# store 1 (PASS) to tohost.
#
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80008000

    # =====================================================================
    # (1) BASELINE ARITHMETIC + a mul, with a dependent consumer.
    #     `slli` must wait for `mul`'s real result.
    # =====================================================================
    li   t0, 7
    li   t1, 5
    add  t2, t0, t1        # 12
    sub  t3, t0, t1        # 2
    mul  t4, t2, t3        # 24  (multi-cycle; marks t4 busy)
    slli t4, t4, 2         # 96  (RAW on t4: must see 24, not stale)
    ori  t4, t4, 3         # 99
    li   t5, 99
    bne  t4, t5, fail

    # =====================================================================
    # (2) OUT-OF-ORDER EXECUTION.
    #     Start a DIV (long latency). Immediately issue several INDEPENDENT
    #     single-cycle ALU ops writing OTHER registers. They can finish while the
    #     div still computes; they retire behind it.
    #     We check every independent result AND the div quotient.
    # =====================================================================
    li   a0, 1000
    li   a1, 7
    div  a2, a0, a1        # 1000 / 7 = 142  (SLOW; marks a2 busy)
    # ---- independent ALU stream (different regs; can overtake the div) ----
    li   s2, 0
    addi s2, s2, 11        # 11
    addi s2, s2, 22        # 33
    addi s2, s2, 36        # 69
    xori s3, s2, 0xF       # 69 ^ 15 = 0x45 ^ 0x0F = 0x4A = 74
    slli s4, s2, 1         # 138
    # consume a2: waits for the quotient
    li   t5, 142
    bne  a2, t5, fail      # div quotient must be exactly 142
    li   t5, 69
    bne  s2, t5, fail      # overtaking adds
    li   t5, 74
    bne  s3, t5, fail      # overtaking xor
    li   t5, 138
    bne  s4, t5, fail      # overtaking shift

    # =====================================================================
    # (3) LOAD / STORE ROUND-TRIP through DRAM @0x8000_0000.
    # =====================================================================
    li   s1, 0x80000000
    li   t0, 0xDEADBEEF
    sw   t0, 0(s1)
    lw   t1, 0(s1)
    bne  t0, t1, fail
    li   t0, 0x11223344
    sw   t0, 16(s1)
    li   t0, 0xFF
    sb   t0, 16(s1)        # low byte -> 0xFF
    lw   t1, 16(s1)        # expect 0x112233FF
    li   t2, 0x112233FF
    bne  t1, t2, fail

    # =====================================================================
    # (4) REORDER BUFFER INSTRUCTIONS.
    # =====================================================================
    # (4a) With NOTHING in flight, the busy mask must be 0 and SBBUSY(any)=0.
    #      SBSNAP a3
    fence                              # wait until nothing is in flight
    .insn r 0x0B, 0, 0, a3, x0, x0     # a3 <- busy mask (expect 0)
    bnez a3, fail
    #      SBBUSY a4, of register a2(=x12): expect 0 (a2 not busy now)
    li   a5, 12
    .insn r 0x0B, 2, 0, a4, a5, x0     # a4 <- busy[a5[4:0]=12]  (expect 0)
    bnez a4, fail

    # (4b) Launch a div, then IMMEDIATELY snapshot the busy mask. The div's
    #      destination (a2 = x12) must be marked busy while it computes.
    #      Both probes go to registers of their own and are checked after the div.
    li   a5, 12
    li   a0, 0x00030000
    li   a1, 3
    div  a2, a0, a1        # 0x30000/3 = 0x10000 (SLOW); marks a2(x12) busy
    #      capture probes RIGHT AWAY (independent rds; issue while div in flight)
    .insn r 0x0B, 0, 0, a6, x0, x0     # a6 <- busy mask; bit 12 must be set
    .insn r 0x0B, 2, 0, a7, a5, x0     # a7 <- busy[12] (expect 1 mid-div)
    #      consume a2 (RAW): waits for the quotient; must be 0x10000
    li   t5, 0x10000
    bne  a2, t5, fail
    #      now verify the captured probes (div has drained, but the CAPTURES were
    #      taken mid-div): bit 12 of the snapshot must be set, SBBUSY must be 1.
    srli t0, a6, 12
    andi t0, t0, 1
    li   t5, 1
    bne  t0, t5, fail                  # a2's busy bit was set mid-div (snapshot)
    bne  a7, t5, fail                  # SBBUSY reported busy mid-div

    # (4c) The count of out-of-order completions must not be zero: younger single-cycle
    #      instructions finished before the divs above.
    .insn r 0x0B, 1, 0, t2, x0, x0     # t2 <- count of out-of-order completions
    beqz t2, fail                      # must not be zero

    # =====================================================================
    # (5) SPECIALTY EDGE CASES (hand-computed).
    # =====================================================================
    # (5a) DIVIDE-BY-ZERO must not hang the core: the divider still
    #      completes and clears the busy bit, and RISC-V semantics apply:
    #        DIVU x/0 = 0xFFFFFFFF   REMU x/0 = x (the dividend).
    #      A dependent consumer (RAW) must eventually unstall -> proves the
    #      busy bit clears even on the zero-divisor path.
    li   a0, 0x0000ABCD
    li   a1, 0
    divu a2, a0, a1                    # a2 <- 0xFFFFFFFF (div-by-zero)
    li   t5, -1                        # 0xFFFFFFFF
    bne  a2, t5, fail                  # RAW consumer must see the -1 result
    remu a3, a0, a1                    # a3 <- 0xABCD (dividend passthrough)
    li   t5, 0x0000ABCD
    bne  a3, t5, fail

    # (5b) ZERO-REGISTER (x0) edge: SBBUSY of x0 must ALWAYS be 0 — busy[0]
    #      is always 0. Launch a div, then
    #      probe x0 (rs1=x0): must report NOT busy regardless of in-flight op.
    li   a0, 900
    li   a1, 4
    div  a2, a0, a1                    # SLOW; marks a2(x12) busy
    li   a5, 0                         # probe register index 0 (x0)
    .insn r 0x0B, 2, 0, t4, a5, x0     # t4 <- busy[0]  (must be 0, empty)
    bnez t4, fail                      # x0 is never busy -> empty-mask edge
    li   t5, 225                       # 900/4 = 225 (drain the div, RAW)
    bne  a2, t5, fail

    # (5c) TWO WRITES OF ONE REGISTER: a mul writes rd, then a younger independent
    #      instruction writes the same rd. The final value must be the younger one, also
    #      even when the product arrives later. mul t6 = 6*7 = 42; then li t6,123 must win.
    li   t0, 6
    li   t1, 7
    mul  t6, t0, t1                    # t6 busy; the product is 42
    li   t6, 123                       # younger write of the same register
    li   t5, 123
    bne  t6, t5, fail                  # final t6 must be 123, not stale 42

    # =====================================================================
    # (6) LIVE OoO-COMPLETION / IN-ORDER-COMMIT PROOF via SBLATE (custom-0 f3=3).
    #     With the REORDER BUFFER, SBLATE reads the LIVE count of ROB entries that
    #     are DONE (completed) but NOT yet committed because an OLDER entry (the
    #     in-flight div) is still not done — i.e. younger ops that finished ahead
    #     of the div in EXECUTION and are HELD by IN-ORDER COMMIT.
    #
    #     We launch a LONG div, then issue exactly 9 MUTUALLY INDEPENDENT single-
    #     cycle ops (distinct dest regs, all sourced from x0 immediates, so no RAW
    #     makes one wait for another). They finish
    #     before the div and wait in the ROB: SBLATE must not read 0.
    #
    #     NEGATIVE CONTROL: if commit were OUT OF ORDER, those 9 would retire as
    #     soon as they completed and LEAVE the ROB, so SBLATE would read 0 and the
    #     `beqz ... fail` below would branch.
    # =====================================================================
    li   a0, 0x00090000
    li   a1, 3
    div  a2, a0, a1        # 0x90000/3 = 0x30000 (LONG; a2=x12)
    # ---- exactly 9 MUTUALLY INDEPENDENT fast ops (distinct dests, x0-sourced) -
    addi s3, x0, 10
    addi s4, x0, 11
    addi s5, x0, 12
    addi s6, x0, 13
    addi s7, x0, 14
    addi s8, x0, 15
    addi s9, x0, 16
    addi s10, x0, 17
    ori  a4, x0, 18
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
    # ---- drain the div (RAW on a2): quotient must be exactly 0x30000 --------
    li   t5, 0x30000
    bne  a2, t5, fail
    # ---- verify the overtaking ops carried their correct values ------------
    li   t5, 10
    bne  s3, t5, fail
    li   t5, 14
    bne  s7, t5, fail
    li   t5, 18
    bne  a4, t5, fail

    # =====================================================================
    # ALL CHECKS PASSED -> PASS (tohost = 1)
    # =====================================================================
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b

fail:
    li   t0, 0x20000000
    li   t1, 2
    sw   t1, 0(t0)
2:  j    2b
