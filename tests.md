# Verification and test report: ROBX

ROBX is an out-of-order RV32IMAC core with Zicsr, Zifencei and Zicntr, machine mode only. It fetches,
renames and retires two instructions per cycle.
All results below belong to RTL commit `27decbe`, where nothing else is stated. Simulator: Verilator 5.036.
The release before is RTL commit `eb6051c`; it had no tagged predictor tables. Everything outside the fetch unit is unchanged.

## 1. Summary

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference), `mtime` advances every second clock | **OPENTEST(archtest_mtime2)** |
| The same with `mtime` advancing every clock | OPENTEST(archtest_mtime1), see section 3 |
| Random programs compared with Spike | OPENTEST(spike_total) instructions, OPENTEST(spike_differences) differences |
| Reorder buffer instructions compared with a separate reference | OPENTEST(robn) |
| Debug halts at random moments, `halt_stress` | OPENTEST(halts); it does not exercise the corrections by the predictor tables, see section 2 |
| Debug halts while the predictor tables correct the fetch | 200 of 200 patterns: 305,186 halts, 453,569 corrections, 0 differences |
| Upstream `riscv-tests` (`d11abcf`) | OPENTEST(riscv_tests); two of the 78 test features this core does not have |
| Repository regression (`run_tests.sh`) | 7 / 7 scripts, also with Verilator 5.020 and GCC 13.2 |
| Planted bugs | 98: OPENTEST(planted_found) found by the random programs, OPENTEST(planted_harmless) cannot give a wrong result |
| CoreMark and Dhrystone on the Arty A7-100T | OPENBOARD(validated), OPENBOARD(coremark_mhz) CoreMark/MHz and OPENBOARD(dhrystone_mhz) DMIPS/MHz at OPENBOARD(clock) MHz |

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`.

| Script | What it checks | PASS lines | Expected FAIL lines |
| :--- | :--- | :---: | :---: |
| `build.sh` | Smoke program: ALU, multiply and divide with dependent and independent readers, loads and stores, reorder buffer instructions | 1 | 0 |
| `build_rob.sh` | From outside the core: instructions finish out of order, retire in order, are thrown away behind a wrong prediction, and nothing behind a trap happens | 1 | 0 |
| `build_perf.sh` | A loop of multiplies, divides and branches ends with the right result; prints the cycle count | 1 | 0 |
| `build_predict.sh` | The tagged predictor tables correct the fetch: right results, and every kind of correction occurs | 1 | 0 |
| `build_target_list.sh` | A correction by the tables fills the list of predicted targets: the same instructions and results as a core without tables | 2 | 0 |
| `build_rvfi.sh` | Consistency of the retirement trace of both channels, and a negative control | 2 | 0 |
| `run_debug.sh` | Halt, register read and write, resume, with a check that must fail | 1 | 2 |
| `run_halt_predict.sh` | Halts and resumes at random moments while the tables correct the fetch: the same instructions and results as a core that is never halted; memories that answer at once and at random | 2 | 0 |
| `run_directed.sh` | One program for each defect found, interrupts, counters | 18 | 0 |

**The test of the predictor tables.** `programs/robx_predict.S` runs branches with a pattern of 24 steps that the 2-bit counters
do not learn, without and with a random branch beside them, in 32-bit and in 16-bit code. Behind such a branch, in the same fetch
block, stands a call or a return. The program checks its results. The bench counts the corrections and fails if one kind is
missing, or if the halfword buffer and the list of targets do not fit together in any cycle:

| Correction | Times |
| :--- | ---: |
| To taken | 3,829 |
| To not taken | 2,520 |
| To taken in place of a transfer in the second word of the block | 1,267 |
| A call undone in the return stack | 467 |
| A return undone in the return stack | 800 |
| In the same cycle as a correction by the core, which goes first | 360 |

**Halts during corrections.** `halt_stress`, the older test (457,149 halts on the release before), does not exercise the
corrections: it gives identical results with `TAGE_N=0`, and it misses a planted error in the address at which the core goes on after a
halt during a correction. `run_halt_predict.sh` finds that error in 20 of 20 patterns. It runs two cores with the same program, one
halted again and again, the other never halted and without tables, and compares every retired instruction. A third of the halts waits
for a correction. The regression runs 4 patterns with each kind of memory; the full run had 100:

| Memory | Patterns | Halts | Corrections | Halts requested during a correction | Instructions | Differences |
| :--- | :---: | ---: | ---: | ---: | ---: | :---: |
| answers at once | 100 / 100 | 137,992 | 197,676 | 15,812 | 2,311,700 | 0 |
| random answer times | 100 / 100 | 167,194 | 255,893 | 18,240 | 2,311,701 | 0 |

**Full list of targets.** The list holds four predicted targets. No random program was seen in which a correction adds the
fourth. `build_target_list.sh` reaches this state: 47 to 66 times in each of six programs, 791,248 instructions together, 0 differences
from a core without tables. The regression runs two of the programs.

The directed programs in `sw/directed/`:

| Program | Checks |
| :--- | :--- |
| `device_order` | Device registers see every access once and in program order: a load behind a store gets the device's answer, not the stored value, and a load on a wrong path never reaches the device |
| `md_after_misaligned` | A multiply or divide right after a misaligned load uses the complete value |
| `reserved_op` | Reserved encodings trap, first or second of two; also `ECALL`, `EBREAK`, `MRET` and `WFI` with a register field that is not zero |
| `irq` | Timer, software and external interrupt: masking, cause, priority, and 200 interrupts in a loop with an exact result |
| `csr_unknown`, `csr_illegal` | Accesses to CSRs that do not exist and writes to read-only CSRs trap |
| `csr_warl`, `mepc_bit0`, `misa_mtvec` | `mstatus`, `mie`, `mepc` and `mtvec` keep implemented bits only; `misa` reports RV32IMAC |
| `mcycle_write`, `minstret_write` | The machine counters are writable |
| `hpm` | The programmable counters give exact numbers of instructions, branches, taken branches, loads and stores, also when two of a kind retire together |
| `minstret_pairs` | `minstret` counts both instructions of a cycle and none that traps |
| `amo_misaligned` | Misaligned atomics trap and leave memory unchanged |
| `ret_align` | Calls and returns at every halfword position, predicted and not (generated by `sw/gen_ret_align.py`) |
| `wfi`, `hint` | `WFI` and the compressed HINT encodings are legal |
| `halt_stress` | Debug halts at random moments neither drop nor repeat an instruction |

`device_order` fails on commit `40df2ff`, the version with the defect, and passes since the fix.

## 3. RISC-V architecture tests

Every test compares its results with values computed by the Sail RISC-V model.

| Group | Passed |
| :--- | :---: |
| I | OPENTEST(act_I) / 39 |
| M, Zmmul | OPENTEST(act_M) / 12 |
| Zaamo, Zalrsc | OPENTEST(act_A) / 11 |
| Zca | OPENTEST(act_Zca) / 26 |
| Zicsr, Zicntr, Zifencei | OPENTEST(act_Zicsr) / 9 |
| Exceptions | OPENTEST(act_Exc) / 7 |
| Machine-mode CSRs and trap return (Sm) | OPENTEST(act_Sm) / 29 |
| Interrupts | OPENTEST(act_Irq) / 12 |
| **Total** | OPENTEST(act_all) / 145 |

These numbers hold with `mtime` advancing every second clock of the core. With `mtime` advancing every
clock, OPENTEST(archtest_mtime1) pass. `Sm_Zicntr_mtime` failed in the release before, for a reason that has not changed: it writes `mtime` and expects `time` to read less than
100 ticks more. The core has no `time` register; the trap handler of the test reads `mtime` instead, and
that takes about 130 clocks, because CSR instructions run alone. The rate of `mtime` belongs to the
platform, not to the core.

The same programs built for a core without interrupts (`IRQ_EN = 0`): OPENTEST(archtest_noirq).

Setup: [verif/](verif/). Full result: [verif/results/verification_27decbe.txt](verif/results/verification_27decbe.txt); the release before: [verif/results/verification_eb6051c.txt](verif/results/verification_eb6051c.txt).

## 4. Comparison with Spike

Random programs run at the same time on the RTL and on Spike (`7d673bd`), the RISC-V reference
simulator. Every retired instruction is compared: address, encoding, trap, register result, stored
words, next address; after every cycle also seven CSRs and `minstret`. The programs contain compressed
code, misaligned accesses, atomics, traps, CSR accesses, interrupts, encodings that do not exist,
self-modifying code with `FENCE.I`, device regions, runs of instructions that keep each queue full, and
values that are used directly after they are produced.

| Run | Data memory | Instructions | Differences |
| :--- | :--- | ---: | :---: |
| OPENTEST(spike_campaign_seeds) | both, half each | OPENTEST(spike_campaign) | OPENTEST(spike_differences) |
| Seeds 20000000 to 20000209 and 20500000 to 20500209, 12,000 instructions each | both, half each | 5,040,074 | 0 |
| Seeds 21000000 to 21000059 and 21500000 to 21500059, tagged tables with 2 x 4 entries and a target buffer of 16 entries with 2-bit tags, so that entries of different branches collide | both, half each | 1,440,021 | 0 |

The first run used the bench without the last rule below, the others the bench of this commit.

With random answer times up to eight loads are on the way at once, answers take from one to some dozens of
cycles, writes and fetches wait at random.

The bench also checks that a device region is read only for the oldest instruction, after all older stores,
and never for an instruction that is thrown away.

**Fetch.** In every cycle the bench requires that the halfword buffer, its count and the list of predicted targets fit together:
as many halfwords end a predicted transfer as there are targets, and the newest target is the address of the block that is fetched
after it. It counts the corrections by the tagged tables:

| Correction | Normal tables, 5,040,074 instructions | Small tables, 1,440,021 instructions |
| :--- | ---: | ---: |
| To taken | 138,797 | 27,418 |
| To not taken | 6,433 | 1,733 |
| To taken in place of a transfer in the second word of the block | 1,613 | 671 |
| A call undone in the return stack | 189 | 209 |
| A return undone in the return stack | 36 | 164 |
| In the same cycle as a correction by the core, which goes first | 7,807 | 1,794 |
| In the cycle in which fetch starts an instruction again, which goes first | 614 | 727 |

An `SC.W` after another store of the same hart fails in this core and succeeds in Spike; the
specification allows both. The bench requires the failure and counts these cases.

**Reorder buffer instructions.** Spike does not have them. A reference written from the definitions in
[docs/design-notes.md](docs/design-notes.md) keeps its own list of the instructions in flight and computes every
result: OPENTEST(robn). The programs mix them with divides, multiplies, loads and wrong predictions, so the values change from cycle to cycle.

**Planted bugs.** 98 errors were put into copies of the RTL, one at a time: renaming, the three queues, the shared
result register, recovery, the reorder buffer, the store queue, loads, devices, CSRs and traps, the reorder buffer
instructions, fetch, and the correction by the tagged tables. The random programs found OPENTEST(planted_found). The other
OPENTEST(planted_harmless) cannot give a wrong result:

| Planted | Why no result can be wrong |
| :--- | :--- |
| `an_late_source` | A multiply or divide into x0 announces a result. A reader waits only for an instruction that the rename table names, and one without destination is never entered there. The bench checks in every cycle that nobody waits for it. Same cycles as the unchanged RTL |
| `f_ptr` | A return after a return is predicted with the wrong address. Every prediction is checked when the jump executes, so this costs time only: Dhrystone falls from 2.825 to 2.641 DMIPS/MHz in simulation, results correct (measured on the release before) |
| `ov_stack_not_restored` | A correction by the tagged tables does not undo a call or return in the return stack. Only predicted return addresses come from it, and every one is checked when the jump executes, so this costs time only: 132,708 instead of 132,488 cycles in the test of the predictor tables, results correct |
| `q_age_refill` | An age bit that is cleared twice. It is set only for an occupied place and cleared when that instruction leaves, so the second clearing never finds one. The bench checks in every cycle that the ages in each queue are a strict order. Same cycles as the unchanged RTL |
| `q_wrong_lane` | An empty queue place loads data of the other instruction. Its valid bit stays 0, and it loads again before it is used. Same cycles as the unchanged RTL |
| `q_younger_first` | The youngest ready instruction starts first. Every ready instruction has its operands, and branches, loads and stores keep their order by a separate rule, so this costs time only: CoreMark falls from 5.367 to 4.920 per MHz in simulation, results correct (measured on the release before) |
| `sq_push_on_flush` | A store that executes in the cycle in which the wrong path is thrown away is written into the store queue. The new number of stores comes from the retired ones alone, so the entry is not counted, and its place is free. The bench checks in every cycle that the queue never holds fewer stores than have retired. The case occurred 2,255 times in 1,000,040 instructions; same cycles as the unchanged RTL (measured on the release before) |

**The 20 bugs in the correction by the tagged tables.** 19 can give a wrong result. The random programs find all of them,
the regression test `build_predict.sh` alone finds 15.

| Planted | Error | Found by the random programs at | Regression test |
| :--- | :--- | :--- | :---: |
| `ov_not_cut` | The buffer does not end behind a branch that is corrected to taken | seed 2, instruction 2,325 | finds it |
| `ov_count_kept` | The buffer ends there, but the number of halfwords stays | seed 2, instruction 387 | finds it |
| `ov_place_ignores_start` | The place of the branch is wrong if the block starts in the middle of a word | seed 3001, instruction 9,187 | passes |
| `ov_fall_through` | Wrong address behind a branch that is corrected to not taken | seed 15, instruction 1,708 | finds it |
| `ov_even_index` | Right address, but the even word is read from the wrong place | seed 3001, instruction 5,635 | finds it |
| `ov_flag_kept` | The flag "taken" stays on a branch that is corrected to not taken | seed 7, instruction 1,371 | finds it |
| `ov_list_not_shortened` | The list keeps the target of a branch that is corrected to not taken | seed 7, instruction 1,371 | finds it |
| `ov_list_two_for_one` | The list keeps the target of the second word and gets another | seed 13, instruction 2,867 | finds it |
| `ov_target_not_listed` | The list does not get the new target | seed 1, instruction 663 | finds it |
| `ov_address_dropped` | The buffer is corrected, the fetch address is not | seed 15, instruction 1,708 | finds it |
| `ov_twice` | The correction is applied twice | seed 7, instruction 1,371 | finds it |
| `ov_while_standing` | A correction begins while fetch stands still | seed 1, instruction 1,477 | passes |
| `ov_before_redirect` | Fetch address: the tables go before a correction by the core | seed 1, instruction 665 | finds it |
| `ov_before_redirect_buffer` | Buffer: the tables go before a correction by the core | seed 1, instruction 663 | finds it |
| `ov_instruction_leaves` | An instruction leaves the buffer in the cycle of the correction | seed 1, instruction 1,986 | finds it |
| `ov_block_enters` | The block of the wrong side enters in that cycle | seed 12, instruction 2,634 | finds it |
| `ov_second_word_first` | A branch in the second word is corrected although the first word is left | seed 4, instruction 1,745 | passes |
| `ov_before_block` | A branch in front of the start of the block is corrected | seed 1, instruction 2,197 | finds it |
| `ov_without_prediction` | A block that must be read without prediction is corrected | seed 12, instruction 2,640 | passes |

Eleven of them are found by the rule for the fetch in section 4, most of these before a result is wrong. Without that rule
`ov_list_not_shortened`, `ov_list_two_for_one` and `ov_target_not_listed` gave no wrong result in 240,000 instructions each: a list that is
out of step makes jumps look wrongly predicted, and that is repaired. They count as errors because a stale target can be the
right one by chance while the fetch went elsewhere.

Earlier rounds missed five that do matter: a load predicted as a jump, a correction in the same cycle in which an
older branch executes, a load that ignores a full load queue, a predicted jump target that is compared only in its
lower half, and an `SC.W` that succeeds after a store of this hart, which the specification permits but this core
excludes. The programs now reach these states often, the bench checks the rule for `SC.W`, and the unchanged RTL
passes. The list is in the results file of the release before.

## 5. Upstream riscv-tests

OPENTEST(riscv_tests) pass (`rv32ui`, `rv32um`, `rv32ua`, `rv32uc`, `rv32mi`).

| Test | Reason |
| :--- | :--- |
| `rv32mi/breakpoint` | Tests trigger registers, which this core does not have |
| `rv32mi/pmpaddr` | Tests physical memory protection, which this core does not have |

## 6. Benchmarks on the board

Digilent Arty A7-100T at OPENBOARD(clock) MHz, code and data in on-chip block RAM, xPack GCC 14.2.0, `-march=rv32im_zicsr`.
CoreMark uses the unmodified EEMBC sources. Dhrystone 2.1 is built without inlining.

| Benchmark | Run | Cycles | Time from cycles | Time measured by the PC | Score |
| :--- | :--- | ---: | ---: | ---: | :--- |
| CoreMark 1.0 | OPENBOARD(coremark_iterations) iterations, CRCs correct | OPENBOARD(coremark_cycles) | OPENBOARD(coremark_time) | OPENBOARD(coremark_time_pc) | **OPENBOARD(coremark_mhz) CoreMark/MHz** (OPENBOARD(coremark) CoreMark) |
| Dhrystone 2.1 | OPENBOARD(dhrystone_runs) runs | OPENBOARD(dhrystone_cycles) | OPENBOARD(dhrystone_time) | OPENBOARD(dhrystone_time_pc) | **OPENBOARD(dhrystone_mhz) DMIPS/MHz** (OPENBOARD(dhrystone) DMIPS) |

The time measured by the PC is the interval between the UART lines printed at the start and at the
end of the run.

**Compiler options.** CoreMark: `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`. Dhrystone: `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`.

The release before reached 5.570 CoreMark/MHz and 2.817 DMIPS/MHz at 105 MHz, the first ROBX 2.540 CoreMark/MHz and
1.202 DMIPS/MHz at 12.5 MHz.

Logs: [fpga/arty_bench/results/](fpga/arty_bench/results/).

**Board and short simulation.** The same three versions on the board (the two with tables at 110 MHz, the release before at
105 MHz) and in a simulation of 2 iterations of CoreMark and 600 runs of Dhrystone. In brackets: against the release before.

| | CoreMark/MHz, board | CoreMark/MHz, short simulation | DMIPS/MHz, board | DMIPS/MHz, short simulation |
| :--- | :---: | :---: | :---: | :---: |
| Release before | 5.570 | 5.367 | 2.817 | 2.825 |
| **Default (`TAGE_BIM=0`)** | **5.952 (+6.9 %)** | 5.672 (+5.7 %) | **2.817 (0.0 %)** | 2.825 (0.0 %) |
| `TAGE_BIM=1` | 5.831 (+4.7 %) | 5.740 (+7.0 %) | 2.803 (-0.5 %) | 2.811 (-0.5 %) |

The two differ in both directions: the default gains more on the board, `TAGE_BIM=1` less. On the board the default is the
best in CoreMark, and in Dhrystone it equals the release before. The cause of the difference has not been examined.

Everything from here to the end of this section comes from simulation. Wrong predictions in the same short runs:

| CoreMark 2 iterations, Dhrystone 600 runs | CoreMark/MHz | Wrong branches | DMIPS/MHz | Wrong branches |
| :--- | :---: | ---: | :---: | ---: |
| Release before, or `TAGE_N=0` (the same number of cycles) | 5.367 | 13,049 of 115,771 | 2.825 | 556 of 32,522 |
| This version | **5.672** | 9,567 of 115,782 | **2.825** | 310 of 32,602 |
| `TAGE_BIM=1` | 5.740 | 8,398 of 115,833 | 2.811 | 239 of 32,639 |

### Embench in simulation

Embench 1.0, 19 programs, GCC 14.2.0, `-O2 -mcmodel=medany -ffunction-sections -fdata-sections`, `CPU_MHZ=1`, `WARMUP_HEAT=1`, on the
benchmark SoC. Cycles of the timed part. Not measured on the board.

| Program | RV32IM: cycles before | now | faster | wrong branches before | now | RV32IMAC: faster | wrong branches before | now |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| aha-mont64 | 2,783,932 | 2,944,880 | -5.5 % | 62,701 | 80,837 | +6.9 % | 60,164 | 15,036 |
| crc32 | 2,613,989 | 2,613,845 | +0.0 % | 192 | 174 | +0.0 % | 193 | 176 |
| cubic | 4,906,356 | 4,794,071 | +2.3 % | 79,380 | 55,876 | +1.3 % | 81,545 | 63,022 |
| edn | 2,092,127 | 2,090,133 | +0.1 % | 9,765 | 9,430 | +0.1 % | 9,936 | 9,604 |
| huffbench | 1,963,639 | 1,877,121 | +4.6 % | 70,591 | 51,890 | +3.1 % | 71,931 | 55,389 |
| matmult-int | 2,825,902 | 2,825,532 | +0.0 % | 19,470 | 19,423 | +4.7 % | 19,470 | 1,068 |
| minver | 3,301,336 | 3,118,608 | +5.9 % | 40,700 | 12,923 | +4.2 % | 50,413 | 22,146 |
| nbody | 2,372,662 | 2,279,889 | +4.1 % | 43,890 | 25,456 | +3.5 % | 46,453 | 25,574 |
| nettle-aes | 2,125,258 | 2,133,603 | -0.4 % | 501 | 1,515 | -0.6 % | 728 | 2,618 |
| nettle-sha256 | 2,112,094 | 2,106,376 | +0.3 % | 1,925 | 971 | +0.1 % | 2,400 | 1,916 |
| nsichneu | 2,063,777 | 2,005,927 | +2.9 % | 65,323 | 56,707 | +0.9 % | 39,511 | 35,810 |
| picojpeg | 2,491,447 | 2,468,104 | +0.9 % | 14,609 | 11,242 | +1.1 % | 20,559 | 14,892 |
| qrduino | 2,268,215 | 2,214,724 | +2.4 % | 85,515 | 73,994 | +1.6 % | 88,937 | 80,223 |
| sglib-combined | 1,998,922 | 1,917,554 | +4.2 % | 83,564 | 68,265 | +2.5 % | 86,063 | 74,926 |
| slre | 1,573,082 | 1,490,586 | +5.5 % | 19,219 | 4,746 | +3.8 % | 16,893 | 6,068 |
| st | 2,622,669 | 2,619,951 | +0.1 % | 10,793 | 10,105 | +0.0 % | 14,257 | 13,445 |
| statemate | 1,345,643 | 1,331,764 | +1.0 % | 3,964 | 1,979 | +0.9 % | 5,923 | 3,946 |
| ud | 2,044,982 | 1,987,190 | +2.9 % | 10,471 | 102 | +3.2 % | 13,423 | 104 |
| wikisort | 993,585 | 992,686 | +0.1 % | 4,506 | 4,218 | +0.1 % | 4,011 | 3,610 |
| **Geometric mean, sum** | | | **+1.6 %** | 627,079 | 489,853 | **+2.0 %** | 632,810 | 429,573 |

"Faster" is cycles before divided by cycles now, minus 1. With `TAGE_BIM=1` the means are +0.5 % and +1.0 %. The cause of the
loss in `aha-mont64` has not been found.

### Slow data memory in simulation

Measured on the release before. The same benchmark SoC with a data memory that answers later (short
runs: CoreMark 2 iterations, Dhrystone 600 runs; `VARGS=-GDLAT=<n> fpga/arty_bench/sim.sh`):

| Answer after | CoreMark/MHz | DMIPS/MHz |
| :--- | :---: | :---: |
| 1 cycle | 5.367 | 2.825 |
| 3 cycles | 4.176 | 2.427 |
| 5 cycles | 3.343 | 2.088 |
| 10 cycles | 2.223 | 1.442 |
| 20 cycles | 1.329 | 0.882 |

## 7. FPGA implementation

AMD Vivado 2023.2, `xc7a100tcsg324-1`, after place and route, timing met: worst setup slack
OPENBOARD(wns) ns, worst hold slack OPENBOARD(whs) ns at OPENBOARD(clock) MHz. The published bitstream was made with `build.tcl`. Core only:

| Resource | Used |
| :--- | ---: |
| LUTs | OPENBOARD(luts) (OPENBOARD(luts_logic) logic, OPENBOARD(luts_memory) memory) |
| Registers | OPENBOARD(registers) |
| DSP blocks | OPENBOARD(dsp) |
| Block RAM | OPENBOARD(bram) |

The release before: 13,712 LUTs, 6,069 registers, 4 DSP blocks, 2 x 36 Kbit and 2 x 18 Kbit of block RAM at 105 MHz.

## 8. Reproducing the results

```bash
./run_tests.sh                                  # section 2, needs Verilator and a RISC-V GCC
fpga/arty_bench/bench.sh -f OPENBOARD(clock)   # CoreMark on the board
fpga/arty_bench/bench.sh -b dhrystone -f OPENBOARD(clock)   # Dhrystone on the board
```

The architecture tests and the comparison with Spike are described in [verif/README.md](verif/README.md).
