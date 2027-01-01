# SPDX-License-Identifier: Apache-2.0
# Headless cocotb test for ar_sha256 against Python hashlib.sha256 (FIPS 180-4).

import hashlib
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge


def pad_sha256(msg: bytes) -> list[int]:
    bit_len = len(msg) * 8
    padded = bytearray(msg)
    padded.append(0x80)
    while (len(padded) % 64) != 56:
        padded.append(0x00)
    padded += bit_len.to_bytes(8, "big")
    return [int.from_bytes(padded[i : i + 64], "big") for i in range(0, len(padded), 64)]


async def hw_sha256(dut, msg: bytes) -> str:
    dut.init_i.value = 1
    dut.start_i.value = 0
    await RisingEdge(dut.clk_i)
    dut.init_i.value = 0

    for blk in pad_sha256(msg):
        dut.block_i.value = blk
        dut.start_i.value = 1
        await RisingEdge(dut.clk_i)
        dut.start_i.value = 0
        for _ in range(70):
            await RisingEdge(dut.clk_i)
            if int(dut.done_o.value) == 1:
                break
        else:
            raise AssertionError("SHA-256 timeout waiting for done_o")

    return f"{int(dut.digest_o.value):064x}"


@cocotb.test()
async def test_sha256_fips_vectors(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    dut.rst_ni.value = 0
    dut.init_i.value = 0
    dut.start_i.value = 0
    dut.block_i.value = 0
    await RisingEdge(dut.clk_i)
    dut.rst_ni.value = 1
    await RisingEdge(dut.clk_i)

    vectors = [
        b"",
        b"abc",
        b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
        b"AR-Tile cloud agent runtime hardware SHA-256 test payload!" * 2,
    ]
    for msg in vectors:
        exp = hashlib.sha256(msg).hexdigest()
        got = await hw_sha256(dut, msg)
        assert got == exp, f"msg={msg!r}: expected {exp}, got {got}"
