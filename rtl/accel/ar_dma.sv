`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Agent Offload DMA Engine (DMA_COPY & secure DMA_ZERO)
// Beat width: 64 bits (8 bytes/beat). Clean valid/ready master port.

module ar_dma #(
    parameter int unsigned ADDR_W = 40,
    parameter int unsigned DATA_W = 64
) (
    input  logic              clk_i,
    input  logic              rst_ni,
    // Command interface
    input  logic              cmd_valid_i,
    output logic              cmd_ready_o,
    input  logic              cmd_zero_i,      // 1 = zero fill, 0 = copy
    input  logic [ADDR_W-1:0] cmd_src_i,
    input  logic [ADDR_W-1:0] cmd_dst_i,
    input  logic [31:0]       cmd_bytes_i,
    output logic              done_o,
    // Simple master memory port
    output logic              mem_valid_o,
    input  logic              mem_ready_i,
    output logic                mem_we_o,
    output logic [DATA_W/8-1:0] mem_wstrb_o,
    output logic [ADDR_W-1:0]   mem_addr_o,
    output logic [DATA_W-1:0] mem_wdata_o,
    input  logic [DATA_W-1:0] mem_rdata_i
);

    localparam int unsigned STRB_W     = DATA_W / 8;
    localparam logic [31:0] BEAT_BYTES = STRB_W;

    typedef enum logic [1:0] { ST_IDLE, ST_READ, ST_WRITE, ST_DONE } state_e;
    state_e state_q;

    logic              zero_q;
    logic [ADDR_W-1:0] src_q, dst_q;
    logic [31:0]       rem_q;
    logic [DATA_W-1:0] buf_q;

    assign cmd_ready_o = (state_q == ST_IDLE);
    assign done_o      = (state_q == ST_DONE);
    assign mem_valid_o = (state_q == ST_READ) || (state_q == ST_WRITE);
    assign mem_we_o    = (state_q == ST_WRITE);
    assign mem_wstrb_o = (state_q != ST_WRITE) ? '0
                       : (rem_q >= BEAT_BYTES) ? '1
                       : ((STRB_W'(1) << rem_q[2:0]) - STRB_W'(1));
    assign mem_addr_o  = (state_q == ST_READ) ? src_q : dst_q;
    assign mem_wdata_o = zero_q ? '0 : buf_q;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            state_q <= ST_IDLE;
            zero_q  <= 1'b0;
            src_q   <= '0;
            dst_q   <= '0;
            rem_q   <= '0;
            buf_q   <= '0;
        end else begin
            unique case (state_q)
                ST_IDLE: if (cmd_valid_i) begin
                    zero_q  <= cmd_zero_i;
                    src_q   <= cmd_src_i;
                    dst_q   <= cmd_dst_i;
                    rem_q   <= cmd_bytes_i;
                    state_q <= (cmd_bytes_i == 0) ? ST_DONE
                             : (cmd_zero_i ? ST_WRITE : ST_READ);
                end
                ST_READ: if (mem_ready_i) begin
                    buf_q   <= mem_rdata_i;
                    src_q   <= src_q + ADDR_W'(BEAT_BYTES);
                    state_q <= ST_WRITE;
                end
                ST_WRITE: if (mem_ready_i) begin
                    dst_q <= dst_q + ADDR_W'(BEAT_BYTES);
                    if (rem_q <= BEAT_BYTES) begin
                        rem_q   <= '0;
                        state_q <= ST_DONE;
                    end else begin
                        rem_q   <= rem_q - BEAT_BYTES;
                        state_q <= zero_q ? ST_WRITE : ST_READ;
                    end
                end
                ST_DONE: state_q <= ST_IDLE;
                default: state_q <= ST_IDLE;
            endcase
        end
    end

endmodule : ar_dma
