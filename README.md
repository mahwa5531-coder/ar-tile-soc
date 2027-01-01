# AR-Tile v1.0 — Virtual RV64IM Multi-Core Agent-Runtime SoC

Lean, open-source, parameterized 64-bit RISC-V (`RV64IM_Zicsr`) multi-core SoC prototype with hardware `CRC32C` and `SHA-256` offload accelerators.

- **Architecture Blueprint:** [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- **Measured Benchmarks:** [docs/BENCHMARKS.md](docs/BENCHMARKS.md)
- **Roadmap Charter (includes v2.0 goals):** [SPEC.md](SPEC.md)

## Honest Status — Implemented vs. Planned

| Feature | v1.0 Actual Status |
| :--- | :--- |
| **CPU ISA** | **`RV64IM_Zicsr` (M-mode only).** `misa` accurately advertises ONLY `I` + `M` (`0x8000000000001100`). `A`, `C`, `S`, `U` are **not** implemented yet. |
| **Core Execution** | Non-pipelined multi-state FSM (`FETCH -> EXEC -> MULDIV/MEM`). Misaligned loads/stores **trap cleanly** (`mcause=4/6`, `mtval=addr`, no memory corruption). |
| **Multi-Core** | **`N_CORES = 4`** parameterized via fair round-robin `ar_arb`. All 4 harts boot and pass parallel tests. |
| **CRC32C Offload** | **Private per-hart `ar_crc32c`** (271 Yosys cells each — zero cross-tenant corruption). **`10×` faster** than software. |
| **SHA-256 Offload** | Shared iterative FIPS 180-4 `ar_sha256` engine (`153` cycles for `"abc"`). |
| **Standalone Modules (Unintegrated)** | `ar_sram.sv`, `ar_pmp.sv`, `ar_dma.sv` pass lint; not yet wired into `soc_top.sv`. |
| **Planned for v2.0 (NOT in v1.0)** | Pipelining + forwarding, L1/L2 caches, MESI coherence, `Sv39` MMU, programmable PMP CSRs, PLIC/interrupts, AXI4 crossbar, Boot ROM, full-SoC Yosys synthesis. |

## Quick Reproduce (WSL / Linux)
```bash
make tools
make lint
make synth
make sim      # 4-core parallel CRC32C + HW SHA-256
make sim-crc  # Hart-0 SW vs HW CRC32C speedup proof (10x)
make sim-isa  # misa honesty + misaligned store/load trap + div/rem-by-zero
```

Unit tests (`cocotb` + Icarus Verilog `12.0`):
```bash
make -C tb/unit TEST=crc32c
make -C tb/unit TEST=arb
make -C tb/unit TEST=sha256
```

## License
Apache-2.0 (see [LICENSE](LICENSE)).
