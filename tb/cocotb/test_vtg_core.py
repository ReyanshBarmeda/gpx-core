# Cocotb tests for vtg_core timing and coordinates.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer
from cocotb.utils import get_sim_time

H_ACTIVE = 1280
H_FP = 110
H_SYNC = 40
H_BP = 220
V_ACTIVE = 720
V_FP = 5
V_SYNC = 5
V_BP = 20

H_TOTAL = H_ACTIVE + H_FP + H_SYNC + H_BP
V_TOTAL = V_ACTIVE + V_FP + V_SYNC + V_BP
CLK_NS = 10


async def wait_frame_start(dut):
    while True:
        await RisingEdge(dut.clk)
        t = get_sim_time(unit="ns")
        await Timer(1, unit="ns")
        if int(dut.o_x.value) == 0 and int(dut.o_y.value) == 0:
            return t


@cocotb.test()
async def cea_861_720p60(dut):
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())

    dut.rst_n.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)

    t_frame = await wait_frame_start(dut)

    assert int(dut.o_x.value) == 0
    assert int(dut.o_y.value) == 0
    assert int(dut.o_de.value) == 1
    assert int(dut.o_hsync.value) == 0
    assert int(dut.o_vsync.value) == 0

    await RisingEdge(dut.o_hsync)
    t_hsync = get_sim_time(unit="ns")
    assert t_hsync - t_frame == (H_ACTIVE + H_FP) * CLK_NS

    await FallingEdge(dut.o_hsync)
    t_hsync_fall = get_sim_time(unit="ns")
    assert t_hsync_fall - t_hsync == H_SYNC * CLK_NS

    await RisingEdge(dut.o_hsync)
    t_next = get_sim_time(unit="ns")
    assert t_next - t_hsync == H_TOTAL * CLK_NS

    t_wrap = await wait_frame_start(dut)
    assert t_wrap - t_frame == H_TOTAL * V_TOTAL * CLK_NS
