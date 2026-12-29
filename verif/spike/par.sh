#!/usr/bin/env bash
# par.sh <spike source> <spike build> <work dir> <jobs> <first seed> <seeds> <instructions per seed>
# The runs of run.sh split over several processes, half of them with random memory times.
set -uo pipefail
S=$1 B=$2 W=$(mkdir -p "$3" && realpath "$3") J=$4 a=$5 n=$6 N=$7; H=$(cd "$(dirname "$0")" && pwd); R=$(realpath "$H/../.."); export OBJCACHE=
for w in 0 1; do J=$J bash "$H/build.sh" "$S" "$B" "$W/wait$w" "$R" "-GSTALL=$w" || exit 1; done
p=$((n / J)); export W N p
seq 0 $((2 * J - 1)) | xargs -P "$J" -I{} bash -c 'i={}; w=$((i % 2)); s=$(('$a' + (i / 2) * p + w * 500000)); "$W/wait$w/sim" $s $p $N > "$W/out_$i.txt" 2>&1; echo "wait$w seed $s: $(grep -aE "^OK|^DIFF" "$W/out_$i.txt" || echo CRASHED)"'
grep -lE "^DIFF" "$W"/out_*.txt; cat "$W"/out_*.txt | awk '/^OK/{n+=$4;c+=$(NF-3)} /^DIFF/{d++} END{print "TOTAL", n, "instructions,", c, "reorder buffer instructions,", d+0, "differences"}'
