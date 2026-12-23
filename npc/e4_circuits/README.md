# E4 必做数字电路实验（可仿真实现）

本目录补做 E4 讲义指定的南京大学《数字逻辑与计算机组成》课程必做实验：
实验二、实验三、实验六、实验七、实验八。全部是纯 Verilog，和 E4 NPC 主代码分开，未修改 `npc/vsrc`、`abstract-machine` 等已跟踪文件。

## 一键验证

在 WSL 中运行：

```bash
cd /home/michaelcao/ysyx-workbench/npc/e4_circuits
bash run_all.sh
```

每个子目录的 `run.sh` 用 `iverilog -g2012` 编译对应 testbench，再运行 `vvp`；只有输出以 `PASS` 开头的行，`run.sh` 才算成功。
本次实跑结果（2026-12-24）：

```
=== exp02_decoder_encoder ===
PASS exp02: decoder24/38, encode42, priority_encoder8 (256 inputs), seven_seg_hex
=== exp03_alu ===
PASS exp03: exhaustive 16*16*8 ALU vectors plus corner cases
=== exp06_shift_lfsr ===
PASS exp06: shift_reg8 modes, exhaustive barrel_shifter8, LFSR period 255
=== exp07_ps2_keyboard ===
PASS exp07: PS/2 byte RX, ASCII ROM, key-down count and blank-on-release
=== exp08_vga ===
PASS exp08: 640x480 VGA frame (307200 valid), hsync=50400 low, vsync=1600 low, color bars
ALL E4 CIRCUIT TESTS PASS
```

## 目录与文件

```
common/seven_seg_hex.v                 通用十六进制→七段译码（seg[6:0]=gfedcba，高有效，blank=1 全灭）
exp02_decoder_encoder/
  decode24.v decode38.v encode42.v    2-4 / 3-8 译码器，4-2 编码器
  priority_encoder8.v                 8-3 高位优先编码器（casex；valid 为输入指示位）
  tb_exp02.v                          全输入自测：译码器、4-2、256 种优先编码输入、16 个七段码
exp03_alu/
  alu4.v                              4 位补码 ALU，op 编码按讲义 Table 4
  tb_exp03.v                          16*16*8 全枚举 + 边界用例
exp06_shift_lfsr/
  shift_reg8.v                        8 位通用移位寄存器（Table 6 的 8 种模式）
  barrel_shifter8.v                   8 位组合桶形移位器（left/arith/shamt）
  lfsr8.v                             8 位 Fibonacci LFSR，周期 255，全零保护
  tb_exp06.v                          移位模式、桶形移位器全枚举、LFSR 周期检查
exp07_ps2_keyboard/
  ps2_byte_rx.v                        PS/2 字节接收（start + 8 位 LSB-first + 奇校验 + stop）
  scancode_ascii_rom.v                 PS/2 Set-2 make-code → ASCII 小表
  keyboard_display.v                   键码/ASCII/按键计数 + 松开低四位熄灭
  seg_display8.v                       8 位十六进制 → 8 个七段输出
  tb_exp07.v                           模拟 PS/2 波形，测试 A/H/1/Space 与 F0 松开序列
exp08_vga/
  vga_timing.v                         640x480@~60Hz，800x525 总时序、active/hsync/vsync
  vga_test_top.v                       简化 VGA 颜色条演示（12-bit RGB → 8-bit RGB）
  tb_exp08.v                           完整 420000 周期时序自测
run_all.sh                             一次运行 5 个实验
```

`build/` 是 `run.sh` 生成的中间文件，已被本目录 `.gitignore` 忽略；提交前可删掉。

## 逐项实现与验证

- **实验二：译码器和编码器** — 实现 `decode24`(en)、`decode38`(en)、`encode42`(en)、8-3 的高位优先编码器（8 条 `casex` 优先项，`valid=0` 表示全 0），以及 `seven_seg_hex`。testbench 穷举 256 个 8-3 输入，并逐项检查 4 个译码器输入、4-2 独热输入和 16 个七段码。`casex` 思考题也体现在编码器的优先项中。
- **实验三：加法器与 ALU** — `alu4` 按 000 加、001 减、010 取反、011 与、100 或、101 异或、110 有符号 A<B、111 相等。加减输出 zero/overflow/carry；减法把 `carry` 定义为五位数 `a + ~b + 1` 的最高位（carry=1 表示无借位），overflow 用讲义给出的符号位公式；逻辑/比较操作 overflow=carry=0，zero 是结果是否为零。testbench 覆盖所有 16*16*8 个向量，并单独查了 7+1、-8-1、-1+1 等边界。
- **实验六：移位寄存器 & LFSR** — `shift_reg8` 实现 Table 6 全部 8 种控制（清 0、置数、逻辑左右、算术右、串行输入右移、循环左右）；`barrel_shifter8` 支持 8 位数据、shamt=0..7、左/右、算术/逻辑右；`lfsr8` 使用 `x8 = x4 ^ x3 ^ x2 ^ x0`，seed 复位 8'h01，period 检查恰好 255 并检查 0 状态强制回到 8'h01。桶形移位器穷举 256*8*4 组合。
- **实验七：状态机与键盘输入** — `ps2_byte_rx` 将 ps2 时钟/数据双触发器同步后在下降沿按 LSB-first 收 11 位并检查奇校验/停止位；`scancode_ascii_rom` 用 PS/2 **Set-2** make code 映射小写字母、数字、空格和一些标点（A=1C、H=33、1=16、Space=29）；`keyboard_display` 用 F0 break 前缀处理松开，按住重复 make 不增加计数，`press_count` 饱和到 255。`digit_nibbles` 低两位=scancode、中间两位=ASCII、高两位=press_count、第 4/5 位始终 blank；松开时 `blank[3:0]=1111`，低四位七段输出全灭。
- **实验八：VGA 控制器** — `vga_timing` 用讲义的 1..800 / 1..525 计数器，h_active 145..784、v_active 36..515，输出 active-low 的 hsync/vsync 和有效坐标；`vga_test_top` 按 h_addr 分 8 条 80 像素宽的颜色条，把 12-bit RGB 的每个 4-bit 分量放到 8-bit 输出的高四位。testbench 完整走了 420000 个像素时钟，核对 307200 个 valid 像素、hsync 低 50400 周期、vsync 低 1600 周期、边界坐标和颜色值。

## 与原课程验收的差距 / 未完成项

这些都是 **RTL 仿真**，不是原课程要求的 DE10-Standard 上板验收：没有做 Quartus 工程、管脚约束/比特流、在线评测或 `ECOS`/`Vivado` 结果；本仓库也没有接 VGA 显示器或物理 PS/2 键盘。

- 实验二：上板验收还要求把 LED/七段接到板子；这里用 testbench 检查逻辑真值、未做实际按键/显示约束。
- 实验三：4-bit 补码 ALU 功能全实现；没有做原课程的按键/拨码开关板级输入。
- 实验六：没有做按钮去抖时钟、十六进制数码管板级显示；没有实现讲义思考题里的 32 位 RV32I 桶形移位器（只做了实验要求的 8 位）。
- 实验七：PS/2 用时钟同步后采样下降沿，未做 16×过采样接收；不支持 E0 扩展码/方向键、小键盘、Shift/Ctrl/CapsLock 等**高级选做**，也不处理同时按多键；ROM 只覆盖字母数字、空格和部分标点，字母为小写。键盘仿真波形按 Set-2 生成。没有板上实际键盘验证。
- 实验八：只实现了显示时序与颜色条（满足“时序自测”和简化色彩输出），未实现 640×512×12-bit 真实显存/mif 图片/WRAM 推断，也没有弹性碰撞动画、VGA DAC 板级约束。

总体上：五个实验的**核心组合/时序逻辑与自测**已完成并通过；凡是需要原课程开发板、在线验收或大规模显存/高级键盘协议的项目都明确留在上面的差距里。
