#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
cd "$SCRIPT_DIR"

NETLIST_GZ="${1:-$SCRIPT_DIR/signoff/rv32e_pipe_asic_top_signoff.v.gz}"
WORK="/tmp/ecc_b3_pipe/netlist_sim_work"
PDK="${ICS55_PDK_STDCELL:-$REPO_ROOT/third-party/icsprout55-pdk/IP/STD_cell/ics55_LLSC_H7C_V1p10C100}"
STD_L="$PDK/ics55_LLSC_H7CL/verilog/ics55_LLSC_H7CL.v"
STD_R="$PDK/ics55_LLSC_H7CR/verilog/ics55_LLSC_H7CR.v"

mkdir -p "$WORK" reports

echo "=== 1. Unpack post-DRC signoff netlist ==="
ls -lh "$NETLIST_GZ"
gunzip -c "$NETLIST_GZ" > "$WORK/rv32e_pipe_signoff.v"

# Check if top module in post-DRC netlist has split bit-ports (e.g. io_master_awaddr_0) or vector ports
head -n 30 "$WORK/rv32e_pipe_signoff.v"

# Auto-generate bus wrapper ONLY if ports were bit-blasted by splitnets -ports
python3 - "$WORK/rv32e_pipe_signoff.v" "$WORK/signoff_wrapper.v" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
m = re.search(r'module\s+rv32e_pipe_asic_top\s*\((.*?)\);', src, re.S)
assert m, "module rv32e_pipe_asic_top not found in netlist!"
ports = [p.strip() for p in m.group(1).split(',') if p.strip()]
has_split = any(re.search(r'io_master_awaddr_\d+', p) for p in ports)
if not has_split:
    print("Netlist already uses vector ports; no bus wrapper needed.")
    open(sys.argv[2], "w").write("// Direct vector ports in signoff netlist\n")
else:
    print(f"Netlist uses {len(ports)} split scalar ports; generating bus wrapper.")
    # Rename netlist module to rv32e_pipe_asic_top_flat and wrap it as rv32e_pipe_asic_top
    src2 = re.sub(r'\bmodule\s+rv32e_pipe_asic_top\b', 'module rv32e_pipe_asic_top_flat', src, count=1)
    open(sys.argv[1], "w").write(src2)
    conns = []
    for p in ports:
        # Handle escaped names like \io_master_awaddr[0] or underscore names like io_master_awaddr_0
        pm = re.match(r'^(.+)_(\d+)$', p)
        if pm and pm.group(1) in {
            'io_master_awaddr','io_master_awid','io_master_awlen','io_master_awsize','io_master_awburst',
            'io_master_wdata','io_master_wstrb','io_master_bresp','io_master_bid',
            'io_master_araddr','io_master_arid','io_master_arlen','io_master_arsize','io_master_arburst',
            'io_master_rresp','io_master_rdata','io_master_rid',
            'io_slave_awaddr','io_slave_awid','io_slave_awlen','io_slave_awsize','io_slave_awburst',
            'io_slave_wdata','io_slave_wstrb','io_slave_bresp','io_slave_bid',
            'io_slave_araddr','io_slave_arid','io_slave_arlen','io_slave_arsize','io_slave_arburst',
            'io_slave_rresp','io_slave_rdata','io_slave_rid'
        }:
            conns.append(f"    .{p} ({pm.group(1)}[{pm.group(2)}])")
        else:
            conns.append(f"    .{p} ({p})")
    wrap = """module rv32e_pipe_asic_top (
  input          clock,
  input          reset,
  input          io_interrupt,
  input          io_master_awready,
  output         io_master_awvalid,
  output [31:0]  io_master_awaddr,
  output [3:0]   io_master_awid,
  output [7:0]   io_master_awlen,
  output [2:0]   io_master_awsize,
  output [1:0]   io_master_awburst,
  input          io_master_wready,
  output         io_master_wvalid,
  output [31:0]  io_master_wdata,
  output [3:0]   io_master_wstrb,
  output         io_master_wlast,
  output         io_master_bready,
  input          io_master_bvalid,
  input  [1:0]   io_master_bresp,
  input  [3:0]   io_master_bid,
  input          io_master_arready,
  output         io_master_arvalid,
  output [31:0]  io_master_araddr,
  output [3:0]   io_master_arid,
  output [7:0]   io_master_arlen,
  output [2:0]   io_master_arsize,
  output [1:0]   io_master_arburst,
  output         io_master_rready,
  input          io_master_rvalid,
  input  [1:0]   io_master_rresp,
  input  [31:0]  io_master_rdata,
  input          io_master_rlast,
  input  [3:0]   io_master_rid,
  output         io_slave_awready,
  input          io_slave_awvalid,
  input  [31:0]  io_slave_awaddr,
  input  [3:0]   io_slave_awid,
  input  [7:0]   io_slave_awlen,
  input  [2:0]   io_slave_awsize,
  input  [1:0]   io_slave_awburst,
  output         io_slave_wready,
  input          io_slave_wvalid,
  input  [31:0]  io_slave_wdata,
  input  [3:0]   io_slave_wstrb,
  input          io_slave_wlast,
  input          io_slave_bready,
  output         io_slave_bvalid,
  output [1:0]   io_slave_bresp,
  output [3:0]   io_slave_bid,
  output         io_slave_arready,
  input          io_slave_arvalid,
  input  [31:0]  io_slave_araddr,
  input  [3:0]   io_slave_arid,
  input  [7:0]   io_slave_arlen,
  input  [2:0]   io_slave_arsize,
  input  [1:0]   io_slave_arburst,
  input          io_slave_rready,
  output         io_slave_rvalid,
  output [1:0]   io_slave_rresp,
  output [31:0]  io_slave_rdata,
  output         io_slave_rlast,
  output [3:0]   io_slave_rid
);
  rv32e_pipe_asic_top_flat u_flat (
""" + ",\n".join(conns) + "\n  );\nendmodule\n"
    open(sys.argv[2], "w").write(wrap)
PY

echo "=== 2. Assemble RV32EM test program (b3_test.S) ==="
riscv64-linux-gnu-gcc -march=rv32em -mabi=ilp32e -nostdlib -nostartfiles \
  -Wl,-Ttext=0x80000000 -Wl,--build-id=none \
  -o "$WORK/b3_test.elf" b3_test.S
riscv64-linux-gnu-objcopy -O binary -j .text "$WORK/b3_test.elf" "$WORK/b3_test.bin"
python3 bin2hex.py "$WORK/b3_test.bin" > "$WORK/program.hex"

echo "=== 3. Post-DRC Gate-Level Netlist Simulation: Verilator ==="
verilator --cc --exe --build -j 4 -Wno-fatal \
  --top-module rv32e_pipe_asic_top --prefix Vrv32e_pipe_asic_top \
  --timescale 1ns/1ns --no-timing -D__VERILATOR__ -Dfunctional \
  --Mdir "$WORK/obj_dir" -o "$WORK/Vnetlist" \
  netlist_sim.cpp "$WORK/signoff_wrapper.v" "$WORK/rv32e_pipe_signoff.v" \
  physical_cells_stub.v "$STD_L" "$STD_R"
"$WORK/Vnetlist" "$WORK/b3_test.bin" | tee reports/netlist_verilator.log

echo "=== 4. Post-DRC Gate-Level Netlist Simulation: iverilog 4-state (X/Z) ==="
iverilog -g2012 -Dfunctional -s tb_netlist -o "$WORK/tb_netlist" \
  tb_netlist.v "$WORK/signoff_wrapper.v" "$WORK/rv32e_pipe_signoff.v" \
  physical_cells_stub.v "$STD_L" "$STD_R"
(cd "$WORK" && vvp tb_netlist) | tee reports/netlist_iverilog_4state.log
