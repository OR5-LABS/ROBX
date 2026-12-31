#!/usr/bin/env bash
# build_predict.sh - the tagged predictor tables correct the fetch: every kind of correction, right results.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
PYTHON="${PYTHON:-python3}"
mkdir -p sim programs/build

"$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/robx_predict.S -o programs/build/robx_predict.elf
"$OBJCOPY" -O binary -j .text programs/build/robx_predict.elf programs/build/robx_predict.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/robx_predict.bin programs/build/robx_predict.hex

echo "Building ROBX predictor testbench..."
ivl_build sim/tb_robx_predict -I "$G" -I rtl \
  $CORE \
  rtl/robx_soc.sv tb/tb_robx_predict.sv

echo "Running ROBX predictor test..."
run_check '^\[TB\] PASS$' '\[TB\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_robx_predict +IMEM="$(pwd)/programs/build/robx_predict.hex"
