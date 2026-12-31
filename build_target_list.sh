#!/usr/bin/env bash
# build_target_list.sh [programs] - a correction by the tagged predictor tables fills the list of predicted targets.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl; N=${1:-2}
mkdir -p sim programs/build
ivl_build sim/tb_robx_target_list -DRISCV_DEBUG -I "$G" -I rtl $CORE tb/robx_sim_sys.sv tb/tb_robx_target_list.sv > sim/build_target_list.log 2>&1 \
  || { tail -20 sim/build_target_list.log; echo "target_list: build FAILED"; exit 1; }
bad=0
for s in $(seq 1 "$N"); do
  P=programs/build/robx_target_list_$s
  "$GCC" -DSEED=$((s * 7919 + 12345)) -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax -T shared/sw/link.ld programs/robx_target_list.S -o $P.elf
  "$OBJCOPY" -O binary -j .text $P.elf $P.bin
  "$PYTHON" shared/sw/bin2hex.py $P.bin $P.hex > /dev/null
  ./sim/tb_robx_target_list +IMEM="$PWD/$P.hex" +SEED=$s | grep -a '^LIST' | tee sim/target_list_$s.log
  grep -q ' PASS$' sim/target_list_$s.log || bad=1
done
exit $bad
