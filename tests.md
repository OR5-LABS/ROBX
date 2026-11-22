# Verification Matrix & Test Status — Garuda

Full pass/fail results for the verification suites on **Garuda**. Verified against **Verilator 5.020** and **RISC-V GCC 13.2**. Regression tests are tracked in `tests/expected.txt` and verified via `./run_tests.sh`.

---

## Regression Test Suite

Run with `make test` or `./run_tests.sh`:

| Script | Exit | PASS lines | FAIL lines | Description | Status |
| :--- | :---: | :---: | :---: | :--- | :---: |
| `build.sh` | 0 | 1 | 0 | RV32IM SoC smoke test with scoreboard check | **PASS** |
| `build64.sh` | 0 | 1 | 0 | RV64IM experimental core smoke test in Verilator | **PASS** |
| `build_perf.sh` | 0 | 1 | 0 | Scoreboard latency-tolerance & multicycle performance test | **PASS** |
| `build_rob.sh` | 0 | 1 | 0 | Reorder buffer in-order commit and precise trap flush test | **PASS** |
| `build_rvfi.sh` | 0 | 2 | 0 | Dual-channel RVFI trace checker + negative control | **PASS** |
| `run_debug.sh` | 0 | 1 | 2 | RISC-V Debug halt/resume + negative control (2 expected fails) | **PASS** |
| `run_isa.sh` | 0 | 115 | 0 | Official riscv-tests (rv32ui, rv32um, rv64ui, rv64um) | **PASS** |

---

## Official RISC-V ISA Tests

Run with `make isa` or `./run_isa.sh`:

Vendored official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) sources (`third_party/riscv-tests/`):

| Suite | Core | Tests Passed | Tests Failed | Tests Skipped | Notes |
| :--- | :--- | :---: | :---: | :---: | :--- |
| **rv32ui** | `garuda_core` (RV32) | **41** | 0 | 1 | 1 skip: `fence_i` (Harvard memory architecture) |
| **rv32um** | `garuda_core` (RV32) | **8** | 0 | 0 | Full hardware multiply & divide |
| **rv64ui** | `garuda64_core` (RV64) | **53** | 0 | 1 | 1 skip: `fence_i` (Harvard memory architecture) |
| **rv64um** | `garuda64_core` (RV64) | **13** | 0 | 0 | Full 64-bit hardware multiply & divide |
| **Total** | | **115 / 115** | **0** | **2** | **100% Pass Rate** |

### Skipped Tests
- `fence_i` (rv32ui & rv64ui): Skipped because Harvard memory map has dedicated read-only IMEM port at `0x0000_0000` which cannot be written by the data port.
- Misaligned load/store tests pass in hardware (split into two memory beats).
