# AR-Tile Developer Guide (`docs/SDK.md`)

How a software engineer writes, compiles, and runs code on **`AR-Tile v1.0`** today.

## 1. Standard Toolchain (Zero Custom Compiler Needed)
`AR-Tile` speaks standard **64-bit RISC-V (`RV64IM_Zicsr`)**. Use stock open-source compilers:
- **C / Assembly:** `riscv64-unknown-elf-gcc` (14.2+)
- **Future (once Linux/v2.0 core lands):** standard `gcc`, `clang`, `Rust`, `Go`, Python, Docker containers.

## 2. Memory Map (Your Program Talks to Hardware via Simple Pointers)
| Address | Peripheral / Offload | Usage |
| :--- | :--- | :--- |
| `0x8000_0000` | DRAM (`1 MB` in sim) | Your code, stack, and data (`sw/link.ld`) |
| `0x1000_0000` | UART TX (`write uint8_t`) | Print characters to console |
| `0x2000_0000` | Private per-hart `CRC32C` | `+0x00` init, `+0x08` push 1 B, `+0x10` read digest, `+0x18` push 8 B |
| `0x2000_0100` | Shared `SHA-256` (HW locked) | `+0x00..38` block, `+0x40` ctrl (`1`=init/lock, `2`=start, `4`=release), `+0x48` status, `+0x50..68` digest |
| `0x2000_0200` | `DMA` Copy / Zero | `+0x00` src, `+0x08` dst, `+0x10` len, `+0x18` cmd (`1`=copy, `3`=zero), `+0x20` status |
| `0x2000_0300` | L1 I-Cache Perf Counters | `+0x00` hits, `+0x08` misses (per hart) |

## 3. Build & Run Your Own C Program (3 Commands)
```bash
# 1. Build the AR-Tile simulator once
make build-sim

# 2. Compile your C code with stock RISC-V GCC
riscv64-unknown-elf-gcc -march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -O2 \
  -ffreestanding -nostdlib -nostartfiles -T sw/link.ld sw/boot.S my_app.c -o my_app.elf
riscv64-unknown-elf-objcopy -O binary my_app.elf my_app.bin

# 3. Execute on AR-Tile (optional 2nd arg = DRAM latency in cycles)
/tmp/ar_build_mc/obj_dir/Vsoc_top my_app.bin 5
```

## 4. Built-in Targets
```bash
make lint        # Verilator -Wall check
make formal      # Z3 mathematical proof on ar_arb
make synth       # Yosys gate count (ar_crc32c)
make sim         # 4-core parallel boot + SHA-256 + CRC32C
make sim-crc     # SW vs HW1 vs HW8 CRC32C speedup
make sim-dma     # 1KB DMA copy/zero + 9B partial-beat canary
make sim-isa     # misa, misaligned traps, div/rem, locked PMP
make sim-stress  # 4-hart contention + rogue SHA writes + DMA
make sim-matrix  # 7-category combinatorial edge-case matrix
make sim-cpu     # mcycle/minstret CPI/IPC + I$ hit rate
```
