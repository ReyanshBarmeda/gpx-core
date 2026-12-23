# Cocotb tests for command parsing, state/texdef tables, VBO writes, faults, and draw/clear ordering.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

PKT_NOP = 0x00
PKT_STATE = 0x01
PKT_MATRIX = 0x02
PKT_VTEX = 0x03
PKT_TEXDEF = 0x04
PKT_VBO_ALLOC = 0x05
PKT_VBO_WRITE = 0x06
PKT_DRAW = 0x07
PKT_FENCE = 0x08
PKT_PRESENT = 0x09
PKT_CLEAR = 0x0A

ST_DEPTH_FUNC = 0x03
ST_DEPTH_MASK = 0x04
ST_CULL_MODE = 0x08
ST_VIEWPORT = 0x10
ST_DEPTH_RANGE = 0x11

FAULT_OPCODE = 0x01
FAULT_LENGTH = 0x02
FAULT_FIELD = 0x03
FAULT_RING = 0x04
FAULT_VRAM = 0x05
FAULT_VTEX = 0x06
FAULT_TEX = 0x07
FAULT_ALIGN = 0x08

F_ONE = 0x3F800000
F_HALF = 0x3F000000

RING_BASE = 0x100
RING_SIZE = 0x1000


def hdr(op, words):
    return op | (words << 8)


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.init_we.value = 0
    dut.init_addr.value = 0
    dut.init_data.value = 0
    dut.obs_addr.value = 0
    dut.cmd_base.value = RING_BASE
    dut.cmd_size.value = RING_SIZE
    dut.cmd_wptr.value = 0
    dut.cmd_reset.value = 0
    dut.draw_ready.value = 0
    dut.draw_done.value = 0
    dut.st_field.value = 0
    dut.st_index.value = 0
    dut.mat_addr.value = 0
    dut.tex_handle.value = 0
    dut.aux_sel.value = 0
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
    beat = addr & 0xFFF8
    dut.obs_addr.value = beat
    await Timer(1, unit="ns")
    data = int(dut.obs_data.value)
    return (data >> (32 if (addr & 4) else 0)) & 0xFFFFFFFF


async def load_words(dut, base, words):
    assert base % 8 == 0
    beats = (len(words) + 1) // 2
    for i in range(beats):
        lo = words[2 * i] & 0xFFFFFFFF
        hi = words[2 * i + 1] & 0xFFFFFFFF if 2 * i + 1 < len(words) else 0
        await poke64(dut, base + 8 * i, lo | (hi << 32))


async def wait_done(dut, limit=20000):
    for _ in range(limit):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        if int(dut.busy.value) == 0:
            return
    raise AssertionError("engine did not go idle")


async def wait_fault(dut, limit=20000):
    for _ in range(limit):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        if int(dut.fault.value) == 1:
            return
    raise AssertionError("engine did not fault")


async def soft_reset(dut):
    dut.cmd_wptr.value = 0
    dut.cmd_reset.value = 1
    await RisingEdge(dut.clk)
    dut.cmd_reset.value = 0
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


async def run_ring(dut, words, base=RING_BASE):
    await load_words(dut, base, words)
    dut.cmd_wptr.value = len(words) * 4
    await wait_done(dut)


async def read_state(dut, field, index=0):
    dut.st_field.value = field
    dut.st_index.value = index
    await Timer(1, unit="ns")
    return int(dut.st_value.value) & 0xFFFFFFFF


async def read_matrix(dut, addr):
    dut.mat_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.mat_value.value) & 0xFFFFFFFF


async def read_tex(dut, handle):
    dut.tex_handle.value = handle & 0xFFFFFFFF
    await Timer(1, unit="ns")
    return (
        int(dut.tex_hit.value),
        int(dut.tex_wh.value) & 0xFFFFFFFF,
        int(dut.tex_fmt.value) & 0xFFFFFFFF,
        int(dut.tex_sampler.value) & 0xFFFFFFFF,
    )


async def read_aux(dut, index):
    dut.aux_sel.value = index
    await Timer(1, unit="ns")
    return int(dut.aux_value.value) & 0xFFFFFFFF


@cocotb.test()
async def state_and_matrix(dut):
    await start(dut)

    assert await read_state(dut, ST_DEPTH_FUNC) == 0x0201
    assert await read_state(dut, ST_DEPTH_MASK) == 1
    assert await read_state(dut, ST_CULL_MODE) == 0x0405
    assert await read_state(dut, ST_DEPTH_RANGE, 0) == 0
    assert await read_state(dut, ST_DEPTH_RANGE, 1) == F_ONE

    mat = [F_ONE + i for i in range(16)]
    words = [hdr(PKT_NOP, 0)]
    words += [hdr(PKT_STATE, 9), ST_VIEWPORT, 4, 10, 20, 640, 480,
              ST_DEPTH_FUNC, 1, 0x0207]
    words += [hdr(PKT_MATRIX, 17), 2] + mat
    words += [hdr(PKT_FENCE, 1), 0x55]
    await run_ring(dut, words)

    assert int(dut.fault.value) == 0
    assert int(dut.cmd_rptr.value) == len(words) * 4
    assert int(dut.fence_seq.value) == 0x55
    assert await read_state(dut, ST_VIEWPORT, 0) == 10
    assert await read_state(dut, ST_VIEWPORT, 1) == 20
    assert await read_state(dut, ST_VIEWPORT, 2) == 640
    assert await read_state(dut, ST_VIEWPORT, 3) == 480
    assert await read_state(dut, ST_DEPTH_FUNC) == 0x0207
    for i in range(16):
        assert await read_matrix(dut, 32 + i) == mat[i], i
    assert await read_matrix(dut, 0) == F_ONE
    assert await read_matrix(dut, 5) == F_ONE
    assert int(dut.draws_issued.value) == 0


@cocotb.test()
async def draw_handoff_and_present(dut):
    await start(dut)

    clear_count = 0
    present_count = 0

    async def pulses():
        nonlocal clear_count, present_count
        while True:
            await RisingEdge(dut.clk)
            await Timer(1, unit="ns")
            if int(dut.clear.value):
                clear_count += 1
            if int(dut.present.value):
                present_count += 1

    task = cocotb.start_soon(pulses())

    info_pos = 12 | (3 << 16) | (3 << 20)
    info_color = 4 | (0 << 16) | (4 << 20)
    info_tex0 = 8 | (3 << 16) | (2 << 20)
    words = [hdr(PKT_VTEX, 16),
             0x07, 0x100, 0x200, 0x300, 0, 0,
             info_pos, info_color, info_tex0, 0, 0, 0, 0, 0, 0, 0]
    words += [hdr(PKT_DRAW, 4), 2, 6, 4, 0x1234]
    words += [hdr(PKT_CLEAR, 8), 0x71, F_HALF, 0xAB, F_ONE, 0, 0, F_ONE, F_ONE]
    words += [hdr(PKT_PRESENT, 2), 0x12340000, 3]
    words += [hdr(PKT_FENCE, 1), 7]
    await load_words(dut, RING_BASE, words)
    dut.cmd_wptr.value = len(words) * 4

    for _ in range(4000):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        if int(dut.draw_valid.value) == 1:
            break
    else:
        raise AssertionError("draw was not offered")
    assert int(dut.draw_first.value) == 2
    assert int(dut.draw_count.value) == 6
    assert int(dut.draw_prim.value) == 4
    assert int(dut.draw_tag.value) == 0x1234
    assert int(dut.draw_mask.value) == 0x07
    vaddr = int(dut.draw_vaddr.value)
    info = int(dut.draw_info.value)
    assert vaddr & 0xFFFFFFFF == 0x100
    assert (vaddr >> 32) & 0xFFFFFFFF == 0x200
    assert (vaddr >> 64) & 0xFFFFFFFF == 0x300
    assert info & 0xFFFFFFFF == info_pos
    assert (info >> 32) & 0xFFFFFFFF == info_color
    assert (info >> 64) & 0xFFFFFFFF == info_tex0
    assert int(dut.draws_issued.value) == 0
    assert int(dut.busy.value) == 1

    dut.draw_ready.value = 1
    await RisingEdge(dut.clk)
    dut.draw_ready.value = 0
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")
    assert int(dut.draws_issued.value) == 1
    assert int(dut.draw_valid.value) == 0

    for _ in range(40):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
    assert int(dut.fence_seq.value) == 0
    assert int(dut.busy.value) == 1
    assert present_count == 0
    assert clear_count == 0

    dut.draw_done.value = 1
    await RisingEdge(dut.clk)
    dut.draw_done.value = 0
    await wait_done(dut)

    task.cancel()
    assert clear_count == 1
    assert present_count == 1
    assert int(dut.fence_seq.value) == 7
    assert int(dut.cmd_rptr.value) == len(words) * 4
    assert await read_aux(dut, 0) == 0x71
    assert await read_aux(dut, 1) == F_HALF
    assert await read_aux(dut, 2) == 0xAB
    assert await read_aux(dut, 3) == F_ONE
    assert await read_aux(dut, 6) == F_ONE
    assert await read_aux(dut, 7) == F_ONE
    assert await read_aux(dut, 9) == 0x12340000
    assert await read_aux(dut, 10) == 3


@cocotb.test()
async def texture_definitions(dut):
    await start(dut)

    words = [hdr(PKT_TEXDEF, 8), 0x1000, 0x1000, 0x00200040, 7, 0x321, 0, 0, 0]
    words += [hdr(PKT_TEXDEF, 8), 0x1000, 0x1000, 0x00100080, 11, 0x111, 0, 0, 0]
    words += [hdr(PKT_TEXDEF, 8), 0x2000, 0x2000, 0x00100010, 0x0301, 0, 0, 0, 0]
    words += [hdr(PKT_FENCE, 1), 3]
    await run_ring(dut, words)

    assert int(dut.fault.value) == 0
    hit, wh, fmt, sampler = await read_tex(dut, 0x1000)
    assert hit == 1
    assert wh == 0x00100080
    assert fmt == 11
    assert sampler == 0x111
    hit, wh, fmt, sampler = await read_tex(dut, 0x2000)
    assert hit == 1
    assert wh == 0x00100010
    assert fmt == 0x0301
    assert sampler == 0
    hit, wh, fmt, sampler = await read_tex(dut, 0x3000)
    assert hit == 0
    assert wh == 0
    assert fmt == 0
    assert sampler == 0


@cocotb.test()
async def vbo_writes(dut):
    await start(dut)

    words = [hdr(PKT_VBO_ALLOC, 4), 0, 0x400, 2, 0]
    words += [hdr(PKT_VBO_WRITE, 6), 0, 0x40, 12,
              0x11223344, 0x55667788, 0x99AABBCC]
    words += [hdr(PKT_VBO_WRITE, 5), 0, 0x50, 6, 0xAABBCCDD, 0xEEFF0011]
    words += [hdr(PKT_FENCE, 1), 1]
    await run_ring(dut, words)

    assert int(dut.fault.value) == 0
    assert await peek32(dut, 0x40) == 0x11223344
    assert await peek32(dut, 0x44) == 0x55667788
    assert await peek32(dut, 0x48) == 0x99AABBCC
    assert await peek32(dut, 0x50) == 0xAABBCCDD
    assert await peek32(dut, 0x54) == 0x00000011


@cocotb.test()
async def ring_wraps(dut):
    await start(dut)

    dut.cmd_size.value = 0x40
    await load_words(dut, RING_BASE, [hdr(PKT_NOP, 0)] * 16)

    dut.cmd_wptr.value = 0x3C
    await wait_done(dut)
    assert int(dut.cmd_rptr.value) == 0x3C

    dut.cmd_wptr.value = 0
    await wait_done(dut)
    assert int(dut.cmd_rptr.value) == 0

    dut.cmd_wptr.value = 8
    await wait_done(dut)
    assert int(dut.cmd_rptr.value) == 8
    assert int(dut.fault.value) == 0


@cocotb.test()
async def fault_reporting(dut):
    await start(dut)
    dut.cmd_size.value = RING_SIZE

    await load_words(dut, RING_BASE, [0x7F])
    dut.cmd_wptr.value = 4
    await wait_fault(dut)
    assert int(dut.fault_info.value) == (0x7F << 16) | FAULT_OPCODE

    await soft_reset(dut)
    await load_words(dut, RING_BASE, [hdr(PKT_MATRIX, 16)])
    dut.cmd_wptr.value = 4
    await wait_fault(dut)
    assert int(dut.fault_info.value) == (PKT_MATRIX << 16) | (16 << 8) | FAULT_LENGTH

    await soft_reset(dut)
    await load_words(dut, RING_BASE, [hdr(PKT_STATE, 3), 0x40, 1, 0])
    dut.cmd_wptr.value = 16
    await wait_fault(dut)
    assert int(dut.fault_info.value) == (PKT_STATE << 16) | (3 << 8) | FAULT_FIELD

    await soft_reset(dut)
    vtex_body = [0x01, 0x10000] + [0] * 14
    vtex = [hdr(PKT_VTEX, 16)] + vtex_body
    await load_words(dut, RING_BASE, vtex)
    dut.cmd_wptr.value = len(vtex) * 4
    await wait_fault(dut)
    assert int(dut.fault_info.value) == (PKT_VTEX << 16) | (16 << 8) | FAULT_VRAM

    await soft_reset(dut)
    texdef = [hdr(PKT_TEXDEF, 8), 0x1000, 0x1000, 0x00200040, 0x0507, 0, 0, 0, 0]
    await load_words(dut, RING_BASE, texdef)
    dut.cmd_wptr.value = len(texdef) * 4
    await wait_fault(dut)
    assert int(dut.fault_info.value) == (PKT_TEXDEF << 16) | (8 << 8) | FAULT_TEX

    await soft_reset(dut)
    vbo = [hdr(PKT_VBO_WRITE, 4), 0, 0x52, 4, 0]
    await load_words(dut, RING_BASE, vbo)
    dut.cmd_wptr.value = len(vbo) * 4
    await wait_fault(dut)
    assert int(dut.fault_info.value) == (PKT_VBO_WRITE << 16) | (4 << 8) | FAULT_ALIGN

    for _ in range(3):
        assert int(dut.busy.value) == 1
        await RisingEdge(dut.clk)

    await soft_reset(dut)
    dut.cmd_size.value = 8
    await load_words(dut, RING_BASE, [hdr(PKT_STATE, 2), 0])
    dut.cmd_wptr.value = 4
    await wait_fault(dut)
    assert int(dut.fault_info.value) == (PKT_STATE << 16) | (2 << 8) | FAULT_RING

    await soft_reset(dut)
    dut.cmd_size.value = 6
    dut.cmd_wptr.value = 4
    await wait_fault(dut)
    assert int(dut.fault_info.value) == FAULT_RING

    await soft_reset(dut)
    assert int(dut.fault.value) == 0
    assert int(dut.cmd_rptr.value) == 0
