VERILATOR ?= verilator
TOP_MODULE ?= top

ifeq ($(TOP_MODULE),light)
  DEFAULT_BUILD_DIR := build/light
  VSRC := vsrc/light.v
  CSRC := csrc/light.cpp
  NXDC_FILE := constr/light.nxdc
else ifeq ($(TOP_MODULE),scpu)
  DEFAULT_BUILD_DIR := build/scpu
  VSRC := vsrc/scpu.v
  CSRC := csrc/scpu.cpp csrc/semu.cpp
  NXDC_FILE := constr/scpu.nxdc
else ifeq ($(TOP_MODULE),minirv)
  DEFAULT_BUILD_DIR := build/minirv
  VSRC := vsrc/minirv.v
  CSRC := csrc/minirv.cpp csrc/minirv_emu.cpp
  NXDC_FILE := constr/minirv.nxdc
else ifeq ($(TOP_MODULE),npc)
  DEFAULT_BUILD_DIR := build/npc
  VSRC := vsrc/minirv.v vsrc/npc.v
  CSRC := csrc/npc.cpp csrc/npc_emu.cpp
  NXDC_FILE := constr/npc.nxdc
else ifeq ($(TOP_MODULE),npc_bus)
  DEFAULT_BUILD_DIR := build/npc_bus
  VSRC := vsrc/minirv_bus.v vsrc/npc_bus.v
  CSRC := csrc/npc_bus.cpp csrc/npc_emu.cpp
  NXDC_FILE := constr/npc_bus.nxdc
else ifeq ($(TOP_MODULE),rv32e_npc)
  DEFAULT_BUILD_DIR := build/rv32e_npc
  VSRC := vsrc/rv32e_core.v vsrc/rv32e_npc.v
  CSRC := csrc/rv32e_npc.cpp
  NXDC_FILE := constr/rv32e_npc.nxdc
else ifeq ($(TOP_MODULE),rv32e_axi4)
  DEFAULT_BUILD_DIR := build/rv32e_axi4
  VERILATOR_TOP := rv32e_axi4_top
  VSRC := vsrc/rv32e_core.v vsrc/rv32e_axi4_master.v vsrc/rv32e_axi4_top.v
  CSRC := csrc/rv32e_axi4.cpp
  NXDC_FILE := constr/rv32e_axi4.nxdc
else ifeq ($(TOP_MODULE),rv32e_pipe)
  DEFAULT_BUILD_DIR := build/rv32e_pipe
  VERILATOR_TOP := rv32e_pipe_top
  VSRC := vsrc/rv32e_muldiv.v vsrc/rv32e_icache.v vsrc/rv32e_dcache.v vsrc/rv32e_pipe_core.v vsrc/rv32e_pipe_top.v
  CSRC := csrc/rv32e_pipe.cpp
  NXDC_FILE := constr/rv32e_pipe.nxdc
else
  DEFAULT_BUILD_DIR := build
  VSRC := vsrc/top.v
  CSRC := csrc/main.cpp
  NXDC_FILE := constr/top.nxdc
endif

BUILD_DIR ?= $(DEFAULT_BUILD_DIR)
VERILATOR_TOP ?= $(TOP_MODULE)
OBJ_DIR := $(BUILD_DIR)/obj_dir
BIN := $(BUILD_DIR)/V$(TOP_MODULE)
VERILATOR_FLAGS := --cc --exe --build -j 0 -Wall --top-module $(VERILATOR_TOP) --trace-fst

NVBOARD_HOME ?= $(abspath ../nvboard)
export NVBOARD_HOME
include $(NVBOARD_HOME)/scripts/nvboard.mk

CXXFLAGS += $(addprefix -I, $(INC_PATH))
ifneq ($(filter rv32e_npc rv32e_axi4 rv32e_pipe,$(TOP_MODULE)),)
  LDFLAGS += -ldl
endif

AUTO_BIND := $(BUILD_DIR)/auto_bind.cpp
$(AUTO_BIND): $(NXDC_FILE) $(NVBOARD_HOME)/scripts/auto_pin_bind.py
	mkdir -p $(BUILD_DIR)
	python3 $(NVBOARD_HOME)/scripts/auto_pin_bind.py $< $@

$(BIN): $(VSRC) $(CSRC) $(AUTO_BIND) $(NVBOARD_ARCHIVE)
	@mkdir -p $(OBJ_DIR)
	$(VERILATOR) $(VERILATOR_FLAGS) --top-module $(VERILATOR_TOP) $^ \
	  $(addprefix -CFLAGS , $(CXXFLAGS)) $(addprefix -LDFLAGS , $(LDFLAGS)) \
	  --Mdir $(OBJ_DIR) --exe -o $(abspath $(BIN))

.PHONY: all sim sim-board sim-board-test sim-light sim-light-board sim-light-board-test sim-scpu sim-scpu-board sim-scpu-board-test sim-minirv build-npc build-npc-bus build-rv32e-npc build-rv32e-axi4 build-rv32e-pipe lint clean

all: sim

sim: $(BIN)
	$(call git_commit, "sim RTL") # DO NOT REMOVE THIS LINE!!!
	./$(BIN)

sim-board: $(BIN)
	./$(BIN) --board

sim-board-test: $(BIN)
	SDL_VIDEODRIVER=dummy ./$(BIN) --board --frames 30

sim-light:
	$(MAKE) TOP_MODULE=light sim

sim-light-board:
	$(MAKE) TOP_MODULE=light sim-board

sim-light-board-test:
	SDL_VIDEODRIVER=dummy $(MAKE) TOP_MODULE=light sim-board-test

sim-scpu:
	$(MAKE) TOP_MODULE=scpu sim

sim-scpu-board:
	$(MAKE) TOP_MODULE=scpu sim-board

sim-scpu-board-test:
	SDL_VIDEODRIVER=dummy $(MAKE) TOP_MODULE=scpu sim-board-test

sim-minirv:
	$(MAKE) TOP_MODULE=minirv sim

build-npc:
	$(MAKE) TOP_MODULE=npc build/npc/Vnpc

build-npc-bus:
	$(MAKE) TOP_MODULE=npc_bus build/npc_bus/Vnpc_bus

build-rv32e-npc:
	$(MAKE) TOP_MODULE=rv32e_npc build/rv32e_npc/Vrv32e_npc

build-rv32e-axi4:
	$(MAKE) TOP_MODULE=rv32e_axi4 build/rv32e_axi4/Vrv32e_axi4

build-rv32e-pipe:
	$(MAKE) TOP_MODULE=rv32e_pipe build/rv32e_pipe/Vrv32e_pipe

lint:
	$(VERILATOR) --lint-only -Wall --top-module $(VERILATOR_TOP) $(VSRC)

clean:
	rm -rf $(BUILD_DIR)

include ../Makefile
