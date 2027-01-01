`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — CLINT (mtime, mtimecmp, per-hart software interrupts msip)

module ar_clint #(
    parameter int unsigned N_HARTS = 4
) (
    input  logic                 clk_i,
    input  logic                 rst_ni,
    input  logic                 req_i,
    input  logic                 we_i,
    input  logic [15:0]          offset_i,
    input  logic [63:0]          wdata_i,
    output logic [63:0]          rdata_o,
    output logic [N_HARTS-1:0]   mtip_o,
    output logic [N_HARTS-1:0]   msip_o
);

    logic [63:0]        mtime_q;
    logic [63:0]        mtimecmp_q [0:N_HARTS-1];
    logic [N_HARTS-1:0] msip_q;

    localparam int unsigned IDX_W = (N_HARTS > 1) ? $clog2(N_HARTS) : 1;
    logic [IDX_W-1:0] cmp_idx, msip_idx;
    assign cmp_idx  = offset_i[3 + IDX_W - 1 : 3];
    assign msip_idx = offset_i[2 + IDX_W - 1 : 2];

    assign msip_o = msip_q;
    always_comb begin
        for (int unsigned h = 0; h < N_HARTS; h++) begin
            mtip_o[h] = (mtime_q >= mtimecmp_q[h]);
        end
    end

    always_comb begin
        rdata_o = '0;
        if (offset_i == 16'hBFF8) begin
            rdata_o = mtime_q;
        end else if (offset_i >= 16'h4000 && offset_i < (16'h4000 + 16'(N_HARTS * 8))) begin
            rdata_o = mtimecmp_q[cmp_idx];
        end else if (offset_i < 16'(N_HARTS * 4)) begin
            rdata_o = {63'b0, msip_q[msip_idx]};
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            mtime_q <= '0;
            msip_q  <= '0;
            for (int unsigned h = 0; h < N_HARTS; h++) begin
                mtimecmp_q[h] <= 64'hFFFF_FFFF_FFFF_FFFF;
            end
        end else begin
            mtime_q <= mtime_q + 64'd1;
            if (req_i && we_i) begin
                if (offset_i == 16'hBFF8) begin
                    mtime_q <= wdata_i;
                end else if (offset_i >= 16'h4000 && offset_i < (16'h4000 + 16'(N_HARTS * 8))) begin
                    mtimecmp_q[cmp_idx] <= wdata_i;
                end else if (offset_i < 16'(N_HARTS * 4)) begin
                    msip_q[msip_idx] <= wdata_i[0];
                end
            end
        end
    end

endmodule : ar_clint
