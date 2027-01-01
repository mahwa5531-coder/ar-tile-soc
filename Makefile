# AR-Tile v1.0 — Unified Build / Lint / Sim / Synth Makefile
# Run inside WSL Ubuntu or Linux from repo root.

VERILATOR ?= verilator
YOSYS     ?= yosys
IVERILOG  ?= iverilog
RV_GCC    ?= riscv64-unknown-elf-gcc
OBJCOPY   ?= riscv64-unknown-elf-objcopy
BUILD_DIR ?= /tmp/ar_build_mc
RV_FLAGS  := -march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -O2 -ffreestanding -nostdlib -nostartfiles -T sw/link.ld

PKG_SRCS  := rtl/pkg/ar_tile_pkg.sv
RTL_SRCS  := $(PKG_SRCS) \
             $(wildcard rtl/core/*.sv) \
             $(wildcard rtl/mem/*.sv) \
             $(wildcard rtl/uncore/*.sv) \
             $(wildcard rtl/accel/*.sv) \
             $(wildcard rtl/top/*.sv)

SIM_SRCS  := $(PKG_SRCS) \
             rtl/core/ar_alu.sv rtl/core/ar_bru.sv rtl/core/ar_csr.sv rtl/core/ar_id_stage.sv \
             rtl/core/ar_lsu.sv rtl/core/ar_muldiv.sv rtl/core/ar_pmp.sv rtl/core/ar_regfile.sv \
             rtl/core/ar_core_tile.sv \
             rtl/mem/ar_icache.sv \
             rtl/uncore/ar_arb.sv rtl/uncore/ar_clint.sv rtl/uncore/ar_plic.sv rtl/uncore/ar_uart.sv \
             rtl/accel/ar_crc32c.sv rtl/accel/ar_dma.sv rtl/accel/ar_sha256.sv \
             rtl/top/soc_top.sv

SIM_BIN   := $(BUILD_DIR)/obj_dir/Vsoc_top

.PHONY: help tools lint synth formal build-sim sim sim-crc sim-isa sim-bulk sim-dma sim-stress sim-cpu sim-matrix sim-irq clean

help:
	@echo "AR-Tile v1.0 targets:"
	@echo "  make tools    - Verify installed EDA toolchain versions"
	@echo "  make lint     - Verilator -Wall lint on all SystemVerilog RTL"
	@echo "  make synth    - Yosys gate synthesis & cell count (ar_crc32c)"
	@echo "  make formal   - yosys-smtbmc + Z3 formal proof (ar_arb)"
	@echo "  make sim      - Build & run 4-core bench_multicore.c"
	@echo "  make sim-crc  - Build & run gated hart-0 bench_crc.c (HW vs SW CRC32C)"
	@echo "  make sim-isa  - Build & run test_isa_sanity.c (misa + misaligned traps)"
	@echo "  make sim-bulk - Build & run bench_bulk.c (64B/1KB/4KB CRC32C + SHA-256)"
	@echo "  make sim-dma    - Build & run bench_dma.c (HW DMA copy/zero 1KB)"
	@echo "  make sim-stress - Build & run test_stress.c (4-hart contention)"
	@echo "  make sim-cpu    - Build & run bench_cpu.c (mcycle/minstret CPI & IPC)"
	@echo "  make sim-matrix - Build & run test_matrix.c (7-category matrix)"
	@echo "  make sim-irq    - Build & run test_irq.c (CLINT timer & SW IRQs)"
	@echo "  make clean    - Remove build artifacts"

tools:
	@$(VERILATOR) --version
	@$(YOSYS) -V
	@$(IVERILOG) -V | head -n 1
	@$(RV_GCC) --version | head -n 1

lint:
	$(VERILATOR) --lint-only -Wall -sv -Wno-UNUSEDPARAM -Wno-MULTITOP -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME $(RTL_SRCS)

synth:
	$(YOSYS) -s synth/synth_module.ys

formal:
	$(YOSYS) -q -p "read_verilog -sv -formal rtl/uncore/ar_arb.sv tb/formal/ar_arb_formal.sv; prep -top ar_arb_formal; async2sync; dffunmap; write_smt2 -wires /tmp/ar_arb_formal.smt2"
	yosys-smtbmc -s z3 -t 16 /tmp/ar_arb_formal.smt2
	verilator --lint-only -Wall -sv -Wno-UNUSEDPARAM --top-module ar_pmp_formal rtl/pkg/ar_tile_pkg.sv rtl/core/ar_pmp.sv tb/formal/ar_pmp_formal.sv

build-sim:
	@mkdir -p $(BUILD_DIR)
	$(VERILATOR) --cc --exe --build -j 0 -Wall -sv \
	  -Wno-UNUSEDPARAM -Wno-UNUSEDSIGNAL -Wno-MULTITOP -Wno-DECLFILENAME \
	  --top-module soc_top --Mdir $(BUILD_DIR)/obj_dir \
	  $(SIM_SRCS) tb/soc/sim_main.cpp

sim: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/bench_multicore.c -o $(BUILD_DIR)/bench_mc.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/bench_mc.elf $(BUILD_DIR)/bench_mc.bin
	$(SIM_BIN) $(BUILD_DIR)/bench_mc.bin

sim-crc: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/bench_crc.c -o $(BUILD_DIR)/bench_crc.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/bench_crc.elf $(BUILD_DIR)/bench_crc.bin
	$(SIM_BIN) $(BUILD_DIR)/bench_crc.bin

sim-isa: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/test_isa_sanity.c -o $(BUILD_DIR)/isa_sanity.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/isa_sanity.elf $(BUILD_DIR)/isa_sanity.bin
	$(SIM_BIN) $(BUILD_DIR)/isa_sanity.bin

sim-bulk: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/bench_bulk.c -o $(BUILD_DIR)/bench_bulk.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/bench_bulk.elf $(BUILD_DIR)/bench_bulk.bin
	$(SIM_BIN) $(BUILD_DIR)/bench_bulk.bin

sim-dma: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/bench_dma.c -o $(BUILD_DIR)/bench_dma.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/bench_dma.elf $(BUILD_DIR)/bench_dma.bin
	$(SIM_BIN) $(BUILD_DIR)/bench_dma.bin

sim-stress: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/test_stress.c -o $(BUILD_DIR)/test_stress.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/test_stress.elf $(BUILD_DIR)/test_stress.bin
	$(SIM_BIN) $(BUILD_DIR)/test_stress.bin

sim-cpu: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/bench_cpu.c -o $(BUILD_DIR)/bench_cpu.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/bench_cpu.elf $(BUILD_DIR)/bench_cpu.bin
	$(SIM_BIN) $(BUILD_DIR)/bench_cpu.bin

sim-matrix: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/test_matrix.c -o $(BUILD_DIR)/test_matrix.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/test_matrix.elf $(BUILD_DIR)/test_matrix.bin
	$(SIM_BIN) $(BUILD_DIR)/test_matrix.bin

sim-irq: build-sim
	$(RV_GCC) $(RV_FLAGS) sw/boot.S sw/test_irq.c -o $(BUILD_DIR)/test_irq.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/test_irq.elf $(BUILD_DIR)/test_irq.bin
	$(SIM_BIN) $(BUILD_DIR)/test_irq.bin

clean:
	rm -rf obj_dir build synth/work $(BUILD_DIR) *.vcd *.fst
