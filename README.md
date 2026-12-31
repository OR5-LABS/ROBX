<div align="center">

# ROBX

**Out-of-Order RV32IMAC RISC-V Core with Reorder Buffer**

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow" alt="License: MIT"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5?logo=linkedin&logoColor=white" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-purple?logo=google-chrome&logoColor=white" alt="Visit or5.org"/></a>
</p>

</div>

An **RV32IMAC** core written in SystemVerilog that executes instructions out of order and retires them in program order, two per cycle. No third-party RTL dependencies.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC + Zicsr + Zifencei + Zicntr`, machine mode |
| **Pipeline** | Two fetch stages, rename and dispatch, select, execute, result, commit |
| **Width** | 2 instructions fetched, renamed and retired per cycle; up to 3 started per cycle |
| **Out-of-order engine** | Register renaming, 16-entry reorder buffer, three queues of four instructions |
| **Execution units** | 2 ALUs, 1 branch unit, 1 pipelined multiplier, 1 divider, 1 load/store unit |
| **Memory accesses** | Store queue with forwarding by byte; up to 8 loads on the way to a slow memory |
| **Branch Predictor** | gshare (8,192 × 2-bit) + 1,024-entry BTB, both in block RAM; three tagged tables with longer history (3 × 256 entries, LUT RAM); 8-entry return address stack |
| **Memory Interface** | Two instruction words per cycle; separate read and write port for data, any answer time |
| **Interrupts** | Machine timer, software and external |
| **Memory Map** | 32 KB IMEM (`0x0000_0000`), 32 KB DRAM (`0x8000_0000`), Tohost (`0x2000_0000`) |
| **Debug** | Halt, resume and register access (`-DRISCV_DEBUG`) |
| **Formal** | Dual-channel RISC-V Formal Interface (`-DRISCV_FORMAL`) |
| **Target FPGA** | Digilent Arty A7-100T (`xc7a100tcsg324-1`) |

---

## Features

- **Out-of-order start:** an instruction starts when its operands are ready; a load, multiply or divide holds up only what needs its result
- **Precise state:** instructions retire in program order; traps and interrupts see an exact machine state
- **Reorder buffer instructions:** six custom instructions show the registers in flight, the occupancy and the out-of-order completions to software
- **Branch prediction in two steps:** the block RAM predictor chooses the next address; tagged tables with histories of 6, 14 and 35 taken jumps check it and correct the fetch one cycle later
- **Loads and stores:** misaligned ones complete in hardware, without a trap; a load takes its bytes from waiting stores
- **Devices:** accesses to device regions happen once and in program order
- **Counters:** `mcycle` and `minstret`, 64 bits wide
- **Traps:** illegal and reserved encodings, accesses to missing or read-only CSRs, misaligned atomics

---

## Performance

Measured on a Digilent Arty A7-100T at OPENBOARD(clock) MHz, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining.

| Benchmark | Score | at OPENBOARD(clock) MHz | Release before, 105 MHz |
| :--- | :---: | :---: | :---: |
| CoreMark, `rv32im` | **OPENBOARD(coremark_mhz) CoreMark/MHz** | OPENBOARD(coremark) CoreMark | 5.570 CoreMark/MHz, 584.9 CoreMark |
| Dhrystone 2.1 | **OPENBOARD(dhrystone_mhz) DMIPS/MHz** | OPENBOARD(dhrystone) DMIPS | 2.817 DMIPS/MHz, 295.8 DMIPS |

Embench 1.0, 19 programs, **in simulation, not on the board**: on average 1.6 % (`rv32im`) and 2.0 % (`rv32imac`) fewer
cycles than the release before. One program, `aha-mont64`, is 5.5 % slower as `rv32im`; the list is in
[tests.md](tests.md#embench-in-simulation).

Board logs and the steps to reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/). Details: [tests.md](tests.md).

---

## Parameters of the branch prediction

| Parameter | Default | Meaning |
| :--- | :---: | :--- |
| `TAGE_N` | 3 | Tagged tables, 0 to 3. With 0 the core is the release before, cycle for cycle |
| `TAGE_BITS` | 7 | Index bits of each of the two banks of a table: 2 × 128 entries |
| `TAGE_H1`, `TAGE_H2`, `TAGE_H3` | 6, 14, 35 | History lengths in taken jumps |
| `TAGE_BIM` | 0 | 1: the 2-bit counters are read without history. Slower than the default in CoreMark and Dhrystone on the board and in Embench in simulation |

How it works, what was tried and where it is weak: [docs/design-notes.md](docs/design-notes.md#branch-prediction). All
parameters of the core: [docs/design-notes.md](docs/design-notes.md#parameters).

---

## FPGA Implementation

Core only, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | OPENBOARD(clock) MHz |
| LUTs | OPENBOARD(luts) |
| Registers | OPENBOARD(registers) |
| DSP blocks | OPENBOARD(dsp) |
| Block RAM | OPENBOARD(bram), for the branch predictor |

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference) | **OPENTEST(archtest_mtime2)** with `mtime` every second clock; OPENTEST(archtest_mtime1) with `mtime` every clock ([reason](tests.md#3-risc-v-architecture-tests)) |
| Random programs compared with Spike, interrupts and random memory times included | OPENTEST(spike_total) instructions, OPENTEST(spike_differences) differences |
| Upstream `riscv-tests` | OPENTEST(riscv_tests); two of the 78 test triggers and memory protection, which this core does not have |
| Debug halts at random moments | OPENTEST(halts) |
| Debug halts while the predictor tables correct the fetch | 305,186 halts, 453,569 corrections, 0 differences |
| Planted bugs | 98, one at a time: OPENTEST(planted_found) found, OPENTEST(planted_harmless) cannot give a wrong result |
| Regression suite | 7 / 7 scripts |

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.0 or later | Cycle-accurate C++ simulation model |
| **Python** | 3.10 or later | Test program conversion |
| **RISC-V GCC** | `riscv-none-elf-*` or `riscv64-unknown-elf-*` | Test programs and benchmarks |
| **Vivado** | 2023.2 or later *(optional)* | FPGA builds |

---

## Build & Test

```bash
./build.sh        # smoke test
./build_rob.sh    # reorder buffer: out-of-order completion, in-order commit, recovery, precise trap
./build_perf.sh   # cycle counts of a multiply and divide loop
./build_predict.sh # tagged predictor tables: every kind of correction, right results
./build_target_list.sh   # a correction fills the list of predicted targets
./run_halt_predict.sh    # debug halts during corrections
./build_rvfi.sh   # RVFI trace check + negative control
./run_debug.sh    # debug halt, register access, resume + negative control
./run_directed.sh # directed tests, one program per defect found
./run_tests.sh    # regression checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## Repository Layout

```text
ROBX/
├── rtl/
│   ├── robx_pkg.sv             shared types
│   ├── robx_fetch.sv           fetch, prediction, instruction queue
│   ├── robx_core.sv            decode, renaming, execution, loads and stores, reorder buffer, traps
│   ├── robx_rs.sv              one instruction queue
│   ├── robx_alu.sv             ALU
│   ├── robx_div.sv             divider
│   ├── robx_csr.sv             CSR file
│   ├── robx_regfile.sv         register file, 4 read and 2 write ports
│   └── robx_soc.sv             SoC wrapper with IMEM/DRAM/tohost
├── shared/three_sipp_esr/rtl/  shared package and expansion of 16-bit instructions
├── tb/                         testbenches (smoke, reorder buffer, prediction, debug, halt, RVFI)
├── sw/directed/                directed test programs
├── programs/                   smoke, reorder buffer, prediction and benchmark programs
├── tests/                      regression baseline
├── verif/                      architecture tests, comparison with Spike, results
├── fpga/arty_bench/            benchmarks on the Arty A7-100T
└── docs/                       design notes
```

---

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
