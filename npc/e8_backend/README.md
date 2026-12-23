# E8 ECC rtl2gds 后端结果

使用 ECC v0.1.0-alpha.10 的 `rtl2gds` preset（Yosys 综合 → floorplan → placement → CTS → legalization → route → DRC → LVS → filler），
tools：oss-cad-suite 的 yosys 0.72，ICSprout55 PDK。命令：

```bash
cd third-party/ecc-cli
export PATH=$HOME/ysyx-workbench/third-party/oss-cad-suite/bin:$PATH
./ecc run --project npc --run-id rtl2gds --overwrite
./ecc status --project npc --run-id rtl2gds
```

结果：**10 个 flow steps 全部 Success**，生成 `npc_filler.gds.gz`（压缩后约 1.6MB）。

- DRC：`drc_count=0`，quality gate pass。
- LVS：`violations=0`，Entity/Net/Instance counts 0 difference；Power connectivity 100%。
- Die area：27159 um^2（164.6 x 165 um），CORE 25856.6 um^2，die utilization 0.40。
- 最终实例数 11204（含 filler），route wirelength 118970.919 um，routing DRC violations 0。
- `checklist.json`: 17 pass / 4 unavailable / 4 failed。`rcx` corner coverage、spef parse health、sta setup/hold 和 harden 尚未运行，因此尚不是完整 signoff package。

尚未：ECOS Studio GUI 的 Export Signoff Package、RCX/STA/harden QoR。
