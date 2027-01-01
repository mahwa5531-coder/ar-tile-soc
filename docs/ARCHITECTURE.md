# AR-Tile v1.0 — Complete Modular Architecture (Horizontal × Vertical)

This document freezes the **exact module tree, boundaries, and vertical depth** of `AR-Tile` before the 5 parallel engineering tracks begin writing RTL.

---

## 1. Visual Architecture (Horizontal × Vertical)

```mermaid
flowchart TB
    TOP["soc_top.sv (Horizontal N-Core Integration)"]

    subgraph H1["1. Core Tile (x N) — rtl/core/"]
        CT["ar_core_tile.sv"]
        FE["Fetch & PC (ar_if_stage.sv)"]
        DEC["Decode + ImmGen (ar_id_stage.sv)"]
        RF["RegFile 32x64 (ar_regfile.sv)"]
        ALU["ALU + MulDiv (ar_alu.sv, ar_muldiv.sv)"]
        BRU["Branch Unit (ar_bru.sv)"]
        LSU["Load/Store Unit (ar_lsu.sv)"]
        CSR["CSR + Traps + Perf (ar_csr.sv)"]
        PMP["PMP Isolation (ar_pmp.sv)"]
        HAZ["Hazard / Forwarding (ar_hazard.sv)"]
        CT --> FE & DEC & RF & ALU & BRU & LSU & CSR & PMP & HAZ
    end

    subgraph H2["2. Memory & Caches — rtl/mem/"]
        L1I["L1-I Cache (ar_icache.sv)"]
        L1D["L1-D Cache (ar_dcache.sv)"]
        L2["Shared L2 Cache (ar_l2_cache.sv)"]
        SRAM["Scratchpad / Sim SRAM (ar_sram.sv)"]
    end

    subgraph H3["3. Uncore Fabric — rtl/uncore/"]
        XBAR["Coherent Crossbar (ar_xbar.sv)"]
        ARB["Round-Robin Arbiter (ar_arb.sv)"]
        CLINT["CLINT Timer/IPI (ar_clint.sv)"]
        PLIC["PLIC IRQ Router (ar_plic.sv)"]
        UART["UART 16550 (ar_uart.sv)"]
        ROM["Boot ROM (ar_bootrom.sv)"]
        XBAR --> ARB
    end

    subgraph H4["4. Agent Offloads — rtl/accel/"]
        AQ["Cmd Queue / MMIO Wrapper (ar_accel_top.sv)"]
        CRC["CRC32C Engine (ar_crc32c.sv)"]
        DMA["DMA Copy / Zero (ar_dma.sv)"]
        SHA["SHA-256 Engine (ar_sha256.sv)"]
        AQ --> CRC & DMA & SHA
    end

    TOP --> CT
    TOP --> L2
    TOP --> XBAR
    TOP --> AQ
    CT <--> L1I & L1D
    L1I & L1D <--> XBAR
    XBAR <--> L2 & SRAM & CLINT & PLIC & UART & ROM & AQ
```

---

## 2. Horizontal Decomposition (What Scales Side-by-Side)

| Horizontal Domain | Directory | Owner | Scales By |
| :--- | :--- | :--- | :--- |
| **Contracts** | `rtl/pkg/` | Architect (Frozen) | Shared types, opcodes, memory map |
| **Compute Tiles** | `rtl/core/` | Agent 1 | Instantiated `N` times (`1 → 2 → 4 → 8+`) |
| **Memory Hierarchy** | `rtl/mem/` | Agent 2 | Parameterized size, ways, `64 B` line |
| **Uncore & I/O** | `rtl/uncore/` + `rtl/top/` | Agent 2 | Parameterized slave/master ports |
| **Agent Offloads** | `rtl/accel/` | Agent 5 | Plug-in engines on unified `accel_cmd_t` |
| **Verification** | `tb/` | Agent 3 | Per-module unit → formal → full-SoC |
| **Software / Bench** | `sw/` | Agent 4 | Boot ROM → ISA tests → CoreMark / agent kernels |
| **Synthesis / PPA** | `synth/` | Agent 5 | Per-module & top-level Yosys gate/timing |

---

## 3. Vertical Depth Decomposition (Exact Leaf Modules)

Every module has **one job**, **clean `valid/ready` boundaries**, and **no hidden global state**.

### A. `rtl/core/` (Agent 1)
1. `ar_core_tile.sv` — Top wrapper tying pipeline stages, CSRs, PMP, and I/D bus ports together.
2. `ar_if_stage.sv` — PC generation, redirect mux, instruction fetch request/response buffer.
3. `ar_id_stage.sv` — `RV64IMAC` instruction decoder + immediate generator + control struct output.
4. `ar_regfile.sv` — `32 × 64-bit` register file (2 read, 1 write; `x0` hardwired to `0`).
5. `ar_alu.sv` — Single-cycle 64-bit & 32-bit (`*W`) integer ALU (`ADD/SUB/SHIFT/LOGIC/SLT`).
6. `ar_muldiv.sv` — Multi-cycle `M` extension (multiply/divide/remainder, backpressured via `valid/ready`).
7. `ar_bru.sv` — Branch condition evaluator (`EQ/NE/LT/GE/LTU/GEU`) + jump target calc.
8. `ar_lsu.sv` — Load/store alignment, byte-enable (`wstrb`), sign/zero extension, `LR/SC`/AMO hook.
9. `ar_hazard.sv` — Forwarding mux selectors, load-use stall, and flush/redirect logic.
10. `ar_csr.sv` — `M`/`S`/`U` CSRs, trap/exception entry, `MRET`/`SRET`, `mcycle`/`minstret` perf counters.
11. `ar_pmp.sv` — Hardware Physical Memory Protection checker (16 regions, `TOR/NA4/NAPOT`, per-agent isolation).

### B. `rtl/mem/` (Agent 2)
1. `ar_sram.sv` — Parameterized synchronous single/dual-port SRAM macro wrapper (synthesis-clean).
2. `ar_icache.sv` — Direct-mapped / N-way `64 B` line I-Cache with `valid/ready` refill.
3. `ar_dcache.sv` — N-way `64 B` line D-Cache with write-back/invalidate and atomic passthrough.
4. `ar_l2_cache.sv` — Shared inclusive/non-inclusive L2 bank for multicore scaling.

### C. `rtl/uncore/` + `rtl/top/` (Agent 2)
1. `ar_arb.sv` — Fair round-robin arbiter (formally provable: no starvation, no deadlock).
2. `ar_xbar.sv` — Address-decoded `valid/ready` crossbar routing `N` masters to frozen memory map slaves.
3. `ar_clint.sv` — Standard `mtime`, `mtimecmp`, and per-hart software interrupt (`msip`).
4. `ar_plic.sv` — External interrupt priority & claim/complete router (up to 32 IRQ sources).
5. `ar_uart.sv` — Lightweight 16550-compatible TX/RX console peripheral for headless simulation output.
6. `ar_bootrom.sv` — Synthesizable read-only boot ROM mapped at `0x00_0000_1000`.
7. `soc_top.sv` — Parameterized `N`-core SoC top level (`rtl/top/soc_top.sv`).

### D. `rtl/accel/` (Agent 5)
1. `ar_accel_top.sv` — Unified MMIO register front-end (`0x00_2000_0000`) + `accel_cmd_t`/`accel_rsp_t` dispatcher.
2. `ar_crc32c.sv` — Streaming Castagnoli `CRC32C` engine (beats software by orders of magnitude).
3. `ar_dma.sv` — Burst `DMA_COPY` and secure `DMA_ZERO` engine for instant agent sandbox spin-up/wipe.
4. `ar_sha256.sv` — Hardware `SHA-256` compression pipeline (TLS / auth / integrity offload).

### E. `tb/`, `sw/`, `synth/` (Agents 3, 4, 5)
- `tb/unit/` — Directed + randomized `cocotb` / Verilator tests per leaf module (`alu`, `pmp`, `arb`, `crc32c`, `dma`, `sha256`).
- `tb/formal/` — `yosys-smtbmc` + `Z3`/`Boolector` formal proofs (`ar_arb`, `ar_pmp`, `valid/ready` stability).
- `tb/soc/` — Full-chip Verilator C++ harness with simulated `DRAM` + UART console capture + benchmark timer.
- `sw/` — `boot.S`, `link.ld`, minimal C runtime, ISA tests, CoreMark, and **agent kernels** (`crc32c`, `sha256`, `memcpy/zero`, KV lookup).
- `synth/` — `synth_module.ys` (per-leaf gate count & stat) + `synth_soc.ys` (tile/top PPA baseline report).

---

## 4. Strict Engineering Rules (Prevent Spaghetti & Bugs)
1. **One module = one file**, matching exact module name (`ar_alu.sv` defines `module ar_alu`).
2. **Strict `valid/ready` protocol:** `valid` never depends combinationally on `ready`.
3. **Verilator clean:** Every module must pass `verilator --lint-only -Wall -sv` before integration.
4. **Formal-ready critical blocks:** `ar_arb`, `ar_pmp`, and `ar_xbar` handshake logic must pass `yosys-smtbmc` (`Z3`) proofs.
5. **Measure before optimizing:** Every optimization commit logs **cycles**, **Yosys cell/FF count**, and **longest path** before vs. after.

---

## 5. Build & Verify Order (Dependency DAG)
1. **Wave 1 (100% Parallel — zero cross-dependencies):**
   - `ar_alu`, `ar_regfile`, `ar_bru`, `ar_pmp` (Agent 1)
   - `ar_sram`, `ar_arb`, `ar_uart`, `ar_clint` (Agent 2)
   - `tb/unit/` harness template + formal harness (Agent 3)
   - `sw/` linker script, `boot.S`, C runtime, reference C CRC32C/SHA-256 (Agent 4)
   - `ar_crc32c` + `synth/synth_module.ys` (Agent 5)
2. **Wave 2 (Assemble Subsystems):**
   - `ar_id_stage`, `ar_if_stage`, `ar_lsu`, `ar_csr`, `ar_hazard`, `ar_muldiv`, `ar_core_tile` (Agent 1)
   - `ar_icache`, `ar_dcache`, `ar_xbar`, `ar_plic`, `ar_bootrom`, `soc_top.sv` (Agent 2)
   - `ar_dma`, `ar_sha256`, `ar_accel_top` (Agent 5)
3. **Wave 3 (Full Verification, Benchmarks & Scaling):**
   - Full-SoC Verilator simulation, ISA tests, PMP isolation proofs, `CRC/DMA/SHA` hardware-vs-software speedup numbers, `1 → 2 → 4` core scaling report.
