# Cocotb tests for round_robin_arb.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

N = 4


def onehot(value):
    return value != 0 and (value & (value - 1)) == 0


@cocotb.test()
async def rotation_and_onehot(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    dut.rst_n.value = 0
    dut.i_req.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    for req in range(1, 1 << N):
        dut.i_req.value = req
        await Timer(1, unit="ns")
        gnt = int(dut.o_gnt.value)
        assert onehot(gnt)
        assert gnt & ~req == 0

    dut.i_req.value = 0
    await Timer(1, unit="ns")
    assert int(dut.o_gnt.value) == 0

    dut.rst_n.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    dut.i_req.value = (1 << N) - 1
    expected = [0, 1, 2, 3, 0, 1, 2, 3]
    for want in expected:
        await Timer(1, unit="ns")
        assert int(dut.o_gnt.value) == (1 << want)
        await RisingEdge(dut.clk)

    dut.i_req.value = 0b1010
    seen = set()
    for _ in range(8):
        await Timer(1, unit="ns")
        gnt = int(dut.o_gnt.value)
        assert onehot(gnt)
        assert gnt & 0b0101 == 0
        seen.add(gnt)
        await RisingEdge(dut.clk)

    assert seen == {0b0010, 0b1000}
