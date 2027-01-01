`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Lightweight RISC-V PLIC (Platform-Level Interrupt Controller)
// Supports N_SRCS external IRQ sources and N_HARTS targets with priority/enable/claim/complete.

module ar_plic #(
    parameter int unsigned N_SRCS  = 8,
    parameter int unsigned N_HARTS = 4
) (
    input  logic                 clk_i,
    input  logic                 rst_ni,
    input  logic [N_SRCS-1:0]    irq_src_i,
    input  logic                 req_i,
    input  logic                 we_i,
    input  logic [23:0]          offset_i,
    input  logic [31:0]          wdata_i,
    output logic [31:0]          rdata_o,
    output logic [N_HARTS-1:0]   meip_o
);

    localparam int unsigned H_IDX_W = (N_HARTS > 1) ? $clog2(N_HARTS) : 1;
    localparam int unsigned S_IDX_W = (N_SRCS  > 1) ? $clog2(N_SRCS)  : 1;

    logic [H_IDX_W-1:0] en_hart_idx, ctx_hart_idx;
    logic [S_IDX_W:0]   src_idx, w_src_idx;
    assign en_hart_idx  = offset_i[7 + H_IDX_W - 1 : 7];
    assign ctx_hart_idx = offset_i[12 + H_IDX_W - 1 : 12];
    assign src_idx      = offset_i[2 + S_IDX_W : 2];
    assign w_src_idx    = wdata_i[S_IDX_W:0];

    logic [2:0]        prio_q   [1:N_SRCS];
    logic [N_SRCS:1]   pending_q;
    logic [N_SRCS:1]   enable_q [0:N_HARTS-1];
    logic [2:0]        thresh_q [0:N_HARTS-1];

    logic [S_IDX_W:0] best_id [0:N_HARTS-1];
    always_comb begin
        for (int unsigned h = 0; h < N_HARTS; h++) begin
            logic [2:0] bp;
            best_id[h] = '0;
            bp         = 3'd0;
            for (int unsigned s = 1; s <= N_SRCS; s++) begin
                if (pending_q[s] && enable_q[h][s] && (prio_q[s] > thresh_q[h]) && (prio_q[s] > bp)) begin
                    best_id[h] = (S_IDX_W+1)'(s);
                    bp         = prio_q[s];
                end
            end
            meip_o[h] = (best_id[h] != '0);
        end
    end

    always_comb begin
        rdata_o = 32'd0;
        if (offset_i >= 24'h000004 && offset_i <= 24'(N_SRCS * 4)) begin
            rdata_o = {29'd0, prio_q[src_idx]};
        end else if (offset_i == 24'h001000) begin
            rdata_o = {{(32-N_SRCS-1){1'b0}}, pending_q, 1'b0};
        end else if (offset_i >= 24'h002000 && offset_i < 24'h002000 + 24'(N_HARTS * 16'h80)) begin
            rdata_o = {{(32-N_SRCS-1){1'b0}}, enable_q[en_hart_idx], 1'b0};
        end else if (offset_i >= 24'h200000 && offset_i < 24'h200000 + 24'(N_HARTS * 16'h1000)) begin
            if (offset_i[11:0] == 12'h000)
                rdata_o = {29'd0, thresh_q[ctx_hart_idx]};
            else if (offset_i[11:0] == 12'h004)
                rdata_o = {{(31-S_IDX_W){1'b0}}, best_id[ctx_hart_idx]};
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            pending_q <= '0;
            for (int unsigned s = 1; s <= N_SRCS; s++) prio_q[s] <= 3'd1;
            for (int unsigned h = 0; h < N_HARTS; h++) begin
                enable_q[h] <= '0;
                thresh_q[h] <= 3'd0;
            end
        end else begin
            pending_q <= pending_q | irq_src_i;
            if (req_i && we_i) begin
                if (offset_i >= 24'h000004 && offset_i <= 24'(N_SRCS * 4)) begin
                    prio_q[src_idx] <= wdata_i[2:0];
                end else if (offset_i >= 24'h002000 && offset_i < 24'h002000 + 24'(N_HARTS * 16'h80)) begin
                    enable_q[en_hart_idx] <= wdata_i[N_SRCS:1];
                end else if (offset_i >= 24'h200000 && offset_i < 24'h200000 + 24'(N_HARTS * 16'h1000)) begin
                    if (offset_i[11:0] == 12'h000)
                        thresh_q[ctx_hart_idx] <= wdata_i[2:0];
                    else if (offset_i[11:0] == 12'h004 && w_src_idx >= 1 && w_src_idx <= (S_IDX_W+1)'(N_SRCS))
                        pending_q[w_src_idx] <= 1'b0;
                end
            end else if (req_i && !we_i &&
                         offset_i >= 24'h200000 && offset_i < 24'h200000 + 24'(N_HARTS * 16'h1000) &&
                         offset_i[11:0] == 12'h004) begin
                if (best_id[ctx_hart_idx] != '0)
                    pending_q[best_id[ctx_hart_idx]] <= 1'b0;
            end
        end
    end

endmodule : ar_plic
