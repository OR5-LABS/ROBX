#!/usr/bin/env bash
# Build & run the ROBX RISC-V Debug-Module testbench (-DRISCV_DEBUG) under Verilator.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl
mkdir -p sim
echo "Compiling (RISCV_DEBUG)..."
ivl_build sim/tb_robx_debug -DRISCV_DEBUG -I "$G" -I rtl \
  $CORE \
  tb/tb_robx_debug.sv

echo "==== Debug Module (halt + read + write + resume, embedded negative control) ===="
run_check '^DEBUG: PASS$' 'DEBUG: FAIL|FATAL' "$VVP" -n sim/tb_robx_debug
