# AR-Tile v1.0 — Headless cocotb Unit Test Runner
# Usage:
#   make -C tb/unit TEST=crc32c
#   make -C tb/unit TEST=arb

SIM           ?= icarus
TOPLEVEL_LANG ?= verilog
TEST          ?= crc32c
ROOT          := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)
SIM_BUILD     ?= sim_build/$(TEST)
COCOTB_CFG    ?= $(if $(wildcard /opt/eda-venv/bin/cocotb-config),/opt/eda-venv/bin/cocotb-config,cocotb-config)

ifeq ($(TEST),crc32c)
  VERILOG_SOURCES = $(ROOT)/rtl/accel/ar_crc32c.sv
  TOPLEVEL        = ar_crc32c
  COCOTB_TEST_MODULES = test_crc32c
else ifeq ($(TEST),arb)
  VERILOG_SOURCES = $(ROOT)/rtl/uncore/ar_arb.sv
  TOPLEVEL        = ar_arb
  COCOTB_TEST_MODULES = test_arb
else ifeq ($(TEST),sha256)
  VERILOG_SOURCES = $(ROOT)/rtl/accel/ar_sha256.sv
  TOPLEVEL        = ar_sha256
  COCOTB_TEST_MODULES = test_sha256
else ifeq ($(TEST),icache)
  VERILOG_SOURCES = $(ROOT)/rtl/mem/ar_icache.sv
  TOPLEVEL        = ar_icache
  COCOTB_TEST_MODULES = test_icache
else
  $(error Unknown TEST=$(TEST). Use crc32c, arb, sha256, or icache.)
endif

export PYTHONPATH := $(ROOT)/tb/unit:$(PYTHONPATH)
include $(shell $(COCOTB_CFG) --makefiles)/Makefile.sim
