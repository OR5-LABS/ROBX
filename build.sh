#!/usr/bin/env bash
# Build & run the ROBX smoke under Verilator.
#   ./build.sh            smoke test
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl

TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
PYTHON="${PYTHON:-python3}"
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/robx_smoke.S -o programs/build/robx_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/robx_smoke.elf programs/build/robx_smoke.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/robx_smoke.bin programs/build/robx_smoke.hex

echo "Building the ROBX SoC..."
ivl_build sim/tb_robx -I "$G" -I rtl \
  $CORE \
  rtl/robx_soc.sv tb/tb_robx.sv

echo "Running ROBX OoO smoke..."
run_check '^\[TB\] PASS$' '\[TB\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_robx +IMEM="$(pwd)/programs/build/robx_smoke.hex"
