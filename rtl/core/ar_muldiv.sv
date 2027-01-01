`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Multi-Cycle RV64M Multiply / Divide Unit
// Clean valid/ready interface; handles RISC-V div-by-zero & signed overflow specs.

module ar_muldiv
    import ar_tile_pkg::*;
(
    input  logic            clk_i,
    input  logic            rst_ni,
    input  logic            req_valid_i,
    output logic            req_ready_o,
    input  alu_op_e         op_i,
    input  logic            is_word_i,
    input  logic [XLEN-1:0] a_i,
    input  logic [XLEN-1:0] b_i,
    output logic            rsp_valid_o,
    input  logic            rsp_ready_i,
    output logic [XLEN-1:0] result_o
);

    typedef enum logic [1:0] { ST_IDLE, ST_DONE } state_e;
    state_e state_q;

    logic [XLEN-1:0] res_q, res_d;

    assign req_ready_o = (state_q == ST_IDLE);
    assign rsp_valid_o = (state_q == ST_DONE);
    assign result_o    = res_q;

    // ponytail: single-cycle behavioral M-ext math for Wave 2 correctness;
    // upgrade to iterative radix-2/4 divider before high-Fmax physical synthesis.
    always_comb begin
        logic signed [63:0]  sa, sb;
        logic signed [127:0] prod_ss;
        logic signed [127:0] prod_su;
        logic [127:0]        prod_uu;
        logic [31:0]         ua32, ub32;
        logic signed [31:0]  sa32, sb32;
        logic [31:0]         raw32;
        logic [63:0]         tmp64;

        sa      = $signed(a_i);
        sb      = $signed(b_i);
        sa32    = $signed(a_i[31:0]);
        sb32    = $signed(b_i[31:0]);
        ua32    = a_i[31:0];
        ub32    = b_i[31:0];
        prod_ss = 128'(sa) * 128'(sb);
        prod_su = 128'(sa) * $signed({64'b0, b_i});
        prod_uu = 128'(a_i) * 128'(b_i);
        raw32   = '0;
        tmp64   = '0;

        if (is_word_i) begin
            unique case (op_i)
                ALU_MUL:  raw32 = ua32 * ub32;
                ALU_DIV:  raw32 = (sb32 == 0) ? 32'hFFFF_FFFF
                                : (sa32 == 32'sh8000_0000 && sb32 == -32'sd1) ? 32'h8000_0000
                                : $unsigned(sa32 / sb32);
                ALU_DIVU: raw32 = (ub32 == 0) ? 32'hFFFF_FFFF : (ua32 / ub32);
                ALU_REM:  raw32 = (sb32 == 0) ? ua32
                                : (sa32 == 32'sh8000_0000 && sb32 == -32'sd1) ? 32'd0
                                : $unsigned(sa32 % sb32);
                ALU_REMU: raw32 = (ub32 == 0) ? ua32 : (ua32 % ub32);
                default:  raw32 = '0;
            endcase
            res_d = {{32{raw32[31]}}, raw32};
        end else begin
            unique case (op_i)
                ALU_MUL:    res_d = prod_uu[63:0];
                ALU_MULH:   res_d = prod_ss[127:64] ^ {63'b0, &prod_ss[63:0] & 1'b0};
                ALU_MULHSU: res_d = prod_su[127:64] ^ {63'b0, &prod_su[63:0] & 1'b0};
                ALU_MULHU:  res_d = prod_uu[127:64];
                ALU_DIV:    begin
                    tmp64 = (sb == 0) ? 64'hFFFF_FFFF_FFFF_FFFF
                          : (sa == 64'sh8000_0000_0000_0000 && sb == -64'sd1) ? 64'h8000_0000_0000_0000
                          : $unsigned(sa / sb);
                    res_d = tmp64;
                end
                ALU_DIVU:   res_d = (b_i == 0) ? 64'hFFFF_FFFF_FFFF_FFFF : (a_i / b_i);
                ALU_REM:    res_d = (sb == 0) ? a_i
                                  : (sa == 64'sh8000_0000_0000_0000 && sb == -64'sd1) ? 64'd0
                                  : $unsigned(sa % sb);
                ALU_REMU:   res_d = (b_i == 0) ? a_i : (a_i % b_i);
                default:    res_d = '0;
            endcase
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            state_q <= ST_IDLE;
            res_q   <= '0;
        end else begin
            unique case (state_q)
                ST_IDLE: if (req_valid_i) begin
                    res_q   <= res_d;
                    state_q <= ST_DONE;
                end
                ST_DONE: if (rsp_ready_i) begin
                    state_q <= ST_IDLE;
                end
                default: state_q <= ST_IDLE;
            endcase
        end
    end

endmodule : ar_muldiv
