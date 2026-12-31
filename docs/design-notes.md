# ROBX - design notes

ROBX executes instructions out of program order and retires them in order. Two instructions per
cycle are fetched, renamed and retired; up to three start per cycle. All memories are clocked, and
the data memory may take any number of cycles to answer.

## Pipeline

| Stage | Work |
|---|---|
| F1 | Reads a block of two neighbouring words. The block RAM predictor alone decides which block comes next; one cycle later the tagged tables may correct it |
| F2 | Cuts up to two instructions of 16 or 32 bits out of the halfword buffer and expands them |
| D | Takes one or two instructions, renames their registers, reads the operands that exist, and puts the instructions into the reorder buffer and into a queue |
| S | Each queue selects its oldest instruction whose operands are ready |
| X | Queue 0: ALU, compare unit, jumps. Queue 1: ALU, multiplier, divider. Queue 2: address of loads and stores |
| W | Result registers. They feed waiting instructions, the newest-value memories and the reorder buffer |
| C | Up to two finished instructions leave the reorder buffer in program order and write the register file |

## Branch prediction

The prediction has two steps.

**Step 1, block RAM.** One target entry for each word (1,024) and one 2-bit counter for each word (8,192, index mixed
with the outcomes of the last 12 executed branches). They are read with the address of the instruction memory, and what
they say decides alone which block is read next. Nothing else lies between two memory accesses.

**Step 2, tagged tables.** Three tables with 2 x 128 entries each, one bank for even and one for odd words, in LUT RAM.
An entry holds an 8-bit tag, a 3-bit counter and a 2-bit usefulness value. Index and tag are the address of the word
mixed with the last 6, 14 or 35 bits of the history. The table with the longest history that has the tag decides; an
entry that is new and has not been useful yet is passed over. If no table has the tag, step 1 stays as it is.

**Why the correction comes one cycle later.** The slowest paths of the release before start at the block RAM of the
predictor; one group of them goes through the choice of the target to the address of the instruction memory. The history of a block is complete
only when the block before it has been predicted, so a lookup in the same cycle would come behind that path. The
tables are therefore looked up from registers while the block is on the memory outputs, and the answer ends in a
register. If it differs from step 1, the next cycle corrects the fetch. This costs one fetch cycle. In a cycle
model of the core the first lost cycle costs the default 0.6 % CoreMark per MHz, a second one another 0.7 %; with `TAGE_BIM=1`, which
corrects more often, 1.5 % and 1.7 %.

**The correction** (signal `ovr` in `robx_fetch.sv`) does five things in one cycle, in which nothing enters or leaves the
halfword buffer:

| Part | To taken | To not taken |
|---|---|---|
| Fetch address | the target of the branch | the halfword after the branch |
| Halfword buffer | ends behind the branch, flag "taken" set | ends behind the branch already, flag cleared |
| List of targets | gains one, or its last one is replaced if the second word was predicted as a transfer | loses the last one |
| Return stack | a call or return of the second word is undone | unchanged |
| History | that of the block before, plus this branch | that of the block before |

A correction by the core, or a fetch that has to start an instruction again, goes first; the buffer is emptied then and `ovr` has
no effect. The other side of a branch needs no table: it is the target if step 1 said not taken, otherwise the next halfword.

**History.** One bit for each taken jump, branch, call or return, made of its target address. A block has at most one
taken transfer, so the history moves by at most one place for a block. Three copies exist: of the block on the memory
outputs, of the block before, and of what has executed. A correction by the core copies the last one.

**Training.** Branches execute in program order. The fetch unit computes index and tag again from the history of the executed
transfers, so nothing travels through the core with a branch. A branch takes two cycles, one more can wait, and a third in
direct succession is not learned.

A prediction is never trusted: execute compares direction and target of every jump. What must be exact is that the
halfword buffer, the list of targets and the fetch address describe the same path, and that a debug halt during a correction
goes on at the right address. This is what the new tests aim at ([tests.md](../tests.md)).

### What was tried

Three versions ran on the board (CoreMark for more than 10 seconds, the two with tables at 110 MHz, the release before at
105 MHz) and in a **short simulation** of the benchmark SoC (CoreMark 2 iterations, Dhrystone 600 runs). In brackets: against the
release before.

| | CoreMark/MHz, board | CoreMark/MHz, short simulation | DMIPS/MHz, board | DMIPS/MHz, short simulation |
| :--- | :---: | :---: | :---: | :---: |
| Release before | 5.570 | 5.367 | 2.817 | 2.825 |
| **Default (`TAGE_BIM=0`)** | **5.952 (+6.9 %)** | 5.672 (+5.7 %) | **2.817 (0.0 %)** | 2.825 (0.0 %) |
| `TAGE_BIM=1` | 5.831 (+4.7 %) | 5.740 (+7.0 %) | 2.803 (-0.5 %) | 2.811 (-0.5 %) |

The two measurements differ in both directions: the default gains more on the board than in the short simulation, `TAGE_BIM=1`
gains less. On the board the default is the best of the three in CoreMark, and equal to the release before in Dhrystone. The cause
of the difference has not been examined.

The other variants were measured **only in the short simulation**. It puts `TAGE_BIM=1` in front of the
default, the board does the opposite, so small differences in this table do not say which variant is better in a long run:

| Variant | CoreMark/MHz | Wrong branches | Corrections | DMIPS/MHz |
|---|---:|---:|---:|---:|
| no tables (`TAGE_N=0`, release before) | 5.367 | 13,049 of 115,771 | 0 | 2.825 |
| **default: 3 tables, 256 entries, 6/14/35** | **5.672** | 9,567 | 5,661 | **2.825** |
| 2-bit counters without history (`TAGE_BIM=1`) | 5.740 | 8,398 | 8,287 | 2.811 |
| the same, 1 table, history 14 | 5.568 | 10,225 | 4,431 | 2.811 |
| the same, 2 tables, 8/20 | 5.625 | 9,524 | 6,556 | 2.811 |
| the same, 3 tables of 128 entries | 5.669 | 9,180 | 7,161 | 2.811 |
| the same, 3 tables of 512 entries | 5.772 | 8,031 | 8,662 | 2.811 |
| the same, 3 tables, 4/12/35 | 5.713 | 8,643 | 8,753 | 2.811 |

- **Why `TAGE_BIM=0` is the default.** It is ahead on the board in CoreMark and in Dhrystone. In Embench (19 programs, simulation) the default is 1.6 % (RV32IM)
  and 2.0 % (RV32IMAC) faster than the release before, `TAGE_BIM=1` only 0.5 % and 1.0 %, with two programs about 5 %
  slower. A likely reason: counters with history predict short loops with a fixed count well; without it the tables have to
  correct them, and each correction costs a cycle.
- 512 entries bring 0.6 % CoreMark in the short simulation (with `TAGE_BIM=1`) for twice the memory.
- Four tables were tried only in the cycle model: 0.8 % CoreMark more than three.

### Weak spots

- **`aha-mont64`** (Embench) is 5.5 % slower as RV32IM: 80,837 wrong branches instead of 62,701. As RV32IMAC it is 6.9 %
  faster. The cause has not been found. One history bit for a taken jump may be too little to tell its paths apart.
- **`nettle-aes`** is 0.4 % (RV32IM) and 0.6 % (RV32IMAC) slower: 1,515 wrong branches instead of 501, and 2,618 instead of 728.
- The tables are not cleared by reset. Old contents cost time, never correctness.
- A branch that is not in the target buffer cannot be corrected to taken; its target is not known.

## Renaming

For each register a table entry says whether its newest value is still being computed, and by which
reorder buffer entry, or where the value is: in the register file, or in the newest-value memory of one
of the three result registers. An instruction in D takes the value or the number of the entry that
will deliver it. So two writers of the same register never wait for each other.

A result is written to its newest-value memory only if no younger instruction has renamed the register
since.

## Queues

- Three queues of four instructions. Operands sit in the queue with their values, so there is no
  register read stage between selection and execution.
- A producer announces its result two cycles before the result register holds it. A reader can leave its
  queue in the next cycle and takes the value from the result register in X. Dependent ALU instructions
  run in consecutive cycles; a load is used one cycle later than an ALU result.
- ALU instructions go to the queue where fewer wait. Branches and jumps execute in program order among
  themselves, and so do loads and stores.
- Behind a multiply no ALU instruction leaves queue 1 for one cycle, because a product needs the
  result register one cycle later. A finished divide waits for a free cycle.

## Reorder buffer and wrong predictions

- 16 entries, two retired per cycle.
- A wrong branch corrects the fetch from a register in the next cycle. What was dispatched behind it is
  thrown away when the branch retires; until then nothing new is dispatched. The first instruction of
  the right path needs four cycles to reach D, so this wait is usually hidden.
- After such a flush every register's newest value is in the register file. No copies of the rename
  table are needed.

## Loads and stores

- A store writes its address and data into the store queue (4 places) when it executes, and memory after
  it has retired. The data port has a read side and a write side; loads do not wait for stores.
- Loads and stores compute their addresses in program order, so a load knows the address of every older
  store. It takes each byte from the youngest store in the queue that has it, otherwise from memory.
- Up to eight loads can be on the way to a slow memory. Instructions that do not need them go on.
- An access that crosses a word boundary is split in two; it never traps.
- **Devices.** `IO_REGION` has one bit for each top address digit. A load from such a region waits
  until it is the oldest instruction and the store queue is empty. Devices see each access once, in program
  order, and never a load from a wrong path. The region is found from the base register: a base less than
  16 MB in front of a device region with a positive offset, or less than 16 MB behind it with a negative
  offset, counts as a device too.
- **LR and SC.** The reservation covers one word. It ends with any store of this hart that retires after the `LR`,
  with every `SC`, and never by a trap. The specification permits an `SC` to succeed after an own store; here it fails.
- A store reaches its device some cycles after the store instruction. Software that depends on the effect,
  for example clearing an interrupt before `MRET`, needs a `FENCE`.

## Instructions that go alone

CSR and system instructions, `FENCE`, `FENCE.I`, atomics, illegal instructions and interrupts wait until the
reorder buffer and the store queue are empty, and nothing starts until they are done. Nothing else can
trap, so every trap is precise. A CSR instruction takes about four cycles plus the time to empty the reorder
buffer.

## Reorder buffer instructions

Opcode `custom-0` (`0x0B`), R format. All fields that are not listed must be zero; `funct3` 6 and 7
and any other field value trap as illegal instructions.

| Instruction | funct3 | Result |
|---|---|---|
| `SBSNAP rd` | 0 | Bit r is set when the newest value of `xr` is still being computed |
| `SBOOO rd` | 1 | How many instructions have finished while an older one was unfinished |
| `SBBUSY rd, rs1` | 2 | Bit `rs1[4:0]` of the mask that `SBSNAP` shows |
| `SBLATE rd` | 3 | How many finished instructions wait behind an unfinished older one |
| `ROBOCC rd` | 4 | Instructions in the reorder buffer |
| `ROBHID rd` | 5 | Instructions retired since reset, modulo 2^32 |

- They show the state when they pass D: older instructions only. `SBLATE` shows the state two cycles
  earlier; `SBOOO` counts an instruction a few cycles after it has finished.
- `SBOOO` also counts instructions that are thrown away later.
- After a `FENCE` nothing is in flight: `SBSNAP`, `SBLATE` and `ROBOCC` read 0.
- The same values are on the output ports `sb_busy_mask`, `sb_ooo_count`, `rob_late`, `rob_occupancy`,
  `rob_commit_id`.

## Differences from the earlier ROBX

| Earlier core | Now |
|---|---|
| RV32IM with compressed and atomic instructions, no CSR file, `ECALL` and `EBREAK` trap to address 0 | RV32IMAC_Zicsr_Zifencei_Zicntr, machine mode, `mtvec`, three interrupts |
| Combinational memories | Clocked memories, any answer time for data |
| One instruction per cycle, issued in order | Two per cycle, issued out of order |
| `SBSNAP`, `SBBUSY`: busy until the writer retired | Busy until the value exists |
| `SBLATE`: state when the instruction issued, after older branches | State when it passes D |
| Unknown and reserved encodings executed as something else or ignored | They trap |
| One RVFI channel, always present; one retire port | Two channels with `-DRISCV_FORMAL`; two retire ports |
| Stores visible to devices when they retire | Some cycles later; `FENCE` waits for them |
| 64-bit variant `robx64_core`, experimental | Removed: it was never tested to the level of this core |

The debug port (halt, resume, register access) is unchanged.

## Parameters

| Parameter | Default | Meaning |
|---|---|---|
| `RESET_PC` | 0 | first instruction |
| `RVC_PAIR` | 1 | 16-bit instructions can be paired in fetch |
| `IRQ_EN` | 1 | timer, software and external interrupt; with 0 `mie` reads zero |
| `IMEM_WAIT` | 0 | use the input `imem_stall` |
| `IO_REGION` | `16'h7E7E` | device regions: all but the top digits 0, 7, 8 and F |
| `SQ_N`, `LQW` | 4, 3 | places in the store queue; log2 of the loads on the way |
| `BTB_BITS`, `BTB_TAG` | 9, 6 | index and tag bits of the target entries |
| `TAGE_N` | 3 | tagged predictor tables, 0 to 3; with 0 the predictor is that of the release before, cycle for cycle |
| `TAGE_BITS` | 7 | index bits of each of the two banks of a table |
| `TAGE_H1`, `TAGE_H2`, `TAGE_H3` | 6, 14, 35 | history lengths, rising |
| `TAGE_BIM` | 0 | 1: the 2-bit counters are read without history |

## Files

```
rtl/robx_pkg.sv      shared types: queue entry, result buses, operand
rtl/robx_fetch.sv    F1, halfword buffer, F2, queue, predictor, tagged tables (robx_tage)
rtl/robx_core.sv     decode, renaming, execution, load and store queue, reorder buffer, traps
rtl/robx_rs.sv       one instruction queue
rtl/robx_alu.sv      ALU
rtl/robx_div.sv      divider, two quotient bits per cycle
rtl/robx_csr.sv      CSR file
rtl/robx_regfile.sv  register file, 4 read and 2 write ports, from LUT memory
rtl/robx_soc.sv      simulation SoC with clocked memories and test devices
```
