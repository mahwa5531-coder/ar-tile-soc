`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Parameterized 64-bit / 32-bit (*W) Integer ALU
// Single-cycle combinational datapath; MulDiv lives in ar_muldiv.sv.

module ar_alu
    import ar_tile_pkg::*;
(
    input  logic [XLEN-1:0] a_i,
    input  logic [XLEN-1:0] b_i,
    input  alu_op_e         op_i,
    input  logic            is_word_i,  // RV64 *W 32-bit op (sign-extended result)
    output logic [XLEN-1:0] result_o
);

    logic [XLEN-1:0] res_raw;
    logic [5:0]      shamt64;
    logic [4:0]      shamt32;
    logic [31:0]     a32;

    assign shamt64 = b_i[5:0];
    assign shamt32 = b_i[4:0];
    assign a32     = a_i[31:0];

    always_comb begin
        res_raw = '0;
        unique case (op_i)
            ALU_ADD:    res_raw = a_i + b_i;
            ALU_SUB:    res_raw = a_i - b_i;
            ALU_SLL:    res_raw = is_word_i ? {{32{1'b0}}, a32 << shamt32} : (a_i << shamt64);
            ALU_SRL:    res_raw = is_word_i ? {{32{1'b0}}, a32 >> shamt32} : (a_i >> shamt64);
            ALU_SRA:    res_raw = is_word_i ? {{32{a32[31]}}, $signed(a32) >>> shamt32}
                                            : $unsigned($signed(a_i) >>> shamt64);
            ALU_SLT:    res_raw = {{(XLEN-1){1'b0}}, ($signed(a_i) < $signed(b_i))};
            ALU_SLTU:   res_raw = {{(XLEN-1){1'b0}}, (a_i < b_i)};
            ALU_XOR:    res_raw = a_i ^ b_i;
            ALU_OR:     res_raw = a_i | b_i;
            ALU_AND:    res_raw = a_i & b_i;
            ALU_PASS_B: res_raw = b_i;
            default:    res_raw = '0;
        endcase
    end

    assign result_o = is_word_i ? {{32{res_raw[31]}}, res_raw[31:0]} : res_raw;

endmodule : ar_alu
