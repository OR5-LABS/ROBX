# ============================================================================
# ROBX Top-Level Makefile
# ============================================================================

SHELL := /usr/bin/env bash
PYTHON ?= python3

.PHONY: all sim test debug rob perf predict rvfi directed clean help

all: sim

sim:
	./build.sh

test:
	./run_tests.sh

debug:
	./run_debug.sh

rob:
	./build_rob.sh

perf:
	./build_perf.sh

predict:
	./build_predict.sh
	./build_target_list.sh
	./run_halt_predict.sh

rvfi:
	./build_rvfi.sh

directed:
	./run_directed.sh

clean:
	rm -rf obj_dir sim
	rm -rf programs/build

help:
	@echo "ROBX Build System"
	@echo "Targets:"
	@echo "  make sim        - Run baseline smoke test in Verilator"
	@echo "  make test       - Run full regression suite (run_tests.sh)"
	@echo "  make debug      - Check debug halt, register access and resume"
	@echo "  make rob        - Check completion order, commit order, recovery and traps"
	@echo "  make perf       - Print the cycle count of a multiply and divide loop"
	@echo "  make predict    - Check the fetch corrections by the tagged predictor tables, also while halting"
	@echo "  make directed   - Run the directed tests"
	@echo "  make rvfi       - Run RISC-V Formal Interface trace verification"
	@echo "  make clean      - Clean all build and simulation artifacts"
