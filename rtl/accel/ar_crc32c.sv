// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Streaming Castagnoli CRC32C Accelerator (1 byte/cycle)
// Reflected polynomial 0x82F63B78. Standard init=0xFFFFFFFF, final XOR=0xFFFFFFFF.
// Zero pipeline stalls; beats scalar software CRC32C cleanly.

`timescale 1ns/1ps
module ar_crc32c (
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        init_i,      // Load seed_i (use 32'hFFFF_FFFF for standard CRC32C)
    input  logic [31:0] seed_i,
    input  logic        valid_i,
    input  logic [7:0]  data_i,
    output logic        ready_o,
    output logic [31:0] crc_raw_o,   // Internal state
    output logic [31:0] crc_final_o  // Bitwise inverted standard digest
);

    localparam logic [31:0] POLY = 32'h82F6_3B78;

    logic [31:0] crc_q, crc_next;

    assign ready_o     = 1'b1;
    assign crc_raw_o   = crc_q;
    assign crc_final_o = ~crc_q;

    // Unrolled 8-bit reflected CRC step (single cycle, small gate count)
    always_comb begin
        crc_next = crc_q ^ {24'h0, data_i};
        for (int i = 0; i < 8; i++) begin
            if (crc_next[0]) begin
                crc_next = (crc_next >> 1) ^ POLY;
            end else begin
                crc_next = (crc_next >> 1);
            end
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            crc_q <= 32'hFFFF_FFFF;
        end else if (init_i) begin
            crc_q <= seed_i;
        end else if (valid_i) begin
            crc_q <= crc_next;
        end
    end

endmodule : ar_crc32c
