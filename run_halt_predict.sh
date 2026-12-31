#!/usr/bin/env bash
# run_halt_predict.sh [patterns] - halt and resume at random moments while the tagged predictor tables
# correct the fetch, with memories that answer at once and with random answer times.
set -euo pipefail
cd "$(dirname "$0")"
source tests/sim_check.sh
G=shared/three_sipp_esr/rtl; N=${1:-4}; P=programs/build/robx_halt_predict
mkdir -p sim programs/build
"$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax -T shared/sw/link.ld programs/robx_halt_predict.S -o $P.elf
"$OBJCOPY" -O binary -j .text $P.elf $P.bin
"$PYTHON" shared/sw/bin2hex.py $P.bin $P.hex > /dev/null
bad=0
for w in 0 1; do
  ivl_build sim/tb_robx_halt_predict -DRISCV_DEBUG -GSTALL=$w -I "$G" -I rtl $CORE tb/robx_sim_sys.sv tb/tb_robx_halt_predict.sv > sim/build_halt_predict$w.log 2>&1 \
    || { tail -20 sim/build_halt_predict$w.log; echo "halt_predict: build FAILED"; exit 1; }
  mv sim/tb_robx_halt_predict sim/tb_robx_halt_predict$w
  seq 1 "$N" | xargs -P "${JOBS:-2}" -I{} sh -c '"$1" +IMEM="$2" +SEED={} | grep -a HALTP | sed "s/^/{} /"' _ ./sim/tb_robx_halt_predict$w "$PWD/$P.hex" > sim/halt_predict$w.txt || true
  awk -v w=$w -v n="$N" '/HALTP: PASS/{p++} {for(i=1;i<=NF;i++) if (split($i,a,"=")==2) s[a[1]]+=a[2]}
    END{printf "halt_predict, random answer times %d: %d of %d patterns, %d instructions, %d different; %d halts, %d corrections; halts requested in a correction %d, one before %d, taken in one %d (queue empty %d)\n", w, p, n, s["instructions"], s["different"], s["halts"], s["corrections"], s["requested_in_one"], s["requested_before_one"], s["taken_in_one"], s["of_these_with_empty_queue"];
        exit p != n}' sim/halt_predict$w.txt && echo "halt_predict $w: PASS" || { echo "halt_predict $w: FAIL"; bad=1; }
done
exit $bad
