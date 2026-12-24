# E7 扩展：NVBoard 外设、IPC/频率校准与流片成本估算

## 1. NVBoard 绑定与 GPIO 外设验证
- 约束文件：`npc/constr/ysyxsoc.nxdc`（绑定 `LD15..LD0`、`SW15..SW0`、`SEG0..SEG7`、`UART_TX`/`UART_RX`）
- 驱动与仿真器：`npc/csrc/ysyxsoc.cpp` 通过 DPI-C `ysyx_trap` 检测停机（不窥探 RTL 内部信号），支持 `--clk-ratio K`（默认 `4`，即 100 MHz CPU / 25 MHz SoC）、`--board` / `--frames N`、`--sw HEX`、`--print-gpio`
- 七段数码管：`mygpio_top_apb.v` 按 NVBoard 低有效 `{A,B,C,D,E,F,G,DP}` 编码
- 堆上限：`abstract-machine/am/src/riscv/npc/trm.c` 在 `__PLATFORM_YSYXSOC` 下设为 `8 MB`，与 `ESP_PSRAM64H` 物理容量一致

## 2. 频率比例校准（已落地到代码与仿真器）
- `abstract-machine/am/src/riscv/npc/timer.c` 在 `__PLATFORM_YSYXSOC` 下读取 `mcycle/mcycleh` 并除以 `100`（对应 100 MHz CPU 时钟）
- `npc/csrc/ysyxsoc.cpp` 默认 `--clk-ratio 4`（每 4 个 `cpuClock` 周期驱动 1 个 25 MHz SoC `clock` 周期），与 `timer.c` 的 100 MHz 标定及 E8 100 MHz 目标约束对齐
- E8 alpha.12 实测多工艺角 STA 最高频率：**187 MHz**（目标 100 MHz，Setup WNS `+4.65 ns`、Hold WNS `+0.09 ns`，13/13 工艺角 PASS）

## 3. 流片面积与成本估算（ICSprout55 55nm）
- E8 alpha.12 Signoff 实测面积：Die `29,446.40 um²`（`0.0294 mm²`），Core `28,089.60 um²`，利用率 `41%`，总功耗 `0.82 mW`
- 按 55nm 商业 MPW 参考单价 ¥30,000–¥50,000 / mm² 折算，纯核面积仅占 `1 mm²` 的 `2.94%`（折算面积成本约 ¥900–¥1,500，不含最小面积起步价与 IO Pad Ring）
