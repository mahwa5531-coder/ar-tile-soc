// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — SoC Top Level (Core Tile + CLINT + UART + CRC32C Offload + DRAM Port)

module soc_top
    import ar_tile_pkg::*;
(
    input  logic               clk_i,
    input  logic               rst_ni,
    // Instruction fetch (connected to simulated DRAM in tb/soc/sim_main.cpp)
    output logic               if_req_o,
    output logic [PADDR_W-1:0] if_addr_o,
    input  logic [ILEN-1:0]    if_rdata_i,
    input  logic               if_valid_i,
    // External DRAM data port
    output logic               dram_req_o,
    output logic               dram_we_o,
    output logic [PADDR_W-1:0] dram_addr_o,
    output logic [XLEN-1:0]    dram_wdata_o,
    output logic [7:0]         dram_wstrb_o,
    input  logic [XLEN-1:0]    dram_rdata_i,
    input  logic               dram_valid_i,
    // UART console output stream
    output logic               uart_tx_valid_o,
    output logic [7:0]         uart_tx_byte_o,
    // Status
    output logic               halted_o,
    output logic [XLEN-1:0]    pc_o
);

    logic               dmem_req, dmem_we;
    logic [PADDR_W-1:0] dmem_addr;
    logic [XLEN-1:0]    dmem_wdata, dmem_rdata;
    logic [7:0]         dmem_wstrb;
    logic               dmem_valid;

    // Address decode
    logic sel_clint, sel_uart, sel_accel, sel_dram;
    assign sel_clint = (dmem_addr >= ADDR_CLINT_BASE) && (dmem_addr < ADDR_CLINT_BASE + 40'h1_0000);
    assign sel_uart  = (dmem_addr >= ADDR_UART_BASE)  && (dmem_addr < ADDR_UART_BASE  + 40'h1000);
    assign sel_accel = (dmem_addr >= ADDR_ACCEL_BASE) && (dmem_addr < ADDR_ACCEL_BASE + 40'h1000);
    assign sel_dram  = !(sel_clint || sel_uart || sel_accel);

    // Core tile
    ar_core_tile #(
        .HART_ID    (64'd0),
        .RESET_ADDR (64'h0000_0000_8000_0000)
    ) u_core0 (
        .clk_i        (clk_i),
        .rst_ni       (rst_ni),
        .if_req_o     (if_req_o),
        .if_addr_o    (if_addr_o),
        .if_rdata_i   (if_rdata_i),
        .if_valid_i   (if_valid_i),
        .dmem_req_o   (dmem_req),
        .dmem_we_o    (dmem_we),
        .dmem_addr_o  (dmem_addr),
        .dmem_wdata_o (dmem_wdata),
        .dmem_wstrb_o (dmem_wstrb),
        .dmem_rdata_i (dmem_rdata),
        .dmem_valid_i (dmem_valid),
        .halted_o     (halted_o),
        .pc_o         (pc_o)
    );

    // CLINT
    logic [63:0] clint_rdata;
    logic [0:0]  clint_mtip, clint_msip;
    ar_clint #(.N_HARTS(1)) u_clint (
        .clk_i    (clk_i),
        .rst_ni   (rst_ni),
        .req_i    (dmem_req && sel_clint),
        .we_i     (dmem_we),
        .offset_i (dmem_addr[15:0]),
        .wdata_i  (dmem_wdata),
        .rdata_o  (clint_rdata),
        .mtip_o   (clint_mtip),
        .msip_o   (clint_msip)
    );

    // UART
    logic [7:0] uart_rdata;
    ar_uart u_uart (
        .clk_i      (clk_i),
        .rst_ni     (rst_ni),
        .req_i      (dmem_req && sel_uart),
        .we_i       (dmem_we),
        .offset_i   (dmem_addr[2:0]),
        .wdata_i    (dmem_wdata[7:0]),
        .rdata_o    (uart_rdata),
        .tx_valid_o (uart_tx_valid_o),
        .tx_byte_o  (uart_tx_byte_o)
    );

    // CRC32C Agent Offload MMIO at 0x2000_0000:
    //   +0x00 (W): init with seed (e.g. 0xFFFF_FFFF)
    //   +0x08 (W): push 1 byte (data_i = wdata[7:0])
    //   +0x10 (R): read final inverted CRC32C digest
    logic        crc_ready;
    logic [31:0] crc_raw, crc_final;
    logic        crc_init, crc_push;
    assign crc_init = dmem_req && sel_accel && dmem_we && (dmem_addr[7:0] == 8'h00);
    assign crc_push = dmem_req && sel_accel && dmem_we && (dmem_addr[7:0] == 8'h08);

    ar_crc32c u_crc32c (
        .clk_i       (clk_i),
        .rst_ni      (rst_ni),
        .init_i      (crc_init),
        .seed_i      (dmem_wdata[31:0]),
        .valid_i     (crc_push),
        .data_i      (dmem_wdata[7:0]),
        .ready_o     (crc_ready),
        .crc_raw_o   (crc_raw),
        .crc_final_o (crc_final)
    );

    // DRAM passthrough
    assign dram_req_o   = dmem_req && sel_dram;
    assign dram_we_o    = dmem_we;
    assign dram_addr_o  = dmem_addr;
    assign dram_wdata_o = dmem_wdata;
    assign dram_wstrb_o = dmem_wstrb;

    // Read response mux (MMIO replies in 1 cycle)
    always_comb begin
        if (sel_clint) begin
            dmem_rdata = clint_rdata;
            dmem_valid = dmem_req;
        end else if (sel_uart) begin
            dmem_rdata = {56'b0, uart_rdata};
            dmem_valid = dmem_req;
        end else if (sel_accel) begin
            dmem_rdata = {32'b0, crc_final};
            dmem_valid = dmem_req;
        end else begin
            dmem_rdata = dram_rdata_i;
            dmem_valid = dram_valid_i;
        end
    end

    logic _unused_ok;
    assign _unused_ok = &{1'b0, clint_mtip, clint_msip, crc_ready, crc_raw};

endmodule : soc_top
