# Cocotb tests for float32 to Q16.16 conversion.

import cocotb
from cocotb.triggers import Timer
import random
import struct


def model(v):
    if v == 0.0:
        return 0
    if abs(v) >= 32768.0:
        return 2147483647 if v > 0 else -2147483647
    q = int(v * 65536.0)
    if v >= 0.0:
        q = int(v * 65536.0 + 0.5)
    else:
        q = -int(-v * 65536.0 + 0.5)
    if q > 2147483647:
        q = 2147483647
    if q < -2147483648:
        q = -2147483648
    return q


@cocotb.test()
async def converts_values(dut):
    cases = [0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 2.5, -2.5, 255.0, 123.456, 1e-6,
             -1e-6, 1e-9, 32767.5, 32768.0, -32768.0, 1e9, -1e9, 1e-20]
    random.seed(7)
    for _ in range(200):
        cases.append(random.uniform(-40000.0, 40000.0))
    for v in cases:
        bits = struct.unpack("<I", struct.pack("<f", v))[0]
        dut.i_f.value = bits
        await Timer(1, unit="ns")
        got = int(dut.o_q.value)
        if got >= 0x80000000:
            got -= 0x100000000
        fv = struct.unpack("<f", struct.pack("<I", bits))[0]
        want = model(fv)
        assert got == want, (v, bits, got, want)
