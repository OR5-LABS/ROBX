# Benchmark Reports — Garuda

Detailed results from running CoreMark 1.0 and Dhrystone 2.1 on the **Garuda** scoreboarded, out-of-order retirement RV32IM processor core. Measurements are taken in cycle-accurate Verilator simulation at a 50 MHz equivalent clock.

---

## Benchmark Summary

| Benchmark | Score | Metric | Scoreboard OoO Retires |
| :--- | :---: | :---: | :---: |
| **CoreMark 1.0** | **2.54** | CoreMark / MHz | 157 OoO retires |
| **Dhrystone 2.1** | **1.20** | DMIPS / MHz | 1,042 OoO retires |

---

## Reproducing the Results

Build the Verilator simulator and run the benchmarks:

```bash
make          # or ./build.sh
make bench    # runs both coremark and dhrystone
```

Or invoke each suite individually:

```bash
make coremark    # or: cd coremark && ./run_coremark.sh
make dhrystone   # or: cd dhrystone && ./run_dhrystone.sh
```

---

## CoreMark 1.0

CoreMark exercises list processing, matrix manipulation, state-machine transitions, and CRC validation. Garuda's scoreboard and 16-entry Reorder Buffer (ROB) allow independent instructions to execute and complete out of program order behind long-latency multicycle operations.

| Metric | Measurement (50 MHz eq.) |
| :--- | :---: |
| Iterations | 10 |
| Total Execution Cycles | 3,913,942 |
| Cycles per Iteration | 391,394 |
| Scoreboard Out-of-Order Retires | 157 |
| Scoreboard Max Busy Mask Seen | `0x0000_0080` |
| Validated Status | Correct operation validated (`0xfcaf` final CRC) |
| **CoreMark / MHz** | **2.54** |

### Compiler Configuration
- **Toolchain**: `riscv64-unknown-elf-gcc` 13.2.0
- **Flags**: `-O2 -march=rv32im -mabi=ilp32 -nostdlib -fno-pic -Wl,--no-relax -fno-builtin`
- **Memory Layout**: Text/rodata in 32 KB IMEM (`0x0000_0000`), Data/BSS/Stack in 32 KB DRAM (`0x8000_0000`)

---

## Dhrystone 2.1

Dhrystone 2.1 is an integer synthetic benchmark measuring execution throughput. The DMIPS score is normalized against the VAX 11/780 baseline (1,757 Dhrystones/sec = 1.0 DMIPS).

| Metric | Measurement (50 MHz eq.) |
| :--- | :---: |
| Number of Runs | 1,000 |
| Total Execution Cycles | 490,750 |
| Scoreboard Out-of-Order Retires | 1,042 |
| Scoreboard Max Busy Mask Seen | `0x0000_4000` |
| Dhrystones / Second | 105,481 |
| DMIPS | 60.03 |
| **DMIPS / MHz** | **1.20** |

### Compiler Configuration
- **Toolchain**: `riscv64-unknown-elf-gcc` 13.2.0
- **Flags**: `-O2 -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -fno-pic -Wl,--no-relax -fno-builtin`
