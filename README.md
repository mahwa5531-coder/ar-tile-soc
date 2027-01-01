# AR-Tile — Cloud Agent-Runtime Server SoC

Open-source, lean, parameterized 64-bit RISC-V (`RV64`) multicore compute tile architected for **high-density, hardware-isolated cloud AI agent runtimes**.

See [SPEC.md](SPEC.md) for the complete Stage 1 architecture charter, subsystem specs, 5-agent parallel plan, KPIs, and Gate 0–5 roadmap.

## Status
- **Gate 0:** Repo initialized, `SPEC.md` v1.0 drafted, preparing WSL EDA toolchain (`verilator`, `yosys`, `iverilog`, `riscv64-unknown-elf-gcc`).

## Repository Layout
```text
rtl/
  pkg/      # Frozen types, ISA constants, bus/offload interface contracts
  core/     # Core tile RTL, PMP/MMU isolation, perf counters
  mem/      # L1-I, L1-D, shared L2, local scratchpad SRAM
  uncore/   # Coherent crossbar, CLINT, PLIC, UART, Boot ROM
  accel/    # Agent offloads (CRC32C, SHA-256, DMA, AES/JSON scanner)
  top/      # Parameterized N-core top level (soc_top.sv)
tb/         # Verilator / cocotb verification suites & fuzzers
sw/         # Boot ROM, C runtime, CoreMark & agent-workload benchmarks
synth/      # Yosys synthesis scripts, gate count & critical-path reports
docs/       # Interface contracts & gate review memos
```

## License
Apache-2.0 (see [LICENSE](LICENSE)).
