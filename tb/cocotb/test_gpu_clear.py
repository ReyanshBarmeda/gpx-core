# Cocotb tests for scissored color/depth/stencil clear.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer
import struct

FB_BASE = 0x0000
FB_STRIDE = 0x0100
Z_BASE = 0x4000
FRAME_W = 64
FRAME_H = 48

GL_COLOR_BIT = 0x00004000
GL_DEPTH_BIT = 0x00000100
GL_STENCIL_BIT = 0x00000400


def f32(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


async def reset(dut):
    dut.rst_n.value = 0
    dut.init_we.value = 0
    dut.init_addr.value = 0
    dut.init_data.value = 0
    dut.obs_addr.value = 0
    dut.fb_base.value = FB_BASE
    dut.fb_stride.value = FB_STRIDE
    dut.z_base.value = Z_BASE
    dut.clear_valid.value = 0
    dut.clear_words.value = 0
    dut.scr_en.value = 0
    dut.scr.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


async def poke64(dut, addr, data):
    dut.init_we.value = 1
    dut.init_addr.value = addr
    dut.init_data.value = data
    await RisingEdge(dut.clk)
    dut.init_we.value = 0
    await Timer(1, unit="ns")


async def peek32(dut, addr):
    dut.obs_addr.value = addr & 0xFFF8
    await Timer(1, unit="ns")
    data = int(dut.obs_data.value)
    return (data >> (32 if (addr & 4) else 0)) & 0xFFFFFFFF


async def run_clear(dut, mask, depth, stencil, rgba, scr_en=0, scr=(0, 0, 0, 0)):
    words = [mask, f32(depth)] + [f32(c) for c in rgba] + [stencil & 0xFFFFFFFF]
    word = 0
    for i, v in enumerate(words):
        word |= (v & 0xFFFFFFFF) << (32 * i)
    dut.clear_words.value = word
    dut.scr_en.value = scr_en & 1
    dut.scr.value = (scr[0] & 0xFFFFFFFF) | ((scr[1] & 0xFFFFFFFF) << 32) | \
                    ((scr[2] & 0xFFFFFFFF) << 64) | ((scr[3] & 0xFFFFFFFF) << 96)
    assert int(dut.clear_ready.value) == 1
    dut.clear_valid.value = 1
    await RisingEdge(dut.clk)
    dut.clear_valid.value = 0
    for _ in range(400000):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        if int(dut.clear_done.value):
            return
    raise AssertionError("clear did not finish")


@cocotb.test()
async def full_color_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (1.0, 0.5, 0.0, 1.0))
    want = 0xFF0080FF
    for y in (0, 1, 23, FRAME_H - 1):
        for x in (0, 1, 31, FRAME_W - 1):
            got = await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4)
            assert got == want, (x, y, hex(got), hex(want))


@cocotb.test()
async def scissor_color_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (0.0, 0.0, 0.0, 1.0))
    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (1.0, 0.0, 0.0, 1.0), 1, (10, 5, 8, 4))
    inside = 0xFF0000FF
    outside = 0xFF000000
    for (x, y) in ((10, 39), (17, 39), (10, 42), (17, 42)):
        assert await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4) == inside, (x, y)
    for (x, y) in ((9, 39), (18, 39), (10, 38), (10, 43), (0, 0), (63, 47)):
        assert await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4) == outside, (x, y)


@cocotb.test()
async def odd_scissor_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (0.0, 0.0, 0.0, 1.0))
    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (0.0, 1.0, 0.0, 1.0), 1, (5, 2, 3, 1))
    inside = 0xFF00FF00
    outside = 0xFF000000
    for x in (5, 6, 7):
        assert await peek32(dut, FB_BASE + 45 * FB_STRIDE + x * 4) == inside, x
    for (x, y) in ((4, 45), (8, 45), (5, 44), (5, 46)):
        assert await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4) == outside, (x, y)


@cocotb.test()
async def negative_scissor_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (0.0, 0.0, 0.0, 1.0))
    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (1.0, 0.0, 0.0, 1.0),
                    1, (0xFFFFFFFE, 0xFFFFFFFD, 5, 7))
    inside = 0xFF0000FF
    outside = 0xFF000000
    for (x, y) in ((0, 44), (2, 44), (0, 47), (2, 47)):
        assert await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4) == inside, (x, y)
    for (x, y) in ((3, 44), (0, 43)):
        assert await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4) == outside, (x, y)

    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (0.0, 1.0, 0.0, 1.0),
                    1, (0xFFFFFFF6, 0xFFFFFFF6, 5, 5))
    for (x, y) in ((0, 0), (63, 47), (2, 47)):
        want = inside if (x, y) == (2, 47) else outside
        assert await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4) == want, (x, y)


@cocotb.test()
async def color_and_depth_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    await run_clear(dut, GL_DEPTH_BIT, 1.0, 0, (0.0, 0.0, 0.0, 0.0))
    await run_clear(dut, GL_COLOR_BIT | GL_DEPTH_BIT, 0.0, 0,
                    (0.0, 0.0, 1.0, 1.0))
    color = 0xFFFF0000
    for row in (0, 1, 7, FRAME_H - 1):
        for x in (0, 1, 31, FRAME_W - 1):
            got = await peek32(dut, FB_BASE + row * FB_STRIDE + x * 4)
            assert got == color, (x, row, hex(got))
            got = await peek32(dut, Z_BASE + row * FB_STRIDE + x * 4)
            assert got == 0, (x, row, hex(got))


@cocotb.test()
async def depth_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (0.0, 0.0, 0.0, 1.0))
    await run_clear(dut, GL_DEPTH_BIT, 1.0, 0, (0.0, 0.0, 0.0, 0.0))
    for y in (0, 1, FRAME_H - 1):
        for x in (0, 31, FRAME_W - 1):
            got = await peek32(dut, Z_BASE + y * FB_STRIDE + x * 4)
            assert got == 0x00FFFFFF, (x, y, hex(got))
    assert await peek32(dut, FB_BASE) == 0xFF000000


@cocotb.test()
async def stencil_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    await run_clear(dut, GL_COLOR_BIT, 1.0, 0, (0.0, 0.0, 0.0, 1.0))
    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            await poke64(dut, Z_BASE + row * FB_STRIDE + w * 8, 0x0012345600123456)
    await run_clear(dut, GL_STENCIL_BIT, 0.0, 0x5A, (1.0, 0.0, 0.0, 1.0))
    zword = 0x5A123456
    for y in (0, 1, FRAME_H - 1):
        for x in (0, 1, 31, FRAME_W - 1):
            got = await peek32(dut, Z_BASE + y * FB_STRIDE + x * 4)
            assert got == zword, (x, y, hex(got))
    assert await peek32(dut, FB_BASE) == 0xFF000000

    await run_clear(dut, GL_DEPTH_BIT | GL_STENCIL_BIT, 0.25, 0xC3,
                    (0.0, 1.0, 0.0, 1.0))
    zword = 0xC3400000
    for y in (0, 1, FRAME_H - 1):
        for x in (0, 1, 31, FRAME_W - 1):
            got = await peek32(dut, Z_BASE + y * FB_STRIDE + x * 4)
            assert got == zword, (x, y, hex(got))
    assert await peek32(dut, FB_BASE) == 0xFF000000


@cocotb.test()
async def scissor_stencil_clear(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            await poke64(dut, Z_BASE + row * FB_STRIDE + w * 8, 0x0011111100111111)
    await run_clear(dut, GL_STENCIL_BIT, 0.0, 0x77, (0.0, 0.0, 0.0, 0.0),
                    1, (5, 2, 3, 1))
    inside = 0x77111111
    outside = 0x00111111
    for x in (5, 6, 7):
        got = await peek32(dut, Z_BASE + 45 * FB_STRIDE + x * 4)
        assert got == inside, (x, hex(got))
    for (x, y) in ((4, 45), (8, 45), (5, 44), (5, 46)):
        got = await peek32(dut, Z_BASE + y * FB_STRIDE + x * 4)
        assert got == outside, (x, y, hex(got))
