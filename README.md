# Garuda

**Scoreboarded, out-of-order-retirement core (RV32 and RV64)**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/garuda/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/garuda/actions/workflows/ci.yml)

> **Status: research prototype.** It builds and passes its own self-checking simulations and the official riscv-tests `rv32ui`/`rv32um` (RV32 core) and `rv64ui`/`rv64um` (RV64 core) suites, with one test per `ui` suite skipped (see [Test status](#test-status)). It has not been through riscv-arch-test (RISCOF) compliance testing, formal verification or silicon, and is not yet production-ready.

## Purpose

The family's latency-tolerance research core: a Thornton-style scoreboard lets independent instructions overtake long-latency multiply/divide operations. The RV64 variant is experimental; the family's 64-bit application core is Trishul.

| | |
|---|---|
| ISA | RV32IM (`garuda_core.sv`); RV64IM variant (`garuda64_core.sv`). Machine mode only. No CSRs (see [Known limitations](#known-limitations)). |
| Specialty | Out-of-order completion behind a scoreboard and reorder buffer. |
| License | MIT |

## Microarchitecture

- `garuda_core`: in-order issue, out-of-order completion, in-order commit from a 16-entry reorder buffer, with precise `ecall`/`ebreak` traps. `build_rob.sh` checks the commit order and the trap flush.
- Destinations are renamed to reorder-buffer entries; the per-register busy vector is kept for observability (custom-0 instructions and the SoC's MMIO block).
- Long-latency mul/div complete out of program order relative to younger independent instructions.
- Separate RV64 core with its own 64-bit ALU, immediate generator and multi-cycle mul/div.

## Build and test

Requirements: Icarus Verilog 12, Python 3, and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
./run_isa.sh               # official riscv-tests only (or: ./run_isa.sh rv32ui rv64um ...)
```

Every test script exits non-zero when its testbench reports a failure, a timeout or no PASS verdict, or when the testbench does not compile (`tests/sim_check.sh`). `run_tests.sh` also compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline. Some tests include deliberate negative controls: `run_debug.sh` prints two expected FAIL lines from its embedded control, and `build_rvfi.sh` runs the RVFI checker a second time with a corrupted PC and passes only if the checker catches it.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 1 | 0 | Pass |
| `build64.sh` | 0 | 1 | 0 | Pass |
| `build_perf.sh` | 0 | 1 | 0 | Pass |
| `build_rob.sh` | 0 | 1 | 0 | Pass |
| `build_rvfi.sh` | 0 | 2 | 0 | Pass (RVFI check, plus negative control caught) |
| `run_debug.sh` | 0 | 1 | 2 | Pass (the 2 FAIL lines are the embedded negative control) |
| `run_isa.sh` | 0 | 115 | 0 | Pass (115 passed, 2 skipped) |

### Official ISA tests

`run_isa.sh` builds the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) listed in each suite's `Makefrag` (vendored unmodified in `third_party/riscv-tests/`) against a minimal machine-mode environment (`tests/isa/env/`). Code is linked into IMEM at 0x0 and data into DRAM; the result is reported through the SoC's tohost register. `tb/tb_garuda_isa.sv` runs the RV32 tests on `garuda_soc` and fails on any unexpected trap; `tb/tb_garuda64_isa.sv` runs the RV64 tests on `garuda64_soc` with `DRAM_BASE` set to 0x4000_0000, because on RV64 code at 0x0 cannot form the address 0x8000_0000 with one `lui`/`auipc`.

| Suite | Core | Passed | Failed | Skipped |
|---|---|---|---|---|
| `rv32ui` | `garuda_core` | 41 | 0 | 1 (`fence_i`) |
| `rv32um` | `garuda_core` | 8 | 0 | 0 |
| `rv64ui` | `garuda64_core` | 53 | 0 | 1 (`fence_i`) |
| `rv64um` | `garuda64_core` | 13 | 0 | 0 |
| **Total** | | **115** | **0** | **2** |

`fence_i` is skipped on both cores: it executes instructions that it first stores into its data section, but both SoCs fetch only from IMEM at 0x0, which the data port cannot write. The misaligned-access test `ma_data` passes on both cores (misaligned loads and stores are split into two memory beats in hardware).

## Known limitations

- No CSRs (Zicsr is not implemented) on either core. On `garuda_core`, CSR instructions have no architectural effect: a probe that wrote `mscratch` with `csrw` and read it back with `csrr` did not get the written value. `ecall`/`ebreak` trap precisely, but to a fixed vector at 0x0 with no `mtvec`, `mepc` or `mcause`. `garuda64_core` does not decode the SYSTEM opcode at all.
- Harvard memory map: instructions are fetched only from IMEM at 0x0, which the data port cannot write, so self-modifying code (and the `fence_i` riscv-test) cannot run.
- Both cores are machine-mode only. The RV64 variant has no compressed instructions.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet.

## Vendored dependencies

- Stateless datapath leaf cells from the AstraV-era Gandiva (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/gandiva/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/gandiva](https://github.com/OR5-LABS/gandiva).
- Common test programs, linker script and `bin2hex.py` from the AstraV tree are vendored in `shared/sw/`.
- The `rv32ui`, `rv32um`, `rv64ui` and `rv64um` sources and `test_macros.h` from [riscv-tests](https://github.com/riscv-software-src/riscv-tests) (commit `34e6b6d`, BSD license in `third_party/riscv-tests/LICENSE`) are vendored unmodified in `third_party/riscv-tests/`.

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
