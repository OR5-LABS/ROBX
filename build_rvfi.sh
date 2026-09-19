#!/usr/bin/env bash
# build_rvfi.sh — build & run the Garuda RVFI self-checking testbench under
# Icarus Verilog. Drives the garuda_core RVFI retirement port on a real RV32IM
# program (the scoreboard/ROB smoke) and asserts the riscv-formal invariants.
#   ./build_rvfi.sh          # positive run (RVFI must PASS), then the negative control
#   NEG=1 ./build_rvfi.sh    # negative control only: pc-continuity checker must FIRE
# Exits non-zero if either run does not give its expected verdict.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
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
ivl_build sim/tb_garuda_rvfi -g2012 -I "$G" -I rtl \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_rvfi.sv

HEX="$(pwd)/programs/build/garuda_smoke.hex"
if [ -z "${NEG:-}" ]; then
  echo "Running Garuda RVFI check (positive)..."
  run_check '^RVFI: PASS$' 'RVFI: FAIL|\[RVFI\] FAIL|FATAL' \
    "$VVP" -n sim/tb_garuda_rvfi +IMEM="$HEX"
fi

# Negative control: +NEG corrupts the remembered pc_wdata, so the pc-continuity
# check (c) must fire and the testbench must report RVFI-NEG: PASS. The script
# fails if the corruption is NOT caught, or if any other check fires. Check (c)
# fires on every retire, so its lines are summarized as a count.
echo "Running Garuda RVFI negative control (pc-continuity checker must fire)..."
rc=0; log=$("$VVP" -n sim/tb_garuda_rvfi +IMEM="$HEX" +NEG="${NEG:-1}" 2>&1) || rc=$?
printf '%s\n' "$log" | grep -avE '^\[RVFI\] FAIL\(c\)' || true
echo "[RVFI] negative control: $(printf '%s\n' "$log" | grep -acE '^\[RVFI\] FAIL\(c\)' || true) pc-continuity errors reported (expected)"
sim_verdict '^RVFI-NEG: PASS' 'RVFI-NEG: FAIL|RVFI: FAIL|FATAL|\[RVFI\] FAIL\([abdef]\)' "$rc" "$log"
