# Official ysyx B5 / `cpu-interface.md` Single-File Tapeout Package (`ysyx_26070001`)

Self-contained, deterministically generated single-file Verilog tapeout deliverables conforming to `ysyxSoC/spec/cpu-interface.md`, the ysyx B5 open-address-space specification, and AMBA AXI4 §A3.3.1 write-channel handshake rules.

## Deliverables

| File | Purpose |
| --- | --- |
| `pack_tapeout.py` | Deterministic read-only packager reading directly from `../vsrc/` (including `rv32e_pipe_top.v` with `OPEN_ADDR_SPACE=1` specialization) to generate `ysyx_26070001.v` and `ysyx_26070001_linux.v` |
| `ysyx_26070001.v` | Single-file RV32EM 5-stage 2-way-cache processor (3,765 lines, 6 modules, exact 61 `cpu-interface.md` ports, open address space, `RESET_PC=32'h3000_0000`, `MARCHID=32'h018dc9d1`, `io_interrupt` -> `MEIP` `0x8000_000B`, simultaneous `AWVALID && WVALID`) |
| `ysyx_26070001_linux.v` | Single-file Stage A RV32IMAC + Sv32 + PLIC/CLINT Linux processor (5,744 lines, 7 modules, 61 `cpu-interface.md` AXI4 ports + `io_ext_irq[31:1]`, parameterized `IC_SETS`/`DC_SETS`, simultaneous `AWVALID && WVALID`, aligned narrow-halfword AXI4 upgrade) |
| `check_tapeout.sh` | Automated tapeout gate suite: determinism, `cpu-interface.md` existence and port audit, open-address-space check, zero-`negedge`, Verilator `-Wall` across 4 configs, and full-hierarchy Yosys 0-latch verification |
| `tb_tapeout.cpp` | Standalone Verilator testbench instantiating ONLY `ysyx_26070001.v` (`RESET_PC=32'h8000_0000`) with strict AXI4 burst checker, `--rand-delay`, `--strict-apb-write` (`AXI4ToAPB`-equivalent coupled `awvalid && wvalid` handshake), external SoC CLINT (`0x0200_0000`), UART (`0x1000_0000`), AM timer/IOE, test MMIO (`0x4000_0000`), and unmapped `DECERR` (`0x5000_0000`) |
| `tb_probe.vlt` | External read-only Verilator config exposing `halted_r`/`gpr`/`pc_r` for `ebreak` completion detection without modifying `ysyx_26070001.v` |
| `open_addr_test.S` | Baremetal RV32E assembly test verifying `marchid == 0x018dc9d1`, external CLINT routing, `io_interrupt` -> `MEIP` (`mie`/`mip` bit 11, `mcause == 0x8000_000B`), external `0x4000_0000` MMIO, `0x5000_0000` AXI4 `DECERR` resilience, and `fence.i` 4-beat burst write-back |
| `tb_linux_tapeout.cpp` | Standalone 62-port black-box Verilator testbench instantiating ONLY `ysyx_26070001_linux.v` with strict `AXI4ToAPB` coupled write handshake and AXI4 burst/alignment/stability checker |
| `linux_smoke_test.S` | Baremetal RV32IMAC smoke test exercising all 3 write paths (`DC_UNC_AW`, 8-beat `WB_AW` eviction, 8-beat `DC_FLUSH_AW` `fence.i`) plus unaligned-halfword (`pa[1:0]==01`) word-aligned AXI4 upgrade |
| `run_verify.sh` | End-to-end verification runner (builds in `/tmp/tapeout_sim`, cleans up via `trap` on exit) |

## Architecture & Interface Compliance

### `ysyx_26070001.v` (RV32EM Tapeout Deliverable)
- **Top module**: `ysyx_26070001`
  - **Configurable parameters**: `RESET_PC = 32'h3000_0000` (ysyxSoC Flash XIP default; override to `32'h2000_0000` for MROM or `32'h8000_0000` for baremetal RAM), `MARCHID = 32'h018dc9d1` (decimal `26070001`), `NUM_SETS = 64`, `NUM_WAYS = 2`, `SYNC_READ = 0`, `CACHE_FLASH_EN = 1`, `BP_ENTRIES = 128`.
  - **Exact 61 official ports** parsed directly from `ysyxSoC/spec/cpu-interface.md`:
    - Global (3): `clock`, `reset`, `io_interrupt`
    - AXI4 Master (29): `io_master_{aw,w,b,ar,r}*`
    - AXI4 Slave (29): `io_slave_{aw,w,b,ar,r}*` (cleanly tied off)
    - Zero `dbg_*` / `perf_*` ports.
  - **External Interrupt (`MEIP`)**: `io_interrupt` wires directly to `mip.MEIP` (bit 11), gated by `mie.MEIE` (bit 11, `mie` writable mask `0x0000_0880`), trapping with `mcause = 32'h8000_000B` to match `ysyxSoC/spec/cpu-interface.md` and `ysyxSoC/src/SoC.scala` PLIC `irq_o`.
  - **AMBA AXI4 §A3.3.1 Compliance**: Both single-beat MMIO writes (`ST_MMIO_AW`) and 4-beat Write-Buffer burst write-backs (`WBS_AW`) assert `AWVALID` and `WVALID` simultaneously from beat 0 with independent `aw_done`/`w_done` latching (deadlock-free on `ysyxSoC/AXI4ToAPB`).
- **Prefixed internal modules (5)**:
  - `ysyx_26070001_pipe_top`: Open-address-space top specialized directly from `npc/vsrc/rv32e_pipe_top.v` (`OPEN_ADDR_SPACE=1`, zero internal CLINT interception; 100% of external addresses traverse `io_master_*`)
  - `ysyx_26070001_pipe_core`: 5-stage RV32EM + Zicsr pipelined core with Gshare BHT + typed BTB + 8-entry RAS
  - `ysyx_26070001_muldiv`: 2-cycle 16x16 CSA multiplier + Radix-4 CLZ early-out divider
  - `ysyx_26070001_icache`: Parameterized direct-mapped / 2-way ICache with AXI4 INCR4 refill & `RRESP` error propagation
  - `ysyx_26070001_dcache`: Parameterized direct-mapped / 2-way Write-Back DCache with 1-line non-blocking Write Buffer, simultaneous `AWVALID && WVALID`, and `RRESP`/`BRESP` error resilience

### `ysyx_26070001_linux.v` (Stage A Linux Deliverable)
- **Top module**: `ysyx_26070001_linux #(CLINT_DIV = 8, IC_SETS = 256, DC_SETS = 256)` with the 61 official `cpu-interface.md` ports + `input [31:1] io_ext_irq` (62 ports total; zero `dbg_*`/`perf_*` ports).
- **AMBA AXI4 §A3.3.1 & Alignment Compliance**: All 3 write paths (`WB_AW`, `DC_UNC_AW`, `DC_FLUSH_AW`) assert `AWVALID` and `WVALID` simultaneously with independent `aw_done`/`w_done` latching, and uncached word/halfword transfers emit properly container-aligned `araddr`/`awaddr` (including narrow-unaligned halfword at `pa[1:0] == 2'b01` upgraded to 4B aligned container).
- **Prefixed internal modules (6)**: `ysyx_26070001_linux_top`, `ysyx_26070001_linux_core`, `ysyx_26070001_linux_muldiv`, `ysyx_26070001_linux_rvc_dec`, `ysyx_26070001_linux_mmu`, `ysyx_26070001_linux_plic_clint`.

## Automated Tapeout Gate Results (`./check_tapeout.sh`)

| Gate | Scope | Tool / Method | Result |
| --- | --- | --- | --- |
| Determinism | `pack_tapeout.py` x 2 | `sha256sum` comparison | **PASS** (`rv32em=ae3c0a5564bc`, `linux=d36a64c02094`) |
| Rule 1: Naming & Ports | `ysyx_26070001.v` | Spec parser vs `ysyxSoC/spec/cpu-interface.md` | **PASS** (6 modules, exact 61/61 ports, open address space) |
| Rule 1: Naming & Ports | `ysyx_26070001_linux.v` | Spec parser vs `ysyxSoC/spec/cpu-interface.md` + `io_ext_irq` | **PASS** (7 modules, exact 62/62 ports) |
| Rule 2: Zero `negedge` | Both `.v` files | `grep -niE '\bnegedge\b'` | **PASS** (0 matches) |
| Rule 3: Lint (`-Wall`) | `ysyx_26070001.v` (default: 64-set 2-way `SYNC_READ=0` `BP=128`) | Verilator 5.054 `--lint-only -Wall` | **PASS** (0 warnings) |
| Rule 3: Lint (`-Wall`) | `ysyx_26070001.v` (ASIC: 16-set 1-way `SYNC_READ=1` `BP=16`) | Verilator 5.054 `--lint-only -Wall` | **PASS** (0 warnings) |
| Rule 3: Lint (`-Wall`) | `ysyx_26070001_linux.v` (`IC_SETS=256, DC_SETS=256` & `IC_SETS=4, DC_SETS=4`) | Verilator 5.054 `--lint-only -Wall` | **PASS** (0 warnings) |
| Rule 4: 0-Latch Check | `ysyx_26070001` (`NUM_WAYS=1, SYNC_READ=1` & `NUM_WAYS=2, SYNC_READ=0`) | Yosys 0.33 `select -assert-none t:$dlatch t:$dlatchsr t:$adlatch` | **PASS** (0 latches) |
| Rule 4: 0-Latch Check | Entire `ysyx_26070001_linux` hierarchy (`IC_SETS=4, DC_SETS=4`) | Yosys 0.33 `hierarchy -check -top ysyx_26070001_linux` + 0-latch assert | **PASS** (0 latches) |

## Functional Verification on Exact Single-File Deliverables (`./run_verify.sh`)

All tests compile solely from `npc/tapeout/ysyx_26070001.v` (`-GRESET_PC=32'h80000000`) and `npc/tapeout/ysyx_26070001_linux.v` with strict AXI4 burst/stability/alignment checkers enabled:

| Suite | Mode | Verification Criteria | Cycles | AXI4 Checks | Violations | Result |
| --- | --- | --- | ---: | ---: | ---: | --- |
| **Open Address Space** (`open_addr_test.S`) | `--rand-delay` | `marchid=0x018dc9d1`, external CLINT `0x0200_4000`/`0x0200_BFF8` (`AR=6, AW=5`), external `io_interrupt` -> `MEIP` (`mcause=0x8000000B`, `rises=1, cyc=66, cleared=1`), external `0x4000_0000` MMIO (`sentinel=0x600DCAFE`), unmapped `0x5000_0000` `DECERR` (`R=1, W=1`), `fence.i` 4-beat burst (`aw_bursts=1`), UART `OPEN_ADDR_PASS`, `a0=0` | 1,287 | 350 | **0** | **PASS** |
| **Open Address Space** (`open_addr_test.S`) | `--strict-apb-write` | Strict coupled `AXI4ToAPB` handshake (`coupled_aw_w=26/26`, `aw_bursts=1`) + all criteria above | 1,004 | 1,333 | **0** | **PASS** |
| **Open Address Space** (`open_addr_test.S`) | `--strict-apb-write --rand-delay` | Strict coupled `AXI4ToAPB` handshake + random stall injection (`coupled_aw_w=26/26`, `aw_bursts=1`) | 1,288 | 1,639 | **0** | **PASS** |
| **MicroBench** (`mainargs=test`) | `--rand-delay` | All 10/10 sub-benchmarks `* Passed.` + `MicroBench PASS` over external UART, `a0=0` (`ar_bursts=8,866, aw_bursts=5,442, coupled_aw_w=5,955/5,955`) | 559,957 | 104,705 | **0** | **PASS** |
| **MicroBench** (`mainargs=test`) | `--strict-apb-write` | Strict coupled `AXI4ToAPB` handshake across all 5,955 writes (`ar_bursts=8,866, aw_bursts=5,442, coupled_aw_w=5,955/5,955`) | 502,991 | 582,673 | **0** | **PASS** |
| **riscv-tests** (38 `rv32ui` + 8 `rv32um`) | `--rand-delay` | All 46 prebuilt `*-riscv32e-npc.bin` pass (`a0=0`, bus quiescent on exit) | 48,093 | 13,079 | **0** | **46 / 46 PASS** |
| **Linux Smoke** (`ysyx_26070001_linux.v`) | `--strict-apb-write` | Coupled `AXI4ToAPB` across `DC_UNC_AW` (`unc_wr=22`), 8-beat `WB_AW` + `DC_FLUSH_AW` (`burst8_wr=4`), aligned halfword upgrade (`p2_5_hw=1`), `coupled_aw_w=26/26`, `LINUX_TAPEOUT_PASS`, Finisher `0x5555` | 1,140 | 1,468 | **0** | **PASS** |
| **Linux Smoke** (`ysyx_26070001_linux.v`) | `--strict-apb-write --rand-delay` | Same with random AXI4 channel backpressure (`coupled_aw_w=26/26`, `unc_wr=22`, `burst8_wr=4`, `p2_5_hw=1`) | 1,467 | 1,862 | **0** | **PASS** |

## Prerequisites & Reproduction

- `ysyxSoC/spec/cpu-interface.md` must exist in the workbench root (`../../ysyxSoC/spec/cpu-interface.md`).
- Prebuilt test binaries expected by `./run_verify.sh`:
  - MicroBench: `make -C ../../am-kernels/benchmarks/microbench ARCH=riscv32e-npc mainargs=test`
  - riscv-tests: `make -C ../../riscv-tests ARCH=riscv32e-npc`
- Tools: `python3`, `verilator` (5.054+), `yosys` (0.33+), and `riscv64-linux-gnu-gcc` (or `riscv64-unknown-elf-gcc`).

```bash
cd ~/ysyx-workbench/npc/tapeout
./check_tapeout.sh   # Re-pack & run Rules 1-4 static/lint/Yosys 0-latch gates
./run_verify.sh      # Run gates + build both Verilator TBs in /tmp/tapeout_sim + run all suites
```

- **Linux variant note**: In `ysyx_26070001_linux.v`, legacy single-wire `io_interrupt` is intentionally tied off (unused) because the integrated on-chip PLIC consumes `io_ext_irq[31:1]` directly while CLINT drives `mtime`/`msip` internally.
