# Cocotb tests for read/write mux arbitration and grant latching.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


WRITE_INPUTS = [
    "w0_awaddr", "w0_awvalid", "w0_awlen", "w0_awsize", "w0_awburst",
    "w0_wdata", "w0_wstrb", "w0_wvalid", "w0_wlast", "w0_bready",
    "w1_awaddr", "w1_awvalid", "w1_awlen", "w1_awsize", "w1_awburst",
    "w1_wdata", "w1_wstrb", "w1_wvalid", "w1_wlast", "w1_bready",
    "ws_awready", "ws_wready", "ws_bvalid",
]

READ_INPUTS = [
    "r0_araddr", "r0_arvalid", "r0_arlen", "r0_arsize", "r0_arburst", "r0_rready",
    "r1_araddr", "r1_arvalid", "r1_arlen", "r1_arsize", "r1_arburst", "r1_rready",
    "rs_arready", "rs_rvalid", "rs_rdata", "rs_rlast",
]


async def settle():
    await Timer(1, unit="ns")


async def edge(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


async def init(dut):
    for name in WRITE_INPUTS + READ_INPUTS:
        getattr(dut, name).value = 0
    dut.rst_n.value = 0
    await edge(dut)
    await edge(dut)
    dut.rst_n.value = 1
    await edge(dut)


def w1_req(dut, addr, data):
    dut.w1_awaddr.value = addr
    dut.w1_awvalid.value = 1
    dut.w1_awlen.value = 0
    dut.w1_awsize.value = 2
    dut.w1_awburst.value = 1
    dut.w1_wdata.value = data
    dut.w1_wstrb.value = 0xFF
    dut.w1_wvalid.value = 1
    dut.w1_wlast.value = 1


def w0_req(dut, addr, data):
    dut.w0_awaddr.value = addr
    dut.w0_awvalid.value = 1
    dut.w0_awlen.value = 0
    dut.w0_awsize.value = 2
    dut.w0_awburst.value = 1
    dut.w0_wdata.value = data
    dut.w0_wstrb.value = 0xFF
    dut.w0_wvalid.value = 1
    dut.w0_wlast.value = 1


def r1_req(dut, addr, length):
    dut.r1_araddr.value = addr
    dut.r1_arvalid.value = 1
    dut.r1_arlen.value = length
    dut.r1_arsize.value = 3
    dut.r1_arburst.value = 1


def r0_req(dut, addr, length):
    dut.r0_araddr.value = addr
    dut.r0_arvalid.value = 1
    dut.r0_arlen.value = length
    dut.r0_arsize.value = 3
    dut.r0_arburst.value = 1


@cocotb.test()
async def write_contention(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await init(dut)

    w1_req(dut, 0x1111_0000, 0xAAAA_AAAA_AAAA_AAAA)
    dut.ws_awready.value = 1
    dut.w1_bready.value = 1
    await settle()
    assert int(dut.ws_awvalid.value) == 1
    assert int(dut.ws_awaddr.value) == 0x1111_0000
    assert int(dut.w1_awready.value) == 1
    assert int(dut.w0_awready.value) == 0
    assert int(dut.ws_wvalid.value) == 1
    await edge(dut)

    dut.w1_awvalid.value = 0
    dut.ws_awready.value = 0
    dut.ws_wready.value = 1
    await settle()
    assert int(dut.ws_wvalid.value) == 1
    assert int(dut.ws_wdata.value) == 0xAAAA_AAAA_AAAA_AAAA
    assert int(dut.w1_wready.value) == 1
    assert int(dut.w1_awready.value) == 0
    await edge(dut)

    dut.w1_wvalid.value = 0
    dut.ws_wready.value = 0
    dut.ws_bvalid.value = 1
    await settle()
    assert int(dut.w1_bvalid.value) == 1
    assert int(dut.w0_bvalid.value) == 0
    assert int(dut.ws_bready.value) == 1
    await edge(dut)

    dut.ws_bvalid.value = 0
    dut.w1_bready.value = 0
    w0_req(dut, 0xAAAA_0000, 0xA0A0_A0A0_A0A0_A0A0)
    w1_req(dut, 0xBBBB_0000, 0xB1B1_B1B1_B1B1_B1B1)
    dut.ws_awready.value = 1
    await settle()
    assert int(dut.ws_awvalid.value) == 1
    assert int(dut.ws_awaddr.value) == 0xAAAA_0000
    assert int(dut.w0_awready.value) == 1
    assert int(dut.w1_awready.value) == 0
    assert int(dut.w0_wready.value) == 0
    assert int(dut.w1_wready.value) == 0
    await edge(dut)

    dut.w0_awvalid.value = 0
    dut.ws_awready.value = 0
    dut.ws_wready.value = 1
    await settle()
    assert int(dut.ws_wvalid.value) == 1
    assert int(dut.ws_wdata.value) == 0xA0A0_A0A0_A0A0_A0A0
    assert int(dut.w0_wready.value) == 1
    assert int(dut.w1_wready.value) == 0
    assert int(dut.w1_awready.value) == 0
    await edge(dut)

    dut.w0_wvalid.value = 0
    dut.ws_wready.value = 0
    dut.ws_bvalid.value = 1
    dut.w0_bready.value = 1
    await settle()
    assert int(dut.w0_bvalid.value) == 1
    assert int(dut.w1_bvalid.value) == 0
    await edge(dut)

    dut.ws_bvalid.value = 0
    dut.w0_bready.value = 0
    dut.ws_awready.value = 1
    await settle()
    assert int(dut.ws_awvalid.value) == 1
    assert int(dut.ws_awaddr.value) == 0xBBBB_0000
    assert int(dut.w1_awready.value) == 1
    assert int(dut.w0_awready.value) == 0
    await edge(dut)

    dut.w1_awvalid.value = 0
    dut.ws_awready.value = 0
    dut.ws_wready.value = 1
    await settle()
    assert int(dut.ws_wvalid.value) == 1
    assert int(dut.w1_wready.value) == 1
    await edge(dut)

    dut.w1_wvalid.value = 0
    dut.ws_wready.value = 0
    dut.ws_bvalid.value = 1
    dut.w1_bready.value = 1
    await settle()
    assert int(dut.w1_bvalid.value) == 1
    await edge(dut)
    dut.ws_bvalid.value = 0
    dut.w1_bready.value = 0

    w0_req(dut, 0x1234_0000, 0x0101_0101_0101_0101)
    w1_req(dut, 0xCCCC_0000, 0xC1C1_C1C1_C1C1_C1C1)
    dut.ws_awready.value = 1
    await settle()
    assert int(dut.w0_awready.value) == 1
    await edge(dut)

    dut.w0_awvalid.value = 0
    dut.ws_awready.value = 1
    dut.ws_wready.value = 0
    await settle()
    assert int(dut.ws_awvalid.value) == 0
    assert int(dut.w1_awready.value) == 0
    assert int(dut.w1_wready.value) == 0
    assert int(dut.w0_wready.value) == 0
    await edge(dut)

    dut.ws_wready.value = 1
    await settle()
    assert int(dut.ws_wvalid.value) == 1
    assert int(dut.ws_wdata.value) == 0x0101_0101_0101_0101
    assert int(dut.w0_wready.value) == 1
    assert int(dut.w1_wready.value) == 0
    await edge(dut)

    dut.w0_wvalid.value = 0
    dut.ws_wready.value = 0
    dut.ws_bvalid.value = 1
    dut.w0_bready.value = 1
    await settle()
    assert int(dut.w1_bvalid.value) == 0
    assert int(dut.w0_bvalid.value) == 1
    await edge(dut)

    dut.ws_bvalid.value = 0
    dut.w0_bready.value = 0
    dut.ws_awready.value = 1
    await settle()
    assert int(dut.ws_awaddr.value) == 0xCCCC_0000
    assert int(dut.w1_awready.value) == 1
    await edge(dut)
    dut.w1_awvalid.value = 0
    dut.ws_awready.value = 0
    dut.ws_wready.value = 1
    await settle()
    await edge(dut)
    dut.w1_wvalid.value = 0
    dut.ws_wready.value = 0
    dut.ws_bvalid.value = 1
    dut.w1_bready.value = 1
    await settle()
    await edge(dut)
    dut.ws_bvalid.value = 0
    dut.w1_bready.value = 0


@cocotb.test()
async def read_contention(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await init(dut)

    r1_req(dut, 0x1000, 0)
    dut.r1_rready.value = 1
    dut.rs_arready.value = 1
    await settle()
    assert int(dut.rs_arvalid.value) == 1
    assert int(dut.rs_araddr.value) == 0x1000
    assert int(dut.r1_arready.value) == 1
    assert int(dut.r0_arready.value) == 0
    await edge(dut)

    dut.r1_arvalid.value = 0
    dut.rs_rvalid.value = 1
    dut.rs_rlast.value = 1
    dut.rs_rdata.value = 0x1111_1111_1111_1111
    await settle()
    assert int(dut.r1_rvalid.value) == 1
    assert int(dut.r0_rvalid.value) == 0
    assert int(dut.rs_rready.value) == 1
    assert int(dut.r1_rdata.value) == 0x1111_1111_1111_1111
    await edge(dut)

    dut.rs_rvalid.value = 0
    dut.rs_rlast.value = 0
    r0_req(dut, 0x2000, 1)
    r1_req(dut, 0x3000, 0)
    dut.r0_rready.value = 1
    dut.r1_rready.value = 1
    await settle()
    assert int(dut.rs_arvalid.value) == 1
    assert int(dut.rs_araddr.value) == 0x2000
    assert int(dut.rs_arlen.value) == 1
    assert int(dut.r0_arready.value) == 1
    assert int(dut.r1_arready.value) == 0
    await edge(dut)

    dut.r0_arvalid.value = 0
    dut.rs_arready.value = 0
    dut.rs_rvalid.value = 1
    dut.rs_rlast.value = 0
    dut.rs_rdata.value = 0x2222_2222_2222_2222
    await settle()
    assert int(dut.rs_arvalid.value) == 0
    assert int(dut.r1_arready.value) == 0
    assert int(dut.r0_rvalid.value) == 1
    assert int(dut.r1_rvalid.value) == 0
    assert int(dut.rs_rready.value) == 1
    assert int(dut.r0_rdata.value) == 0x2222_2222_2222_2222
    await edge(dut)

    dut.rs_rlast.value = 1
    dut.rs_rdata.value = 0x3333_3333_3333_3333
    await settle()
    assert int(dut.rs_arvalid.value) == 0
    assert int(dut.r0_rvalid.value) == 1
    assert int(dut.r1_rvalid.value) == 0
    assert int(dut.r0_rdata.value) == 0x3333_3333_3333_3333
    await edge(dut)

    dut.rs_rvalid.value = 0
    dut.rs_rlast.value = 0
    dut.rs_arready.value = 1
    await settle()
    assert int(dut.rs_arvalid.value) == 1
    assert int(dut.rs_araddr.value) == 0x3000
    assert int(dut.r1_arready.value) == 1
    assert int(dut.r0_arready.value) == 0
    await edge(dut)

    dut.r1_arvalid.value = 0
    dut.rs_arready.value = 0
    dut.rs_rvalid.value = 1
    dut.rs_rlast.value = 1
    await settle()
    assert int(dut.r1_rvalid.value) == 1
    assert int(dut.r0_rvalid.value) == 0
    await edge(dut)

    dut.rs_rvalid.value = 0
    dut.rs_rlast.value = 1
    await settle()
    assert int(dut.r0_rvalid.value) == 0
    assert int(dut.r1_rvalid.value) == 0
    assert int(dut.rs_rready.value) == 0
