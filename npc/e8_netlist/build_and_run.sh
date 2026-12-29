#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
cd "$SCRIPT_DIR"
mkdir -p build
gunzip -c ../e8_backend/signoff/npc_signoff_netlist.v.gz > build/npc_sim.v
PDK="${ICS55_PDK_STDCELL:-$REPO_ROOT/third-party/icsprout55-pdk/IP/STD_cell/ics55_LLSC_H7C_V1p10C100}"
verilator --cc --exe --build -j 0 -Wno-fatal --top-module ysyx_michaelcao_signoff_wrap --prefix Vysyx_michaelcao --timescale 1ns/1ns --no-timing -D__VERILATOR__ -Dfunctional --Mdir build/obj_dir -o "$PWD/build/Vnetlist" netlist_sim.cpp build/npc_sim.v physical_cells_stub.v signoff_bus_wrapper.v "$PDK/ics55_LLSC_H7CL/verilog/ics55_LLSC_H7CL.v" "$PDK/ics55_LLSC_H7CR/verilog/ics55_LLSC_H7CR.v"
riscv64-linux-gnu-gcc -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0x80000000 -Wl,--build-id=none -o build/netlist_write.elf netlist_write.S
riscv64-linux-gnu-objcopy -O binary -j .text build/netlist_write.elf build/netlist_write.bin
./build/Vnetlist build/netlist_write.bin "$@"

