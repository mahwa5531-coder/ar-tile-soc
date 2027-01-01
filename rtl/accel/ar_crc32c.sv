`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Castagnoli CRC32C Accelerator (1 byte/cycle or 8 bytes/cycle)
// Reflected polynomial 0x82F63B78. Standard init=0xFFFFFFFF, final XOR=0xFFFFFFFF.
// Both paths reuse the single crc_step_byte() function (zero duplicated math).

module ar_crc32c (
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        init_i,      // Load seed_i (use 32'hFFFF_FFFF for standard CRC32C)
    input  logic [31:0] seed_i,
    input  logic        valid_i,     // Push 1 byte (data_i)
    input  logic [7:0]  data_i,
    input  logic        valid8_i,    // Push 8 little-endian bytes (data64_i)
    input  logic [63:0] data64_i,
    output logic        ready_o,
    output logic [31:0] crc_raw_o,   // Internal state
    output logic [31:0] crc_final_o  // Bitwise inverted standard digest
);

    localparam logic [31:0] POLY = 32'h82F6_3B78;

    function automatic logic [31:0] crc_step_byte(
        input logic [31:0] cur,
        input logic [7:0]  b
    );
        logic [31:0] c;
        c = cur ^ {24'h0, b};
        for (int i = 0; i < 8; i++) begin
            c = c[0] ? ((c >> 1) ^ POLY) : (c >> 1);
        end
        crc_step_byte = c;
    endfunction

    logic [31:0] crc_q, crc_next1, crc_next8;

    assign ready_o     = 1'b1;
    assign crc_raw_o   = crc_q;
    assign crc_final_o = ~crc_q;

    always_comb begin
        crc_next1 = crc_step_byte(crc_q, data_i);
        crc_next8 = crc_q;
        for (int k = 0; k < 8; k++) begin
            crc_next8 = crc_step_byte(crc_next8, data64_i[k*8 +: 8]);
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            crc_q <= 32'hFFFF_FFFF;
        end else if (init_i) begin
            crc_q <= seed_i;
        end else if (valid8_i) begin
            crc_q <= crc_next8;
        end else if (valid_i) begin
            crc_q <= crc_next1;
        end
    end

endmodule : ar_crc32c
