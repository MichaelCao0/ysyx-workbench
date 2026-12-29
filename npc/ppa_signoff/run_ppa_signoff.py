#!/usr/bin/env python3
"""
Strict-SDC 55nm ICSprout55 PPA Signoff Runner (ecc-cli-alpha12 & OpenSTA 3.1.0).

Generates exact split-port strict SDCs (verified 0 warnings in ECC iSTA and
OpenSTA), runs Yosys 0.72+51 synthesis + post-synthesis timing & power (via ECC
iSTA or synthesis-only Yosys + OpenSTA), enforces 0-latch and 0-SDC-warning
gates with non-zero exit codes on violation, and archives compact QoR reports
to npc/ppa_signoff/reports/<run_id>/.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
PPA_DIR = REPO / "npc" / "ppa_signoff"
REPORTS_DIR = PPA_DIR / "reports"
ECC_BIN = REPO / "third-party" / "ecc-cli-alpha12" / "ecc"
ECC_YOSYS_DIR = (
    REPO / "third-party" / "ecc-cli-alpha12" / "_internal" / "chipcompiler" / "tools" / "yosys"
)
OSS_CAD_DIR = REPO / "third-party" / "oss-cad-suite"
SIZER_ROOT = REPO / "third-party" / "ecc-sizer"
PDK_ROOT = REPO / "third-party" / "icsprout55-pdk"

# Matches chipcompiler/data/pdk.py ICSprout55 synthesis cell parameters.
ICS55_TIE_HIGH_CELL = "TIEHIH7R"
ICS55_TIE_HIGH_PORT = "Z"
ICS55_TIE_LOW_CELL = "TIELOH7R"
ICS55_TIE_LOW_PORT = "Z"
ICS55_ABC_DRIVER_CELL = "BUFX0P5H7R"
ICS55_ABC_LOAD = 0.015

CORNER_LIBS = {
    "TYP_25": [
        str(PDK_ROOT / "IP/STD_cell/ics55_LLSC_H7C_V1p10C100/ics55_LLSC_H7CR/liberty/ics55_LLSC_H7CR_typ_tt_1p2_25_nldm.lib"),
        str(PDK_ROOT / "IP/STD_cell/ics55_LLSC_H7C_V1p10C100/ics55_LLSC_H7CL/liberty/ics55_LLSC_H7CL_typ_tt_1p2_25_nldm.lib"),
    ],
    "MAX_125": [
        str(PDK_ROOT / "IP/STD_cell/ics55_LLSC_H7C_V1p10C100/ics55_LLSC_H7CR/liberty/ics55_LLSC_H7CR_ss_rcworst_1p08_125_nldm.lib"),
        str(PDK_ROOT / "IP/STD_cell/ics55_LLSC_H7C_V1p10C100/ics55_LLSC_H7CL/liberty/ics55_LLSC_H7CL_ss_rcworst_1p08_125_nldm.lib"),
    ],
}

LEFS = [
    str(PDK_ROOT / "IP/STD_cell/ics55_LLSC_H7C_V1p10C100/ics55_LLSC_H7CR/lef/ics55_LLSC_H7CR_ecos.lef"),
    str(PDK_ROOT / "IP/STD_cell/ics55_LLSC_H7C_V1p10C100/ics55_LLSC_H7CL/lef/ics55_LLSC_H7CL_ecos.lef"),
]

DONT_USE = ["*AO222*", "*2BB2*", "*AOI222*", "*AOI33*", "*OA222*", "*OAI222*", "*OAI33*", "*NOR4*"]

POWER_UNIT_TO_WATTS = {
    "W": 1.0,
    "mW": 1e-3,
    "uW": 1e-6,
    "nW": 1e-9,
    "pW": 1e-12,
}

DESIGNS = {
    "rv32e_pipe_core_bp16": {
        "top": "rv32e_pipe_core_bp16_asic",
        "top_file": PPA_DIR / "rv32e_pipe_core_bp16_asic.v",
        "rtl": [
            REPO / "npc/vsrc/rv32e_muldiv.v",
            REPO / "npc/vsrc/rv32e_pipe_core.v",
            PPA_DIR / "rv32e_pipe_core_bp16_asic.v",
        ],
    },
    "rv32e_pipe_core_bp128": {
        "top": "rv32e_pipe_core_bp128_asic",
        "top_file": PPA_DIR / "rv32e_pipe_core_bp128_asic.v",
        "rtl": [
            REPO / "npc/vsrc/rv32e_muldiv.v",
            REPO / "npc/vsrc/rv32e_pipe_core.v",
            PPA_DIR / "rv32e_pipe_core_bp128_asic.v",
        ],
    },
    "rv32e_pipe_asic_top": {
        "top": "rv32e_pipe_asic_top",
        "top_file": REPO / "npc/b3_backend/rv32e_pipe_asic_top.v",
        "rtl": [
            REPO / "npc/vsrc/rv32e_muldiv.v",
            REPO / "npc/vsrc/rv32e_icache.v",
            REPO / "npc/vsrc/rv32e_dcache.v",
            REPO / "npc/vsrc/rv32e_pipe_core.v",
            REPO / "npc/vsrc/rv32e_pipe_top.v",
            REPO / "npc/b3_backend/rv32e_pipe_asic_top.v",
        ],
    },
    "rv32imac_asic_core": {
        "top": "rv32imac_asic_core",
        "top_file": PPA_DIR / "rv32imac_asic_core.v",
        "rtl": [
            REPO / "npc/vsrc/rv32e_muldiv.v",
            REPO / "npc/vsrc/rv32imac_rvc_dec.v",
            REPO / "npc/vsrc/rv32imac_core.v",
            REPO / "npc/vsrc/rv32imac_mmu.v",
            REPO / "npc/vsrc/rv32imac_plic_clint.v",
            PPA_DIR / "rv32imac_asic_core.v",
        ],
    },
}


def parse_split_ports(verilog_path: Path, top_module: str):
    """Extract input and output ports from top_module header, flattened as Yosys splitnets does."""
    text = verilog_path.read_text(encoding="utf-8")
    text = re.sub(r"//.*", "", text)
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    m = re.search(rf"\bmodule\s+{re.escape(top_module)}\b.*?\((.*?)\)\s*;", text, flags=re.S)
    if not m:
        raise ValueError(f"Could not parse port header for {top_module} in {verilog_path}")
    header = m.group(1)
    if re.search(rf"\bmodule\s+{re.escape(top_module)}\s*#\s*\(", text, flags=re.S):
        m2 = re.search(
            rf"\bmodule\s+{re.escape(top_module)}\s*#\s*\(.*?\)\s*\((.*?)\)\s*;",
            text,
            flags=re.S,
        )
        if m2:
            header = m2.group(1)

    inputs = []
    outputs = []
    port_re = re.compile(
        r"\b(input|output)\s+(?:wire\s+|reg\s+)?(?:signed\s+)?(?:\[\s*(\d+)\s*:\s*(\d+)\s*\]\s*)?([A-Za-z_][A-Za-z0-9_]*)"
    )
    for direction, msb_s, lsb_s, name in port_re.findall(header):
        if msb_s and lsb_s:
            msb, lsb = int(msb_s), int(lsb_s)
            lo, hi = (lsb, msb) if lsb <= msb else (msb, lsb)
            # Yosys splitnets flattens bus bits to name_<bit_index>
            bits = [f"{name}_{i}" for i in range(lo, hi + 1)]
        else:
            bits = [name]
        if direction == "input":
            inputs.extend(bits)
        else:
            outputs.extend(bits)
    return inputs, outputs


def generate_strict_sdc(
    period_ns: float,
    inputs: list[str],
    outputs: list[str],
    mode: str = "strict",
    io_pct: float = 0.20,
    setup_unc: float = 0.15,
    hold_unc: float = 0.05,
    out_load_pf: float = 0.02,
) -> str:
    freq_mhz = 1000.0 / period_ns
    non_clk_inputs = [p for p in inputs if p != "clock"]
    lines = [
        f"# Strict Production-Style SDC (ICSprout55 55nm PDK, mode={mode})",
        f"# Target: T = {period_ns:.4f} ns ({freq_mhz:.2f} MHz) | PDK cap unit = 1 pF",
        f"# Ports: {len(non_clk_inputs)} non-clock input bits, {len(outputs)} output bits",
        f"set clk_period {period_ns:.4f}",
        "create_clock -name clock -period $clk_period [get_ports clock]",
        f"set_clock_uncertainty -setup {setup_unc:.4f} [get_clocks clock]",
        f"set_clock_uncertainty -hold {hold_unc:.4f} [get_clocks clock]",
    ]
    if mode == "strict":
        lines.append(f"set io_delay [expr $clk_period * {io_pct:.2f}]")
        chunk = 32
        for i in range(0, len(non_clk_inputs), chunk):
            grp = " ".join(non_clk_inputs[i : i + chunk])
            lines.append(f"set_input_delay $io_delay -clock clock [get_ports {{{grp}}}]")
        for i in range(0, len(outputs), chunk):
            grp = " ".join(outputs[i : i + chunk])
            lines.append(f"set_output_delay $io_delay -clock clock [get_ports {{{grp}}}]")
        for i in range(0, len(outputs), chunk):
            grp = " ".join(outputs[i : i + chunk])
            lines.append(f"set_load {out_load_pf:.4f} [get_ports {{{grp}}}]")
    elif mode == "reg2reg_unc":
        lines.append("# reg2reg + clock uncertainty only (no boundary I/O delay/load) for isolating core Fmax")
    else:
        raise ValueError(f"Unknown SDC mode: {mode}")
    return "\n".join(lines) + "\n"


def parse_power_metric(power_rpt: str, label: str, target_unit: str = "mW"):
    """Parse a power line supporting W, mW, uW, nW, and pW and convert to target_unit."""
    m = re.search(rf"{label}\s*=\s*([0-9.eE+-]+)\s*(mW|uW|nW|pW|W)\b", power_rpt)
    if not m:
        return None
    val = float(m.group(1))
    src_unit = m.group(2)
    watts = val * POWER_UNIT_TO_WATTS[src_unit]
    converted = watts / POWER_UNIT_TO_WATTS[target_unit]
    return round(converted, 7)


def classify_path(p: dict) -> str:
    sp = p.get("start_point", "")
    ep = p.get("end_point", "")
    s_kind = "reg" if ":" in sp else "in"
    e_kind = "reg" if ":" in ep else "out"
    return f"{s_kind}2{e_kind}"


def format_path_detail(p: dict, idx: int) -> str:
    kind = classify_path(p)
    lines = [
        f"--- Path #{idx} [{p['analysis_type'].upper()} / {kind}] slack={p['slack_ns']:.4f} ns "
        f"(arr={p['arrival_ns']:.4f} ns, req={p['required_ns']:.4f} ns) ---",
        f"  Start: {p['start_point']}",
        f"  End:   {p['end_point']}",
    ]
    stages = p.get("stages", [])
    cell_stages = [s for s in stages if s.get("kind") in ("point", "cell_arc")]
    lines.append(f"  Logic depth (cell arcs): {sum(1 for s in stages if s.get('kind') == 'cell_arc')}")
    for s in cell_stages:
        lines.append(
            f"    {s['arrival_ns']:7.4f} ns (+{s['incremental_delay_ns']:6.4f}) "
            f"[{s['transition']:4s}] {s.get('cell','PORT'):18s} {s['pin']}"
        )
    return "\n".join(lines)


def parse_synthesis_stat(stat_json_path: Path, top: str) -> dict:
    stat_data = json.loads(stat_json_path.read_text(encoding="utf-8"))
    top_mod_key = f"\\{top}"
    if top_mod_key not in stat_data["modules"]:
        top_mod_key = next(iter(stat_data["modules"].keys()))
    mod_stat = stat_data["modules"][top_mod_key]
    cells_by_type = mod_stat.get("num_cells_by_type", {})

    num_cells = mod_stat["num_cells"]
    total_area = mod_stat["area"]
    seq_area = mod_stat.get("sequential_area", 0.0)
    comb_area = total_area - seq_area
    num_dffs = sum(v for k, v in cells_by_type.items() if "DFF" in k)
    num_latches = sum(v for k, v in cells_by_type.items() if ("LAT" in k or "DLATCH" in k))
    num_icg = sum(v for k, v in cells_by_type.items() if ("ICG" in k or "CLKG" in k or "LAGCE" in k or "CG" in k))
    num_comb = num_cells - num_dffs - num_latches - num_icg
    return {
        "port_bits": mod_stat["num_port_bits"],
        "num_cells": num_cells,
        "num_dffs": num_dffs,
        "num_icg": num_icg,
        "num_latches": num_latches,
        "num_comb": num_comb,
        "area_um2": round(total_area, 2),
        "seq_area_um2": round(seq_area, 2),
        "comb_area_um2": round(comb_area, 2),
    }


def resolve_opensta_bin(explicit_bin: str | None = None) -> str | None:
    """Resolve OpenSTA executable from --opensta-bin, $OPENSTA_BIN, or PATH (sta / opensta)."""
    if explicit_bin:
        p = Path(explicit_bin).expanduser()
        if p.is_file() and os.access(p, os.X_OK):
            return str(p)
        return None
    env_bin = os.environ.get("OPENSTA_BIN", "").strip()
    if env_bin:
        p = Path(env_bin).expanduser()
        if p.is_file() and os.access(p, os.X_OK):
            return str(p)
    for name in ("sta", "opensta"):
        found = shutil.which(name)
        if found:
            return found
    return None


def generate_opensta_tcl(
    run_id: str,
    top: str,
    period_ns: float,
    default_corner: str,
    netlist_path: Path,
    sdc_path: Path,
) -> str:
    """Emit a clean, self-contained OpenSTA Tcl script supporting TYP_25 and MAX_125."""
    typ_libs = " ".join(f'"{p}"' for p in CORNER_LIBS["TYP_25"])
    max_libs = " ".join(f'"{p}"' for p in CORNER_LIBS["MAX_125"])
    return f"""# Self-contained OpenSTA strict-SDC timing & power script for {run_id}
# Usage:
#   STA_CORNER=TYP_25  sta -no_init -exit opensta_strict.tcl > opensta_TYP_25.rpt
#   STA_CORNER=MAX_125 sta -no_init -exit opensta_strict.tcl > opensta_MAX_125.rpt
# Optional env overrides: STA_NETLIST=/path/to/netlist.v, STA_SDC=/path/to/strict.sdc

set corner   [expr {{[info exists ::env(STA_CORNER)]  ? $::env(STA_CORNER)  : "{default_corner}"}}]
set netlist  [expr {{[info exists ::env(STA_NETLIST)] ? $::env(STA_NETLIST) : "{netlist_path}"}}]
set sdc_file [expr {{[info exists ::env(STA_SDC)]     ? $::env(STA_SDC)     : "{sdc_path}"}}]
set top_mod  "{top}"

if {{$corner eq "TYP_25"}} {{
  set libs [list {typ_libs}]
}} elseif {{$corner eq "MAX_125"}} {{
  set libs [list {max_libs}]
}} else {{
  puts stderr "ERROR: unsupported STA_CORNER '$corner' (expected TYP_25 or MAX_125)"
  exit 1
}}

foreach lib $libs {{
  read_liberty $lib
}}
read_verilog $netlist
link_design $top_mod
read_sdc $sdc_file

puts "=== SUMMARY ({run_id} | $corner | T={period_ns:.4f}ns) ==="
report_worst_slack -max
report_worst_slack -min
report_tns -max
report_clock_min_period

puts "\\n=== POWER ({run_id} | $corner) ==="
report_power -digits 6

puts "\\n=== SETUP OVERALL TOP 5 ==="
report_checks -path_delay max -group_path_count 5 -format full_clock_expanded -fields {{slew cap input_pins fanout}} -digits 4

puts "\\n=== SETUP REG2REG TOP 5 ==="
report_checks -path_delay max -from [all_registers] -to [all_registers] -group_path_count 5 -digits 4

puts "\\n=== SETUP IN2REG TOP 3 ==="
report_checks -path_delay max -from [remove_from_collection [all_inputs] [get_ports clock]] -to [all_registers] -group_path_count 3 -digits 4

puts "\\n=== SETUP REG2OUT TOP 3 ==="
report_checks -path_delay max -from [all_registers] -to [all_outputs] -group_path_count 3 -digits 4

puts "\\n=== SETUP IN2OUT TOP 3 ==="
report_checks -path_delay max -from [remove_from_collection [all_inputs] [get_ports clock]] -to [all_outputs] -group_path_count 3 -digits 4

puts "\\n=== HOLD OVERALL TOP 3 ==="
report_checks -path_delay min -group_path_count 3 -digits 4
"""


def parse_opensta_report(rpt_text: str, period_ns: float) -> dict:
    """Extract headline timing, power, and SDC warning counts from an OpenSTA report."""
    def grab(pat):
        m = re.search(pat, rpt_text)
        return float(m.group(1)) if m else None

    setup_wns = grab(r"worst slack max\s+([0-9.eE+-]+)")
    hold_wns = grab(r"worst slack min\s+([0-9.eE+-]+)")
    setup_tns = grab(r"tns max\s+([0-9.eE+-]+)")
    reg2reg_fmax = grab(r"clock period_min\s*=\s*[0-9.eE+-]+\s+fmax\s*=\s*([0-9.eE+-]+)")

    internal_mw = switching_mw = dynamic_mw = leakage_uw = None
    m_pow = re.search(
        r"^Total\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)",
        rpt_text,
        flags=re.M,
    )
    if m_pow:
        internal_w = float(m_pow.group(1))
        switching_w = float(m_pow.group(2))
        leakage_w = float(m_pow.group(3))
        internal_mw = round(internal_w * 1e3, 6)
        switching_mw = round(switching_w * 1e3, 6)
        dynamic_mw = round((internal_w + switching_w) * 1e3, 6)
        leakage_uw = round(leakage_w * 1e6, 6)

    est_fmax = None
    if setup_wns is not None and (period_ns - setup_wns) > 0:
        est_fmax = round(1000.0 / (period_ns - setup_wns), 2)

    sdc_warnings = [
        ln.strip()
        for ln in rpt_text.splitlines()
        if (
            ("strict.sdc" in ln and ("Warning" in ln or "Error" in ln))
            or "SDC command failed" in ln
            or "Error:" in ln
        )
    ]

    return {
        "setup_wns_ns": setup_wns,
        "setup_tns_ns": setup_tns,
        "est_fmax_mhz": est_fmax,
        "reg2reg_fmax_mhz": reg2reg_fmax,
        "hold_wns_ns": hold_wns,
        "internal_power_mw": internal_mw,
        "switching_power_mw": switching_mw,
        "dynamic_power_mw": dynamic_mw,
        "leakage_power_uw": leakage_uw,
        "sdc_warnings": sdc_warnings,
    }


def run_yosys_syn_only(
    tmp_dir: Path,
    run_id: str,
    spec: dict,
    freq_mhz: float,
    corner: str,
    env: dict[str, str],
) -> tuple[Path, Path, Path, Path, float]:
    """
    Run ECC alpha12's exact Yosys+ABC synthesis recipe WITHOUT launching ECC iSTA.

    ECC alpha12 only defines presets rtl2gds, syn_sta, and synthesis_lec, and its
    tools/yosys/runner.py unconditionally runs ECC iSTA immediately after Yosys.
    Invoking ECC's bundled yosys_synthesis.tcl directly with OSS CAD Suite Yosys
    reproduces the exact same mapped netlist and stats while never spawning iSTA
    (avoiding iSTA's 25 GB GraphBuilder OOM on >150k-cell designs).
    """
    yosys_bin = OSS_CAD_DIR / "bin" / "yosys"
    if not yosys_bin.is_file():
        raise FileNotFoundError(f"Bundled OSS CAD Suite yosys not found: {yosys_bin}")

    ws_syn = tmp_dir / "default" / "Synthesis_yosys"
    script_dir = ws_syn / "script"
    data_dir = ws_syn / "data"
    out_net_dir = ws_syn / "output"
    report_dir = ws_syn / "report"
    feature_dir = ws_syn / "feature"
    log_dir = ws_syn / "log"
    for d in (script_dir, data_dir / "tmp", out_net_dir, report_dir, feature_dir, log_dir):
        d.mkdir(parents=True, exist_ok=True)

    for fname in ("yosys_synthesis.tcl", "init_tech.tcl"):
        src = ECC_YOSYS_DIR / "scripts" / fname
        if not src.is_file():
            raise FileNotFoundError(f"Missing ECC synthesis script: {src}")
        shutil.copy2(src, script_dir / fname)
    for opt_src in (
        ECC_YOSYS_DIR / "scripts" / "abc-opt.script",
        ECC_YOSYS_DIR / "configs" / "lazy_man_synth_library.aig",
    ):
        if opt_src.is_file():
            shutil.copy2(opt_src, script_dir / opt_src.name)

    top = spec["top"]
    rtl_list = " ".join(str(p.resolve()) for p in spec["rtl"])
    libs = CORNER_LIBS[corner]
    lib_list = " ".join(libs)
    dont_use_list = " ".join(DONT_USE)
    netlist_path = out_net_dir / f"{run_id}_Synthesis.v"
    sim_netlist_path = out_net_dir / f"{run_id}_Synthesis_sim.v"
    stat_json_path = feature_dir / "Synthesis_stat.json"
    check_rpt_path = report_dir / "Synthesis_check.rpt"
    report_stat_path = report_dir / "Synthesis_stat.json"
    yosys_log_path = log_dir / "Synthesis.log"

    global_var_tcl = f"""# Auto-generated by run_ppa_signoff.py (ECC alpha12-compatible synthesis-only)
set top_design {top}
set clk_freq_mhz {freq_mhz}
set use_slang false
set rtl_file [list {rtl_list}]

set final_netlist_file {netlist_path}
set final_netlist_sim_file {sim_netlist_path}
set timing_cell_stat_rpt {report_stat_path}
set timing_cell_count_rpt {check_rpt_path}
set generic_stat_json {report_stat_path}
set synth_stat_json {stat_json_path}
set synth_check_rpt {check_rpt_path}

set keep_hierarchy false
set dont_use_cells [list {dont_use_list}]
set tie_low_cell {ICS55_TIE_LOW_CELL}
set tie_low_port {ICS55_TIE_LOW_PORT}
set tie_high_cell {ICS55_TIE_HIGH_CELL}
set tie_high_port {ICS55_TIE_HIGH_PORT}
set abc_driver_cell {ICS55_ABC_DRIVER_CELL}
set abc_load {ICS55_ABC_LOAD}

set lib_stdcell_list [list {lib_list}]
set lib_list [list {lib_list}]
set tmp_dir {data_dir / 'tmp'}

set clk_period_ps [expr {{1000000.0 / $clk_freq_mhz}}]
file mkdir $tmp_dir
set stat_dir [file dirname $synth_stat_json]
if {{!([file isdirectory $stat_dir])}} {{
    file mkdir $stat_dir
}}
"""
    (data_dir / "global_var.tcl").write_text(global_var_tcl, encoding="utf-8")

    yosys_env = env.copy()
    share_dir = OSS_CAD_DIR / "share" / "yosys"
    if (share_dir / "plugins").is_dir():
        yosys_env["YOSYS_PLUGINPATH"] = str(share_dir / "plugins")
    if (share_dir / "techlibs").is_dir():
        yosys_env["YOSYS_DATDIR"] = str(share_dir)

    t0 = time.time()
    with yosys_log_path.open("w", encoding="utf-8") as lf:
        proc = subprocess.run(
            [str(yosys_bin), "yosys_synthesis.tcl"],
            cwd=str(script_dir),
            env=yosys_env,
            stdout=lf,
            stderr=subprocess.STDOUT,
        )
    wall_s = time.time() - t0
    if proc.returncode != 0 or not netlist_path.is_file() or not stat_json_path.is_file():
        print("YOSYS SYNTHESIS-ONLY RUN FAILED!", file=sys.stderr)
        log_tail = yosys_log_path.read_text(encoding="utf-8", errors="replace")[-2000:]
        print(log_tail, file=sys.stderr)
        sys.exit(proc.returncode or 1)
    return netlist_path, stat_json_path, check_rpt_path, yosys_log_path, wall_s


def run_point(
    run_id: str,
    design_key: str,
    period_ns: float,
    corner: str = "TYP_25",
    sdc_mode: str = "strict",
    keep_tmp: bool = False,
    sta_engine: str = "ecc",
    opensta_bin: str | None = None,
):
    if sta_engine == "opensta" and opensta_bin is not None:
        if resolve_opensta_bin(opensta_bin) is None:
            print(
                f"ERROR: --opensta-bin '{opensta_bin}' does not exist or is not executable.",
                file=sys.stderr,
            )
            sys.exit(2)

    spec = DESIGNS[design_key]
    top = spec["top"]
    freq_mhz = round(1000.0 / period_ns, 4)
    tmp_dir = Path(f"/tmp/ecc_ppa_{run_id}")
    if tmp_dir.exists():
        shutil.rmtree(tmp_dir)
    tmp_dir.mkdir(parents=True)

    # Parse ports and generate strict SDC
    inputs, outputs = parse_split_ports(spec["top_file"], top)
    sdc_text = generate_strict_sdc(period_ns=period_ns, inputs=inputs, outputs=outputs, mode=sdc_mode)
    sdc_path = tmp_dir / "strict.sdc"
    sdc_path.write_text(sdc_text, encoding="utf-8")
    sdc_sha = hashlib.sha256(sdc_text.encode("utf-8")).hexdigest()[:16]

    # Filelist
    fl_path = tmp_dir / "filelist.f"
    fl_path.write_text("\n".join(str(p) for p in spec["rtl"]) + "\n", encoding="utf-8")

    # ecc.toml
    libs = CORNER_LIBS[corner]
    libs_toml = ",\n".join(f'  "{p}"' for p in libs)
    lefs_toml = ",\n".join(f'  "{p}"' for p in LEFS)
    dont_use_toml = ", ".join(f'"{d}"' for d in DONT_USE)
    toml_text = f"""[design]
name = "{run_id}"
top = "{top}"
rtl = ["filelist.f"]
clock_port = "clock"
frequency_mhz = {freq_mhz}

[pdk]
name = "ics55"
root = "{PDK_ROOT}"

[flow]
preset = "syn_sta"

[pdk.overrides]
sdc = "strict.sdc"
libs = [
{libs_toml}
]
lefs = [
{lefs_toml}
]
dont_use = [ {dont_use_toml} ]
"""
    toml_path = tmp_dir / "ecc.toml"
    toml_path.write_text(toml_text, encoding="utf-8")

    env = os.environ.copy()
    env["CHIPCOMPILER_OSS_CAD_DIR"] = str(OSS_CAD_DIR)
    env["CHIPCOMPILER_ECC_SIZER_ROOT"] = str(SIZER_ROOT)
    env["PATH"] = f"{OSS_CAD_DIR / 'bin'}:{SIZER_ROOT / 'build/src'}:{env.get('PATH', '')}"

    print(f"\n==================== RUNNING {run_id} ====================", flush=True)
    print(
        f"Design={design_key} ({top}) T={period_ns}ns ({freq_mhz}MHz) Corner={corner} "
        f"SDC={sdc_mode} Engine={sta_engine} ({len(inputs)-1} in, {len(outputs)} out)",
        flush=True,
    )

    if sta_engine == "opensta":
        netlist_path, stat_json_path, check_rpt_path, yosys_log_path, syn_wall_s = run_yosys_syn_only(
            tmp_dir=tmp_dir,
            run_id=run_id,
            spec=spec,
            freq_mhz=freq_mhz,
            corner=corner,
            env=env,
        )
        syn_stats = parse_synthesis_stat(stat_json_path, top)

        out_dir = REPORTS_DIR / run_id
        if out_dir.exists():
            shutil.rmtree(out_dir)
        out_dir.mkdir(parents=True)

        shutil.copy2(sdc_path, out_dir / "strict.sdc")
        shutil.copy2(toml_path, out_dir / "ecc.toml")
        shutil.copy2(stat_json_path, out_dir / "Synthesis_stat.json")
        if check_rpt_path.is_file():
            shutil.copy2(check_rpt_path, out_dir / "Synthesis_check.rpt")
        shutil.copy2(yosys_log_path, out_dir / "yosys_synthesis.log")

        opensta_tcl_path = out_dir / "opensta_strict.tcl"
        opensta_tcl_text = generate_opensta_tcl(
            run_id=run_id,
            top=top,
            period_ns=period_ns,
            default_corner=corner,
            netlist_path=netlist_path,
            sdc_path=out_dir / "strict.sdc",
        )
        opensta_tcl_path.write_text(opensta_tcl_text, encoding="utf-8")

        if syn_stats["num_latches"] != 0:
            print(
                f"ERROR: Latch inference gate failed: {syn_stats['num_latches']} latches inferred (must be 0).",
                file=sys.stderr,
            )
            if not keep_tmp:
                shutil.rmtree(tmp_dir, ignore_errors=True)
            sys.exit(1)

        sta_exe = resolve_opensta_bin(opensta_bin)
        if not sta_exe:
            summary = {
                "run_id": run_id,
                "design_key": design_key,
                "top_module": top,
                "sta_engine": "opensta",
                "sta_completed": False,
                "corner": corner,
                "sdc_mode": sdc_mode,
                "sdc_sha256": sdc_sha,
                "target_period_ns": period_ns,
                "target_freq_mhz": freq_mhz,
                "syn_wall_seconds": round(syn_wall_s, 2),
                "opensta_tcl": str(opensta_tcl_path),
                "netlist_path": str(netlist_path),
                **syn_stats,
            }
            (out_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
            print(
                f"\nSynthesis-only completed cleanly in {syn_wall_s:.1f}s "
                f"({syn_stats['num_cells']} cells, {syn_stats['num_dffs']} DFF, "
                f"0 latches, {syn_stats['area_um2']} um^2).",
                file=sys.stderr,
            )
            print(
                "ERROR: OpenSTA binary not found (checked --opensta-bin, $OPENSTA_BIN, PATH 'sta' and 'opensta').",
                file=sys.stderr,
            )
            print(
                f"Synthesized netlist preserved at: {netlist_path}\n"
                f"Generated self-contained script : {opensta_tcl_path}\n"
                "Run OpenSTA once installed (or rerun with --opensta-bin /path/to/sta):\n"
                f"  STA_CORNER=TYP_25  sta -no_init -exit {opensta_tcl_path} > {out_dir / 'opensta_TYP_25.rpt'}\n"
                f"  STA_CORNER=MAX_125 sta -no_init -exit {opensta_tcl_path} > {out_dir / 'opensta_MAX_125.rpt'}",
                file=sys.stderr,
            )
            sys.exit(2)

        corner_results = {}
        all_sdc_warnings = []
        sta_t0 = time.time()
        for sta_corner in ("TYP_25", "MAX_125"):
            sta_env = env.copy()
            sta_env["STA_CORNER"] = sta_corner
            sta_env["STA_NETLIST"] = str(netlist_path)
            sta_env["STA_SDC"] = str(out_dir / "strict.sdc")
            proc = subprocess.run(
                [sta_exe, "-no_init", "-exit", str(opensta_tcl_path)],
                cwd=str(out_dir),
                env=sta_env,
                capture_output=True,
                text=True,
            )
            combined = proc.stdout + (("\n" + proc.stderr) if proc.stderr else "")
            rpt_path = out_dir / f"opensta_{sta_corner}.rpt"
            rpt_path.write_text(combined, encoding="utf-8")
            if proc.returncode != 0:
                print(
                    f"ERROR: OpenSTA ({sta_exe}) failed on {sta_corner} (exit {proc.returncode}).\n"
                    f"Synthesized netlist preserved at: {netlist_path}\n"
                    f"{combined[-1500:]}",
                    file=sys.stderr,
                )
                sys.exit(proc.returncode)
            parsed = parse_opensta_report(combined, period_ns)
            corner_results[sta_corner] = parsed
            all_sdc_warnings.extend(parsed["sdc_warnings"])
        sta_wall_s = time.time() - sta_t0

        primary = corner_results[corner]
        summary = {
            "run_id": run_id,
            "design_key": design_key,
            "top_module": top,
            "sta_engine": "opensta",
            "sta_completed": True,
            "opensta_bin": sta_exe,
            "corner": corner,
            "sdc_mode": sdc_mode,
            "sdc_sha256": sdc_sha,
            "sdc_warnings": len(all_sdc_warnings),
            "target_period_ns": period_ns,
            "target_freq_mhz": freq_mhz,
            "syn_wall_seconds": round(syn_wall_s, 2),
            "sta_wall_seconds": round(sta_wall_s, 2),
            "wall_seconds": round(syn_wall_s + sta_wall_s, 2),
            **syn_stats,
            "setup_wns_ns": primary["setup_wns_ns"],
            "setup_tns_ns": primary["setup_tns_ns"],
            "est_fmax_mhz": primary["est_fmax_mhz"],
            "reg2reg_fmax_mhz": primary["reg2reg_fmax_mhz"],
            "hold_wns_ns": primary["hold_wns_ns"],
            "internal_power_mw": primary["internal_power_mw"],
            "switching_power_mw": primary["switching_power_mw"],
            "dynamic_power_mw": primary["dynamic_power_mw"],
            "leakage_power_uw": primary["leakage_power_uw"],
            "opensta_corners": {
                c: {k: v for k, v in d.items() if k != "sdc_warnings"}
                for c, d in corner_results.items()
            },
        }
        (out_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(summary, indent=2), flush=True)

        if not keep_tmp:
            shutil.rmtree(tmp_dir, ignore_errors=True)
        if all_sdc_warnings:
            print(
                f"ERROR: OpenSTA SDC warnings/errors detected ({len(all_sdc_warnings)}): {all_sdc_warnings[:5]}",
                file=sys.stderr,
            )
            sys.exit(1)
        return summary

    # Default path: ECC syn_sta (Yosys + ECC iSTA)
    t0 = time.time()
    proc = subprocess.run(
        [str(ECC_BIN), "run", "--project", str(tmp_dir), "--overwrite", "--plain"],
        cwd=str(tmp_dir),
        env=env,
        capture_output=True,
        text=True,
    )
    wall_s = time.time() - t0
    if proc.returncode != 0:
        print("ECC RUN FAILED!", file=sys.stderr)
        print(proc.stdout[-2000:], file=sys.stderr)
        print(proc.stderr[-2000:], file=sys.stderr)
        sys.exit(proc.returncode)

    ws_syn = tmp_dir / "default" / "Synthesis_yosys"
    sta_log_path = ws_syn / "data" / "sta" / "sta.log"
    sta_log = sta_log_path.read_text(encoding="utf-8", errors="replace") if sta_log_path.is_file() else ""
    sdc_warnings = [
        ln for ln in sta_log.splitlines()
        if ("SDC command failed" in ln or "does not exist" in ln or "Error" in ln)
    ]

    stat_json_path = ws_syn / "feature" / "Synthesis_stat.json"
    syn_stats = parse_synthesis_stat(stat_json_path, top)
    num_cells = syn_stats["num_cells"]
    num_dffs = syn_stats["num_dffs"]
    num_latches = syn_stats["num_latches"]
    num_icg = syn_stats["num_icg"]
    num_comb = syn_stats["num_comb"]
    total_area = syn_stats["area_um2"]
    seq_area = syn_stats["seq_area_um2"]
    comb_area = syn_stats["comb_area_um2"]

    step_json_path = ws_syn / "feature" / "Synthesis.step.json"
    step_meta = json.loads(step_json_path.read_text(encoding="utf-8"))

    qor_json_path = ws_syn / "feature" / "post_synthesis" / "qor_summary.json"
    qor_data = json.loads(qor_json_path.read_text(encoding="utf-8"))
    power_json_path = ws_syn / "feature" / "post_synthesis" / "power_summary.json"
    power_data = json.loads(power_json_path.read_text(encoding="utf-8"))
    timing_paths_path = ws_syn / "feature" / "post_synthesis" / "timing_paths.json"
    timing_paths = json.loads(timing_paths_path.read_text(encoding="utf-8"))

    by_kind = {}
    for p in timing_paths.get("paths", []):
        key = (p["analysis_type"], classify_path(p))
        by_kind.setdefault(key, []).append(p)
    group_worst = {}
    for (atype, kind), plist in sorted(by_kind.items()):
        worst = min(plist, key=lambda x: x["slack_ns"])
        group_worst[f"{atype}_{kind}"] = {
            "count_in_top20": len(plist),
            "wns_ns": round(worst["slack_ns"], 4),
            "arrival_ns": round(worst["arrival_ns"], 4),
            "required_ns": round(worst["required_ns"], 4),
            "start_point": worst["start_point"],
            "end_point": worst["end_point"],
            "est_fmax_mhz": round(1000.0 / (period_ns - worst["slack_ns"]), 2) if (atype == "setup" and (period_ns - worst["slack_ns"]) > 0) else None,
        }

    rpt_dir = ws_syn / "report" / "post_synthesis"
    rpt_files = sorted(rpt_dir.glob("timing_*.rpt"))
    nonempty_timing_rpts = {}
    for rf in rpt_files:
        txt = rf.read_text(encoding="utf-8", errors="replace")
        if "No constrained paths." not in txt:
            nonempty_timing_rpts[rf.name] = txt

    out_dir = REPORTS_DIR / run_id
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True)

    shutil.copy2(sdc_path, out_dir / "strict.sdc")
    shutil.copy2(toml_path, out_dir / "ecc.toml")
    shutil.copy2(stat_json_path, out_dir / "Synthesis_stat.json")
    shutil.copy2(step_json_path, out_dir / "Synthesis.step.json")
    for fname in ["Synthesis_check.rpt"]:
        src = ws_syn / "report" / fname
        if src.is_file():
            shutil.copy2(src, out_dir / fname)
    for fname in ["qor_summary.rpt", "power.rpt"]:
        src = rpt_dir / fname
        if src.is_file():
            shutil.copy2(src, out_dir / fname)
    for fname in ["qor_summary.json", "power_summary.json"]:
        src = ws_syn / "feature" / "post_synthesis" / fname
        if src.is_file():
            shutil.copy2(src, out_dir / fname)

    for name, txt in nonempty_timing_rpts.items():
        (out_dir / name).write_text("\n".join(txt.splitlines()[:250]) + "\n", encoding="utf-8")

    setup_paths = [p for p in timing_paths.get("paths", []) if p["analysis_type"] == "setup"]
    hold_paths = [p for p in timing_paths.get("paths", []) if p["analysis_type"] == "hold"]
    detail_lines = [
        f"Run ID: {run_id} | Design: {top} | T={period_ns} ns ({freq_mhz} MHz) | Corner={corner} | SDC={sdc_mode} (sha256={sdc_sha})",
        f"SDC parse warnings in sta.log: {len(sdc_warnings)}",
        f"Cells: {num_cells} total ({num_dffs} DFF, {num_icg} ICG, {num_latches} Latch, {num_comb} Comb) | Area: {total_area:.2f} um^2 (Seq: {seq_area:.2f}, Comb: {comb_area:.2f})",
        "",
        "=== WORST PATH BY GROUP (from top-20 setup & top-20 hold) ===",
        json.dumps(group_worst, indent=2),
        "",
        "=== TOP 5 SETUP CRITICAL PATHS ===",
    ]
    for idx, p in enumerate(setup_paths[:5], 1):
        detail_lines.append(format_path_detail(p, idx))
    detail_lines.append("")
    detail_lines.append("=== TOP 3 HOLD CRITICAL PATHS ===")
    for idx, p in enumerate(hold_paths[:3], 1):
        detail_lines.append(format_path_detail(p, idx))
    (out_dir / "timing_paths_summary.txt").write_text("\n".join(detail_lines) + "\n", encoding="utf-8")

    power_rpt = (out_dir / "power.rpt").read_text(encoding="utf-8", errors="replace")

    summary = {
        "run_id": run_id,
        "design_key": design_key,
        "top_module": top,
        "sta_engine": "ecc",
        "corner": corner,
        "sdc_mode": sdc_mode,
        "sdc_sha256": sdc_sha,
        "sdc_warnings": len(sdc_warnings),
        "target_period_ns": period_ns,
        "target_freq_mhz": freq_mhz,
        "wall_seconds": round(wall_s, 2),
        "ecc_runtime_seconds": step_meta["run"]["runtime_seconds"],
        "peak_memory_mb": step_meta["run"]["peak_memory_mb"],
        "port_bits": syn_stats["port_bits"],
        "num_cells": num_cells,
        "num_dffs": num_dffs,
        "num_icg": num_icg,
        "num_latches": num_latches,
        "num_comb": num_comb,
        "area_um2": total_area,
        "seq_area_um2": seq_area,
        "comb_area_um2": comb_area,
        "setup_wns_ns": qor_data["summary"]["setup"]["wns"],
        "setup_tns_ns": qor_data["summary"]["setup"]["tns"],
        "setup_nvp": qor_data["summary"]["setup"]["nvp"],
        "est_fmax_mhz": qor_data["summary"]["setup"]["frequency_mhz"],
        "hold_wns_ns": qor_data["summary"]["hold"]["wns"],
        "hold_tns_ns": qor_data["summary"]["hold"]["tns"],
        "hold_nvp": qor_data["summary"]["hold"]["nvp"],
        "cap_vio": qor_data["design_statistics"]["cap"],
        "fanout_vio": qor_data["design_statistics"]["fanout"],
        "tran_vio": qor_data["design_statistics"]["tran"],
        "tdrc_vio": qor_data["design_statistics"]["tdrc"],
        "group_worst": group_worst,
        "internal_power_mw": parse_power_metric(power_rpt, r"Cell Internal Power", "mW"),
        "switching_power_mw": parse_power_metric(power_rpt, r"Net Switching Power", "mW"),
        "dynamic_power_mw": parse_power_metric(power_rpt, r"Total Dynamic Power", "mW"),
        "leakage_power_uw": parse_power_metric(power_rpt, r"Cell Leakage Power", "uW"),
        "power_summary": power_data,
        "nonempty_violating_rpts": sorted(nonempty_timing_rpts.keys()),
    }
    (out_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    print(json.dumps({
        "run_id": run_id,
        "sdc_warnings": len(sdc_warnings),
        "latches": num_latches,
        "cells": num_cells,
        "dffs": num_dffs,
        "icg": num_icg,
        "area_um2": summary["area_um2"],
        "setup_wns_ns": summary["setup_wns_ns"],
        "est_fmax_mhz": summary["est_fmax_mhz"],
        "hold_wns_ns": summary["hold_wns_ns"],
        "switching_mw": summary["switching_power_mw"],
        "dynamic_mw": summary["dynamic_power_mw"],
        "leakage_uw": summary["leakage_power_uw"],
        "runtime_s": summary["ecc_runtime_seconds"],
        "peak_mb": summary["peak_memory_mb"],
        "groups": {k: (v["wns_ns"], v["est_fmax_mhz"]) for k, v in group_worst.items()},
    }, indent=2), flush=True)

    if not keep_tmp:
        shutil.rmtree(tmp_dir, ignore_errors=True)

    gate_errors = []
    if sdc_warnings:
        gate_errors.append(
            f"SDC parse warning gate failed ({len(sdc_warnings)} warnings): {sdc_warnings[:5]}"
        )
    if num_latches != 0:
        gate_errors.append(
            f"Latch inference gate failed: {num_latches} latches inferred (must be 0)"
        )
    if gate_errors:
        for err in gate_errors:
            print(f"ERROR: {err}", file=sys.stderr)
        sys.exit(1)

    return summary


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--design", required=True, choices=sorted(DESIGNS.keys()))
    ap.add_argument("--period", type=float, required=True, help="Clock period in ns")
    ap.add_argument("--corner", default="TYP_25", choices=sorted(CORNER_LIBS.keys()))
    ap.add_argument("--sdc-mode", default="strict", choices=["strict", "reg2reg_unc"])
    ap.add_argument("--keep-tmp", action="store_true")
    ap.add_argument(
        "--sta-engine",
        choices=["ecc", "opensta"],
        default="ecc",
        help="Use ecc (default) or opensta (synthesis-only via ECC Yosys recipe + OpenSTA, avoids iSTA OOM on >150k-cell designs)",
    )
    ap.add_argument(
        "--opensta-bin",
        default=None,
        help="Optional path to OpenSTA executable (overrides $OPENSTA_BIN and PATH lookup for sta/opensta)",
    )
    args = ap.parse_args()
    run_point(
        run_id=args.run_id,
        design_key=args.design,
        period_ns=args.period,
        corner=args.corner,
        sdc_mode=args.sdc_mode,
        keep_tmp=args.keep_tmp,
        sta_engine=args.sta_engine,
        opensta_bin=args.opensta_bin,
    )


if __name__ == "__main__":
    main()
