# ============================================================================
# ROBX Top-Level Makefile
# ============================================================================

SHELL := /usr/bin/env bash
PYTHON ?= python3

.PHONY: all sim test debug rob perf rvfi clean help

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

rvfi:
	./build_rvfi.sh

clean:
	rm -rf obj_dir sim
	rm -rf programs/build

help:
	@echo "ROBX Build System"
	@echo "Targets:"
	@echo "  make sim        - Run baseline smoke test in Verilator"
	@echo "  make test       - Run full regression suite (run_tests.sh)"
	@echo "  make debug      - Run RISC-V Debug Module verification suite"
	@echo "  make rob        - Run ROB commit order and trap flush verification"
	@echo "  make perf       - Run Scoreboard performance verification"
	@echo "  make rvfi       - Run RISC-V Formal Interface trace verification"
	@echo "  make clean      - Clean all build and simulation artifacts"
