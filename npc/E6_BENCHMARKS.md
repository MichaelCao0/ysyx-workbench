# E6 扩展：ArchBench 基准测试实测记录（`ARCH=minirv-npc`）

## 1. ArchBench 实测结果（`mainargs=test`，共 12 项全部 PASS）

| Benchmark | 结果 | Scored Time (us) | Total Cycles |
| :--- | :--- | ---: | ---: |
| `000.hello` | PASS | 228 | 826,737 |
| `100.blockchain` | PASS | 45,755 | 6,291,699 |
| `101.igemm` | PASS | 1,411 | 2,109,780 |
| `102.queen` | PASS | 39,827 | 5,549,780 |
| `103.dinic` | PASS | 5,346 | 13,643,088 |
| `104.malloc` | PASS | 3,262 | 1,848,281 |
| `105.bf` | PASS | 13,921 | 3,367,911 |
| `106.qsort` | PASS | 3,941 | 8,661,268 |
| `107.stream` | PASS | 8,424 | 7,123,565 |
| `108.ntt` | PASS | 285,827 | 31,338,459 |
| `200.genann` | PASS (21/21) | 2,317,761 | 234,130,239 |
| `203.rsa` | PASS | 872,339 | 89,426,414 |

## 2. `fceux-am`（红白机）状态说明
- `fceux-am/nes/rom/` 目录默认不含受版权保护的 `.nes` ROM 文件；
- `abstract-machine/am/src/riscv/npc/ioe.c` 当前仅实现 `TIMER` 与 `INPUT` 设备，尚未挂载 `AM_GPU_*` 帧缓冲外设；如需运行红白机，放入 `.nes` ROM 并按需补齐 `AM_GPU_FBDRAW` / SDL 帧缓冲即可。
