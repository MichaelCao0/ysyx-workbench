#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
NPC_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
ROOT=$(cd "$NPC_DIR/.." && pwd)
SOC="$ROOT/ysyxSoC"
export NVBOARD_HOME="${NVBOARD_HOME:-$ROOT/nvboard}"
OUT="$NPC_DIR/build/ysyxsoc"
mkdir -p "$OUT"

if [[ ! -f "$NVBOARD_HOME/build/nvboard.a" ]]; then
  make -C "$NVBOARD_HOME" nvboard-archive
fi

AUTO_BIND="$OUT/auto_bind.cpp"
python3 "$NVBOARD_HOME/scripts/auto_pin_bind.py" "$NPC_DIR/constr/ysyxsoc.nxdc" "$AUTO_BIND"

mapfile -t SOCSRC < <(find "$SOC/perip" -type f \( -name '*.v' -o -name '*.sv' \) | sort)
mapfile -t INCDIRS < <(find "$SOC/perip" -type d | sort)
INCS=(); for d in "${INCDIRS[@]}"; do INCS+=("-I$d"); done

/usr/local/bin/verilator --cc --exe --build -j 0 -Wno-fatal --top-module SimTop \
  --timescale 1ns/1ns --no-timing -D__VERILOG__ -DPDK_BEHAV -D__UART_TO_CONSOLE__ -DYSYXSOC_DPI_TRAP \
  --Mdir "$OUT/obj_dir" -o "$OUT/VSimTop" \
  -CFLAGS "-I$NVBOARD_HOME/usr/include -I/usr/include/SDL2" \
  -LDFLAGS "$NVBOARD_HOME/build/nvboard.a -lSDL2 -lSDL2_image -lSDL2_ttf" \
  "${INCS[@]}" "${SOCSRC[@]}" \
  "$SOC/ready-to-run/minirv/ElaborateTop.v" \
  "$NPC_DIR/vsrc/minirv_bus.v" \
  "$NPC_DIR/vsrc/ysyx_michaelcao.v" \
  "$NPC_DIR/csrc/ysyxsoc.cpp" \
  "$AUTO_BIND"
