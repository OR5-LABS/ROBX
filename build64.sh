#!/usr/bin/env bash
# Build & run the Garuda64 (RV64IM) directed smoke under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# RV64IM, lp64. No compressed: every instruction is a full 32-bit word.
"$GCC" -march=rv64im -mabi=lp64 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/garuda64_smoke.S -o programs/build/garuda64_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/garuda64_smoke.elf programs/build/garuda64_smoke.bin
python shared/sw/bin2hex.py programs/build/garuda64_smoke.bin programs/build/garuda64_smoke.hex

echo "Building Garuda64 SoC (RV64 garuda64_core, XLEN=64)..."
ivl_build sim/tb_garuda64 -g2012 -I rtl \
  rtl/garuda64_core.sv rtl/garuda64_soc.sv tb/tb_garuda64.sv

echo "Running Garuda64 RV64 smoke..."
run_check '^\[TB\] PASS$' '\[TB\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_garuda64 +IMEM="$(pwd)/programs/build/garuda64_smoke.hex"
