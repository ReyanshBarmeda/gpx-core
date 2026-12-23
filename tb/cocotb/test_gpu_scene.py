import hashlib
import struct
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, Timer

from scene_check import check

CSR_FB_BASE = 0x01C
CSR_STRIDE = 0x020
CSR_CMD_BASE = 0x024
CSR_CMD_SIZE = 0x028
CSR_CMD_WPTR = 0x02C
CSR_DOORBELL = 0x034
CSR_FENCE_SEQ = 0x038
CSR_ENG_STATUS = 0x03C
CSR_FAULT_INFO = 0x040
CSR_DRAWS = 0x044
CSR_EVENTS = 0x04C
CSR_SCAN_BASE = 0x050
CSR_CMD_RPTR = 0x030

PKT_STATE = 0x01
PKT_DRAW = 0x07
PKT_FENCE = 0x08

ST_VIEWPORT = 0x10

RING_BASE = 0x0108_0000
RING_SIZE = 0x0004_0000
FB_BASE = 0x010C_0000

ROOT = Path(__file__).resolve().parents[2]
SCENE = ROOT / "host" / "build" / "scene.bin"
SHOT = ROOT / "tb" / "cocotb" / "sim_build" / "scene.ppm"


def walk(words):
    out = []
    i = 0
    while i < len(words):
        header = words[i]
        op = header & 0xFF
        count = (header >> 8) & 0xFF
        assert i + 1 + count <= len(words), (hex(i), hex(header))
        out.append((op, words[i + 1:i + 1 + count]))
        i += 1 + count
    return out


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
    beats = (len(words) + 1) // 2
    for i in range(beats):
        lo = words[2 * i] & 0xFFFFFFFF
        hi = words[2 * i + 1] & 0xFFFFFFFF if 2 * i + 1 < len(words) else 0
        await poke(dut, base + 8 * i, lo | (hi << 32))


async def peek64(dut, addr):
    dut.obs_addr.value = addr & 0xFFFF_FFF8
    await Timer(1, unit="ns")
    return int(dut.obs_data.value)


def viewport(words):
    for op, body in walk(words):
        if op != PKT_STATE:
            continue
        i = 0
        while i + 1 < len(body):
            field = body[i]
            n = body[i + 1]
            vals = body[i + 2:i + 2 + n]
            if field == ST_VIEWPORT and n == 4:
                return (int(vals[2]), int(vals[3]))
            i += 2 + n
    return None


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


@cocotb.test()
async def synth_scene(dut):
    assert SCENE.exists(), f"missing {SCENE}; run make -C host scene"
    raw = SCENE.read_bytes()
    assert len(raw) % 4 == 0
    words = list(struct.unpack(f"<{len(raw) // 4}I", raw))
    assert len(raw) <= RING_SIZE

    size = viewport(words)
    assert size is not None
    scene_w, scene_h = size
    assert 0 < scene_w <= 1024 and 0 < scene_h <= 1024, size
    stride = scene_w * 4
    dut._log.info("scene %dx%d", scene_w, scene_h)

    pkts = walk(words)
    fence_seq = None
    draws = 0
    for op, body in pkts:
        if op == PKT_DRAW:
            draws += 1
        elif op == PKT_FENCE:
            fence_seq = body[0]
    assert fence_seq is not None
    assert draws > 0

    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)

    await load_words(dut, RING_BASE, words)

    await axil_write(dut, CSR_FB_BASE, FB_BASE)
    await axil_write(dut, CSR_STRIDE, stride)
    await axil_write(dut, CSR_CMD_BASE, RING_BASE)
    await axil_write(dut, CSR_CMD_SIZE, RING_SIZE)
    await axil_write(dut, CSR_CMD_WPTR, len(words) * 4)
    await axil_write(dut, CSR_DOORBELL, 1)

    got = 0
    for poll in range(60000):
        await ClockCycles(dut.clk, 250)
        got = await axil_read(dut, CSR_FENCE_SEQ)
        if got == fence_seq:
            break
        status = await axil_read(dut, CSR_ENG_STATUS)
        if status & 2:
            info = await axil_read(dut, CSR_FAULT_INFO)
            assert False, f"engine fault {info:#x} at rptr {await axil_read(dut, CSR_CMD_RPTR):#x}"
        if poll % 400 == 399:
            rptr = await axil_read(dut, CSR_CMD_RPTR)
            made = await axil_read(dut, CSR_DRAWS)
            dut._log.info("poll %d rptr %#x draws %d busy %d", poll, rptr, made, status & 1)
    assert got == fence_seq, hex(got)
    assert await axil_read(dut, CSR_FAULT_INFO) == 0
    assert await axil_read(dut, CSR_DRAWS) == draws
    assert await axil_read(dut, CSR_EVENTS) == 0x3
    assert await axil_read(dut, CSR_SCAN_BASE) == FB_BASE

    rows = []
    for y in range(scene_h):
        line = bytearray()
        for x in range(0, scene_w, 2):
            beat = await peek64(dut, FB_BASE + y * stride + x * 4)
            for word in (beat & 0xFFFFFFFF, beat >> 32):
                line += bytes((word & 0xFF, (word >> 8) & 0xFF, (word >> 16) & 0xFF))
        rows.append(bytes(line))

    data = b"".join(rows)
    scale = max(1, 640 // scene_w)
    shot = bytearray()
    for y in rows:
        line = bytearray()
        for x in range(scene_w):
            line += y[x * 3:x * 3 + 3] * scale
        for _ in range(scale):
            shot += line
    SHOT.parent.mkdir(parents=True, exist_ok=True)
    SHOT.write_bytes(b"P6\n%d %d\n255\n" % (scene_w * scale, scene_h * scale) + shot)
    dut._log.info("scene %s sha256 %s", SHOT, hashlib.sha256(data).hexdigest())

    check(rows, scene_w, scene_h)
