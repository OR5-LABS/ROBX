# ROBX - design notes

ROBX executes instructions out of program order and retires them in order. Two instructions per
cycle are fetched, renamed and retired; up to three start per cycle. All memories are clocked, and
the data memory may take any number of cycles to answer.

## Pipeline

| Stage | Work |
|---|---|
| F1 | Reads a block of two neighbouring words. The predictor alone decides which block comes next |
| F2 | Cuts up to two instructions of 16 or 32 bits out of the halfword buffer and expands them |
| D | Takes one or two instructions, renames their registers, reads the operands that exist, and puts the instructions into the reorder buffer and into a queue |
| S | Each queue selects its oldest instruction whose operands are ready |
| X | Queue 0: ALU, compare unit, jumps. Queue 1: ALU, multiplier, divider. Queue 2: address of loads and stores |
| W | Result registers. They feed waiting instructions, the newest-value memories and the reorder buffer |
| C | Up to two finished instructions leave the reorder buffer in program order and write the register file |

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

## Files

```
rtl/robx_pkg.sv      shared types: queue entry, result buses, operand
rtl/robx_fetch.sv    F1, halfword buffer, F2, queue, predictor
rtl/robx_core.sv     decode, renaming, execution, load and store queue, reorder buffer, traps
rtl/robx_rs.sv       one instruction queue
rtl/robx_alu.sv      ALU
rtl/robx_div.sv      divider, two quotient bits per cycle
rtl/robx_csr.sv      CSR file
rtl/robx_regfile.sv  register file, 4 read and 2 write ports, from LUT memory
rtl/robx_soc.sv      simulation SoC with clocked memories and test devices
```
