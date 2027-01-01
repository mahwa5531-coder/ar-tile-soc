# AR-Tile — Master Server-Class SoC Roadmap & Candidate Study

**Product Objective (Updated Mandate):**  
A modular, scalable, general-purpose **64-bit RISC-V server-class virtual SoC** supporting general-purpose OSes, compute, memory-intensive workloads, networking, storage, virtualization, and *optional* accelerators.  
**Core Principle:** General-purpose server processor first. Specialised accelerators (`CRC32C`, `SHA-256`, `DMA`, etc.) are optional plug-ins, never the defining limit.

**Current Repo Status (`v1.0` Research Baseline):**  
`ar_core_tile` (`RV64IM_Zicsr`, 4-core, 2-stage IF/EX overlap, `1.80 CoreMark/MHz`, `ar_icache`, locked `PMP`, `ar_arb` with transaction locking & `Z3` proof, `ar_crc32c`, `ar_sha256`, `ar_dma`). Preserved cleanly as our **v1.0 baseline** — NOT claimed as a Server-Platform-compliant CPU.

---

## 1. Reference Standards Matrix (Honest Gap Check)

| Standard / Requirement | Role | v1.0 Baseline | Gap to Full Server Compliance |
| :--- | :--- | :--- | :--- |
| **`RVA23S64`** | App-processor ISA baseline (incl. `G`, `C`, `B`, `V`, `Zicntr`, etc.) | `RV64IM_Zicsr` only | Missing `A`, `F`, `D`, `C`, `B`, `V`, `S`/`U` privilege |
| **`RISC-V Server SoC v1.0`** | Hardware, memory, PCIe, IOMMU, RAS requirements | Custom 5-master bus | Needs `AXI4`/coherent fabric, memory controller boundary, PCIe/IO subsystem |
| **`RISC-V Server Platform v1.0`** | Full server ecosystem (`Sv48`, `Sdtrig`, `Sdext`, `Zkr`, `Ssccfg`, `Ssstrict`, `Ssaia`) | None | Major core + platform delta |
| **`AIA v1.0`** (MSI, APLIC, IMSIC) | Modern server interrupt delivery | `ar_clint` exists (unwired to core) | Wire timer/IPI + integrate APLIC/IMSIC |
| **`IOMMU v1.0`** | Device DMA address translation & tenant isolation | None (DMA bypasses PMP) | Required for any DMA-capable server device |
| **`H` Extension** | Hardware virtualization (VMs / hypervisors) | None | Required for cloud/virtualization |
| **`BRS v1.0` + `SBI v3.0` + `UEFI`/`ACPI`** | Portable boot, firmware, OS handoff | Bare-metal `boot.S` loaded to RAM | Needs Boot ROM, OpenSBI, UEFI/ACPI tables |
| **RAS / RoT / Security** | ECC, error reporting, secure boot, root of trust | Locked 16-region `PMP` (data side) | Needs `is_exec` PMP, ECC, RoT subsystem, secure boot |

---

## 2. Comparative CPU Core Study (Candidates vs. v1.0 Baseline)

| Candidate | Language | Microarchitecture | Key Strengths | Integration Risk / Cost | Role Recommendation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`ar_core_tile`** *(current repo)* | SystemVerilog | 2-stage IF/EX overlap (`RV64IM_Zicsr`) | Tiny, transparent, fast sim, verified `1.80 CoreMark/MHz` | Cannot realistically reach `RVA23S64` server class solo | **Keep as v1.0 research baseline & unit/SoC testbed** |
| **`CVA6`** *(OpenHW Group)* | SystemVerilog | 6-stage in-order (`RV32/64GC`) | Clean SV, Linux-proven, `Sv39`, `PMP`, `FPU`, `caches`, `3.09–4.13 CoreMark/MHz` | Lower than `BOOM`/`XiangShan`; still below OoO server class | **Evaluate first as lowest-risk Linux/SV baseline** |
| **`BOOM + Chipyard`** *(UCB)* | Chisel / Scala | Configurable Out-of-Order (`RV64GC`) | Full Rocket/TileLink multi-tile SoC, caches, RoCC accelerator port, FireSim | Higher tooling curve (Scala/Chisel/JVM); heavy sim builds | **Primary OoO server-class research candidate** |
| **`XiangShan`** *(ICT CAS)* | Chisel / Scala | Deep superscalar OoO (`RV64`) | Highest single-thread/server-tier performance | Largest codebase, highest compute/RAM/verification cost | **High-perf reference target & stretch evaluation** |

---

## 3. Target Reference Configurations (Reproducible Family)
1. **`minimal-1c`:** Single core, minimal memory/IO — rapid daily RTL/compliance/CI iteration.
2. **`server-ref-mc`:** Multicore (`4+` harts), coherent cache hierarchy, interrupt fabric, DMA+IOMMU boundary, Linux/OS capable.
3. **`scale-family`:** Parameterized `N` cores, cache capacities, interconnect topology, and optional accelerator slots driven by measured workload studies.

---

## 4. Verification & Implementation Ecosystem
| Tool | Role | Current Repo Status |
| :--- | :--- | :--- |
| **Verilator `5.032`** | Fast deterministic RTL sim + `-Wall` lint | **Active in CI** |
| **cocotb `2.1.0`** | Unit & integration automation | **Active in CI (`4` suites)** |
| **Yosys `0.52` + `yosys-smtbmc` + `Z3`** | Synthesis + formal proofs (BMC vs. unbounded/liveness) | **Active in CI (`ar_arb` BMC)** |
| **Spike / Sail RISC-V** | Independent golden ISA reference & differential sim | **Planned (next)** |
| **RISCV-DV** | Constrained-random instruction stream generation | **Planned** |
| **RISC-V `ACT4`** | Official architectural certification tests (UDB config) | **Planned (not a replacement for full DV)** |
| **OpenROAD / LibreLane** | Virtual ASIC flow (synth → floorplan → CTS → route → PPA/DRC/LVS) | **Planned (full-SoC pending)** |
| **FireSim** | Optional FPGA-accelerated full-system simulation | **Optional future** |

---

## 5. Completion Targets (Virtual Only — No Fab Required)
- **Virtual Architecture Complete:** Every intended subsystem has synthesizable RTL (or an explicitly documented external-IP boundary), coherent interface contracts, realistic latency/backpressure sim models, and passing multi-tool verification.
- **Virtual Physical-Design Evaluation:** Full digital synthesis + P&R experiments on a chosen open PDK (`Sky130`, `GF180`, or `IHP SG13G2` — noting IHP labels SG13G2 early-access/non-production), yielding honest area, timing, power, and congestion estimates.
