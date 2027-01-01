`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Machine CSR File, Trap Handler & Hardware Perf Counters

module ar_csr
    import ar_tile_pkg::*;
#(
    parameter logic [XLEN-1:0] HART_ID = 64'd0
) (
    input  logic            clk_i,
    input  logic            rst_ni,
    input  logic            csr_en_i,
    input  logic [11:0]     csr_addr_i,
    input  logic [1:0]      csr_op_i,     // 01=RW, 10=RS, 11=RC
    input  logic [XLEN-1:0] csr_wdata_i,
    output logic [XLEN-1:0] csr_rdata_o,
    input  logic            instr_ret_i,
    input  logic            trap_en_i,
    input  logic [XLEN-1:0] trap_pc_i,
    input  logic [XLEN-1:0] trap_cause_i,
    input  logic [XLEN-1:0] trap_val_i,
    input  logic            mret_i,
    output logic [XLEN-1:0]               mtvec_o,
    output logic [XLEN-1:0]               mepc_o,
    output priv_mode_e                    priv_o,
    output logic                          irq_pending_o,
    output logic [XLEN-1:0]               irq_cause_o,
    input  logic                          mtip_i,
    input  logic                          msip_i,
    input  logic                          meip_i,
    output logic [PMP_REGIONS-1:0][7:0]   pmpcfg_o,
    output logic [PMP_REGIONS-1:0][PADDR_W-3:0] pmpaddr_o
);

    logic [XLEN-1:0] mstatus_q, mie_q, mtvec_q, mscratch_q;
    logic [XLEN-1:0] mepc_q, mcause_q, mtval_q, mip_q, satp_q;
    logic [XLEN-1:0] mcycle_q, minstret_q;
    logic [PMP_REGIONS-1:0][7:0]        pmpcfg_q;
    logic [PMP_REGIONS-1:0][PADDR_W-3:0] pmpaddr_q;
    priv_mode_e      priv_q;

    assign pmpcfg_o  = pmpcfg_q;
    assign pmpaddr_o = pmpaddr_q;

    // Live machine interrupt pending view (MEIP=11, MTIP=7, MSIP=3)
    logic [XLEN-1:0] mip_eff;
    assign mip_eff = {mip_q[63:12], meip_i, mip_q[10:8], mtip_i, mip_q[6:4], msip_i, mip_q[2:0]};

    always_comb begin
        irq_pending_o = 1'b0;
        irq_cause_o   = '0;
        if (mstatus_q[3]) begin // mstatus.MIE
            if (meip_i && mie_q[11]) begin
                irq_pending_o = 1'b1;
                irq_cause_o   = {1'b1, 63'd11};
            end else if (msip_i && mie_q[3]) begin
                irq_pending_o = 1'b1;
                irq_cause_o   = {1'b1, 63'd3};
            end else if (mtip_i && mie_q[7]) begin
                irq_pending_o = 1'b1;
                irq_cause_o   = {1'b1, 63'd7};
            end
        end
    end

    // Advertise ONLY implemented extensions: RV64IM (I=bit 8, M=bit 12, MXL=2 at [63:62])
    localparam logic [XLEN-1:0] MISA_VAL =
        (64'd2 << 62) | (64'd1 << 8) | (64'd1 << 12);

    assign mtvec_o = mtvec_q;
    assign mepc_o  = mepc_q;
    assign priv_o  = priv_q;

    always_comb begin
        unique case (csr_addr_i)
            CSR_MSTATUS:   csr_rdata_o = mstatus_q;
            CSR_MISA:      csr_rdata_o = MISA_VAL;
            CSR_MIE:       csr_rdata_o = mie_q;
            CSR_MTVEC:     csr_rdata_o = mtvec_q;
            CSR_MSCRATCH:  csr_rdata_o = mscratch_q;
            CSR_MEPC:      csr_rdata_o = mepc_q;
            CSR_MCAUSE:    csr_rdata_o = mcause_q;
            CSR_MTVAL:     csr_rdata_o = mtval_q;
            CSR_MIP:       csr_rdata_o = mip_eff;
            CSR_SATP:      csr_rdata_o = satp_q;
            CSR_MCYCLE:    csr_rdata_o = mcycle_q;
            CSR_MINSTRET:  csr_rdata_o = minstret_q;
            CSR_MVENDORID: csr_rdata_o = 64'd0;
            CSR_MARCHID:   csr_rdata_o = 64'h0000_0000_000A_5710;
            CSR_MIMPID:    csr_rdata_o = 64'h0000_0000_0001_0000;
            CSR_MHARTID:   csr_rdata_o = HART_ID;
            CSR_PMPCFG0:   csr_rdata_o = pmpcfg_q[7:0];
            CSR_PMPCFG2:   csr_rdata_o = pmpcfg_q[15:8];
            default: begin
                if (csr_addr_i >= CSR_PMPADDR0 && csr_addr_i < (CSR_PMPADDR0 + 12'd16)) begin
                    csr_rdata_o = {{(XLEN-(PADDR_W-2)){1'b0}}, pmpaddr_q[csr_addr_i[3:0]]};
                end else begin
                    csr_rdata_o = '0;
                end
            end
        endcase
    end

    logic [XLEN-1:0] next_val;
    always_comb begin
        unique case (csr_op_i)
            2'b01:   next_val = csr_wdata_i;
            2'b10:   next_val = csr_rdata_o | csr_wdata_i;
            2'b11:   next_val = csr_rdata_o & ~csr_wdata_i;
            default: next_val = csr_rdata_o;
        endcase
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            mstatus_q  <= 64'h0000_0000_0000_1800; // MPP = M-mode
            mie_q      <= '0;
            mtvec_q    <= '0;
            mscratch_q <= '0;
            mepc_q     <= '0;
            mcause_q   <= '0;
            mtval_q    <= '0;
            mip_q      <= '0;
            satp_q     <= '0;
            mcycle_q   <= '0;
            minstret_q <= '0;
            pmpcfg_q   <= '0;
            pmpaddr_q  <= '0;
            priv_q     <= PRIV_M;
        end else begin
            mcycle_q <= mcycle_q + 64'd1;
            if (instr_ret_i) minstret_q <= minstret_q + 64'd1;

            if (trap_en_i) begin
                mepc_q          <= trap_pc_i;
                mcause_q        <= trap_cause_i;
                mtval_q         <= trap_val_i;
                mstatus_q[7]    <= mstatus_q[3];    // MPIE <= MIE
                mstatus_q[3]    <= 1'b0;            // MIE  <= 0
                mstatus_q[12:11]<= priv_q;          // MPP  <= priv
                priv_q          <= PRIV_M;
            end else if (mret_i) begin
                mstatus_q[3]    <= mstatus_q[7];    // MIE  <= MPIE
                mstatus_q[7]    <= 1'b1;            // MPIE <= 1
                priv_q          <= priv_mode_e'(mstatus_q[12:11]);
                mstatus_q[12:11]<= PRIV_U;
            end else if (csr_en_i) begin
                unique case (csr_addr_i)
                    CSR_MSTATUS:  mstatus_q  <= next_val;
                    CSR_MIE:      mie_q      <= next_val;
                    CSR_MTVEC:    mtvec_q    <= next_val;
                    CSR_MSCRATCH: mscratch_q <= next_val;
                    CSR_MEPC:     mepc_q     <= next_val;
                    CSR_MCAUSE:   mcause_q   <= next_val;
                    CSR_MTVAL:    mtval_q    <= next_val;
                    CSR_MIP:      mip_q      <= next_val;
                    CSR_SATP:     satp_q     <= next_val;
                    CSR_MCYCLE:   mcycle_q   <= next_val;
                    CSR_MINSTRET: minstret_q <= next_val;
                    CSR_PMPCFG0: begin
                        for (int i = 0; i < 8; i++) begin
                            if (!pmpcfg_q[i][7]) pmpcfg_q[i] <= next_val[i*8 +: 8];
                        end
                    end
                    CSR_PMPCFG2: begin
                        for (int i = 0; i < 8; i++) begin
                            if (!pmpcfg_q[i+8][7]) pmpcfg_q[i+8] <= next_val[i*8 +: 8];
                        end
                    end
                    default: begin
                        if (csr_addr_i >= CSR_PMPADDR0 && csr_addr_i < (CSR_PMPADDR0 + 12'd16)) begin
                            if (!pmpcfg_q[csr_addr_i[3:0]][7]) begin
                                pmpaddr_q[csr_addr_i[3:0]] <= next_val[PADDR_W-3:0];
                            end
                        end
                    end
                endcase
            end
        end
    end

endmodule : ar_csr
