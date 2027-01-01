`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Formal Proof for ar_pmp Cross-Tenant Isolation (yosys-smtbmc + Z3)
// Proves: locked deny-all NAPOT region blocks M/S/U R/W/X; default deny for S/U.

module ar_pmp_formal
    import ar_tile_pkg::*;
(
    input priv_mode_e       priv_i,
    input logic [39:0]      addr_i,
    input logic             is_read_i,
    input logic             is_write_i,
    input logic             is_exec_i
);

    // Region 0: Locked 64-byte NAPOT at 0x8000_0000 with NO R/W/X permissions
    // All other regions OFF (0x00)
    logic [15:0][7:0]  pmpcfg;
    logic [15:0][37:0] pmpaddr;
    logic              allow_o;

    always_comb begin
        pmpcfg     = '0;
        pmpaddr    = '0;
        pmpcfg[0]  = 8'h98;                      // L=1, A=11 (NAPOT), X=0, W=0, R=0
        pmpaddr[0] = (38'h2000_0000) | 38'h7;    // 0x8000_0000..0x8000_003F (64 bytes)
    end

    ar_pmp #(.N_REGIONS(16)) dut (
        .priv_i       (priv_i),
        .addr_i       (addr_i),
        .size_bytes_i (4'd8),
        .is_read_i    (is_read_i),
        .is_write_i   (is_write_i),
        .is_exec_i    (is_exec_i),
        .pmpcfg_i     (pmpcfg),
        .pmpaddr_i    (pmpaddr),
        .allow_o      (allow_o)
    );

    always_comb begin
        // Only valid RISC-V privilege modes (U=00, S=01, M=11)
        if (priv_i != 2'b10) begin
            // 1. Inside locked deny-all region: NEVER allowed for any R/W/X in ANY mode (even M!)
            if ((addr_i >= 40'h00_8000_0000 && addr_i < 40'h00_8000_0040) &&
                (is_read_i || is_write_i || is_exec_i)) begin
                assert (!allow_o);
            end
            // 2. Outside all regions: U and S modes MUST always be denied
            if ((addr_i < 40'h00_8000_0000 || addr_i >= 40'h00_8000_0040) &&
                (priv_i == PRIV_U || priv_i == PRIV_S)) begin
                assert (!allow_o);
            end
        end
    end

endmodule : ar_pmp_formal
