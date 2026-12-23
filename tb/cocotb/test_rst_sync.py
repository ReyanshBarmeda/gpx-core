# Cocotb tests for rst_sync.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


async def reset(dut):
    dut.i_rst_n.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.i_rst_n.value = 1
    await RisingEdge(dut.clk)


@cocotb.test()
async def deassert_is_synchronous(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    dut.i_rst_n.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        assert int(dut.o_rst_n.value) == 0

    dut.i_rst_n.value = 1
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")
    assert int(dut.o_rst_n.value) == 0

    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")
    assert int(dut.o_rst_n.value) == 1

    for _ in range(3):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        assert int(dut.o_rst_n.value) == 1
