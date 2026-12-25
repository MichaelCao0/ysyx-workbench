#!/usr/bin/env bash
set -euo pipefail

STAGE_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$STAGE_DIR/.." && pwd)"
OUT="${STAGE_A_BUILD_ROOT:-$HOME/.cache/stage_a_build}/riscv-tests-rv32"
SRC="$REPO_ROOT/riscv-tests/isa"
ENV="$REPO_ROOT/riscv-tests/env"
NEMU="${NEMU_BIN:-$REPO_ROOT/nemu/build/riscv32-linux-nemu}"
NEMU_SO="${NEMU_SO:-$REPO_ROOT/nemu/build/riscv32-linux-nemu-so}"
NPC="${NPC_BIN:-$REPO_ROOT/npc/build/Vrv32imac_linux}"
MODE="${1:-nemu}"

if [ "$MODE" = "nemu" ] || [ "$MODE" = "both" ]; then
  if [ ! -x "$NEMU" ]; then
    echo "ERROR: $NEMU not found or not executable." >&2
    exit 1
  fi
fi
if [ "$MODE" = "npc" ] || [ "$MODE" = "both" ]; then
  if [ ! -x "$NPC" ]; then
    echo "ERROR: $NPC not found or not executable." >&2
    exit 1
  fi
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

mkdir -p "$OUT/inc" "$OUT/priv_inc"

# Provide an unmodified upstream-compatible TESTNUM=gp wrapper header (leaves repo riscv-tests untouched)
sed 's/#define TESTNUM x10/#define TESTNUM gp/' "$ENV/p/riscv_test.h" > "$OUT/inc/riscv_test.h"
cp "$ENV/encoding.h" "$OUT/encoding.h"

# Minimal M-mode startup & halt stub using SiFive Test Finisher (0x0010_0000) for rv32u*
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

# Upstream-compatible M/S-mode privileged environment header for rv32mi / rv32si
cat > "$OUT/priv_inc/riscv_test.h" <<'EOF'
#ifndef _ENV_PRIV_RV32_H
#define _ENV_PRIV_RV32_H
#include "../encoding.h"

#define TESTNUM gp

#define RVTEST_RV32M .macro init; RVTEST_ENABLE_MACHINE; .endm
#define RVTEST_RV64M .macro init; RVTEST_ENABLE_MACHINE; .endm
#define RVTEST_RV32S .macro init; RVTEST_ENABLE_SUPERVISOR; .endm
#define RVTEST_RV64S .macro init; RVTEST_ENABLE_SUPERVISOR; .endm
#define RVTEST_RV32U .macro init; RVTEST_ENABLE_MACHINE; .endm
#define RVTEST_RV64U .macro init; RVTEST_ENABLE_MACHINE; .endm

#define RVTEST_ENABLE_MACHINE \
  li a0, MSTATUS_MPP; \
  csrs mstatus, a0;

#define RVTEST_ENABLE_SUPERVISOR \
  li a0, MSTATUS_MPP; \
  csrc mstatus, a0; \
  li a0, (MSTATUS_MPP & ~(MSTATUS_MPP << 1)) * PRV_S; \
  csrs mstatus, a0; \
  li a0, (1 << CAUSE_MISALIGNED_FETCH) | (1 << CAUSE_BREAKPOINT) | (1 << CAUSE_USER_ECALL) | \
         (1 << CAUSE_FETCH_PAGE_FAULT) | (1 << CAUSE_LOAD_PAGE_FAULT) | (1 << CAUSE_STORE_PAGE_FAULT); \
  csrw medeleg, a0; \
  li a0, SIP_SSIP | SIP_STIP | MIP_SEIP; \
  csrw mideleg, a0;

#define RVTEST_CODE_BEGIN \
  .section .text.init; \
  .align 6; \
  .weak stvec_handler; \
  .weak mtvec_handler; \
  .globl _start; \
_start: \
  j reset_vector; \
  .align 2; \
trap_vector: \
  csrr t5, mcause; \
  li t6, CAUSE_SUPERVISOR_ECALL; \
  beq t5, t6, write_tohost; \
  li t6, CAUSE_MACHINE_ECALL; \
  beq t5, t6, write_tohost; \
  la t6, mtvec_handler; \
  beqz t6, _rvtest_no_mtvec_handler; \
  jr t6; \
_rvtest_no_mtvec_handler: \
  li t6, CAUSE_USER_ECALL; \
  beq t5, t6, write_tohost; \
other_exception: \
  li TESTNUM, 199; \
write_tohost: \
  li t5, MSTATUS_MPRV; \
  csrc mstatus, t5; \
  li t5, 0x00100000; \
  li t6, 1; \
  beq TESTNUM, t6, 1f; \
  slli t6, TESTNUM, 16; \
  li t4, 0x3333; \
  or t6, t6, t4; \
  sw t6, 0(t5); \
  j 2f; \
1: \
  li t6, 0x5555; \
  sw t6, 0(t5); \
2: \
  j 2b; \
reset_vector: \
  csrwi satp, 0; \
  csrwi medeleg, 0; \
  csrwi mideleg, 0; \
  csrwi mie, 0; \
  la t0, trap_vector; \
  csrw mtvec, t0; \
  la t0, stvec_handler; \
  beqz t0, 1f; \
  csrw stvec, t0; \
1: \
  li TESTNUM, 0; \
  init; \
  la t0, 1f; \
  csrw mepc, t0; \
  mret; \
1:

#define RVTEST_CODE_END unimp

#define RVTEST_PASS \
  fence; \
  li TESTNUM, 1; \
  ecall

#define RVTEST_FAIL \
  fence; \
  bnez TESTNUM, 1f; \
  li TESTNUM, 1; \
1: \
  slli TESTNUM, TESTNUM, 1; \
  ori TESTNUM, TESTNUM, 1; \
  ecall

#define EXTRA_DATA
#define RVTEST_DATA_BEGIN \
  EXTRA_DATA \
  .pushsection .tohost,"aw",@progbits; \
  .align 6; .global tohost; tohost: .dword 0; .size tohost, 8; \
  .align 6; .global fromhost; fromhost: .dword 0; .size fromhost, 8; \
  .popsection; \
  .align 4; .global begin_signature; begin_signature:

#define RVTEST_DATA_END .align 4; .global end_signature; end_signature:
#endif
EOF

cat > "$OUT/priv_link.ld" <<'EOF'
OUTPUT_ARCH( "riscv" )
ENTRY(_start)
SECTIONS
{
  . = 0x80000000;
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

run_bin() {
  local name="$1"
  local bin="$2"
  local ok=0
  if [ "$MODE" = "nemu" ] || [ "$MODE" = "both" ]; then
    if ! "$NEMU" -b --log=/dev/null --max-inst=2000000 "$bin" >/dev/null 2>&1; then
      echo "FAIL [NEMU]: $name"
      ok=1
    fi
  fi
  if [ "$MODE" = "npc" ] || [ "$MODE" = "both" ]; then
    local diff_args=()
    if [ -f "$NEMU_SO" ]; then
      diff_args=("--diff=$NEMU_SO")
    fi
    if ! "$NPC" --rand-delay --max-inst=2000000 "${diff_args[@]}" "$bin" >"$OUT/$name.npc.log" 2>&1; then
      echo "FAIL [NPC]:  $name"
      tail -n 5 "$OUT/$name.npc.log"
      ok=1
    fi
  fi
  return "$ok"
}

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
    if run_bin "$name" "$OUT/$name.bin"; then
      spass=$((spass + 1))
      total_pass=$((total_pass + 1))
    else
      sfail=$((sfail + 1))
      total_fail=$((total_fail + 1))
    fi
  done
  echo "Suite $suite: PASS=$spass FAIL=$sfail"
done

for suite in rv32mi rv32si; do
  spass=0
  sfail=0
  sskip=0
  for f in "$SRC/$suite"/*.S; do
    base="$(basename "$f" .S)"
    name="${suite}-p-${base}"
    # Skip optional Sdtrig hardware debug trigger test (0 debug triggers on both NEMU and Vrv32imac_linux)
    if [ "$name" = "rv32mi-p-breakpoint" ]; then
      echo "SKIP [Sdtrig 0 triggers]: $name"
      sskip=$((sskip + 1))
      continue
    fi
    if ! riscv64-unknown-elf-gcc -march=rv32imac_zicsr_zifencei -mabi=ilp32 \
        -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles \
        -I"$OUT/priv_inc" -I"$SRC/macros/scalar" -T"$OUT/priv_link.ld" \
        "$f" -o "$OUT/$name.elf" 2>"$OUT/$name.err"; then
      echo "COMPILE_FAIL: $name"
      cat "$OUT/$name.err"
      sfail=$((sfail + 1))
      total_fail=$((total_fail + 1))
      continue
    fi
    riscv64-unknown-elf-objcopy -O binary "$OUT/$name.elf" "$OUT/$name.bin"
    if run_bin "$name" "$OUT/$name.bin"; then
      spass=$((spass + 1))
      total_pass=$((total_pass + 1))
    else
      sfail=$((sfail + 1))
      total_fail=$((total_fail + 1))
    fi
  done
  echo "Suite $suite: PASS=$spass FAIL=$sfail SKIP=$sskip"
done

echo "TOTAL RISCV-TESTS ($MODE): PASS=$total_pass FAIL=$total_fail"
exit "$total_fail"
