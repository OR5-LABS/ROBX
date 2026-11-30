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

A compact, scoreboarded **RV32IM / RV64IM** core written in SystemVerilog. A Thornton-style scoreboard and a 16-entry Reorder Buffer (ROB) let independent instructions execute and complete out of program order behind long-latency multiply and divide operations, while committing strictly in order with precise trap handling.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | RV32IM (`robx_core.sv`) and RV64IM (`robx64_core.sv`), Machine-mode |
| **Microarchitecture** | In-order issue, out-of-order execution, in-order commit |
| **Scoreboard** | 32-bit register busy tracking with forwarding and dependency resolution |
| **Reorder Buffer** | 16-entry ROB with precise exception/trap support (`ecall`, `ebreak`) |
| **Memory Architecture** | Harvard: 32 KB IMEM (`0x0000_0000`), 32 KB DRAM (`0x8000_0000`) |
| **Target FPGA** | Digilent Arty A7-100T (`xc7a100tcsg324-1`) |

---

## Features

- **Scoreboarded Latency Tolerance:** Independent integer instructions continue execution while multi-cycle hardware multiply/divide operations are in flight
- **In-Order Commit with Precise Traps:** A 16-entry ROB ensures all architectural state updates and memory stores occur in program order, guaranteeing precise exception recovery on `ecall` and `ebreak`
- **Hardware Misaligned Memory Access:** Misaligned loads and stores are handled across two cycles in hardware without software trap overhead
- **Dual RV32 / RV64 Implementations:** 32-bit (`robx_core`) and experimental 64-bit (`robx64_core`) variants with dedicated datapaths and functional units
- **RVFI Interface:** Integrated RISC-V Formal Interface (RVFI) tracing and golden model verification
- **Standardized Build System:** Zero-dependency Makefile with Icarus Verilog / Verilator flows

---

## Resource Utilization

Synthesized and implemented with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`).

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **ROBX Core** (OOC) | 8,794 | 0 | 12 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | FPGA (Arty A7-100T @ 12.5 MHz) |
| :--- | :--- |
| **CoreMark 1.0** (10 iterations) | **2.540 CoreMark/MHz** |
| **Dhrystone 2.1** (1,000 runs) | **1.202 DMIPS/MHz** |

Detailed results: **[tests.md](tests.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Verilator** | 5.020 or later | Debug and RVFI testbenches |
| **Python** | 3.x | Test-program builders |
| **RISC-V GCC** | `riscv-none-elf-*` or `riscv64-unknown-elf-*` with `rv32im`/`ilp32` support | Compiling test programs |
| **Vivado** | 2023.2 or later *(optional)* | FPGA synthesis for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

### Makefile targets

```bash
make sim          # compile RTL + run self-checking smoke test
make test         # full regression suite (run_tests.sh)
make debug        # RISC-V Debug Module verification
make rob          # ROB commit order and trap flush verification
make perf         # scoreboard performance verification
make rvfi         # RISC-V Formal Interface trace verification
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### Scripts

```bash
./build.sh            # RV32IM SoC smoke test
./build64.sh          # RV64IM experimental core smoke test
./build_rob.sh        # ROB in-order commit and precise trap flush test
./build_perf.sh       # scoreboard latency-tolerance test
./build_rvfi.sh       # RVFI trace checker + negative control
./run_debug.sh        # RISC-V Debug halt/resume + negative control
./run_tests.sh        # full regression checked against tests/expected.txt
```

For in depth results and per-test details: **[tests.md](tests.md)**.

---

## Repository Layout

```
ROBX/
├── Makefile                    top-level build & test entry point
├── build*.sh, run_debug.sh     simulation & test drivers
├── run_tests.sh                regression runner (checks tests/expected.txt)
├── tests.md                    verification & test report
├── rtl/                        robx_core / robx64_core and SoC wrappers
├── tb/                         testbenches
├── tests/                      regression baseline and helpers
├── programs/                   assembly test programs
├── formal/                     riscv-formal wrapper and configuration
├── shared/                     vendored leaf cells and software utilities
└── docs/                       design notes
```

---

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
