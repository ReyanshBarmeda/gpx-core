# Cocotb tests for signed division.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer
import random


def to_signed(v, bits):
    v &= (1 << bits) - 1
    if v >= (1 << (bits - 1)):
        v -= 1 << bits
    return v


@cocotb.test()
async def divides_signed(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.start.value = 0
    dut.num.value = 0
    dut.den.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)

    random.seed(11)
    cases = [(1, 1), (-1, 1), (1, -1), (-1, -1), (7, 2), (-7, 2), (7, -2),
             (-7, -2), (1 << 40, 3), (-(1 << 40), 3), (1, 1 << 30),
             (0, 5), ((1 << 62), 1), (-(1 << 62), 1)]
    for _ in range(150):
        n = random.randint(-(1 << 62), 1 << 62)
        d = random.randint(1, 1 << 61) * random.choice([1, -1])
        cases.append((n, d))

    for n, d in cases:
        dut.num.value = n & ((1 << 64) - 1)
        dut.den.value = d & ((1 << 64) - 1)
        dut.start.value = 1
        await RisingEdge(dut.clk)
        dut.start.value = 0
        for _ in range(200):
            await RisingEdge(dut.clk)
            await Timer(1, unit="ns")
            if int(dut.done.value) == 1:
                break
        else:
            raise AssertionError("divide timed out")
        got = to_signed(int(dut.quot.value), 64)
        if d == 0:
            continue
        want = abs(n) // abs(d)
        if (n < 0) != (d < 0):
            want = -want
        assert got == want, (n, d, got, want)
        for _ in range(2):
            await RisingEdge(dut.clk)
