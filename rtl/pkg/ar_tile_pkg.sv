`timescale 1ns/1ps
// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Frozen Architectural Types, ISA Constants & Bus Contracts
// Gate 1 Contract: Do NOT break port/struct compatibility without bumping spec.

package ar_tile_pkg;

    // -------------------------------------------------------------------------
    // Core Architectural Parameters (Defaults for RV64 Agent-Runtime Tile)
    // -------------------------------------------------------------------------
    parameter int unsigned XLEN             = 64;
    parameter int unsigned ILEN             = 32;
    parameter int unsigned PADDR_W          = 40;   // 1 TB physical space (sim)
    parameter int unsigned VADDR_W          = 39;   // Sv39 virtual addressing
    parameter int unsigned CACHE_LINE_BYTES = 64;
    parameter int unsigned CACHE_LINE_BITS  = CACHE_LINE_BYTES * 8;
    parameter int unsigned PMP_REGIONS      = 16;
    parameter int unsigned NUM_CORES_MAX    = 16;
    parameter int unsigned HART_ID_W        = 4;

    // -------------------------------------------------------------------------
    // Privilege Modes (RISC-V Standard)
    // -------------------------------------------------------------------------
    typedef enum logic [1:0] {
        PRIV_U = 2'b00,
        PRIV_S = 2'b01,
        PRIV_M = 2'b11
    } priv_mode_e;

    // -------------------------------------------------------------------------
    // Major Opcodes (RV64IMAC + Zicsr + Zifencei)
    // -------------------------------------------------------------------------
    typedef enum logic [6:0] {
        OPC_LOAD      = 7'b0000011,
        OPC_MISC_MEM  = 7'b0001111, // FENCE / FENCE.I
        OPC_OP_IMM    = 7'b0010011,
        OPC_AUIPC     = 7'b0010111,
        OPC_OP_IMM_32 = 7'b0011011,
        OPC_STORE     = 7'b0100011,
        OPC_AMO       = 7'b0101111, // LR/SC & Atomic Memory Ops
        OPC_OP        = 7'b0110011,
        OPC_LUI       = 7'b0110111,
        OPC_OP_32     = 7'b0111011,
        OPC_BRANCH    = 7'b1100011,
        OPC_JALR      = 7'b1100111,
        OPC_JAL       = 7'b1101111,
        OPC_SYSTEM    = 7'b1110011  // ECALL / EBREAK / CSR / xRET / WFI
    } opcode_e;

    // -------------------------------------------------------------------------
    // ALU Operations
    // -------------------------------------------------------------------------
    typedef enum logic [4:0] {
        ALU_ADD, ALU_SUB,
        ALU_SLL, ALU_SRL, ALU_SRA,
        ALU_SLT, ALU_SLTU,
        ALU_XOR, ALU_OR, ALU_AND,
        ALU_MUL, ALU_MULH, ALU_MULHSU, ALU_MULHU,
        ALU_DIV, ALU_DIVU, ALU_REM, ALU_REMU,
        ALU_PASS_B
    } alu_op_e;

    // -------------------------------------------------------------------------
    // Branch Comparison Types
    // -------------------------------------------------------------------------
    typedef enum logic [2:0] {
        BR_EQ  = 3'b000,
        BR_NE  = 3'b001,
        BR_LT  = 3'b100,
        BR_GE  = 3'b101,
        BR_LTU = 3'b110,
        BR_GEU = 3'b111
    } br_op_e;

    // -------------------------------------------------------------------------
    // Memory Access Width
    // -------------------------------------------------------------------------
    typedef enum logic [1:0] {
        MEM_BYTE  = 2'b00,
        MEM_HALF  = 2'b01,
        MEM_WORD  = 2'b10,
        MEM_DWORD = 2'b11
    } mem_size_e;

    // -------------------------------------------------------------------------
    // Core CSR Addresses (Machine / Supervisor / Perf Counters)
    // -------------------------------------------------------------------------
    localparam logic [11:0] CSR_MSTATUS   = 12'h300;
    localparam logic [11:0] CSR_MISA      = 12'h301;
    localparam logic [11:0] CSR_MEDELEG   = 12'h302;
    localparam logic [11:0] CSR_MIDELEG   = 12'h303;
    localparam logic [11:0] CSR_MIE       = 12'h304;
    localparam logic [11:0] CSR_MTVEC     = 12'h305;
    localparam logic [11:0] CSR_MSCRATCH  = 12'h340;
    localparam logic [11:0] CSR_MEPC      = 12'h341;
    localparam logic [11:0] CSR_MCAUSE    = 12'h342;
    localparam logic [11:0] CSR_MTVAL     = 12'h343;
    localparam logic [11:0] CSR_MIP       = 12'h344;
    localparam logic [11:0] CSR_PMPCFG0   = 12'h3A0;
    localparam logic [11:0] CSR_PMPCFG2   = 12'h3A2;
    localparam logic [11:0] CSR_PMPADDR0  = 12'h3B0;
    localparam logic [11:0] CSR_SATP      = 12'h180;
    localparam logic [11:0] CSR_MCYCLE    = 12'hB00;
    localparam logic [11:0] CSR_MINSTRET  = 12'hB02;
    localparam logic [11:0] CSR_MVENDORID = 12'hF11;
    localparam logic [11:0] CSR_MARCHID   = 12'hF12;
    localparam logic [11:0] CSR_MIMPID    = 12'hF13;
    localparam logic [11:0] CSR_MHARTID   = 12'hF14;

    // -------------------------------------------------------------------------
    // SoC Memory Map (Frozen v1.0)
    // -------------------------------------------------------------------------
    localparam logic [PADDR_W-1:0] ADDR_BOOTROM_BASE = 40'h00_0000_1000;
    localparam logic [PADDR_W-1:0] ADDR_CLINT_BASE   = 40'h00_0200_0000;
    localparam logic [PADDR_W-1:0] ADDR_PLIC_BASE    = 40'h00_0C00_0000;
    localparam logic [PADDR_W-1:0] ADDR_UART_BASE    = 40'h00_1000_0000;
    localparam logic [PADDR_W-1:0] ADDR_ACCEL_BASE   = 40'h00_2000_0000;
    localparam logic [PADDR_W-1:0] ADDR_DRAM_BASE    = 40'h00_8000_0000;

    // -------------------------------------------------------------------------
    // Simple Valid/Ready Memory Bus Contract (Core <-> L1/Uncore/SimRAM)
    // -------------------------------------------------------------------------
    typedef struct packed {
        logic [PADDR_W-1:0]    addr;
        logic [XLEN-1:0]       wdata;
        logic [(XLEN/8)-1:0]   wstrb;
        logic                  we;
        mem_size_e             size;
        logic [HART_ID_W-1:0]  hart_id;
    } mem_req_t;

    typedef struct packed {
        logic [XLEN-1:0]       rdata;
        logic                  err;      // Bus fault / PMP violation
        logic [HART_ID_W-1:0]  hart_id;
    } mem_rsp_t;

    // -------------------------------------------------------------------------
    // Unified Agent Offload Accelerator Command Contract
    // -------------------------------------------------------------------------
    typedef enum logic [3:0] {
        ACCEL_NOP      = 4'h0,
        ACCEL_CRC32C   = 4'h1,  // v1.0: Network / storage integrity checksum
        ACCEL_SHA256   = 4'h2,  // v1.0: TLS / agent auth / signing
        ACCEL_DMA_COPY = 4'h3,  // v1.0: Fast bulk I/O copy
        ACCEL_DMA_ZERO = 4'h4,  // v1.0: Fast secure sandbox memory wipe
        ACCEL_AES_GCM  = 4'h5,  // v1.1 roadmap
        ACCEL_JSON_SCN = 4'h6   // v1.1 roadmap
    } accel_op_e;

    typedef struct packed {
        accel_op_e             op;
        logic [PADDR_W-1:0]    src_addr;
        logic [PADDR_W-1:0]    dst_addr;
        logic [31:0]           len_bytes;
        logic [31:0]           seed;     // Initial CRC/key-slot/flags
        logic [HART_ID_W-1:0]  tag;      // Owning agent hart
    } accel_cmd_t;

    typedef struct packed {
        logic [XLEN-1:0]       result;   // Digest/CRC/bytes-processed
        logic                  err;
        logic [HART_ID_W-1:0]  tag;
    } accel_rsp_t;

endpackage : ar_tile_pkg
