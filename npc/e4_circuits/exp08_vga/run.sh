#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
iverilog -g2012 -s tb_exp08 -o build/tb_exp08 tb_exp08.v vga_timing.v vga_test_top.v
vvp build/tb_exp08 | tee build/out.txt
grep -q '^PASS' build/out.txt
iverilog -g2012 -s tb_exp08_anim -o build/tb_exp08_anim tb_exp08_anim.v vga_timing.v vga_anim_top.v
vvp build/tb_exp08_anim | tee build/out_anim.txt
grep -q '^PASS' build/out_anim.txt
