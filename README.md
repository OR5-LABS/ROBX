<div align="center">

# ROBX

**Scoreboarded, Out-of-Order Retirement RISC-V Processor Core (RV32IM / RV64IM)**

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow" alt="License: MIT"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5?logo=linkedin&logoColor=white" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-purple?logo=google-chrome&logoColor=white" alt="Visit or5.org"/></a>
</p>

</div>

---

**ROBX** is a high-performance latency-tolerant RISC-V processor core written in SystemVerilog. It features a Thornton-style scoreboard and a 16-entry Reorder Buffer (ROB) that allow independent instructions to execute and complete out of program order behind long-latency multiply and divide operations, while committing strictly in order with precise trap handling.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | RV32IM (`robx_core.sv`) and RV64IM (`robx64_core.sv`), Machine-mode |
| **Execution Model** | In-order Issue, Out-of-Order Execution, In-Order Commit |
| **Scoreboard** | 32-bit register busy tracking with forwarding and dependency resolution |
| **Reorder Buffer** | 16-entry ROB with precise exception/trap support (`ecall`, `ebreak`) |
| **Memory Architecture** | Harvard: 32 KB IMEM (`0x0000_0000`), 32 KB DRAM (`0x8000_0000`) |
| **Simulation** | Native Verilator 5.0+ cycle-accurate simulation |
| **Compliance** | 115 official RISC-V ISA tests passing (100% pass rate) |
| **Target FPGA** | Digilent Arty A7-100T (`xc7a100tcsg324-1`) |

---

## Key Features

- **Scoreboarded Latency Tolerance**: Independent integer instructions continue execution while multi-cycle hardware multiply/divide operations are in flight.
- **In-Order Commit with Precise Traps**: A 16-entry Reorder Buffer ensures all architectural state updates and memory stores occur in program order, guaranteeing precise exception recovery on `ecall` and `ebreak`.
- **Hardware Misaligned Memory Access**: Misaligned loads and stores are automatically handled across two cycles in hardware without software trap overhead.
- **Dual RV32 / RV64 Implementations**: Fully verified 32-bit (`robx_core`) and experimental 64-bit (`robx64_core`) variants with dedicated datapaths and functional units.
- **RVFI Formal Interface**: Integrated RISC-V Formal Interface (RVFI) tracing and golden model verification.
- **Standardized Build System**: Zero-dependency Makefile with Verilator compilation and bare-metal benchmark support.

---

## Resource Utilization

Synthesized and implemented with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`).

| Component / Target | Slice LUTs | Logic LUTs | Memory LUTs | Registers (FF) | DSP48E1 | Block RAM | LUT Utilization |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **ROBX Core (OOC)** | **8,794** | 8,622 | 172 | **8,001** | **12** | **0** | **13.9%** |

- **Target Device**: Digilent Arty A7-100T (`xc7a100tcsg324-1`)
- **Slice LUTs**: 8,794 (8,622 Logic, 172 Memory / LUTRAM) — 13.9% utilization (out of 63,400)
- **Flip-Flops (Registers)**: 8,001
- **DSP Slices (DSP48E1)**: 12
- **Block RAM**: 0 BRAM

---

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation and bare-metal execution on physical FPGA silicon targeting the **Digilent Arty A7-100T** (`xc7a100tcsg324-1`).

| Benchmark | Simulation (Verilator) | FPGA (Arty A7-100T @ 12.5 MHz) |
| :--- | :--- | :--- |
| **CoreMark 1.0** (10 iterations) | **2.54 CoreMark/MHz** (391,394 cycles/iter, 157 OoO retires, CRC Validated) | **2.540 CoreMark/MHz** (31.94 CoreMark, 391,394 cycles/iter, CRC Validated) |
| **Dhrystone 2.1** (1,000 runs) | **1.20 DMIPS/MHz** (490 cycles/run, 1,042 OoO retires, 105,481 Dhrystones/sec @ 50 MHz) | **1.202 DMIPS/MHz** (14.430 DMIPS, 25,354 Dhrystones/sec @ 12.5 MHz) |

```bash
# Run CoreMark simulation
cd coremark && ./run_coremark_10.sh

# Run Dhrystone simulation
cd dhrystone && ./run_dhrystone.sh

# Build & run benchmarks on physical Arty A7-100T FPGA
cd coremark && ./run_coremark_arty.sh
cd dhrystone && ./run_dhrystone_arty.sh
```

Detailed results, OoO statistics, compiler flags, and methodology: **[benchmarks.md](benchmarks.md)**

---

## Verification & Test Status

ROBX includes a comprehensive regression suite tracked against `tests/expected.txt`. Run all tests with:

```bash
make test    # or: ./run_tests.sh
```

| Suite | Status | Details |
| :--- | :---: | :--- |
| `build.sh` | **PASS** | RV32IM SoC smoke test with scoreboard activity check |
| `build64.sh` | **PASS** | RV64IM experimental core smoke test in Verilator |
| `build_perf.sh` | **PASS** | Scoreboard latency-tolerance & multicycle performance test |
| `build_rob.sh` | **PASS** | Reorder buffer in-order commit and precise trap flush test |
| `build_rvfi.sh` | **PASS** | Dual-channel RVFI trace checker + negative control |
| `run_debug.sh` | **PASS** | RISC-V Debug halt/resume + negative control (2 expected fails) |
| `run_isa.sh` | **PASS** | 115 official riscv-tests (rv32ui, rv32um, rv64ui, rv64um) |

Detailed test logs and ISA test matrices are documented in [tests.md](tests.md).

---

## Quick Start

### Prerequisites
- **Verilator** (v5.020 or newer)
- **RISC-V GNU Toolchain** (`riscv64-unknown-elf-gcc` or `riscv-none-elf-gcc` with `rv32im`/`ilp32` support)
- **Python 3**
- **Vivado (Optional)** (v2023.2 or newer for Arty A7-100T FPGA synthesis)

### Running Simulation & Benchmarks

```bash
# Build simulator and run baseline smoke test
make sim

# Run all regression tests
make test

# Run CoreMark 1.0 benchmark
make coremark

# Run Dhrystone 2.1 benchmark
make dhrystone

# Run both benchmarks
make bench
```

---

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
