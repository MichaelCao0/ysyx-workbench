# C 阶段实测报告：5 级流水线 + ICache/DCache + AXI4 Burst + 55nm 综合

## 1. 微架构实现（`npc/vsrc/rv32e_pipe_*`）
- **`rv32e_pipe_core.v`**：5 级顺序流水线（`IF → ID → EX → MEM → WB`），支持完整 RV32E + Zicsr（含 `x16..x31` 越界非法指令捕获、`mstatus` MIE/MPIE/MPP、`ecall`/`mret`/`fence.i`/`ebreak`）、EX-to-EX / MEM-to-EX / WB-to-ID 全路径前递、Load-Use 1 拍停顿气泡、64 项 2-bit BHT + BTB（`fence.i` 与非分支误命中自动失效）以及 64 位硬件性能计数器。
- **`rv32e_icache.v`**：2 KB 直接映射 ICache（128 行 × 16 字节），命中 1 拍返回，缺失发起 4-beat AXI4 INCR Burst 回填（`arlen=3`），支持 `fence.i` 失效与总线错保护。
- **`rv32e_dcache.v`**：2 KB 直接映射写回（Write-Back）DCache（128 行 × 16 字节），支持脏行 4-beat AXI4 INCR 写回（`awlen=3`）+ 4-beat 回填、可缓存区与 MMIO 区跨字非对齐双拍拆分、`fence.i` 全脏行刷写与 MMIO 旁路。
- **`rv32e_pipe_top.v` & `rv32e_pipe.cpp`**：锁定式 2-to-1 AXI4 Burst 读仲裁、片上 CLINT（`0x0200_0000` 支持子字读取）、`ysyxSoC` 兼容 `io_master_*` / `io_slave_*` 接口、`--rand-delay` 每拍随机反压、严格 `Axi4BurstChecker`（16 字节对齐、Burst `wstrb=0xF`、窄传输容器、`RID/BID` 匹配、`rlast/wlast` 精确拍数）与实时 NEMU `.so` DiffTest（含 `ebreak` 停机前最终寄存器与 PC 校验）。

## 2. D 阶段 vs C 阶段性能对比（全部为实测 measured）

| 基准 | D 阶段 `Vrv32e_axi4`（`--rand-delay`） | C 阶段 `Vrv32e_pipe`（`--rand-delay`） | 加速比 | C 阶段 IPC | ICache 命中率 | DCache 命中率 | 分支准确率 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `MicroBench` (`test`, 10 项) | 5,070,640 周期 (`IPC 0.106`) | **886,394 周期** | **5.72×** | **0.6053** | 99.06% | 94.56% | 83.75% |
| `MicroBench` (零等待内存) | 1,732,399 周期 (`Vrv32e_npc`, `0.310`) | **774,795 周期** | **2.24×** | **0.6933** | 99.06% | 94.57% | 83.74% |
| `matrix-mul` (`cpu-tests`) | 1,091,742 周期 (`IPC 0.121`) | **145,805 周期** | **7.49×** | **0.9044** | 99.98% | 97.96% | 88.60% |
| `quick-sort` (`cpu-tests`) | 30,701 周期 (`IPC 0.108`) | **4,473 周期** | **6.86×** | **0.7400** | 98.63% | 98.07% | 89.43% |

- `MicroBench`（`--rand-delay`）下 AXI4 读事务数由 D 阶段 `609,480` 降至 C 阶段 `16,360`（**减少 37.3 倍**），`128,739` 次 AXI4 Burst 协议断言 **0 违例**。

## 3. C 阶段 ArchBench 实测（`ARCH=riscv32e-npc`，`Vrv32e_pipe --perf --diff`，9/9 PASS）

| Benchmark | 周期数 | 指令数 | IPC | ICache 命中率 | DCache 命中率 | 分支准确率 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `000.hello` | 34,090 | 14,939 | 0.4382 | 95.17% | 98.73% | 82.18% |
| `100.blockchain` | 357,357 | 219,421 | 0.6140 | 94.58% | 99.32% | 78.63% |
| `101.igemm` | 61,577 | 29,202 | 0.4742 | 93.59% | 98.85% | 78.03% |
| `102.queen` | 145,529 | 100,009 | 0.6872 | 99.06% | 95.37% | 74.63% |
| `103.dinic` | 248,269 | 171,192 | 0.6895 | 98.22% | 92.28% | 77.59% |
| `105.bf` | 346,230 | 255,251 | 0.7372 | 99.57% | 94.51% | 98.84% |
| `106.qsort` | 154,291 | 118,936 | 0.7709 | 99.19% | 99.11% | 74.69% |
| `107.stream` | 332,653 | 173,462 | 0.5215 | 97.63% | 98.42% | 80.41% |
| `108.ntt` | 488,062 | 388,308 | 0.7956 | 98.13% | 99.71% | 80.04% |

## 4. 55nm ICSprout55 综合与 STA 评估（`ecc-cli-alpha12 --preset syn_sta`）
- **被测模块**：`rv32e_pipe_core`（目标频率 200 MHz / 5.0 ns），Yosys 综合通过，0 检查问题，0 锁存器推断。
- **时序**：关键路径到达时间 **`1.85 ns`**，Setup WNS `+3.091 ns`（0 违例），Hold WNS `+0.118 ns`（0 违例），综合后零线载估算 Fmax **`524 MHz`**（对比 E8 多周期 `minirv` 综合 203 MHz 提升 2.58 倍）。
- **面积与功耗**：标准单元面积 `73,729.88 um²`（`0.0737 mm²`，26,207 leaf cells，含 64 项 BTB/BHT 与 64 位性能计数器），综合估算动态功耗 `13.10 mW`、静态泄漏 `5.56 uW`。
- **流片备注**：当前 `rv32e_icache` / `rv32e_dcache` 采用行为级寄存器数组以便 Verilator 仿真与 1 拍命中验证；进入 B/A 阶段流片前需将 2×2 KB Cache 数据体替换为代工厂同步 SRAM 宏，避免标准单元触发器膨胀。

## 5. 全量功能与审计回归验证
- `cpu-tests`（`Vrv32e_pipe --rand-delay --diff`）：**35/35 PASS** + `wrong` 正常 `HIT BAD TRAP`
- `yield-os`（`--rand-delay --diff`）：500 万周期内退休 3,568,693 指令（`IPC = 0.7137`），交替输出 `ABABABAB`，0 偏差
- `am-tests v`（`--print-gpu --diff`）：`fb_syncs = 1`，非零像素 `110,160 / 120,000`
- 专项回归：非对齐 MMIO（`0xA100_0001/02/07`）、CLINT 子字读（`0x0200_0000..03`）、自修改代码 + `fence.i`、RV32E 非法 `x16` 指令捕获全过
