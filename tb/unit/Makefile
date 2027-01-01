# AR-Tile v1.0 — Headless cocotb Unit Test Runner
# Usage:
#   make -C tb/unit TEST=crc32c
#   make -C tb/unit TEST=arb

SIM           ?= icarus
TOPLEVEL_LANG ?= verilog
TEST          ?= crc32c
ROOT          := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)
COCOTB_PY     := /opt/eda-venv/bin

ifeq ($(TEST),crc32c)
  VERILOG_SOURCES = $(ROOT)/rtl/accel/ar_crc32c.sv
  TOPLEVEL        = ar_crc32c
  COCOTB_TEST_MODULES = test_crc32c
else ifeq ($(TEST),arb)
  VERILOG_SOURCES = $(ROOT)/rtl/uncore/ar_arb.sv
  TOPLEVEL        = ar_arb
  COCOTB_TEST_MODULES = test_arb
else
  $(error Unknown TEST=$(TEST). Use crc32c or arb.)
endif

export PYTHONPATH := $(ROOT)/tb/unit:$(PYTHONPATH)
include $(shell $(COCOTB_PY)/cocotb-config --makefiles)/Makefile.sim
