`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Hardware Physical Memory Protection (PMP) Checker
// Enforces per-agent memory isolation across M/S/U modes (OFF / TOR / NA4 / NAPOT).
// Lowest-index matching region wins, per RISC-V Privileged Spec.

module ar_pmp
    import ar_tile_pkg::*;
#(
    parameter int unsigned N_REGIONS = PMP_REGIONS
) (
    input  priv_mode_e                      priv_i,
    input  logic [PADDR_W-1:0]              addr_i,
    input  logic                            is_read_i,
    input  logic                            is_write_i,
    input  logic                            is_exec_i,
    input  logic [N_REGIONS-1:0][7:0]       pmpcfg_i,   // {L, 00, A[1:0], X, W, R}
    input  logic [N_REGIONS-1:0][PADDR_W-3:0] pmpaddr_i, // Byte addr >> 2
    output logic                            allow_o
);

    logic [N_REGIONS-1:0] match;
    logic [N_REGIONS-1:0] perm_ok;

    always_comb begin
        for (int unsigned i = 0; i < N_REGIONS; i++) begin
            logic [1:0]         mode;
            logic               cfg_r, cfg_w, cfg_x, cfg_l;
            logic [PADDR_W-1:0] lo, hi;
            logic [PADDR_W-3:0] mask, base;

            cfg_r = pmpcfg_i[i][0];
            cfg_w = pmpcfg_i[i][1];
            cfg_x = pmpcfg_i[i][2];
            mode  = pmpcfg_i[i][4:3];
            cfg_l = pmpcfg_i[i][7];

            match[i] = 1'b0;
            lo       = '0;
            hi       = '0;
            mask     = '0;
            base     = '0;

            unique case (mode)
                2'b00: match[i] = 1'b0; // OFF
                2'b01: begin            // TOR: [prev_pmpaddr << 2, pmpaddr << 2)
                    lo = (i == 0) ? '0 : {pmpaddr_i[i-1], 2'b00};
                    hi = {pmpaddr_i[i], 2'b00};
                    match[i] = (addr_i >= lo) && (addr_i < hi);
                end
                2'b10: begin            // NA4: 4-byte region
                    match[i] = (addr_i[PADDR_W-1:2] == pmpaddr_i[i]);
                end
                2'b11: begin            // NAPOT: trailing ones encode size
                    // mask clears trailing 1s plus one bit above
                    mask     = pmpaddr_i[i] ^ (pmpaddr_i[i] + 1'b1);
                    base     = pmpaddr_i[i] & ~mask;
                    match[i] = ((addr_i[PADDR_W-1:2] & ~mask) == base);
                end
                default: match[i] = 1'b0;
            endcase

            // Locked entries apply even to M-mode; unlocked M-mode always passes.
            if (priv_i == PRIV_M && !cfg_l) begin
                perm_ok[i] = 1'b1;
            end else begin
                perm_ok[i] = (!is_read_i  || cfg_r) &&
                             (!is_write_i || cfg_w) &&
                             (!is_exec_i  || cfg_x);
            end
        end

        // Default when no entry matches: M-mode allowed, S/U denied.
        allow_o = (priv_i == PRIV_M);
        for (int i = int'(N_REGIONS) - 1; i >= 0; i--) begin
            if (match[i]) begin
                allow_o = perm_ok[i];
            end
        end
    end

endmodule : ar_pmp
