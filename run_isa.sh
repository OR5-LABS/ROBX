#!/usr/bin/env bash
# run_isa.sh -- build and run the OFFICIAL riscv-tests ISA suites on Garuda under Verilator.
set -uo pipefail
cd "$(dirname "$0")"

if [ -n "${RISCV_TC:-}" ]; then
  if [ -d "${RISCV_TC}/bin" ]; then
    export RISCV_TC="${RISCV_TC}/bin"
  fi
  export PATH="${RISCV_TC}:${PATH}"
fi
PFX="${RISCV_TC:+$RISCV_TC/}"

if [ -z "${GCC:-}" ]; then
  for tuple in riscv-none-elf riscv32-unknown-elf riscv64-unknown-elf riscv-elf riscv64-elf; do
    if command -v "${PFX}${tuple}-gcc" &>/dev/null; then
      GCC="${PFX}${tuple}-gcc"
      OBJCOPY="${OBJCOPY:-${PFX}${tuple}-objcopy}"
      break
    fi
  done
fi
GCC="${GCC:-${PFX}riscv64-unknown-elf-gcc}"
OBJCOPY="${OBJCOPY:-${PFX}riscv64-unknown-elf-objcopy}"
PYTHON="${PYTHON:-python3}"

G=shared/three_sipp_esr/rtl
RT=third_party/riscv-tests/isa; ENV=tests/isa/env; B=build/isa
SUITES="${*:-rv32ui rv32um rv64ui rv64um}"
mkdir -p sim "$B"

skip_reason() {
  case "$1" in
    fence_i) echo "needs self-modifying code: the test executes instructions it stores into .data, but the Garuda SoCs fetch only from IMEM at 0x0 and IMEM is not writable from the data port" ;;
    *) echo "" ;;
  esac
}

build_sim() {
  local out="$1"; shift
  local top
  top=$(basename "$out")
  verilator --binary -j 0 \
    -Wno-fatal -Wno-BLKLOOPINIT -Wno-PINMISSING -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN \
    "$@" \
    --top-module "$top" --prefix "V${top}" -o "../$out" > "$B/$top.verilator.log" 2>&1
  if [ ! -x "$out" ]; then
    cat "$B/$top.verilator.log"; echo "ERROR: Verilator failed for $out"; exit 1
  fi
}

need32=0; need64=0
for s in $SUITES; do case "$s" in rv32*) need32=1 ;; rv64*) need64=1 ;; *) echo "ERROR: unknown suite $s"; exit 1 ;; esac; done
[ $need32 = 1 ] && build_sim sim/tb_garuda_isa -I"$G" -Irtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_isa.sv
[ $need64 = 1 ] && build_sim sim/tb_garuda64_isa -Irtl \
  rtl/garuda64_core.sv rtl/garuda64_soc.sv tb/tb_garuda64_isa.sv

pass=0; fail=0; skip=0; failed=""
for s in $SUITES; do
  case "$s" in
    rv32*) march=rv32im_zicsr; mabi=ilp32; ld=$ENV/link32.ld; dw=32; sim=./sim/tb_garuda_isa ;;
    rv64*) march=rv64im;       mabi=lp64;  ld=$ENV/link64.ld; dw=64; sim=./sim/tb_garuda64_isa ;;
  esac
  tests=$(awk -v v="${s}_sc_tests" '{ sub(/\r$/, "") }
      $1 == v { on = 1; sub(/^[^=]*=/, "") }
      on { cont = ($0 ~ /[\\]$/); gsub(/[\\]/, ""); print; if (!cont) exit }' \
      "$RT/$s/Makefrag" | xargs)
  [ -n "$tests" ] || { echo "ERROR: no tests listed in $RT/$s/Makefrag"; exit 1; }
  echo "==== $s ===="
  for t in $tests; do
    name="$s-$t"; o="$B/$name"
    r=$(skip_reason "$t")
    if [ -n "$r" ]; then printf "  %-16s SKIP  (%s)\n" "$name" "$r"; skip=$((skip+1)); continue; fi
    if ! "$GCC" -march=$march -mabi=$mabi -mcmodel=medany -nostdlib -nostartfiles -static -fno-pic \
         -Wl,--no-relax -I "$ENV" -I "$RT/macros/scalar" -T "$ld" \
         "$RT/$s/$t.S" -o "$o.elf" > "$o.cc.log" 2>&1; then
      printf "  %-16s FAIL  (build error, see %s)\n" "$name" "$o.cc.log"; fail=$((fail+1)); failed="$failed $name"; continue
    fi
    "$OBJCOPY" -O binary -j .text "$o.elf" "$o.text.bin"
    "$OBJCOPY" -O binary -j .data "$o.elf" "$o.data.bin"
    "$PYTHON" tests/isa/bin2hex.py 32  "$o.text.bin" "$o.text.hex"
    "$PYTHON" tests/isa/bin2hex.py $dw "$o.data.bin" "$o.data.hex"
    res=$("$sim" +IMEM="$o.text.hex" +DRAM="$o.data.hex" 2>&1 | tee "$o.log" | grep -a '^ISA: ' | head -1)
    if [[ "$res" == "ISA: PASS"* ]]; then
      printf "  %-16s PASS\n" "$name"; pass=$((pass+1))
    else
      printf "  %-16s FAIL  (%s)\n" "$name" "${res:-no verdict, see $o.log}"; fail=$((fail+1)); failed="$failed $name"
    fi
  done
done
echo "==== ISA total: $pass passed, $fail failed, $skip skipped of $((pass+fail+skip)) ===="
if [ $fail -ne 0 ]; then echo "FAILED:$failed"; exit 1; fi
[ "$pass" -gt 0 ] || { echo "ERROR: no test ran"; exit 1; }
exit 0
