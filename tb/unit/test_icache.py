# SPDX-License-Identifier: Apache-2.0
# Headless cocotb test for ar_icache: cold miss -> hit -> conflict eviction -> flush.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


@cocotb.test()
async def test_icache_hit_miss_evict_flush(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    dut.rst_ni.value = 0
    dut.flush_i.value = 0
    dut.cpu_req_i.value = 0
    dut.mem_valid_i.value = 0
    dut.mem_rdata_i.value = 0
    dut.cpu_addr_i.value = 0
    await RisingEdge(dut.clk_i)
    dut.rst_ni.value = 1

    # 1. Cold miss at 0x8000_0000
    dut.cpu_req_i.value = 1
    dut.cpu_addr_i.value = 0x80000000
    await Timer(1, unit="ns")
    assert int(dut.mem_req_o.value) == 1
    dut.mem_rdata_i.value = 0xDEADBEEF
    dut.mem_valid_i.value = 1
    await Timer(1, unit="ns")
    assert int(dut.cpu_valid_o.value) == 1 and int(dut.cpu_rdata_o.value) == 0xDEADBEEF
    await RisingEdge(dut.clk_i)

    # 2. Immediate hit on same address (no mem_req_o!)
    dut.mem_valid_i.value = 0
    dut.mem_rdata_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.mem_req_o.value) == 0
    assert int(dut.cpu_valid_o.value) == 1 and int(dut.cpu_rdata_o.value) == 0xDEADBEEF
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.hit_cnt_o.value) == 1 and int(dut.miss_cnt_o.value) == 1

    # 3. Conflict miss (same index, different tag: + 64 * 4 = +0x100)
    dut.cpu_addr_i.value = 0x80000100
    await Timer(1, unit="ns")
    assert int(dut.mem_req_o.value) == 1
    dut.mem_rdata_i.value = 0xCAFEBABE
    dut.mem_valid_i.value = 1
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.miss_cnt_o.value) == 2

    # 4. Flush clears valid bits -> 0x8000_0100 misses again
    dut.mem_valid_i.value = 0
    dut.cpu_req_i.value = 0
    dut.flush_i.value = 1
    await RisingEdge(dut.clk_i)
    dut.flush_i.value = 0
    dut.cpu_req_i.value = 1
    await Timer(1, unit="ns")
    assert int(dut.mem_req_o.value) == 1
