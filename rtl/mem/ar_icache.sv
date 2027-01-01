`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Parameterized Direct-Mapped L1 Instruction Cache (ar_icache)
// Default: 64 lines x 4B word = 256B fast-sim (parameterizable via N_LINES).
// Exposes real hit/miss counters for PPA benchmarking.

module ar_icache #(
    parameter int unsigned ADDR_W  = 40,
    parameter int unsigned DATA_W  = 32,
    parameter int unsigned N_LINES = 64,
    localparam int unsigned IDX_W  = $clog2(N_LINES),
    localparam int unsigned TAG_W  = ADDR_W - IDX_W - 2
) (
    input  logic              clk_i,
    input  logic              rst_ni,
    input  logic              flush_i,
    // CPU fetch side
    input  logic              cpu_req_i,
    input  logic [ADDR_W-1:0] cpu_addr_i,
    output logic [DATA_W-1:0] cpu_rdata_o,
    output logic              cpu_valid_o,
    // Backing memory side (on miss)
    output logic              mem_req_o,
    output logic [ADDR_W-1:0] mem_addr_o,
    input  logic [DATA_W-1:0] mem_rdata_i,
    input  logic              mem_valid_i,
    // Hardware perf counters
    output logic [31:0]       hit_cnt_o,
    output logic [31:0]       miss_cnt_o
);

    logic [N_LINES-1:0] valid_q;
    logic [TAG_W-1:0]   tag_q  [0:N_LINES-1];
    logic [DATA_W-1:0]  data_q [0:N_LINES-1];

    logic [IDX_W-1:0]   idx;
    logic [TAG_W-1:0]   tag;
    logic               hit;

    assign idx = cpu_addr_i[2 + IDX_W - 1 : 2];
    assign tag = cpu_addr_i[ADDR_W-1 : 2 + IDX_W];
    assign hit = valid_q[idx] && (tag_q[idx] == tag);

    // Hit returns immediately; miss forwards to backing memory and refills on mem_valid_i
    assign cpu_valid_o = cpu_req_i && (hit || mem_valid_i);
    assign cpu_rdata_o = hit ? data_q[idx] : mem_rdata_i;
    assign mem_req_o   = cpu_req_i && !hit;
    assign mem_addr_o  = cpu_addr_i;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            valid_q    <= '0;
            hit_cnt_o  <= '0;
            miss_cnt_o <= '0;
        end else if (flush_i) begin
            valid_q <= '0;
        end else if (cpu_req_i) begin
            if (hit) begin
                hit_cnt_o <= hit_cnt_o + 32'd1;
            end else if (mem_valid_i) begin
                valid_q[idx] <= 1'b1;
                tag_q[idx]   <= tag;
                data_q[idx]  <= mem_rdata_i;
                miss_cnt_o   <= miss_cnt_o + 32'd1;
            end
        end
    end

endmodule : ar_icache
