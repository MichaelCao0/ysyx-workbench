# E9 入学答辩申请材料

## 已完成

- 已阅读 E9 指定的两篇文章：
  - [提问的智慧](https://github.com/ryanhanwu/How-To-Ask-Questions-The-Smart-Way/blob/master/README-zh_CN.md)
  - [别像弱智一样提问](https://github.com/tangx/Stop-Ask-Questions-The-Stupid-Ways/blob/master/README.md)
- 读后感草稿见 `reflection_zh.md`（约 901 个汉字，不含标点和英文，待本人确认和修改）。
- E 阶段及后续阶段的项目证据与复现步骤已全部归档于本仓库：
  - E4 五项必做数字电路实验（RTL 实现与 `iverilog` 自测）：`npc/e4_circuits/README.md`
  - E6 基准测试记录：`npc/E6_BENCHMARKS.md`
  - E7 `ysyxSoC` 接入、GPIO/CSR 测试、NVBoard 绑定、4:1 频率校准与成本估算：`npc/ysyxsoc_patch/README.md`、`npc/ysyxsoc_patch/E7_CALIBRATION.md`
  - E8 综合、门级网表仿真与 ICSprout55 55nm 13 步后端物理签核：`npc/e8_synthesis/README.md`、`npc/e8_netlist/README.md`、`npc/e8_backend/README.md`
  - 后续进阶里程碑（C/B/A 阶段、流片单文件与严格 SDC 55nm PPA）：`npc/C_STAGE_REPORT.md`、`npc/b3_backend/README.md`、`npc/tapeout/`、`npc/ppa_signoff/PPA_REPORT.md`、`stage-a-linux/`

## 还需要本人完成

1. 打开 E9 讲义给出的《“一生一芯”入学答辩申请指引》飞书文档：
   https://fa45epzd9c7.feishu.cn/docx/JyoFdo2lHoeUblxWgAscqkjSnt5
   该文档需登录飞书查看；请按其中要求核对申请表条目、填写个人信息并提交（如表单单独要求补充 E1-E3 讲义思考题/习题或 E4 开发板上板验收记录，按指引补充）。
2. 核对 `reflection_zh.md` 中的个人经历、姓名和引用，按自己的语气修改后提交。

## 当前已完成的申请证据

- **E4 必做数字电路实验**：实验二、三、六、七、八纯 Verilog RTL 与全量/时序 `iverilog` 自测全部 PASS（`npc/e4_circuits/run_all.sh`；与原课程 DE10-Standard 上板验收的边界说明见 `npc/e4_circuits/README.md`）。
- **E5/E6 主线**：minirv 单周期处理器、AM 支持与基准测试验证完成（见 `npc/E6_BENCHMARKS.md`）。
- **E7 外设与板级校准**：SimpleBus + `ysyxSoC` + UART16550 + CSR/`mcycle` + GPIO + NVBoard 绑定、DPI-C 停机检测与 4:1 时钟频率校准均已落地验证（见 `npc/ysyxsoc_patch/E7_CALIBRATION.md` 与 `npc/ysyxsoc_patch/tests/`）。
- **E8 前端、门级仿真与 55nm 后端签核**：已完成 Verilator `-Wall` lint、ECC 综合、ICSprout55 55nm 13 步完整 RTL-to-GDS 流程与 Harden 签核（实测 Fmax 187 MHz、13/13 工艺角 STA PASS、DRC 0 违例、LVS Clean、Die 29,446.40 um²、功耗 0.82 mW，见 `npc/e8_backend/README.md` 及 `npc/e8_backend/signoff/`），并完成签核网表的 Verilator 与 `iverilog` 四值门级仿真双验证 PASS（见 `npc/e8_netlist/README.md`）。
- **后续全流程完成**：仓库已进一步完成 D -> C -> B（含 B3 55nm 13 步物理签核）-> A（RV32IMAC + Sv32 Linux 6.6.75）及流片单文件/CoreMark/Dhrystone/严格 SDC PPA 签核。
- 最新代码已推送至 https://github.com/MichaelCao0/ysyx-workbench 。
