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


def build_open_addr_pipe_top() -> str:
    return f"""// =========================================================================
// {TOP_NAME}_pipe_top: Open-Address-Space 5-Stage RV32EM Pipe Top
// - Derived from npc/vsrc/rv32e_pipe_top.v with internal CLINT interception
//   removed (official ysyx B5 open-address-space rule): 100% of external
//   addresses (including 0x0200_0000 CLINT, MMIO, and unmapped regions) go
//   directly out over io_master_*.
// - External io_interrupt is wired directly to u_core.io_interrupt.
// - Independent AXI4 Read Arbiter (DCache priority, locked until RLAST) and
//   Write Channel (direct from DCache non-blocking Write Buffer).
// =========================================================================
module {TOP_NAME}_pipe_top #(
  parameter [31:0]  RESET_PC       = 32'h3000_0000,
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
  wire unused_slave_in  = io_slave_awvalid | (|io_slave_awaddr) | (|io_slave_awid) |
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

  // Core <-> ICache / DCache wires
  wire        ifu_reqValid;
  wire [31:0] ifu_addr;
  wire        ifu_fence_i;
  wire        ifu_respValid;
  wire [31:0] ifu_rdata;
  wire        ifu_respErr;

  wire        lsu_reqValid;
  wire [31:0] lsu_addr;
  wire [1:0]  lsu_size;
  wire        lsu_wen;
  wire [31:0] lsu_wdata;
  wire [3:0]  lsu_wmask;
  wire        lsu_respValid;
  wire [31:0] lsu_rdata;
  wire        lsu_flush_req;
  wire        lsu_flush_done;

  // ICache AXI4 Read Master wires
  wire        ic_arready;
  wire        ic_arvalid;
  wire [31:0] ic_araddr;
  wire [3:0]  ic_arid;
  wire [7:0]  ic_arlen;
  wire [2:0]  ic_arsize;
  wire [1:0]  ic_arburst;
  wire        ic_rready;
  wire        ic_rvalid;
  wire [1:0]  ic_rresp;
  wire [31:0] ic_rdata;
  wire        ic_rlast;
  wire [3:0]  ic_rid;

  // DCache AXI4 Full Master wires
  wire        dc_awready;
  wire        dc_awvalid;
  wire [31:0] dc_awaddr;
  wire [3:0]  dc_awid;
  wire [7:0]  dc_awlen;
  wire [2:0]  dc_awsize;
  wire [1:0]  dc_awburst;
  wire        dc_wready;
  wire        dc_wvalid;
  wire [31:0] dc_wdata;
  wire [3:0]  dc_wstrb;
  wire        dc_wlast;
  wire        dc_bready;
  wire        dc_bvalid;
  wire [1:0]  dc_bresp;
  wire [3:0]  dc_bid;
  wire        dc_arready;
  wire        dc_arvalid;
  wire [31:0] dc_araddr;
  wire [3:0]  dc_arid;
  wire [7:0]  dc_arlen;
  wire [2:0]  dc_arsize;
  wire [1:0]  dc_arburst;
  wire        dc_rready;
  wire        dc_rvalid;
  wire [1:0]  dc_rresp;
  wire [31:0] dc_rdata;
  wire        dc_rlast;
  wire [3:0]  dc_rid;

  // =========================================================================
  // 2-to-1 AXI4 Burst Read Arbiter (DCache priority, locked until RLAST)
  // Direct open-address-space pass-through to io_master_* (no on-chip trap).
  // =========================================================================
  localparam [1:0] RD_NONE = 2'd0;
  localparam [1:0] RD_DC   = 2'd1;
  localparam [1:0] RD_IC   = 2'd2;

  reg [1:0] rd_grant_r;

  wire        m_arvalid = (rd_grant_r == RD_DC) ? dc_arvalid :
                          (rd_grant_r == RD_IC) ? ic_arvalid : 1'b0;
  wire [31:0] m_araddr  = (rd_grant_r == RD_DC) ? dc_araddr  : ic_araddr;
  wire [3:0]  m_arid    = (rd_grant_r == RD_DC) ? dc_arid    : ic_arid;
  wire [7:0]  m_arlen   = (rd_grant_r == RD_DC) ? dc_arlen   : ic_arlen;
  wire [2:0]  m_arsize  = (rd_grant_r == RD_DC) ? dc_arsize  : ic_arsize;
  wire [1:0]  m_arburst = (rd_grant_r == RD_DC) ? dc_arburst : ic_arburst;
  wire        m_rready  = (rd_grant_r == RD_DC) ? dc_rready  :
                          (rd_grant_r == RD_IC) ? ic_rready  : 1'b0;

  assign io_master_arvalid = m_arvalid;
  assign io_master_araddr  = m_araddr;
  assign io_master_arid    = m_arid;
  assign io_master_arlen   = m_arlen;
  assign io_master_arsize  = m_arsize;
  assign io_master_arburst = m_arburst;
  assign io_master_rready  = m_rready;

  assign dc_arready = (rd_grant_r == RD_DC) ? io_master_arready : 1'b0;
  assign ic_arready = (rd_grant_r == RD_IC) ? io_master_arready : 1'b0;
  assign dc_rvalid  = (rd_grant_r == RD_DC) ? io_master_rvalid  : 1'b0;
  assign ic_rvalid  = (rd_grant_r == RD_IC) ? io_master_rvalid  : 1'b0;
  assign dc_rresp   = io_master_rresp;
  assign ic_rresp   = io_master_rresp;
  assign dc_rdata   = io_master_rdata;
  assign ic_rdata   = io_master_rdata;
  assign dc_rlast   = io_master_rlast;
  assign ic_rlast   = io_master_rlast;
  assign dc_rid     = io_master_rid;
  assign ic_rid     = io_master_rid;

  always @(posedge clock) begin
    if (reset) begin
      rd_grant_r <= RD_NONE;
    end else begin
      case (rd_grant_r)
        RD_NONE: begin
          if (dc_arvalid)      rd_grant_r <= RD_DC;
          else if (ic_arvalid) rd_grant_r <= RD_IC;
        end
        RD_DC, RD_IC: begin
          if (io_master_rvalid && m_rready && io_master_rlast) begin
            rd_grant_r <= RD_NONE;
          end
        end
        default: rd_grant_r <= RD_NONE;
      endcase
    end
  end

  // Write channel goes directly from DCache to io_master_* (open address space)
  assign dc_awready        = io_master_awready;
  assign io_master_awvalid = dc_awvalid;
  assign io_master_awaddr  = dc_awaddr;
  assign io_master_awid    = dc_awid;
  assign io_master_awlen   = dc_awlen;
  assign io_master_awsize  = dc_awsize;
  assign io_master_awburst = dc_awburst;

  assign dc_wready         = io_master_wready;
  assign io_master_wvalid  = dc_wvalid;
  assign io_master_wdata   = dc_wdata;
  assign io_master_wstrb   = dc_wstrb;
  assign io_master_wlast   = dc_wlast;

  assign io_master_bready  = dc_bready;
  assign dc_bvalid         = io_master_bvalid;
  assign dc_bresp          = io_master_bresp;
  assign dc_bid            = io_master_bid;

  // =========================================================================
  // Submodule Instantiations
  // =========================================================================
  {TOP_NAME}_pipe_core #(.RESET_PC(RESET_PC), .BP_ENTRIES(BP_ENTRIES)) u_core (
    .clock             (clock),
    .reset             (reset),
    .io_interrupt      (io_interrupt),
    .io_ifu_reqValid   (ifu_reqValid),
    .io_ifu_addr       (ifu_addr),
    .io_ifu_fence_i    (ifu_fence_i),
    .io_ifu_respValid  (ifu_respValid),
    .io_ifu_rdata      (ifu_rdata),
    .io_ifu_respErr    (ifu_respErr),
    .io_lsu_reqValid   (lsu_reqValid),
    .io_lsu_addr       (lsu_addr),
    .io_lsu_size       (lsu_size),
    .io_lsu_wen        (lsu_wen),
    .io_lsu_wdata      (lsu_wdata),
    .io_lsu_wmask      (lsu_wmask),
    .io_lsu_respValid  (lsu_respValid),
    .io_lsu_rdata      (lsu_rdata),
    .io_lsu_flush_req  (lsu_flush_req),
    .io_lsu_flush_done (lsu_flush_done),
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
    .perf_cycles       (),
    .perf_insts        (),
    .perf_load_stalls  (),
    .perf_br_total     (),
    .perf_br_mispred   ()
    /* verilator lint_on PINCONNECTEMPTY */
  );

  {TOP_NAME}_icache #(
    .NUM_SETS       (NUM_SETS),
    .NUM_WAYS       (NUM_WAYS),
    .SYNC_READ      (SYNC_READ),
    .CACHE_FLASH_EN (CACHE_FLASH_EN)
  ) u_icache (
    .clock          (clock),
    .reset          (reset),
    .req_valid      (ifu_reqValid),
    .req_addr       (ifu_addr),
    .fence_i        (ifu_fence_i),
    .resp_valid     (ifu_respValid),
    .resp_rdata     (ifu_rdata),
    .resp_err       (ifu_respErr),
    .io_axi_arready (ic_arready),
    .io_axi_arvalid (ic_arvalid),
    .io_axi_araddr  (ic_araddr),
    .io_axi_arid    (ic_arid),
    .io_axi_arlen   (ic_arlen),
    .io_axi_arsize  (ic_arsize),
    .io_axi_arburst (ic_arburst),
    .io_axi_rready  (ic_rready),
    .io_axi_rvalid  (ic_rvalid),
    .io_axi_rresp   (ic_rresp),
    .io_axi_rdata   (ic_rdata),
    .io_axi_rlast   (ic_rlast),
    .io_axi_rid     (ic_rid),
    /* verilator lint_off PINCONNECTEMPTY */
    .perf_ic_hits   (),
    .perf_ic_misses (),
    .dbg_axi_err    ()
    /* verilator lint_on PINCONNECTEMPTY */
  );

  {TOP_NAME}_dcache #(
    .NUM_SETS  (NUM_SETS),
    .NUM_WAYS  (NUM_WAYS),
    .SYNC_READ (SYNC_READ)
  ) u_dcache (
    .clock           (clock),
    .reset           (reset),
    .req_valid       (lsu_reqValid),
    .req_addr        (lsu_addr),
    .req_size        (lsu_size),
    .req_wen         (lsu_wen),
    .req_wdata       (lsu_wdata),
    .req_wmask       (lsu_wmask),
    .resp_valid      (lsu_respValid),
    .resp_rdata      (lsu_rdata),
    .flush_req       (lsu_flush_req),
    .flush_done      (lsu_flush_done),
    .io_axi_awready  (dc_awready),
    .io_axi_awvalid  (dc_awvalid),
    .io_axi_awaddr   (dc_awaddr),
    .io_axi_awid     (dc_awid),
    .io_axi_awlen    (dc_awlen),
    .io_axi_awsize   (dc_awsize),
    .io_axi_awburst  (dc_awburst),
    .io_axi_wready   (dc_wready),
    .io_axi_wvalid   (dc_wvalid),
    .io_axi_wdata    (dc_wdata),
    .io_axi_wstrb    (dc_wstrb),
    .io_axi_wlast    (dc_wlast),
    .io_axi_bready   (dc_bready),
    .io_axi_bvalid   (dc_bvalid),
    .io_axi_bresp    (dc_bresp),
    .io_axi_bid      (dc_bid),
    .io_axi_arready  (dc_arready),
    .io_axi_arvalid  (dc_arvalid),
    .io_axi_araddr   (dc_araddr),
    .io_axi_arid     (dc_arid),
    .io_axi_arlen    (dc_arlen),
    .io_axi_arsize   (dc_arsize),
    .io_axi_arburst  (dc_arburst),
    .io_axi_rready   (dc_rready),
    .io_axi_rvalid   (dc_rvalid),
    .io_axi_rresp    (dc_rresp),
    .io_axi_rdata    (dc_rdata),
    .io_axi_rlast    (dc_rlast),
    .io_axi_rid      (dc_rid),
    /* verilator lint_off PINCONNECTEMPTY */
    .perf_dc_hits    (),
    .perf_dc_misses  (),
    .dbg_mmio_access (),
    .dbg_axi_err     ()
    /* verilator lint_on PINCONNECTEMPTY */
  );
endmodule
"""


def build_ysyx_top_wrapper() -> str:
    return f"""// =========================================================================
// {TOP_NAME}: Official ysyxSoC cpu-interface.md Tapeout Top Module
// - Exposes ONLY the exact 61 official ports defined in ysyxSoC/spec/cpu-interface.md
//   (clock, reset, io_interrupt, 29 io_master_*, 29 io_slave_*; zero dbg_*/perf_*).
// - Default RESET_PC = 32'h3000_0000 (ysyxSoC Flash XIP boot); override via
//   parameter for MROM (32'h2000_0000) or baremetal RAM (32'h8000_0000).
// =========================================================================
module {TOP_NAME} #(
  parameter [31:0]  RESET_PC       = 32'h3000_0000,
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
    .io_slave_rid      (io_slave_rid)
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
  parameter integer CLINT_DIV = 8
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
    .CLINT_DIV (CLINT_DIV)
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
    pipe_top = build_open_addr_pipe_top()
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
