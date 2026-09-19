#!/usr/bin/env bash
# Build & run the Garuda ROB directed test (OoO exec / in-order commit / precise
# trap) under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/garuda_rob.S -o programs/build/garuda_rob.elf
"$OBJCOPY" -O binary -j .text programs/build/garuda_rob.elf programs/build/garuda_rob.bin
python shared/sw/bin2hex.py programs/build/garuda_rob.bin programs/build/garuda_rob.hex

echo "Building Garuda ROB directed testbench..."
ivl_build sim/tb_garuda_rob -g2012 -I "$G" -I rtl \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_rob.sv

echo "Running Garuda ROB directed test..."
run_check '^\[TB\] PASS$' '\[TB\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_garuda_rob +IMEM="$(pwd)/programs/build/garuda_rob.hex"
