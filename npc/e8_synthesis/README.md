# E8 ECC synthesis results (NPC / ysyx_michaelcao)

Toolchain: ECC v0.1.0-alpha.10 from openecos-projects/ecc, yosys 0.72+51 (oss-cad-suite 2026-12-22),
ICSprout55 PDK release v1.10.103 (unconfirmed branch), liberty typ_tt_1p2_25 files for H7CR/H7CL.

ECC project was created in `third-party/ecc-cli/npc`; `ecc.toml` and `rtl/filelist.f` are copied here.
Command:

```bash
export PATH="$(pwd)/third-party/oss-cad-suite/bin:$PATH"
cd third-party/ecc-cli
./ecc run --project npc --overwrite
./ecc status --project npc
```

Result: status success; `qor_summary.rpt` reports worst negative slack 5.070 and an
estimated clock frequency of 203 MHz at a 100 MHz target; CELLA=10314.
Power summary: total dynamic 776.7297 uW, leakage 2.0615 uW, total 0.7788 mW.

Generated netlists: `Synthesis_yosys/output/npc_Synthesis.v.gz` (backend) and
`npc_Synthesis_sim.v.gz` (simulation, copied here).

Follow-up completed: post-DRC gate-level netlist simulation (`npc/e8_netlist/README.md`) and full 13-step 55nm RTL-to-GDS physical signoff (`npc/e8_backend/README.md`).
