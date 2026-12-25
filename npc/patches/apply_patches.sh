#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PATCH_DIR="$ROOT/npc/patches"

if [ -d "$ROOT/ysyxSoC/.git" ]; then
  echo "[patch] Applying ysyxsoc_perip_b1.patch to ysyxSoC..."
  git -C "$ROOT/ysyxSoC" apply --check "$PATCH_DIR/ysyxsoc_perip_b1.patch" 2>/dev/null \
    && git -C "$ROOT/ysyxSoC" apply "$PATCH_DIR/ysyxsoc_perip_b1.patch" \
    || echo "  (ysyxSoC patch already applied or diverged; skipped)"
fi

if [ -d "$ROOT/fceux-am/nes/rom" ]; then
  echo "[patch] Installing fceux_gen_demo_rom.py and generating ysyx_demo.nes..."
  cp "$PATCH_DIR/fceux_gen_demo_rom.py" "$ROOT/fceux-am/nes/rom/gen_demo_rom.py"
  python3 "$ROOT/fceux-am/nes/rom/gen_demo_rom.py" "$ROOT/fceux-am/nes/rom/ysyx_demo.nes"
fi

if [ -d "$ROOT/rt-thread-am/.git" ]; then
  echo "[patch] Applying rt_thread_am_b2.patch to rt-thread-am..."
  git -C "$ROOT/rt-thread-am" apply --check "$PATCH_DIR/rt_thread_am_b2.patch" 2>/dev/null \
    && git -C "$ROOT/rt-thread-am" apply "$PATCH_DIR/rt_thread_am_b2.patch" \
    || echo "  (rt-thread-am patch already applied or diverged; skipped)"
fi
echo "[patch] Done."
