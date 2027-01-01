// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Iterative FIPS 180-4 SHA-256 Compression Engine
// Processes one 512-bit message block in 64 cycles (1 round/cycle, compact area).

`timescale 1ns/1ps
module ar_sha256 (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         init_i,      // Load standard IV
    input  logic         start_i,     // Start compressing block_i into current hash
    input  logic [511:0] block_i,     // Big-endian 16 x 32-bit words
    output logic         busy_o,
    output logic         done_o,
    output logic [255:0] digest_o     // Big-endian {h0..h7}
);

    function automatic logic [31:0] rotr(input logic [31:0] x, input int unsigned n);
        return (x >> n) | (x << (32 - n));
    endfunction

    function automatic logic [31:0] k_const(input logic [5:0] idx);
        unique case (idx)
            6'd0:  k_const = 32'h428a2f98; 6'd1:  k_const = 32'h71374491;
            6'd2:  k_const = 32'hb5c0fbcf; 6'd3:  k_const = 32'he9b5dba5;
            6'd4:  k_const = 32'h3956c25b; 6'd5:  k_const = 32'h59f111f1;
            6'd6:  k_const = 32'h923f82a4; 6'd7:  k_const = 32'hab1c5ed5;
            6'd8:  k_const = 32'hd807aa98; 6'd9:  k_const = 32'h12835b01;
            6'd10: k_const = 32'h243185be; 6'd11: k_const = 32'h550c7dc3;
            6'd12: k_const = 32'h72be5d74; 6'd13: k_const = 32'h80deb1fe;
            6'd14: k_const = 32'h9bdc06a7; 6'd15: k_const = 32'hc19bf174;
            6'd16: k_const = 32'he49b69c1; 6'd17: k_const = 32'hefbe4786;
            6'd18: k_const = 32'h0fc19dc6; 6'd19: k_const = 32'h240ca1cc;
            6'd20: k_const = 32'h2de92c6f; 6'd21: k_const = 32'h4a7484aa;
            6'd22: k_const = 32'h5cb0a9dc; 6'd23: k_const = 32'h76f988da;
            6'd24: k_const = 32'h983e5152; 6'd25: k_const = 32'ha831c66d;
            6'd26: k_const = 32'hb00327c8; 6'd27: k_const = 32'hbf597fc7;
            6'd28: k_const = 32'hc6e00bf3; 6'd29: k_const = 32'hd5a79147;
            6'd30: k_const = 32'h06ca6351; 6'd31: k_const = 32'h14292967;
            6'd32: k_const = 32'h27b70a85; 6'd33: k_const = 32'h2e1b2138;
            6'd34: k_const = 32'h4d2c6dfc; 6'd35: k_const = 32'h53380d13;
            6'd36: k_const = 32'h650a7354; 6'd37: k_const = 32'h766a0abb;
            6'd38: k_const = 32'h81c2c92e; 6'd39: k_const = 32'h92722c85;
            6'd40: k_const = 32'ha2bfe8a1; 6'd41: k_const = 32'ha81a664b;
            6'd42: k_const = 32'hc24b8b70; 6'd43: k_const = 32'hc76c51a3;
            6'd44: k_const = 32'hd192e819; 6'd45: k_const = 32'hd6990624;
            6'd46: k_const = 32'hf40e3585; 6'd47: k_const = 32'h106aa070;
            6'd48: k_const = 32'h19a4c116; 6'd49: k_const = 32'h1e376c08;
            6'd50: k_const = 32'h2748774c; 6'd51: k_const = 32'h34b0bcb5;
            6'd52: k_const = 32'h391c0cb3; 6'd53: k_const = 32'h4ed8aa4a;
            6'd54: k_const = 32'h5b9cca4f; 6'd55: k_const = 32'h682e6ff3;
            6'd56: k_const = 32'h748f82ee; 6'd57: k_const = 32'h78a5636f;
            6'd58: k_const = 32'h84c87814; 6'd59: k_const = 32'h8cc70208;
            6'd60: k_const = 32'h90befffa; 6'd61: k_const = 32'ha4506ceb;
            6'd62: k_const = 32'hbef9a3f7; 6'd63: k_const = 32'hc67178f2;
            default: k_const = 32'h0;
        endcase
    endfunction

    logic [31:0] h0_q, h1_q, h2_q, h3_q, h4_q, h5_q, h6_q, h7_q;
    logic [31:0] a_q, b_q, c_q, d_q, e_q, f_q, g_q, h_q;
    logic [31:0] w_q [0:15];
    logic [5:0]  round_q;
    logic        busy_q, done_q;

    assign busy_o   = busy_q;
    assign done_o   = done_q;
    assign digest_o = {h0_q, h1_q, h2_q, h3_q, h4_q, h5_q, h6_q, h7_q};

    logic [31:0] s0, s1, ch, maj, t1, t2;
    logic [31:0] w_s0, w_s1, w_next;

    always_comb begin
        s1  = rotr(e_q, 6) ^ rotr(e_q, 11) ^ rotr(e_q, 25);
        ch  = (e_q & f_q) ^ ((~e_q) & g_q);
        t1  = h_q + s1 + ch + k_const(round_q) + w_q[0];
        s0  = rotr(a_q, 2) ^ rotr(a_q, 13) ^ rotr(a_q, 22);
        maj = (a_q & b_q) ^ (a_q & c_q) ^ (b_q & c_q);
        t2  = s0 + maj;

        w_s0   = rotr(w_q[1],  7) ^ rotr(w_q[1],  18) ^ (w_q[1]  >> 3);
        w_s1   = rotr(w_q[14], 17) ^ rotr(w_q[14], 19) ^ (w_q[14] >> 10);
        w_next = w_q[0] + w_s0 + w_q[9] + w_s1;
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            h0_q <= 32'h6a09e667; h1_q <= 32'hbb67ae85;
            h2_q <= 32'h3c6ef372; h3_q <= 32'ha54ff53a;
            h4_q <= 32'h510e527f; h5_q <= 32'h9b05688c;
            h6_q <= 32'h1f83d9ab; h7_q <= 32'h5be0cd19;
            a_q <= '0; b_q <= '0; c_q <= '0; d_q <= '0;
            e_q <= '0; f_q <= '0; g_q <= '0; h_q <= '0;
            for (int i = 0; i < 16; i++) w_q[i] <= '0;
            round_q <= '0;
            busy_q  <= 1'b0;
            done_q  <= 1'b0;
        end else begin
            done_q <= 1'b0;
            if (init_i) begin
                h0_q <= 32'h6a09e667; h1_q <= 32'hbb67ae85;
                h2_q <= 32'h3c6ef372; h3_q <= 32'ha54ff53a;
                h4_q <= 32'h510e527f; h5_q <= 32'h9b05688c;
                h6_q <= 32'h1f83d9ab; h7_q <= 32'h5be0cd19;
                busy_q <= 1'b0;
            end else if (start_i && !busy_q) begin
                a_q <= h0_q; b_q <= h1_q; c_q <= h2_q; d_q <= h3_q;
                e_q <= h4_q; f_q <= h5_q; g_q <= h6_q; h_q <= h7_q;
                for (int i = 0; i < 16; i++) begin
                    w_q[i] <= block_i[511 - i*32 -: 32];
                end
                round_q <= 6'd0;
                busy_q  <= 1'b1;
            end else if (busy_q) begin
                a_q <= t1 + t2;
                b_q <= a_q;
                c_q <= b_q;
                d_q <= c_q;
                e_q <= d_q + t1;
                f_q <= e_q;
                g_q <= f_q;
                h_q <= g_q;
                for (int i = 0; i < 15; i++) w_q[i] <= w_q[i+1];
                w_q[15] <= w_next;

                if (round_q == 6'd63) begin
                    h0_q <= h0_q + (t1 + t2);
                    h1_q <= h1_q + a_q;
                    h2_q <= h2_q + b_q;
                    h3_q <= h3_q + c_q;
                    h4_q <= h4_q + (d_q + t1);
                    h5_q <= h5_q + e_q;
                    h6_q <= h6_q + f_q;
                    h7_q <= h7_q + g_q;
                    busy_q <= 1'b0;
                    done_q <= 1'b1;
                end else begin
                    round_q <= round_q + 6'd1;
                end
            end
        end
    end

endmodule : ar_sha256
