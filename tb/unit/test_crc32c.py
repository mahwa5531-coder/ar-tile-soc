# SPDX-License-Identifier: Apache-2.0
# Headless cocotb test for ar_crc32c against golden software Castagnoli CRC32C.

import random
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge


def sw_crc32c(data: bytes, seed: int = 0xFFFFFFFF) -> int:
    crc = seed
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = ((crc >> 1) ^ 0x82F63B78) if (crc & 1) else (crc >> 1)
    return (~crc) & 0xFFFFFFFF


async def run_crc(dut, payload: bytes) -> int:
    dut.init_i.value = 1
    dut.seed_i.value = 0xFFFFFFFF
    dut.valid_i.value = 0
    dut.valid8_i.value = 0
    dut.data_i.value = 0
    dut.data64_i.value = 0
    await RisingEdge(dut.clk_i)

    dut.init_i.value = 0
    for b in payload:
        dut.valid_i.value = 1
        dut.data_i.value = b
        await RisingEdge(dut.clk_i)

    dut.valid_i.value = 0
    await RisingEdge(dut.clk_i)
    return int(dut.crc_final_o.value)


@cocotb.test()
async def test_crc32c_standard_and_random(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    dut.rst_ni.value = 0
    dut.init_i.value = 0
    dut.valid_i.value = 0
    await RisingEdge(dut.clk_i)
    dut.rst_ni.value = 1
    await RisingEdge(dut.clk_i)

    # Standard Castagnoli check vector: "123456789" -> 0xE3069283
    got = await run_crc(dut, b"123456789")
    assert got == 0xE3069283, f"expected 0xE3069283, got {got:#010x}"

    # 20 random agent-like payloads
    rng = random.Random(42)
    for length in (0, 1, 7, 16, 64, 128, 255):
        payload = bytes(rng.getrandbits(8) for _ in range(length))
        exp = sw_crc32c(payload)
        got = await run_crc(dut, payload)
        assert got == exp, f"len={length}: expected {exp:#010x}, got {got:#010x}"
