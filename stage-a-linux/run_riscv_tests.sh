#!/usr/bin/env bash
set -euo pipefail

STAGE_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$STAGE_DIR/.." && pwd)"
OUT="${STAGE_A_BUILD_ROOT:-$HOME/.cache/stage_a_build}/riscv-tests-rv32"
SRC="$REPO_ROOT/riscv-tests/isa"
ENV="$REPO_ROOT/riscv-tests/env"
NEMU="${NEMU_BIN:-$REPO_ROOT/nemu/build/riscv32-linux-nemu}"

if [ ! -x "$NEMU" ]; then
  echo "ERROR: $NEMU not found or not executable." >&2
  exit 1
fi
if [ ! -d "$SRC" ] || [ ! -d "$ENV" ]; then
  echo "ERROR: riscv-tests not found under $REPO_ROOT/riscv-tests." >&2
  exit 1
fi
for tool in riscv64-unknown-elf-gcc riscv64-unknown-elf-objcopy; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "ERROR: required tool '$tool' not found in PATH." >&2
    exit 1
  }
done

mkdir -p "$OUT/inc"

# Provide an unmodified upstream-compatible TESTNUM=gp wrapper header (leaves repo riscv-tests untouched)
sed 's/#define TESTNUM x10/#define TESTNUM gp/' "$ENV/p/riscv_test.h" > "$OUT/inc/riscv_test.h"
cp "$ENV/encoding.h" "$OUT/encoding.h"

# Minimal M-mode startup & halt stub using SiFive Test Finisher (0x0010_0000)
cat > "$OUT/crt0.S" <<'EOF'
.section .text.start, "ax"
.globl _start
.globl halt
_start:
  la t0, trap_fail
  csrw mtvec, t0
  j main

trap_fail:
  li a0, 99
halt:
  li t0, 0x00100000
  bnez a0, 1f
  li t1, 0x5555
  sw t1, 0(t0)
  j 2f
1:
  slli t1, a0, 16
  li t2, 0x3333
  or t1, t1, t2
  sw t1, 0(t0)
2:
  j 2b
EOF

cat > "$OUT/link.ld" <<'EOF'
OUTPUT_ARCH( "riscv" )
ENTRY(_start)
SECTIONS
{
  . = 0x80000000;
  .text.start : { *(.text.start) }
  .text.init  : { *(.text.init) }
  . = ALIGN(0x1000);
  .tohost : { *(.tohost) }
  . = ALIGN(0x1000);
  .text : { *(.text) }
  . = ALIGN(0x1000);
  .data : { *(.data) }
  .bss  : { *(.bss) }
  _end = .;
}
EOF

total_pass=0
total_fail=0

for suite in rv32ui rv32um rv32ua rv32uc; do
  spass=0
  sfail=0
  for f in "$SRC/$suite"/*.S; do
    base="$(basename "$f" .S)"
    name="${suite}-p-${base}"
    if ! riscv64-unknown-elf-gcc -march=rv32imac_zicsr_zifencei -mabi=ilp32 \
        -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles \
        -I"$OUT/inc" -I"$SRC/macros/scalar" -T"$OUT/link.ld" \
        "$OUT/crt0.S" "$f" -o "$OUT/$name.elf" 2>"$OUT/$name.err"; then
      echo "COMPILE_FAIL: $name"
      cat "$OUT/$name.err"
      sfail=$((sfail + 1))
      total_fail=$((total_fail + 1))
      continue
    fi
    riscv64-unknown-elf-objcopy -O binary "$OUT/$name.elf" "$OUT/$name.bin"
    if "$NEMU" -b --log=/dev/null --max-inst=2000000 "$OUT/$name.bin" >/dev/null 2>&1; then
      spass=$((spass + 1))
      total_pass=$((total_pass + 1))
    else
      echo "FAIL: $name"
      sfail=$((sfail + 1))
      total_fail=$((total_fail + 1))
    fi
  done
  echo "Suite $suite: PASS=$spass FAIL=$sfail"
done

echo "TOTAL RISCV-TESTS: PASS=$total_pass FAIL=$total_fail"
exit "$total_fail"
