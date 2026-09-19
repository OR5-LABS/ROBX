#!/usr/bin/env bash
# build_rvfi.sh — build & run the Garuda RVFI self-checking testbench under
# Icarus Verilog. Drives the garuda_core RVFI retirement port on a real RV32IM
# program (the scoreboard/ROB smoke) and asserts the riscv-formal invariants.
#   ./build_rvfi.sh          # positive run: RVFI must PASS
#   NEG=1 ./build_rvfi.sh    # negative control: pc-continuity checker must FIRE
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# Reuse the scoreboard/ROB smoke: a real RV32IM program (arith, mul/div, load,
# store sw/sb, branch, custom-0) that ends with a clean tohost=1 store — no trap.
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/garuda_smoke.S -o programs/build/garuda_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/garuda_smoke.elf programs/build/garuda_smoke.bin
python shared/sw/bin2hex.py programs/build/garuda_smoke.bin programs/build/garuda_smoke.hex

echo "Building Garuda RVFI testbench..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_garuda_rvfi \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_rvfi.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Garuda RVFI check (positive)..."
"$VVP" sim/tb_garuda_rvfi +IMEM="$(pwd)/programs/build/garuda_smoke.hex" ${NEG:+ +NEG=$NEG}
