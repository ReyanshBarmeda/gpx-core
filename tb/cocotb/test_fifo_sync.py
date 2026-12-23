# Cocotb tests for fifo_sync.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

DEPTH = 16


async def reset(dut):
    dut.rst_n.value = 0
    dut.i_flush.value = 0
    dut.i_wr_en.value = 0
    dut.i_rd_en.value = 0
    dut.i_wr_data.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


async def tick(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


@cocotb.test()
async def ordering_fullness_flush(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    assert int(dut.o_empty.value) == 1
    assert int(dut.o_count.value) == 0

    for i in range(DEPTH):
        dut.i_wr_en.value = 1
        dut.i_wr_data.value = i
        await tick(dut)
    dut.i_wr_en.value = 0
    await tick(dut)

    assert int(dut.o_full.value) == 1
    assert int(dut.o_count.value) == DEPTH

    dut.i_wr_en.value = 1
    dut.i_wr_data.value = 0xEE
    await tick(dut)
    dut.i_wr_en.value = 0
    assert int(dut.o_count.value) == DEPTH

    seen = []
    for _ in range(DEPTH):
        dut.i_rd_en.value = 1
        await tick(dut)
        seen.append(int(dut.o_rd_data.value))
    dut.i_rd_en.value = 0
    await tick(dut)

    assert seen == list(range(DEPTH))
    assert int(dut.o_empty.value) == 1
    assert int(dut.o_count.value) == 0

    dut.i_rd_en.value = 1
    await tick(dut)
    dut.i_rd_en.value = 0
    assert int(dut.o_count.value) == 0

    dut.i_wr_en.value = 1
    dut.i_wr_data.value = 0x5A
    await tick(dut)
    dut.i_wr_en.value = 0
    assert int(dut.o_count.value) == 1

    dut.i_wr_en.value = 1
    dut.i_wr_data.value = 0xA5
    dut.i_rd_en.value = 1
    await tick(dut)
    assert int(dut.o_count.value) == 1
    assert int(dut.o_rd_data.value) == 0x5A
    dut.i_wr_en.value = 0
    dut.i_rd_en.value = 0

    await tick(dut)
    assert int(dut.o_rd_data.value) == 0x5A

    dut.i_flush.value = 1
    await tick(dut)
    dut.i_flush.value = 0
    await tick(dut)
    assert int(dut.o_empty.value) == 1
    assert int(dut.o_count.value) == 0
