#!/usr/bin/env bash
set -euo pipefail

BENCH_DIR="$(cd "$(dirname "$0")" && pwd)"
STAGE_DIR="$(cd "$BENCH_DIR/.." && pwd)"
BUILD_ROOT="${STAGE_A_BUILD_ROOT:-$HOME/.cache/stage_a_build}"
BENCH_BUILD="$BUILD_ROOT/bench-build"
OUT_DIR="$STAGE_DIR/out"
JOBS="${JOBS:-$(nproc)}"

LINUX_SRC="$BUILD_ROOT/linux-6.6.75"
OPENSBI_SRC="$BUILD_ROOT/opensbi-1.5.1"
COREMARK_SRC="$BUILD_ROOT/coremark"
COREMARK_COMMIT="96a71e474305e2ba177bcc5427a46f5429582bc8"
CC_MUSL="$BUILD_ROOT/rv32-musl-gcc"

COREMARK_ITERS="${COREMARK_ITERS:-50}"
DHRY_RUNS="${DHRY_RUNS:-10000}"

for req in "$CC_MUSL" "$BUILD_ROOT/gen_init_cpio" "$BUILD_ROOT/initramfs.list" \
           "$BUILD_ROOT/busybox-build/busybox" "$BUILD_ROOT/linux-build/.config" \
           "$OUT_DIR/stage_a.dtb" "$LINUX_SRC" "$OPENSBI_SRC"; do
  if [ ! -e "$req" ]; then
    echo "ERROR: missing Stage-A build prerequisite '$req'. Run ../build_stage_a.sh first." >&2
    exit 1
  fi
done

mkdir -p "$BENCH_BUILD" "$OUT_DIR"

echo "=== [1/5] Fetching official EEMBC CoreMark (pinned commit ${COREMARK_COMMIT:0:7}) ==="
if [ ! -d "$COREMARK_SRC/.git" ]; then
  rm -rf "$COREMARK_SRC"
  git clone https://github.com/eembc/coremark.git "$COREMARK_SRC"
fi
if [ "$(git -C "$COREMARK_SRC" rev-parse HEAD 2>/dev/null || true)" != "$COREMARK_COMMIT" ]; then
  git -C "$COREMARK_SRC" fetch --depth 1 origin "$COREMARK_COMMIT" || git -C "$COREMARK_SRC" fetch origin
  git -C "$COREMARK_SRC" checkout --detach "$COREMARK_COMMIT"
fi
COREMARK_HEAD="$(git -C "$COREMARK_SRC" rev-parse HEAD 2>/dev/null || true)"
COREMARK_REV="$(git -C "$COREMARK_SRC" rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [ "$COREMARK_HEAD" != "$COREMARK_COMMIT" ]; then
  echo "ERROR: CoreMark commit mismatch: expected $COREMARK_COMMIT, got $COREMARK_HEAD" >&2
  exit 1
fi
echo "  EEMBC CoreMark source: $COREMARK_SRC (commit $COREMARK_REV)"

echo "=== [2/5] Building static RV32IMAC Linux user-space CoreMark (ITERATIONS=$COREMARK_ITERS) ==="
CM_FLAGS="-march=rv32imac_zicsr_zicntr -mabi=ilp32 -O2 -funroll-loops -fno-common -static -DPERFORMANCE_RUN=1 -DITERATIONS=$COREMARK_ITERS"
"$CC_MUSL" \
  $CM_FLAGS \
  -DFLAGS_STR="\"$CM_FLAGS\"" \
  -I"$BENCH_DIR/coremark_port" \
  -I"$COREMARK_SRC" \
  "$COREMARK_SRC/core_list_join.c" \
  "$COREMARK_SRC/core_main.c" \
  "$COREMARK_SRC/core_matrix.c" \
  "$COREMARK_SRC/core_state.c" \
  "$COREMARK_SRC/core_util.c" \
  "$BENCH_DIR/coremark_port/core_portme.c" \
  -o "$BENCH_BUILD/coremark.unstripped"
cp "$BENCH_BUILD/coremark.unstripped" "$BENCH_BUILD/coremark"
riscv64-unknown-elf-strip "$BENCH_BUILD/coremark"
file "$BENCH_BUILD/coremark"
ls -lh "$BENCH_BUILD/coremark"

echo "=== [3/5] Building static RV32IMAC Linux user-space Dhrystone 2.1 (RUNS=$DHRY_RUNS) ==="
DHRY_FLAGS="-march=rv32imac_zicsr_zicntr -mabi=ilp32 -O2 -fno-inline -fno-common -static -DNUMBER_OF_RUNS=$DHRY_RUNS"
"$CC_MUSL" $DHRY_FLAGS -Wall -DFLAGS_STR="\"$DHRY_FLAGS\"" -I"$BENCH_DIR/dhrystone" \
  -c "$BENCH_DIR/dhrystone/dhry_1.c" -o "$BENCH_BUILD/dhry_1.o"
"$CC_MUSL" $DHRY_FLAGS -Wall -DFLAGS_STR="\"$DHRY_FLAGS\"" -I"$BENCH_DIR/dhrystone" \
  -c "$BENCH_DIR/dhrystone/dhry_2.c" -o "$BENCH_BUILD/dhry_2.o"
"$CC_MUSL" -march=rv32imac_zicsr_zicntr -mabi=ilp32 -static \
  "$BENCH_BUILD/dhry_1.o" "$BENCH_BUILD/dhry_2.o" -o "$BENCH_BUILD/dhrystone.unstripped"
cp "$BENCH_BUILD/dhrystone.unstripped" "$BENCH_BUILD/dhrystone"
riscv64-unknown-elf-strip "$BENCH_BUILD/dhrystone"
file "$BENCH_BUILD/dhrystone"
ls -lh "$BENCH_BUILD/dhrystone"

echo "=== [4/5] Repacking initramfs_bench.cpio & relinking Linux 6.6.75 Image_bench ==="
INITRAMFS_BENCH_LIST="$BENCH_BUILD/initramfs_bench.list"
cp "$BUILD_ROOT/initramfs.list" "$INITRAMFS_BENCH_LIST"
cat >> "$INITRAMFS_BENCH_LIST" <<LISTEOF
file /bin/coremark $BENCH_BUILD/coremark 0755 0 0
file /bin/dhrystone $BENCH_BUILD/dhrystone 0755 0 0
LISTEOF
"$BUILD_ROOT/gen_init_cpio" "$INITRAMFS_BENCH_LIST" > "$BENCH_BUILD/initramfs_bench.cpio"
ls -lh "$BENCH_BUILD/initramfs_bench.cpio"

if [ ! -d "$BENCH_BUILD/linux-build" ]; then
  echo "  Cloning cached linux-build -> bench-build/linux-build for fast incremental relink..."
  cp -a "$BUILD_ROOT/linux-build" "$BENCH_BUILD/linux-build"
fi
sed -i "s|^CONFIG_INITRAMFS_SOURCE=.*|CONFIG_INITRAMFS_SOURCE=\"$BENCH_BUILD/initramfs_bench.cpio\"|" \
  "$BENCH_BUILD/linux-build/.config"
# Force initramfs data rebuild in case cpio content changed
rm -f "$BENCH_BUILD/linux-build/usr/initramfs_data.cpio" \
      "$BENCH_BUILD/linux-build/usr/initramfs_inc_data" \
      "$BENCH_BUILD/linux-build/usr/initramfs_data.o"
make -j"$JOBS" -C "$LINUX_SRC" O="$BENCH_BUILD/linux-build" \
  ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- Image >/dev/null
ls -lh "$BENCH_BUILD/linux-build/arch/riscv/boot/Image"

echo "=== [5/5] Repacking OpenSBI 1.5.1 -> stage-a-linux/out/fw_payload_bench.bin ==="
make -j"$JOBS" -C "$OPENSBI_SRC" O="$BENCH_BUILD/opensbi-build" \
  CROSS_COMPILE=riscv64-linux-gnu- \
  PLATFORM=generic \
  PLATFORM_RISCV_XLEN=32 \
  PLATFORM_RISCV_ISA=rv32imac_zicsr_zifencei \
  FW_FDT_PATH="$OUT_DIR/stage_a.dtb" \
  FW_FDT_PADDING=0x1000 \
  FW_PAYLOAD_PATH="$BENCH_BUILD/linux-build/arch/riscv/boot/Image" \
  FW_PAYLOAD_OFFSET=0x400000 \
  FW_PAYLOAD_FDT_OFFSET=0x2200000 >/dev/null
cp "$BENCH_BUILD/opensbi-build/platform/generic/firmware/fw_payload.bin" "$OUT_DIR/fw_payload_bench.bin"
ls -lh "$OUT_DIR/fw_payload_bench.bin"
echo "=== STAGE A LINUX BENCHMARK IMAGE BUILD COMPLETE ==="
