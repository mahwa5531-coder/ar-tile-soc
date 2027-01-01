# SPDX-License-Identifier: Apache-2.0
# Headless cocotb test for ar_arb: one-hot grant, fairness, zero starvation.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


@cocotb.test()
async def test_arb_round_robin_fairness(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, units="ns").start())
    dut.rst_ni.value = 0
    dut.req_i.value = 0
    dut.advance_i.value = 1
    await RisingEdge(dut.clk_i)
    dut.rst_ni.value = 1

    # No requests -> no grant
    dut.req_i.value = 0b0000
    await Timer(1, units="ns")
    assert int(dut.gnt_valid_o.value) == 0
    assert int(dut.gnt_o.value) == 0

    # All 4 requestors active -> exact cyclic round-robin 0,1,2,3,0,1,2,3
    dut.req_i.value = 0b1111
    seen = []
    for _ in range(8):
        await Timer(1, units="ns")
        gnt = int(dut.gnt_o.value)
        assert dut.gnt_valid_o.value == 1
        assert gnt != 0 and (gnt & (gnt - 1)) == 0, f"grant not one-hot: {gnt:#b}"
        seen.append(gnt)
        await RisingEdge(dut.clk_i)

    assert seen == [1, 2, 4, 8, 1, 2, 4, 8], f"unfair grant order: {seen}"
