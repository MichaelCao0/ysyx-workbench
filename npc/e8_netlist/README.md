# E8 门级网表仿真

用 ECC 综合出的 `npc/e8_synthesis/npc_Synthesis_sim.v.gz`，加上 ICSprout55 H7CL/H7CR 标准单元 verilog 模型，
在 Verilator 5.054 下做门级仿真。`ysyx_michaelcao` 综合后的复位 PC 是 0x30000000，
所以驱动在 0x30000000 放了两条引导指令（lui x5,0x80000; jalr x0,0(x5)）跳到 0x80000000。

`netlist_write.S` 是一段只使用 minirv 指令的测试程序：往 0x80080000 写 0x12345678，然后 ebreak。
`netlist_sim.cpp` 实现 1 周期延迟的 SimpleBus 内存，并通过「发起过请求后连续 200 周期无请求」判断停机。

```bash
bash npc/e8_netlist/build_and_run.sh --max-cycles 1000
```

结果：

```
NETLIST PASS marker=0x12345678 cycles=227 quiescent=1 ifu=9 lsu=1 writes=1 ... wdata=0x12345678 wmask=0xf
```

`run_iverilog_netlist.sh` 用 iverilog 12 做四值门级仿真：

```
NETLIST 4STATE PASS marker=0x12345678
```

说明：Verilator 对 PDK 模型给出若干 IMPLICIT 警告；编译使用 `-Wno-fatal`。iverilog 对时序检查给出 warning，但功能仿真通过。
