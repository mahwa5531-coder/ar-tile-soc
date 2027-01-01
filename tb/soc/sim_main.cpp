// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Headless Verilator C++ Multi-Core SoC Simulator (N_CORES = 4)

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <vector>

#include "Vsoc_top.h"
#include "verilated.h"

static constexpr int      N_CORES  = 4;
static constexpr uint64_t RAM_BASE = 0x80000000ULL;
static constexpr size_t   RAM_SIZE = 1024 * 1024; // 1 MB simulated DRAM

int main(int argc, char **argv) {
    if (argc < 2) {
        std::fprintf(stderr, "Usage: %s <firmware.bin> [dram_latency_cycles]\n", argv[0]);
        return 1;
    }
    const uint64_t dram_latency = (argc >= 3) ? static_cast<uint64_t>(std::strtoull(argv[2], nullptr, 10)) : 0;

    Verilated::commandArgs(argc, argv);
    std::vector<uint8_t> ram(RAM_SIZE, 0);

    std::ifstream bin(argv[1], std::ios::binary);
    if (!bin) {
        std::fprintf(stderr, "Error: cannot open %s\n", argv[1]);
        return 1;
    }
    bin.read(reinterpret_cast<char *>(ram.data()), static_cast<std::streamsize>(ram.size()));
    std::printf("[SIM] Loaded %zu bytes at 0x%08llx (%d cores, dram_latency=%llu)\n",
                static_cast<size_t>(bin.gcount()),
                static_cast<unsigned long long>(RAM_BASE), N_CORES,
                static_cast<unsigned long long>(dram_latency));

    Vsoc_top top;
    top.clk_i = 0;
    top.rst_ni = 0;
    top.if_valid_i = 0;
    top.dram_valid_i = 0;
    top.dram_rdata_i = 0;

    uint64_t dram_wait = 0;
    uint64_t last_dram_addr = ~0ULL;
    bool     dram_inflight = false;

    auto tick = [&]() {
        // Drive all N parallel instruction fetch ports
        uint8_t if_v = 0;
        for (int h = 0; h < N_CORES; h++) {
            top.if_rdata_i[h] = 0;
            if ((top.if_req_o >> h) & 1u) {
                uint64_t addr = top.if_addr_o[h];
                if (addr >= RAM_BASE && (addr - RAM_BASE + 4) <= RAM_SIZE) {
                    uint32_t insn = 0;
                    std::memcpy(&insn, &ram[addr - RAM_BASE], 4);
                    top.if_rdata_i[h] = insn;
                    if_v |= static_cast<uint8_t>(1u << h);
                }
            }
        }
        top.if_valid_i = if_v;

        // Shared arbitrated DRAM response with optional multi-cycle latency (stresses ar_arb lock)
        top.dram_valid_i = 0;
        bool dram_fire = false;
        if (top.dram_req_o) {
            uint64_t addr = top.dram_addr_o;
            if (addr >= RAM_BASE && (addr - RAM_BASE + 8) <= RAM_SIZE) {
                if (!dram_inflight) {
                    dram_inflight  = true;
                    dram_wait      = dram_latency;
                    last_dram_addr = addr;
                } else if (addr != last_dram_addr) {
                    std::fprintf(stderr, "[SIM] FATAL: arbiter changed addr mid-transaction (0x%llx -> 0x%llx)\n",
                                 static_cast<unsigned long long>(last_dram_addr),
                                 static_cast<unsigned long long>(addr));
                    std::exit(3);
                }
                if (dram_wait == 0) {
                    uint64_t rdata = 0;
                    std::memcpy(&rdata, &ram[addr - RAM_BASE], 8);
                    top.dram_rdata_i = rdata;
                    top.dram_valid_i = 1;
                    dram_fire = true;
                } else {
                    dram_wait--;
                }
            }
        } else {
            dram_inflight = false;
        }

        // Sample write intent BEFORE rising edge transitions arbiter/core state
        bool     do_wr  = top.dram_req_o && top.dram_we_o && dram_fire;
        uint64_t wr_adr = top.dram_addr_o;
        uint64_t wr_dat = top.dram_wdata_o;
        uint8_t  wr_str = top.dram_wstrb_o;

        // Rising edge
        top.clk_i = 1;
        top.eval();

        if (dram_fire) dram_inflight = false;

        if (do_wr && wr_adr >= RAM_BASE && (wr_adr - RAM_BASE + 8) <= RAM_SIZE) {
            size_t off = wr_adr - RAM_BASE;
            for (int b = 0; b < 8; b++) {
                if (wr_str & (1u << b)) {
                    ram[off + b] = static_cast<uint8_t>((wr_dat >> (b * 8)) & 0xFF);
                }
            }
        }

        if (top.uart_tx_valid_o) {
            std::putchar(static_cast<char>(top.uart_tx_byte_o));
            std::fflush(stdout);
        }

        // Falling edge
        top.clk_i = 0;
        top.eval();
    };

    for (int i = 0; i < 4; i++) tick();
    top.rst_ni = 1;

    const uint8_t all_halted = static_cast<uint8_t>((1u << N_CORES) - 1u);
    uint64_t cycles = 0;
    const uint64_t max_cycles = 5000000;
    while (top.halted_o != all_halted && cycles < max_cycles) {
        tick();
        cycles++;
    }

    std::printf("[SIM] Stopped after %llu cycles | halted_mask=0x%x\n",
                static_cast<unsigned long long>(cycles),
                static_cast<unsigned>(top.halted_o));
    return (top.halted_o == all_halted) ? 0 : 2;
}
