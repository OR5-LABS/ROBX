#!/usr/bin/env bash
# Build & run the Garuda RISC-V Debug-Module testbench (-DRISCV_DEBUG).
# Garuda's tb_garuda_debug.sv embeds its negative control (self-guarded, load-bearing),
# so a single run exercises halt + abstract GPR read/write + resume + the neg check.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"; G=shared/gandiva/rtl
mkdir -p sim
echo "Compiling (RISCV_DEBUG)..."
ivl_build sim/tb_garuda_debug -g2012 -DRISCV_DEBUG -I "$G" -I rtl \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/garuda_core.sv tb/tb_garuda_debug.sv

echo "==== Debug Module (halt + read + write + resume, embedded negative control) ===="
run_check '^DEBUG: PASS$' 'DEBUG: FAIL|FATAL' "$VVP" -n sim/tb_garuda_debug
