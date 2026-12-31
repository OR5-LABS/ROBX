# Certification tests for ROBX

Runs the RISC-V Architectural Certification Tests on the RTL in simulation. The tests check
themselves; their expected values come from the Sail reference model. They are directed tests,
not a full verification. Results are in `results/`, each with the commit it belongs to.

| Path | Purpose |
|---|---|
| `tb/` | The core with a 16 MB clocked RAM (read data one cycle after the address) and test devices (character output, exit, timer, software and external interrupt), an ELF loader and an instruction trace |
| `act/mkconfig.py` | Describes the core to the test suite: the list of its architectural choices |
| `act/run.sh` | Runs every compiled test and counts the results |

The suite itself is not copied here. Needed: riscv-arch-test
`ff048d2af0f435591255c37d2cd07a2f4b2b7c26` with its Python packages in an active virtual
environment, the Sail RISC-V model 0.17.1, GCC 15 and Verilator. `$W` is a work directory on a
file system that can execute files, `$ACT` the riscv-arch-test checkout.

```bash
verif/tb/build.sh . $W/vt                                                    # add -GIRQ_EN=0 for a core without interrupts
python3 verif/act/mkconfig.py $ACT $W/cfg <gcc prefix> <sail_riscv_sim>      # add 0 for a core built with IRQ_EN=0
(cd $ACT && CONFIG_FILES=$W/cfg/test_config.yaml WORKDIR=$W/actwork make)
MTIME=2 verif/act/run.sh $W/vt/obj/vtop $W/actwork/robx/elfs $W/results
```

`MTIME` is the number of clocks for one tick of `mtime`. With `MTIME=1` the test `Sm_Zicntr_mtime` fails; the reason is
in [tests.md](../tests.md), section 3.

## Random programs against Spike

`spike/` runs random programs on the RTL and on Spike (linked as a library) at the same time.
The core retires up to two instructions per cycle; they are compared one after the other in
program order: address, encoding, trap, destination register, stored words, the RVFI report of
the source registers and the next address, and after each cycle `mstatus`, `mie`, `mtvec`,
`mscratch`, `mepc`, `mcause`, `mtval` and `minstret`. Memory is written after the store has retired; the
writes must come in the order of the stores, with the same data. The core chooses the moment of an
interrupt; Spike must take the same interrupt at the same address, and only instructions that were
already in the reorder buffer may retire before an enabled interrupt. One seed in four runs without
interrupts.

| File | Purpose |
|---|---|
| `spike/dut.sv` | Core with one clocked memory; `-GSTALL=1` gives random answer times, `-GSTALL=2 -GLAT=<n>` a fixed one, `-GIO=<16 bits>` sets the device regions, `-GBTB_BITS`/`-GBTB_TAG` shrink the target buffer, `-GTAGE_BITS` the tagged tables, `-GTAGE_N=0` removes them |
| `spike/cosim.cpp` | The comparison; every accepted difference is counted and printed with its reason |
| `spike/robref.h` | Reference of the reorder buffer instructions: keeps its own list of the instructions in flight |
| `spike/core.h` | ISA string, CSR lists, accepted differences |
| `spike/gen.h` | Program generator: compressed code, misaligned accesses, atomics, traps, CSR accesses, interrupt windows, encodings that do not exist, self-modifying code with `FENCE.I`, values used directly after they are produced |
| `spike/ref.h` | Spike as a library |

Needed: Spike `7d673bd` built from source (`$S` source, `$B` build directory).

```bash
verif/spike/run.sh $S $B $W/spike <first seed> <seeds> <instructions per seed>
verif/spike/par.sh $S $B $W/spike <jobs> <first seed> <seeds> <instructions per seed>    # several processes
ROBN=2 verif/spike/par.sh ...                                                              # many reorder buffer instructions
```
