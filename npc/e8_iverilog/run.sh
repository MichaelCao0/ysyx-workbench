#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
python3 bin2hex.py "$1" > build/program.hex
iverilog -g2012 -s tb_minirv_bus -o build/tb tb_minirv_bus.v ../vsrc/minirv_bus.v ../vsrc/npc_bus.v
cd build && vvp tb
