#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKBENCH_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SPEC_MD="$WORKBENCH_DIR/ysyxSoC/spec/cpu-interface.md"
RV32EM_V="$SCRIPT_DIR/ysyx_26070001.v"
LINUX_V="$SCRIPT_DIR/ysyx_26070001_linux.v"

echo "=== [0/4] Deterministic Packaging Check ==="
python3 "$SCRIPT_DIR/pack_tapeout.py"
HASH1_RV32EM="$(sha256sum "$RV32EM_V" | awk '{print $1}')"
HASH1_LINUX="$(sha256sum "$LINUX_V" | awk '{print $1}')"
python3 "$SCRIPT_DIR/pack_tapeout.py"
HASH2_RV32EM="$(sha256sum "$RV32EM_V" | awk '{print $1}')"
HASH2_LINUX="$(sha256sum "$LINUX_V" | awk '{print $1}')"
if [[ "$HASH1_RV32EM" != "$HASH2_RV32EM" || "$HASH1_LINUX" != "$HASH2_LINUX" ]]; then
  echo "FAIL: pack_tapeout.py is non-deterministic!" >&2
  exit 1
fi
echo "PASS: Deterministic packaging verified (SHA-256: rv32em=${HASH1_RV32EM:0:12}, linux=${HASH1_LINUX:0:12})"

echo "=== [1/4] Rule 1: Single-File Naming, cpu-interface.md Port Audit & Open Address Space ==="
if [[ ! -f "$SPEC_MD" ]]; then
  echo "FAIL: Missing ysyxSoC port spec: $SPEC_MD" >&2
  echo "Hint: Initialize/checkout ysyxSoC at $WORKBENCH_DIR/ysyxSoC so spec/cpu-interface.md is present." >&2
  exit 1
fi
python3 - "$SPEC_MD" "$RV32EM_V" "$LINUX_V" <<'PYEOF'
import pathlib
import re
import sys

spec_path, rv32em_path, linux_path = [pathlib.Path(p) for p in sys.argv[1:4]]

def parse_spec_ports(md_text: str) -> dict[str, tuple[str, str]]:
    ports: dict[str, tuple[str, str]] = {}
    for line in md_text.splitlines():
        if not line.strip().startswith("|"):
            continue
        cells = [c.strip().strip("`") for c in line.strip().strip("|").split("|")]
        if len(cells) >= 3 and cells[1] in ("input", "output") and cells[2]:
            ports[cells[2]] = (cells[1], "")
        elif len(cells) == 6:
            # Master columns [0..2], Slave columns [3..5]
            for base in (0, 3):
                direction, width, name = cells[base], cells[base + 1], cells[base + 2]
                if direction in ("input", "output") and name:
                    ports[name] = (direction, width.replace(" ", ""))
    return ports

def strip_comments(v_text: str) -> str:
    v_text = re.sub(r"/\*.*?\*/", "", v_text, flags=re.DOTALL)
    v_text = re.sub(r"//.*", "", v_text)
    return v_text

def parse_modules_and_top_ports(v_path: pathlib.Path, top_name: str):
    raw = v_path.read_text(encoding="utf-8")
    clean = strip_comments(raw)
    modules = re.findall(r"^\s*module\s+([A-Za-z_][A-Za-z0-9_]*)\b", clean, re.MULTILINE)
    prefix = f"{top_name}_"
    bad_mods = [m for m in modules if m != top_name and not m.startswith(prefix)]
    if bad_mods:
        raise SystemExit(f"FAIL: {v_path.name} has unprefixed modules: {bad_mods}")
    if top_name not in modules:
        raise SystemExit(f"FAIL: {v_path.name} missing top module {top_name}")

    # Extract top module header port list
    m = re.search(
        rf"\bmodule\s+{re.escape(top_name)}\b\s*(?:#\s*\((?:[^()]|\([^()]*\))*\)\s*)?\((.*?)\)\s*;",
        clean,
        re.DOTALL,
    )
    if not m:
        raise SystemExit(f"FAIL: Cannot parse top module port header for {top_name}")
    port_block = m.group(1)
    ports: dict[str, tuple[str, str]] = {}
    for entry in port_block.split(","):
        tok = " ".join(entry.strip().split())
        if not tok:
            continue
        pm = re.match(
            r"^(input|output)\s+(?:(?:wire|reg)\s+)?(?:\[\s*([0-9]+\s*:\s*[0-9]+)\s*\]\s+)?([A-Za-z_][A-Za-z0-9_]*)$",
            tok,
        )
        if not pm:
            raise SystemExit(f"FAIL: Unrecognized port declaration in {top_name}: '{tok}'")
        direction = pm.group(1)
        width = f"[{pm.group(2).replace(' ', '')}]" if pm.group(2) else ""
        name = pm.group(3)
        if name in ports:
            raise SystemExit(f"FAIL: Duplicate port '{name}' in {top_name}")
        ports[name] = (direction, width)
    return modules, ports, clean

spec_ports = parse_spec_ports(spec_path.read_text(encoding="utf-8"))
if len(spec_ports) != 61:
    raise SystemExit(f"FAIL: Expected 61 ports in cpu-interface.md, parsed {len(spec_ports)}")

rv_mods, rv_ports, rv_clean = parse_modules_and_top_ports(rv32em_path, "ysyx_26070001")
if rv_ports != spec_ports:
    extra = sorted(set(rv_ports) - set(spec_ports))
    missing = sorted(set(spec_ports) - set(rv_ports))
    diff = {k: (rv_ports[k], spec_ports[k]) for k in set(rv_ports) & set(spec_ports) if rv_ports[k] != spec_ports[k]}
    raise SystemExit(f"FAIL: ysyx_26070001 port mismatch! extra={extra}, missing={missing}, diff={diff}")

# Verify open address space: zero internal CLINT interception in ysyx_26070001.v
for forbidden in ("16'h0200", "clint_mtime", "rd_to_clint", "wr_to_clint"):
    if forbidden in rv_clean:
        raise SystemExit(f"FAIL: ysyx_26070001.v still contains internal CLINT token '{forbidden}'")

expected_linux_ports = dict(spec_ports)
expected_linux_ports["io_ext_irq"] = ("input", "[31:1]")
lx_mods, lx_ports, _ = parse_modules_and_top_ports(linux_path, "ysyx_26070001_linux")
if lx_ports != expected_linux_ports:
    extra = sorted(set(lx_ports) - set(expected_linux_ports))
    missing = sorted(set(expected_linux_ports) - set(lx_ports))
    diff = {k: (lx_ports[k], expected_linux_ports[k]) for k in set(lx_ports) & set(expected_linux_ports) if lx_ports[k] != expected_linux_ports[k]}
    raise SystemExit(f"FAIL: ysyx_26070001_linux port mismatch! extra={extra}, missing={missing}, diff={diff}")

print(f"PASS: ysyx_26070001.v -> {len(rv_mods)} modules ({', '.join(rv_mods)}), exact {len(rv_ports)}/61 cpu-interface.md ports, open address space verified")
print(f"PASS: ysyx_26070001_linux.v -> {len(lx_mods)} modules ({', '.join(lx_mods)}), exact {len(lx_ports)}/62 ports (61 cpu-interface.md + io_ext_irq)")
PYEOF

echo "=== [2/4] Rule 2: Zero negedge Check ==="
if grep -niE '\bnegedge\b' "$RV32EM_V" "$LINUX_V"; then
  echo "FAIL: Found negedge in tapeout Verilog!" >&2
  exit 1
fi
echo "PASS: 0 occurrences of negedge in ysyx_26070001.v and ysyx_26070001_linux.v"

echo "=== [3/4] Rule 3: Verilator --lint-only -Wall (0 warnings) ==="
verilator --lint-only -Wall --top-module ysyx_26070001 "$RV32EM_V"
echo "PASS: ysyx_26070001.v (default: 64-set 2-way SYNC_READ=0 BP=128) -> 0 warnings"

verilator --lint-only -Wall --top-module ysyx_26070001 \
  -GNUM_SETS=16 -GNUM_WAYS=1 -GSYNC_READ=1 -GBP_ENTRIES=16 "$RV32EM_V"
echo "PASS: ysyx_26070001.v (ASIC config: 16-set 1-way SYNC_READ=1 BP=16) -> 0 warnings"

verilator --lint-only -Wall --top-module ysyx_26070001_linux "$LINUX_V"
echo "PASS: ysyx_26070001_linux.v (default: IC_SETS=256, DC_SETS=256) -> 0 warnings"

verilator --lint-only -Wall --top-module ysyx_26070001_linux \
  -GIC_SETS=4 -GDC_SETS=4 "$LINUX_V"
echo "PASS: ysyx_26070001_linux.v (compact: IC_SETS=4, DC_SETS=4) -> 0 warnings"

echo "=== [4/4] Rule 4: Yosys 0-Latch Check ==="
yosys -q -p "
  read_verilog $RV32EM_V;
  chparam -set NUM_SETS 16 -set NUM_WAYS 1 -set SYNC_READ 1 -set BP_ENTRIES 16 ysyx_26070001;
  hierarchy -check -top ysyx_26070001;
  proc;
  opt_clean;
  select -assert-none t:\$dlatch t:\$dlatchsr t:\$adlatch
"
echo "PASS: Yosys 0-latch check on ysyx_26070001 (NUM_SETS=16, NUM_WAYS=1, SYNC_READ=1, BP_ENTRIES=16)"

yosys -q -p "
  read_verilog $RV32EM_V;
  chparam -set NUM_SETS 16 -set NUM_WAYS 2 -set SYNC_READ 0 -set BP_ENTRIES 16 ysyx_26070001;
  hierarchy -check -top ysyx_26070001;
  proc;
  opt_clean;
  select -assert-none t:\$dlatch t:\$dlatchsr t:\$adlatch
"
echo "PASS: Yosys 0-latch check on ysyx_26070001 (NUM_SETS=16, NUM_WAYS=2, SYNC_READ=0, BP_ENTRIES=16)"

yosys -q -p "
  read_verilog $LINUX_V;
  chparam -set IC_SETS 4 -set DC_SETS 4 ysyx_26070001_linux;
  hierarchy -check -top ysyx_26070001_linux;
  proc;
  opt_clean;
  select -assert-none t:\$dlatch t:\$dlatchsr t:\$adlatch
"
echo "PASS: Yosys 0-latch check on ENTIRE ysyx_26070001_linux hierarchy (IC_SETS=4, DC_SETS=4, incl. _top/_core/_muldiv/_rvc_dec/_mmu/_plic_clint)"

echo "=== ALL TAPEOUT GATE CHECKS PASSED ==="
