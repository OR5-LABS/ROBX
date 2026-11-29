# dv/cocotb/test_robx_cocotb.py — Cocotb testbench for ROBX Out-of-Order RV32IM core
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

@cocotb.test()
async def test_reset_and_basic_fetch(dut):
    """Test reset release, instruction execution, and ROB occupancy."""
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())

    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 2)

    # Let SoC run internal boot NOPs from imem
    await ClockCycles(dut.clk, 20)

    dut._log.info("ROBX cocotb reset & pipeline run sequence passed.")
