#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
ROOT="$REPO_ROOT"
PATCH_DIR="$SCRIPT_DIR"

apply_git_patch() {
  local repo="$1"
  local patch_file="$2"
  local label="$3"
  if [ ! -d "$repo/.git" ] && [ ! -f "$repo/.git" ]; then
    return 0
  fi
  if git -C "$repo" apply --check "$patch_file" 2>/dev/null; then
    echo "[patch] Applying $label..."
    git -C "$repo" apply "$patch_file"
  elif git -C "$repo" apply --reverse --check "$patch_file" 2>/dev/null; then
    echo "[patch] $label already applied; skipped."
  else
    echo "[patch] $label diverged or not applicable; skipped."
  fi
}

apply_git_patch "$ROOT/ysyxSoC" "$PATCH_DIR/ysyxsoc_perip_b1.patch" "ysyxsoc_perip_b1.patch to ysyxSoC"
apply_git_patch "$ROOT/ysyxSoC" "$ROOT/npc/ysyxsoc_patch/ElaborateTop-rename.patch" "ElaborateTop-rename.patch to ysyxSoC"

if [ -d "$ROOT/am-kernels/tests" ] && [ -d "$ROOT/npc/ysyxsoc_patch/tests" ]; then
  for t in csr-test gpio-test; do
    if [ -d "$ROOT/npc/ysyxsoc_patch/tests/$t" ] && [ ! -d "$ROOT/am-kernels/tests/$t" ]; then
      echo "[patch] Installing Stage E7 custom AM test am-kernels/tests/$t..."
      cp -r "$ROOT/npc/ysyxsoc_patch/tests/$t" "$ROOT/am-kernels/tests/$t"
    fi
  done
fi

if [ -d "$ROOT/fceux-am/nes/rom" ]; then
  echo "[patch] Installing fceux_gen_demo_rom.py and generating ysyx_demo.nes..."
  cp "$PATCH_DIR/fceux_gen_demo_rom.py" "$ROOT/fceux-am/nes/rom/gen_demo_rom.py"
  python3 "$ROOT/fceux-am/nes/rom/gen_demo_rom.py" "$ROOT/fceux-am/nes/rom/ysyx_demo.nes"
fi

apply_git_patch "$ROOT/rt-thread-am" "$PATCH_DIR/rt_thread_am_b2.patch" "rt_thread_am_b2.patch to rt-thread-am"
echo "[patch] Done."
