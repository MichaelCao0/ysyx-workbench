include $(AM_HOME)/scripts/isa/riscv.mk
include $(AM_HOME)/scripts/platform/npc.mk
COMMON_CFLAGS += -march=rv32e_zicsr -mabi=ilp32e  # overwrite
LDFLAGS       += -melf32lriscv                    # overwrite

AM_SRCS += riscv/npc/libgcc/div.S \
           riscv/npc/libgcc/muldi3.S \
           riscv/npc/libgcc/multi3.c \
           riscv/npc/libgcc/ashldi3.c \
           riscv/npc/libgcc/unused.c

NEMU_DIFF_SO ?= $(abspath $(AM_HOME)/../nemu/build/riscv32-nemu-interpreter-so)
DIFF_FLAG := $(if $(wildcard $(NEMU_DIFF_SO)),--diff $(NEMU_DIFF_SO),)

run: insert-arg
	@$(NPC_HOME)/build/rv32e_npc/Vrv32e_npc $(IMAGE).bin $(DIFF_FLAG) $(NPC_ARGS)
