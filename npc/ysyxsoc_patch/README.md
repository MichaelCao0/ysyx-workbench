# E7 ysyxSoC integration patches

`ysyxSoC` and `am-kernels` are ignored by the workbench git repo. This directory preserves the
patches, peripheral RTL, build scripts, and custom AM tests needed for ysyxSoC 2607 integration.

After `bash init.sh ysyxSoC` (branch 2607):

```bash
bash npc/patches/apply_patches.sh
bash npc/ysyxsoc_patch/build_ysyxsoc.sh
```

Or apply only the Stage E7 `minirv` patch manually:

```bash
git -C ysyxSoC apply ../npc/ysyxsoc_patch/ElaborateTop-rename.patch
cp npc/ysyxsoc_patch/mygpio_top_apb.v ysyxSoC/perip/gpio/mygpio_top_apb.v
bash npc/ysyxsoc_patch/build_ysyxsoc.sh
```

- `ElaborateTop-rename.patch` records the one-line module-name replacement (`ysyx_00000000` -> `ysyx_michaelcao`).
- `mygpio_top_apb.v` implements the E7 GPIO registers: `0x0` LED, `0x4` switches, `0x8` eight hex 7-seg digits.
- `build_ysyxsoc.sh` builds `npc/build/ysyxsoc/VSimTop` (E7 `minirv` + NVBoard); `build_ysyxsoc_pipe.sh` builds `npc/build/ysyxsoc_pipe/Vysyxsoc_pipe` (Stage B/C pipelined RV32EM + real ysyxSoC peripherals).
- `tests/` archives the Stage E7 custom AM tests (`csr-test`, `gpio-test`, `gpio-light`, `gpio-lock`); `csr-test` and `gpio-test` match the working copies installed under `am-kernels/tests/`.

The AM target is `abstract-machine/scripts/minirv-ysyxsoc.mk` (tracked in this repo).
It runs `ysyxSoC/ready-to-run/minirv/gen.sh` and `npc/build/ysyxsoc/VSimTop`.
