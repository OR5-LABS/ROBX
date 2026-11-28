#!/usr/bin/env python3
"""Automated RISC-V Architectural Compliance Test Runner for ROBX.

Runs the official RISC-V International architectural compliance tests on both
ROBX configurations:
  rv32 (robx_core,   RV32IM + RVC decode): rv32i_m/I, rv32i_m/M, rv32i_m/C
  rv64 (robx64_core, RV64IM): rv64i_m/I, rv64i_m/M

ROBX has no CSR file, no trap vector and a Harvard memory (IMEM is not writable
from the data port), so the privilege, Zifencei and Zicsr-dependent suites are
not run. See arch-test/README.md.

Usage:
  python3 arch-test/run_arch_test.py [--config {rv32,rv64,all}] [--suite {I,M,C,all}]
                                     [--test TEST_NAME] [-j JOBS]
"""

import argparse
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

# Paths
REPO_ROOT = Path(__file__).resolve().parent.parent
ARCH_DIR = REPO_ROOT / "arch-test"
SUITE = ARCH_DIR / "riscv-test-suite"
ENV_DIR = ARCH_DIR / "riscv-test-env"
BUILD_DIR = ARCH_DIR / "build"
BIN2HEX = REPO_ROOT / "tests" / "isa" / "bin2hex.py"

# Per-configuration settings.
CONFIGS = {
    "rv32": dict(xlen=32, root="rv32i_m", target="robx32", sim="tb_robx_arch",
                 abi="ilp32", suites=["I", "M", "C"], dram_width=32,
                 march={"I": "rv32i", "M": "rv32im", "C": "rv32imc"}),
    "rv64": dict(xlen=64, root="rv64i_m", target="robx64", sim="tb_robx64_arch",
                 abi="lp64", suites=["I", "M"], dram_width=64,
                 march={"I": "rv64i", "M": "rv64im", "C": "rv64imc"}),
}

# Individual tests that cannot run, with the reason (reported in the output).
SKIP = {
    ("rv32", "C", "cebreak-01"): "the test environment's trap setup needs the CSR file (mtvec/mscratch), "
                                 "which ROBX does not have",
}

NOT_RUN = {
    "privilege": "ROBX has no CSR file (no mtvec/mepc/mcause/mtval): the suite's trap handler "
                 "and ecall/ebreak/misalign tests cannot run",
    "Zifencei": "IMEM is not writable from the data port, so fence.i cannot see stored code",
    "rv64 C": "robx64_core has no compressed-instruction support (docs/design-notes.md)",
    "A, F/D, B, K": "A: robx_core has LR/SC/AMO but the 2.7.4 suite has no A tests; "
                    "F/D/B/K are not implemented (and 2.7.4 has no RV32 D / RV64 F / B suites)",
}

# ANSI Colors
GREEN = "\033[92m"
RED = "\033[91m"
YELLOW = "\033[93m"
CYAN = "\033[96m"
BOLD = "\033[1m"
RESET = "\033[0m"


def ensure_test_suite():
    """Ensure the official riscv-arch-test suite is present; clone on-demand if missing."""
    suite_ok = (ARCH_DIR / "riscv-test-suite").exists()
    env_ok = (ARCH_DIR / "riscv-test-env").exists()
    if suite_ok and env_ok:
        patch_test_suite()
        return

    upstream_dir = ARCH_DIR / "riscv-arch-test"
    if not upstream_dir.exists():
        print(f"{CYAN}==> Fetching official riscv-arch-test suite (shallow clone)...{RESET}")
        try:
            subprocess.run(
                [
                    "git", "clone", "--depth", "1",
                    "--branch", "2.7.4",
                    "https://github.com/riscv-non-isa/riscv-arch-test.git",
                    str(upstream_dir),
                ],
                check=True,
            )
        except Exception as e:
            sys.exit(f"ERROR: Failed to clone riscv-arch-test: {e}")

    if not (ARCH_DIR / "riscv-test-suite").exists():
        try:
            (ARCH_DIR / "riscv-test-suite").symlink_to("riscv-arch-test/riscv-test-suite")
        except OSError:
            pass

    if not (ARCH_DIR / "riscv-test-env").exists():
        try:
            (ARCH_DIR / "riscv-test-env").symlink_to("riscv-arch-test/riscv-test-env")
        except OSError:
            pass

    patch_test_suite()


def patch_test_suite():
    """Apply GNU Binutils >= 2.42 compatibility fix to riscv-test-suite arch_test.h.
    
    Binutils >= 2.42 rejects 'la x0, <symbol>' with 'Error: illegal operands'.
    Wrapping 'la reg, val' with '.ifnc reg, x0' prevents emitting 'la' when rd=x0
    in TEST_JALR_OP while preserving identical code layout and signatures for tag 2.7.4.
    """
    arch_test_h = ARCH_DIR / "riscv-test-suite" / "env" / "arch_test.h"
    if arch_test_h.exists():
        content = arch_test_h.read_text()
        if ".ifnc reg, x0" not in content:
            patched = re.sub(
                r"(\.option\s+norvc;(?:\s*\\\n\s*\.align\s+UNROLLSZ;)?\s*\\?\n\s*)(la\s+reg,\s*val;)",
                r"\1.ifnc reg, x0;\\\n        \2\\\n        .endif;",
                content,
            )
            arch_test_h.write_text(patched)


def _supports_zicsr(gcc):
    """The suite builds with -march=...zicsr; older GCC (< 11.3) rejects it."""
    r = subprocess.run([gcc, "-march=rv32i_zicsr", "-mabi=ilp32", "-x", "c", "-c", "-o", os.devnull, "-"],
                       input=b"", capture_output=True)
    return r.returncode == 0


def find_toolchain():
    prefixes = []
    if "RISCV_TC" in os.environ:
        tc = os.environ["RISCV_TC"]
        if os.path.isdir(os.path.join(tc, "bin")):
            tc = os.path.join(tc, "bin")
        prefixes.append(tc + "/")

    tuples = ["riscv-none-elf-", "riscv64-unknown-elf-", "riscv32-unknown-elf-"]
    for pfx in [""] + prefixes:
        for t in tuples:
            gcc = f"{pfx}{t}gcc"
            if shutil.which(gcc) and _supports_zicsr(gcc):
                return {
                    "gcc": gcc,
                    "objcopy": f"{pfx}{t}objcopy",
                    "nm": f"{pfx}{t}nm",
                }
    sys.exit("ERROR: RISC-V GCC toolchain (riscv64-unknown-elf-gcc / riscv-none-elf-gcc) not found!")


TOOLS = find_toolchain()



def run_single_test(cfg, test_path: Path, ref_path: Path, suite_name: str, verbose: bool = False):
    test_name = test_path.stem
    work_dir = BUILD_DIR / cfg["name"] / suite_name / test_name
    work_dir.mkdir(parents=True, exist_ok=True)

    target_dir = ARCH_DIR / "target" / cfg["target"]
    elf_file = work_dir / f"{test_name}.elf"
    text_bin = work_dir / f"{test_name}.text.bin"
    data_bin = work_dir / f"{test_name}.data.bin"
    text_hex = work_dir / f"{test_name}.text.hex"
    data_hex = work_dir / f"{test_name}.data.hex"
    sig_file = work_dir / f"{test_name}.signature.output"

    # 1. Compile
    cmd_compile = [
        TOOLS["gcc"],
        f"-march={cfg['march'][suite_name]}",
        f"-mabi={cfg['abi']}",
        "-static",
        "-mcmodel=medany",
        "-fvisibility=hidden",
        "-nostdlib",
        "-nostartfiles",
        f"-DXLEN={cfg['xlen']}",
        f"-I{ENV_DIR}",
        f"-I{ENV_DIR}/p",
        f"-I{target_dir}",
        f"-T{target_dir / 'link.ld'}",
        str(target_dir / "entry.S"),
        str(test_path),
        "-o",
        str(elf_file),
    ]
    res = subprocess.run(cmd_compile, capture_output=True, text=True)
    if res.returncode != 0:
        return False, f"Compilation failed:\n{res.stderr}"

    # 2. Signature bounds
    res_nm = subprocess.run([TOOLS["nm"], "-B", str(elf_file)], capture_output=True, text=True)
    if res_nm.returncode != 0:
        return False, f"nm failed:\n{res_nm.stderr}"
    sig_begin, sig_end = None, None
    for line in res_nm.stdout.splitlines():
        parts = line.strip().split()
        if len(parts) >= 3:
            if parts[2] == "begin_signature":
                sig_begin = int(parts[0], 16)
            elif parts[2] == "end_signature":
                sig_end = int(parts[0], 16)
    if sig_begin is None or sig_end is None:
        return False, "Could not find begin_signature or end_signature in ELF"

    # 3. Split the image: code -> IMEM (32-bit words), data -> DRAM
    for out, secs in ((text_bin, [".text.trap", ".text"]), (data_bin, [".data"])):
        cmd = [TOOLS["objcopy"], "-O", "binary"]
        for sec in secs:
            cmd += ["-j", sec]
        res = subprocess.run(cmd + [str(elf_file), str(out)], capture_output=True, text=True)
        if res.returncode != 0:
            return False, f"objcopy failed:\n{res.stderr}"
    for width, src, dst in ((32, text_bin, text_hex), (cfg["dram_width"], data_bin, data_hex)):
        res = subprocess.run([sys.executable, str(BIN2HEX), str(width), str(src), str(dst)],
                             capture_output=True, text=True)
        if res.returncode != 0:
            return False, f"bin2hex failed:\n{res.stderr}"

    # 4. Run simulation
    sim_bin = REPO_ROOT / "sim" / cfg["sim"]
    cmd_sim = [
        str(sim_bin),
        f"+IMEM={text_hex}",
        f"+DRAM={data_hex}",
        f"+SIGNATURE={sig_file}",
        f"+SIG_BEGIN=0x{sig_begin:08x}",
        f"+SIG_END=0x{sig_end:08x}",
    ]
    res_sim = subprocess.run(cmd_sim, capture_output=True, text=True)
    if "RESULT: PASS" not in res_sim.stdout:
        return False, f"Simulation did not PASS:\n{res_sim.stdout}\n{res_sim.stderr}"

    # 5. Compare signature
    if not sig_file.exists():
        return False, "Signature output file was not generated"

    def read_sig(path):
        with open(path, "r") as f:
            return [l.strip().lower() for l in f if l.strip() and not l.strip().startswith("#")]

    ref_lines = read_sig(ref_path)
    sig_lines = read_sig(sig_file)
    if ref_lines != sig_lines:
        msg = f"Signature mismatch (ref lines={len(ref_lines)}, got lines={len(sig_lines)})"
        if verbose:
            for i, (r, s) in enumerate(zip(ref_lines, sig_lines)):
                if r != s:
                    msg += f"\n  First diff at line {i}: expected {r}, got {s}"
                    break
        return False, msg
    return True, "PASS"


def main():
    parser = argparse.ArgumentParser(description="Run RISC-V Architectural Compliance Tests")
    parser.add_argument("--config", choices=["rv32", "rv64", "all"], default="all",
                        help="ROBX configuration (default: all)")
    parser.add_argument("--suite", choices=["I", "M", "C", "all"], default="all",
                        help="Test suite to run (default: I and M)")
    parser.add_argument("--test", type=str, default=None, help="Run specific test name")
    parser.add_argument("-j", "--jobs", type=int, default=min(os.cpu_count() or 4, 4),
                        help="Number of parallel jobs")
    parser.add_argument("-v", "--verbose", action="store_true", help="Verbose failure output")
    args = parser.parse_args()

    ensure_test_suite()

    names = ["rv32", "rv64"] if args.config == "all" else [args.config]
    all_tests = []
    skipped = []
    for name in names:
        cfg = dict(CONFIGS[name], name=name)
        sim_bin = REPO_ROOT / "sim" / cfg["sim"]
        if not sim_bin.exists():
            print(f"{YELLOW}Simulator {sim_bin} not found. Building it now...{RESET}")
            try:
                subprocess.run([str(REPO_ROOT / "build.sh"), "arch-sim"], check=True)
            except subprocess.CalledProcessError:
                sys.exit(f"ERROR: Failed to build simulator {sim_bin}")
        suites = cfg["suites"] if args.suite == "all" else [args.suite]
        for suite in suites:
            src_dir = SUITE / cfg["root"] / suite / "src"
            ref_dir = SUITE / cfg["root"] / suite / "references"
            if not src_dir.exists():
                continue
            for s_file in sorted(src_dir.glob("*.S")):
                if args.test and args.test not in s_file.stem:
                    continue
                ref_file = ref_dir / f"{s_file.stem}.reference_output"
                key = (name, suite, s_file.stem)
                if key in SKIP:
                    skipped.append((key, SKIP[key]))
                elif ref_file.exists():
                    all_tests.append((cfg, s_file, ref_file, suite))

    if not all_tests:
        sys.exit(f"No tests found for config={args.config}, suite={args.suite}, test={args.test}")

    print(f"\n{BOLD}{CYAN}======================================================================{RESET}")
    print(f"{BOLD}{CYAN}   ROBX RISC-V Architectural Compliance Verification Suite             {RESET}")
    print(f"{BOLD}{CYAN}======================================================================{RESET}")
    print(f"Toolchain : {TOOLS['gcc']}")
    print(f"Total     : {len(all_tests)} tests, configs: {', '.join(names)}")
    print(f"Parallel  : {args.jobs} worker threads\n")

    stats = {}   # (config, suite) -> [passed, failed]
    failures = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as executor:
        future_to_test = {
            executor.submit(run_single_test, cfg, s, r, suite, args.verbose): (cfg["name"], suite, s.stem)
            for cfg, s, r, suite in all_tests
        }
        for future in concurrent.futures.as_completed(future_to_test):
            cname, suite, name = future_to_test[future]
            try:
                ok, msg = future.result()
            except Exception as exc:
                ok, msg = False, f"Exception: {exc}"
            st = stats.setdefault((cname, suite), [0, 0])
            if ok:
                st[0] += 1
                status = f"{GREEN}PASS{RESET}"
            else:
                st[1] += 1
                status = f"{RED}FAIL{RESET}"
                failures.append((cname, suite, name, msg))
            print(f"  [{cname} {suite:^9}] {name:<28} ... {status}")

    print(f"\n{BOLD}{CYAN}======================================================================{RESET}")
    if args.suite == "all":
        print(f"{BOLD}NOT RUN:{RESET}")
        for k, why in NOT_RUN.items():
            print(f"  - {k}: {why}")
    for (cname, suite, name), why in skipped:
        print(f"  - SKIPPED {cname} {suite}/{name}: {why}")
    print(f"{BOLD}SUMMARY:{RESET}")
    for (cname, suite), (p, f) in sorted(stats.items()):
        print(f"  {cname} {suite:<4}: executed {p + f}, passed {p}, failed {f}")
    passed_count = sum(p for p, _ in stats.values())
    failed_count = sum(f for _, f in stats.values())
    print(f"  Total tests run : {passed_count + failed_count}")
    print(f"  {GREEN}Passed          : {passed_count}{RESET}")
    if failed_count:
        print(f"  Skipped         : {len(skipped)}")
        print(f"  {RED}Failed          : {failed_count}{RESET}")
        print(f"\n{BOLD}{RED}FAILURES:{RESET}")
        for cname, suite, name, msg in failures:
            print(f"  - [{cname} {suite}] {name}: {msg}")
        sys.exit(1)
    print(f"  Skipped         : {len(skipped)}")
    print(f"  {RED}Failed          : 0{RESET}")
    print(f"  {BOLD}{GREEN}ALL {passed_count} TESTS PASSED{RESET}\n")
    sys.exit(0)


if __name__ == "__main__":
    main()
