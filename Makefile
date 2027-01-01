# AR-Tile v1.0 — Unified Build / Lint / Sim / Synth Makefile
# Run inside WSL Ubuntu from repo root.

VERILATOR ?= verilator
YOSYS     ?= yosys
IVERILOG  ?= iverilog
RV_GCC    ?= riscv64-unknown-elf-gcc
OBJCOPY   ?= riscv64-unknown-elf-objcopy
BUILD_DIR ?= /tmp/ar_build_mc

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
             rtl/uncore/ar_arb.sv rtl/uncore/ar_clint.sv rtl/uncore/ar_uart.sv \
             rtl/accel/ar_crc32c.sv rtl/accel/ar_sha256.sv \
             rtl/top/soc_top.sv

.PHONY: help tools lint synth sim clean

help:
	@echo "AR-Tile v1.0 targets:"
	@echo "  make tools   - Verify installed EDA toolchain versions"
	@echo "  make lint    - Verilator -Wall lint on all SystemVerilog RTL"
	@echo "  make synth   - Yosys gate synthesis & cell count (ar_crc32c)"
	@echo "  make sim     - Compile 4-core C benchmark & run live Verilator SoC"
	@echo "  make clean   - Remove build artifacts"

tools:
	@$(VERILATOR) --version
	@$(YOSYS) -V
	@$(IVERILOG) -V | head -n 1
	@$(RV_GCC) --version | head -n 1

lint:
	$(VERILATOR) --lint-only -Wall -sv -Wno-UNUSEDPARAM -Wno-MULTITOP -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME $(RTL_SRCS)

synth:
	$(YOSYS) -s synth/synth_module.ys

sim:
	@mkdir -p $(BUILD_DIR)
	$(RV_GCC) -march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -O2 -ffreestanding -nostdlib -nostartfiles \
	  -T sw/link.ld sw/boot.S sw/bench_multicore.c -o $(BUILD_DIR)/bench_mc.elf
	$(OBJCOPY) -O binary $(BUILD_DIR)/bench_mc.elf $(BUILD_DIR)/bench_mc.bin
	$(VERILATOR) --cc --exe --build -j 0 -Wall -sv \
	  -Wno-UNUSEDPARAM -Wno-UNUSEDSIGNAL -Wno-MULTITOP -Wno-DECLFILENAME \
	  --top-module soc_top --Mdir $(BUILD_DIR)/obj_dir \
	  $(SIM_SRCS) tb/soc/sim_main.cpp
	$(BUILD_DIR)/obj_dir/Vsoc_top $(BUILD_DIR)/bench_mc.bin

clean:
	rm -rf obj_dir build synth/work $(BUILD_DIR) *.vcd *.fst
