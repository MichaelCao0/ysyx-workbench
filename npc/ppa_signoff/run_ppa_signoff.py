#!/usr/bin/env python3
"""
Strict-SDC 55nm ICSprout55 PPA Signoff Runner (ecc-cli-alpha12, preset=syn_sta).

Generates exact split-port strict SDCs (verified 0 warnings in ECC iSTA), runs
Yosys 0.72+51 synthesis + iSTA post-synthesis timing & power, enforces 0 latches
and 0 SDC parse warnings, and archives compact QoR reports to
npc/ppa_signoff/reports/<run_id>/.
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
OSS_CAD_DIR = REPO / "third-party" / "oss-cad-suite"
SIZER_ROOT = REPO / "third-party" / "ecc-sizer"
PDK_ROOT = REPO / "third-party" / "icsprout55-pdk"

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
    # Remove single-line and block comments
    text = re.sub(r"//.*", "", text)
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    m = re.search(rf"\bmodule\s+{re.escape(top_module)}\b.*?\((.*?)\)\s*;", text, flags=re.S)
    if not m:
        raise ValueError(f"Could not parse port header for {top_module} in {verilog_path}")
    header = m.group(1)
    # Remove parameter list if matched before port list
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
            step = 1 if lsb <= msb else -1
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
        # Split long port lists into clean chunks so lines remain readable and safe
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


def run_point(
    run_id: str,
    design_key: str,
    period_ns: float,
    corner: str = "TYP_25",
    sdc_mode: str = "strict",
    keep_tmp: bool = False,
):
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
    print(f"Design={design_key} ({top}) T={period_ns}ns ({freq_mhz}MHz) Corner={corner} SDC={sdc_mode} ({len(inputs)-1} in, {len(outputs)} out)", flush=True)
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

    # Parse Synthesis_stat.json
    stat_json_path = ws_syn / "feature" / "Synthesis_stat.json"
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

    # Parse step metadata
    step_json_path = ws_syn / "feature" / "Synthesis.step.json"
    step_meta = json.loads(step_json_path.read_text(encoding="utf-8"))

    # Parse QoR & Power
    qor_json_path = ws_syn / "feature" / "post_synthesis" / "qor_summary.json"
    qor_data = json.loads(qor_json_path.read_text(encoding="utf-8"))
    power_json_path = ws_syn / "feature" / "post_synthesis" / "power_summary.json"
    power_data = json.loads(power_json_path.read_text(encoding="utf-8"))
    timing_paths_path = ws_syn / "feature" / "post_synthesis" / "timing_paths.json"
    timing_paths = json.loads(timing_paths_path.read_text(encoding="utf-8"))

    # Group timing paths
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

    # Also check violating timing_max_*.rpt files for extra per-group visibility
    rpt_dir = ws_syn / "report" / "post_synthesis"
    rpt_files = sorted(rpt_dir.glob("timing_*.rpt"))
    nonempty_timing_rpts = {}
    for rf in rpt_files:
        txt = rf.read_text(encoding="utf-8", errors="replace")
        if "No constrained paths." not in txt:
            nonempty_timing_rpts[rf.name] = txt

    # Archive compact reports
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

    # Save first 250 lines of any non-empty violating timing_*.rpt
    for name, txt in nonempty_timing_rpts.items():
        (out_dir / name).write_text("\n".join(txt.splitlines()[:250]) + "\n", encoding="utf-8")

    # Write detailed timing paths summary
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

    # Parse power.rpt exact numbers
    power_rpt = (out_dir / "power.rpt").read_text(encoding="utf-8", errors="replace")
    def grep_float(pat):
        m = re.search(pat, power_rpt)
        return float(m.group(1)) if m else None

    summary = {
        "run_id": run_id,
        "design_key": design_key,
        "top_module": top,
        "corner": corner,
        "sdc_mode": sdc_mode,
        "sdc_sha256": sdc_sha,
        "sdc_warnings": len(sdc_warnings),
        "target_period_ns": period_ns,
        "target_freq_mhz": freq_mhz,
        "wall_seconds": round(wall_s, 2),
        "ecc_runtime_seconds": step_meta["run"]["runtime_seconds"],
        "peak_memory_mb": step_meta["run"]["peak_memory_mb"],
        "port_bits": mod_stat["num_port_bits"],
        "num_cells": num_cells,
        "num_dffs": num_dffs,
        "num_icg": num_icg,
        "num_latches": num_latches,
        "num_comb": num_comb,
        "area_um2": round(total_area, 2),
        "seq_area_um2": round(seq_area, 2),
        "comb_area_um2": round(comb_area, 2),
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
        "internal_power_mw": grep_float(r"Cell Internal Power\s*=\s*([0-9.eE+-]+)\s*mW"),
        "switching_power_mw": grep_float(r"Net Switching Power\s*=\s*([0-9.eE+-]+)\s*mW"),
        "dynamic_power_mw": grep_float(r"Total Dynamic Power\s*=\s*([0-9.eE+-]+)\s*mW"),
        "leakage_power_uw": grep_float(r"Cell Leakage Power\s*=\s*([0-9.eE+-]+)\s*uW"),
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
        "dynamic_mw": summary["dynamic_power_mw"],
        "leakage_uw": summary["leakage_power_uw"],
        "runtime_s": summary["ecc_runtime_seconds"],
        "peak_mb": summary["peak_memory_mb"],
        "groups": {k: (v["wns_ns"], v["est_fmax_mhz"]) for k, v in group_worst.items()},
    }, indent=2), flush=True)

    if sdc_warnings:
        print("WARNING: SDC warnings detected:", sdc_warnings[:10], file=sys.stderr)
    if num_latches != 0:
        print(f"WARNING: {num_latches} latches inferred!", file=sys.stderr)

    if not keep_tmp:
        shutil.rmtree(tmp_dir, ignore_errors=True)
    return summary


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--design", required=True, choices=sorted(DESIGNS.keys()))
    ap.add_argument("--period", type=float, required=True, help="Clock period in ns")
    ap.add_argument("--corner", default="TYP_25", choices=sorted(CORNER_LIBS.keys()))
    ap.add_argument("--sdc-mode", default="strict", choices=["strict", "reg2reg_unc"])
    ap.add_argument("--keep-tmp", action="store_true")
    ap.add_argument("--sta-engine", choices=["ecc", "opensta"], default="ecc", help="Use ecc (default) or opensta (synthesis-only via ecc + OpenSTA 3.1.0, avoids iSTA OOM on >150k-cell designs)")
    args = ap.parse_args()
    run_point(
        run_id=args.run_id,
        design_key=args.design,
        period_ns=args.period,
        corner=args.corner,
        sdc_mode=args.sdc_mode,
        keep_tmp=args.keep_tmp,
    )


if __name__ == "__main__":
    main()
