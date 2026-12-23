# Cocotb tests for full-top CSR, DMA, present, and scanout behavior.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

CSR_CTRL = 0x000
CSR_STATUS = 0x004
CSR_DMA_SRC = 0x008
CSR_DMA_DST = 0x00C
CSR_DMA_LEN = 0x010
CSR_DMA_GO = 0x014
CSR_IRQ = 0x018
CSR_FB_BASE = 0x01C
CSR_STRIDE = 0x020
CSR_ID = 0x0FC

GPU_ID = 0x47505531
STATUS_BUSY = 0x1
STATUS_DONE = 0x2
STATUS_UNDERRUN = 0x4

H_ACTIVE = 64
V_ACTIVE = 8
LINE_CYCLES = 84
FRAME_LINES = 14
FRAME_CYCLES = LINE_CYCLES * FRAME_LINES
STRIDE = 0x100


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


async def peek(dut, addr):
    dut.obs_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.obs_data.value)


def pixel(line, x):
    return ((line & 0xFF) << 16) | ((x & 0xFF) << 8) | 0x5A


def expected_rgb(line, x):
    return (0x5A << 16) | ((x & 0xFF) << 8) | (line & 0xFF)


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


async def wait_done(dut):
    status = 0
    for _ in range(2000):
        status = await axil_read(dut, CSR_STATUS)
        if status & STATUS_DONE:
            return status
    return status


@cocotb.test()
async def dma_fills_framebuffer_and_scanout_plays_it(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)

    for line in range(V_ACTIVE):
        for word in range(H_ACTIVE // 2):
            lo = pixel(line, word * 2)
            hi = pixel(line, word * 2 + 1)
            await poke(dut, line * STRIDE + word * 8, (hi << 32) | lo)

    await axil_write(dut, CSR_DMA_SRC, 0x000)
    await axil_write(dut, CSR_DMA_DST, 0x800)
    await axil_write(dut, CSR_DMA_LEN, V_ACTIVE * STRIDE)
    await axil_write(dut, CSR_DMA_GO, 0x1)

    status = await wait_done(dut)
    assert status == STATUS_DONE, hex(status)

    for line in (0, 3, 7):
        assert await peek(dut, 0x800 + line * STRIDE + 5 * 8) == (
            (pixel(line, 11) << 32) | pixel(line, 10)
        )

    await axil_write(dut, CSR_FB_BASE, 0x800)
    await axil_write(dut, CSR_STRIDE, STRIDE)
    await axil_write(dut, CSR_CTRL, 0x1)
    assert await axil_read(dut, CSR_FB_BASE) == 0x800
    assert await axil_read(dut, CSR_STRIDE) == STRIDE

    rows = []
    row = []
    frame = []
    done = []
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
        if hs and not prev_hs:
            rows.append(row)
            if len(row) == H_ACTIVE and len(frame) < V_ACTIVE:
                frame.append(row)
            row = []
        prev_hs = hs
        prev_vs = vs

    assert len(done) == V_ACTIVE, len(done)
    for line in range(V_ACTIVE):
        want = [expected_rgb(line, x) for x in range(H_ACTIVE)]
        assert done[line] == want, f"line {line} mismatched"

    status = await axil_read(dut, CSR_STATUS)
    assert not status & STATUS_UNDERRUN


@cocotb.test()
async def host_drives_dma_through_registers(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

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

    assert await axil_read(dut, CSR_ID) == GPU_ID
    assert await axil_read(dut, CSR_STATUS) == 0
    assert int(dut.o_irq.value) == 0

    pattern = [0x5A00000000000000 + i for i in range(8)]
    for i, value in enumerate(pattern):
        await poke(dut, i * 8, value)

    await axil_write(dut, CSR_DMA_SRC, 0x000)
    await axil_write(dut, CSR_DMA_DST, 0x200)
    await axil_write(dut, CSR_DMA_LEN, 64)

    assert await axil_read(dut, CSR_DMA_DST) == 0x200
    assert await axil_read(dut, CSR_STATUS) == 0

    await axil_write(dut, CSR_DMA_GO, 0x1)

    status = 0
    for _ in range(400):
        status = await axil_read(dut, CSR_STATUS)
        if status & STATUS_DONE:
            break

    assert status & STATUS_DONE
    assert not status & STATUS_BUSY
    assert await axil_read(dut, CSR_IRQ) == 1
    assert int(dut.o_irq.value) == 1

    for i, value in enumerate(pattern):
        assert await peek(dut, 0x200 + i * 8) == value
    assert await peek(dut, 0x000) == pattern[0]

    await axil_write(dut, CSR_IRQ, 0xFFFF_FFFE)
    assert await axil_read(dut, CSR_IRQ) == 1

    await axil_write(dut, CSR_IRQ, 0x1)
    assert await axil_read(dut, CSR_IRQ) == 0
    assert await axil_read(dut, CSR_STATUS) == STATUS_DONE
    assert int(dut.o_irq.value) == 0

    await axil_write(dut, CSR_DMA_LEN, 0)
    await axil_write(dut, CSR_DMA_GO, 0x1)
    for _ in range(30):
        await RisingEdge(dut.clk)
    assert await axil_read(dut, CSR_STATUS) == 0

    await axil_write(dut, CSR_CTRL, 0x1)
    await axil_write(dut, CSR_DMA_LEN, 64)
    await axil_write(dut, CSR_DMA_SRC, 0x100)
    await axil_write(dut, CSR_DMA_DST, 0x400)
    await axil_write(dut, CSR_DMA_GO, 0x1)

    for _ in range(400):
        status = await axil_read(dut, CSR_STATUS)
        if status & STATUS_DONE:
            break
    assert status & STATUS_DONE
    assert await axil_read(dut, CSR_IRQ) == 1

    await axil_write(dut, CSR_CTRL, 0x3)
    assert await axil_read(dut, CSR_STATUS) == 0
    assert await axil_read(dut, CSR_IRQ) == 0
    assert await axil_read(dut, CSR_CTRL) == 0x1
