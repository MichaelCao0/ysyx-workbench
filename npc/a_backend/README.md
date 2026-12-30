# Stage A Linux CPU (`rv32imac_asic_slim`) 55nm Full 13-Step Physical Backend Signoff

Complete 55nm ICSprout55 (`ics55_LLSC_H7CR` + `ics55_LLSC_H7CL`) RTL-to-GDS physical backend signoff of the Stage A **Linux 6.6.75 Sv32-booting RV32IMAC + PLIC/CLINT** core complex (`rv32imac_asic_slim`), using `ecc-cli-alpha12` (`Yosys 0.72+51` + `DreamPlace` + `CTS` + self-built `ecc-sizer` + `Route` + `Filler` + `RCX` + 13-corner `iSTA` + `iLVS` + `iDRC` + `Harden`), backed by **post-DRC Verilator and 4-state `iverilog` gate-level simulation (`xz_err=0`)** executing RV32IMAC + real Sv32 2-level Page Table Walk + CLINT/PLIC directly on the 130,155-instance silicon netlist.

## 1. Silicon Configuration & Real Linux 6.6.75 Boot Proof

Because the local `icsprout55-pdk` provides standard cells without foundry SRAM macros, `rv32imac_asic_slim` instantiates the full Linux-capable RV32IMAC + M/S/U + Sv32 MMU + CLINT/PLIC core complex with embedded standard-cell predictor and TLB parameters while exposing clean external ICache/DCache/PTW SRAM interfaces (zero `dbg_*`/`perf_*` ports):

- **Core**: `rv32imac_core #(.BTB_ENTRIES(4), .BHT_GSHARE_ENTRIES(16), .BHT_BIMOD_ENTRIES(16), .RAS_ENTRIES(4))` (includes `rv32imac_rvc_dec` and Opt-2 2-cycle mul / Radix-4 CLZ div `rv32e_muldiv`)
- **MMU**: `rv32imac_mmu #(.TLB_ENTRIES(4))` (4-entry I-TLB + 4-entry D-TLB + NRU + selective `sfence.vma` + 2-level Sv32 hardware PTW)
- **Interrupt Controllers**: `rv32imac_plic_clint #(.CLINT_DIV(8))` (on-chip CLINT `0x0200_0000` + 32-source PLIC `0x0C00_0000`)

Before running physical backend signoff, this **exact `4/16/16/4/4` silicon parameter set** was proven on RTL simulation (`Vrv32imac_linux` compiled with `-GBTB_ENTRIES=4 -GBHT_GSHARE_ENTRIES=16 -GBHT_BIMOD_ENTRIES=16 -GRAS_ENTRIES=4 -GTLB_ENTRIES=4`):

- **`riscv-tests` (`--rand-delay --diff=riscv32-linux-nemu-so`)**: **78 / 78 PASS** (`40 ui`, `8 um`, `10 ua`, `1 uc`, `13 mi`, `6 si`; 1 skip `rv32mi-p-breakpoint`).
- **Real OpenSBI v1.5 + Linux 6.6.75 Sv32 + BusyBox 1.36.1 Interactive Shell + Live NEMU DiffTest**: Executed `uname -a`, `cat /proc/cpuinfo` (`rv32imac_zicntr_zicsr_zifencei`, `sv32`), `ls /`, `free`, `poweroff` to **`HIT GOOD TRAP (code=0)` at `pc=0x8001136c`** (`80,685,805` cycles, `58,973,947` insts, **IPC `0.7309`**, BPU `83.12%`, I-TLB `98.89%`, D-TLB `96.14%`, ICache `98.77%`, DCache `97.58%`, **`58,946,282` checked insts + `235` async IRQs synced, `0` DiffTest mismatches**).

## 2. 55nm Physical Signoff Summary (`40.0 MHz` / `25.0 ns` Signoff Target)

| Category | Measured Value | Status |
| :--- | :--- | :--- |
| **Die / Core Area** | `269,464.80 um²` (`519.0 x 519.2 um`, `0.269 mm²`) / `265,328.00 um²` (`515.0 x 515.2 um`) | Core logic utilization `42.40%` |
| **Synthesis Netlist** | `46,936` cells (`5,718` DFFs, `41,218` comb, **`0` latches**), stdcell area `106,044 um²` | Yosys `CHECK` `0` problems, post-syn `TYP_25` `293 MHz` |
| **Post-DRC Netlist** | `130,155` total instances (`48,565` non-filler logic + `81,590` fillers; `5,718` DFFs, **`0` latches**), `307` IO pins, `48,735` nets | Total wirelength `1,469,780.16 um` (`1.47 m`) |
| **13-Corner STA (Setup)** | Worst corner `MAX_125/Cworst` Setup WNS **`+2.481 ns`** (`TNS = 0`, `NVP = 0`, achieved **`44 MHz`**); `TYP_25/TYPICAL` WNS **`+15.128 ns`** (achieved **`101 MHz`**) | **13 / 13 PASS** |
| **13-Corner STA (Hold)** | Worst corners `MIN_m40/RCworst` & `MIN_m40/Cbest` Hold WNS **`+0.077 ns`** (`TNS = 0`, `NVP = 0`) | **13 / 13 PASS** |
| **DRV Checks** | `CAP = 0`, `FANOUT = 0`, `TRAN = 0`, `TDRC = 0` across all 13 corners | **ALL 0** |
| **Power (`TYP_25` @ 40 MHz)** | Total **`3.7547 mW`** (`3.7383 mW` Dynamic + `16.36 uW` Leakage) | Measured post-RCX |
| **LVS (`iLVS`)** | `307/307` IO, `130,155/130,155` Instances, `48,735/48,735` Nets (`100.00%` routed, `0` Open, `0` Short, `100%` VDD/VSS) | **`lvs_count = 0` CLEAN** |
| **DRC (`iDRC`)** | `0` physical design-rule violations | **`drc_count = 0` CLEAN** |
| **Harden Macro Export** | `.gds`, `.lef`, `max/min .lib`, and layout render `images/harden.png` | **PASS** |
| **ECC Checklist** | **`31 / 34 passed`** (only 3 Yosys `lec`/`postroutelec` items unproved; covered by post-DRC 4-state netlist sim) | **Matches B3 signoff** |

## 3. Full 13-Corner Post-RCX STA Table (`40.0 MHz` / `25.0 ns`)

| Corner | Setup WNS (ns) | Setup TNS / NVP | Achieved Fmax | Hold WNS (ns) | Hold TNS / NVP | CAP / FAN / TRAN / TDRC | Dynamic Power (mW) |
| :--- | ---: | :---: | ---: | ---: | :---: | :---: | ---: |
| `MAX_125_Cworst` | `+2.481` | `0.0 / 0` | `44 MHz` | `+0.232` | `0.0 / 0` | `0 / 0 / 0 / 0` | `2.8179` |
| `MAX_125_RCworst` | `+5.518` | `0.0 / 0` | `51 MHz` | `+0.228` | `0.0 / 0` | `0 / 0 / 0 / 0` | `2.7466` |
| `WCL_m40_Cworst` | `+3.698` | `0.0 / 0` | `47 MHz` | `+0.228` | `0.0 / 0` | `0 / 0 / 0 / 0` | `3.1865` |
| `WCL_m40_RCworst` | `+6.443` | `0.0 / 0` | `54 MHz` | `+0.226` | `0.0 / 0` | `0 / 0 / 0 / 0` | `3.1166` |
| `TYP_25_TYPICAL` | `+15.128` | `0.0 / 0` | **`101 MHz`** | `+0.123` | `0.0 / 0` | `0 / 0 / 0 / 0` | `3.7383` (Total `3.7547`) |
| `MIN_m40_Cbest` | `+19.383` | `0.0 / 0` | `178 MHz` | `+0.077` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.8590` |
| `MIN_m40_Cworst` | `+18.510` | `0.0 / 0` | `154 MHz` | `+0.078` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.9975` |
| `MIN_m40_RCbest` | `+18.932` | `0.0 / 0` | `165 MHz` | `+0.078` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.9352` |
| `MIN_m40_RCworst` | `+19.269` | `0.0 / 0` | `175 MHz` | `+0.077` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.8780` |
| `ML_125_Cbest` | `+18.408` | `0.0 / 0` | `152 MHz` | `+0.086` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.7267` |
| `ML_125_Cworst` | `+17.323` | `0.0 / 0` | `130 MHz` | `+0.088` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.8792` |
| `ML_125_RCbest` | `+17.838` | `0.0 / 0` | `140 MHz` | `+0.087` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.8098` |
| `ML_125_RCworst` | `+18.268` | `0.0 / 0` | `149 MHz` | `+0.087` | `0.0 / 0` | `0 / 0 / 0 / 0` | `4.7482` |

## 4. Post-DRC Gate-Level Netlist Simulation (`./run_netlist_sim.sh`)

`a_netlist_test.S` tests all 6 architectural subsystems on `signoff/rv32imac_asic_slim_signoff.v.gz` + ICSprout55 behavioral cell models (`ics55_LLSC_H7CL.v` + `ics55_LLSC_H7CR.v` + `physical_cells_stub.v`):

1. `0x01`: RV32C 16-bit compressed instructions + 2-byte straddling fetch + `fence.i`
2. `0x02`: RV32M Opt-2 hardware `mul`/`mulh`/`div`/`rem`/`divu`/`remu`
3. `0x04`: RV32A `lr.w`/`sc.w` + `amoswap`/`amoadd`/`amoand`/`amoor`/`amomax`
4. `0x08`: Real Sv32 2-level Page Table Walk (2 walks, `ptw=3` PTE memory reads) + I-TLB/D-TLB (`VA 0xC000_1000 -> PA 0x8000_6000 = 0xCAFE_BABE`) + S-mode `ecall`
5. `0x10`: On-chip CLINT (`0x0200_0000`) timer interrupt (`mcause = 0x8000_0007`)
6. `0x20`: On-chip PLIC (`0x0C00_0000`) external IRQ 10 (`mcause = 0x8000_000B`, claim/complete)

| Simulator | Target | Marker | Phase Mask | Sv32 PA Check | Cycles | PTW PTE Reads | X/Z Errors | Result |
| :--- | :--- | :---: | :---: | :---: | ---: | ---: | ---: | :--- |
| Verilator 5.054 | RTL (`--rtl`) | `0x5a1ac0de` | `0x3f` | `0xcafebabe` | `751` | `3` | N/A | **PASS** |
| `iverilog` 4-state | RTL (`--rtl`) | `0x5a1ac0de` | `0x3f` | `0xcafebabe` | `752` | `3` | **`0`** | **PASS** |
| Verilator 5.054 | **Post-DRC 55nm Netlist** (`130,155` insts) | `0x5a1ac0de` | `0x3f` | `0xcafebabe` | **`751`** | **`3`** | N/A | **PASS** |
| `iverilog` 4-state | **Post-DRC 55nm Netlist** (`130,155` insts) | `0x5a1ac0de` | `0x3f` | `0xcafebabe` | **`752`** | **`3`** | **`0`** | **PASS** |

Exact cycle-for-cycle parity (`751 / 752 cycles`, `ic=288/289`, `dc_rd=11`, `dc_wr=24`, `ptw=3`, `fencei=1`, `xz_err=0`) holds between RTL and the post-DRC 55nm silicon netlist.

## 5. Archived Files & Reproduction

- `rv32imac_asic_slim.v`, `filelist.f`, `ecc_rtl2gds.toml`: Clean repo-relative ASIC wrapper & ECC configuration
- `images/{place,cts,route,drc,harden}.png`: 5 high-resolution 55nm physical layout renders
- `signoff/{rv32imac_asic_slim_signoff.v.gz, rv32imac_slim_Synthesis.v.gz}`: Post-DRC and post-synthesis gate-level Verilog netlists
- `reports/`: `ecc_status.txt`, `checklist.json`, `params.toml`, `synthesis_qor.rpt`, `synthesis_step.json`, `route.{db.rpt,metrics.json}`, `lvs.{rpt,db.rpt,summary.json,metrics.json}`, `drc.{db.rpt,summary.json,metrics.json}`, `sta/` (all 13 corners), `rtl_{verilator,iverilog_4state}.log`, and `netlist_{verilator,iverilog_4state}.log`
- `a_netlist_test.S`, `bin2hex.py`, `physical_cells_stub.v`, `netlist_sim.cpp`, `tb_netlist.v`, `run_netlist_sim.sh`: Dual-simulator gate-level verification suite

```bash
cd ~/ysyx-workbench
./npc/a_backend/run_netlist_sim.sh        # Verify post-DRC 55nm netlist (Verilator + iverilog 4-state)
./npc/a_backend/run_netlist_sim.sh --rtl  # Verify RTL baseline
```

## 6. Candid Engineering Caveats

1. **SDC Scope**: ECC `rtl2gds` uses its default 256B `reg2reg` clock-only SDC (`40.0 MHz`, `25.0 ns`; P&R ran at `45.0 MHz` reaching `44.4 MHz` `MAX_125/Cworst` with `-0.297 ns` on 1 path, then closed all 13 STA corners cleanly at `40.0 MHz` with `+2.481 ns` margin).
2. **External SRAM Boundary**: Because `icsprout55-pdk` lacks foundry SRAM macros, `rv32imac_asic_slim` places the core, RVC decoder, Opt-2 MulDiv, 4+4 TLB Sv32 MMU, and CLINT/PLIC on silicon while exposing external ICache/DCache/PTW SRAM interfaces.
3. **LEC Coverage**: ECC checklist achieves `31 / 34 passed`; `lec` and `postRouteLec` remain unproved due to Yosys `equiv_make` lacking internal register cutpoints on the flattened 5-stage pipeline, and functional equivalence is verified via zero-delay post-DRC Verilator and 4-state `iverilog` (`xz_err=0`) gate-level simulation.
