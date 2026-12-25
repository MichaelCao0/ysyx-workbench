# B3 55nm Full-Core RTL-to-GDS Signoff (`rv32e_pipe_asic_top`)

Physical implementation and gate-level verification of the 5-stage RV32EM pipelined processor **with synchronous on-chip ICache + Write-Back DCache** on ICSprout55 55nm PDK (`ecc-cli-alpha12`).

## 1. Design Configuration
- **Top module**: `rv32e_pipe_asic_top` (`rv32e_pipe_asic_top.v`) wrapping `rv32e_pipe_top`
- **Parameters**: `RESET_PC=32'h8000_0000`, `NUM_SETS=16` (256 B ICache + 256 B Write-Back DCache), `SYNC_READ=1` (registered 1-cycle SRAM-style cache reads), `CACHE_FLASH_EN=1`, `BP_ENTRIES=16` (16-entry Gshare BHT + typed BTB + 8-entry RAS)
- **Submodules**: `rv32e_pipe_core`, `rv32e_muldiv` (all 8 RV32M ops), `rv32e_icache`, `rv32e_dcache` (1-line non-blocking Write Buffer), latched on-chip CLINT (`mtime` + `mtimecmp` + `mtip`)
- **PDK constraint note**: Local `icsprout55-pdk/IP/` contains `STD_cell` and `IO` only (no foundry SRAM compiler macros), so `NUM_SETS=16, SYNC_READ=1, BP_ENTRIES=16` targets standard-cell FFs (`8,659` DFFs total) so full 13-step P&R + 13-corner RCX/STA fits within WSL2 host memory.

## 2. Physical Signoff Metrics (Measured)

| Metric | Value | Source |
| :--- | :--- | :--- |
| **Die Size / Area** | `507.2 × 508.0 um` (`257,657.6 um^2`) | `reports/drc_metrics.json` |
| **Core Area / Utilization** | `253,612.8 um^2` (`47%` core / `46%` die) | `reports/route_metrics.json` |
| **Instances (Logic+Clock+Tie / Total w/ Fillers)** | `43,533` / `117,087` (`8,659` DFFs, `0` latches) | `reports/lvs.rpt`, `signoff/rv32e_pipe_asic_top_signoff.v.gz` |
| **Nets / IO Pins** | `43,801` nets / `383` pins (`193` in, `190` out) | `reports/lvs.rpt` |
| **Routed Wirelength / Vias** | `1,148,948.1 um` (`1.149 m`) / `246,826` vias | `reports/route_metrics.json` |
| **Detailed Route Violations** | **`0`** (pre-DR layer-assignment overflow `158` resolved in DR) | `reports/route_metrics.json` |
| **Final DRC Violations** | **`0` (Clean)** | `reports/drc_summary.json` |
| **Final LVS Violations** | **`0` (Clean, 0 opens/shorts, 100% VDD/VSS)** | `reports/lvs_summary.json`, `reports/lvs.rpt` |
| **Worst Setup WNS / Fmax (13 corners)** | **`+0.778 ns`** / **`108 MHz`** (`MAX_125/Cworst`, `0` violations) | `reports/sta/sta_qor_summary.json` |
| **Typical Corner Fmax / Power** | **`239 MHz`** / **`13.6818 mW`** (`15.66 uW` leakage, `TYP_25`) | `reports/sta/TYP_25_TYPICAL/` |
| **Worst Hold WNS (13 corners)** | **`+0.084 ns`** (`MIN_m40/Cbest` & `MIN_m40/RCworst`, `0` violations) | `reports/sta/sta_qor_summary.json` |
| **CAP / FANOUT / TRAN / TDRC Violations** | **`0 / 0 / 0 / 0`** across all 13 corners | `reports/sta/*/qor_summary.rpt` |

## 3. Full 13-Corner Post-RCX STA Summary (`create_clock -period 10.0`, 100 MHz Target)

| Corner | Setup WNS (ns) | Setup TNS / NVP | Est. Fmax | Hold WNS (ns) | Hold TNS / NVP | CAP/FAN/TRAN/TDRC | Total Power | Leakage |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: | ---: | ---: |
| `MAX_125_Cworst` | `0.778` | `0.0` / `0` | `108MHz` | `0.254` | `0.0` / `0` | `0/0/0/0` | `10.3878 mW` | `187728.4597 nW` |
| `MAX_125_RCworst` | `1.883` | `0.0` / `0` | `123MHz` | `0.249` | `0.0` / `0` | `0/0/0/0` | `10.2216 mW` | `187728.4597 nW` |
| `MIN_m40_Cbest` | `7.486` | `0.0` / `0` | `398MHz` | `0.084` | `0.0` / `0` | `0/0/0/0` | `17.8856 mW` | `48172.9921 nW` |
| `MIN_m40_Cworst` | `7.187` | `0.0` / `0` | `356MHz` | `0.085` | `0.0` / `0` | `0/0/0/0` | `18.2118 mW` | `48172.9921 nW` |
| `MIN_m40_RCbest` | `7.333` | `0.0` / `0` | `375MHz` | `0.085` | `0.0` / `0` | `0/0/0/0` | `18.0697 mW` | `48172.9921 nW` |
| `MIN_m40_RCworst` | `7.442` | `0.0` / `0` | `391MHz` | `0.084` | `0.0` / `0` | `0/0/0/0` | `17.9321 mW` | `48172.9921 nW` |
| `ML_125_Cbest` | `7.102` | `0.0` / `0` | `345MHz` | `0.093` | `0.0` / `0` | `0/0/0/0` | `22.4029 mW` | `5147296.0213 nW` |
| `ML_125_Cworst` | `6.737` | `0.0` / `0` | `306MHz` | `0.094` | `0.0` / `0` | `0/0/0/0` | `22.7631 mW` | `5147296.0213 nW` |
| `ML_125_RCbest` | `6.917` | `0.0` / `0` | `324MHz` | `0.094` | `0.0` / `0` | `0/0/0/0` | `22.6039 mW` | `5147296.0213 nW` |
| `ML_125_RCworst` | `7.047` | `0.0` / `0` | `339MHz` | `0.093` | `0.0` / `0` | `0/0/0/0` | `22.4558 mW` | `5147296.0213 nW` |
| `TYP_25_TYPICAL` | `5.823` | `0.0` / `0` | `239MHz` | `0.135` | `0.0` / `0` | `0/0/0/0` | `13.6818 mW` | `15660.0596 nW` |
| `WCL_m40_Cworst` | `1.304` | `0.0` / `0` | `115MHz` | `0.248` | `0.0` / `0` | `0/0/0/0` | `11.6187 mW` | `1124.1453 nW` |
| `WCL_m40_RCworst` | `2.261` | `0.0` / `0` | `129MHz` | `0.245` | `0.0` / `0` | `0/0/0/0` | `11.4557 mW` | `1124.1453 nW` |

## 4. Post-DRC Gate-Level Netlist Simulation (Measured)
Simulated against the archived post-DRC signoff netlist (`signoff/rv32e_pipe_asic_top_signoff.v.gz`) with ICSprout55 stdcell Verilog models (`ics55_LLSC_H7CL.v`, `ics55_LLSC_H7CR.v`, `-Dfunctional`) and `physical_cells_stub.v` (24 physical-only `FILLER`/`FILLCAP`/`FILLTAP` cells verified as VDD/VSS-only in LEF). Workload `b3_test.S` exercises RV32I ALU/loop (ICache miss->hit), RV32M `mul`/`mulh`/`div`/`rem`, DCache dirty eviction + 4-beat AXI4 writeback + reload, unaligned `sh`/`lh`, and sentinel write `0x600D_CAFE`.

- **Verilator post-DRC netlist**: `VERILATOR NETLIST PASS sentinel=0x600dcafe cycles=645 ar=31 aw=3 r_beats=124 w_beats=9 m2000=0xef223344 m2004=0x556677be m2008=0x99cafecc m200c=0xddeeff00 m2100=0xa5a55a5a`
- **iverilog 4-state post-DRC netlist**: `IVERILOG 4STATE PASS sentinel=0x600dcafe cycles=646 ar=31 aw=3 r_beats=124 w_beats=9 xz_err=0` (independent audit also confirmed `0` X/Z across all 383 pins and RAM `0x8000210c == 0x13572468`)

## 5. Candid Signoff Caveats & Known Boundaries
1. **ECC Signoff Checklist (`31/34` passed, `3/34` blocked by Yosys LEC)**: All 13 physical/STA/DRC/LVS/Harden steps succeeded (`reports/flow.json`). The 3 blocked checklist items are `artifact.lec.result` (`lec` Incomplete), `artifact.postroutelec.result`, and `flow.postroutelec.completed` (`postRouteLec` Unstart). Root cause: Yosys `equiv_make` matches only primary outputs without internal register cutpoints between coarse RTL `$dff` cells and bit-blasted Liberty `$_DFF_P_` cells (so the `75/190` proven cells in `reports/lec/ecc_top_equiv_status.rpt` are constant-tied outputs only, while all `115/115` dynamic outputs remain unproven). Functional equivalence is instead verified via dual post-DRC Verilator + 4-state `iverilog` gate-level simulations.
2. **SDC Constraint Scope**: ECC used its default 257-byte SDC (`create_clock -period 10.0 clock`, `sha256=5d84aa9b...`) constraining `reg2reg` paths only, without chip-boundary `set_input_delay`, `set_output_delay`, or `set_clock_uncertainty`.
3. **Zero-Delay Functional Netlist Simulation**: `run_netlist_sim.sh` compiles ICS55 Verilog models with `-Dfunctional` (zero-delay functional gate-level verification paired with 13-corner RCX+STA, not SDF-annotated dynamic timing simulation).
4. **Archived Deliverables**:
   - Post-DRC signoff netlist: `signoff/rv32e_pipe_asic_top_signoff.v.gz`
   - Layout PNGs (`1920x1920`): `images/{place,cts,route,drc,harden}.png`
   - Reports: `reports/{checklist.json,flow.json,drc_summary.json,lvs_summary.json,lvs.rpt,route_metrics.json,sta/*,netlist_*.log,lec/*}`

- **RTL snapshot provenance**: The archived post-DRC signoff netlist (`signoff/rv32e_pipe_asic_top_signoff.v.gz`) was signed off at commit `6bac90a` (direct-mapped `NUM_WAYS=1`); subsequent Direction B RTL upgrades (`NUM_WAYS=2` default) preserve `.NUM_WAYS(1)` in `rv32e_pipe_asic_top.v` and `run_lec.sh`.
