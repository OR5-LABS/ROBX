#!/usr/bin/env bash
# Build & run the Garuda ROB directed test (OoO exec / in-order commit / precise
# trap) under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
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
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_garuda_rob \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_rob.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Garuda ROB directed test..."
"$VVP" sim/tb_garuda_rob +IMEM="$(pwd)/programs/build/garuda_rob.hex"
