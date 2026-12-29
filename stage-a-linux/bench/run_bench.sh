#!/usr/bin/env bash
set -euo pipefail

BENCH_DIR="$(cd "$(dirname "$0")" && pwd)"
STAGE_DIR="$(cd "$BENCH_DIR/.." && pwd)"
REPO_ROOT="$(cd "$STAGE_DIR/.." && pwd)"
FW="$STAGE_DIR/out/fw_payload_bench.bin"
NEMU="${NEMU_BIN:-$REPO_ROOT/nemu/build/riscv32-linux-nemu}"
NEMU_SO="${NEMU_SO:-$REPO_ROOT/nemu/build/riscv32-linux-nemu-so}"
NPC="${NPC_BIN:-$REPO_ROOT/npc/build/Vrv32imac_linux}"

if [ ! -f "$FW" ]; then
  echo "ERROR: $FW not found. Run ./bench/build_bench.sh first." >&2
  exit 1
fi

require_exec() {
  local path="$1"
  local hint="$2"
  if [ ! -x "$path" ]; then
    echo "ERROR: required executable not found or not executable: $path" >&2
    echo "       $hint" >&2
    exit 1
  fi
}

require_file() {
  local path="$1"
  local hint="$2"
  if [ ! -f "$path" ]; then
    echo "ERROR: required file not found: $path" >&2
    echo "       $hint" >&2
    exit 1
  fi
}

MODE="${1:-npc-diff}"

run_nemu() {
  require_exec "$NEMU" "Build riscv32-linux-nemu first (make -C $REPO_ROOT/nemu)."
  local max_inst="${NEMU_MAX_INST:-250000000}"
  echo "================ [NEMU] Linux 6.6.75 Dhrystone (10000) + CoreMark (50) ================"
  "$NEMU" -b --log=/dev/null \
    --max-inst="$max_inst" \
    --uart-rx='dhrystone\ncoremark\npoweroff\n' \
    "$FW"
}

run_nemu_long() {
  require_exec "$NEMU" "Build riscv32-linux-nemu first (make -C $REPO_ROOT/nemu)."
  local max_inst="${NEMU_LONG_MAX_INST:-2000000000}"
  echo "================ [NEMU-LONG] Linux 6.6.75 Dhrystone (200000) + CoreMark (2000) ================"
  "$NEMU" -b --log=/dev/null \
    --max-inst="$max_inst" \
    --uart-rx='dhrystone 200000\ncoremark 2000\npoweroff\n' \
    "$FW"
}

run_npc() {
  require_exec "$NPC" "Build Vrv32imac_linux first (make -C $REPO_ROOT/npc)."
  local max_inst="${NPC_MAX_INST:-250000000}"
  echo "================ [NPC] Vrv32imac_linux (no DiffTest) Dhrystone (10000) + CoreMark (50) ================"
  "$NPC" \
    --max-inst="$max_inst" \
    --uart-rx='dhrystone\ncoremark\npoweroff\n' \
    --perf \
    "$FW"
}

run_npc_diff() {
  require_exec "$NPC" "Build Vrv32imac_linux first (make -C $REPO_ROOT/npc)."
  require_file "$NEMU_SO" "Build riscv32-linux-nemu-so first (make -C $REPO_ROOT/nemu)."
  local max_inst="${NPC_MAX_INST:-250000000}"
  echo "================ [NPC+DIFFTEST] Vrv32imac_linux + Live NEMU DiffTest ================"
  "$NPC" \
    --diff="$NEMU_SO" \
    --max-inst="$max_inst" \
    --uart-rx='dhrystone\ncoremark\npoweroff\n' \
    --perf \
    "$FW"
}

case "$MODE" in
  nemu)      run_nemu ;;
  nemu-long) run_nemu_long ;;
  npc)       run_npc ;;
  npc-diff)  run_npc_diff ;;
  all)       run_nemu; echo ""; run_nemu_long; echo ""; run_npc_diff ;;
  *) echo "Usage: $0 [nemu|nemu-long|npc|npc-diff|all]" >&2; exit 1 ;;
esac
