// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Fair Round-Robin Arbiter
// One-hot grant, starvation-free across N requestors, formal-ready.

`timescale 1ns/1ps
module ar_arb #(
    parameter int unsigned N = 4
) (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic [N-1:0] req_i,
    input  logic         advance_i,   // Assert when winning transaction completes
    output logic [N-1:0] gnt_o,
    output logic         gnt_valid_o
);

    logic [N-1:0] mask_q, mask_d;
    logic [N-1:0] req_masked;
    logic [N-1:0] gnt_masked, gnt_unmasked;

    // Lowest-set-bit isolation: x & -x
    assign req_masked   = req_i & mask_q;
    assign gnt_masked   = req_masked & (~req_masked + 1'b1);
    assign gnt_unmasked = req_i      & (~req_i      + 1'b1);

    assign gnt_o       = (|req_masked) ? gnt_masked : gnt_unmasked;
    assign gnt_valid_o = |req_i;

    always_comb begin
        mask_d = mask_q;
        if (gnt_valid_o && advance_i) begin
            // Mask out winning bit and all lower bits for next round
            mask_d = ~((gnt_o - 1'b1) | gnt_o);
            if (mask_d == '0) begin
                mask_d = '1;
            end
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            mask_q <= '1;
        end else begin
            mask_q <= mask_d;
        end
    end

endmodule : ar_arb
