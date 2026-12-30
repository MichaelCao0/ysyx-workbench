#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
export PATH="/usr/local/bin:$PATH"
VERILATOR="${VERILATOR:-$(command -v verilator)}"

MODE="netlist"
NETLIST_GZ="$SCRIPT_DIR/signoff/rv32imac_asic_slim_signoff.v.gz"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --rtl)
      MODE="rtl"
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--rtl] [path/to/rv32imac_asic_slim_signoff.v.gz]"
      exit 0
      ;;
    *)
      NETLIST_GZ="$1"
      shift
      ;;
  esac
done

WORK="/tmp/a_netlist_sim"
trap 'rm -rf "$WORK"' EXIT
rm -rf "$WORK"
mkdir -p "$WORK" "$SCRIPT_DIR/reports"

PDK="${ICS55_PDK_STDCELL:-$REPO_ROOT/third-party/icsprout55-pdk/IP/STD_cell/ics55_LLSC_H7C_V1p10C100}"
STD_L="$PDK/ics55_LLSC_H7CL/verilog/ics55_LLSC_H7CL.v"
STD_R="$PDK/ics55_LLSC_H7CR/verilog/ics55_LLSC_H7CR.v"

JOBS="$(nproc 2>/dev/null || echo 4)"
if [[ "$JOBS" -gt 8 ]]; then
  JOBS=8
fi

echo "=== 1. Assemble RV32IMAC + Sv32 test program (a_netlist_test.S) ==="
if command -v riscv64-linux-gnu-gcc >/dev/null 2>&1; then
  RV_CC="riscv64-linux-gnu-gcc"
  RV_OBJCOPY="riscv64-linux-gnu-objcopy"
elif command -v riscv64-unknown-elf-gcc >/dev/null 2>&1; then
  RV_CC="riscv64-unknown-elf-gcc"
  RV_OBJCOPY="riscv64-unknown-elf-objcopy"
else
  echo "ERROR: neither riscv64-linux-gnu-gcc nor riscv64-unknown-elf-gcc found in PATH." >&2
  exit 1
fi
"$RV_CC" -march=rv32imac_zicsr_zifencei -mabi=ilp32 \
  -fno-pic -fno-pie -no-pie -nostdlib -nostartfiles \
  -Wl,-Ttext=0x80000000 -Wl,--build-id=none \
  -o "$WORK/a_netlist_test.elf" "$SCRIPT_DIR/a_netlist_test.S"
"$RV_OBJCOPY" -O binary -j .text "$WORK/a_netlist_test.elf" "$WORK/a_netlist_test.bin"
BIN_SIZE="$(stat -c%s "$WORK/a_netlist_test.bin")"
echo "Assembled a_netlist_test.bin: ${BIN_SIZE} bytes"
if [[ "$BIN_SIZE" -ge 16384 ]]; then
  echo "ERROR: a_netlist_test.bin (${BIN_SIZE} B) overlaps Sv32 page table at 0x8000_4000!" >&2
  exit 1
fi
python3 "$SCRIPT_DIR/bin2hex.py" "$WORK/a_netlist_test.bin" > "$WORK/program.hex"

DUT_FILES=()
if [[ "$MODE" == "rtl" ]]; then
  echo "=== 2. Mode: RTL pre-synthesis verification (filelist.f) ==="
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="$(echo "$line" | xargs)"
    [[ -z "$line" ]] && continue
    if [[ "$line" == /* ]]; then
      DUT_FILES+=("$line")
    else
      DUT_FILES+=("$SCRIPT_DIR/$line")
    fi
  done < "$SCRIPT_DIR/filelist.f"
  VLOG_OUT="$SCRIPT_DIR/reports/rtl_verilator.log"
  ILOG_OUT="$SCRIPT_DIR/reports/rtl_iverilog_4state.log"
  EXTRA_VFLAGS=()
else
  echo "=== 2. Mode: Post-DRC gate-level netlist verification ==="
  if [[ ! -f "$NETLIST_GZ" ]]; then
    echo "ERROR: Signoff netlist not found: $NETLIST_GZ" >&2
    exit 1
  fi
  ls -lh "$NETLIST_GZ"
  if [[ "$NETLIST_GZ" == *.gz ]]; then
    gunzip -c "$NETLIST_GZ" > "$WORK/rv32imac_asic_slim_signoff.v"
  else
    cp "$NETLIST_GZ" "$WORK/rv32imac_asic_slim_signoff.v"
  fi
  head -n 30 "$WORK/rv32imac_asic_slim_signoff.v"

  # Auto-generate vector bus wrapper if ECC/Yosys splitnets bit-blasted top ports
  python3 - "$WORK/rv32imac_asic_slim_signoff.v" "$WORK/signoff_wrapper.v" <<'PY'
import re, sys

src = open(sys.argv[1]).read()
m = re.search(r'module\s+rv32imac_asic_slim\s*\((.*?)\);', src, re.S)
assert m, "module rv32imac_asic_slim not found in netlist!"
raw_ports = [p.strip() for p in m.group(1).split(',') if p.strip()]

# Vector ports and their (lsb, msb) ranges on rv32imac_asic_slim
VEC_PORTS = {
    'io_ext_irq':     (1, 31),
    'io_ic_paddr_w':  (2, 31),
    'io_ic_rdata':    (0, 31),
    'io_ic_rdata_hi': (0, 31),
    'io_dc_paddr':    (0, 31),
    'io_dc_wdata':    (0, 31),
    'io_dc_wstrb':    (0, 3),
    'io_dc_size':     (0, 1),
    'io_dc_rdata':    (0, 31),
    'io_ptw_addr':    (0, 31),
    'io_ptw_rdata':   (0, 31),
}

def parse_bit_port(p):
    # Matches io_dc_paddr_0 OR \io_dc_paddr[0]
    m1 = re.match(r'^\\([A-Za-z0-9_]+)\[(\d+)\]$', p)
    if m1 and m1.group(1) in VEC_PORTS:
        return (m1.group(1), int(m1.group(2)), p + ' ')
    m2 = re.match(r'^([A-Za-z0-9_]+)_(\d+)$', p)
    if m2 and m2.group(1) in VEC_PORTS:
        return (m2.group(1), int(m2.group(2)), p)
    return None

parsed = [(p, parse_bit_port(p)) for p in raw_ports]
has_split = any(info is not None for _, info in parsed)

if not has_split:
    print("Netlist already uses vector ports; no bus wrapper needed.")
    open(sys.argv[2], "w").write("// Direct vector ports in signoff netlist\n")
else:
    print(f"Netlist uses {len(raw_ports)} split scalar ports; generating bus wrapper.")
    # Determine per-bus min index in netlist to map [31:1]/[31:2] cleanly whether 0-based or LSB-based
    bus_indices = {}
    for _, info in parsed:
        if info is not None:
            bus, idx, _ = info
            bus_indices.setdefault(bus, []).append(idx)

    bus_offset = {}
    for bus, (lsb, msb) in VEC_PORTS.items():
        idxs = bus_indices.get(bus, [])
        if not idxs:
            continue
        mn, mx = min(idxs), max(idxs)
        width = msb - lsb + 1
        if mn == lsb and mx == msb:
            bus_offset[bus] = 0
        elif mn == 0 and mx == width - 1:
            bus_offset[bus] = lsb
        else:
            raise SystemExit(f"Unexpected index range [{mx}:{mn}] for {bus} (expected [{msb}:{lsb}] or [{width-1}:0])")

    src2 = re.sub(r'\bmodule\s+rv32imac_asic_slim\b', 'module rv32imac_asic_slim_flat', src, count=1)
    open(sys.argv[1], "w").write(src2)

    conns = []
    for p, info in parsed:
        if info is not None:
            bus, idx, port_tok = info
            vidx = idx + bus_offset[bus]
            conns.append(f"    .{port_tok} ({bus}[{vidx}])")
        else:
            conns.append(f"    .{p} ({p})")

    wrap = """module rv32imac_asic_slim (
  input         clock,
  input         reset,
  input  [31:1] io_ext_irq,
  output        io_ic_req,
  output [31:2] io_ic_paddr_w,
  output        io_ic_cancel,
  input         io_ic_valid,
  input  [31:0] io_ic_rdata,
  input         io_ic_next_valid,
  input  [31:0] io_ic_rdata_hi,
  input         io_ic_err,
  output        io_dc_req,
  output        io_dc_we,
  output [31:0] io_dc_paddr,
  output [31:0] io_dc_wdata,
  output [3:0]  io_dc_wstrb,
  output [1:0]  io_dc_size,
  input         io_dc_valid,
  input  [31:0] io_dc_rdata,
  input         io_dc_err,
  output        io_ptw_req,
  output [31:0] io_ptw_addr,
  input         io_ptw_valid,
  input  [31:0] io_ptw_rdata,
  input         io_ptw_err,
  output        io_fencei_req,
  input         io_fencei_done
);
  rv32imac_asic_slim_flat u_flat (
""" + ",\n".join(conns) + "\n  );\nendmodule\n"
    open(sys.argv[2], "w").write(wrap)
PY

  DUT_FILES=(
    "$WORK/signoff_wrapper.v"
    "$WORK/rv32imac_asic_slim_signoff.v"
    "$SCRIPT_DIR/physical_cells_stub.v"
    "$STD_L"
    "$STD_R"
  )
  VLOG_OUT="$SCRIPT_DIR/reports/netlist_verilator.log"
  ILOG_OUT="$SCRIPT_DIR/reports/netlist_iverilog_4state.log"
  EXTRA_VFLAGS=(-Dfunctional)
fi

echo "=== 3. Simulation: Verilator ($MODE) ==="
"$VERILATOR" --cc --exe --build -j "$JOBS" -Wno-fatal \
  --top-module rv32imac_asic_slim --prefix Vrv32imac_asic_slim \
  --timescale 1ns/1ns --no-timing -D__VERILATOR__ ${EXTRA_VFLAGS[@]+"${EXTRA_VFLAGS[@]}"} \
  --Mdir "$WORK/obj_dir" -o "$WORK/Vnetlist" \
  "$SCRIPT_DIR/netlist_sim.cpp" "${DUT_FILES[@]}"
"$WORK/Vnetlist" "$WORK/a_netlist_test.bin" | tee "$VLOG_OUT"

echo "=== 4. Simulation: iverilog 4-state X/Z ($MODE) ==="
iverilog -g2012 ${EXTRA_VFLAGS[@]+"${EXTRA_VFLAGS[@]}"} -s tb_netlist -o "$WORK/tb_netlist" \
  "$SCRIPT_DIR/tb_netlist.v" "${DUT_FILES[@]}"
(cd "$WORK" && vvp tb_netlist) | tee "$ILOG_OUT"

echo "=== ALL $MODE SIMULATIONS PASSED ==="
