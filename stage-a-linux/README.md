# Stage A: RV32IMAC + Sv32 Linux Image & NEMU Reference

Lean, self-contained **RV32IMAC + Sv32** Linux 6.6.75 + OpenSBI v1.5.1 + musl 1.2.5 + BusyBox 1.36.1 boot image and matching NEMU reference simulator (`riscv32-linux-nemu` and `riscv32-linux-nemu-so`).

## Target Platform Memory Map (`virt`-compatible)

| Device | Base Address | Size | Notes |
| --- | --- | --- | --- |
| SiFive Test Finisher | `0x0010_0000` | `0x1000` | `0x5555` = poweroff (PASS), `0x7777` = reboot, `0x3333` = fail |
| CLINT | `0x0200_0000` | `0x10000` | `msip` `+0x0000`, `mtimecmp` `+0x4000/+0x4004`, `mtime` `+0xBFF8/+0xBFFC`, 10 MHz |
| PLIC | `0x0C00_0000` | `0x400000` | 32 IRQ sources, M-mode (ctx 0) & S-mode (ctx 1), UART = IRQ 10 |
| NS16550A UART | `0x1000_0000` | `0x100` | 8-bit MMIO, PLIC IRQ 10, `clock-frequency = 3686400` |
| DRAM | `0x8000_0000` | `64 MiB` (DTB) | OpenSBI @ `0x8000_0000`, Linux `Image` @ `0x8040_0000`, DTB @ `0x8220_0000` |

## Artifacts (`out/`)

- `out/initramfs.cpio` (223 KB): uncompressed initramfs containing static RV32IMAC musl+BusyBox 1.36.1 (`ash`/coreutils/`poweroff`)
- `out/stage_a.dtb` (1.9 KB): compiled from `stage_a.dts`
- `out/Image` (1.9 MB): minimal Linux 6.6.75 RV32IMAC + Sv32 kernel with embedded `initramfs.cpio`
- `out/fw_payload.bin` (5.9 MB): self-contained OpenSBI v1.5.1 + embedded `stage_a.dtb` + Linux `Image`
- `out/fw_payload.elf` (3.2 MB): ELF twin of `fw_payload.bin`

## Build & Verification

```bash
# Rebuild musl + BusyBox + initramfs + Linux 6.6.75 + OpenSBI (out-of-tree under ~/.cache/stage_a_build)
./build_stage_a.sh

# Boot & run interactive commands (uname -a, cat /proc/cpuinfo, ls /, free, poweroff) on QEMU, NEMU, or NPC
./test_boot.sh both   # or: qemu | nemu | npc | all

# Run 59 RV32IMAC riscv-tests (rv32ui incl. ma_data + rv32um + rv32ua + rv32uc) on riscv32-linux-nemu
./run_riscv_tests.sh

# Verify DiffTest shared library nemu/build/riscv32-linux-nemu-so
gcc -O2 -Wall -Werror test_difftest_so.c -ldl -o /tmp/test_difftest_so
/tmp/test_difftest_so ../nemu/build/riscv32-linux-nemu-so
```
