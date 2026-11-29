#!/usr/bin/env bash
# ==============================================================================
# tests/run_coverage.sh — Aggregated RTL Line Coverage for ROBX (Verilator)
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

COVDIR="sim/cov"
mkdir -p "$COVDIR/dats"
rm -f "$COVDIR"/dats/*.dat

G="shared/three_sipp_esr/rtl"
R="rtl"

CELLS_32=(
  "$G/three_sipp_esr_pkg.sv"
  "$G/three_sipp_esr_alu.sv"
  "$G/three_sipp_esr_regfile.sv"
  "$G/three_sipp_esr_muldiv.sv"
  "$G/three_sipp_esr_immgen.sv"
  "$G/three_sipp_esr_rvc.sv"
  "$R/robx_core.sv"
  "$R/robx_soc.sv"
)

CELLS_64=(
  "$R/robx64_core.sv"
  "$R/robx64_soc.sv"
)

VFLAGS="-Wno-fatal -Wno-BLKLOOPINIT -Wno-PINMISSING -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN --binary --coverage-line -j 0"

echo "[COV-BUILD] Compiling coverage simulators..."
verilator $VFLAGS -I"$G" -I"$R" "${CELLS_32[@]}" tb/tb_robx.sv \
  --top-module tb_robx -Mdir "$COVDIR/obj_soc32" -o "../tb_soc32" > /dev/null

verilator $VFLAGS -I"$R" "${CELLS_64[@]}" tb/tb_robx64.sv \
  --top-module tb_robx64 -Mdir "$COVDIR/obj_soc64" -o "../tb_soc64" > /dev/null

verilator $VFLAGS -I"$G" -I"$R" "${CELLS_32[@]}" tb/tb_robx_isa.sv \
  --top-module tb_robx_isa -Mdir "$COVDIR/obj_isa32" -o "../tb_isa32" > /dev/null

verilator $VFLAGS -I"$R" "${CELLS_64[@]}" tb/tb_robx64_isa.sv \
  --top-module tb_robx64_isa -Mdir "$COVDIR/obj_isa64" -o "../tb_isa64" > /dev/null

verilator $VFLAGS -I"$G" -I"$R" "${CELLS_32[@]}" tb/tb_robx_rob.sv \
  --top-module tb_robx_rob -Mdir "$COVDIR/obj_rob" -o "../tb_rob" > /dev/null

verilator $VFLAGS -I"$G" -I"$R" -DRISCV_DEBUG "${CELLS_32[@]}" tb/tb_robx_debug.sv \
  --top-module tb_robx_debug -Mdir "$COVDIR/obj_debug" -o "../tb_debug" > /dev/null

verilator $VFLAGS -I"$G" "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" tb/tb_three_sipp_esr_alu.sv \
  --top-module tb_three_sipp_esr_alu -Mdir "$COVDIR/obj_alu" -o "../tb_alu" > /dev/null

verilator $VFLAGS -I"$G" "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_rvc.sv" tb/tb_three_sipp_esr_rvc.sv \
  --top-module tb_three_sipp_esr_rvc -Mdir "$COVDIR/obj_rvc" -o "../tb_rvc" > /dev/null

# Compile software
TCP=$(command -v riscv-none-elf-gcc || command -v riscv32-unknown-elf-gcc || command -v riscv64-unknown-elf-gcc)
TCP_DIR=$(dirname "$TCP")
PREFIX=$(basename "$TCP" | sed 's/-gcc$//')
GCC="$TCP_DIR/$PREFIX-gcc"
OBJCOPY="$TCP_DIR/$PREFIX-objcopy"
PYTHON="$(command -v python3 || command -v python)"

mkdir -p programs/build

compile_asm() {
  local src="$1"
  local name="$2"
  local arch="$3"
  local abi="$4"
  "$GCC" -march="$arch" -mabi="$abi" -nostdlib -nostartfiles -Wl,--no-relax -T shared/sw/link.ld "$src" -o "programs/build/${name}.elf"
  "$OBJCOPY" -O binary -j .text "programs/build/${name}.elf" "programs/build/${name}.bin"
  "$PYTHON" shared/sw/bin2hex.py "programs/build/${name}.bin" "programs/build/${name}.hex" > /dev/null
}

for s in programs/*.S; do
  [ -f "$s" ] || continue
  bn=$(basename "$s" .S)
  case "$bn" in
    robx64_*)
      compile_asm "$s" "$bn" rv64im lp64
      ;;
    *)
      compile_asm "$s" "$bn" rv32im_zicsr ilp32
      ;;
  esac
done

echo "[COV-RUN] Running unit testbenches..."
./"$COVDIR"/tb_alu +verilator+coverage+file+"$COVDIR"/dats/alu.dat > /dev/null
./"$COVDIR"/tb_rvc +verilator+coverage+file+"$COVDIR"/dats/rvc.dat > /dev/null
./"$COVDIR"/tb_debug +verilator+coverage+file+"$COVDIR"/dats/debug.dat > /dev/null
./"$COVDIR"/tb_rob +IMEM=programs/build/robx_rob.hex +verilator+coverage+file+"$COVDIR"/dats/rob.dat > /dev/null

echo "[COV-RUN] Running SoC programs..."
for hex in programs/build/*.hex; do
  [ -f "$hex" ] || continue
  bn=$(basename "$hex" .hex)
  case "$bn" in
    robx64_*)
      ./"$COVDIR"/tb_soc64 +IMEM="$hex" +verilator+coverage+file+"$COVDIR/dats/${bn}.dat" > /dev/null 2>&1 || true
      ;;
    *)
      ./"$COVDIR"/tb_soc32 +IMEM="$hex" +verilator+coverage+file+"$COVDIR/dats/${bn}.dat" > /dev/null 2>&1 || true
      ;;
  esac
done

echo "[COV-RUN] Running Berkeley ISA test suites..."
for txt in build/isa/rv32*.text.hex; do
  [ -f "$txt" ] || continue
  tname=$(basename "$txt" .text.hex)
  dram="build/isa/${tname}.data.hex"
  [ -f "$dram" ] && ./"$COVDIR"/tb_isa32 +IMEM="$txt" +DRAM="$dram" +verilator+coverage+file+"$COVDIR/dats/${tname}.dat" > /dev/null 2>&1 || true
done

for txt in build/isa/rv64*.text.hex; do
  [ -f "$txt" ] || continue
  tname=$(basename "$txt" .text.hex)
  dram="build/isa/${tname}.data.hex"
  [ -f "$dram" ] && ./"$COVDIR"/tb_isa64 +IMEM="$txt" +DRAM="$dram" +verilator+coverage+file+"$COVDIR/dats/${tname}.dat" > /dev/null 2>&1 || true
done

echo "[COV-REPORT] Generating annotated coverage report..."
rm -rf "$COVDIR/ann_all"
mkdir -p "$COVDIR/ann_all"
verilator_coverage --annotate "$COVDIR/ann_all" --annotate-min 1 --annotate-all "$COVDIR"/dats/*.dat > /dev/null

python3 - << 'PY'
import os, glob, re

files = glob.glob("sim/cov/ann_all/*")
mod_stats = {}
core_hit = 0
core_total = 0

cov_re = re.compile(r"^(\s*\d+|%[0-9a-fA-F]+)\s")

for f in sorted(files):
    bn = os.path.basename(f)
    if not (bn.endswith(".sv") or bn.endswith(".v")): continue
    if bn.startswith("tb_") or "assert" in bn or "ram" in bn: continue
    hit = 0
    total = 0
    with open(f, "r", errors="ignore") as fp:
        for line in fp:
            if "verilator_coverage:" in line: continue
            m = cov_re.match(line)
            if m:
                token = m.group(1).strip()
                total += 1
                if not token.startswith("%"):
                    hit += 1
    if total > 0:
        mod_stats[bn] = (hit, total, (hit/total)*100)
        core_hit += hit
        core_total += total

print(f"\n=================================================================")
print(f"         ROBX AGGREGATE RTL LINE COVERAGE: {core_hit/core_total*100:.2f}% ({core_hit}/{core_total})")
print(f"=================================================================\n")
for m, (h, t, p) in sorted(mod_stats.items(), key=lambda x: x[1][2], reverse=True):
    print(f"{m:32s}: {h:4d} / {t:4d} ({p:6.2f}%)")
print("-" * 55)
PY
