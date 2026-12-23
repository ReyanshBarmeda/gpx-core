# Cocotb tests for command-driven engine execution through gpu_top.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer
import struct

import test_gpu_raster as ref

CSR_CTRL = 0x000
CSR_STATUS = 0x004
CSR_FB_BASE = 0x01C
CSR_STRIDE = 0x020
CSR_CMD_BASE = 0x024
CSR_CMD_SIZE = 0x028
CSR_CMD_WPTR = 0x02C
CSR_CMD_RPTR = 0x030
CSR_DOORBELL = 0x034
CSR_FENCE_SEQ = 0x038
CSR_ENG_STATUS = 0x03C
CSR_FAULT_INFO = 0x040
CSR_DRAWS = 0x044
CSR_LAST_TAG = 0x048
CSR_EVENTS = 0x04C
CSR_SCAN_BASE = 0x050

PKT_STATE = 0x01
PKT_MATRIX = 0x02
PKT_VTEX = 0x03
PKT_DRAW = 0x07
PKT_FENCE = 0x08
PKT_PRESENT = 0x09
PKT_CLEAR = 0x0A

ST_BLEND = 0x01
ST_DEPTH_TEST = 0x02
ST_CULL_FACE = 0x07
ST_ALPHA_TEST = 0x0A
ST_SCISSOR_TEST = 0x0E
ST_VIEWPORT = 0x10

RING_BASE = 0x2000
RING_SIZE = 0x1000
POS_BASE = 0x1000
COL_BASE = 0x1800
FB_BASE = 0x0000
FB_STRIDE = 0x0100
FRAME_W = 64
FRAME_H = 8

ref.FRAME_H = FRAME_H

COLOR = (10, 20, 30, 255)
COLOR_WORD = 0xFF1E140A
CLEAR_COLOR = (0.25, 0.5, 0.75, 1.0)
CLEAR_WORD = 0xFFBF8040
TAG = 0x1234
FENCE_SEQ = 0x55


def hdr(op, words):
    return op | (words << 8)


def f32(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


async def axil_write(dut, addr, data):
    dut.s_awaddr.value = addr
    dut.s_awvalid.value = 1
    dut.s_wdata.value = data
    dut.s_wstrb.value = 0xF
    dut.s_wvalid.value = 1
    dut.s_bready.value = 1
    await RisingEdge(dut.clk)
    dut.s_awvalid.value = 0
    dut.s_wvalid.value = 0
    await Timer(1, unit="ns")
    while not int(dut.s_bvalid.value):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
    await RisingEdge(dut.clk)
    dut.s_bready.value = 0


async def axil_read(dut, addr):
    dut.s_araddr.value = addr
    dut.s_arvalid.value = 1
    dut.s_rready.value = 1
    await RisingEdge(dut.clk)
    dut.s_arvalid.value = 0
    await Timer(1, unit="ns")
    data = int(dut.s_rdata.value)
    await RisingEdge(dut.clk)
    dut.s_rready.value = 0
    return data


async def poke(dut, addr, value):
    dut.init_we.value = 1
    dut.init_addr.value = addr
    dut.init_data.value = value
    await RisingEdge(dut.clk)
    dut.init_we.value = 0


async def load_words(dut, base, words):
    assert base % 8 == 0
    beats = (len(words) + 1) // 2
    for i in range(beats):
        lo = words[2 * i] & 0xFFFFFFFF
        hi = words[2 * i + 1] & 0xFFFFFFFF if 2 * i + 1 < len(words) else 0
        await poke(dut, base + 8 * i, lo | (hi << 32))


async def peek32(dut, addr):
    dut.obs_addr.value = addr & 0xFFF8
    await Timer(1, unit="ns")
    data = int(dut.obs_data.value)
    return (data >> (32 if addr & 4 else 0)) & 0xFFFFFFFF


async def reset_dut(dut):
    dut.rst_n.value = 0
    dut.s_awaddr.value = 0
    dut.s_awvalid.value = 0
    dut.s_wdata.value = 0
    dut.s_wstrb.value = 0
    dut.s_wvalid.value = 0
    dut.s_bready.value = 0
    dut.s_araddr.value = 0
    dut.s_arvalid.value = 0
    dut.s_rready.value = 0
    dut.init_we.value = 0
    dut.init_addr.value = 0
    dut.init_data.value = 0
    dut.obs_addr.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


def triangle_verts():
    return [
        (-0.5, -0.5, 0.0, COLOR[0], COLOR[1], COLOR[2], COLOR[3], 0.0, 0.0),
        (0.5, -0.5, 0.0, COLOR[0], COLOR[1], COLOR[2], COLOR[3], 0.0, 0.0),
        (0.0, 0.5, 0.0, COLOR[0], COLOR[1], COLOR[2], COLOR[3], 0.0, 0.0),
    ]


def ring_program():
    st = [ST_VIEWPORT, 4, 0, 0, FRAME_W, FRAME_H,
          ST_DEPTH_TEST, 1, 0,
          ST_SCISSOR_TEST, 1, 0,
          ST_CULL_FACE, 1, 0,
          ST_BLEND, 1, 0,
          ST_ALPHA_TEST, 1, 0]
    words = [hdr(PKT_STATE, len(st))] + st
    mat = [f32(v) for v in ref.IDENTITY]
    words += [hdr(PKT_MATRIX, 17), 0] + mat
    info_pos = 12 | (3 << 16) | (3 << 20)
    info_color = 4 | (0 << 16) | (4 << 20)
    words += [hdr(PKT_VTEX, 16), 0x03, POS_BASE, COL_BASE, 0, 0, 0,
              info_pos, info_color, 0, 0, 0, 0, 0, 0, 0, 0]
    words += [hdr(PKT_DRAW, 4), 0, 3, 4, TAG]
    words += [hdr(PKT_FENCE, 1), FENCE_SEQ]
    return words


def clear_ring_program():
    st = [ST_VIEWPORT, 4, 0, 0, FRAME_W, FRAME_H,
          ST_DEPTH_TEST, 1, 0,
          ST_SCISSOR_TEST, 1, 0,
          ST_CULL_FACE, 1, 0,
          ST_BLEND, 1, 0,
          ST_ALPHA_TEST, 1, 0]
    words = [hdr(PKT_STATE, len(st))] + st
    mat = [f32(v) for v in ref.IDENTITY]
    words += [hdr(PKT_MATRIX, 17), 0] + mat
    info_pos = 12 | (3 << 16) | (3 << 20)
    info_color = 4 | (0 << 16) | (4 << 20)
    words += [hdr(PKT_VTEX, 16), 0x03, POS_BASE, COL_BASE, 0, 0, 0,
              info_pos, info_color, 0, 0, 0, 0, 0, 0, 0, 0]
    words += [hdr(PKT_CLEAR, 8), 0x4000, f32(1.0), 0]
    words += [f32(c) for c in CLEAR_COLOR]
    words += [0]
    words += [hdr(PKT_DRAW, 4), 0, 3, 4, TAG]
    words += [hdr(PKT_FENCE, 1), FENCE_SEQ]
    return words


@cocotb.test()
async def ring_draws_triangle(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)

    pos_words = []
    for v in triangle_verts():
        pos_words += [f32(v[0]), f32(v[1]), f32(v[2])]
    await load_words(dut, POS_BASE, pos_words)
    await load_words(dut, COL_BASE, [COLOR_WORD, COLOR_WORD, COLOR_WORD])

    words = ring_program()
    assert len(words) == 64
    await load_words(dut, RING_BASE, words)

    await axil_write(dut, CSR_FB_BASE, FB_BASE)
    await axil_write(dut, CSR_STRIDE, FB_STRIDE)
    await axil_write(dut, CSR_CMD_BASE, RING_BASE)
    await axil_write(dut, CSR_CMD_SIZE, RING_SIZE)
    await axil_write(dut, CSR_CMD_WPTR, len(words) * 4)
    await axil_write(dut, CSR_DOORBELL, 1)

    fence = 0
    for _ in range(4000):
        fence = await axil_read(dut, CSR_FENCE_SEQ)
        if fence == FENCE_SEQ:
            break
    assert fence == FENCE_SEQ, hex(fence)
    assert await axil_read(dut, CSR_CMD_RPTR) == len(words) * 4
    assert await axil_read(dut, CSR_FAULT_INFO) == 0
    assert await axil_read(dut, CSR_ENG_STATUS) == 0
    assert await axil_read(dut, CSR_DRAWS) == 1
    assert await axil_read(dut, CSR_LAST_TAG) == TAG
    assert await axil_read(dut, CSR_EVENTS) == 0

    exp = ref.render(triangle_verts(), ref.IDENTITY, (0, 0, FRAME_W, FRAME_H),
                     (0.0, 1.0), 0, ref.GL_LESS, 1, 0, ref.GL_CULL_BACK,
                     ref.GL_CCW, 0, (0, 0, FRAME_W, FRAME_H), {}, {})
    assert len(exp) > 30, len(exp)
    for (row, px), want in exp.items():
        got = await peek32(dut, FB_BASE + row * FB_STRIDE + px * 4)
        assert got == want, (px, row, hex(got), hex(want))
    assert await peek32(dut, FB_BASE) == 0


@cocotb.test()
async def clear_then_draw(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)

    pos_words = []
    for v in triangle_verts():
        pos_words += [f32(v[0]), f32(v[1]), f32(v[2])]
    await load_words(dut, POS_BASE, pos_words)
    await load_words(dut, COL_BASE, [COLOR_WORD, COLOR_WORD, COLOR_WORD])

    words = clear_ring_program()
    await load_words(dut, RING_BASE, words)

    await axil_write(dut, CSR_FB_BASE, FB_BASE)
    await axil_write(dut, CSR_STRIDE, FB_STRIDE)
    await axil_write(dut, CSR_CMD_BASE, RING_BASE)
    await axil_write(dut, CSR_CMD_SIZE, RING_SIZE)
    await axil_write(dut, CSR_CMD_WPTR, len(words) * 4)
    await axil_write(dut, CSR_DOORBELL, 1)

    fence = 0
    for _ in range(20000):
        fence = await axil_read(dut, CSR_FENCE_SEQ)
        if fence == FENCE_SEQ:
            break
    assert fence == FENCE_SEQ, hex(fence)
    assert await axil_read(dut, CSR_FAULT_INFO) == 0
    assert await axil_read(dut, CSR_DRAWS) == 1
    assert await axil_read(dut, CSR_LAST_TAG) == TAG
    assert await axil_read(dut, CSR_EVENTS) == 0x1

    for (x, y) in ((0, 0), (63, 0), (10, 7), (63, 7)):
        got = await peek32(dut, FB_BASE + y * FB_STRIDE + x * 4)
        assert got == CLEAR_WORD, (x, y, hex(got), hex(CLEAR_WORD))

    exp = ref.render(triangle_verts(), ref.IDENTITY, (0, 0, FRAME_W, FRAME_H),
                     (0.0, 1.0), 0, ref.GL_LESS, 1, 0, ref.GL_CULL_BACK,
                     ref.GL_CCW, 0, (0, 0, FRAME_W, FRAME_H), {}, {})
    assert len(exp) > 30, len(exp)
    for (row, px), want in exp.items():
        got = await peek32(dut, FB_BASE + row * FB_STRIDE + px * 4)
        assert got == want, (px, row, hex(got), hex(want))


@cocotb.test()
async def present_moves_scan_base(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)

    next_base = 0x0800
    words = [hdr(PKT_PRESENT, 2), FB_BASE, 0]
    words += [hdr(PKT_PRESENT, 2), next_base, 0]
    words += [hdr(PKT_FENCE, 1), FENCE_SEQ]
    await load_words(dut, RING_BASE, words)

    await axil_write(dut, CSR_FB_BASE, FB_BASE)
    await axil_write(dut, CSR_STRIDE, FB_STRIDE)
    await axil_write(dut, CSR_CMD_BASE, RING_BASE)
    await axil_write(dut, CSR_CMD_SIZE, RING_SIZE)
    await axil_write(dut, CSR_CMD_WPTR, len(words) * 4)
    await axil_write(dut, CSR_DOORBELL, 1)

    fence = 0
    for _ in range(4000):
        fence = await axil_read(dut, CSR_FENCE_SEQ)
        if fence == FENCE_SEQ:
            break
    assert fence == FENCE_SEQ, hex(fence)
    assert await axil_read(dut, CSR_FAULT_INFO) == 0
    assert await axil_read(dut, CSR_FB_BASE) == FB_BASE
    assert await axil_read(dut, CSR_SCAN_BASE) == next_base
    assert await axil_read(dut, CSR_EVENTS) == 0x2

    await axil_write(dut, CSR_FB_BASE, 0x1000)
    assert await axil_read(dut, CSR_FB_BASE) == 0x1000
    assert await axil_read(dut, CSR_SCAN_BASE) == next_base
