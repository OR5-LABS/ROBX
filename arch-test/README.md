# ROBX architecture tests (riscv-arch-test 2.7.4)

Runs the official RISC-V Architecture Test suite (tag 2.7.4, in-repo reference
signatures) on both ROBX configurations under Verilator.

    ./build.sh arch          # build tb_robx_arch + tb_robx64_arch and run the suites
    make arch                # same
    python3 arch-test/run_arch_test.py --config rv64 --suite M   # a subset

The suite is cloned on demand (`git clone --branch 2.7.4`) into
`arch-test/riscv-arch-test`; the local checkout and the `riscv-test-suite` /
`riscv-test-env` links are gitignored. A local checkout can be linked in place
of the clone: `ln -s <path-to-riscv-arch-test> arch-test/riscv-arch-test`.

## Configurations

| Config | Core            | Suites run        | Target files        | Testbench               |
|--------|-----------------|-------------------|---------------------|-------------------------|
| rv32   | `robx_core`     | I, M, C           | `target/robx32/`    | `tb/tb_robx_arch.sv`    |
| rv64   | `robx64_core`   | I, M              | `target/robx64/`    | `tb/tb_robx64_arch.sv`  |

ROBX is Harvard: code runs from IMEM at 0x0 (reset PC), data and the signature
live in DRAM (0x8000_0000 for RV32, 0x4000_0000 for RV64 because a single
`auipc` from code at 0 cannot reach 0x8000_0000 on RV64). The linker scripts
put `.text.trap`/`.text` in IMEM and `.tohost`/`.data` in DRAM; the runner
splits the ELF into a code hex (32-bit words) and a data hex (XLEN-wide words).
The testbenches use 4 MB IMEM and 1 MB DRAM and dump the signature (32-bit words,
low word first for RV64, matching the `rv64i_m` reference files) on the tohost
write at 0x2000_0000.

## Not run

- privilege: ROBX has no CSR file (no mtvec/mepc/mcause/mtval); the suite's
  trap handler and the ecall/ebreak/misalign tests cannot run.
- Zifencei: IMEM is not writable from the data port, so fence.i cannot observe
  stored code.
- rv64 C: `robx64_core` has no compressed-instruction support.
- `rv32 C/cebreak-01`: the environment's trap setup needs CSRs (mscratch/mtvec).
- A, B/Zb*, RV32 D, RV64 F: not covered by suite version 2.7.4 (A: `robx_core`
  implements LR/SC/AMO, but the suite has no A tests). F/D/K are not implemented
  in the RTL.

The README lists the ISA as RV32IM / RV64IM; the RV32 core additionally decodes
compressed instructions (no misa to advertise it, since there are no CSRs), and
the C suite passes, so it is included for rv32.

## Results

rv32: I 38/38, M 8/8, C 26/26 (1 skipped). rv64: I 50/50, M 13/13.
