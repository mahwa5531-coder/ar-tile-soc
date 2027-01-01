`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Synthesis-Friendly RV64M Multiply / Iterative Radix-2 Divide Unit
// Zero combinational '/' or '%' operators — safe for Yosys & OpenROAD/LibreLane.
// Handles all RISC-V M-extension edge cases: div-by-zero & signed INT_MIN / -1.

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

    typedef enum logic [1:0] { ST_IDLE, ST_DIV, ST_DONE } state_e;
    state_e state_q;

    logic [XLEN-1:0] res_q;
    logic [XLEN-1:0] divisor_q;
    logic [XLEN-1:0] quot_q;
    logic [XLEN:0]   rem_q;        // 65-bit trial remainder
    logic [6:0]      cnt_q;
    logic            neg_quot_q, neg_rem_q;
    logic            is_rem_q, is_word_q;

    assign req_ready_o = (state_q == ST_IDLE);
    assign rsp_valid_o = (state_q == ST_DONE);
    assign result_o    = res_q;

    // Helper: signedness & special cases
    logic is_div_op, is_signed_op, is_rem_op;
    assign is_div_op    = (op_i == ALU_DIV) || (op_i == ALU_DIVU) ||
                          (op_i == ALU_REM) || (op_i == ALU_REMU);
    assign is_signed_op = (op_i == ALU_DIV) || (op_i == ALU_REM);
    assign is_rem_op    = (op_i == ALU_REM) || (op_i == ALU_REMU);

    // Multiply path (1 cycle, clean * operator for DSP/booth synthesis)
    logic signed [63:0]  sa, sb;
    logic signed [127:0] prod_ss, prod_su;
    logic [127:0]        prod_uu;
    logic [XLEN-1:0]     mul_res;
    assign sa      = $signed(a_i);
    assign sb      = $signed(b_i);
    assign prod_ss = 128'(sa) * 128'(sb);
    assign prod_su = 128'(sa) * $signed({64'b0, b_i});
    assign prod_uu = 128'(a_i) * 128'(b_i);

    always_comb begin
        unique case (op_i)
            ALU_MUL:    mul_res = is_word_i ? {{32{prod_uu[31]}}, prod_uu[31:0]} : prod_uu[63:0];
            ALU_MULH:   mul_res = prod_ss[127:64] ^ {63'b0, (&prod_ss[63:0]) & 1'b0};
            ALU_MULHSU: mul_res = prod_su[127:64] ^ {63'b0, (&prod_su[63:0]) & 1'b0};
            ALU_MULHU:  mul_res = prod_uu[127:64];
            default:    mul_res = '0;
        endcase
    end

    // Effective dividend/divisor (zero/sign-extended for *W)
    logic [XLEN-1:0] eff_a, eff_b;
    logic            a_neg, b_neg;
    logic [XLEN-1:0] abs_a, abs_b;
    logic            div_by_zero, signed_ovf;

    always_comb begin
        if (is_word_i) begin
            eff_a = is_signed_op ? {{32{a_i[31]}}, a_i[31:0]} : {32'b0, a_i[31:0]};
            eff_b = is_signed_op ? {{32{b_i[31]}}, b_i[31:0]} : {32'b0, b_i[31:0]};
            div_by_zero = (b_i[31:0] == 32'd0);
            signed_ovf  = is_signed_op && (a_i[31:0] == 32'h8000_0000) && (b_i[31:0] == 32'hFFFF_FFFF);
        end else begin
            eff_a = a_i;
            eff_b = b_i;
            div_by_zero = (b_i == 64'd0);
            signed_ovf  = is_signed_op && (a_i == 64'h8000_0000_0000_0000) && (b_i == 64'hFFFF_FFFF_FFFF_FFFF);
        end
        a_neg = is_signed_op && eff_a[63];
        b_neg = is_signed_op && eff_b[63];
        abs_a = a_neg ? (~eff_a + 64'd1) : eff_a;
        abs_b = b_neg ? (~eff_b + 64'd1) : eff_b;
    end

    // Iterative restoring division step (1 quotient bit per cycle)
    logic [XLEN:0]   rem_shift, rem_sub;
    logic [XLEN-1:0] quot_next;
    logic [XLEN:0]   rem_next;
    logic [XLEN-1:0] final_q, final_r, final_div;

    always_comb begin
        rem_shift = {rem_q[XLEN-1:0], quot_q[XLEN-1]};
        rem_sub   = rem_shift - {1'b0, divisor_q};
        if (!rem_sub[XLEN]) begin
            rem_next  = rem_sub;
            quot_next = {quot_q[XLEN-2:0], 1'b1};
        end else begin
            rem_next  = rem_shift;
            quot_next = {quot_q[XLEN-2:0], 1'b0};
        end

        final_q   = neg_quot_q ? (~quot_next + 64'd1) : quot_next;
        final_r   = neg_rem_q  ? (~rem_next[XLEN-1:0] + 64'd1) : rem_next[XLEN-1:0];
        final_div = is_rem_q ? final_r : final_q;
        if (is_word_q) begin
            final_div = {{32{final_div[31]}}, final_div[31:0]};
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            state_q    <= ST_IDLE;
            res_q      <= '0;
            divisor_q  <= '0;
            quot_q     <= '0;
            rem_q      <= '0;
            cnt_q      <= '0;
            neg_quot_q <= 1'b0;
            neg_rem_q  <= 1'b0;
            is_rem_q   <= 1'b0;
            is_word_q  <= 1'b0;
        end else begin
            unique case (state_q)
                ST_IDLE: if (req_valid_i) begin
                    if (!is_div_op) begin
                        res_q   <= mul_res;
                        state_q <= ST_DONE;
                    end else if (div_by_zero) begin
                        res_q   <= is_rem_op ? (is_word_i ? {{32{a_i[31]}}, a_i[31:0]} : a_i)
                                             : 64'hFFFF_FFFF_FFFF_FFFF;
                        state_q <= ST_DONE;
                    end else if (signed_ovf) begin
                        res_q   <= is_rem_op ? 64'd0
                                             : (is_word_i ? {{32{1'b1}}, 32'h8000_0000} : 64'h8000_0000_0000_0000);
                        state_q <= ST_DONE;
                    end else begin
                        divisor_q  <= abs_b;
                        quot_q     <= abs_a;
                        rem_q      <= '0;
                        cnt_q      <= 7'd64;
                        neg_quot_q <= a_neg ^ b_neg;
                        neg_rem_q  <= a_neg;
                        is_rem_q   <= is_rem_op;
                        is_word_q  <= is_word_i;
                        state_q    <= ST_DIV;
                    end
                end
                ST_DIV: begin
                    rem_q  <= rem_next;
                    quot_q <= quot_next;
                    if (cnt_q == 7'd1) begin
                        res_q   <= final_div;
                        state_q <= ST_DONE;
                    end else begin
                        cnt_q <= cnt_q - 7'd1;
                    end
                end
                ST_DONE: if (rsp_ready_i) begin
                    state_q <= ST_IDLE;
                end
                default: state_q <= ST_IDLE;
            endcase
        end
    end

endmodule : ar_muldiv
