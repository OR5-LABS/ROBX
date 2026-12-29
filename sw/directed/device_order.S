# Devices see every access once and in program order (IO_REGION):
#   a load right after a store to the same device register gets the device's answer, not the
#   stored value; a load of another register sees the store; a load on the wrong path or behind
#   a branch that is still open never reaches the device.
    .include "common.inc"
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    li   s0, 0x20000020
    li   s1, 0x80000100
    li   s2, 50                     # rounds
1:  sw   s2, 0(s0)
    lw   t0, 0(s0)                  # inverse
    not  t0, t0
    li   a0, 2
    bne  t0, s2, 9f                 # 2: the stored value came back
    slli t1, s2, 4
    sw   t1, 0(s1)                  # memory stores around it
    sw   t1, 0(s0)
    lw   t2, 8(s0)                  # another register of the device
    lw   t3, 0(s1)
    li   a0, 3
    bne  t2, t1, 9f                 # 3: the load overtook the store
    li   a0, 4
    bne  t3, t1, 9f                 # 4: memory store
    addi s2, s2, -1
    bnez s2, 1b
    # a read that counts: behind a branch that waits for a divide and is predicted wrongly
    li   s3, 40
    li   s4, 0                      # reads that really happened
    li   s5, 7
2:  andi t0, s3, 3
    addi t1, t0, 1000
    div  t2, t1, s5
    rem  t3, t1, s5
    beqz t3, 3f                     # depends on the divide, taken now and then
    andi t4, t2, 1
    bnez t4, 4f
    lw   t5, 4(s0)
    li   a0, 5
    bne  t5, s4, 9f                 # 5: the device was read more often than the program did
    addi s4, s4, 1
    j    4f
3:  lw   t5, 4(s0)
    li   a0, 6
    bne  t5, s4, 9f                 # 6: the same
    addi s4, s4, 1
4:  addi s3, s3, -1
    bnez s3, 2b
    lw   t5, 4(s0)
    li   a0, 7
    bne  t5, s4, 9f                 # 7: total
    li   a0, 1
9:  PASS_FAIL
