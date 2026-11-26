#!/usr/bin/env bash
# Build & run the ROBX64 (RV64IM) directed smoke under Verilator.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
PYTHON="${PYTHON:-python3}"
mkdir -p sim programs/build

"$GCC" -march=rv64im -mabi=lp64 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/robx64_smoke.S -o programs/build/robx64_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/robx64_smoke.elf programs/build/robx64_smoke.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/robx64_smoke.bin programs/build/robx64_smoke.hex

echo "Building ROBX64 SoC (RV64 robx64_core, XLEN=64)..."
ivl_build sim/tb_robx64 -g2012 -I rtl \
  rtl/robx64_core.sv rtl/robx64_soc.sv tb/tb_robx64.sv

echo "Running ROBX64 RV64 smoke..."
run_check '^\[TB\] PASS$' '\[TB\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_robx64 +IMEM="$(pwd)/programs/build/robx64_smoke.hex"
