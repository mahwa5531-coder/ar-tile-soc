`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Parameterized N-Core SoC Top Level (Gate 4)
// Connects N x ar_core_tile via ar_arb (fair round-robin) to CLINT, UART,
// CRC32C + SHA-256 Agent Offload MMIO, and external DRAM port.

module soc_top
    import ar_tile_pkg::*;
#(
    parameter int unsigned N_CORES = 4
) (
    input  logic                              clk_i,
    input  logic                              rst_ni,
    // Parallel per-core instruction fetch ports (unpacked for clean C++/EDA indexing)
    output logic [N_CORES-1:0]                if_req_o,
    output logic [PADDR_W-1:0]                if_addr_o  [N_CORES],
    input  logic [ILEN-1:0]                   if_rdata_i [N_CORES],
    input  logic [N_CORES-1:0]                if_valid_i,
    // Arbitrated external DRAM data port
    output logic                              dram_req_o,
    output logic                              dram_we_o,
    output logic [PADDR_W-1:0]                dram_addr_o,
    output logic [XLEN-1:0]                   dram_wdata_o,
    output logic [7:0]                        dram_wstrb_o,
    input  logic [XLEN-1:0]                   dram_rdata_i,
    input  logic                              dram_valid_i,
    // UART console output stream
    output logic                              uart_tx_valid_o,
    output logic [7:0]                        uart_tx_byte_o,
    // Per-core status
    output logic [N_CORES-1:0]                halted_o,
    output logic [XLEN-1:0]                   pc_o       [N_CORES]
);

    // Per-core data ports
    logic [N_CORES-1:0]              c_req, c_we, c_valid;
    logic [N_CORES-1:0][PADDR_W-1:0] c_addr;
    logic [N_CORES-1:0][XLEN-1:0]    c_wdata;
    logic [N_CORES-1:0][7:0]         c_wstrb;

    // Arbitrated shared data bus
    logic [N_CORES-1:0]  gnt;
    logic                gnt_valid;
    logic [HART_ID_W-1:0] gnt_hart;
    logic                bus_req, bus_we, bus_valid;
    logic [PADDR_W-1:0]  bus_addr;
    logic [XLEN-1:0]     bus_wdata, bus_rdata;
    logic [7:0]          bus_wstrb;

    // Instantiate N identical RV64IM core tiles
    genvar h;
    generate
        for (h = 0; h < N_CORES; h++) begin : g_cores
            ar_core_tile #(
                .HART_ID    (64'(h)),
                .RESET_ADDR (64'h0000_0000_8000_0000)
            ) u_core (
                .clk_i        (clk_i),
                .rst_ni       (rst_ni),
                .if_req_o     (if_req_o[h]),
                .if_addr_o    (if_addr_o[h]),
                .if_rdata_i   (if_rdata_i[h]),
                .if_valid_i   (if_valid_i[h]),
                .dmem_req_o   (c_req[h]),
                .dmem_we_o    (c_we[h]),
                .dmem_addr_o  (c_addr[h]),
                .dmem_wdata_o (c_wdata[h]),
                .dmem_wstrb_o (c_wstrb[h]),
                .dmem_rdata_i (bus_rdata),
                .dmem_valid_i (c_valid[h]),
                .halted_o     (halted_o[h]),
                .pc_o         (pc_o[h])
            );
        end
    endgenerate

    // Fair round-robin arbiter across all N cores' data memory ports
    ar_arb #(.N(N_CORES)) u_dmem_arb (
        .clk_i       (clk_i),
        .rst_ni      (rst_ni),
        .req_i       (c_req),
        .advance_i   (bus_valid),
        .gnt_o       (gnt),
        .gnt_valid_o (gnt_valid)
    );

    // Mux winning core onto shared bus
    always_comb begin
        bus_req   = gnt_valid;
        bus_we    = 1'b0;
        bus_addr  = '0;
        bus_wdata = '0;
        bus_wstrb = '0;
        gnt_hart  = '0;
        for (int unsigned i = 0; i < N_CORES; i++) begin
            if (gnt[i]) begin
                bus_we    = c_we[i];
                bus_addr  = c_addr[i];
                bus_wdata = c_wdata[i];
                bus_wstrb = c_wstrb[i];
                gnt_hart  = HART_ID_W'(i);
            end
            c_valid[i] = gnt[i] && bus_valid;
        end
    end

    // Address decode
    logic sel_clint, sel_uart, sel_crc, sel_sha, sel_dram;
    assign sel_clint = (bus_addr >= ADDR_CLINT_BASE) && (bus_addr < ADDR_CLINT_BASE + 40'h1_0000);
    assign sel_uart  = (bus_addr >= ADDR_UART_BASE)  && (bus_addr < ADDR_UART_BASE  + 40'h1000);
    assign sel_crc   = (bus_addr >= ADDR_ACCEL_BASE) && (bus_addr < ADDR_ACCEL_BASE + 40'h0100);
    assign sel_sha   = (bus_addr >= (ADDR_ACCEL_BASE + 40'h0100)) &&
                       (bus_addr <  (ADDR_ACCEL_BASE + 40'h0200));
    assign sel_dram  = !(sel_clint || sel_uart || sel_crc || sel_sha);

    // CLINT (all N cores)
    logic [63:0]        clint_rdata;
    logic [N_CORES-1:0] clint_mtip, clint_msip;
    ar_clint #(.N_HARTS(N_CORES)) u_clint (
        .clk_i    (clk_i),
        .rst_ni   (rst_ni),
        .req_i    (bus_req && sel_clint),
        .we_i     (bus_we),
        .offset_i (bus_addr[15:0]),
        .wdata_i  (bus_wdata),
        .rdata_o  (clint_rdata),
        .mtip_o   (clint_mtip),
        .msip_o   (clint_msip)
    );

    // UART
    logic [7:0] uart_rdata;
    ar_uart u_uart (
        .clk_i      (clk_i),
        .rst_ni     (rst_ni),
        .req_i      (bus_req && sel_uart),
        .we_i       (bus_we),
        .offset_i   (bus_addr[2:0]),
        .wdata_i    (bus_wdata[7:0]),
        .rdata_o    (uart_rdata),
        .tx_valid_o (uart_tx_valid_o),
        .tx_byte_o  (uart_tx_byte_o)
    );

    // Private per-hart CRC32C Offload MMIO (0x2000_0000):
    // Zero cross-tenant corruption: each hart gets its own isolated engine.
    //   +0x00 (W): init with seed (e.g. 0xFFFF_FFFF)
    //   +0x08 (W): push 1 byte  (data_i = wdata[7:0])
    //   +0x10 (R): read final inverted CRC32C digest
    //   +0x18 (W): push 8 little-endian bytes/cycle (data64_i = wdata[63:0])
    logic [N_CORES-1:0]       crc_ready;
    logic [31:0]              crc_raw   [N_CORES];
    logic [31:0]              crc_final [N_CORES];
    logic [31:0]              crc_rdata;

    genvar ch;
    generate
        for (ch = 0; ch < N_CORES; ch++) begin : g_crc
            ar_crc32c u_crc32c (
                .clk_i       (clk_i),
                .rst_ni      (rst_ni),
                .init_i      (bus_req && sel_crc && bus_we && gnt[ch] && (bus_addr[7:0] == 8'h00)),
                .seed_i      (bus_wdata[31:0]),
                .valid_i     (bus_req && sel_crc && bus_we && gnt[ch] && (bus_addr[7:0] == 8'h08)),
                .data_i      (bus_wdata[7:0]),
                .valid8_i    (bus_req && sel_crc && bus_we && gnt[ch] && (bus_addr[7:0] == 8'h18)),
                .data64_i    (bus_wdata),
                .ready_o     (crc_ready[ch]),
                .crc_raw_o   (crc_raw[ch]),
                .crc_final_o (crc_final[ch])
            );
        end
    endgenerate

    always_comb begin
        crc_rdata = 32'd0;
        for (int unsigned i = 0; i < N_CORES; i++) begin
            if (gnt[i]) crc_rdata = crc_final[i];
        end
    end

    // SHA-256 Offload MMIO (0x2000_0100) with hardware per-hart ownership lock:
    //   +0x00..+0x38 (W): 8 x 64-bit block words (word 0 = MSBs [511:448])
    //   +0x40        (W): bit0 = init IV (acquires lock), bit1 = start compress, bit2 = release lock
    //   +0x48        (R): status bit0 = busy, bit1 = done_latched, bit2 = locked_by_other
    //   +0x50..+0x68 (R): 4 x 64-bit digest words (big-endian)
    logic [511:0]         sha_block_q;
    logic                 sha_init, sha_start, sha_release, sha_busy, sha_done, sha_done_q;
    logic                 sha_locked_q, sha_can_write, sha_other_locked;
    logic [HART_ID_W-1:0] sha_owner_q;
    logic [255:0]         sha_digest;
    logic [63:0]          sha_rdata;

    assign sha_other_locked = sha_locked_q && (gnt_hart != sha_owner_q);
    assign sha_can_write    = bus_req && sel_sha && bus_we && !sha_other_locked;
    assign sha_init         = sha_can_write && (bus_addr[7:0] == 8'h40) && bus_wdata[0];
    assign sha_start        = sha_can_write && (bus_addr[7:0] == 8'h40) && bus_wdata[1];
    assign sha_release      = sha_can_write && (bus_addr[7:0] == 8'h40) && bus_wdata[2];

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            sha_block_q  <= '0;
            sha_done_q   <= 1'b0;
            sha_locked_q <= 1'b0;
            sha_owner_q  <= '0;
        end else begin
            if (sha_init) begin
                sha_locked_q <= 1'b1;
                sha_owner_q  <= gnt_hart;
                sha_done_q   <= 1'b0;
            end else if (sha_release) begin
                sha_locked_q <= 1'b0;
            end else if (sha_start) begin
                sha_done_q <= 1'b0;
            end else if (sha_done) begin
                sha_done_q <= 1'b1;
            end

            if (sha_can_write && (bus_addr[7:6] == 2'b00)) begin
                sha_block_q[511 - int'(bus_addr[5:3])*64 -: 64] <= bus_wdata;
            end
        end
    end

    ar_sha256 u_sha256 (
        .clk_i    (clk_i),
        .rst_ni   (rst_ni),
        .init_i   (sha_init),
        .start_i  (sha_start),
        .block_i  (sha_block_q),
        .busy_o   (sha_busy),
        .done_o   (sha_done),
        .digest_o (sha_digest)
    );

    always_comb begin
        unique case (bus_addr[7:0])
            8'h48:   sha_rdata = {61'b0, sha_other_locked, sha_done_q, sha_busy};
            8'h50:   sha_rdata = sha_digest[255:192];
            8'h58:   sha_rdata = sha_digest[191:128];
            8'h60:   sha_rdata = sha_digest[127:64];
            8'h68:   sha_rdata = sha_digest[63:0];
            default: sha_rdata = '0;
        endcase
    end

    // DRAM passthrough
    assign dram_req_o   = bus_req && sel_dram;
    assign dram_we_o    = bus_we;
    assign dram_addr_o  = bus_addr;
    assign dram_wdata_o = bus_wdata;
    assign dram_wstrb_o = bus_wstrb;

    // Response mux
    always_comb begin
        if (sel_clint) begin
            bus_rdata = clint_rdata;
            bus_valid = bus_req;
        end else if (sel_uart) begin
            bus_rdata = {56'b0, uart_rdata};
            bus_valid = bus_req;
        end else if (sel_crc) begin
            bus_rdata = {32'b0, crc_rdata};
            bus_valid = bus_req;
        end else if (sel_sha) begin
            bus_rdata = sha_rdata;
            bus_valid = bus_req;
        end else begin
            bus_rdata = dram_rdata_i;
            bus_valid = dram_valid_i;
        end
    end

    logic _unused_ok;
    assign _unused_ok = &{1'b0, clint_mtip, clint_msip, crc_ready, gnt_hart};

endmodule : soc_top
