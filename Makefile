# AR-Tile v1.0 — Unified Build / Lint / Sim / Synth Makefile
# Run inside WSL Ubuntu from repo root.

VERILATOR ?= verilator
YOSYS     ?= yosys
IVERILOG  ?= iverilog
RV_GCC    ?= riscv64-unknown-elf-gcc

PKG_SRCS  := rtl/pkg/ar_tile_pkg.sv
RTL_SRCS  := $(PKG_SRCS) \
             $(wildcard rtl/core/*.sv) \
             $(wildcard rtl/mem/*.sv) \
             $(wildcard rtl/uncore/*.sv) \
             $(wildcard rtl/accel/*.sv) \
             $(wildcard rtl/top/*.sv)

.PHONY: help tools lint clean

help:
	@echo "AR-Tile targets:"
	@echo "  make tools   - Verify installed EDA toolchain versions"
	@echo "  make lint    - Verilator lint check on all SystemVerilog RTL"
	@echo "  make clean   - Remove build artifacts"

tools:
	@$(VERILATOR) --version
	@$(YOSYS) -V
	@$(IVERILOG) -V | head -n 1
	@$(RV_GCC) --version | head -n 1

lint:
	$(VERILATOR) --lint-only -Wall -sv -Wno-UNUSEDPARAM -Wno-MULTITOP $(RTL_SRCS)

clean:
	rm -rf obj_dir build synth/work *.vcd *.fst
