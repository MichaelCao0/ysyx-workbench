VERILATOR ?= verilator
TOP_MODULE ?= top
BUILD_DIR ?= build
VSRC := $(wildcard vsrc/*.v)
CSRC := $(wildcard csrc/*.cpp)

VERILATOR_FLAGS := --cc --exe --build -j 0 -Wall --top-module $(TOP_MODULE) --Mdir $(BUILD_DIR) --trace-fst

.PHONY: all sim lint clean

all: sim

sim:
	$(call git_commit, "sim RTL") # DO NOT REMOVE THIS LINE!!!
	$(VERILATOR) $(VERILATOR_FLAGS) $(VSRC) $(CSRC)
	./$(BUILD_DIR)/V$(TOP_MODULE)

lint:
	$(VERILATOR) --lint-only -Wall --top-module $(TOP_MODULE) $(VSRC)

clean:
	rm -rf $(BUILD_DIR)

include ../Makefile
