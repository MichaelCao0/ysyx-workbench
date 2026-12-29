#!/usr/bin/env bash
set -euo pipefail
DIR=$(cd "$(dirname "$0")" && pwd)
E4=$(cd "$DIR/.." && pwd)
ROOT=$(cd "$E4/../.." && pwd)
export NVBOARD_HOME="${NVBOARD_HOME:-$ROOT/nvboard}"
OUT="$E4/build/nvboard_demo"
mkdir -p "$OUT"
if [[ ! -f "$NVBOARD_HOME/build/nvboard.a" ]]; then
  make -C "$NVBOARD_HOME" nvboard-archive
fi
python3 "$NVBOARD_HOME/scripts/auto_pin_bind.py" "$DIR/e4_nvboard.nxdc" "$OUT/auto_bind.cpp"
VERILATOR="${VERILATOR:-$(command -v verilator || echo /usr/local/bin/verilator)}"
"$VERILATOR" --cc --exe --build -j 0 -Wno-fatal --top-module e4_nvboard_top \
  --Mdir "$OUT/obj_dir" -o "$OUT/Ve4_nvboard_top" \
  -CFLAGS "-I$NVBOARD_HOME/usr/include -I/usr/include/SDL2" \
  -LDFLAGS "$NVBOARD_HOME/build/nvboard.a -lSDL2 -lSDL2_image -lSDL2_ttf" \
  "$E4/common/seven_seg_hex.v" \
  "$E4/exp02_decoder_encoder/priority_encoder8.v" \
  "$E4/exp03_alu/alu4.v" \
  "$E4/exp07_ps2_keyboard/ps2_byte_rx.v" \
  "$E4/exp07_ps2_keyboard/scancode_ascii_rom.v" \
  "$E4/exp07_ps2_keyboard/seg_display8.v" \
  "$E4/exp07_ps2_keyboard/keyboard_display.v" \
  "$E4/exp08_vga/vga_timing.v" \
  "$E4/exp08_vga/vga_anim_top.v" \
  "$DIR/e4_nvboard_top.v" \
  "$DIR/main.cpp" \
  "$OUT/auto_bind.cpp"
SDL_VIDEODRIVER=dummy "$OUT/Ve4_nvboard_top" --frames 15
echo "PASS e4_circuits nvboard_demo (15 frames)"
