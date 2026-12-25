#!/usr/bin/env bash
set -euo pipefail

STAGE_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_ROOT="${STAGE_A_BUILD_ROOT:-$HOME/.cache/stage_a_build}"
SYSROOT="$BUILD_ROOT/sysroot"
OUT_DIR="$STAGE_DIR/out"
JOBS="${JOBS:-$(nproc)}"

LINUX_SRC="$BUILD_ROOT/linux-6.6.75"
OPENSBI_SRC="$BUILD_ROOT/opensbi-1.5.1"
MUSL_SRC="$BUILD_ROOT/musl-1.2.5"
BUSYBOX_SRC="$BUILD_ROOT/busybox-1.36.1"

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "ERROR: required tool '$1' not found in PATH." >&2
    exit 1
  }
}

for tool in gcc make python3 tar flex bison bc \
            riscv64-unknown-elf-gcc riscv64-unknown-elf-ar riscv64-unknown-elf-ranlib \
            riscv64-unknown-elf-strip riscv64-unknown-elf-objcopy riscv64-unknown-elf-objdump \
            riscv64-unknown-elf-ld riscv64-linux-gnu-gcc; do
  require_cmd "$tool"
done

mkdir -p "$BUILD_ROOT" "$SYSROOT/usr" "$OUT_DIR"

fetch_and_extract() {
  local name="$1"
  local src_dir="$2"
  local tarball="$3"
  local url="$4"
  if [ -d "$src_dir" ] && [ -n "$(ls -A "$src_dir" 2>/dev/null)" ]; then
    return 0
  fi
  local archive="$BUILD_ROOT/$tarball"
  if [ ! -f "$archive" ]; then
    echo ">>> Fetching $name ($tarball) from $url ..."
    if command -v curl >/dev/null 2>&1; then
      curl -fSL --retry 3 -o "$archive.part" "$url"
    elif command -v wget >/dev/null 2>&1; then
      wget -O "$archive.part" "$url"
    else
      echo "ERROR: neither curl nor wget is installed; cannot fetch $url" >&2
      exit 1
    fi
    mv "$archive.part" "$archive"
  fi
  echo ">>> Extracting $tarball into $BUILD_ROOT ..."
  tar -xf "$archive" -C "$BUILD_ROOT"
  if [ ! -d "$src_dir" ]; then
    echo "ERROR: expected source directory '$src_dir' after extracting '$archive'" >&2
    exit 1
  fi
}

fetch_and_extract "Linux 6.6.75"   "$LINUX_SRC"   "linux-6.6.75.tar.xz"    "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.6.75.tar.xz"
fetch_and_extract "OpenSBI 1.5.1"  "$OPENSBI_SRC" "opensbi-1.5.1.tar.gz"   "https://github.com/riscv-software-src/opensbi/archive/refs/tags/v1.5.1.tar.gz"
fetch_and_extract "musl 1.2.5"     "$MUSL_SRC"    "musl-1.2.5.tar.gz"      "https://musl.libc.org/releases/musl-1.2.5.tar.gz"
fetch_and_extract "BusyBox 1.36.1" "$BUSYBOX_SRC" "busybox-1.36.1.tar.bz2" "https://busybox.net/downloads/busybox-1.36.1.tar.bz2"

echo "=== [1/6] Installing Linux UAPI headers & host tools (dtc, gen_init_cpio) ==="
mkdir -p "$BUILD_ROOT/linux-build"
make -j"$JOBS" -C "$LINUX_SRC" O="$BUILD_ROOT/linux-build" ARCH=riscv \
  headers_install INSTALL_HDR_PATH="$SYSROOT/usr" >/dev/null
gcc -O2 -o "$BUILD_ROOT/gen_init_cpio" "$LINUX_SRC/usr/gen_init_cpio.c"

echo "=== [2/6] Building musl 1.2.5 (rv32imac / ilp32 static) ==="
if [ ! -f "$SYSROOT/usr/lib/libc.a" ]; then
  mkdir -p "$BUILD_ROOT/musl-build"
  cd "$BUILD_ROOT/musl-build"
  AR="riscv64-unknown-elf-ar" \
  RANLIB="riscv64-unknown-elf-ranlib" \
  CC="riscv64-unknown-elf-gcc" \
  CFLAGS="-march=rv32imac -mabi=ilp32 -Os" \
  LDFLAGS="-march=rv32imac -mabi=ilp32" \
  "$MUSL_SRC/configure" \
    --target=riscv32-linux-musl \
    --prefix="$SYSROOT/usr" \
    --disable-shared \
    --enable-wrapper=gcc >/dev/null
  make -j"$JOBS" AR=riscv64-unknown-elf-ar RANLIB=riscv64-unknown-elf-ranlib >/dev/null
  make install AR=riscv64-unknown-elf-ar RANLIB=riscv64-unknown-elf-ranlib >/dev/null
fi

# Create a clean self-contained rv32imac musl-gcc specs & wrapper
SPECS="$BUILD_ROOT/rv32-musl.specs"
cat > "$SPECS" <<EOF
%rename cpp_options old_cpp_options

*cpp_options:
-nostdinc -isystem $SYSROOT/usr/include -isystem include%s %(old_cpp_options)

*cc1:
%(cc1_cpu) -nostdinc -isystem $SYSROOT/usr/include -isystem include%s

*link_libgcc:
-L$SYSROOT/usr/lib -L .%s

*libgcc:
libgcc.a%s %:if-exists(libgcc_eh.a%s)

*lib:
-lc

*startfile:
%{!shared: $SYSROOT/usr/lib/crt1.o} $SYSROOT/usr/lib/crti.o crtbegin.o%s

*endfile:
crtend.o%s $SYSROOT/usr/lib/crtn.o

*link:
-melf32lriscv -dynamic-linker /lib/ld-musl-riscv32-sf.so.1 -nostdlib %{shared:-shared} %{static:-static} %{rdynamic:-export-dynamic}

EOF

WRAPPER="$BUILD_ROOT/rv32-musl-gcc"
cat > "$WRAPPER" <<EOF
#!/usr/bin/env bash
exec riscv64-unknown-elf-gcc -march=rv32imac -mabi=ilp32 -D__linux__ -D__unix__ -specs "$SPECS" "\$@"
EOF
chmod +x "$WRAPPER"

echo "=== [3/6] Building minimal static BusyBox 1.36.1 (rv32imac) ==="
mkdir -p "$BUILD_ROOT/busybox-build"
if [ ! -x "$BUILD_ROOT/busybox-build/busybox" ]; then
  make -C "$BUSYBOX_SRC" O="$BUILD_ROOT/busybox-build" allnoconfig >/dev/null
  python3 - "$BUILD_ROOT/busybox-build/.config" <<'PYEOF'
import sys, re
p = sys.argv[1]
txt = open(p).read()
enable = [
  "CONFIG_STATIC",
  "CONFIG_LFS",
  "CONFIG_SHOW_USAGE",
  "CONFIG_FEATURE_VERBOSE_USAGE",
  "CONFIG_NO_DEBUG_LIB",
  "CONFIG_ASH",
  "CONFIG_ASH_OPTIMIZE_FOR_SIZE",
  "CONFIG_ASH_INTERNAL_GLOB",
  "CONFIG_ASH_ECHO",
  "CONFIG_ASH_PRINTF",
  "CONFIG_ASH_TEST",
  "CONFIG_ASH_CMDCMD",
  "CONFIG_SH_IS_ASH",
  "CONFIG_CAT",
  "CONFIG_ECHO",
  "CONFIG_FEATURE_FANCY_ECHO",
  "CONFIG_LS",
  "CONFIG_FEATURE_LS_FILETYPES",
  "CONFIG_FEATURE_LS_FOLLOWLINKS",
  "CONFIG_FEATURE_LS_RECURSIVE",
  "CONFIG_FEATURE_LS_SORTFILES",
  "CONFIG_FEATURE_LS_TIMESTAMPS",
  "CONFIG_FEATURE_LS_USERNAME",
  "CONFIG_UNAME",
  "CONFIG_FREE",
  "CONFIG_PS",
  "CONFIG_UPTIME",
  "CONFIG_MOUNT",
  "CONFIG_UMOUNT",
  "CONFIG_HALT",
  "CONFIG_POWEROFF",
  "CONFIG_REBOOT",
  "CONFIG_DMESG",
  "CONFIG_MKDIR",
  "CONFIG_RM",
  "CONFIG_CP",
  "CONFIG_MV",
  "CONFIG_HEAD",
  "CONFIG_TAIL",
  "CONFIG_WC",
  "CONFIG_GREP",
  "CONFIG_PWD",
  "CONFIG_ID",
  "CONFIG_ENV",
  "CONFIG_SLEEP",
  "CONFIG_TEST",
  "CONFIG_TEST1",
  "CONFIG_TEST2",
  "CONFIG_TRUE",
  "CONFIG_FALSE",
  "CONFIG_EXPR",
  "CONFIG_SEQ",
  "CONFIG_HEXDUMP",
  "CONFIG_CLEAR",
  "CONFIG_SYNC",
  "CONFIG_DF",
  "CONFIG_USLEEP",
  "CONFIG_CHMOD",
  "CONFIG_TOUCH",
  "CONFIG_WHICH",
]
for sym in enable:
    pat = rf"^# {sym} is not set$|^{sym}=.*$"
    if re.search(pat, txt, flags=re.M):
        txt = re.sub(pat, f"{sym}=y", txt, flags=re.M)
    else:
        txt += f"\n{sym}=y\n"
open(p, "w").write(txt)
PYEOF
  yes "" | make -C "$BUSYBOX_SRC" O="$BUILD_ROOT/busybox-build" oldconfig >/dev/null 2>&1 || true
  make -j"$JOBS" -C "$BUSYBOX_SRC" O="$BUILD_ROOT/busybox-build" \
    CC="$WRAPPER" \
    AR=riscv64-unknown-elf-ar \
    STRIP=riscv64-unknown-elf-strip \
    OBJCOPY=riscv64-unknown-elf-objcopy \
    OBJDUMP=riscv64-unknown-elf-objdump \
    LD="riscv64-unknown-elf-ld -m elf32lriscv" \
    EXTRA_CFLAGS="-Os -fno-pic" \
    EXTRA_LDFLAGS="-static" \
    SKIP_STRIP=n \
    busybox
fi
file "$BUILD_ROOT/busybox-build/busybox"
ls -lh "$BUILD_ROOT/busybox-build/busybox"

echo "=== [4/6] Packing uncompressed initramfs.cpio ==="
INITRAMFS_LIST="$BUILD_ROOT/initramfs.list"
cat > "$INITRAMFS_LIST" <<EOF
dir /bin 0755 0 0
dir /sbin 0755 0 0
dir /usr 0755 0 0
dir /usr/bin 0755 0 0
dir /usr/sbin 0755 0 0
dir /proc 0755 0 0
dir /sys 0755 0 0
dir /dev 0755 0 0
dir /tmp 1777 0 0
dir /root 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
nod /dev/zero 0666 0 0 c 1 5
nod /dev/ttyS0 0660 0 0 c 4 64
file /init $STAGE_DIR/init.sh 0755 0 0
file /bin/busybox $BUILD_ROOT/busybox-build/busybox 0755 0 0
slink /bin/sh /bin/busybox 0777 0 0
slink /bin/ash /bin/busybox 0777 0 0
slink /bin/ls /bin/busybox 0777 0 0
slink /bin/cat /bin/busybox 0777 0 0
slink /bin/echo /bin/busybox 0777 0 0
slink /bin/uname /bin/busybox 0777 0 0
slink /bin/free /bin/busybox 0777 0 0
slink /bin/ps /bin/busybox 0777 0 0
slink /bin/uptime /bin/busybox 0777 0 0
slink /bin/mount /bin/busybox 0777 0 0
slink /bin/umount /bin/busybox 0777 0 0
file /sbin/poweroff $STAGE_DIR/poweroff.sh 0755 0 0
file /sbin/reboot $STAGE_DIR/reboot.sh 0755 0 0
file /bin/poweroff $STAGE_DIR/poweroff.sh 0755 0 0
file /bin/reboot $STAGE_DIR/reboot.sh 0755 0 0
slink /sbin/halt /bin/busybox 0777 0 0
slink /bin/dmesg /bin/busybox 0777 0 0
slink /bin/mkdir /bin/busybox 0777 0 0
slink /bin/rm /bin/busybox 0777 0 0
slink /bin/cp /bin/busybox 0777 0 0
slink /bin/mv /bin/busybox 0777 0 0
slink /bin/head /bin/busybox 0777 0 0
slink /bin/tail /bin/busybox 0777 0 0
slink /bin/wc /bin/busybox 0777 0 0
slink /bin/grep /bin/busybox 0777 0 0
slink /bin/pwd /bin/busybox 0777 0 0
slink /bin/id /bin/busybox 0777 0 0
slink /bin/env /bin/busybox 0777 0 0
slink /bin/sleep /bin/busybox 0777 0 0
slink /bin/test /bin/busybox 0777 0 0
slink /bin/[ /bin/busybox 0777 0 0
slink /bin/true /bin/busybox 0777 0 0
slink /bin/false /bin/busybox 0777 0 0
slink /bin/expr /bin/busybox 0777 0 0
slink /bin/seq /bin/busybox 0777 0 0
slink /bin/hexdump /bin/busybox 0777 0 0
slink /bin/df /bin/busybox 0777 0 0
slink /bin/sync /bin/busybox 0777 0 0
slink /bin/touch /bin/busybox 0777 0 0
slink /bin/chmod /bin/busybox 0777 0 0
slink /bin/which /bin/busybox 0777 0 0
EOF
"$BUILD_ROOT/gen_init_cpio" "$INITRAMFS_LIST" > "$BUILD_ROOT/initramfs.cpio"
cp "$BUILD_ROOT/initramfs.cpio" "$OUT_DIR/initramfs.cpio"
ls -lh "$OUT_DIR/initramfs.cpio"

echo "=== [5/6] Building minimal Linux 6.6.75 RV32IMAC + Sv32 Image & stage_a.dtb ==="
make -C "$LINUX_SRC" O="$BUILD_ROOT/linux-build" ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- tinyconfig >/dev/null
"$LINUX_SRC/scripts/kconfig/merge_config.sh" -m -O "$BUILD_ROOT/linux-build" \
  "$BUILD_ROOT/linux-build/.config" "$STAGE_DIR/linux-rv32imac.config" >/dev/null
echo "CONFIG_INITRAMFS_SOURCE=\"$BUILD_ROOT/initramfs.cpio\"" >> "$BUILD_ROOT/linux-build/.config"
echo "CONFIG_INITRAMFS_ROOT_UID=0" >> "$BUILD_ROOT/linux-build/.config"
echo "CONFIG_INITRAMFS_ROOT_GID=0" >> "$BUILD_ROOT/linux-build/.config"
make -C "$LINUX_SRC" O="$BUILD_ROOT/linux-build" ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- olddefconfig >/dev/null
make -j"$JOBS" -C "$LINUX_SRC" O="$BUILD_ROOT/linux-build" ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- Image scripts_dtc
cp "$BUILD_ROOT/linux-build/arch/riscv/boot/Image" "$OUT_DIR/Image"
"$BUILD_ROOT/linux-build/scripts/dtc/dtc" -I dts -O dtb -o "$OUT_DIR/stage_a.dtb" "$STAGE_DIR/stage_a.dts"
ls -lh "$OUT_DIR/Image" "$OUT_DIR/stage_a.dtb"

echo "=== [6/6] Building OpenSBI 1.5.1 fw_payload.bin ==="
make -j"$JOBS" -C "$OPENSBI_SRC" O="$BUILD_ROOT/opensbi-build" \
  CROSS_COMPILE=riscv64-linux-gnu- \
  PLATFORM=generic \
  PLATFORM_RISCV_XLEN=32 \
  PLATFORM_RISCV_ISA=rv32imac_zicsr_zifencei \
  FW_FDT_PATH="$OUT_DIR/stage_a.dtb" \
  FW_FDT_PADDING=0x1000 \
  FW_PAYLOAD_PATH="$OUT_DIR/Image" \
  FW_PAYLOAD_OFFSET=0x400000 \
  FW_PAYLOAD_FDT_OFFSET=0x2200000
cp "$BUILD_ROOT/opensbi-build/platform/generic/firmware/fw_payload.bin" "$OUT_DIR/fw_payload.bin"
cp "$BUILD_ROOT/opensbi-build/platform/generic/firmware/fw_payload.elf" "$OUT_DIR/fw_payload.elf"
ls -lh "$OUT_DIR/fw_payload.bin" "$OUT_DIR/fw_payload.elf"
echo "=== STAGE A LINUX BUILD COMPLETE ==="
