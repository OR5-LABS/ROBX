#!/usr/bin/env bash
# build_perf.sh — build & run the Garuda cycle-counting perf TB on a directed
# program.  Usage: ./build_perf.sh [program_basename]   (default garuda_bench)
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
PYTHON="${PYTHON:-python3}"
PROG="${1:-garuda_bench}"
DEF="${2:-}"           # pass -DGARUDA_BPRED_OFF to disable the predictor
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/$PROG.S -o programs/build/$PROG.elf
"$OBJCOPY" -O binary -j .text programs/build/$PROG.elf programs/build/$PROG.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/$PROG.bin programs/build/$PROG.hex >/dev/null

ivl_build sim/tb_garuda_perf -g2012 $DEF -I "$G" -I rtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_perf.sv

run_check '^\[PERF\] PASS$' '\[PERF\] (FAIL|TIMEOUT)|FATAL' \
  "$VVP" -n sim/tb_garuda_perf +IMEM="$(pwd)/programs/build/$PROG.hex"
