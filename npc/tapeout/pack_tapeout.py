#!/usr/bin/env python3
"""Deterministic single-file tapeout packager for ysyx_26070001.

Generates two self-contained, single-file Verilog deliverables in npc/tapeout/:
  1. ysyx_26070001.v        - Official B5 / ysyxSoC cpu-interface.md RV32EM 5-stage
                              pipelined processor with open address space (no internal
                              CLINT interception; 100% external addresses over io_master_*).
  2. ysyx_26070001_linux.v  - Stage A RV32IMAC + Sv32 + PLIC/CLINT Linux processor
                              packaged with official AXI4 Master/Slave ports + io_ext_irq.

This script is strictly read-only on ../vsrc/ and produces byte-identical output
across repeated invocations.
"""

from __future__ import annotations

import pathlib
import re
import sys

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
NPC_DIR = SCRIPT_DIR.parent
VSRC_DIR = NPC_DIR / "vsrc"

STUDENT_ID = "26070001"
TOP_NAME = f"ysyx_{STUDENT_ID}"
LINUX_TOP_NAME = f"ysyx_{STUDENT_ID}_linux"


def read_vsrc(filename: str) -> str:
    path = VSRC_DIR / filename
    if not path.is_file():
        raise FileNotFoundError(f"Missing source RTL file: {path}")
    return path.read_text(encoding="utf-8").replace("\r\n", "\n").rstrip() + "\n"


def rename_tokens(src: str, mapping: list[tuple[str, str]]) -> str:
    out = src
    for old, new in mapping:
        out = re.sub(rf"\b{re.escape(old)}\b", new, out)
    return out


def verify_no_negedge(text: str, label: str) -> None:
    matches = [
        (idx + 1, line)
        for idx, line in enumerate(text.splitlines())
        if re.search(r"\bnegedge\b", line, re.IGNORECASE)
    ]
    if matches:
        preview = "; ".join(f"L{ln}: {txt.strip()}" for ln, txt in matches[:5])
        raise ValueError(f"Forbidden 'negedge' found in {label}: {preview}")


def verify_module_prefixes(text: str, top_name: str, expected_modules: list[str]) -> None:
    found = re.findall(r"^\s*module\s+([A-Za-z_][A-Za-z0-9_]*)\b", text, re.MULTILINE)
    if found != expected_modules:
        raise ValueError(
            f"Module list mismatch for {top_name}:\n"
            f"  found:    {found}\n"
            f"  expected: {expected_modules}"
        )
    prefix = f"{top_name}_"
    for mod in found:
        if mod != top_name and not mod.startswith(prefix):
            raise ValueError(f"Module '{mod}' violates '{top_name}' / '{prefix}*' naming rule")


def transform_open_addr_pipe_top() -> str:
    """Read npc/vsrc/rv32e_pipe_top.v directly and specialize for tapeout open address space."""
    src = read_vsrc("rv32e_pipe_top.v")

    # 1. Extract the OPEN_ADDR_SPACE != 0 branch directly from the generate block,
    #    stripping the dead internal-CLINT branch so zero internal CLINT tokens remain.
    gen_pat = re.compile(
        r"[ \t]*// TAPEOUT_GEN_BEGIN: OPEN_ADDR_SPACE\n"
        r"[ \t]*generate\n"
        r"[ \t]*if\s*\(\s*OPEN_ADDR_SPACE\s*!=\s*0\s*\)\s*begin\s*:\s*gen_open_addr\n"
        r"(.*?)"
        r"[ \t]*end\s+else\s+begin\s*:\s*gen_internal_clint\n"
        r".*?"
        r"[ \t]*end\n"
        r"[ \t]*endgenerate\n"
        r"[ \t]*// TAPEOUT_GEN_END: OPEN_ADDR_SPACE\n",
        re.DOTALL,
    )
    m = gen_pat.search(src)
    if not m:
        raise ValueError(
            "Failed to locate OPEN_ADDR_SPACE generate block in npc/vsrc/rv32e_pipe_top.v"
        )
    open_body = "\n".join(
        line[4:] if line.startswith("      ") else line
        for line in m.group(1).splitlines()
    )
    specialized_block = (
        "  // Open Address Space (specialized from rv32e_pipe_top.v OPEN_ADDR_SPACE=1):\n"
        "  // 100% of external addresses traverse io_master_* directly; io_interrupt -> MEIP.\n"
        "  localparam integer OPEN_ADDR_SPACE = 1;\n"
        + open_body
        + "\n"
    )
    src = src[: m.start()] + specialized_block + src[m.end() :]

    # 2. Specialize header defaults for official tapeout (RESET_PC, MARCHID, CACHE_FLASH_EN)
    #    and remove OPEN_ADDR_SPACE from the overrideable parameter list (locked to 1 above).
    param_replacements = [
        (
            r"parameter \[31:0\]\s+RESET_PC\s*=\s*32'h80000000,",
            "parameter [31:0]  RESET_PC        = 32'h3000_0000,",
        ),
        (
            r"parameter \[31:0\]\s+MARCHID\s*=\s*32'h6d696368,",
            "parameter [31:0]  MARCHID         = 32'h018dc9d1,",
        ),
        (
            r"parameter integer CACHE_FLASH_EN\s*=\s*0,",
            "parameter integer CACHE_FLASH_EN  = 1,",
        ),
        (
            r",\n[ \t]*parameter integer OPEN_ADDR_SPACE\s*=\s*0\n",
            "\n",
        ),
    ]
    for pat, repl in param_replacements:
        new_src, count = re.subn(pat, repl, src, count=1)
        if count != 1:
            raise ValueError(f"Expected 1 match for parameter pattern '{pat}' in rv32e_pipe_top.v, got {count}")
        src = new_src

    # 3. Strip stale header comment mentioning internal CLINT
    src = re.sub(
        r"^// and selectable on-chip CLINT .*$",
        "// Specialized for official ysyx B5 open address space (no internal CLINT; io_interrupt -> MEIP).",
        src,
        count=1,
        flags=re.MULTILINE,
    )

    # 4. Rename module tokens to ysyx_26070001_* prefix
    src = rename_tokens(
        src,
        [
            ("rv32e_pipe_top", f"{TOP_NAME}_pipe_top"),
            ("rv32e_pipe_core", f"{TOP_NAME}_pipe_core"),
            ("rv32e_icache", f"{TOP_NAME}_icache"),
            ("rv32e_dcache", f"{TOP_NAME}_dcache"),
        ],
    )

    for forbidden in ("16'h0200", "clint_mtime", "rd_to_clint", "wr_to_clint"):
        if forbidden in src:
            raise ValueError(f"Forbidden internal CLINT token '{forbidden}' leaked into {TOP_NAME}_pipe_top")

    return src


def build_ysyx_top_wrapper() -> str:
    return f"""// =========================================================================
// {TOP_NAME}: Official ysyxSoC cpu-interface.md Tapeout Top Module
// - Exposes ONLY the exact 61 official ports defined in ysyxSoC/spec/cpu-interface.md
//   (clock, reset, io_interrupt, 29 io_master_*, 29 io_slave_*; zero dbg_*/perf_*).
// - Default RESET_PC = 32'h3000_0000 (ysyxSoC Flash XIP boot); override via
//   parameter for MROM (32'h2000_0000) or baremetal RAM (32'h8000_0000).
// - Default MARCHID = 32'h018dc9d1 (decimal 26070001).
// - Open address space: 100% of external addresses traverse io_master_*;
//   io_interrupt maps to MEIP (mip[11], mie[11], mcause=0x8000_000B).
// =========================================================================
module {TOP_NAME} #(
  parameter [31:0]  RESET_PC       = 32'h3000_0000,
  parameter [31:0]  MARCHID        = 32'h018dc9d1,
  parameter integer NUM_SETS       = 64,
  parameter integer NUM_WAYS       = 2,
  parameter integer SYNC_READ      = 0,
  parameter integer CACHE_FLASH_EN = 1,
  parameter integer BP_ENTRIES     = 128
) (
  input          clock,
  input          reset,
  input          io_interrupt,

  // AXI4 Master
  input          io_master_awready,
  output         io_master_awvalid,
  output [31:0]  io_master_awaddr,
  output [3:0]   io_master_awid,
  output [7:0]   io_master_awlen,
  output [2:0]   io_master_awsize,
  output [1:0]   io_master_awburst,

  input          io_master_wready,
  output         io_master_wvalid,
  output [31:0]  io_master_wdata,
  output [3:0]   io_master_wstrb,
  output         io_master_wlast,

  output         io_master_bready,
  input          io_master_bvalid,
  input  [1:0]   io_master_bresp,
  input  [3:0]   io_master_bid,

  input          io_master_arready,
  output         io_master_arvalid,
  output [31:0]  io_master_araddr,
  output [3:0]   io_master_arid,
  output [7:0]   io_master_arlen,
  output [2:0]   io_master_arsize,
  output [1:0]   io_master_arburst,

  output         io_master_rready,
  input          io_master_rvalid,
  input  [1:0]   io_master_rresp,
  input  [31:0]  io_master_rdata,
  input          io_master_rlast,
  input  [3:0]   io_master_rid,

  // AXI4 Slave
  output         io_slave_awready,
  input          io_slave_awvalid,
  input  [31:0]  io_slave_awaddr,
  input  [3:0]   io_slave_awid,
  input  [7:0]   io_slave_awlen,
  input  [2:0]   io_slave_awsize,
  input  [1:0]   io_slave_awburst,

  output         io_slave_wready,
  input          io_slave_wvalid,
  input  [31:0]  io_slave_wdata,
  input  [3:0]   io_slave_wstrb,
  input          io_slave_wlast,

  input          io_slave_bready,
  output         io_slave_bvalid,
  output [1:0]   io_slave_bresp,
  output [3:0]   io_slave_bid,

  output         io_slave_arready,
  input          io_slave_arvalid,
  input  [31:0]  io_slave_araddr,
  input  [3:0]   io_slave_arid,
  input  [7:0]   io_slave_arlen,
  input  [2:0]   io_slave_arsize,
  input  [1:0]   io_slave_arburst,

  input          io_slave_rready,
  output         io_slave_rvalid,
  output [1:0]   io_slave_rresp,
  output [31:0]  io_slave_rdata,
  output         io_slave_rlast,
  output [3:0]   io_slave_rid
);
  {TOP_NAME}_pipe_top #(
    .RESET_PC       (RESET_PC),
    .MARCHID        (MARCHID),
    .NUM_SETS       (NUM_SETS),
    .NUM_WAYS       (NUM_WAYS),
    .SYNC_READ      (SYNC_READ),
    .CACHE_FLASH_EN (CACHE_FLASH_EN),
    .BP_ENTRIES     (BP_ENTRIES)
  ) u_pipe_top (
    .clock             (clock),
    .reset             (reset),
    .io_interrupt      (io_interrupt),

    .io_master_awready (io_master_awready),
    .io_master_awvalid (io_master_awvalid),
    .io_master_awaddr  (io_master_awaddr),
    .io_master_awid    (io_master_awid),
    .io_master_awlen   (io_master_awlen),
    .io_master_awsize  (io_master_awsize),
    .io_master_awburst (io_master_awburst),

    .io_master_wready  (io_master_wready),
    .io_master_wvalid  (io_master_wvalid),
    .io_master_wdata   (io_master_wdata),
    .io_master_wstrb   (io_master_wstrb),
    .io_master_wlast   (io_master_wlast),

    .io_master_bready  (io_master_bready),
    .io_master_bvalid  (io_master_bvalid),
    .io_master_bresp   (io_master_bresp),
    .io_master_bid     (io_master_bid),

    .io_master_arready (io_master_arready),
    .io_master_arvalid (io_master_arvalid),
    .io_master_araddr  (io_master_araddr),
    .io_master_arid    (io_master_arid),
    .io_master_arlen   (io_master_arlen),
    .io_master_arsize  (io_master_arsize),
    .io_master_arburst (io_master_arburst),

    .io_master_rready  (io_master_rready),
    .io_master_rvalid  (io_master_rvalid),
    .io_master_rresp   (io_master_rresp),
    .io_master_rdata   (io_master_rdata),
    .io_master_rlast   (io_master_rlast),
    .io_master_rid     (io_master_rid),

    .io_slave_awready  (io_slave_awready),
    .io_slave_awvalid  (io_slave_awvalid),
    .io_slave_awaddr   (io_slave_awaddr),
    .io_slave_awid     (io_slave_awid),
    .io_slave_awlen    (io_slave_awlen),
    .io_slave_awsize   (io_slave_awsize),
    .io_slave_awburst  (io_slave_awburst),

    .io_slave_wready   (io_slave_wready),
    .io_slave_wvalid   (io_slave_wvalid),
    .io_slave_wdata    (io_slave_wdata),
    .io_slave_wstrb    (io_slave_wstrb),
    .io_slave_wlast    (io_slave_wlast),

    .io_slave_bready   (io_slave_bready),
    .io_slave_bvalid   (io_slave_bvalid),
    .io_slave_bresp    (io_slave_bresp),
    .io_slave_bid      (io_slave_bid),

    .io_slave_arready  (io_slave_arready),
    .io_slave_arvalid  (io_slave_arvalid),
    .io_slave_araddr   (io_slave_araddr),
    .io_slave_arid     (io_slave_arid),
    .io_slave_arlen    (io_slave_arlen),
    .io_slave_arsize   (io_slave_arsize),
    .io_slave_arburst  (io_slave_arburst),

    .io_slave_rready   (io_slave_rready),
    .io_slave_rvalid   (io_slave_rvalid),
    .io_slave_rresp    (io_slave_rresp),
    .io_slave_rdata    (io_slave_rdata),
    .io_slave_rlast    (io_slave_rlast),
    .io_slave_rid      (io_slave_rid),

    /* verilator lint_off PINCONNECTEMPTY */
    .dbg_pc            (),
    .dbg_retire_pc     (),
    .dbg_next_pc       (),
    .dbg_gprs          (),
    .dbg_retire        (),
    .dbg_halted        (),
    .dbg_inst          (),
    .dbg_retire_mmio   (),
    .dbg_intr_taken    (),
    .dbg_intr_cause    (),
    .dbg_clint_access  (),
    .dbg_mmio_access   (),
    .dbg_axi_err       (),
    .perf_cycles       (),
    .perf_insts        (),
    .perf_load_stalls  (),
    .perf_br_total     (),
    .perf_br_mispred   (),
    .perf_ic_hits      (),
    .perf_ic_misses    (),
    .perf_dc_hits      (),
    .perf_dc_misses    ()
    /* verilator lint_on PINCONNECTEMPTY */
  );
endmodule
"""


def build_linux_top_wrapper() -> str:
    return f"""// =========================================================================
// {LINUX_TOP_NAME}: Stage A RV32IMAC + Sv32 + PLIC/CLINT Tapeout Top Module
// - Exposes the exact 61 official ysyxSoC cpu-interface.md ports plus
//   io_ext_irq[31:1] (for on-chip PLIC external IRQ sources; bit 10 = UART).
// - Zero dbg_*/perf_* top-level ports, zero latches, posedge-only clocking.
// =========================================================================
module {LINUX_TOP_NAME} #(
  parameter integer CLINT_DIV          = 8,
  parameter integer IC_SETS            = 256,
  parameter integer DC_SETS            = 256,
  parameter integer BTB_ENTRIES        = 256,
  parameter integer BHT_GSHARE_ENTRIES = 2048,
  parameter integer BHT_BIMOD_ENTRIES  = 1024,
  parameter integer RAS_ENTRIES        = 16,
  parameter integer TLB_ENTRIES        = 32
) (
  input          clock,
  input          reset,
  input          io_interrupt,
  input  [31:1]  io_ext_irq,

  // AXI4 Master
  input          io_master_awready,
  output         io_master_awvalid,
  output [31:0]  io_master_awaddr,
  output [3:0]   io_master_awid,
  output [7:0]   io_master_awlen,
  output [2:0]   io_master_awsize,
  output [1:0]   io_master_awburst,

  input          io_master_wready,
  output         io_master_wvalid,
  output [31:0]  io_master_wdata,
  output [3:0]   io_master_wstrb,
  output         io_master_wlast,

  output         io_master_bready,
  input          io_master_bvalid,
  input  [1:0]   io_master_bresp,
  input  [3:0]   io_master_bid,

  input          io_master_arready,
  output         io_master_arvalid,
  output [31:0]  io_master_araddr,
  output [3:0]   io_master_arid,
  output [7:0]   io_master_arlen,
  output [2:0]   io_master_arsize,
  output [1:0]   io_master_arburst,

  output         io_master_rready,
  input          io_master_rvalid,
  input  [1:0]   io_master_rresp,
  input  [31:0]  io_master_rdata,
  input          io_master_rlast,
  input  [3:0]   io_master_rid,

  // AXI4 Slave (tied off for ysyxSoC cpu-interface.md compliance)
  output         io_slave_awready,
  input          io_slave_awvalid,
  input  [31:0]  io_slave_awaddr,
  input  [3:0]   io_slave_awid,
  input  [7:0]   io_slave_awlen,
  input  [2:0]   io_slave_awsize,
  input  [1:0]   io_slave_awburst,

  output         io_slave_wready,
  input          io_slave_wvalid,
  input  [31:0]  io_slave_wdata,
  input  [3:0]   io_slave_wstrb,
  input          io_slave_wlast,

  input          io_slave_bready,
  output         io_slave_bvalid,
  output [1:0]   io_slave_bresp,
  output [3:0]   io_slave_bid,

  output         io_slave_arready,
  input          io_slave_arvalid,
  input  [31:0]  io_slave_araddr,
  input  [3:0]   io_slave_arid,
  input  [7:0]   io_slave_arlen,
  input  [2:0]   io_slave_arsize,
  input  [1:0]   io_slave_arburst,

  input          io_slave_rready,
  output         io_slave_rvalid,
  output [1:0]   io_slave_rresp,
  output [31:0]  io_slave_rdata,
  output         io_slave_rlast,
  output [3:0]   io_slave_rid
);
  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_inputs = io_interrupt |
                       io_slave_awvalid | (|io_slave_awaddr) | (|io_slave_awid) |
                       (|io_slave_awlen) | (|io_slave_awsize) | (|io_slave_awburst) |
                       io_slave_wvalid | (|io_slave_wdata) | (|io_slave_wstrb) |
                       io_slave_wlast | io_slave_bready |
                       io_slave_arvalid | (|io_slave_araddr) | (|io_slave_arid) |
                       (|io_slave_arlen) | (|io_slave_arsize) | (|io_slave_arburst) |
                       io_slave_rready;
  /* verilator lint_on UNUSEDSIGNAL */

  assign io_slave_awready = 1'b0;
  assign io_slave_wready  = 1'b0;
  assign io_slave_bvalid  = 1'b0;
  assign io_slave_bresp   = 2'b00;
  assign io_slave_bid     = 4'd0;
  assign io_slave_arready = 1'b0;
  assign io_slave_rvalid  = 1'b0;
  assign io_slave_rresp   = 2'b00;
  assign io_slave_rdata   = 32'd0;
  assign io_slave_rlast   = 1'b0;
  assign io_slave_rid     = 4'd0;

  {LINUX_TOP_NAME}_top #(
    .CLINT_DIV          (CLINT_DIV),
    .IC_SETS            (IC_SETS),
    .DC_SETS            (DC_SETS),
    .BTB_ENTRIES        (BTB_ENTRIES),
    .BHT_GSHARE_ENTRIES (BHT_GSHARE_ENTRIES),
    .BHT_BIMOD_ENTRIES  (BHT_BIMOD_ENTRIES),
    .RAS_ENTRIES        (RAS_ENTRIES),
    .TLB_ENTRIES        (TLB_ENTRIES)
  ) u_linux_top (
    .clock                   (clock),
    .reset                   (reset),
    .io_ext_irq              (io_ext_irq),

    .io_master_arvalid       (io_master_arvalid),
    .io_master_arready       (io_master_arready),
    .io_master_araddr        (io_master_araddr),
    .io_master_arid          (io_master_arid),
    .io_master_arlen         (io_master_arlen),
    .io_master_arsize        (io_master_arsize),
    .io_master_arburst       (io_master_arburst),

    .io_master_rvalid        (io_master_rvalid),
    .io_master_rready        (io_master_rready),
    .io_master_rresp         (io_master_rresp),
    .io_master_rdata         (io_master_rdata),
    .io_master_rlast         (io_master_rlast),
    .io_master_rid           (io_master_rid),

    .io_master_awvalid       (io_master_awvalid),
    .io_master_awready       (io_master_awready),
    .io_master_awaddr        (io_master_awaddr),
    .io_master_awid          (io_master_awid),
    .io_master_awlen         (io_master_awlen),
    .io_master_awsize        (io_master_awsize),
    .io_master_awburst       (io_master_awburst),

    .io_master_wvalid        (io_master_wvalid),
    .io_master_wready        (io_master_wready),
    .io_master_wdata         (io_master_wdata),
    .io_master_wstrb         (io_master_wstrb),
    .io_master_wlast         (io_master_wlast),

    .io_master_bvalid        (io_master_bvalid),
    .io_master_bready        (io_master_bready),
    .io_master_bresp         (io_master_bresp),
    .io_master_bid           (io_master_bid),

    /* verilator lint_off PINCONNECTEMPTY */
    .dbg_commit_valid        (),
    .dbg_commit_pc           (),
    .dbg_commit_next_pc      (),
    .dbg_commit_inst         (),
    .dbg_commit_trapped      (),
    .dbg_commit_trap_cause   (),
    .dbg_commit_skip_diff    (),
    .dbg_commit_sync_rd_diff (),
    .dbg_commit_intr_valid   (),
    .dbg_commit_intr_cause   (),
    .dbg_commit_intr_pc      (),
    .dbg_commit_intr_target  (),
    .dbg_commit_store_valid  (),
    .dbg_commit_store_paddr  (),
    .dbg_commit_store_wdata  (),
    .dbg_priv                (),
    .dbg_satp                (),
    .dbg_gpr_flat            (),

    .perf_cycles             (),
    .perf_insts              (),
    .perf_itlb_hits          (),
    .perf_itlb_misses        (),
    .perf_dtlb_hits          (),
    .perf_dtlb_misses        (),
    .perf_icache_hits        (),
    .perf_icache_misses      (),
    .perf_dcache_hits        (),
    .perf_dcache_misses      (),
    .perf_br_total           (),
    .perf_br_mispred         (),
    .perf_irq_count          ()
    /* verilator lint_on PINCONNECTEMPTY */
  );
endmodule
"""


def generate_rv32em_tapeout() -> pathlib.Path:
    muldiv = rename_tokens(
        read_vsrc("rv32e_muldiv.v"),
        [("rv32e_muldiv", f"{TOP_NAME}_muldiv")],
    )
    icache = rename_tokens(
        read_vsrc("rv32e_icache.v"),
        [("rv32e_icache", f"{TOP_NAME}_icache")],
    )
    dcache = rename_tokens(
        read_vsrc("rv32e_dcache.v"),
        [("rv32e_dcache", f"{TOP_NAME}_dcache")],
    )
    pipe_core = rename_tokens(
        read_vsrc("rv32e_pipe_core.v"),
        [
            ("rv32e_pipe_core", f"{TOP_NAME}_pipe_core"),
            ("rv32e_muldiv", f"{TOP_NAME}_muldiv"),
        ],
    )
    pipe_top = transform_open_addr_pipe_top()
    top_wrapper = build_ysyx_top_wrapper()

    header = (
        "// =========================================================================\n"
        f"// Single-File Tapeout Deliverable: {TOP_NAME}.v\n"
        "// Generated deterministically by npc/tapeout/pack_tapeout.py\n"
        "// Sources: npc/vsrc/rv32e_{muldiv,icache,dcache,pipe_core,pipe_top}.v\n"
        "// Interface: ysyxSoC/spec/cpu-interface.md (61 official ports, open addr)\n"
        "// =========================================================================\n\n"
    )

    content = (
        header
        + top_wrapper + "\n"
        + "/* verilator lint_off DECLFILENAME */\n"
        + pipe_top + "\n"
        + pipe_core + "\n"
        + muldiv + "\n"
        + icache + "\n"
        + dcache
        + "/* verilator lint_on DECLFILENAME */\n"
    )

    verify_no_negedge(content, f"{TOP_NAME}.v")
    verify_module_prefixes(
        content,
        TOP_NAME,
        [
            TOP_NAME,
            f"{TOP_NAME}_pipe_top",
            f"{TOP_NAME}_pipe_core",
            f"{TOP_NAME}_muldiv",
            f"{TOP_NAME}_icache",
            f"{TOP_NAME}_dcache",
        ],
    )

    out_path = SCRIPT_DIR / f"{TOP_NAME}.v"
    out_path.write_text(content, encoding="utf-8", newline="\n")
    return out_path


def generate_linux_tapeout() -> pathlib.Path:
    muldiv = rename_tokens(
        read_vsrc("rv32e_muldiv.v"),
        [("rv32e_muldiv", f"{LINUX_TOP_NAME}_muldiv")],
    )
    rvc_dec = rename_tokens(
        read_vsrc("rv32imac_rvc_dec.v"),
        [("rv32imac_rvc_dec", f"{LINUX_TOP_NAME}_rvc_dec")],
    )
    mmu = rename_tokens(
        read_vsrc("rv32imac_mmu.v"),
        [("rv32imac_mmu", f"{LINUX_TOP_NAME}_mmu")],
    )
    plic_clint = rename_tokens(
        read_vsrc("rv32imac_plic_clint.v"),
        [("rv32imac_plic_clint", f"{LINUX_TOP_NAME}_plic_clint")],
    )
    core = rename_tokens(
        read_vsrc("rv32imac_core.v"),
        [
            ("rv32imac_core", f"{LINUX_TOP_NAME}_core"),
            ("rv32imac_rvc_dec", f"{LINUX_TOP_NAME}_rvc_dec"),
            ("rv32e_muldiv", f"{LINUX_TOP_NAME}_muldiv"),
        ],
    )
    linux_top = rename_tokens(
        read_vsrc("rv32imac_top.v"),
        [
            ("rv32imac_top", f"{LINUX_TOP_NAME}_top"),
            ("rv32imac_core", f"{LINUX_TOP_NAME}_core"),
            ("rv32imac_mmu", f"{LINUX_TOP_NAME}_mmu"),
            ("rv32imac_plic_clint", f"{LINUX_TOP_NAME}_plic_clint"),
        ],
    )
    top_wrapper = build_linux_top_wrapper()

    header = (
        "// =========================================================================\n"
        f"// Single-File Tapeout Deliverable: {LINUX_TOP_NAME}.v\n"
        "// Generated deterministically by npc/tapeout/pack_tapeout.py\n"
        "// Sources: npc/vsrc/rv32e_muldiv.v + npc/vsrc/rv32imac_{rvc_dec,mmu,plic_clint,core,top}.v\n"
        "// Interface: ysyxSoC/spec/cpu-interface.md AXI4 ports + io_ext_irq[31:1]\n"
        "// =========================================================================\n\n"
    )

    content = (
        header
        + top_wrapper + "\n"
        + "/* verilator lint_off DECLFILENAME */\n"
        + linux_top + "\n"
        + core + "\n"
        + muldiv + "\n"
        + rvc_dec + "\n"
        + mmu + "\n"
        + plic_clint
        + "/* verilator lint_on DECLFILENAME */\n"
    )

    verify_no_negedge(content, f"{LINUX_TOP_NAME}.v")
    verify_module_prefixes(
        content,
        LINUX_TOP_NAME,
        [
            LINUX_TOP_NAME,
            f"{LINUX_TOP_NAME}_top",
            f"{LINUX_TOP_NAME}_core",
            f"{LINUX_TOP_NAME}_muldiv",
            f"{LINUX_TOP_NAME}_rvc_dec",
            f"{LINUX_TOP_NAME}_mmu",
            f"{LINUX_TOP_NAME}_plic_clint",
        ],
    )

    out_path = SCRIPT_DIR / f"{LINUX_TOP_NAME}.v"
    out_path.write_text(content, encoding="utf-8", newline="\n")
    return out_path


def main() -> int:
    rv32em_path = generate_rv32em_tapeout()
    linux_path = generate_linux_tapeout()
    print(f"Generated {rv32em_path} ({len(rv32em_path.read_text().splitlines())} lines)")
    print(f"Generated {linux_path} ({len(linux_path.read_text().splitlines())} lines)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
