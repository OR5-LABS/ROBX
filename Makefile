# ============================================================================
# ROBX Top-Level Makefile
# ============================================================================

SHELL := /usr/bin/env bash
PYTHON ?= python3

.PHONY: all sim bench coremark dhrystone test isa arch debug rob perf rvfi clean help formal cocotb rand-cosim coverage

all: sim

sim:
	./build.sh

bench: coremark dhrystone

coremark:
	cd coremark && ./run_coremark.sh

dhrystone:
	cd dhrystone && ./run_dhrystone.sh

test:
	./run_tests.sh

isa:
	./run_isa.sh

arch:
	./build.sh arch

debug:
	./run_debug.sh

rob:
	./build_rob.sh

perf:
	./build_perf.sh

rvfi:
	./build_rvfi.sh

clean:
	rm -rf obj_dir sim
	rm -rf programs/build tests/isa/build
	rm -f coremark/src/*.elf coremark/src/*.bin coremark/src/*.hex coremark/src/*.log coremark/src/*.s
	rm -f dhrystone/src/*.elf dhrystone/src/*.bin dhrystone/src/*.hex dhrystone/src/*.log

help:
	@echo "ROBX Build System"
	@echo "Targets:"
	@echo "  make sim        - Run baseline smoke test in Verilator"
	@echo "  make bench      - Run CoreMark and Dhrystone benchmarks"
	@echo "  make coremark   - Run CoreMark 1.0 bare-metal benchmark"
	@echo "  make dhrystone  - Run Dhrystone 2.1 bare-metal benchmark"
	@echo "  make test       - Run full regression suite (run_tests.sh)"
	@echo "  make isa        - Run official RISC-V ISA tests (rv32ui, rv32um, rv64ui, rv64um)"
	@echo "  make debug      - Run RISC-V Debug Module verification suite"
	@echo "  make rob        - Run ROB commit order and trap flush verification"
	@echo "  make perf       - Run Scoreboard performance verification"
	@echo "  make rvfi       - Run RISC-V Formal Interface trace verification"
	@echo "  make clean      - Clean all build and simulation artifacts"

formal:
	chmod +x formal/run_formal.sh && ./formal/run_formal.sh

cocotb:
	mkdir -p sim
	$(MAKE) -C dv/cocotb VLT_VERSION=5.049

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	./tests/run_coverage.sh

