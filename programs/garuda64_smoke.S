# ============================================================================
# garuda64_smoke.S — directed RV64IM smoke for garuda64_core (XLEN=64).
#
# Verifies 64-bit arithmetic, the RV64 *W word ops (sign-extension of a 32-bit
# result into 64 bits), 64-bit shifts (shamt up to 63), LD/SD/LWU/LW, and the
# 64-bit M-extension word ops (MULW/DIVW/DIVUW/REMW/REMUW). Each check compares a
# computed value against a hand-computed expected constant; a mismatch stores the
# test id to tohost (FAIL). Passing all checks stores 1 to tohost (PASS).
#
# Build: rv64im, lp64. tohost @ 0x2000_0000, DRAM @ 0x8000_0000.
# ============================================================================
    .section .text.init
    .globl _start

# t0 = tohost address; a failing check writes the test id and halts.
# CHECK(reg, imm_expected_in_a7, id): compare reg to a7, branch to fail if !=.
.macro FAIL id
    li   a0, \id
    sd   a0, 0(t0)
1:  j    1b
.endm

_start:
    li   t0, 0x20000000        # tohost MMIO
    li   sp, 0x80004000        # stack / scratch in DRAM

    # ------------------------------------------------------------------ #1
    # 64-bit addition that overflows 32 bits.
    #   0x0000_0001_0000_0000 + 0x0000_0000_0000_0001 = 0x0000_0001_0000_0001
    li   t1, 0x100000000
    addi t1, t1, 1
    li   t2, 0x100000001
    bne  t1, t2, fail1

    # ------------------------------------------------------------------ #2
    # 64-bit logical shift left by 40 (needs 6-bit shamt).
    #   1 << 40 = 0x0000_0100_0000_0000
    li   t1, 1
    slli t1, t1, 40
    li   t2, 0x10000000000
    bne  t1, t2, fail2

    # ------------------------------------------------------------------ #3
    # 64-bit arithmetic shift right preserving sign across the full word.
    #   0x8000_0000_0000_0000 >>a 4 = 0xF800_0000_0000_0000
    li   t1, 1
    slli t1, t1, 63            # t1 = 0x8000_0000_0000_0000
    srai t1, t1, 4
    li   t2, 0xF800000000000000
    bne  t1, t2, fail3

    # ------------------------------------------------------------------ #4
    # ADDW sign-extends a 32-bit sum into 64 bits.
    #   0x7FFF_FFFF + 1 = 0x8000_0000 (as 32b) -> sext -> 0xFFFF_FFFF_8000_0000
    li   t1, 0x7FFFFFFF
    li   t3, 1
    addw t1, t1, t3
    li   t2, 0xFFFFFFFF80000000
    bne  t1, t2, fail4

    # ------------------------------------------------------------------ #5
    # ADDIW ignores high bits and sign-extends the 32-bit result.
    #   a=0x0000_0001_FFFF_FFFF; addiw a, 1 -> low32 (0xFFFF_FFFF)+1 = 0 -> 0
    li   t1, 0x1FFFFFFFF
    addiw t1, t1, 1
    li   t2, 0
    bne  t1, t2, fail5

    # ------------------------------------------------------------------ #6
    # SUBW sign-extends: 0 - 1 (32b) = 0xFFFF_FFFF -> sext -> -1 (0xFFFF..FF)
    li   t1, 0
    li   t3, 1
    subw t1, t1, t3
    li   t2, -1
    bne  t1, t2, fail6

    # ------------------------------------------------------------------ #7
    # SLLW: shift by low 5 bits only, 32-bit result sign-extended.
    #   1 <<w 31 = 0x8000_0000 (32b) -> sext -> 0xFFFF_FFFF_8000_0000
    li   t1, 1
    li   t3, 31
    sllw t1, t1, t3
    li   t2, 0xFFFFFFFF80000000
    bne  t1, t2, fail7

    # ------------------------------------------------------------------ #8
    # SLLIW shamt is 5-bit: shifting by 33 would be illegal; use 20.
    #   0x00000FFF <<w 20 = 0xFFF0_0000 (32b) -> sext -> 0xFFFF_FFFF_FFF0_0000
    li   t1, 0xFFF
    slliw t1, t1, 20
    li   t2, 0xFFFFFFFFFFF00000
    bne  t1, t2, fail8

    # ------------------------------------------------------------------ #9
    # SRLW / SRAW operate on low 32 bits.
    #   SRAW of 0xFFFF_FFFF_8000_0000 by 4: low32 = 0x8000_0000, >>a4 (32b) =
    #   0xF800_0000 -> sext -> 0xFFFF_FFFF_F800_0000
    li   t1, 0xFFFFFFFF80000000
    li   t3, 4
    sraw t1, t1, t3
    li   t2, 0xFFFFFFFFF8000000
    bne  t1, t2, fail9
    #   SRLW of same low32 by 4: 0x8000_0000 >>4 = 0x0800_0000 -> sext = +0x0800_0000
    li   t1, 0xFFFFFFFF80000000
    srlw t1, t1, t3
    li   t2, 0x08000000
    bne  t1, t2, fail9

    # ------------------------------------------------------------------ #10
    # SD then LD round-trips a full 64-bit value.
    li   t1, 0x0123456789ABCDEF
    sd   t1, 0(sp)
    ld   t2, 0(sp)
    bne  t1, t2, fail10

    # ------------------------------------------------------------------ #11
    # SD then LWU (zero-extend the low 32) and LW (sign-extend the low 32).
    #   stored low32 = 0x89ABCDEF (high bit set)
    li   t1, 0x0123456789ABCDEF
    sd   t1, 8(sp)
    lwu  t2, 8(sp)                    # zero-extend
    li   t3, 0x0000000089ABCDEF
    bne  t2, t3, fail11
    lw   t2, 8(sp)                    # sign-extend
    li   t3, 0xFFFFFFFF89ABCDEF
    bne  t2, t3, fail11

    # ------------------------------------------------------------------ #12
    # 64-bit MUL (full-width). 0x1_0000_0000 * 3 = 0x3_0000_0000
    li   t1, 0x100000000
    li   t3, 3
    mul  t1, t1, t3
    li   t2, 0x300000000
    bne  t1, t2, fail12

    # ------------------------------------------------------------------ #13
    # MULH: high 64 bits of signed 64x64.
    #   (1<<62) * (1<<62) = 1<<124 ; high64 = 1<<60 = 0x1000_0000_0000_0000
    li   t1, 1
    slli t1, t1, 62
    mv   t3, t1
    mulh t4, t1, t3
    li   t2, 0x1000000000000000
    bne  t4, t2, fail13

    # ------------------------------------------------------------------ #14
    # MULW: 32-bit product sign-extended.
    #   0x0001_0000 * 0x0001_0000 = 0x1_0000_0000; low32 = 0 -> sext = 0
    li   t1, 0x10000
    li   t3, 0x10000
    mulw t4, t1, t3
    li   t2, 0
    bne  t4, t2, fail14
    #   0xFFFF * 0xFFFF = 0xFFFE_0001; bit31 set -> sext -> 0xFFFF_FFFF_FFFE_0001
    li   t1, 0xFFFF
    li   t3, 0xFFFF
    mulw t4, t1, t3
    li   t2, 0xFFFFFFFFFFFE0001
    bne  t4, t2, fail14

    # ------------------------------------------------------------------ #15
    # 64-bit DIV / REM (signed).  -1000 / 7 = -142, rem = -6
    li   t1, -1000
    li   t3, 7
    div  t4, t1, t3
    li   t2, -142
    bne  t4, t2, fail15
    rem  t5, t1, t3
    li   t2, -6
    bne  t5, t2, fail15

    # ------------------------------------------------------------------ #16
    # 64-bit DIVU: large value that needs the full 64-bit divider.
    #   0x8000_0000_0000_0000 / 2 = 0x4000_0000_0000_0000
    li   t1, 1
    slli t1, t1, 63
    li   t3, 2
    divu t4, t1, t3
    li   t2, 0x4000000000000000
    bne  t4, t2, fail16

    # ------------------------------------------------------------------ #17
    # DIVW / REMW: operate on low 32 bits, sign-extend.
    #   (-7)w / 2 = -3 ; remw = -1
    li   t1, -7
    li   t3, 2
    divw t4, t1, t3
    li   t2, -3
    bne  t4, t2, fail17
    remw t5, t1, t3
    li   t2, -1
    bne  t5, t2, fail17

    # ------------------------------------------------------------------ #18
    # DIVUW / REMUW: unsigned 32-bit, sign-extend the 32-bit result.
    #   0xFFFF_FFFF /u 2 = 0x7FFF_FFFF (bit31=0 -> +0x7FFF_FFFF)
    li   t1, 0xFFFFFFFF
    li   t3, 2
    divuw t4, t1, t3
    li   t2, 0x7FFFFFFF
    bne  t4, t2, fail18
    remuw t5, t1, t3
    li   t2, 1
    bne  t5, t2, fail18

    # ------------------------------------------------------------------ #19
    # OoO scoreboard exercise: a long 64-bit divide overtaken by younger adds.
    # div (multi-cycle) into t4; independent adds retire ahead of it. Then read
    # the SBLATE custom insn to prove younger ops overtook the in-flight div.
    li   t1, 1
    slli t1, t1, 60          # big dividend
    li   t3, 3
    div  t4, t1, t3          # long multi-cycle op -> t4 busy
    # younger independent ops (different regs) issue & retire while div crunches
    addi s1, zero, 1
    addi s2, zero, 2
    addi s3, zero, 3
    # SBLATE (custom-0, funct3=011) -> live overtake count into s4
    .insn r 0x0B, 0x3, 0x00, s4, zero, zero
    # by now the div may have finished; just require the result is correct.
    # (1<<60)/3 = 0x0555_5555_5555_5555
    li   t2, 0x0555555555555555
    bne  t4, t2, fail19
    # require at least one OoO overtake happened during the div window
    beqz s4, fail19

    # ------------------------------------------------------------------ ALL PASS
    li   a0, 1
    sd   a0, 0(t0)
done:
    j    done

fail1:  FAIL 1
fail2:  FAIL 2
fail3:  FAIL 3
fail4:  FAIL 4
fail5:  FAIL 5
fail6:  FAIL 6
fail7:  FAIL 7
fail8:  FAIL 8
fail9:  FAIL 9
fail10: FAIL 10
fail11: FAIL 11
fail12: FAIL 12
fail13: FAIL 13
fail14: FAIL 14
fail15: FAIL 15
fail16: FAIL 16
fail17: FAIL 17
fail18: FAIL 18
fail19: FAIL 19
