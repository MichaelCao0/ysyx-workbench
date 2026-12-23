# E9 入学答辩申请材料

## 已完成

- 已阅读 E9 指定的两篇文章：
  - [提问的智慧](https://github.com/ryanhanwu/How-To-Ask-Questions-The-Smart-Way/blob/master/README-zh_CN.md)
  - [别像弱智一样提问](https://github.com/tangx/Stop-Ask-Questions-The-Stupid-Ways/blob/master/README.md)
- 读后感草稿见 `reflection_zh.md`（约 901 个汉字，不含标点和英文，待本人确认和修改）。
- 项目证据和复现步骤见仓库的 `npc/e8_synthesis/README.md`、`npc/ysyxsoc_patch/README.md` 以及工作区的 `ysyx-setup/PROGRESS.md`。

## 还需要本人完成

1. 打开 E9 讲义给出的《“一生一芯”入学答辩申请指引》飞书文档：
   https://fa45epzd9c7.feishu.cn/docx/JyoFdo2lHoeUblxWgAscqkjSnt5
   该文档会跳转到飞书登录，本环境无法读取；请按其中要求核对必做题、填写信息并提交。
2. 核对读后感中的个人经历、姓名和引用，按自己的语气修改后提交。
3. 若第 1 步要求补充 E1–E3 习题、E4 必做数字电路实验、E7 的 NVBoard/性能项或 E8 后端签核包，这些目前仍没有全部完成。

## 当前已完成的申请证据

- E5/E6 主线和 E7 SimpleBus + ysyxSoC + UART16550 + CSR/mcycle + GPIO 已有验证记录。
- E8 已完成 Verilator -Wall lint、iverilog 四值仿真、ECC syn_sta 综合（估计 203 MHz，CELLA 10314）；后端物理设计和签核包未完成。
- 最新代码已 push 到 https://github.com/MichaelCao0/ysyx-workbench 。
