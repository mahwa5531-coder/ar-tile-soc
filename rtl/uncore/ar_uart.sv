`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Lightweight Headless UART Console Peripheral
// Memory-mapped TX register at offset 0x00; LSR ready flag at offset 0x05.

module ar_uart (
    input  logic       clk_i,
    input  logic       rst_ni,
    input  logic       req_i,
    input  logic       we_i,
    input  logic [2:0] offset_i,
    input  logic [7:0] wdata_i,
    output logic [7:0] rdata_o,
    output logic       tx_valid_o,
    output logic [7:0] tx_byte_o
);

    always_comb begin
        rdata_o = 8'h00;
        if (offset_i == 3'd5) rdata_o = 8'h60; // THR empty & transmitter empty
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            tx_valid_o <= 1'b0;
            tx_byte_o  <= 8'h00;
        end else begin
            tx_valid_o <= 1'b0;
            if (req_i && we_i && (offset_i == 3'd0)) begin
                tx_valid_o <= 1'b1;
                tx_byte_o  <= wdata_i;
            end
        end
    end

endmodule : ar_uart
