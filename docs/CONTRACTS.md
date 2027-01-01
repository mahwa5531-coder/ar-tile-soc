# AR-Tile v1.0 — Frozen Interface Contracts (Gate 1)

All 5 parallel engineering tracks build strictly against `rtl/pkg/ar_tile_pkg.sv`.

## 1. Memory Map (Frozen)
| Region | Base Address | Owner |
| :--- | :--- | :--- |
| Boot ROM | `0x00_0000_1000` | Agent 2 (RTL) + Agent 4 (ROM image) |
| CLINT (timers / IPI) | `0x00_0200_0000` | Agent 2 |
| PLIC (external IRQs) | `0x00_0C00_0000` | Agent 2 |
| UART (16550 console) | `0x00_1000_0000` | Agent 2 |
| Agent Offload MMIO | `0x00_2000_0000` | Agent 5 |
| DRAM / AXI4 Port | `0x00_8000_0000` | Agent 2 (bus) + Agent 3 (sim RAM) |

## 2. Handshake Rule (Zero Deadlocks)
Every inter-module interface uses standard **`valid` / `ready`**:
- A transfer occurs on a rising clock edge **iff `valid && ready`**.
- `valid` must **not** depend combinationally on `ready`.
- Once asserted, `valid` and payload remain stable until `ready` is sampled high.

## 3. Agent Offload Queue (`rtl/accel/`)
- All accelerators accept `ar_tile_pkg::accel_cmd_t` via `cmd_valid`/`cmd_ready`.
- Completion returns `ar_tile_pkg::accel_rsp_t` via `rsp_valid`/`rsp_ready` (and optional PLIC IRQ).
- **v1.0 priority order:** `CRC32C` → `DMA_COPY/DMA_ZERO` → `SHA-256`.

## 4. Parallel Ownership Reminder
- Agent 1: `rtl/core/`
- Agent 2: `rtl/mem/`, `rtl/uncore/`, `rtl/top/`
- Agent 3: `tb/`
- Agent 4: `sw/`
- Agent 5: `rtl/accel/`, `synth/`
