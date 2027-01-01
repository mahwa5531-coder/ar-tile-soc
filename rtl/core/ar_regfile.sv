`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — 32 x XLEN Register File (2 async read, 1 sync write)
// x0 is hardwired to 0. Includes internal bypass when enabled externally by hazard unit.

module ar_regfile
    import ar_tile_pkg::*;
(
    input  logic            clk_i,
    input  logic [4:0]      rs1_addr_i,
    input  logic [4:0]      rs2_addr_i,
    output logic [XLEN-1:0] rs1_data_o,
    output logic [XLEN-1:0] rs2_data_o,
    input  logic            we_i,
    input  logic [4:0]      rd_addr_i,
    input  logic [XLEN-1:0] rd_data_i
);

    logic [XLEN-1:0] regs [1:31];

    always_ff @(posedge clk_i) begin
        if (we_i && (rd_addr_i != 5'd0)) begin
            regs[rd_addr_i] <= rd_data_i;
        end
    end

    assign rs1_data_o = (rs1_addr_i == 5'd0) ? '0 : regs[rs1_addr_i];
    assign rs2_data_o = (rs2_addr_i == 5'd0) ? '0 : regs[rs2_addr_i];

endmodule : ar_regfile
