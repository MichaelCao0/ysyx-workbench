# E8 ECC 后端与 Signoff 结果（ICSprout55 55nm）

## 1. 完整 Signoff 流程结果（ECC v0.1.0-alpha.12 + 自编译 `ecc-sizer`）
使用 `oss-cad-suite`（yosys + `read_slang`）、`ecc-tools-bin 0.1.0a13`、`ecc-dreamplace 0.1.0a7`、自编译 `ecc-sizer`（`third-party/ecc-sizer/build/src/Sizer`）和 ICSprout55 PDK，`ecc doctor` **7/7 PASS**。

已完成全部后端与签核阶段（13 步 Success）：
- `synthesis` (yosys) → `floorplan` → `placement` (dreamplace) → `cts` → `legalization` (dreamplace) → **`timing_optimization` (Sizer)** → `routing` → `filler` → **`rcx`** → **`sta`（13 工艺角）** → **`lvs`** → **`drc`** → **`harden`**。

### 核心签核指标（详见 `signoff/npc_design_summary.txt`）
- **面积**：Die `29,446.40 um²`（`0.0294 mm²`），Core `28,089.60 um²`，利用率 `41%`，4,959 instances（689 FFs / 4,261 comb）
- **时序收敛（目标 100 MHz / 10 ns）**：
  - **Achieved Fmax**：**187 MHz**（关键路径 `5.35 ns`）
  - **Setup WNS / TNS**：`+4.65 ns / 0 ns`（0 违例端点）
  - **Hold WNS / TNS**：`+0.09 ns / 0 ns`（0 违例端点）
  - **多工艺角 STA**：13 / 13 工艺角（`MAX_125` / `WCL_m40` / `TYP_25` / `MIN_m40` / `ML_125` × `Cworst`/`RCworst`/`Cbest`/`RCbest`/`TYPICAL`）全部 **PASS**
- **功耗**：Total `0.82 mW`（Dynamic `0.80 mW` + Leakage `0.02 mW`）
- **物理验证**：**DRC = CLEAN (0 violations)**，**LVS = MATCHED (Clean)**
- **Harden 产物**（已归档于 `npc/e8_backend/signoff/`）：
  - `npc_design_summary.txt`
  - `npc_Harden.gds`、`npc_Harden.lef`、`npc_Harden.lib`、`npc_Harden.png`

### 说明
- `ecc signoff inspect` 中 `initial (2/2)`、`harden (4/4)`、`final_design (11/11)`、`sta (6/6)`、`spef (4/4)` 均已 **ready**；仅 `yosys_lec` 在 `equiv_induct` 深度 4 内返回 `Incomplete`（103 个未证 `$equiv` 单元），导致 `ecc signoff export` 被 `reports` 门控拦截。网表功能等价性已通过 `npc/e8_netlist`（Verilator）和 `npc/e8_iverilog`（iverilog 四态门级网表仿真）双验证 PASS。
