# Cocotb tests for CSR reset values, control bits, and events.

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
CSR_ID = 0x0FC

GPU_ID = 0x47505531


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


@cocotb.test()
async def registers_start_pulse_and_irq(dut):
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
    dut.i_dma_busy.value = 0
    dut.i_dma_done.value = 0
    dut.i_disp_underrun.value = 0
    dut.i_cmd_rptr.value = 0
    dut.i_fence_seq.value = 0
    dut.i_eng_busy.value = 0
    dut.i_eng_fault.value = 0
    dut.i_fault_info.value = 0
    dut.i_eng_draws.value = 0
    dut.i_eng_tag.value = 0
    dut.i_clear.value = 0
    dut.i_present.value = 0
    dut.i_present_buf.value = 0

    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    assert await axil_read(dut, CSR_ID) == GPU_ID
    assert await axil_read(dut, CSR_DMA_SRC) == 0

    await axil_write(dut, CSR_DMA_SRC, 0x1000)
    await axil_write(dut, CSR_DMA_DST, 0x2000)
    await axil_write(dut, CSR_DMA_LEN, 0x40)

    assert await axil_read(dut, CSR_DMA_SRC) == 0x1000
    assert await axil_read(dut, CSR_DMA_DST) == 0x2000
    assert await axil_read(dut, CSR_DMA_LEN) == 0x40

    await axil_write(dut, CSR_DMA_SRC, 0x1004)
    assert await axil_read(dut, CSR_DMA_SRC) == 0x1004
    await axil_write(dut, CSR_DMA_SRC, 0x1000)

    await axil_write(dut, CSR_CTRL, 0x1)
    assert int(dut.o_disp_en.value) == 1
    assert await axil_read(dut, CSR_CTRL) == 0x1

    await axil_write(dut, CSR_CTRL, 0x3)
    assert await axil_read(dut, CSR_CTRL) == 0x1

    pulses = 0

    async def monitor():
        nonlocal pulses
        while True:
            await RisingEdge(dut.clk)
            await Timer(1, unit="ns")
            if int(dut.o_dma_start.value):
                pulses += 1

    task = cocotb.start_soon(monitor())

    await axil_write(dut, CSR_DMA_GO, 0x1)
    for _ in range(4):
        await RisingEdge(dut.clk)
    assert pulses == 1

    assert await axil_read(dut, CSR_STATUS) == 0x0

    dut.i_dma_busy.value = 1
    assert await axil_read(dut, CSR_STATUS) == 0x1
    dut.i_dma_busy.value = 0

    dut.i_dma_done.value = 1
    await RisingEdge(dut.clk)
    dut.i_dma_done.value = 0
    await RisingEdge(dut.clk)

    assert await axil_read(dut, CSR_STATUS) == 0x2
    assert await axil_read(dut, CSR_IRQ) == 0x1

    await axil_write(dut, CSR_IRQ, 0x1)
    assert await axil_read(dut, CSR_IRQ) == 0x0
    assert await axil_read(dut, CSR_STATUS) == 0x2

    await axil_write(dut, CSR_FB_BASE, 0x0012_0000)
    await axil_write(dut, CSR_STRIDE, 0x1400)
    assert await axil_read(dut, CSR_FB_BASE) == 0x0012_0000
    assert await axil_read(dut, CSR_STRIDE) == 0x1400

    dut.i_disp_underrun.value = 1
    assert await axil_read(dut, CSR_STATUS) == 0x6
    dut.i_disp_underrun.value = 0
    assert await axil_read(dut, CSR_STATUS) == 0x2

    await axil_write(dut, CSR_CTRL, 0x3)
    assert await axil_read(dut, CSR_STATUS) == 0x0
    assert await axil_read(dut, CSR_IRQ) == 0x0
    assert await axil_read(dut, CSR_FB_BASE) == 0x0012_0000

    task.kill()


@cocotb.test()
async def command_ring_registers(dut):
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
    dut.i_dma_busy.value = 0
    dut.i_dma_done.value = 0
    dut.i_disp_underrun.value = 0
    dut.i_cmd_rptr.value = 0
    dut.i_fence_seq.value = 0
    dut.i_eng_busy.value = 0
    dut.i_eng_fault.value = 0
    dut.i_fault_info.value = 0
    dut.i_eng_draws.value = 0
    dut.i_eng_tag.value = 0
    dut.i_clear.value = 0
    dut.i_present.value = 0
    dut.i_present_buf.value = 0

    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    assert await axil_read(dut, CSR_CMD_BASE) == 0
    assert await axil_read(dut, CSR_CMD_SIZE) == 0
    assert await axil_read(dut, CSR_CMD_WPTR) == 0
    assert await axil_read(dut, CSR_CMD_RPTR) == 0
    assert await axil_read(dut, CSR_FENCE_SEQ) == 0
    assert await axil_read(dut, CSR_ENG_STATUS) == 0
    assert await axil_read(dut, CSR_FAULT_INFO) == 0

    await axil_write(dut, CSR_CMD_BASE, 0x0020_0000)
    await axil_write(dut, CSR_CMD_SIZE, 0x0001_0000)
    await axil_write(dut, CSR_CMD_WPTR, 0x0000_0040)

    assert await axil_read(dut, CSR_CMD_BASE) == 0x0020_0000
    assert await axil_read(dut, CSR_CMD_SIZE) == 0x0001_0000
    assert await axil_read(dut, CSR_CMD_WPTR) == 0x0000_0040
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x0

    await axil_write(dut, CSR_DOORBELL, 0x1)
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x1
    assert await axil_read(dut, CSR_CMD_RPTR) == 0

    dut.i_cmd_rptr.value = 0x40
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x0

    await axil_write(dut, CSR_CMD_WPTR, 0x0000_0080)
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x0

    await axil_write(dut, CSR_DOORBELL, 0x1)
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x1

    dut.i_cmd_rptr.value = 0x80
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x0

    dut.i_fence_seq.value = 0x11
    assert await axil_read(dut, CSR_FENCE_SEQ) == 0x11

    dut.i_eng_busy.value = 1
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x1
    dut.i_eng_fault.value = 1
    dut.i_fault_info.value = 0x0000_0207
    assert await axil_read(dut, CSR_ENG_STATUS) == 0x3
    assert await axil_read(dut, CSR_FAULT_INFO) == 0x0000_0207

    await axil_write(dut, CSR_CTRL, 0x3)
    assert await axil_read(dut, CSR_CMD_BASE) == 0x0020_0000
    assert await axil_read(dut, CSR_CMD_WPTR) == 0x0000_0080
    assert await axil_read(dut, CSR_DOORBELL) == 0


@cocotb.test()
async def engine_telemetry_and_present(dut):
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
    dut.i_dma_busy.value = 0
    dut.i_dma_done.value = 0
    dut.i_disp_underrun.value = 0
    dut.i_cmd_rptr.value = 0
    dut.i_fence_seq.value = 0
    dut.i_eng_busy.value = 0
    dut.i_eng_fault.value = 0
    dut.i_fault_info.value = 0
    dut.i_eng_draws.value = 0
    dut.i_eng_tag.value = 0
    dut.i_clear.value = 0
    dut.i_present.value = 0
    dut.i_present_buf.value = 0

    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    assert await axil_read(dut, CSR_DRAWS) == 0
    assert await axil_read(dut, CSR_LAST_TAG) == 0
    assert await axil_read(dut, CSR_EVENTS) == 0

    dut.i_eng_draws.value = 7
    dut.i_eng_tag.value = 0xDEAD_BEEF
    assert await axil_read(dut, CSR_DRAWS) == 7
    assert await axil_read(dut, CSR_LAST_TAG) == 0xDEAD_BEEF
    assert await axil_read(dut, CSR_SCAN_BASE) == 0

    dut.i_clear.value = 1
    await RisingEdge(dut.clk)
    dut.i_clear.value = 0
    assert await axil_read(dut, CSR_EVENTS) == 0x1

    await axil_write(dut, CSR_FB_BASE, 0x0001_0000)
    dut.i_present_buf.value = 0x0008_0000
    dut.i_present.value = 1
    await RisingEdge(dut.clk)
    dut.i_present.value = 0
    assert await axil_read(dut, CSR_EVENTS) == 0x3
    assert await axil_read(dut, CSR_FB_BASE) == 0x0001_0000
    assert await axil_read(dut, CSR_SCAN_BASE) == 0x0008_0000

    dut.i_present_buf.value = 0
    dut.i_present.value = 1
    await RisingEdge(dut.clk)
    dut.i_present.value = 0
    assert await axil_read(dut, CSR_FB_BASE) == 0x0001_0000
    assert await axil_read(dut, CSR_SCAN_BASE) == 0x0001_0000

    await axil_write(dut, CSR_EVENTS, 0x3)
    assert await axil_read(dut, CSR_EVENTS) == 0
