#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
cd "$SCRIPT_DIR"
mkdir -p build
gunzip -c ../e8_backend/signoff/npc_signoff_netlist.v.gz > build/npc_sim.v
python3 ../e8_iverilog/bin2hex.py build/netlist_write.bin > build/program.hex
PDK="${ICS55_PDK_STDCELL:-$REPO_ROOT/third-party/icsprout55-pdk/IP/STD_cell/ics55_LLSC_H7C_V1p10C100}"
iverilog -g2012 -s tb_netlist -o build/tb_netlist tb_netlist.v build/npc_sim.v physical_cells_stub.v signoff_bus_wrapper.v "$PDK/ics55_LLSC_H7CL/verilog/ics55_LLSC_H7CL.v" "$PDK/ics55_LLSC_H7CR/verilog/ics55_LLSC_H7CR.v"
cd build && vvp tb_netlist
