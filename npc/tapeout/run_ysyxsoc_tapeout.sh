#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKBENCH_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SOC_DIR="$WORKBENCH_DIR/ysyxSoC"
BUILD_DIR="/tmp/ysyxsoc_tapeout_sim"
OBJ_DIR="$BUILD_DIR/obj_dir"
SIM_BIN="$BUILD_DIR/Vysyxsoc_tapeout"
VERILATOR="${VERILATOR:-$(command -v verilator || echo /usr/local/bin/verilator)}"

cleanup() {
  rm -rf "$BUILD_DIR"
}
trap cleanup EXIT

EXPECTED_PREFIX="ae3c0a5564bc"
CPU_FILE="$SCRIPT_DIR/ysyx_26070001.v"

echo "=================================================================="
echo "  Stage 0: Verify Unmodified Single-File ysyx_26070001.v SHA-256"
echo "=================================================================="
SHA_BEFORE="$(sha256sum "$CPU_FILE" | awk '{print $1}')"
echo "ysyx_26070001.v SHA-256 = $SHA_BEFORE"
if [[ "$SHA_BEFORE" != "${EXPECTED_PREFIX}"* ]]; then
  echo "FAIL: ysyx_26070001.v SHA-256 mismatch (expected prefix ${EXPECTED_PREFIX})" >&2
  exit 1
fi

SOC_SRCS=(
  "$SOC_DIR/perip/tc_io.v"
  "$SOC_DIR/perip/bitrev/bitrev.v"
  "$SOC_DIR/perip/flash/flash.v"
  "$SOC_DIR/perip/gpio/mygpio_top_apb.v"
  "$SOC_DIR/perip/kbd/mykbd_top_apb.v"
  "$SOC_DIR/perip/vga/myvga_top_apb.v"
  "$SOC_DIR/perip/spi/rtl/spi_clgen.v"
  "$SOC_DIR/perip/spi/rtl/spi_shift.v"
  "$SOC_DIR/perip/spi/rtl/spi_top.v"
  "$SOC_DIR/perip/spi/rtl/spi_top_apb.v"
  "$SOC_DIR/perip/uart16550/rtl/raminfr.v"
  "$SOC_DIR/perip/uart16550/rtl/uart_rfifo.v"
  "$SOC_DIR/perip/uart16550/rtl/uart_tfifo.v"
  "$SOC_DIR/perip/uart16550/rtl/uart_sync_flops.v"
  "$SOC_DIR/perip/uart16550/rtl/uart_receiver.v"
  "$SOC_DIR/perip/uart16550/rtl/uart_transmitter.v"
  "$SOC_DIR/perip/uart16550/rtl/uart_regs.v"
  "$SOC_DIR/perip/uart16550/rtl/uart_top_apb.v"
  "$SOC_DIR/perip/psram/psram_core.sv"
  "$SOC_DIR/perip/psram/psram.sv"
  "$SOC_DIR/perip/psram/ESP_PSRAM64H.sv"
)

INCS=(
  "-I$SOC_DIR/perip/spi/rtl"
  "-I$SOC_DIR/perip/uart16550/rtl"
  "-I$SOC_DIR/perip/psram"
)

echo ""
echo "=================================================================="
echo "  Stage 1: Verilator --lint-only -Wall on ysyxsoc_tapeout_top.v"
echo "           + Unmodified ysyx_26070001.v + Real ysyxSoC/perip/*"
echo "=================================================================="
LINT_OUT=$("$VERILATOR" --lint-only -Wall -Wno-fatal \
  --top-module ysyxsoc_tapeout_top \
  --timescale 1ns/1ns --no-timing \
  -D__VERILOG__ -DPDK_BEHAV \
  "${INCS[@]}" "${SOC_SRCS[@]}" \
  "$CPU_FILE" "$SCRIPT_DIR/ysyxsoc_tapeout_top.v" 2>&1 || true)

OUR_WARNS=$(printf '%s\n' "$LINT_OUT" | grep -E "ysyx_26070001\.v|ysyxsoc_tapeout_top\.v|spi_top_apb\.v|mygpio_top_apb\.v|mykbd_top_apb\.v|myvga_top_apb\.v" || true)
if [[ -n "$OUR_WARNS" ]]; then
  echo "FAIL: Verilator -Wall warnings detected in our RTL files:" >&2
  printf '%s\n' "$OUR_WARNS" >&2
  exit 1
fi
echo "[lint] PASS: 0 warnings in ysyx_26070001.v, ysyxsoc_tapeout_top.v, spi_top_apb.v, mygpio_top_apb.v, mykbd_top_apb.v, myvga_top_apb.v!"

echo ""
echo "=================================================================="
echo "  Stage 2: Build Vysyxsoc_tapeout (ONLY ysyx_26070001.v + real ysyxSoC)"
echo "=================================================================="
rm -rf "$BUILD_DIR"
mkdir -p "$OBJ_DIR"

# Note: intentionally omit -D__UART_TO_CONSOLE__ so 100% of UART output is decoded
# strictly from the real 8N1 serial bitstream on the uart_tx hardware pin!
"$VERILATOR" --cc --exe --build -j "$(nproc)" \
  -O3 -Wno-fatal \
  --top-module ysyxsoc_tapeout_top \
  --timescale 1ns/1ns --no-timing \
  -D__VERILOG__ -DPDK_BEHAV \
  --Mdir "$OBJ_DIR" \
  -o "$SIM_BIN" \
  -CFLAGS "-O3 -DNDEBUG" \
  "${INCS[@]}" "${SOC_SRCS[@]}" \
  "$SCRIPT_DIR/tb_probe.vlt" \
  "$CPU_FILE" \
  "$SCRIPT_DIR/ysyxsoc_tapeout_top.v" \
  "$SCRIPT_DIR/tb_ysyxsoc_tapeout.cpp"

echo "Built $SIM_BIN"

echo ""
echo "=================================================================="
echo "  Stage 3: Test 1 - Flash XIP Baremetal MEIP + UART 8N1 + GPIO"
echo "           + External CLINT/PLIC + Official Coupled AXI4ToAPB"
echo "=================================================================="
CC_PREFIX="riscv64-linux-gnu"
if ! command -v "${CC_PREFIX}-gcc" >/dev/null 2>&1; then
  CC_PREFIX="riscv64-unknown-elf"
fi

cat > "$BUILD_DIR/soc_meip.ld" <<'LDEOF'
ENTRY(_start)
SECTIONS {
  . = 0x30000000;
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

"${CC_PREFIX}-gcc" -march=rv32e_zicsr_zifencei -mabi=ilp32e -fno-pic -fno-pie -no-pie -static \
  -nostdlib -nostartfiles -Wl,--build-id=none -Wl,--no-warn-rwx-segments \
  -T "$BUILD_DIR/soc_meip.ld" \
  "$SCRIPT_DIR/soc_meip_test.S" -o "$BUILD_DIR/soc_meip_test.elf"
"${CC_PREFIX}-objcopy" -O binary "$BUILD_DIR/soc_meip_test.elf" "$BUILD_DIR/soc_meip_test.bin"

"$SIM_BIN" "$BUILD_DIR/soc_meip_test.bin" \
  --sw 0x5AA5 --meip-check --echo-uart --max-cycles 2000000

echo ""
echo "=================================================================="
echo "  Stage 4: Test 2 - All Prebuilt riscv32e-ysyxsoc cpu-tests"
echo "           (Real flash.v XIP -> FSBL -> ESP_PSRAM64H + AXI4ToAPB)"
echo "=================================================================="
CPU_TESTS_DIR="$WORKBENCH_DIR/am-kernels/tests/cpu-tests/build"
CPU_BINS=("$CPU_TESTS_DIR"/*-riscv32e-ysyxsoc.bin)
if [[ ${#CPU_BINS[@]} -eq 0 ]]; then
  echo "FAIL: No prebuilt *-riscv32e-ysyxsoc.bin binaries found in $CPU_TESTS_DIR" >&2
  exit 1
fi

TOTAL_CPU=0
PASS_CPU=0
for bin in "${CPU_BINS[@]}"; do
  name="$(basename "$bin" -riscv32e-ysyxsoc.bin)"
  TOTAL_CPU=$((TOTAL_CPU + 1))
  out="$("$SIM_BIN" "$bin" --verify-fsbl --max-cycles 50000000 2>&1)" || {
    echo "  [FAIL] $name"
    echo "$out"
    exit 1
  }
  PASS_CPU=$((PASS_CPU + 1))
  printf "  [PASS %d/%d] %-14s %s\n" "$PASS_CPU" "${#CPU_BINS[@]}" "$name" "$out"
done
echo "cpu-tests Summary: $PASS_CPU / $TOTAL_CPU PASS"

echo ""
echo "=================================================================="
echo "  Stage 5: Test 3 - Prebuilt MicroBench (mainargs=test)"
echo "           (10/10 Passed + MicroBench PASS decoded from 8N1 uart_tx)"
echo "=================================================================="
MICROBENCH_BIN="$WORKBENCH_DIR/am-kernels/benchmarks/microbench/build/microbench-riscv32e-ysyxsoc.bin"
if [[ ! -f "$MICROBENCH_BIN" ]]; then
  echo "FAIL: Missing MicroBench binary: $MICROBENCH_BIN" >&2
  exit 1
fi
"$SIM_BIN" "$MICROBENCH_BIN" \
  --verify-fsbl --microbench-check --echo-uart --max-cycles 200000000

echo ""
echo "=================================================================="
echo "  Stage 6: Test 4 - Prebuilt fceux-am (ysyx_demo.nes)"
echo "           (Flash XIP -> ESP_PSRAM64H + 11-bit PS/2 -> vga_r/g/b hash)"
echo "=================================================================="
FCEUX_BIN="$WORKBENCH_DIR/fceux-am/build/fceux-riscv32e-ysyxsoc.bin"
if [[ ! -f "$FCEUX_BIN" ]]; then
  echo "FAIL: Missing fceux-am binary: $FCEUX_BIN" >&2
  exit 1
fi
"$SIM_BIN" "$FCEUX_BIN" \
  --verify-fsbl \
  --ps2-schedule f2:23,f2:3b,f3:f0,f3:23,f3:f0,f3:3b \
  --max-fb-syncs 4 \
  --vga-hash-change-check \
  --max-cycles 200000000

echo ""
echo "=================================================================="
echo "  Stage 7: Re-verify ysyx_26070001.v SHA-256 Unchanged"
echo "=================================================================="
SHA_AFTER="$(sha256sum "$CPU_FILE" | awk '{print $1}')"
echo "ysyx_26070001.v SHA-256 = $SHA_AFTER"
if [[ "$SHA_AFTER" != "$SHA_BEFORE" ]]; then
  echo "FAIL: ysyx_26070001.v was modified during run!" >&2
  exit 1
fi

echo ""
echo "ALL SINGLE-FILE TAPEOUT YSYXSOC HARDWARE TESTS PASSED!"
