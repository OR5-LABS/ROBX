# Verification and test report: ROBX

## 1. Summary

ROBX is an out-of-order RV32IMAC core with Zicsr, Zifencei and the counters `cycle` and `instret`, in machine mode. The results belong to RTL commit `27decbe`;
later commits change only comments in `rtl/` and `shared/`. Results of the release before, RTL `eb6051c`, carry its name. The two
differ in the fetch unit: `27decbe` adds the tagged predictor tables.

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | All test scripts of the repository | 9 scripts | **9 / 9** | [2](#2-repository-regression) |
| Directed programs | Devices, traps, CSRs, counters, interrupts, returns | 18 programs | **18 / 18** | [3](#3-directed-tests) |
| Architecture tests, `mtime` every second clock | Every instruction group, traps, CSRs, interrupts | 145 programs | **145 / 145** | [4](#4-risc-v-architecture-tests) |
| The same, `mtime` every clock | | 145 programs | 144 / 145 | [4](#4-risc-v-architecture-tests) |
| Random programs against Spike | Every retired instruction and the machine state | 77,282,157 instructions | 0 differences | [5](#5-random-programs-against-spike) |
| Independent review, own seeds and configurations | The same | 6,180,184 instructions | 0 differences | [5](#5-random-programs-against-spike) |
| Reorder buffer instructions | Six custom instructions against a separate reference | 1,371,584 of them | 0 differences | [5](#5-random-programs-against-spike) |
| Upstream `riscv-tests` | `rv32ui`, `um`, `ua`, `uc`, `mi` | 78 programs | 76 / 78 | [6](#6-upstream-riscv-tests) |
| Debug halts at random moments | No instruction lost or repeated | 457,149 halts | 0 failures | [7](#7-debug-halts-resets-and-fetch-corrections) |
| Debug halts during fetch corrections | The same, against a core that is never halted | 305,186 halts | 0 differences | [7](#7-debug-halts-resets-and-fetch-corrections) |
| Resets during fetch corrections | The same | 4,800 resets | 120 / 120 runs | [7](#7-debug-halts-resets-and-fetch-corrections) |
| All instruction codes | Legal codes run, all others trap | 2^30 32-bit codes, all 16-bit codes | no error | [8](#8-check-of-all-instruction-codes) |
| Planted bugs | The random programs notice an error in the RTL | 98 | 91 found, 7 without a wrong result | [9](#9-test-bench-quality) |
| CoreMark, Dhrystone on the board | Self-checking benchmarks | 11.76 s and 4.04 s | validated | [10](#10-benchmarks-on-the-board) |
| Embench 1.0 in simulation | Self-checking benchmarks | 19 programs, 2 instruction sets | all results right | [11](#11-benchmarks-in-simulation) |

**Versions.** Verilator 5.036, xPack GCC 14.2.0, Spike `7d673bd`, `riscv-arch-test` `ff048d2` with Sail 0.17.1 and GCC 15.2.0-1,
`riscv-tests` `d11abcf`, AMD Vivado 2023.2.

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`.

| Script | What it checks | PASS lines | Expected FAIL lines | Result |
| :--- | :--- | :---: | :---: | :---: |
| `build.sh` | Smoke program: ALU, multiply and divide with dependent and independent readers, loads and stores, reorder buffer instructions | 1 | 0 | pass |
| `build_rob.sh` | From outside the core: instructions finish out of order, retire in order, are thrown away behind a wrong prediction, and nothing behind a trap happens | 1 | 0 | pass |
| `build_perf.sh` | A loop of multiplies, divides and branches ends with the right result; prints the cycle count | 1 | 0 | pass |
| `build_predict.sh` | The tagged predictor tables correct the fetch: right results, and every kind of correction occurs | 1 | 0 | pass |
| `build_target_list.sh` | A correction by the tables fills the list of predicted targets: the same instructions and results as a core without tables | 2 | 0 | pass |
| `build_rvfi.sh` | Consistency of the retirement trace of both channels, and a negative control | 2 | 0 | pass |
| `run_debug.sh` | Halt, register read and write, resume, with a check that must fail | 1 | 2 | pass |
| `run_halt_predict.sh` | Halts and resumes at random moments while the tables correct the fetch: the same instructions and results as a core that is never halted; memories that answer at once and at random | 2 | 0 | pass |
| `run_directed.sh` | Defects found, interrupts, CSRs, counters | 18 | 0 | pass |

The two FAIL lines of `run_debug.sh` belong to its negative control: a comparison with a wrong value that must fail.

## 3. Directed tests

`run_directed.sh` runs the programs in `sw/directed/`. Each stores 1 to `tohost` when all its checks are right. All 18 pass.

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

`device_order` fails on commit `40df2ff`, the version with the defect, and passes since the fix (section 14).

The other scripts of section 2 run these programs:

| Program | Checks |
| :--- | :--- |
| `robx_smoke` | ALU, multiply, divide, loads, stores, two writes of one register, `x0`, division by zero, reorder buffer instructions |
| `robx_rob` | Out-of-order completion with commit in program order, recovery from a wrong prediction, precise trap |
| `robx_bench` | Loop of multiplies, divides and branches; prints cycles, wrong predictions and cycles with a full reorder buffer |
| `robx_predict`, `robx_halt_predict`, `robx_target_list` | Corrections of the fetch by the tagged tables, see section 7 |

## 4. RISC-V architecture tests

`riscv-arch-test` `ff048d2`, reference model Sail 0.17.1, GCC 15.2.0-1. Declared configuration: RV32IMAC, Zicsr, Zifencei, Zicntr, machine
mode, timer, software and external interrupt. Every program compares its results with values computed by the Sail model.

| Group | `IRQ_EN=1` | `IRQ_EN=0` |
| :--- | :---: | :---: |
| I | 39 / 39 | 39 / 39 |
| M, Zmmul | 12 / 12 | 12 / 12 |
| Zaamo, Zalrsc | 11 / 11 | 11 / 11 |
| Zca | 26 / 26 | 26 / 26 |
| Zicsr, Zicntr, Zifencei | 9 / 9 | 9 / 9 |
| Exceptions | 7 / 7 | 7 / 7 |
| Machine-mode CSRs and trap return (Sm) | 29 / 29 | 29 / 29 |
| Interrupts | 12 / 12 | 12 / 12 |
| **Total, `mtime` every second clock** | **145 / 145** | **145 / 145** |
| Total, `mtime` every clock | 144 / 145 | 144 / 145 |

`IRQ_EN=0` is a core without interrupt inputs, with test programs generated for it. With `mtime` advancing every clock
`Sm_Zicntr_mtime` reports a difference: it writes `mtime` and expects `time` to read less than 100 ticks more. A read of `time` traps,
the trap handler of the test reads `mtime`, and that takes about 130 clocks. The rate of `mtime` belongs to the platform.

Set-up: [verif/README.md](verif/README.md).

## 5. Random programs against Spike

Random programs run at the same time on the RTL and on Spike, the RISC-V reference simulator (`verif/spike/`).

| Compared | When |
| :--- | :--- |
| Address, encoding, trap, destination register and value, stored words and their order, next address, source registers | every retired instruction |
| `mstatus`, `mie`, `mtvec`, `mscratch`, `mepc`, `mcause`, `mtval`, `minstret` | every cycle |
| Cause and return address of each interrupt | every interrupt |
| The whole memory | end of each program |

The programs contain 16-bit and 32-bit code, misaligned accesses, atomics, traps, CSR accesses, encodings that do not exist, self-modifying code with
`FENCE.I`, device regions, calls inside calls, values used directly after they are produced, and runs of instructions that keep
each queue, the load queue, the store queue and the reorder buffer full. Three seeds in four run with random interrupts. Half of the
instructions run with a data memory that answers in the next cycle, half with random answer times: up to eight loads on the way,
writes and fetches wait at random.

| Run | Seeds | Instructions | Traps | Interrupts | Reorder buffer instructions | Differences |
| :--- | :--- | ---: | ---: | ---: | ---: | :---: |
| 1 | 21000000 to 21000899, 21500000 to 21500899 | 10,800,327 | 190,364 | 465,370 | 58,584 | 0 |
| 2 | 31000000 to 31004199, 31500000 to 31504199 | 50,401,518 | 902,131 | 2,173,742 | 266,619 | 0 |
| 3, many reorder buffer instructions | 37500000 to 37500239, 38000000 to 38000239 | 4,800,116 | 54,126 | 177,582 | 683,266 | 0 |
| 4, many reorder buffer instructions | 38600000 to 38600239, 39100000 to 39100239 | 4,800,101 | 54,893 | 180,297 | 688,318 | 0 |
| 5, with the rule for the fetch | 20000000 to 20000209, 20500000 to 20500209 | 5,040,074 | 91,130 | 208,645 | 27,304 | 0 |
| 6, small predictor tables | 21000000 to 21000059, 21500000 to 21500059 | 1,440,021 | 26,086 | 67,481 | 8,066 | 0 |
| **Sum** | | **77,282,157** | | | | **0** |

Run 6 uses tagged tables with 2 x 4 entries and a target buffer of 16 entries with 2-bit tags, so that entries of different branches
collide.

**States reached** in run 2:

| State | Times |
| :--- | ---: |
| An interrupt directly after the CSR write or `MRET` that enables it | 1,671,069 |
| Older instructions retire while an interrupt waits, cycles | 882,448 |
| A load waits for a full load queue, cycles | 731,986 |
| A store waits for a full store queue, cycles | 317,648 |
| An instruction waits for a full reorder buffer, cycles | 418,294 |
| A queue has one free place and both instructions want it: ALU and branch queue | 105,272 |
| The same, ALU and multiply/divide queue | 112,919 |
| The same, load and store queue | 1,248,562 |
| A store executes in the cycle in which the wrong path is thrown away | 67,358 |
| A device read waits for older stores or instructions | 229,232 |
| Fetch starts an instruction again without prediction, cycles | 44,484 |
| A plain instruction is predicted as a jump | 24,656 |
| A `JALR` is predicted at an address that is wrong only above bit 15 | 418,799 |
| The same for a return | 109,725 |

**Accepted differences.** The specification leaves these open; the bench counts each. Run 2:

| Behaviour of ROBX | Times |
| :--- | ---: |
| `SC.W` fails after another store of this hart since `LR.W` | 12,445 |
| Misaligned `LR`, `SC`, AMO: misaligned exception, Spike an access fault | 55,195 |
| `mcycle` counts clock cycles | 6,291 |
| `mtvec.MODE` reads 0, direct mode | 4,200 |
| `mhpmcounter3..6` and `mhpmevent3..6` hold values, Spike reads zero | 2,573 |
| `marchid` is chosen by the implementation | 1,423 |
| `mip` shows the interrupt lines | 526 |

For `SC.W` the bench requires the failure.

**Devices.** The bench checks that a device region is read only for the oldest instruction, after all older stores,
and never for an instruction that is thrown away.

**Fetch.** In runs 5 and 6 the bench requires in every cycle that the halfword buffer, its count and the list of predicted targets fit together:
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

**Reorder buffer instructions.** A reference written from the definitions in [docs/design-notes.md](docs/design-notes.md#reorder-buffer-instructions)
keeps its own list of the instructions in flight and computes every result (`verif/spike/robref.h`): 1,371,584 of them in the 9,600,217 instructions of runs 3
and 4, 0 differences. The programs mix them with divides, multiplies, loads and wrong predictions, so the values change from cycle
to cycle.

**Independent review.** A second set of runs with other seeds and configurations, 6,000 instructions for each seed:

| Configuration | Seeds | Instructions | Traps | Interrupts | Differences |
| :--- | :--- | ---: | ---: | ---: | :---: |
| Default, random answer times | 61500000 to 61500199 | 1,200,030 | 20,926 | 55,849 | 0 |
| Tagged tables with 2 x 2 entries | 62000000 to 62000199 | 1,200,037 | 21,926 | 51,375 | 0 |
| Tables that answer at random, target buffer of 16 entries with 2-bit tags, random answer times | 63500000 to 63500149 | 900,025 | 15,713 | 43,152 | 0 |
| Tables that answer at random | 63000000 to 63000149 | 900,023 | 16,585 | 35,373 | 0 |
| Tagged tables with 2 x 4 entries, target buffer of 16 entries with 2-bit tags, random answer times | 62500000 to 62500149 | 900,029 | 15,964 | 41,956 | 0 |
| One tagged table (TAGE_N=1), random answer times | 67500000 to 67500059 | 360,015 | 6,152 | 16,320 | 0 |
| Two tagged tables (TAGE_N=2) | 67000000 to 67000059 | 360,015 | 6,629 | 13,894 | 0 |
| TAGE_BIM=1, random answer times | 66500000 to 66500059 | 360,010 | 6,760 | 15,640 | 0 |
| **Sum** | | **6,180,184** | | | **0** |

"Tables that answer at random" is a copy of the RTL in which the lookup gives random answers: every prediction may be wrong, the results stay right.
With `TAGE_N=0` the core needs the same number of cycles as RTL `eb6051c`: 720,022 instructions on the same seeds, CoreMark with
447,946 cycles and Dhrystone with 206,555 cycles in both.

## 6. Upstream riscv-tests

`riscv-tests` `d11abcf`, with `IRQ_EN=1` and with `IRQ_EN=0`:

| Group | Passed |
| :--- | :---: |
| `rv32ui` | 43 / 43 |
| `rv32um` | 8 / 8 |
| `rv32ua` | 10 / 10 |
| `rv32uc` | 1 / 1 |
| `rv32mi` | 14 / 16 |
| **Total** | **76 / 78** |

| Program | Reason |
| :--- | :--- |
| `rv32mi/breakpoint` | For cores with trigger registers |
| `rv32mi/pmpaddr` | For cores with physical memory protection |

## 7. Debug halts, resets and fetch corrections

**Halts at random moments.** `halt_stress` with `tb/tb_robx_halt.sv`: 200 rounds of an atomic increment, multiply, divide, call, trap and
misaligned access, halted and resumed at random moments. 400 patterns, 457,149 halts, 0 failures.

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

**Halts during corrections.** `halt_stress` (457,149 halts, the same number on the release before) runs a program without corrections;
`run_halt_predict.sh` is the test for halts during them. A planted error in the address at which the core goes on after such a halt is
found by it in 20 of 20 patterns. It runs two cores with the same program, one
halted again and again, the other never halted and without tables, and compares every retired instruction. A third of the halts waits
for a correction. The regression runs 4 patterns with each kind of memory; the full run had 100:

| Memory | Patterns | Halts | Corrections | Halts requested during a correction | Instructions | Differences |
| :--- | :---: | ---: | ---: | ---: | ---: | :---: |
| answers at once | 100 / 100 | 137,992 | 197,676 | 15,812 | 2,311,700 | 0 |
| random answer times | 100 / 100 | 167,194 | 255,893 | 18,240 | 2,311,701 | 0 |

**Full list of targets.** The list holds four predicted targets. `build_target_list.sh` reaches the state in which a
correction adds the fourth: 47 to 66 times in each of six programs, 791,248 instructions together, 0 differences
from a core without tables. The regression runs two of the programs.

**Resets.** The review reset the core at random moments of the same program and compared the run after it: 120 of 120 runs pass, 4,800 resets,
2,502 of them during a correction. Halts with tables that answer at random: 60 of 60 patterns, 116,472 halts, 163,596 corrections, 0 differences.

## 8. Check of all instruction codes

Every code goes through the decoder of the core, and its illegal-instruction signal is compared with the list of instructions made from
`riscv-opcodes`; the list itself was compared with Spike. Run on RTL `eb6051c`; the decoder and the expander of 16-bit instructions are the same in `27decbe`.

| Codes | Declared instruction set | Codes that run without being an instruction | Instructions that trap |
| :--- | :--- | :---: | :---: |
| All 2^30 32-bit codes | RV32IMAC_Zicsr_Zifencei and the six reorder buffer instructions | 0 | 0 |
| All 16-bit codes | Zca | 0 | 0 |

## 9. Test bench quality

**Planted bugs.** 98 errors were put into copies of the RTL, one at a time, and the random programs of section 5 ran on each.

| Part | Planted | Found | No wrong result possible |
| :--- | ---: | ---: | ---: |
| Renaming | 11 | 11 | 0 |
| Instruction queues | 12 | 9 | 3 |
| Result register of multiply, divide and ALU | 5 | 5 | 0 |
| Wrong predictions and recovery | 8 | 8 | 0 |
| Reorder buffer | 4 | 4 | 0 |
| Store queue | 10 | 9 | 1 |
| Loads | 6 | 6 | 0 |
| Devices | 4 | 4 | 0 |
| Fetch | 3 | 2 | 1 |
| Branches, atomics, CSRs, traps, interrupts | 10 | 9 | 1 |
| Reorder buffer instructions | 5 | 5 | 0 |
| Correction by the tagged tables | 20 | 19 | 1 |
| **Sum** | **98** | **91** | **7** |

The seven without a wrong result:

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

The review planted five more errors in the fetch: a wrong address after a halt, found by `run_halt_predict.sh`; a list of targets that
takes a fifth entry, found by the test with a full list; and three errors in the place of a branch, found by the random programs.

**Negative controls.** `build_rvfi.sh` gives the trace checker a wrong next address, and `run_debug.sh` compares a register with a wrong value. Both
must report the error for the script to pass.

## 10. Benchmarks on the board

Digilent Arty A7-100T at 110 MHz, code and data in on-chip block RAM, xPack GCC 14.2.0, `-march=rv32im_zicsr`.
CoreMark uses the unmodified EEMBC sources. Dhrystone 2.1 is built without inlining. Both check their results and print them over the UART.

| Benchmark | Run | Cycles | Time from cycles | Time measured by the PC | Score |
| :--- | :--- | ---: | ---: | ---: | :--- |
| CoreMark 1.0 | 7,700 iterations, CRCs correct | 1,293,502,235 | 11.76 s | 11.76 s | **5.953 CoreMark/MHz** (654.8 CoreMark) |
| Dhrystone 2.1 | 2,200,000 runs | 444,400,261 | 4.04 s | 4.05 s | **2.818 DMIPS/MHz** (309.9 DMIPS) |

The scores are computed from the cycle counts and rounded.

The time measured by the PC is the interval between the UART lines printed at the start and at the
end of the run.

**Compiler options.** CoreMark: `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`. Dhrystone: `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`.

| CoreMark check | Value |
| :--- | :--- |
| Seed CRC | `0xe9f5` |
| List, matrix, state CRC | `0xe714`, `0x1fd7`, `0x8e3a` |
| Final CRC, 7,700 iterations | `0x33ff` |

| Version | Clock | CoreMark | Dhrystone |
| :--- | :---: | :---: | :---: |
| This version | 110 MHz | 5.953 per MHz, 654.8 | 2.818 DMIPS/MHz, 309.9 DMIPS |
| Release before | 105 MHz | 5.571 per MHz, 584.9 | 2.818 DMIPS/MHz, 295.8 DMIPS |

**Board and short simulation.** The same three versions on the board (the two with tables at 110 MHz, the release before at
105 MHz) and in a simulation of 2 iterations of CoreMark and 600 runs of Dhrystone. In brackets: against the release before.

| | CoreMark/MHz, board | CoreMark/MHz, short simulation | DMIPS/MHz, board | DMIPS/MHz, short simulation |
| :--- | :---: | :---: | :---: | :---: |
| Release before | 5.571 | 5.367 | 2.818 | 2.825 |
| **Default (`TAGE_BIM=0`)** | **5.953 (+6.9 %)** | 5.672 (+5.7 %) | **2.818 (0.0 %)** | 2.825 (0.0 %) |
| `TAGE_BIM=1` | 5.831 (+4.7 %) | 5.740 (+7.0 %) | 2.803 (-0.5 %) | 2.811 (-0.5 %) |

The two differ in both directions: the default gains more on the board, `TAGE_BIM=1` less. On the board the default is the
best in CoreMark, and in Dhrystone it equals the release before.

## 11. Benchmarks in simulation

The benchmark SoC of section 10 in Verilator.

**Wrong predictions** in 2 iterations of CoreMark and 600 runs of Dhrystone:

| CoreMark 2 iterations, Dhrystone 600 runs | CoreMark/MHz | Wrong branches | DMIPS/MHz | Wrong branches |
| :--- | :---: | ---: | :---: | ---: |
| Release before, or `TAGE_N=0` (the same number of cycles) | 5.367 | 13,049 of 115,771 | 2.825 | 556 of 32,522 |
| This version | **5.672** | 9,567 of 115,782 | **2.825** | 310 of 32,602 |
| `TAGE_BIM=1` | 5.740 | 8,398 of 115,833 | 2.811 | 239 of 32,639 |

### Embench in simulation

Embench 1.0, 19 programs, GCC 14.2.0, `-O2 -mcmodel=medany -ffunction-sections -fdata-sections`, `CPU_MHZ=1`, `WARMUP_HEAT=1`, on the
benchmark SoC. Cycles of the timed part.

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

"Faster" is cycles before divided by cycles now, minus 1. With `TAGE_BIM=1` the means are +0.5 % and +1.0 %.

Embench on the release before with other options, score relative to the Embench reference (Cortex-M4) per MHz, geometric mean of the 19 programs:

| Options | `rv32im` | `rv32imac` |
| :--- | :---: | :---: |
| `-O2`, options of the table above | 1.744 | 1.608 |
| `-O2 -ffunction-sections` | 1.738 | 1.596 |
| `-O3 -ffunction-sections` | 1.983 | 1.828 |

Repeated runs of `crc32` and `nsichneu` gave the same cycle counts, and with four times the work the cycles for each unit of work stayed within 0.023 %.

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

## 12. FPGA implementation

AMD Vivado 2023.2, `xc7a100tcsg324-1`, benchmark SoC after place and route with `fpga/arty_bench/scripts/build.tcl`, which made the bitstream that
ran on the board.

| | This version | Release before |
| :--- | ---: | ---: |
| Clock | 110 MHz | 105 MHz |
| Worst setup slack | +0.251 ns | +0.392 ns |
| Worst hold slack | +0.035 ns | +0.070 ns |
| LUTs of the core | 15,648 | 13,712 |
| Registers | 6,417 | 6,069 |
| DSP blocks | 4 | 4 |
| Block RAM | 2 x 36 Kbit, 2 x 18 Kbit | 2 x 36 Kbit, 2 x 18 Kbit |

Parts of the core, this version:

| Part | LUTs | of these memory | Registers |
| :--- | ---: | ---: | ---: |
| Core | 15,648 | 928 | 6,417 |
| Fetch unit with the predictor | 7,762 | 356 | 1,611 |
| of it the tagged tables | 570 | 312 | 117 |
| Queue of ALU and branches | 1,207 | 0 | 1,016 |
| Queue of ALU, multiply, divide | 930 | 0 | 440 |
| Queue of loads and stores | 949 | 0 | 452 |
| CSR file | 972 | 0 | 578 |
| Divider | 591 | 0 | 236 |

## 13. Tool versions of the regression

| Round | Verilator | RISC-V GCC | Result |
| :--- | :--- | :--- | :---: |
| Main round | 5.036 | 14.2.0 | 9 / 9 scripts |
| Versions of the GitHub test (Ubuntu 24.04) | 5.020 | 13.2.0 | 9 / 9 scripts |

## 14. Errors found and fixed

| Error | Found by | Fixed in | Test that covers it |
| :--- | :--- | :--- | :--- |
| A load from a device register took the value of an older store from the store queue | Architecture test `Sm_Zicntr_mtime` | `b714b6a` | `device_order`, random programs with device regions |
| A queue with exactly one free place took the younger of two instructions | CoreMark in simulation | before `eb6051c`, in uncommitted RTL | Random programs that keep every queue full |

## 15. Reproducing the results

```bash
./run_tests.sh                                  # section 2, needs Verilator and a RISC-V GCC
./run_halt_predict.sh 100                       # section 7, the full run
./build_target_list.sh 6                        # section 7, all six programs
fpga/arty_bench/bench.sh -f 110                 # section 10, CoreMark on the board
fpga/arty_bench/bench.sh -b dhrystone -f 110    # section 10, Dhrystone on the board
VARGS=-GDLAT=5 fpga/arty_bench/sim.sh <firmware.mem>    # section 11, data memory with 5 cycles
```

The architecture tests and the comparison with Spike: [verif/README.md](verif/README.md).
