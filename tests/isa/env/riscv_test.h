// riscv_test.h -- minimal machine-mode test environment for running the
// official riscv-tests ISA suites (third_party/riscv-tests) on the Garuda SoCs.
//
// Garuda's SoCs are Harvard: instructions are fetched from IMEM at 0x0 (the
// reset PC) and data lives in DRAM (see link32.ld / link64.ld). Garuda has no
// CSR file, so this environment sets up no trap vector and uses no CSR
// instructions. The result is reported through the SoC's tohost register at
// 0x2000_0000: PASS writes 1, FAIL writes (TESTNUM << 1) | 1. The testbench
// (tb/tb_garuda_isa.sv, tb/tb_garuda64_isa.sv) watches tohost.
#ifndef _ENV_GARUDA_TEST_H
#define _ENV_GARUDA_TEST_H

#define TESTNUM gp

// ISA selectors used as bare tokens in the test bodies: no-ops here.
#define RVTEST_RV32U
#define RVTEST_RV64U
#define RVTEST_RV32M
#define RVTEST_RV64M

#define GARUDA_TOHOST 0x20000000

#define RVTEST_CODE_BEGIN                                       \
        .section .text.init;                                    \
        .align 2;                                               \
        .globl _start;                                          \
_start:                                                         \
        li x1, 0;  li x2, 0;  li x3, 0;  li x4, 0;  li x5, 0;   \
        li x6, 0;  li x7, 0;  li x8, 0;  li x9, 0;  li x10, 0;  \
        li x11, 0; li x12, 0; li x13, 0; li x14, 0; li x15, 0;  \
        li x16, 0; li x17, 0; li x18, 0; li x19, 0; li x20, 0;  \
        li x21, 0; li x22, 0; li x23, 0; li x24, 0; li x25, 0;  \
        li x26, 0; li x27, 0; li x28, 0; li x29, 0; li x30, 0;  \
        li x31, 0;

#define RVTEST_CODE_END

#define RVTEST_PASS                                             \
        li   t1, GARUDA_TOHOST;                                 \
        li   t2, 1;                                             \
        sw   t2, 0(t1);                                         \
1:      j    1b;

#define RVTEST_FAIL                                             \
        li   t1, GARUDA_TOHOST;                                 \
        slli t2, TESTNUM, 1;                                    \
        ori  t2, t2, 1;                                         \
        sw   t2, 0(t1);                                         \
1:      j    1b;

#define RVTEST_DATA_BEGIN .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END   .align 4; .global end_signature;   end_signature:

#endif
