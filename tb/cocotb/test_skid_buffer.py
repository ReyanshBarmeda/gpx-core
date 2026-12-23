# Cocotb tests for skid_buffer.

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


async def reset(dut):
    dut.rst_n.value = 0
    dut.i_valid.value = 0
    dut.i_data.value = 0
    dut.i_ready.value = 0
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


@cocotb.test()
async def no_loss_under_backpressure(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)

    random.seed(7)
    model = []
    pending = False
    data = 0
    counter = 0

    for _ in range(4000):
        if not pending:
            pending = random.random() < 0.75
            if pending:
                data = counter
                counter = (counter + 1) & 0xFF

        dut.i_valid.value = int(pending)
        dut.i_data.value = data
        dut.i_ready.value = int(random.random() < 0.55)

        await Timer(1, unit="ns")

        valid = int(dut.o_valid.value)
        dn_ready = int(dut.i_ready.value)
        up_ready = int(dut.o_ready.value)

        if pending and up_ready:
            model.append(data)
            pending = False

        if valid and dn_ready:
            assert model
            assert int(dut.o_data.value) == model[0]
            model.pop(0)

        await RisingEdge(dut.clk)

    dut.i_valid.value = 0
    for _ in range(8):
        dut.i_ready.value = 1
        await Timer(1, unit="ns")
        if int(dut.o_valid.value):
            assert int(dut.o_data.value) == model[0]
            model.pop(0)
        await RisingEdge(dut.clk)

    assert not model
