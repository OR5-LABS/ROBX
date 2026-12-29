# Programmable counters: exact numbers of retired instructions, branches, taken branches, loads and
# stores, also when two of a kind retire in one cycle and when some behind a wrong branch are thrown away.
    .include "common.inc"
    .option norvc
    .section .text.init, "ax"
    .globl _start
    .macro CHECK csr, want, code
    csrr t0, \csr
    li   t1, \want
    li   a0, \code
    bne  t0, t1, 9f
    .endm
_start:
    li   s1, 0x80000100
    li   s2, 3
    li   t0, 3                      # branches
    csrw mhpmevent3, t0
    li   t0, 4                      # taken branches
    csrw mhpmevent4, t0
    li   t0, 5                      # loads
    csrw mhpmevent5, t0
    li   t0, 6                      # stores
    csrw mhpmevent6, t0
    csrw mhpmcounter3, x0
    csrw mhpmcounter4, x0
    csrw mhpmcounter5, x0
    csrw mhpmcounter6, x0
    li   s0, 20
1:  sw   s0, 0(s1)
    sw   s0, 4(s1)
    lw   t2, 0(s1)
    lw   t3, 4(s1)
    div  t4, t2, s2
    andi t4, t4, 1
    beqz t4, 2f                     # taken for even quotients
    lw   t5, 8(s1)
    beq  x0, x0, 2f                 # taken
    sw   x0, 12(s1)                 # never
2:  bne  x0, x0, 9f                 # not taken
    bne  x0, x0, 9f
    addi s0, s0, -1
    bnez s0, 1b                     # taken 19 times
    # s0 / 3 is odd for 3, 4, 5, 9, 10, 11, 15, 16, 17: 9 of 20 rounds
    CHECK mhpmcounter3, 89, 2       # 20 * 4 + 9
    CHECK mhpmcounter4, 39, 3       # 11 + 9 + 19
    CHECK mhpmcounter5, 49, 4       # 40 + 9
    CHECK mhpmcounter6, 40, 5
    # instructions: the write to the counter does not count itself
    li   t0, 2                      # retired instructions
    csrw mhpmevent3, t0
    csrw mhpmcounter3, x0
    li   t2, 1
    li   t3, 2
    add  t4, t2, t3
    mul  t5, t2, t3
    div  t6, t3, t2
    nop
    nop
    CHECK mhpmcounter3, 7, 6
    li   a0, 1
9:  PASS_FAIL
