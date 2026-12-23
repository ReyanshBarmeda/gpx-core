# Cocotb tests for dma_copy burst and alignment behavior.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


async def reset(dut):
    dut.rst_n.value = 0
    dut.i_start.value = 0
    dut.i_src.value = 0
    dut.i_dst.value = 0
    dut.i_len.value = 0
    dut.init_we.value = 0
    dut.init_addr.value = 0
    dut.init_data.value = 0
    dut.obs_addr.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


async def poke(dut, addr, value):
    dut.init_we.value = 1
    dut.init_addr.value = addr
    dut.init_data.value = value
    await RisingEdge(dut.clk)
    dut.init_we.value = 0


async def peek(dut, addr):
    dut.obs_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.obs_data.value)


async def run(dut, src, dst, length):
    dut.i_src.value = src
    dut.i_dst.value = dst
    dut.i_len.value = length
    dut.i_start.value = 1
    await RisingEdge(dut.clk)
    dut.i_start.value = 0
    await RisingEdge(dut.o_done)
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


@cocotb.test()
async def copies_words_in_order(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    pattern = [0xA500000000000000 + i for i in range(8)]
    for i, value in enumerate(pattern):
        await poke(dut, i * 8, value)

    for i, value in enumerate(pattern):
        assert await peek(dut, i * 8) == value

    await run(dut, 0, 0x200, 64)

    for i, value in enumerate(pattern):
        assert await peek(dut, 0x200 + i * 8) == value

    for i, value in enumerate(pattern):
        assert await peek(dut, i * 8) == value

    assert int(dut.o_busy.value) == 0
    assert int(dut.o_done.value) == 0

    dut.i_src.value = 0
    dut.i_dst.value = 0x300
    dut.i_len.value = 0
    dut.i_start.value = 1
    await RisingEdge(dut.clk)
    dut.i_start.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk)
    assert int(dut.o_busy.value) == 0
    assert int(dut.o_done.value) == 0

    dut.i_len.value = 12
    dut.i_start.value = 1
    await RisingEdge(dut.clk)
    dut.i_start.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk)
    assert int(dut.o_busy.value) == 0
    assert int(dut.o_done.value) == 0

    await run(dut, 0x200, 0x400, 64)

    for i, value in enumerate(pattern):
        assert await peek(dut, 0x400 + i * 8) == value

    assert int(dut.o_busy.value) == 0
