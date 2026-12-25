#!/usr/bin/env bash
set -euo pipefail

NPC_DIR="$(cd "$(dirname "$0")" && pwd)"
VSRC="$NPC_DIR/vsrc"
CSRC="$NPC_DIR/csrc"
BUILD_DIR="$NPC_DIR/build/rv32imac_linux"
OUT_BIN="$NPC_DIR/build/Vrv32imac_linux"

RTL_FILES=(
  "$VSRC/rv32e_muldiv.v"
  "$VSRC/rv32imac_rvc_dec.v"
  "$VSRC/rv32imac_mmu.v"
  "$VSRC/rv32imac_plic_clint.v"
  "$VSRC/rv32imac_core.v"
  "$VSRC/rv32imac_top.v"
)

mkdir -p "$BUILD_DIR"

echo "=== [1/3] Verilator --lint-only -Wall check ==="
verilator --lint-only -Wall --top-module rv32imac_top "${RTL_FILES[@]}"
echo "PASS: Verilator --lint-only -Wall (0 warnings)"

echo "=== [2/3] Yosys 0-latch synthesis check ==="
YOSYS_LOG="$BUILD_DIR/yosys_latch_check.log"
yosys -q -l "$YOSYS_LOG" -p "
  read_verilog ${RTL_FILES[*]};
  hierarchy -check -top rv32imac_top;
  proc;
  opt_clean;
  stat
"
if grep -E '\$(dlatch|adlatch|sr)' "$YOSYS_LOG"; then
  echo "FAIL: Yosys detected inferred latches!" >&2
  exit 1
fi
echo "PASS: Yosys 0-latch check (0 \$dlatch/\$adlatch/\$sr cells)"

echo "=== [3/3] Building Vrv32imac_linux (-O3) ==="
verilator --cc --exe --build -j "$(nproc)" \
  -O3 --x-assign 0 --x-initial 0 --noassert \
  --top-module rv32imac_top \
  --Mdir "$BUILD_DIR" \
  -o "$OUT_BIN" \
  -CFLAGS "-O3 -march=native -DNDEBUG" \
  -LDFLAGS "-ldl" \
  "${RTL_FILES[@]}" \
  "$CSRC/rv32imac_linux.cpp"

echo "PASS: Built $OUT_BIN"
