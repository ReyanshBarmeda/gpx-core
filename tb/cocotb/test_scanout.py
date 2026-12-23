# Cocotb tests for scanout line fetches, base latching, and underrun reporting.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

H_ACTIVE = 64
H_SYNC = 4
V_ACTIVE = 8
V_SYNC = 2
LINE_CYCLES = 84
FRAME_LINES = 14
FRAME_CYCLES = LINE_CYCLES * FRAME_LINES

FB_BASE = 0x100
FB_STRIDE = 0x100


def pixel(line, x):
    return ((line & 0xFF) << 16) | ((x & 0xFF) << 8) | 0x5A


def expected_rgb(line, x):
    return (0x5A << 16) | ((x & 0xFF) << 8) | (line & 0xFF)


async def poke(dut, addr, value):
    dut.init_we.value = 1
    dut.init_addr.value = addr
    dut.init_data.value = value
    await RisingEdge(dut.clk)
    dut.init_we.value = 0


async def dump(dut, addr):
    dut.obs_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.obs_data.value)


async def load_frame(dut):
    for line in range(V_ACTIVE):
        for word in range(H_ACTIVE // 2):
            lo = pixel(line, word * 2)
            hi = pixel(line, word * 2 + 1)
            addr = FB_BASE + line * FB_STRIDE + word * 8
            await poke(dut, addr, (hi << 32) | lo)


def rgb_out(word):
    return ((word & 0xFF) << 16) | (word & 0xFF00) | ((word >> 16) & 0xFF)


async def load_solid(dut, base, word):
    packed = (word << 32) | word
    for line in range(V_ACTIVE):
        for w in range(H_ACTIVE // 2):
            await poke(dut, base + line * FB_STRIDE + w * 8, packed)


async def capture_frame(dut):
    rows = []
    row = []
    prev_hs = int(dut.o_hsync.value)
    prev_vs = int(dut.o_vsync.value)
    while True:
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        de = int(dut.o_de.value)
        hs = int(dut.o_hsync.value)
        vs = int(dut.o_vsync.value)
        if vs and not prev_vs:
            break
        if de:
            row.append(int(dut.o_rgb.value))
        if hs and not prev_hs and row:
            rows.append(row)
            row = []
        prev_hs = hs
        prev_vs = vs
    return rows


@cocotb.test()
async def fetches_lines_and_holds_timing(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    dut.rst_n.value = 0
    dut.i_enable.value = 0
    dut.i_fb_base.value = FB_BASE
    dut.i_fb_stride.value = FB_STRIDE
    dut.init_we.value = 0
    dut.init_addr.value = 0
    dut.init_data.value = 0
    dut.obs_addr.value = 0

    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    await load_frame(dut)

    for line in (0, 1, 7):
        word = await dump(dut, FB_BASE + line * FB_STRIDE + 5 * 8)
        want = (pixel(line, 11) << 32) | pixel(line, 10)
        assert word == want, f"memory line {line} not loaded"

    dut.i_enable.value = 1

    rows = []
    row = []
    frame = []
    done = []
    hs_widths = []
    hs_run = 0
    vs_cycles = 0
    prev_hs = 0
    prev_vs = 0

    for _ in range(3 * FRAME_CYCLES):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        de = int(dut.o_de.value)
        hs = int(dut.o_hsync.value)
        vs = int(dut.o_vsync.value)

        if vs and not prev_vs:
            if len(frame) == V_ACTIVE:
                done = frame
            frame = []
        if de:
            row.append(int(dut.o_rgb.value))
        if vs:
            vs_cycles += 1
        if hs:
            hs_run += 1
        elif prev_hs:
            hs_widths.append(hs_run)
            hs_run = 0
        if hs and not prev_hs:
            rows.append(row)
            if len(row) == H_ACTIVE and len(frame) < V_ACTIVE:
                frame.append(row)
            row = []
        prev_hs = hs
        prev_vs = vs

    assert int(dut.o_underrun.value) == 0
    assert len(rows) >= 2 * V_ACTIVE
    assert all(len(r) in (0, H_ACTIVE) for r in rows[1:]), [len(r) for r in rows]
    if len(frame) == V_ACTIVE:
        done = frame
    assert len(done) == V_ACTIVE, len(done)

    for line in range(V_ACTIVE):
        want = [expected_rgb(line, x) for x in range(H_ACTIVE)]
        assert done[line] == want, f"line {line} mismatched"

    assert len(hs_widths) >= 2 * FRAME_LINES
    assert all(w == H_SYNC for w in hs_widths), f"hsync widths {set(hs_widths)}"
    assert vs_cycles % (V_SYNC * LINE_CYCLES) == 0
    assert vs_cycles >= 2 * V_SYNC * LINE_CYCLES


@cocotb.test()
async def base_switch_is_frame_atomic(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    dut.rst_n.value = 0
    dut.i_enable.value = 0
    dut.i_fb_base.value = FB_BASE
    dut.i_fb_stride.value = FB_STRIDE
    dut.init_we.value = 0
    dut.init_addr.value = 0
    dut.init_data.value = 0
    dut.obs_addr.value = 0

    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    a_word = 0x112233
    b_word = 0x445566
    a_rgb = rgb_out(a_word)
    b_rgb = rgb_out(b_word)
    b_base = FB_BASE + V_ACTIVE * FB_STRIDE
    await load_solid(dut, FB_BASE, a_word)
    await load_solid(dut, b_base, b_word)

    dut.i_enable.value = 1

    while not int(dut.o_vsync.value):
        await RisingEdge(dut.clk)
    while int(dut.o_vsync.value):
        await RisingEdge(dut.clk)

    hs_count = 0
    prev_hs = int(dut.o_hsync.value)
    while hs_count < 2:
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        hs = int(dut.o_hsync.value)
        if hs and not prev_hs:
            hs_count += 1
        prev_hs = hs

    dut.i_fb_base.value = b_base

    tail = await capture_frame(dut)
    assert len(tail) >= 1, len(tail)
    for row in tail:
        assert row == [a_rgb] * H_ACTIVE, row[:4]

    frame = await capture_frame(dut)
    assert len(frame) == V_ACTIVE, len(frame)
    for row in frame:
        assert row == [b_rgb] * H_ACTIVE, row[:4]

    assert int(dut.o_underrun.value) == 0
