#!/usr/bin/env bash
# Build & run the Garuda64 (RV64IM) directed smoke under Verilator.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
PYTHON="${PYTHON:-python3}"
mkdir -p sim programs/build

"$GCC" -march=rv64im -mabi=lp64 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/garuda64_smoke.S -o programs/build/garuda64_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/garuda64_smoke.elf programs/build/garuda64_smoke.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/garuda64_smoke.bin programs/build/garuda64_smoke.hex

echo "Building Garuda64 SoC (RV64 garuda64_core, XLEN=64)..."
ivl_build sim/tb_garuda64 -g2012 -I rtl \
  rtl/garuda64_core.sv rtl/garuda64_soc.sv tb/tb_garuda64.sv

echo "Running Garuda64 RV64 smoke..."
run_check '^\[TB\] PASS$' '\[TB\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_garuda64 +IMEM="$(pwd)/programs/build/garuda64_smoke.hex"
