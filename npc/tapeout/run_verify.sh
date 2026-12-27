#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKBENCH_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_DIR="/tmp/tapeout_sim"
OBJ_DIR="$BUILD_DIR/obj_dir"
SIM_BIN="$BUILD_DIR/Vysyx_26070001"

echo "=================================================================="
echo "  Stage 1: Automated Tapeout Gate Checks (check_tapeout.sh)"
echo "=================================================================="
"$SCRIPT_DIR/check_tapeout.sh"

echo ""
echo "=================================================================="
echo "  Stage 2: Build Verilator TB on EXACT Single-File ysyx_26070001.v"
echo "=================================================================="
rm -rf "$BUILD_DIR"
mkdir -p "$OBJ_DIR"

verilator --cc --exe --build -j "$(nproc)" \
  -O3 -Wall --x-assign 0 --x-initial 0 \
  -GRESET_PC=32\'h80000000 \
  --top-module ysyx_26070001 \
  --Mdir "$OBJ_DIR" \
  -o "$SIM_BIN" \
  -CFLAGS "-O3 -DNDEBUG" \
  "$SCRIPT_DIR/tb_probe.vlt" \
  "$SCRIPT_DIR/ysyx_26070001.v" \
  "$SCRIPT_DIR/tb_tapeout.cpp"

echo "Built $SIM_BIN"

echo ""
echo "=================================================================="
echo "  Stage 3: Test 1 - Open Address Space + Ext CLINT IRQ + DECERR"
echo "=================================================================="
CC_PREFIX="riscv64-linux-gnu"
if ! command -v "${CC_PREFIX}-gcc" >/dev/null 2>&1; then
  CC_PREFIX="riscv64-unknown-elf"
fi

cat > "$BUILD_DIR/open_addr.ld" <<'LDEOF'
ENTRY(_start)
SECTIONS {
  . = 0x80000000;
  .text : {
    *(.text.start)
    *(.text*)
  }
  .rodata : { *(.rodata*) }
  .data : { *(.data*) }
  .bss : { *(.bss*) }
  /DISCARD/ : { *(.note*) *(.comment*) *(.eh_frame*) }
}
LDEOF

"${CC_PREFIX}-gcc" -march=rv32e_zicsr -mabi=ilp32e -fno-pic -fno-pie -no-pie -static \
  -nostdlib -nostartfiles -Wl,--build-id=none -Wl,--no-warn-rwx-segments \
  -T "$BUILD_DIR/open_addr.ld" \
  "$SCRIPT_DIR/open_addr_test.S" -o "$BUILD_DIR/open_addr_test.elf"
"${CC_PREFIX}-objcopy" -O binary "$BUILD_DIR/open_addr_test.elf" "$BUILD_DIR/open_addr_test.bin"

"$SIM_BIN" "$BUILD_DIR/open_addr_test.bin" --rand-delay --open-addr-check --max-cycles 2000000

echo ""
echo "=================================================================="
echo "  Stage 4: Test 2 - Full MicroBench (mainargs=test) --rand-delay"
echo "=================================================================="
MICROBENCH_BIN="$WORKBENCH_DIR/am-kernels/benchmarks/microbench/build/microbench-riscv32e-npc.bin"
if [[ ! -f "$MICROBENCH_BIN" ]]; then
  echo "FAIL: Missing MicroBench binary $MICROBENCH_BIN" >&2
  exit 1
fi
"$SIM_BIN" "$MICROBENCH_BIN" --rand-delay --microbench-check --max-cycles 200000000

echo ""
echo "=================================================================="
echo "  Stage 5: Test 3 - All 46 riscv-tests (38 rv32ui + 8 rv32um)"
echo "=================================================================="
RISCV_TESTS_DIR="$WORKBENCH_DIR/riscv-tests/build"
TOTAL=0
PASSED=0
FAILED_LIST=""
TOTAL_CYCLES=0
TOTAL_CHECKS=0

for bin in "$RISCV_TESTS_DIR"/*-riscv32e-npc.bin; do
  name="$(basename "$bin" -riscv32e-npc.bin)"
  TOTAL=$((TOTAL + 1))
  out="$("$SIM_BIN" "$bin" --rand-delay --max-cycles 5000000 2>&1)" || {
    echo "  [FAIL] $name"
    echo "$out"
    FAILED_LIST="$FAILED_LIST $name"
    continue
  }
  PASSED=$((PASSED + 1))
  cyc="$(echo "$out" | sed -n 's/.*cycles=\([0-9]*\).*/\1/p')"
  chk="$(echo "$out" | sed -n 's/.*axi_checks=\([0-9]*\).*/\1/p')"
  TOTAL_CYCLES=$((TOTAL_CYCLES + ${cyc:-0}))
  TOTAL_CHECKS=$((TOTAL_CHECKS + ${chk:-0}))
  printf "  [PASS %2d] %-8s (%s)\n" "$PASSED" "$name" "$out"
done

echo ""
echo "=================================================================="
echo "  riscv-tests Summary: $PASSED / $TOTAL PASS (total_cycles=$TOTAL_CYCLES, total_axi_checks=$TOTAL_CHECKS, 0 violations)"
echo "=================================================================="
if [[ "$PASSED" -ne 46 || "$TOTAL" -ne 46 || -n "$FAILED_LIST" ]]; then
  echo "FAIL: Expected 46/46 riscv-tests to pass! Failed:$FAILED_LIST" >&2
  exit 1
fi

echo "ALL TAPEOUT VERIFICATION TESTS PASSED!"
