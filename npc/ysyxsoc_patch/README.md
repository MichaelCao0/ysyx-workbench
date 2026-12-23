# E7 ysyxSoC integration patches

`ysyxSoC` is ignored by the workbench git repo. This directory preserves the files
and build script we needed when integrating the minirv SimpleBus CPU into ysyxSoC 2607.

After `bash init.sh ysyxSoC` (branch 2607):

```bash
cd ysyxSoC
sed -i 's/ysyx_00000000/ysyx_michaelcao/g' ready-to-run/minirv/ElaborateTop.v
cp ../npc/ysyxsoc_patch/mygpio_top_apb.v perip/gpio/mygpio_top_apb.v
cd ..
bash npc/ysyxsoc_patch/build_ysyxsoc.sh
```

`ElaborateTop-rename.patch` records the one-line module-name replacement.
`mygpio_top_apb.v` implements the E7 GPIO registers: 0x0 LED, 0x4 switches, 0x8 eight hex 7-seg digits.
`build_ysyxsoc.sh` produces `npc/build/ysyxsoc/VSimTop` with Verilator 5.054 and the flags
`--timescale 1ns/1ns --no-timing -D__VERILOG__ -DPDK_BEHAV -D__UART_TO_CONSOLE__`.

The AM target is `abstract-machine/scripts/minirv-ysyxsoc.mk` (tracked in this repo).
It runs `ysyxSoC/ready-to-run/minirv/gen.sh` and `npc/build/ysyxsoc/VSimTop`.
