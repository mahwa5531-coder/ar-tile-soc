`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Parameterized Synchronous SRAM Macro Wrapper
// Byte-enable writes, 1-cycle registered read output (synthesis-clean).

module ar_sram #(
    parameter int unsigned DATA_W = 64,
    parameter int unsigned DEPTH  = 1024,
    localparam int unsigned ADDR_W = $clog2(DEPTH),
    localparam int unsigned STRB_W = DATA_W / 8
) (
    input  logic              clk_i,
    input  logic              en_i,
    input  logic              we_i,
    input  logic [STRB_W-1:0] wstrb_i,
    input  logic [ADDR_W-1:0] addr_i,
    input  logic [DATA_W-1:0] wdata_i,
    output logic [DATA_W-1:0] rdata_o
);

    logic [DATA_W-1:0] mem [0:DEPTH-1];

    always_ff @(posedge clk_i) begin
        if (en_i) begin
            if (we_i) begin
                for (int unsigned b = 0; b < STRB_W; b++) begin
                    if (wstrb_i[b]) begin
                        mem[addr_i][b*8 +: 8] <= wdata_i[b*8 +: 8];
                    end
                end
            end
            rdata_o <= mem[addr_i];
        end
    end

endmodule : ar_sram
