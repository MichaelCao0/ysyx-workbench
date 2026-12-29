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

# Run 78 RV32IMAC riscv-tests (rv32ui incl. ma_data + rv32um + rv32ua + rv32uc + rv32mi + rv32si) on riscv32-linux-nemu
./run_riscv_tests.sh

# Verify DiffTest shared library nemu/build/riscv32-linux-nemu-so
gcc -O2 -Wall -Werror test_difftest_so.c -ldl -o /tmp/test_difftest_so
/tmp/test_difftest_so ../nemu/build/riscv32-linux-nemu-so
```

## Linux 6.6.75 User-Space Benchmarks (`bench/`: CoreMark 1.0 & Dhrystone 2.1)

Self-contained static RV32IMAC (musl 1.2.5) user-space ports of **official EEMBC CoreMark 1.0** (`eembc/coremark` commit `96a71e4`, untouched core sources) and **canonical Dhrystone 2.1** (Reinhold P. Weicker C v2.1, separate `dhry_1.c`/`dhry_2.c` compilation with `#pragma GCC optimize("no-inline")` + `-fno-inline`), packaged into an optional benchmark boot image `out/fw_payload_bench.bin` (leaving `out/fw_payload.bin` untouched).

Both binaries read exact 64-bit hardware `rdcycle` (`cycle`/`cycleh`), `rdinstret` (`instret`/`instreth`), and `rdtime` (`time`/`timeh`) CSRs directly from Linux 6.6.75 U-mode (enabled via OpenSBI `scounteren = 0x7`).

### Build & Run

```bash
# Build static /bin/coremark & /bin/dhrystone, repack initramfs + Linux 6.6.75 + OpenSBI -> out/fw_payload_bench.bin
./bench/build_bench.sh

# Run inside real Linux 6.6.75 user-space on NEMU or 5-stage RTL CPU (Vrv32imac_linux + live NEMU DiffTest)
./bench/run_bench.sh nemu       # NEMU: dhrystone (10,000) + coremark (50) + poweroff
./bench/run_bench.sh nemu-long  # NEMU scale check: dhrystone (200,000) + coremark (2,000) + poweroff
./bench/run_bench.sh npc-diff   # Vrv32imac_linux + live NEMU DiffTest (--diff=riscv32-linux-nemu-so --perf)
```

### Measured Results (Real Linux 6.6.75 Sv32 User-Space)

- **Toolchain**: `riscv64-unknown-elf-gcc` 13.2.0 + static `musl 1.2.5` (`-march=rv32imac_zicsr_zicntr -mabi=ilp32 -static`)
  - **CoreMark flags**: `-O2 -funroll-loops -fno-common -DPERFORMANCE_RUN=1 -DITERATIONS=50` (`MEM_STACK`, 2K performance run)
  - **Dhrystone flags**: `-O2 -fno-inline -fno-common -DNUMBER_OF_RUNS=10000` (separate `dhry_1.c`/`dhry_2.c`, `#pragma GCC optimize("no-inline")`; GCC `-O2` expands fixed-length `strcpy` inline while keeping all 11 Dhrystone procedures out-of-line and `strcmp` in musl `libc.a`)

| Benchmark | Target | Iterations / Runs | Delta Cycles (`rdcycle`) | Delta Insts (`rdinstret`) | IPC | Score / MHz | @ 106.0 MHz (`rv32imac` 55nm MAX_125 syn, strict 20% I/O) | @ 183.3 MHz (`rv32imac` 55nm TYP_25 syn, strict 20% I/O) | Validation |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| **CoreMark 1.0** | **`Vrv32imac_linux` RTL + Live DiffTest** | 50 | 16,918,919 | 14,554,666 | 0.8603 | **2.9553 CoreMark/MHz** | 313.26 CoreMark | 541.70 CoreMark | PASS (4/4 CRCs, `Correct operation validated`) |
| **CoreMark 1.0** | `riscv32-linux-nemu` (IPC = 1.0 ref) | 50 | 14,612,954 | 14,612,966 | 1.0000 | 3.4216 CoreMark/MHz | 362.69 CoreMark | 627.18 CoreMark | PASS (4/4 CRCs) |
| **CoreMark 1.0** | `riscv32-linux-nemu` (long scale check) | 2,000 | 584,276,202 | 584,276,214 | 1.0000 | 3.4230 CoreMark/MHz | 362.84 CoreMark | 627.44 CoreMark | PASS (4/4 CRCs; +0.04% vs N=50) |
| **Dhrystone 2.1** | **`Vrv32imac_linux` RTL + Live DiffTest** | 10,000 | 4,254,690 | 3,921,628 | 0.9217 | **1.3377 DMIPS/MHz** | 141.80 DMIPS | 245.20 DMIPS | PASS (22/22 state invariants) |
| **Dhrystone 2.1** | `riscv32-linux-nemu` (IPC = 1.0 ref) | 10,000 | 3,941,714 | 3,941,730 | 1.0000 | 1.4439 DMIPS/MHz | 153.06 DMIPS | 264.67 DMIPS | PASS (22/22 state invariants) |
| **Dhrystone 2.1** | `riscv32-linux-nemu` (long scale check) | 200,000 | 78,693,454 | 78,693,470 | 1.0000 | 1.4465 DMIPS/MHz | 153.33 DMIPS | 265.14 DMIPS | PASS (22/22 state invariants; +0.18% vs N=10k) |

**Full RTL + Live DiffTest Session (`Vrv32imac_linux --diff=riscv32-linux-nemu-so --perf`)**:
- Entire Linux 6.6.75 Sv32 boot + BusyBox `ash` + `/bin/dhrystone` (10,000) + `/bin/coremark` (50) + `poweroff`: `97,125,981` cycles, `77,267,071` retired insts (`IPC = 0.7955`), `I-TLB 99.85%`, `D-TLB 99.59%`, `ICache 99.11%`, `DCache 97.99%`, `BPU 95.52%`, **`77,236,387` checked insts / `330` async IRQs synced / `0` DiffTest mismatches**, `HIT GOOD TRAP (code=0)`.
- **Methodology notes**:
  1. CoreMark's `core_portme.c` uses a 1 MHz normalized cycle tick base (`EE_TICKS_PER_SEC = 1,000,000`) so `N = 50` iterations satisfies CoreMark's internal `>= 10 s` check (`16.92 s` @ 1 MHz) while keeping Verilator RTL simulation under 2.5 minutes; at real 106.0/183.3 MHz silicon clocks `N = 50` is shorter than EEMBC's 10-second wall-clock certification rule, so `N = 2,000` on NEMU verifies convergence within `0.04%`.
  2. `Vrv32imac_linux` models 0-wait-state AXI4 DRAM; real off-chip SDRAM/PSRAM refill latency would slightly lower IPC on cache misses, though both CoreMark (2 KB) and Dhrystone fit largely inside the on-chip caches once warmed.

> **Clock projection caveat**: Projections use `rv32imac_asic_core`'s own measured 55nm ICSprout55 strict-SDC **post-synthesis zero-wire-load** Fmax (`106.0 MHz` strict-20%-I/O `MAX_125`, `183.3 MHz` `TYP_25`; see `npc/ppa_signoff/PPA_REPORT.md`), prior to P&R wire-load derating. (Stage B3's `108 / 239 MHz` post-route clocks belong to the smaller RV32E `rv32e_pipe_asic_top` core.)
