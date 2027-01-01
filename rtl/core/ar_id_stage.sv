`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — RV64I/M Instruction Decoder & Immediate Generator

module ar_id_stage
    import ar_tile_pkg::*;
(
    input  logic [ILEN-1:0]  instr_i,
    output logic [4:0]       rs1_o,
    output logic [4:0]       rs2_o,
    output logic [4:0]       rd_o,
    output logic [XLEN-1:0]  imm_o,
    output alu_op_e          alu_op_o,
    output br_op_e           br_op_o,
    output mem_size_e        mem_size_o,
    output logic             mem_unsigned_o,
    output logic             is_word_o,
    output logic             use_imm_o,
    output logic             reg_we_o,
    output logic             mem_re_o,
    output logic             mem_we_o,
    output logic             is_branch_o,
    output logic             is_jal_o,
    output logic             is_jalr_o,
    output logic             is_auipc_o,
    output logic             is_lui_o,
    output logic             is_muldiv_o,
    output logic             is_csr_o,
    output logic             is_ecall_o,
    output logic             is_ebreak_o,
    output logic             is_mret_o,
    output logic             is_fencei_o,
    output logic             illegal_o
);

    logic [6:0] opcode, funct7;
    logic [2:0] funct3;

    assign opcode = instr_i[6:0];
    assign rd_o   = instr_i[11:7];
    assign funct3 = instr_i[14:12];
    assign rs1_o  = instr_i[19:15];
    assign rs2_o  = instr_i[24:20];
    assign funct7 = instr_i[31:25];

    always_comb begin
        imm_o          = '0;
        alu_op_o       = ALU_ADD;
        br_op_o        = BR_EQ;
        mem_size_o     = MEM_DWORD;
        mem_unsigned_o = 1'b0;
        is_word_o      = 1'b0;
        use_imm_o      = 1'b0;
        reg_we_o       = 1'b0;
        mem_re_o       = 1'b0;
        mem_we_o       = 1'b0;
        is_branch_o    = 1'b0;
        is_jal_o       = 1'b0;
        is_jalr_o      = 1'b0;
        is_auipc_o     = 1'b0;
        is_lui_o       = 1'b0;
        is_muldiv_o    = 1'b0;
        is_csr_o       = 1'b0;
        is_ecall_o     = 1'b0;
        is_ebreak_o    = 1'b0;
        is_mret_o      = 1'b0;
        is_fencei_o    = 1'b0;
        illegal_o      = 1'b0;

        unique case (opcode)
            OPC_LUI: begin
                imm_o     = {{32{instr_i[31]}}, instr_i[31:12], 12'b0};
                alu_op_o  = ALU_PASS_B;
                use_imm_o = 1'b1;
                reg_we_o  = 1'b1;
                is_lui_o  = 1'b1;
            end
            OPC_AUIPC: begin
                imm_o      = {{32{instr_i[31]}}, instr_i[31:12], 12'b0};
                alu_op_o   = ALU_ADD;
                use_imm_o  = 1'b1;
                reg_we_o   = 1'b1;
                is_auipc_o = 1'b1;
            end
            OPC_JAL: begin
                imm_o    = {{43{instr_i[31]}}, instr_i[31], instr_i[19:12],
                            instr_i[20], instr_i[30:21], 1'b0};
                reg_we_o = 1'b1;
                is_jal_o = 1'b1;
            end
            OPC_JALR: begin
                imm_o     = {{52{instr_i[31]}}, instr_i[31:20]};
                use_imm_o = 1'b1;
                reg_we_o  = 1'b1;
                is_jalr_o = 1'b1;
                if (funct3 != 3'b000) illegal_o = 1'b1;
            end
            OPC_BRANCH: begin
                imm_o       = {{51{instr_i[31]}}, instr_i[31], instr_i[7],
                               instr_i[30:25], instr_i[11:8], 1'b0};
                br_op_o     = br_op_e'(funct3);
                is_branch_o = 1'b1;
                if (funct3 == 3'b010 || funct3 == 3'b011) illegal_o = 1'b1;
            end
            OPC_LOAD: begin
                imm_o          = {{52{instr_i[31]}}, instr_i[31:20]};
                mem_size_o     = mem_size_e'(funct3[1:0]);
                mem_unsigned_o = funct3[2];
                use_imm_o      = 1'b1;
                mem_re_o       = 1'b1;
                reg_we_o       = 1'b1;
                if (funct3 == 3'b111) illegal_o = 1'b1;
            end
            OPC_STORE: begin
                imm_o      = {{52{instr_i[31]}}, instr_i[31:25], instr_i[11:7]};
                mem_size_o = mem_size_e'(funct3[1:0]);
                use_imm_o  = 1'b1;
                mem_we_o   = 1'b1;
                if (funct3[2]) illegal_o = 1'b1;
            end
            OPC_OP_IMM, OPC_OP_IMM_32: begin
                imm_o     = {{52{instr_i[31]}}, instr_i[31:20]};
                is_word_o = (opcode == OPC_OP_IMM_32);
                use_imm_o = 1'b1;
                reg_we_o  = 1'b1;
                unique case (funct3)
                    3'b000: alu_op_o = ALU_ADD;
                    3'b010: alu_op_o = ALU_SLT;
                    3'b011: alu_op_o = ALU_SLTU;
                    3'b100: alu_op_o = ALU_XOR;
                    3'b110: alu_op_o = ALU_OR;
                    3'b111: alu_op_o = ALU_AND;
                    3'b001: begin
                        alu_op_o = ALU_SLL;
                        if (is_word_o ? (funct7 != 7'b0000000) : (instr_i[31:26] != 6'b000000))
                            illegal_o = 1'b1;
                    end
                    3'b101: begin
                        alu_op_o = instr_i[30] ? ALU_SRA : ALU_SRL;
                        if (is_word_o ? (funct7 != 7'b0000000 && funct7 != 7'b0100000)
                                      : (instr_i[31:26] != 6'b000000 && instr_i[31:26] != 6'b010000))
                            illegal_o = 1'b1;
                    end
                    default: illegal_o = 1'b1;
                endcase
            end
            OPC_OP, OPC_OP_32: begin
                is_word_o = (opcode == OPC_OP_32);
                reg_we_o  = 1'b1;
                if (funct7 == 7'b0000001) begin
                    is_muldiv_o = 1'b1;
                    unique case (funct3)
                        3'b000: alu_op_o = ALU_MUL;
                        3'b001: begin alu_op_o = ALU_MULH;   if (is_word_o) illegal_o = 1'b1; end
                        3'b010: begin alu_op_o = ALU_MULHSU; if (is_word_o) illegal_o = 1'b1; end
                        3'b011: begin alu_op_o = ALU_MULHU;  if (is_word_o) illegal_o = 1'b1; end
                        3'b100: alu_op_o = ALU_DIV;
                        3'b101: alu_op_o = ALU_DIVU;
                        3'b110: alu_op_o = ALU_REM;
                        3'b111: alu_op_o = ALU_REMU;
                        default: illegal_o = 1'b1;
                    endcase
                end else if (funct7 == 7'b0000000 || funct7 == 7'b0100000) begin
                    unique case (funct3)
                        3'b000: alu_op_o = funct7[5] ? ALU_SUB : ALU_ADD;
                        3'b001: begin alu_op_o = ALU_SLL; if (funct7[5]) illegal_o = 1'b1; end
                        3'b010: begin alu_op_o = ALU_SLT; if (funct7[5]) illegal_o = 1'b1; end
                        3'b011: begin alu_op_o = ALU_SLTU; if (funct7[5]) illegal_o = 1'b1; end
                        3'b100: begin alu_op_o = ALU_XOR; if (funct7[5]) illegal_o = 1'b1; end
                        3'b101: alu_op_o = funct7[5] ? ALU_SRA : ALU_SRL;
                        3'b110: begin alu_op_o = ALU_OR; if (funct7[5]) illegal_o = 1'b1; end
                        3'b111: begin alu_op_o = ALU_AND; if (funct7[5]) illegal_o = 1'b1; end
                        default: illegal_o = 1'b1;
                    endcase
                end else begin
                    illegal_o = 1'b1;
                end
            end
            OPC_MISC_MEM: begin
                if (funct3 == 3'b001) is_fencei_o = 1'b1; // FENCE.I -> flush L1 I-Cache
                else if (funct3 != 3'b000) illegal_o = 1'b1;
            end
            OPC_SYSTEM: begin
                if (funct3 != 3'b000) begin
                    is_csr_o = 1'b1;
                    reg_we_o = 1'b1;
                end else if (instr_i[31:20] == 12'h000) begin
                    is_ecall_o = 1'b1;
                end else if (instr_i[31:20] == 12'h001) begin
                    is_ebreak_o = 1'b1;
                end else if (instr_i[31:20] == 12'h302) begin
                    is_mret_o = 1'b1;
                end else begin
                    illegal_o = 1'b1;
                end
            end
            default: illegal_o = 1'b1;
        endcase
    end

endmodule : ar_id_stage
