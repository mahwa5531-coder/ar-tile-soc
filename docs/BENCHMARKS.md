# AR-Tile v1.0 — Verified Benchmarks & Gate Summary

All numbers below were measured directly on WSL Ubuntu using:
- **Verilator** `5.032`
- **Yosys** `0.52` (`yosys-abc`)
- **Icarus Verilog** `12.0` + **cocotb** `2.1.0`
- **riscv64-unknown-elf-gcc** `14.2.0` (`-march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -O2`)

---

## 1. Lint & Unit Verification Results

| Check | Scope | Result | Measured |
| :--- | :--- | :--- | :--- |
| **Verilator `-Wall -sv` lint** | All RTL modules + `ar_tile_pkg.sv` | **PASS** | `0.485 s`, 0 errors |
| **`ar_crc32c` cocotb** | Standard vector `0xE3069283` + 7 random lengths (`0..255 B`) | **PASS** | `0.12 s` |
| **`ar_arb` cocotb** | 4-way one-hot round-robin fairness `[1, 2, 4, 8, 1, 2, 4, 8]` | **PASS** | `0.01 s` |
| **`ar_sha256` cocotb** | FIPS 180-4 (`""`, `"abc"`, multi-block NIST, AR-Tile payload) | **PASS** | `0.06 s` |

---

## 2. Yosys Generic Gate Synthesis (`0.52`)

| Module | Cells / Gates | Details |
| :--- | :--- | :--- |
| **`ar_crc32c`** (1 byte/cycle streaming) | **271 cells** | `32` DFF, `97` NAND, `85` XOR, `35` NOT, `13` OR, `7` AND, `2` MUX (`0.13 s`, `16.27 MB` peak) |
| **`ar_dma`** (64-bit burst copy/zero) | **1,755 AIG primitives** | `906` AND, `849` NOT (pre-final gate mapping) |

---

## 3. Live SoC Benchmarks (Verilator C++ Execution)

### Single-Core Offload Proof (`sw/bench_crc.c` — IEEE Castagnoli `CRC32C` on `"123456789"`)
| Path | Digest | Cycles | Speedup |
| :--- | :--- | :--- | :--- |
| Software (`RV64IM`) | `0xE3069283` | `1,122` | `1.0×` |
| Hardware (`ar_crc32c` MMIO) | `0xE3069283` | `109` | **`10×` faster** |

### Bulk Throughput Proof (`make sim-bulk` — `sw/bench_bulk.c`, with 2-Stage IF/EX Overlap)
| Workload | Before (FSM) SW | After (Overlap) SW | After HW1 | After HW8 | HW8 Speedup vs SW | Match |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`CRC32C` `64 B`** | `7,889` | **`4,551`** (`1.73×`) | `588` | **`128`** | **`35×` faster** | OK |
| **`CRC32C` `1,024 B`** | `125,969` | **`72,711`** (`1.73×`) | `9,228` | **`1,808`** | **`40×` faster** | OK |
| **`CRC32C` `4,096 B`** | `503,825` | **`290,823`** (`1.73×`) | `36,876` | **`7,184`** (`1.75 cyc/B`) | **`40×` faster** | OK |
| **`SHA-256` `256 B` (4 blocks)** | `41,655` | **`23,239`** (`1.79×`) | — | **`1,803`** | **`12×` faster** | OK |

*(Total `bench_bulk.c` simulation dropped from **`798,030` → `486,385` cycles** (`1.64×` overall speedup) from an 11-line IF/EX fetch-execute overlap in `ar_core_tile.sv`.)*

### Official Upstream EEMBC CoreMark (`sw/coremark_port/`, unmodified `eembc/coremark`)
| Metric | Value |
| :--- | :--- |
| **Compiler / Flags** | `riscv64-unknown-elf-gcc 14.2.0` (`-march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -O2`) |
| **Total ticks (`mcycle`, 1 iter)** | **`554,175`** |
| **Official `CoreMark/MHz`** | **`1.80 CoreMark/MHz`** (`1,000,000 / 554,175`) |
| **Golden CRCs** | `seedcrc=0xe9f5`, `crclist=0xe714`, `crcmatrix=0x1fd7`, `crcstate=0x8e3a`, `crcfinal=0xe714` (**5/5 EXACT MATCH**) |

*Public reference comparison:* `PicoRV32 (RV32I)` `~0.96` · **`AR-Tile v1.0 (RV64IM)` `1.80`** · `PicoRV32 (RV32IM)` `~2.28` · `Ibex (small)` `~2.47` · `Ibex (maxperf)` `~3.13` · `CVA6 (single-issue)` `3.09–4.13` CoreMark/MHz.

### Core Efficiency Proof (`make sim-cpu` — `sw/bench_cpu.c`, 2,000 iters)
| Metric | Measured Value |
| :--- | :--- |
| **Instructions Retired (`minstret`)** | `56,125` |
| **Total Cycles (`mcycle`)** | `71,300` |
| **CPI** | **`1.27`** |
| **IPC** | **`0.78`** |

### 4-Core Parallel Boot & Shared-Bus Proof (`sw/bench_multicore.c`)
| Metric | Result |
| :--- | :--- |
| **HART 0 – 3 CRC32C (`"123456789"`)** | `0xE3069283` on all 4 harts, **`1,133` cycles each** (perfect `ar_arb` fairness, zero starvation) |
| **HW `SHA-256("abc")`** | `BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD` (**PASS**, **`153` cycles**) |
| **Total 4-core sim runtime** | `7,511` cycles, clean halt `halted_mask=0xf` |

---

## 4. Honest v1.0 Scope vs. v2.0 Silicon Roadmap

**Completed in v1.0:**
- Frozen `RV64IMAC` architecture spec, memory map, and `valid/ready` bus contract
- 17 clean single-responsibility SystemVerilog modules (core, memory, uncore, agent offloads, 4-core `soc_top.sv`)
- Working bare-metal C firmware executing live across 4 concurrent harts with measured `CRC32C` & `SHA-256` offloads
- Automated headless Verilator, cocotb, and Yosys scripts

**Required Next for Tapeout-Grade v2.0:**
1. Convert `ar_core_tile.sv` FSM into a pipelined core with forwarding + L1-I/L1-D/L2 cache wiring (`ar_icache`, `ar_dcache`, `ar_l2_cache`)
2. Wire full `pmpcfg`/`pmpaddr` CSR storage + `Sv39` MMU page-table walker for Linux + cross-tenant isolation tests
3. Add `yosys-smtbmc` (`Z3`/`Boolector`) formal proofs for `ar_arb`, `ar_pmp`, and handshake stability
4. Run full OpenLane / LibreLane RTL-to-GDSII flow on Sky130 / GF180 / IHP open PDKs for physical area, power, and timing signoff
