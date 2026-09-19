#!/usr/bin/env bash
# Build & run the Garuda OoO-class smoke under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# compile the smoke (.text.init at IMEM 0 via the shared link.ld).
# NOTE: garuda_core is RV32IM WITHOUT the compressed (C) extension, so we build
# the smoke for rv32im_zicsr — every instruction is a full 32-bit word.
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/garuda_smoke.S -o programs/build/garuda_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/garuda_smoke.elf programs/build/garuda_smoke.bin
python shared/sw/bin2hex.py programs/build/garuda_smoke.bin programs/build/garuda_smoke.hex

echo "Building Garuda SoC (DISTINCT scoreboarded garuda_core + garuda_ooo block)..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_garuda \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Garuda OoO smoke..."
"$VVP" sim/tb_garuda +IMEM="$(pwd)/programs/build/garuda_smoke.hex"
