`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Load/Store Alignment & Byte-Enable Unit

module ar_lsu
    import ar_tile_pkg::*;
(
    input  logic [2:0]      offset_i,
    input  mem_size_e       size_i,
    input  logic            unsigned_i,
    input  logic [XLEN-1:0] store_data_i,
    input  logic [XLEN-1:0] mem_rdata_i,
    output logic [XLEN-1:0] mem_wdata_o,
    output logic [7:0]      mem_wstrb_o,
    output logic [XLEN-1:0] load_data_o
);

    logic [XLEN-1:0] shifted_r;

    assign mem_wdata_o = store_data_i << {offset_i, 3'b000};
    assign shifted_r   = mem_rdata_i  >> {offset_i, 3'b000};

    always_comb begin
        unique case (size_i)
            MEM_BYTE:  mem_wstrb_o = 8'h01 << offset_i;
            MEM_HALF:  mem_wstrb_o = 8'h03 << {offset_i[2:1], 1'b0};
            MEM_WORD:  mem_wstrb_o = 8'h0F << {offset_i[2], 2'b00};
            MEM_DWORD: mem_wstrb_o = 8'hFF;
            default:   mem_wstrb_o = 8'h00;
        endcase

        unique case (size_i)
            MEM_BYTE:  load_data_o = unsigned_i ? {56'b0, shifted_r[7:0]}
                                                : {{56{shifted_r[7]}}, shifted_r[7:0]};
            MEM_HALF:  load_data_o = unsigned_i ? {48'b0, shifted_r[15:0]}
                                                : {{48{shifted_r[15]}}, shifted_r[15:0]};
            MEM_WORD:  load_data_o = unsigned_i ? {32'b0, shifted_r[31:0]}
                                                : {{32{shifted_r[31]}}, shifted_r[31:0]};
            MEM_DWORD: load_data_o = shifted_r;
            default:   load_data_o = '0;
        endcase
    end

endmodule : ar_lsu
