# Official ysyx B5 / `cpu-interface.md` Single-File Tapeout Package (`ysyx_26070001`)

Self-contained, deterministically generated single-file Verilog tapeout deliverables conforming to `ysyxSoC/spec/cpu-interface.md` and the ysyx B5 open-address-space specification.

## Deliverables

| File | Purpose |
| --- | --- |
| `pack_tapeout.py` | Deterministic read-only packager generating `ysyx_26070001.v` and `ysyx_26070001_linux.v` from `../vsrc/` |
| `ysyx_26070001.v` | Single-file RV32EM 5-stage 2-way-cache processor (3,599 lines, 6 modules, exact 61 `cpu-interface.md` ports, open address space, default `RESET_PC=32'h3000_0000`) |
| `ysyx_26070001_linux.v` | Single-file Stage A RV32IMAC + Sv32 + PLIC/CLINT Linux processor (5,707 lines, 7 modules, 61 `cpu-interface.md` AXI4 ports + `io_ext_irq[31:1]`) |
| `check_tapeout.sh` | Automated tapeout gate suite: determinism, module/port spec audit, open-address-space check, zero-`negedge`, Verilator `-Wall`, and Yosys 0-latch verification |
| `tb_tapeout.cpp` | Standalone Verilator testbench instantiating ONLY `ysyx_26070001.v` (`RESET_PC=32'h8000_0000`) with strict AXI4 burst checker, `--rand-delay`, external SoC CLINT (`0x0200_0000`), UART (`0x1000_0000`), AM timer/IOE, test MMIO (`0x4000_0000`), and unmapped `DECERR` (`0x5000_0000`) |
| `tb_probe.vlt` | External read-only Verilator config exposing `halted_r`/`gpr`/`pc_r` for `ebreak` completion detection without modifying `ysyx_26070001.v` |
| `open_addr_test.S` | Baremetal RV32E assembly test proving external CLINT routing, `io_interrupt` (`mcause=0x80000007`), external `0x4000_0000` MMIO, and `0x5000_0000` AXI4 `DECERR` resilience |
| `run_verify.sh` | End-to-end verification runner (builds in `/tmp/tapeout_sim`, keeps `npc/tapeout/` clean) |

## Architecture & Interface Compliance

### `ysyx_26070001.v` (RV32EM Tapeout Deliverable)
- **Top module**: `ysyx_26070001`
  - **Configurable parameters**: `RESET_PC = 32'h3000_0000` (ysyxSoC Flash XIP default; override to `32'h2000_0000` for MROM or `32'h8000_0000` for baremetal RAM), `NUM_SETS = 64`, `NUM_WAYS = 2`, `SYNC_READ = 0`, `CACHE_FLASH_EN = 1`, `BP_ENTRIES = 128`.
  - **Exact 61 official ports** parsed directly from `ysyxSoC/spec/cpu-interface.md`:
    - Global (3): `clock`, `reset`, `io_interrupt`
    - AXI4 Master (29): `io_master_{aw,w,b,ar,r}*`
    - AXI4 Slave (29): `io_slave_{aw,w,b,ar,r}*` (cleanly tied off)
    - Zero `dbg_*` / `perf_*` ports.
- **Prefixed internal modules (5)**:
  - `ysyx_26070001_pipe_top` — **Open Address Space** top (internal CLINT `0x0200_0000` interception removed; 100% of external addresses traverse `io_master_*`; external `io_interrupt` wires directly to `u_core.io_interrupt`)
  - `ysyx_26070001_pipe_core` — 5-stage RV32EM + Zicsr pipelined core with Gshare BHT + typed BTB + 8-entry RAS
  - `ysyx_26070001_muldiv` — 2-cycle 16x16 CSA multiplier + Radix-4 CLZ early-out divider
  - `ysyx_26070001_icache` — Parameterized direct-mapped / 2-way ICache with AXI4 INCR4 refill & `RRESP` error propagation
  - `ysyx_26070001_dcache` — Parameterized direct-mapped / 2-way Write-Back DCache with 1-line non-blocking Write Buffer & `RRESP`/`BRESP` error resilience

### `ysyx_26070001_linux.v` (Stage A Linux Deliverable)
- **Top module**: `ysyx_26070001_linux #(CLINT_DIV = 8)` with the 61 official `cpu-interface.md` ports + `input [31:1] io_ext_irq` (62 ports total; zero `dbg_*`/`perf_*` ports).
- **Prefixed internal modules (6)**: `ysyx_26070001_linux_top`, `ysyx_26070001_linux_core`, `ysyx_26070001_linux_muldiv`, `ysyx_26070001_linux_rvc_dec`, `ysyx_26070001_linux_mmu`, `ysyx_26070001_linux_plic_clint`.

## Automated Tapeout Gate Results (`./check_tapeout.sh`)

| Gate | Scope | Tool / Method | Result |
| --- | --- | --- | --- |
| Determinism | `pack_tapeout.py` × 2 | `sha256sum` comparison | **PASS** (`rv32em=6952170bc41a`, `linux=ce4f500b1d60`) |
| Rule 1: Naming & Ports | `ysyx_26070001.v` | Spec parser vs `ysyxSoC/spec/cpu-interface.md` | **PASS** (6 modules, exact 61/61 ports, open address space) |
| Rule 1: Naming & Ports | `ysyx_26070001_linux.v` | Spec parser vs `ysyxSoC/spec/cpu-interface.md` + `io_ext_irq` | **PASS** (7 modules, exact 62/62 ports) |
| Rule 2: Zero `negedge` | Both `.v` files | `grep -niE '\bnegedge\b'` | **PASS** (0 matches) |
| Rule 3: Lint (`-Wall`) | `ysyx_26070001.v` (default: 64-set 2-way `SYNC_READ=0` `BP=128`) | Verilator 5.054 `--lint-only -Wall` | **PASS** (0 warnings) |
| Rule 3: Lint (`-Wall`) | `ysyx_26070001.v` (`NUM_SETS=16, NUM_WAYS=1, SYNC_READ=1, BP_ENTRIES=16`) | Verilator 5.054 `--lint-only -Wall` | **PASS** (0 warnings) |
| Rule 3: Lint (`-Wall`) | `ysyx_26070001_linux.v` | Verilator 5.054 `--lint-only -Wall` | **PASS** (0 warnings) |
| Rule 4: 0-Latch Check | `ysyx_26070001` (`NUM_SETS=16, NUM_WAYS=1, SYNC_READ=1, BP_ENTRIES=16`) | Yosys 0.33 `select -assert-none t:$dlatch t:$dlatchsr t:$adlatch` | **PASS** (0 latches) |
| Rule 4: 0-Latch Check | `ysyx_26070001_linux_core` (+ `muldiv`, `rvc_dec`), `_mmu`, `_plic_clint` | Yosys 0.33 `select -assert-none t:$dlatch t:$dlatchsr t:$adlatch` | **PASS** (0 latches) |

## Functional Verification on Exact Single-File `ysyx_26070001.v` (`./run_verify.sh`)

All tests run on `/tmp/tapeout_sim/Vysyx_26070001` compiled solely from `npc/tapeout/ysyx_26070001.v` (`-GRESET_PC=32'h80000000`) under `--rand-delay` with the strict AXI4 Burst Protocol Checker enabled:

| Suite | Verification Criteria | Cycles | AXI4 Checks | AXI4 Violations | Result |
| --- | --- | ---: | ---: | ---: | --- |
| **Open Address Space** (`open_addr_test.S`) | External CLINT `0x0200_4000`/`0x0200_BFF8` (`AR=6, AW=5`), external `io_interrupt` -> `mcause=0x80000007` (`rises=1, cyc=66, cleared=1`), external `0x4000_0000` MMIO (`AR=4, AW=4, sentinel=0x600DCAFE`), unmapped `0x5000_0000` `DECERR` (`R=1, W=1`, no hang), UART `OPEN_ADDR_PASS`, `a0=0` | 1,098 | 317 | **0** | **PASS** |
| **MicroBench** (`mainargs=test`, `riscv32e-npc`) | All 10/10 sub-benchmarks (`qsort`, `queen`, `bf`, `fib`, `sieve`, `15pz`, `dinic`, `lzip`, `ssort`, `md5`) `* Passed.` + `MicroBench PASS` over external UART `0x1000_0000`, `a0=0` (`ar_bursts=8,866, aw_bursts=5,442`) | 560,565 | 104,536 | **0** | **PASS** |
| **riscv-tests** (38 `rv32ui` + 8 `rv32um`) | All 46 prebuilt `*-riscv32e-npc.bin` pass (`a0=0`, bus quiescent on exit) | 48,093 | 13,079 | **0** | **46 / 46 PASS** |

## Reproduction

```bash
cd ~/ysyx-workbench/npc/tapeout
./check_tapeout.sh   # Re-pack & run Rules 1-4 static/lint/Yosys 0-latch gates
./run_verify.sh      # Run gates + build Verilator TB in /tmp/tapeout_sim + run all 3 suites
```

- **Linux variant note**: In `ysyx_26070001_linux.v`, legacy single-wire `io_interrupt` is intentionally tied off (unused) because the integrated on-chip PLIC consumes `io_ext_irq[31:1]` directly while CLINT drives `mtime`/`msip` internally.
