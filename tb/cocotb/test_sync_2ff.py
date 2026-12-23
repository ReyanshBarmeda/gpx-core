# Cocotb tests for sync_2ff.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


async def reset(dut):
    dut.rst_n.value = 0
    dut.i_d.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


@cocotb.test()
async def latency_is_two(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    history = [0, 0]
    values = [0x11, 0x22, 0x33, 0x44, 0x7E, 0xA5, 0xFF, 0x00, 0x5A]

    for value in values:
        dut.i_d.value = value
        history.append(value)
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        assert int(dut.o_q.value) == history[-2]
