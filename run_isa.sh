#!/usr/bin/env bash
# run_isa.sh -- build and run the OFFICIAL riscv-tests ISA suites on Garuda.
#   rv32ui, rv32um -> garuda_core   (garuda_soc,   tb/tb_garuda_isa.sv)
#   rv64ui, rv64um -> garuda64_core (garuda64_soc, tb/tb_garuda64_isa.sv)
# Test lists come from each suite's upstream Makefrag. Tests that cannot run on
# this core are listed as SKIP with the reason. Prints one line per test and a
# total; exits non-zero if any test fails or fails to build.
#   Usage: ./run_isa.sh [suite ...]      (default: rv32ui rv32um rv64ui rv64um)
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
RT=third_party/riscv-tests/isa; ENV=tests/isa/env; B=build/isa
SUITES="${*:-rv32ui rv32um rv64ui rv64um}"
mkdir -p sim "$B"

# test -> reason it cannot run on this core (printed as SKIP, never dropped)
skip_reason() {
  case "$1" in
    fence_i) echo "needs self-modifying code: the test executes instructions it stores into .data, but the Garuda SoCs fetch only from IMEM at 0x0 and IMEM is not writable from the data port" ;;
    *) echo "" ;;
  esac
}

build_sim() {  # $1 = output, rest = iverilog args; fail loudly on a compile error
  local out="$1"; shift
  rm -f "$out"
  if ! "$IVL" -g2012 -o "$out" "$@" > "$B/$(basename "$out").ivl.log" 2>&1 || [ ! -f "$out" ]; then
    cat "$B/$(basename "$out").ivl.log"; echo "ERROR: iverilog failed for $out"; exit 1
  fi
}

need32=0; need64=0
for s in $SUITES; do case "$s" in rv32*) need32=1 ;; rv64*) need64=1 ;; *) echo "ERROR: unknown suite $s"; exit 1 ;; esac; done
[ $need32 = 1 ] && build_sim sim/tb_garuda_isa -I "$G" -I rtl \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/garuda_core.sv rtl/garuda_soc.sv tb/tb_garuda_isa.sv
[ $need64 = 1 ] && build_sim sim/tb_garuda64_isa -I rtl \
  rtl/garuda64_core.sv rtl/garuda64_soc.sv tb/tb_garuda64_isa.sv

pass=0; fail=0; skip=0; failed=""
for s in $SUITES; do
  case "$s" in
    rv32*) march=rv32im_zicsr; mabi=ilp32; ld=$ENV/link32.ld; dw=32; sim=sim/tb_garuda_isa ;;
    rv64*) march=rv64im;       mabi=lp64;  ld=$ENV/link64.ld; dw=64; sim=sim/tb_garuda64_isa ;;
  esac
  # the "<suite>_sc_tests = ..." variable, following its backslash continuations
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
    python3 tests/isa/bin2hex.py 32  "$o.text.bin" "$o.text.hex"
    python3 tests/isa/bin2hex.py $dw "$o.data.bin" "$o.data.hex"
    res=$("$VVP" -n "$sim" +IMEM="$o.text.hex" +DRAM="$o.data.hex" 2>&1 | tee "$o.log" | grep -a '^ISA: ' | head -1)
    if [[ "$res" == "ISA: PASS"* ]]; then
      printf "  %-16s PASS\n" "$name"; pass=$((pass+1))
    else
      printf "  %-16s FAIL  (%s)\n" "$name" "${res:-no verdict, see $o.log}"; fail=$((fail+1)); failed="$failed $name"
    fi
  done
done
echo "==== ISA total: $pass passed, $fail failed, $skip skipped of $((pass+fail+skip)) ===="
if [ $fail -ne 0 ]; then echo "FAILED:$failed"; exit 1; fi
[ $pass -gt 0 ] || { echo "ERROR: no test ran"; exit 1; }
exit 0
