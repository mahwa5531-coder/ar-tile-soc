# AR-Tile v1.0 — Cloud Agent-Runtime Server SoC

Open-source, lean, parameterized 64-bit RISC-V (`RV64`) multicore compute tile architected for **high-density, hardware-isolated cloud AI agent runtimes**.

- **Architecture Charter:** [SPEC.md](SPEC.md)
- **Horizontal × Vertical Blueprint:** [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- **Interface Contracts:** [docs/CONTRACTS.md](docs/CONTRACTS.md)
- **Measured Benchmarks & Roadmap:** [docs/BENCHMARKS.md](docs/BENCHMARKS.md)

## Status — `v1.0.0` (All Gates 0–5 Passed)
- **4-core live SoC boot** on Verilator `5.032` with fair round-robin arbitration (`ar_arb`, `1,133` cycles/hart)
- **Measured `CRC32C` HW offload:** **`10×` faster** than software (`1,122 → 109` cycles), only **271 Yosys cells**
- **Measured `SHA-256` HW offload:** FIPS 180-4 exact match in **`153` cycles**
- **Unit proofs:** `cocotb` tests pass for `ar_crc32c`, `ar_arb`, and `ar_sha256`

## Quick Reproduce (WSL / Linux)
```bash
make tools
make lint
make synth
make sim
```

Unit tests:
```bash
PATH="/opt/eda-venv/bin:$PATH" make -C tb/unit TEST=crc32c
PATH="/opt/eda-venv/bin:$PATH" make -C tb/unit TEST=arb
PATH="/opt/eda-venv/bin:$PATH" make -C tb/unit TEST=sha256
```

## Repository Layout
```text
rtl/
  pkg/      # Frozen types, ISA constants, bus/offload contracts
  core/     # RV64IM core tile: alu, bru, regfile, id, muldiv, lsu, csr, pmp
  mem/      # Synchronous SRAM wrapper
  uncore/   # Round-robin arbiter, CLINT, headless UART
  accel/    # Agent offloads: CRC32C, DMA copy/zero, SHA-256
  top/      # Parameterized N-core soc_top.sv
tb/         # cocotb unit tests & Verilator C++ 4-core SoC harness
sw/         # Boot ROM, linker script, bare-metal C CRC32C & multicore benchmarks
synth/      # Yosys gate synthesis script
docs/       # Architecture, contracts, and verified benchmarks
```

## License
Apache-2.0 (see [LICENSE](LICENSE)).
