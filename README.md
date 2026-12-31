<div align="center">

# ROBX

**Out-of-order RV32IMAC core that fetches, renames and retires two instructions per cycle, for single-thread performance on FPGAs**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-Out--of--order-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-5.95-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-2.82-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-110%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/ROBX/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/ROBX/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen" alt="or5.org"/></a>
</p>

</div>

![Block diagram of ROBX: fetch, rename, select, execute, result and commit, with reorder buffer and store queue](diagram.svg)

## Overview

ROBX executes instructions as soon as their operands are ready and retires them in program order, two per cycle. Register renaming, three instruction queues and a store queue keep the units busy behind loads, multiplies and divides. A two-step branch predictor supplies the fetch unit, and six custom instructions show the state of the reorder buffer to software.

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei` |
| **Pipeline** | Two fetch stages, rename and dispatch, select, execute, result, commit |
| **Width** | 2 instructions fetched, renamed and retired per cycle; up to 3 started per cycle |
| **Out-of-order engine** | Register renaming, 16-entry reorder buffer, three queues of four instructions |
| **Execution units** | 2 ALUs, branch unit, pipelined multiplier, divider, load/store unit |
| **Loads and stores** | 4-entry store queue with forwarding by byte; up to 8 loads on the way |
| **Branch prediction** | 8,192-entry gshare, 1,024-entry BTB, three tagged tables of 256 entries, 8-entry return address stack |
| **Privilege modes** | Machine (M) |
| **Interrupts** | Machine timer, software and external |
| **Memory interface** | Two instruction words per cycle; separate read and write ports for data with any answer time |
| **Debug** | Port for halt, resume and register access (`-DRISCV_DEBUG`) |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **Out-of-order execution:** an instruction starts when its operands are ready, also before older loads, multiplies and divides have finished
- **Precise state:** instructions retire in program order; traps and interrupts see an exact machine state
- **Two-step branch prediction:** a block RAM predictor chooses the next address; tagged tables with long histories correct it one cycle later
- **Misaligned loads and stores** complete in hardware
- **Device regions:** every access to a device happens once and in program order
- **Reorder buffer instructions:** registers in flight, occupancy and out-of-order completions, readable by software
- **Counters:** `cycle`, `instret` and four programmable event counters, 64 bits wide
- **Plain SystemVerilog** without third-party RTL

## Performance

Measured on a Digilent Arty A7-100T, code and data in block RAM, GCC 14.2.0, `rv32im`, unmodified EEMBC CoreMark sources.

| Benchmark | 110 MHz | Per MHz |
| :--- | :---: | :---: |
| CoreMark | **654.8** | 5.953 |
| Dhrystone 2.1 | **309.9 DMIPS** | 2.818 |

Steps to repeat the runs: [fpga/arty_bench/](fpga/arty_bench/README.md).

## FPGA Implementation

The core in the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| | |
| :--- | :---: |
| Clock (timing met) | 110 MHz |
| LUTs | 15,648 |
| Registers | 6,417 |
| DSP blocks | 4 |
| Block RAM | 2 × 36 Kbit, 2 × 18 Kbit |

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (Sail reference), `mtime` advancing every second clock | **145 / 145** |
| Random programs with interrupts and random memory times against Spike | 77,282,157 instructions, 0 differences |
| Debug halts at random moments | 457,149 halts, and 305,186 during fetch corrections: 0 failures |
| Upstream `riscv-tests` | 76 / 78 |
| Planted bugs | 98: 91 found, 7 without a wrong result |

Full report: [tests.md](tests.md).

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.020 or later | RTL simulation |
| **RISC-V GCC** | 13.2 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Test programs and benchmarks |
| **Python** | 3.10 or later | Test program conversion |
| **Vivado** | 2023.2 *(optional)* | FPGA builds |

### Build and test

```bash
./build.sh               # smoke test
./build_rob.sh           # reorder buffer: completion and commit order, recovery, precise trap
./build_perf.sh          # cycle count of a multiply and divide loop
./build_predict.sh       # corrections of the fetch by the tagged tables
./build_target_list.sh   # a correction with a full list of predicted targets
./run_halt_predict.sh    # debug halts during corrections
./build_rvfi.sh          # check of the RVFI trace
./run_debug.sh           # debug halt, register access, resume
./run_directed.sh        # devices, traps, CSRs, counters, interrupts
./run_tests.sh           # all test scripts against tests/expected.txt
```

## Reorder Buffer Instructions

Opcode `custom-0` (`0x0B`), R format:

| Instruction | `funct3` | Result |
| :--- | :---: | :--- |
| `SBSNAP rd` | 0 | Mask of the registers whose newest value is being computed |
| `SBOOO rd` | 1 | Number of instructions that finished before an older one |
| `SBBUSY rd, rs1` | 2 | Bit `rs1[4:0]` of the `SBSNAP` mask |
| `SBLATE rd` | 3 | Finished instructions that wait behind an unfinished older one |
| `ROBOCC rd` | 4 | Instructions in the reorder buffer |
| `ROBHID rd` | 5 | Instructions retired since reset |

Exact rules, all parameters and the inner structure: [docs/design-notes.md](docs/design-notes.md#reorder-buffer-instructions). Software places a `FENCE` between a store to a device and an instruction that depends on its effect.

## Repository Layout

```
ROBX/
├── rtl/
│   ├── robx_fetch.sv           fetch, branch prediction, instruction queue
│   ├── robx_core.sv            decode, renaming, execution, loads and stores, reorder buffer, traps
│   ├── robx_rs.sv              one instruction queue
│   ├── robx_alu.sv, _div.sv    ALU, divider
│   ├── robx_csr.sv             CSR file
│   ├── robx_regfile.sv         register file, 4 read and 2 write ports
│   ├── robx_pkg.sv             shared types
│   └── robx_soc.sv             simulation SoC with IMEM, DRAM and test devices
├── shared/three_sipp_esr/rtl/  shared package and expansion of 16-bit instructions
├── tb/                         testbenches
├── programs/                   smoke, reorder buffer, prediction and cycle-count programs
├── sw/directed/                directed test programs
├── tests/                      regression baseline (expected.txt)
├── verif/                      architecture tests and comparison with Spike
├── fpga/arty_bench/            benchmark SoC for the Arty A7-100T
└── docs/                       design notes
```

## Documentation

- [tests.md](tests.md): verification and test report
- [docs/design-notes.md](docs/design-notes.md): pipeline, branch prediction, queues, loads and stores, parameters
- [verif/README.md](verif/README.md): set-up of the architecture tests and the comparison with Spike
- [fpga/arty_bench/README.md](fpga/arty_bench/README.md): benchmarks on the board

## License

[MIT](LICENSE)
