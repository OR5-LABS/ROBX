#!/usr/bin/env bash
# build_rvfi.sh — build & run the Garuda RVFI self-checking testbench under Verilator.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
PYTHON="${PYTHON:-python3}"
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/garuda_smoke.S -o programs/build/garuda_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/garuda_smoke.elf programs/build/garuda_smoke.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/garuda_smoke.bin programs/build/garuda_smoke.hex

echo "Building Garuda RVFI testbench..."
ivl_build sim/tb_garuda_rvfi -g2012 -I "$G" -I rtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_rvfi.sv

HEX="$(pwd)/programs/build/garuda_smoke.hex"
if [ -z "${NEG:-}" ]; then
  echo "Running Garuda RVFI check (positive)..."
  run_check '^RVFI: PASS$' 'RVFI: FAIL|\[RVFI\] FAIL|FATAL' \
    "$VVP" -n sim/tb_garuda_rvfi +IMEM="$HEX"
fi

echo "Running Garuda RVFI negative control (pc-continuity checker must fire)..."
rc=0; log=$("$VVP" -n sim/tb_garuda_rvfi +IMEM="$HEX" +NEG="${NEG:-1}" 2>&1) || rc=$?
printf '%s\n' "$log" | grep -avE '^\[RVFI\] FAIL\(c\)' || true
echo "[RVFI] negative control: $(printf '%s\n' "$log" | grep -acE '^\[RVFI\] FAIL\(c\)' || true) pc-continuity errors reported (expected)"
sim_verdict '^RVFI-NEG: PASS' 'RVFI-NEG: FAIL|RVFI: FAIL|FATAL|\[RVFI\] FAIL\([abdef]\)' "$rc" "$log"
