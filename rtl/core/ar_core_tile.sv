`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Assembled RV64IM Core Tile (reuses all Wave 1/2 leaf modules)
// Clean multi-state FSM (FETCH -> EXEC -> MEM -> WB) with hardware PMP & CSRs.
// ponytail: non-pipelined 1-instr FSM for Wave 3 bring-up correctness & exact IPC baseline;
// add pipeline registers + forwarding/L1 caches in Gate 3/4 once ISA tests pass 100%.

module ar_core_tile
    import ar_tile_pkg::*;
#(
    parameter logic [XLEN-1:0] HART_ID    = 64'd0,
    parameter logic [XLEN-1:0] RESET_ADDR = 64'h0000_0000_8000_0000
) (
    input  logic               clk_i,
    input  logic               rst_ni,
    // Instruction fetch port (32-bit aligned)
    output logic               if_req_o,
    output logic [PADDR_W-1:0] if_addr_o,
    input  logic [ILEN-1:0]    if_rdata_i,
    input  logic               if_valid_i,
    // Data memory port (64-bit aligned word with byte strobes)
    output logic               dmem_req_o,
    output logic               dmem_we_o,
    output logic [PADDR_W-1:0] dmem_addr_o,
    output logic [XLEN-1:0]    dmem_wdata_o,
    output logic [7:0]         dmem_wstrb_o,
    input  logic [XLEN-1:0]    dmem_rdata_i,
    input  logic               dmem_valid_i,
    // Machine interrupts (CLINT + PLIC)
    input  logic               mtip_i,
    input  logic               msip_i,
    input  logic               meip_i,
    // Status
    output logic               icache_flush_o,
    output logic               halted_o,
    output logic [XLEN-1:0]    pc_o
);

    typedef enum logic [2:0] {
        ST_FETCH, ST_EXEC, ST_MULDIV, ST_MEM, ST_HALT
    } core_state_e;

    core_state_e state_q;
    logic [XLEN-1:0] pc_q;
    logic [ILEN-1:0] instr_q;

    // Decode outputs
    logic [4:0]      rs1, rs2, rd;
    logic [XLEN-1:0] imm;
    alu_op_e         alu_op;
    br_op_e          br_op;
    mem_size_e       mem_size;
    logic            mem_unsigned, is_word, use_imm, reg_we, mem_re, mem_we;
    logic            is_branch, is_jal, is_jalr, is_auipc, is_lui;
    logic            is_muldiv, is_csr, is_ecall, is_ebreak, is_mret, is_fencei, illegal;

    // Regfile
    logic [XLEN-1:0] rs1_val, rs2_val, wb_data;
    logic            rf_we;

    // ALU / BRU / MulDiv / LSU / CSR / PMP
    logic [XLEN-1:0] alu_a, alu_b, alu_res;
    logic            br_taken;
    logic            md_req_valid, md_req_ready, md_rsp_valid;
    logic [XLEN-1:0] md_res;
    logic [XLEN-1:0] eff_addr, lsu_wdata, lsu_load_data;
    logic [7:0]      lsu_wstrb;
    logic [XLEN-1:0] csr_rdata, csr_wdata, mtvec, mepc;
    priv_mode_e      priv;
    logic            pmp_allow, pmp_exec_allow;
    logic            irq_pending;
    logic [XLEN-1:0] irq_cause;
    logic            instr_ret;

    // Live programmable PMP config/addr wires driven by ar_csr
    logic [PMP_REGIONS-1:0][7:0]       pmpcfg_live;
    logic [PMP_REGIONS-1:0][PADDR_W-3:0] pmpaddr_live;

    ar_id_stage u_id (
        .instr_i        (instr_q),
        .rs1_o          (rs1),
        .rs2_o          (rs2),
        .rd_o           (rd),
        .imm_o          (imm),
        .alu_op_o       (alu_op),
        .br_op_o        (br_op),
        .mem_size_o     (mem_size),
        .mem_unsigned_o (mem_unsigned),
        .is_word_o      (is_word),
        .use_imm_o      (use_imm),
        .reg_we_o       (reg_we),
        .mem_re_o       (mem_re),
        .mem_we_o       (mem_we),
        .is_branch_o    (is_branch),
        .is_jal_o       (is_jal),
        .is_jalr_o      (is_jalr),
        .is_auipc_o     (is_auipc),
        .is_lui_o       (is_lui),
        .is_muldiv_o    (is_muldiv),
        .is_csr_o       (is_csr),
        .is_ecall_o     (is_ecall),
        .is_ebreak_o    (is_ebreak),
        .is_mret_o      (is_mret),
        .is_fencei_o    (is_fencei),
        .illegal_o      (illegal)
    );

    ar_regfile u_rf (
        .clk_i      (clk_i),
        .rs1_addr_i (rs1),
        .rs2_addr_i (rs2),
        .rs1_data_o (rs1_val),
        .rs2_data_o (rs2_val),
        .we_i       (rf_we),
        .rd_addr_i  (rd),
        .rd_data_i  (wb_data)
    );

    assign alu_a = is_auipc ? pc_q : rs1_val;
    assign alu_b = use_imm  ? imm  : rs2_val;

    ar_alu u_alu (
        .a_i       (alu_a),
        .b_i       (alu_b),
        .op_i      (alu_op),
        .is_word_i (is_word),
        .result_o  (alu_res)
    );

    ar_bru u_bru (
        .a_i     (rs1_val),
        .b_i     (rs2_val),
        .op_i    (br_op),
        .taken_o (br_taken)
    );

    assign md_req_valid = (state_q == ST_EXEC) && is_muldiv;

    ar_muldiv u_muldiv (
        .clk_i       (clk_i),
        .rst_ni      (rst_ni),
        .req_valid_i (md_req_valid),
        .req_ready_o (md_req_ready),
        .op_i        (alu_op),
        .is_word_i   (is_word),
        .a_i         (rs1_val),
        .b_i         (rs2_val),
        .rsp_valid_o (md_rsp_valid),
        .rsp_ready_i (state_q == ST_MULDIV),
        .result_o    (md_res)
    );

    assign eff_addr = rs1_val + imm;

    // Detect misaligned load/store accesses per RISC-V spec
    logic mem_misaligned;
    always_comb begin
        unique case (mem_size)
            MEM_HALF:  mem_misaligned = eff_addr[0];
            MEM_WORD:  mem_misaligned = |eff_addr[1:0];
            MEM_DWORD: mem_misaligned = |eff_addr[2:0];
            default:   mem_misaligned = 1'b0;
        endcase
    end

    logic take_trap;
    logic [XLEN-1:0] trap_cause, trap_val;
    always_comb begin
        take_trap  = 1'b0;
        trap_cause = 64'd0;
        trap_val   = 64'd0;
        if (state_q == ST_EXEC) begin
            if (irq_pending) begin
                take_trap  = 1'b1;
                trap_cause = irq_cause;
                trap_val   = '0;
            end else if (!pmp_exec_allow) begin
                take_trap  = 1'b1;
                trap_cause = 64'd1; // Instruction access fault (PMP exec violation)
                trap_val   = pc_q;
            end else if (illegal && !is_ecall && !is_ebreak) begin
                take_trap  = 1'b1;
                trap_cause = 64'd2; // Illegal instruction
                trap_val   = {32'b0, instr_q};
            end else if ((mem_re || mem_we) && mem_misaligned) begin
                take_trap  = 1'b1;
                trap_cause = mem_we ? 64'd6 : 64'd4; // Store/Load address misaligned
                trap_val   = eff_addr;
            end else if ((mem_re || mem_we) && !pmp_allow) begin
                take_trap  = 1'b1;
                trap_cause = mem_we ? 64'd7 : 64'd5; // Store/Load access fault (PMP violation)
                trap_val   = eff_addr;
            end
        end
    end

    ar_lsu u_lsu (
        .offset_i     (eff_addr[2:0]),
        .size_i       (mem_size),
        .unsigned_i   (mem_unsigned),
        .store_data_i (rs2_val),
        .mem_rdata_i  (dmem_rdata_i),
        .mem_wdata_o  (lsu_wdata),
        .mem_wstrb_o  (lsu_wstrb),
        .load_data_o  (lsu_load_data)
    );

    // CSR source operand: immediate (funct3[2]) or rs1
    assign csr_wdata = instr_q[14] ? {59'b0, rs1} : rs1_val;

    ar_csr #(.HART_ID(HART_ID)) u_csr (
        .clk_i        (clk_i),
        .rst_ni       (rst_ni),
        .csr_en_i     ((state_q == ST_EXEC) && is_csr && (instr_q[13:12] != 2'b00)),
        .csr_addr_i   (instr_q[31:20]),
        .csr_op_i     (instr_q[13:12]),
        .csr_wdata_i  (csr_wdata),
        .csr_rdata_o  (csr_rdata),
        .instr_ret_i  (instr_ret),
        .trap_en_i    (take_trap),
        .trap_pc_i    (pc_q),
        .trap_cause_i (trap_cause),
        .trap_val_i   (trap_val),
        .mret_i       ((state_q == ST_EXEC) && is_mret),
        .mtvec_o      (mtvec),
        .mepc_o       (mepc),
        .priv_o        (priv),
        .irq_pending_o (irq_pending),
        .irq_cause_o   (irq_cause),
        .mtip_i        (mtip_i),
        .msip_i        (msip_i),
        .meip_i        (meip_i),
        .pmpcfg_o      (pmpcfg_live),
        .pmpaddr_o     (pmpaddr_live)
    );

    ar_pmp u_pmp_data (
        .priv_i       (priv),
        .addr_i       (eff_addr[PADDR_W-1:0]),
        .size_bytes_i (4'd1 << mem_size),
        .is_read_i    (mem_re),
        .is_write_i   (mem_we),
        .is_exec_i    (1'b0),
        .pmpcfg_i     (pmpcfg_live),
        .pmpaddr_i    (pmpaddr_live),
        .allow_o      (pmp_allow)
    );

    ar_pmp u_pmp_exec (
        .priv_i       (priv),
        .addr_i       (pc_q[PADDR_W-1:0]),
        .size_bytes_i (4'd4),
        .is_read_i    (1'b0),
        .is_write_i   (1'b0),
        .is_exec_i    (1'b1),
        .pmpcfg_i     (pmpcfg_live),
        .pmpaddr_i    (pmpaddr_live),
        .allow_o      (pmp_exec_allow)
    );

    // Bus outputs — overlap IF of PC+4 during non-redirecting ST_EXEC (2-stage pipeline)
    logic seq_exec_ok;
    assign seq_exec_ok  = (state_q == ST_EXEC) && !is_muldiv && !mem_re && !mem_we &&
                          !is_ecall && !is_ebreak && !take_trap && !is_mret && !is_fencei &&
                          !is_jal && !is_jalr && !(is_branch && br_taken);
    assign icache_flush_o = (state_q == ST_EXEC) && is_fencei;
    assign if_req_o     = (state_q == ST_FETCH) || seq_exec_ok;
    assign if_addr_o    = seq_exec_ok ? (pc_q[PADDR_W-1:0] + PADDR_W'(4)) : pc_q[PADDR_W-1:0];
    assign dmem_req_o   = (state_q == ST_MEM) && pmp_allow;
    assign dmem_we_o    = mem_we;
    assign dmem_addr_o  = {eff_addr[PADDR_W-1:3], 3'b000};
    assign dmem_wdata_o = lsu_wdata;
    assign dmem_wstrb_o = mem_we ? lsu_wstrb : 8'h00;
    assign halted_o     = (state_q == ST_HALT);
    assign pc_o         = pc_q;

    // Writeback mux
    always_comb begin
        rf_we   = 1'b0;
        wb_data = alu_res;
        if (state_q == ST_EXEC && !is_muldiv && !mem_re && !mem_we && !is_ecall && !is_ebreak && !illegal) begin
            rf_we = reg_we;
            if (is_jal || is_jalr) wb_data = pc_q + 64'd4;
            else if (is_csr)       wb_data = csr_rdata;
            else                   wb_data = alu_res;
        end else if (state_q == ST_MULDIV && md_rsp_valid) begin
            rf_we   = reg_we;
            wb_data = md_res;
        end else if (state_q == ST_MEM && dmem_valid_i && mem_re) begin
            rf_we   = reg_we;
            wb_data = lsu_load_data;
        end
    end

    // Main FSM — faulting instructions do NOT retire (do not increment minstret)
    assign instr_ret = (state_q == ST_EXEC && !take_trap && !is_muldiv && !mem_re && !mem_we) ||
                       (state_q == ST_MULDIV && md_rsp_valid) ||
                       (state_q == ST_MEM && dmem_valid_i);

    logic [XLEN-1:0] next_pc;
    always_comb begin
        next_pc = pc_q + 64'd4;
        if (is_jal)                        next_pc = pc_q + imm;
        else if (is_jalr)                  next_pc = (rs1_val + imm) & ~64'd1;
        else if (is_branch && br_taken)    next_pc = pc_q + imm;
        else if (is_mret)                  next_pc = mepc;
        else if (take_trap)                next_pc = mtvec;
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            state_q <= ST_FETCH;
            pc_q    <= RESET_ADDR;
            instr_q <= '0;
        end else begin
            unique case (state_q)
                ST_FETCH: if (if_valid_i) begin
                    instr_q <= if_rdata_i;
                    state_q <= ST_EXEC;
                end
                ST_EXEC: begin
                    if (is_ecall || is_ebreak) begin
                        state_q <= ST_HALT;
                    end else if (take_trap) begin
                        pc_q    <= mtvec;
                        state_q <= ST_FETCH;
                    end else if (is_muldiv && md_req_ready) begin
                        state_q <= ST_MULDIV;
                    end else if (mem_re || mem_we) begin
                        state_q <= ST_MEM;
                    end else if (seq_exec_ok && if_valid_i) begin
                        pc_q    <= pc_q + 64'd4;
                        instr_q <= if_rdata_i;
                        state_q <= ST_EXEC;
                    end else begin
                        pc_q    <= next_pc;
                        state_q <= ST_FETCH;
                    end
                end
                ST_MULDIV: if (md_rsp_valid) begin
                    pc_q    <= pc_q + 64'd4;
                    state_q <= ST_FETCH;
                end
                ST_MEM: if (dmem_valid_i || !pmp_allow) begin
                    pc_q    <= pc_q + 64'd4;
                    state_q <= ST_FETCH;
                end
                ST_HALT: state_q <= ST_HALT;
                default: state_q <= ST_FETCH;
            endcase
        end
    end

    // Suppress benign unused flags from decode/alu during bring-up
    logic _unused_ok;
    assign _unused_ok = &{1'b0, is_lui};

endmodule : ar_core_tile
