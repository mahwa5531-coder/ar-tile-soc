`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Formal Verification Harness for ar_arb (yosys-smtbmc + Z3)
// Proves one-hot grant, work-conservation, grant-implies-req, and non-zero mask.

module ar_arb_formal #(
    parameter int unsigned N = 4
) (
    input logic         clk_i,
    input logic [N-1:0] req_i,
    input logic         advance_i
);

    logic         rst_ni;
    logic [N-1:0] gnt_o;
    logic         gnt_valid_o;
    logic         past_valid = 1'b0;

    // Force clean reset on cycle 0, then deassert forever
    assign rst_ni = past_valid;

    ar_arb #(.N(N)) dut (
        .clk_i       (clk_i),
        .rst_ni      (rst_ni),
        .req_i       (req_i),
        .advance_i   (advance_i),
        .gnt_o       (gnt_o),
        .gnt_valid_o (gnt_valid_o)
    );

    logic [N-1:0] seen_q = '0;
    logic [2:0]   full_cnt_q = '0;
    logic         hold_q = 1'b0;
    logic [N-1:0] hold_gnt_q = '0;

    always_ff @(posedge clk_i) begin
        past_valid <= 1'b1;
        if (past_valid) begin
            // 0. Grant stability: if previous cycle had a grant and !advance_i, grant MUST not change!
            if (hold_q) begin
                assert (gnt_valid_o && (gnt_o == hold_gnt_q));
            end
            hold_q     <= gnt_valid_o && !advance_i;
            hold_gnt_q <= gnt_o;

            // 1. Grant validity matches presence of any request (work-conserving when unlocked)
            if (!hold_q) assert (gnt_valid_o == (|req_i));
            // 2. No request & unlocked -> zero grant
            if (!gnt_valid_o) assert (gnt_o == '0);
            // 3. Grant is strictly one-hot when valid
            if (gnt_valid_o) assert (gnt_o != '0 && ((gnt_o & (gnt_o - 1'b1)) == '0));
            // 4. Every granted bit was actually requested (when newly picking)
            if (!hold_q) assert ((gnt_o & ~req_i) == '0);

            // 5. Bounded fairness under full contention: all N requestors served within N cycles
            if ((req_i == '1) && advance_i) begin
                seen_q     <= seen_q | gnt_o;
                full_cnt_q <= (full_cnt_q == 3'd4) ? 3'd4 : (full_cnt_q + 3'd1);
                if (full_cnt_q == 3'd4) begin
                    assert (seen_q == '1);
                end
            end else begin
                seen_q     <= '0;
                full_cnt_q <= '0;
            end
        end
    end

endmodule : ar_arb_formal
