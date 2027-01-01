// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Headless Verilator C++ SoC Simulator

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <vector>

#include "Vsoc_top.h"
#include "verilated.h"

static constexpr uint64_t RAM_BASE = 0x80000000ULL;
static constexpr size_t   RAM_SIZE = 1024 * 1024; // 1 MB simulated DRAM

int main(int argc, char **argv) {
    if (argc < 2) {
        std::fprintf(stderr, "Usage: %s <firmware.bin>\n", argv[0]);
        return 1;
    }

    Verilated::commandArgs(argc, argv);
    std::vector<uint8_t> ram(RAM_SIZE, 0);

    std::ifstream bin(argv[1], std::ios::binary);
    if (!bin) {
        std::fprintf(stderr, "Error: cannot open %s\n", argv[1]);
        return 1;
    }
    bin.read(reinterpret_cast<char *>(ram.data()), static_cast<std::streamsize>(ram.size()));
    const size_t loaded = static_cast<size_t>(bin.gcount());
    std::printf("[SIM] Loaded %zu bytes at 0x%08llx\n", loaded, static_cast<unsigned long long>(RAM_BASE));

    Vsoc_top top;
    top.clk_i = 0;
    top.rst_ni = 0;
    top.if_valid_i = 0;
    top.if_rdata_i = 0;
    top.dram_valid_i = 0;
    top.dram_rdata_i = 0;

    auto tick = [&]() {
        // Drive combinational fetch & DRAM responses
        top.if_valid_i = 0;
        if (top.if_req_o) {
            uint64_t addr = top.if_addr_o;
            if (addr >= RAM_BASE && (addr - RAM_BASE + 4) <= RAM_SIZE) {
                uint32_t insn = 0;
                std::memcpy(&insn, &ram[addr - RAM_BASE], 4);
                top.if_rdata_i = insn;
                top.if_valid_i = 1;
            }
        }

        top.dram_valid_i = 0;
        if (top.dram_req_o) {
            uint64_t addr = top.dram_addr_o;
            if (addr >= RAM_BASE && (addr - RAM_BASE + 8) <= RAM_SIZE) {
                size_t off = addr - RAM_BASE;
                uint64_t rdata = 0;
                std::memcpy(&rdata, &ram[off], 8);
                top.dram_rdata_i = rdata;
                top.dram_valid_i = 1;
            }
        }

        // Sample DRAM write intent BEFORE rising edge transitions core state
        bool     do_wr  = top.dram_req_o && top.dram_we_o;
        uint64_t wr_adr = top.dram_addr_o;
        uint64_t wr_dat = top.dram_wdata_o;
        uint8_t  wr_str = top.dram_wstrb_o;

        // Rising edge
        top.clk_i = 1;
        top.eval();

        // Commit DRAM writes sampled on the rising edge
        if (do_wr) {
            if (wr_adr >= RAM_BASE && (wr_adr - RAM_BASE + 8) <= RAM_SIZE) {
                size_t off = wr_adr - RAM_BASE;
                for (int b = 0; b < 8; b++) {
                    if (wr_str & (1u << b)) {
                        ram[off + b] = static_cast<uint8_t>((wr_dat >> (b * 8)) & 0xFF);
                    }
                }
            }
        }

        // Live UART output capture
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

    uint64_t cycles = 0;
    const uint64_t max_cycles = 500000;
    while (!top.halted_o && cycles < max_cycles) {
        tick();
        cycles++;
    }

    std::printf("[SIM] Stopped after %llu cycles | halted=%d | pc=0x%016llx\n",
                static_cast<unsigned long long>(cycles),
                static_cast<int>(top.halted_o),
                static_cast<unsigned long long>(top.pc_o));
    return top.halted_o ? 0 : 2;
}
