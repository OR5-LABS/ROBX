# sim_check.sh -- helpers sourced by the build/run scripts so that a failing
# testbench makes the script exit non-zero. Icarus ends every testbench with
# $finish (exit 0) whether it passed or not, so the verdict is read from the
# simulation output instead.

# ivl_build OUT ARGS... : compile with iverilog into OUT; exit 1 on any
# compile error (warnings and "sorry" notes are filtered from the output).
ivl_build() {
  local out="$1"; shift
  local log rc=0
  rm -f "$out"
  log=$("${IVL:-iverilog}" -o "$out" "$@" 2>&1) || rc=$?
  printf '%s\n' "$log" | grep -viE "sorry|warning" || true
  if [ "$rc" -ne 0 ] || [ ! -f "$out" ]; then
    echo "ERROR: iverilog failed (exit $rc)"; exit 1
  fi
}

# run_check PASS_RE FAIL_RE CMD... : run a simulation and print its output.
# Exit 1 unless the command exits 0, some output line matches PASS_RE and no
# line matches FAIL_RE (extended regular expressions).
run_check() {
  local pass_re="$1" fail_re="$2"; shift 2
  local log rc=0
  log=$("$@" 2>&1) || rc=$?
  printf '%s\n' "$log"
  sim_verdict "$pass_re" "$fail_re" "$rc" "$log"
}

# sim_verdict PASS_RE FAIL_RE RC LOG : the verdict part of run_check.
sim_verdict() {
  if [ "$3" -ne 0 ]; then
    echo "ERROR: simulator exited with status $3"; exit 1
  fi
  if printf '%s\n' "$4" | grep -qaE "$2"; then
    echo "ERROR: testbench reported a failure"; exit 1
  fi
  if ! printf '%s\n' "$4" | grep -qaE "$1"; then
    echo "ERROR: testbench gave no PASS verdict"; exit 1
  fi
}
