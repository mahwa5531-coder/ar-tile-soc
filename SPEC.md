# Agent-Runtime Server SoC — Stage 1 Architecture Spec (`v1.0`)

**Product:** Lean, open-source, 64-bit RISC-V (`RV64`) multicore **Cloud Agent-Runtime Server Compute Tile**  
**Codename:** `AR-Tile` (Agent-Runtime Tile)  
**Core Thesis:** Cloud AI agents need millions of tiny, isolated, fast-booting runtimes ("agent bodies"). Existing x86/general-purpose CPUs waste area and power on legacy baggage while burning cycles on TLS, hashing, JSON parsing, and data movement. `AR-Tile` wins on **agents-per-watt**, **predictable tail latency**, and **hardware-enforced multi-tenant isolation**.  
**Scope:** 100% virtual, production-grade RTL + verification + benchmarking + Yosys gate synthesis (ready for open-PDK P&R). Physical manufacturing is out of scope.

---

## 1. Strategic Approach (Avoid Reinventing the Wheel)
- **Core Baseline:** **CVA6 (`RV64GC`)** or our clean modular RTL tile — *benchmarked head-to-head against stock baseline*.
- **Where Our Real Value / IP Lives (What We Innovate):**
  1. **Hardware multi-tenant agent isolation** (strict PMP + MMU + fast sandbox context switching)
  2. **Coherent multicore scaling** (parameterized `1 → 2 → 4 → 8+` core tile fabric)
  3. **Tightly coupled Agent Offload Accelerators** (offloading the hot glue every cloud agent spams)

---

## 2. Full System Specs (v1.0 Target)

### A. Processor Subsystem (Per Core Tile)
| Spec | Value | Why |
| :--- | :--- | :--- |
| **ISA** | `RV64IMAC` + `Zicsr` + `Zifencei` (roadmap: `Zba/Zbb`, `V`) | 64-bit Linux/container/agent standard, zero licensing fees |
| **Core Count** | Parameterized `N` (`1`, `2`, `4`, `8+`) | Verify 1 cleanly → scale horizontally without rewriting |
| **Privilege & Isolation** | `M` / `S` / `U` + **Sv39 MMU** + **16 PMP regions** | Hardware-enforced memory walls between concurrent agents |
| **Pipeline** | Clean in-order (CVA6 6-stage class / 5-stage lean) | High perf-per-watt & predictable tail latency |
| **FPU** | Optional (`F/D` parameter) | Enable for full `RV64GC` Linux compatibility; disable for leanest agent node |
| **Target Clock (Virtual)** | Characterized via Yosys critical path (open-node timing reference) | Real measured bottlenecks, not guessed MHz |

### B. Memory, RAM & Cache Hierarchy
| Layer | Spec (v1.0 Parameterized) | Why |
| :--- | :--- | :--- |
| **L1 Instruction Cache** | `16 KB – 32 KB`, 4-way, `64 B` line | Fits hot agent runtime loops |
| **L1 Data Cache** | `16 KB – 32 KB`, 4-way, `64 B` line | Single-digit-cycle agent state access |
| **Private/Shared L2 Cache** | `128 KB – 512 KB`, 8-way, `64 B` line | Absorbs multicore misses before slow external RAM |
| **On-Chip Scratchpad (SRAM)** | `64 KB` fast local SRAM (optional per tile) | Deterministic zero-jitter buffers for I/O & offload DMA |
| **External RAM Interface** | **Clean digital `AXI4` 64/128-bit memory port** (`1 GB – 16 GB+` addressable in sim) | Decouples compute IP from proprietary DDR5/HBM analog PHYs |
| **Coherence Protocol** | Directory/snoop coherence (`MESI`-class) + `LR/SC` & `AMO` atomics | Guarantees zero stale reads across concurrent agents |

*(Note: Analog DDR5/LPDDR5 PHYs are intentionally replaced by a clean, industry-standard **AXI4 digital memory controller boundary** in v1 so our virtual design remains portable to any foundry or FPGA.)*

### C. Interconnect & System Services (Uncore)
| Block | Spec | Purpose |
| :--- | :--- | :--- |
| **Interconnect / NoC** | `valid/ready` coherent crossbar (`AXI4` / `TileLink` contract) | Connects cores, caches, RAM port, accelerators, and I/O with no deadlocks |
| **CLINT** | Per-core timer + software interrupts (IPI) | OS scheduler preemption & cross-core wakeups |
| **PLIC** | External interrupt router (up to 32–64 sources) | Routes network, disk, and accelerator completion events |
| **UART + Boot ROM** | 16550-compatible UART + tiny startup ROM | Console output, debugging, Linux/RTOS boot |
| **Debug / Perf Counters** | Hardware performance counters (`mcycle`, `minstret`, cache hit/miss, stalls) | Exact KPI measurement — never guess performance |

### D. Agent Offload Accelerators (Our Differentiator — `rtl/accel/`)
All accelerators plug into **one unified MMIO / DMA command queue interface** (zero changes needed inside the CPU pipeline):

| Accelerator | Priority | Real Agent Workload Accelerated |
| :--- | :--- | :--- |
| **1. `SHA-256 + CRC32C` Engine** | **v1.0 (First)** | TLS/auth signatures, API integrity, storage/network checksums |
| **2. `DMA + Fast Memcpy/Zero` Engine** | **v1.0 (First)** | Fast sandbox spin-up, zeroing agent memory securely, bulk I/O copy |
| **3. `AES-GCM` / `JSON-Byte Scanner`** | **v1.1 (Next)** | Encrypted cloud traffic & ultra-fast tool-call JSON token scanning |

---

## 3. Repository Layout & 5-Agent Parallel Plan

```text
agent-runtime-soc/
├── SPEC.md                 # This frozen Stage 1 Architecture Spec (v1.0)
├── rtl/
│   ├── pkg/                # Frozen types, ISA constants, AXI4/offload interface contracts
│   ├── core/               # Core tile (or CVA6 integration wrapper + isolation/perf hooks)
│   ├── mem/                # L1-I, L1-D, shared L2, scratchpad SRAM
│   ├── uncore/             # Coherent crossbar, arbiter, CLINT, PLIC, UART, Boot ROM
│   ├── accel/              # Agent offloads: CRC32C, SHA-256, DMA, AES/JSON scanner
│   └── top/                # soc_top.sv (parameterized N-core top level)
├── tb/                     # Verilator C++ / cocotb testbenches & fuzzers
├── sw/                     # Boot ROM, C runtime, CoreMark & agent-workload benchmarks
├── synth/                  # Yosys synthesis scripts, gate count & critical-path reports
└── docs/                   # Gate review memos & benchmark comparisons
```

| Agent | Role | Owned Paths | Deliverable |
| :--- | :--- | :--- | :--- |
| **Agent 1** | Core / Isolation Engineer | `rtl/core/` | Core tile RTL + PMP/MMU isolation + perf counters |
| **Agent 2** | Memory & Uncore Engineer | `rtl/mem/`, `rtl/uncore/`, `rtl/top/` | Caches, coherent crossbar, CLINT/PLIC/UART, `soc_top.sv` |
| **Agent 3** | Verification (DV) Engineer | `tb/` | Verilator suite, ISA compliance, isolation & race/deadlock fuzzers |
| **Agent 4** | Firmware & Benchmarks | `sw/` | Boot ROM, C runtime, CoreMark + agent kernels (SHA/CRC/KV/copy) |
| **Agent 5** | Offloads & Synthesis | `rtl/accel/`, `synth/` | CRC32C/SHA-256/DMA engines + Yosys gate & timing reports |

---

## 4. Measurable KPIs (Every Decision Must Beat Baseline)
1. **Throughput & IPC** on agent workloads (CRC/SHA, KV lookup, memory copy/zero, CoreMark) — *accelerator vs. software-only baseline*.
2. **Gate efficiency:** Performance per **1,000 Yosys gates**.
3. **Multicore scaling:** `1 → 2 → 4` core speedup ratio under concurrent load.
4. **Isolation proof:** **100% pass** on PMP/MMU cross-tenant violation tests (zero leaks between agent sandboxes).
5. **Critical-path timing:** Longest combinational path reported on every synthesis run.

---

## 5. Investor Gate Roadmap
| Gate | Milestone | Go / No-Go Proof |
| :--- | :--- | :--- |
| **Gate 0** | Toolchain + Spec Freeze | WSL EDA stack installed & working + `SPEC.md` approved |
| **Gate 1** | Frozen Contracts + Core Compile | `rtl/pkg/` locked + clean lint/compile of core tile |
| **Gate 2** | Single-Core Verification | 100% pass on ISA compliance, hazards, traps, PMP isolation |
| **Gate 3** | Caches + Baseline Benchmarks + Gates | Measured baseline IPC + Yosys gate/timing report |
| **Gate 4** | Multicore Coherence | 2–4 core scaling proven; zero stale reads/deadlocks |
| **Gate 5** | Agent Offloads + Final Deck | Measured offload speedup (`SHA/CRC/DMA`) + full virtual signoff package |
