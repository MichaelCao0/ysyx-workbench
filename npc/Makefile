VERILATOR ?= verilator
TOP_MODULE ?= top
BUILD_DIR ?= build
OBJ_DIR := $(BUILD_DIR)/obj_dir
BIN := $(BUILD_DIR)/V$(TOP_MODULE)
VSRC := $(wildcard vsrc/*.v)
CSRC := $(wildcard csrc/*.cpp)

VERILATOR_FLAGS := --cc --exe --build -j 0 -Wall --top-module $(TOP_MODULE) --trace-fst

include $(NVBOARD_HOME)/scripts/nvboard.mk

CXXFLAGS += $(addprefix -I, $(INC_PATH))

AUTO_BIND := $(BUILD_DIR)/auto_bind.cpp
$(AUTO_BIND): constr/top.nxdc $(NVBOARD_HOME)/scripts/auto_pin_bind.py
	mkdir -p $(BUILD_DIR)
	python3 $(NVBOARD_HOME)/scripts/auto_pin_bind.py $< $@

$(BIN): $(VSRC) $(CSRC) $(AUTO_BIND) $(NVBOARD_ARCHIVE)
	@mkdir -p $(OBJ_DIR)
	$(VERILATOR) $(VERILATOR_FLAGS) --top-module $(TOP_MODULE) $^ \
	  $(addprefix -CFLAGS , $(CXXFLAGS)) $(addprefix -LDFLAGS , $(LDFLAGS)) \
	  --Mdir $(OBJ_DIR) --exe -o $(abspath $(BIN))

.PHONY: all sim sim-board sim-board-test lint clean

all: sim

sim: $(BIN)
	$(call git_commit, "sim RTL") # DO NOT REMOVE THIS LINE!!!
	./$(BIN)

sim-board: $(BIN)
	./$(BIN) --board

sim-board-test: $(BIN)
	SDL_VIDEODRIVER=dummy ./$(BIN) --board --frames 30

lint:
	$(VERILATOR) --lint-only -Wall --top-module $(TOP_MODULE) $(VSRC)

clean:
	rm -rf $(BUILD_DIR)

include ../Makefile
