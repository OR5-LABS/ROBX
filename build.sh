#!/usr/bin/env bash
# Build & run the ROBX OoO-class smoke under Verilator.
#   ./build.sh            smoke test
#   ./build.sh arch       build the RV32/RV64 architecture-test simulators and run riscv-arch-test
#   ./build.sh arch-sim   build the architecture-test simulators only
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl

if [[ "${1:-}" == "arch" || "${1:-}" == "arch-sim" ]]; then
  mkdir -p sim
  VFLAGS=(--binary -j 0 -Wno-fatal -Wno-BLKLOOPINIT -Wno-PINMISSING -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC
          -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN)
  echo "Building ROBX RV32 architecture-test simulator..."
  verilator "${VFLAGS[@]}" -I"$G" -Irtl \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
    "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
    rtl/robx_core.sv tb/tb_robx_arch.sv \
    --top-module tb_robx_arch --prefix Vtb_robx_arch --Mdir obj_dir/arch32 -o ../../sim/tb_robx_arch
  echo "Building ROBX RV64 architecture-test simulator..."
  verilator "${VFLAGS[@]}" -Irtl \
    rtl/robx64_core.sv tb/tb_robx64_arch.sv \
    --top-module tb_robx64_arch --prefix Vtb_robx64_arch --Mdir obj_dir/arch64 -o ../../sim/tb_robx64_arch
  [[ "$1" == "arch-sim" ]] && exit 0
  echo "Running RISC-V Architecture Test suite..."
  exec "${PYTHON:-python3}" arch-test/run_arch_test.py
fi
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
PYTHON="${PYTHON:-python3}"
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/robx_smoke.S -o programs/build/robx_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/robx_smoke.elf programs/build/robx_smoke.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/robx_smoke.bin programs/build/robx_smoke.hex

echo "Building ROBX SoC (DISTINCT scoreboarded robx_core + robx_ooo block)..."
ivl_build sim/tb_robx -g2012 -I "$G" -I rtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
  rtl/robx_core.sv rtl/robx_soc.sv tb/tb_robx.sv

echo "Running ROBX OoO smoke..."
run_check '^\[TB\] PASS$' '\[TB\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_robx +IMEM="$(pwd)/programs/build/robx_smoke.hex"
