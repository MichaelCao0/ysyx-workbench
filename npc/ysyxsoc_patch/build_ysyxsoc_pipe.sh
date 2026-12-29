#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
NPC_DIR="$REPO_ROOT/npc"
ROOT="$REPO_ROOT"
SOC="$ROOT/ysyxSoC"
OUT="$NPC_DIR/build/ysyxsoc_pipe"
VERILATOR="${VERILATOR:-$(command -v verilator || echo /usr/local/bin/verilator)}"
mkdir -p "$OUT"

# Strict -Wall lint check on our new/edited Verilog modules
echo "[lint] Checking -Wall on ysyx_26070001.v, mygpio_top_apb.v, mykbd_top_apb.v, myvga_top_apb.v..."
"$VERILATOR" --lint-only -Wall --top-module ysyx_26070001 \
  "$NPC_DIR/vsrc/rv32e_muldiv.v" \
  "$NPC_DIR/vsrc/rv32e_pipe_core.v" \
  "$NPC_DIR/vsrc/rv32e_icache.v" \
  "$NPC_DIR/vsrc/rv32e_dcache.v" \
  "$NPC_DIR/vsrc/rv32e_pipe_top.v" \
  "$NPC_DIR/vsrc/ysyx_26070001.v"

"$VERILATOR" --lint-only -Wall --top-module mygpio_top_apb "$SOC/perip/gpio/mygpio_top_apb.v"
"$VERILATOR" --lint-only -Wall --top-module mykbd_top_apb "$SOC/perip/kbd/mykbd_top_apb.v"
"$VERILATOR" --lint-only -Wall --top-module myvga_top_apb "$SOC/perip/vga/myvga_top_apb.v"

# Collect real ysyxSoC peripheral RTL sources
SOC_SRCS=(
  "$SOC/perip/tc_io.v"
  "$SOC/perip/bitrev/bitrev.v"
  "$SOC/perip/flash/flash.v"
  "$SOC/perip/gpio/mygpio_top_apb.v"
  "$SOC/perip/kbd/mykbd_top_apb.v"
  "$SOC/perip/vga/myvga_top_apb.v"
  "$SOC/perip/spi/rtl/spi_clgen.v"
  "$SOC/perip/spi/rtl/spi_shift.v"
  "$SOC/perip/spi/rtl/spi_top.v"
  "$SOC/perip/spi/rtl/spi_top_apb.v"
  "$SOC/perip/uart16550/rtl/raminfr.v"
  "$SOC/perip/uart16550/rtl/uart_rfifo.v"
  "$SOC/perip/uart16550/rtl/uart_tfifo.v"
  "$SOC/perip/uart16550/rtl/uart_sync_flops.v"
  "$SOC/perip/uart16550/rtl/uart_receiver.v"
  "$SOC/perip/uart16550/rtl/uart_transmitter.v"
  "$SOC/perip/uart16550/rtl/uart_regs.v"
  "$SOC/perip/uart16550/rtl/uart_top_apb.v"
  "$SOC/perip/psram/psram_core.sv"
  "$SOC/perip/psram/psram.sv"
  "$SOC/perip/psram/ESP_PSRAM64H.sv"
)

CPU_SRCS=(
  "$NPC_DIR/vsrc/rv32e_muldiv.v"
  "$NPC_DIR/vsrc/rv32e_pipe_core.v"
  "$NPC_DIR/vsrc/rv32e_icache.v"
  "$NPC_DIR/vsrc/rv32e_dcache.v"
  "$NPC_DIR/vsrc/rv32e_pipe_top.v"
  "$NPC_DIR/vsrc/ysyx_26070001.v"
  "$NPC_DIR/vsrc/ysyxsoc_axi4_top.v"
)

INCS=(
  "-I$SOC/perip/spi/rtl"
  "-I$SOC/perip/uart16550/rtl"
  "-I$SOC/perip/psram"
)

echo "[lint] Checking -Wall warnings in ysyxsoc_axi4_top.v and spi_top_apb.v..."
LINT_OUT=$("$VERILATOR" --lint-only -Wall -Wno-fatal \
  --top-module ysyxsoc_axi4_top \
  --timescale 1ns/1ns --no-timing \
  -D__VERILOG__ -DPDK_BEHAV -D__UART_TO_CONSOLE__ \
  "${INCS[@]}" "${SOC_SRCS[@]}" "${CPU_SRCS[@]}" 2>&1 || true)
OUR_WARNS=$(printf '%s\n' "$LINT_OUT" | grep -E "ysyx_26070001\.v|ysyxsoc_axi4_top\.v|spi_top_apb\.v|mygpio_top_apb\.v|mykbd_top_apb\.v|myvga_top_apb\.v" || true)
if [[ -n "$OUR_WARNS" ]]; then
  echo "[lint] Warnings in our Verilog files:"
  printf '%s\n' "$OUR_WARNS"
  exit 1
fi
echo "[lint] 0 warnings across ysyx_26070001.v, ysyxsoc_axi4_top.v, spi_top_apb.v, mygpio_top_apb.v, mykbd_top_apb.v, myvga_top_apb.v!"

echo "[build] Compiling Vysyxsoc_pipe..."
"$VERILATOR" --cc --exe --build -j 0 -Wno-fatal \
  --top-module ysyxsoc_axi4_top \
  --timescale 1ns/1ns --no-timing \
  -D__VERILOG__ -DPDK_BEHAV -D__UART_TO_CONSOLE__ \
  --Mdir "$OUT/obj_dir" -o "$OUT/Vysyxsoc_pipe" \
  -CFLAGS "-O2" -LDFLAGS "-ldl" \
  "${INCS[@]}" "${SOC_SRCS[@]}" "${CPU_SRCS[@]}" \
  "$NPC_DIR/csrc/ysyxsoc_pipe.cpp"

echo "[ok] Built $OUT/Vysyxsoc_pipe"
