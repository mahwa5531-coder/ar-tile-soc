`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Fair Round-Robin Arbiter with Transaction Locking (P0-A fix)
// Holds the winning grant stable across multi-cycle memory stalls until advance_i.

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
    logic [N-1:0] gnt_q;
    logic         locked_q;
    logic [N-1:0] req_masked;
    logic [N-1:0] gnt_masked, gnt_unmasked, gnt_pick;

    // Lowest-set-bit isolation: x & -x
    assign req_masked   = req_i & mask_q;
    assign gnt_masked   = req_masked & (~req_masked + 1'b1);
    assign gnt_unmasked = req_i      & (~req_i      + 1'b1);
    assign gnt_pick     = (|req_masked) ? gnt_masked : gnt_unmasked;

    // Hold latched grant stable while an outstanding transaction awaits advance_i
    assign gnt_o       = locked_q ? gnt_q : gnt_pick;
    assign gnt_valid_o = locked_q ? 1'b1  : (|req_i);

    always_comb begin
        mask_d = mask_q;
        if (gnt_valid_o && advance_i) begin
            mask_d = ~((gnt_o - 1'b1) | gnt_o);
            if (mask_d == '0) begin
                mask_d = '1;
            end
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            mask_q   <= '1;
            gnt_q    <= '0;
            locked_q <= 1'b0;
        end else begin
            mask_q <= mask_d;
            if (locked_q) begin
                if (advance_i) begin
                    locked_q <= 1'b0;
                end
            end else if (|req_i && !advance_i) begin
                gnt_q    <= gnt_pick;
                locked_q <= 1'b1;
            end
        end
    end

endmodule : ar_arb
