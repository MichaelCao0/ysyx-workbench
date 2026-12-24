# E7 扩展：NVBoard 外设、IPC/频率校准与流片成本估算

## 1. NVBoard 绑定与 GPIO 外设验证
- 约束文件：`npc/constr/ysyxsoc.nxdc`（绑定 `LD15..LD0`、`SW15..SW0`、`SEG0..SEG7`、`UART_TX`/`UART_RX`）
- 驱动与仿真器：`npc/csrc/ysyxsoc.cpp` 支持 `--board` / `--frames N`（NVBoard 模式）、`--sw HEX`（headless 开关注入）、`--print-gpio`（打印 LED/SW/七段输出）
- 七段数码管：`mygpio_top_apb.v` 已按 NVBoard 低有效 `{A,B,C,D,E,F,G,DP}` 编码更新
- 实测结果（`npc/build/ysyxsoc/VSimTop`）：
  - `gpio-test`：`HIT GOOD TRAP`（`183,434,207` cycles），`led=0x1234`，`seg=85:61:11:85:c1:61:61:71`（`dEAdBEEF`）
  - `gpio-light`：`HIT GOOD TRAP`（`184,087,406` cycles），16 位流水灯循环 + 七段 `2607000F`
  - `gpio-lock`（锁定态 `sw=0x0012`）：`HIT GOOD TRAP`（`183,905,893` cycles），`led=0x0001`，`seg=bAd00012`
  - `gpio-lock`（解锁态 `sw=0x00A5`）：`HIT GOOD TRAP`（`184,034,067` cycles），`led=0xffff`，`seg=26070001`
  - `SDL_VIDEODRIVER=dummy VSimTop ... --board --frames 10`：退出码 0

## 2. IPC 与频率比例校准（minirv-npc / minirv-ysyxsoc）
- **微架构基线**：`minirv_bus.v` 为多周期（FSM）处理器，单条指令在本地 SRAM 路径约需 3–4 周期（IF → EX → MEM/WB），名义 IPC ≈ `0.25–0.33`；在 `ysyxSoC` 经 XIP Flash / PSRAM 总线取指时，受 SPI/PSRAM 串行访存延迟主导，实测启动 + `hello` / `gpio-test` 约 `1.56e8–1.84e8` cycles。
- **E6 `microbench test` 实测**：在 `minirv-npc` 上 `8.26M cycles` 通过。
- **频率比例校准（结合 E8 综合/后端）**：
  - E8 `syn_sta` 综合后估算最高频率：**203 MHz**（ICSprout55 55nm，`CELLA = 10,314`）
  - E8 `rtl2gds` 目标约束频率：**100 MHz**（`clock_port = clock`, `frequency_mhz = 100.0`）
  - 标定换算：若按 `100 MHz` 实际流片频率运行，`1.84e8 cycles`（含 Flash bootloader 搬运）对应真实壁钟时间约 **1.84 秒**；若按 `203 MHz` 综合上限估算约 **0.91 秒**。
  - `am/src/riscv/npc/timer.c` 通过 `mcycle` CSR 换算微秒，可根据目标工作频率 `F_MHz` 调整分频系数（当前 `100 MHz` 对应 `100 cycles/us`）。

## 3. 流片面积与成本估算（ICSprout55 55nm）
- **E8 `rtl2gds` 实测面积**：
  - Die 尺寸：`164.6 um × 165.0 um` = **27,159 um² ≈ 0.0272 mm²**
  - Core 面积：`25,856.6 um²`（利用率 `0.40`，含 filler 共 `11,204` cells）
- **MPW 成本量级估算**（按 55nm 工艺 MPW 行业常见参考单价约 ¥30,000–¥50,000 / mm²，或一生一芯公益流片拼片槽位）：
  - 裸核面积折算比例：`0.0272 mm²` 仅占 `1 mm²` 的 **2.72%**；
  - 按商业 MPW 单价折算纯核面积成本约 **¥800–¥1,400**（实际流片还需计入最小面积起步价、IO Pad Ring 与 SoC 外设共享开销）；
  - 参加一生一芯免费/公益流片计划时，核心面积远低于单颗学生核的面积预算上限，可直接满足流片面积约束。
