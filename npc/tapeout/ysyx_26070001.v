// =========================================================================
// Single-File Tapeout Deliverable: ysyx_26070001.v
// Generated deterministically by npc/tapeout/pack_tapeout.py
// Sources: npc/vsrc/rv32e_{muldiv,icache,dcache,pipe_core,pipe_top}.v
// Interface: ysyxSoC/spec/cpu-interface.md (61 official ports, open addr)
// =========================================================================

// =========================================================================
// ysyx_26070001: Official ysyxSoC cpu-interface.md Tapeout Top Module
// - Exposes ONLY the exact 61 official ports defined in ysyxSoC/spec/cpu-interface.md
//   (clock, reset, io_interrupt, 29 io_master_*, 29 io_slave_*; zero dbg_*/perf_*).
// - Default RESET_PC = 32'h3000_0000 (ysyxSoC Flash XIP boot); override via
//   parameter for MROM (32'h2000_0000) or baremetal RAM (32'h8000_0000).
// - Default MARCHID = 32'h018dc9d1 (decimal 26070001).
// - Open address space: 100% of external addresses traverse io_master_*;
//   io_interrupt maps to MEIP (mip[11], mie[11], mcause=0x8000_000B).
// =========================================================================
module ysyx_26070001 #(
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
  ysyx_26070001_pipe_top #(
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

/* verilator lint_off DECLFILENAME */
// Synthesizable 5-stage RV32EM Pipe Top with parameterized ICache & Write-Back DCache
// (with 1-line non-blocking Write Buffer), independent AXI4 AR/R and AW/W/B channels,
// Specialized for official ysyx B5 open address space (no internal CLINT; io_interrupt -> MEIP).
module ysyx_26070001_pipe_top #(
  parameter [31:0]  RESET_PC        = 32'h3000_0000,
  parameter [31:0]  MARCHID         = 32'h018dc9d1,
  parameter integer NUM_SETS        = 64,
  parameter integer NUM_WAYS        = 2,
  parameter integer SYNC_READ       = 0,
  parameter integer CACHE_FLASH_EN  = 1,
  parameter integer BP_ENTRIES      = 128
) (
  input          clock,
  input          reset,
  input          io_interrupt,

  // AXI4 Master (to external memory / MMIO)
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

  // AXI4 Slave (tied off for ysyxSoC compliance)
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
  output [3:0]   io_slave_rid,

  // Debug / DiffTest outputs
  output [31:0]  dbg_pc,
  output [31:0]  dbg_retire_pc,
  output [31:0]  dbg_next_pc,
  output [511:0] dbg_gprs,
  output         dbg_retire,
  output         dbg_halted,
  output [31:0]  dbg_inst,
  output         dbg_retire_mmio,
  output         dbg_intr_taken,
  output [31:0]  dbg_intr_cause,
  output         dbg_clint_access,
  output         dbg_mmio_access,
  output         dbg_axi_err,

  // Performance counters
  output [63:0]  perf_cycles,
  output [63:0]  perf_insts,
  output [63:0]  perf_load_stalls,
  output [63:0]  perf_br_total,
  output [63:0]  perf_br_mispred,
  output [63:0]  perf_ic_hits,
  output [63:0]  perf_ic_misses,
  output [63:0]  perf_dc_hits,
  output [63:0]  perf_dc_misses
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
  wire        ic_axi_err;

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
  wire        dc_axi_err;

  assign dbg_axi_err = ic_axi_err | dc_axi_err;

  // =========================================================================
  // 2-to-1 AXI4 Burst Read Arbiter (DCache priority, locked until RLAST)
  // Independent from Write Channel so DCache Write Buffer drains concurrently!
  // =========================================================================
  localparam [1:0] RD_NONE = 2'd0;
  localparam [1:0] RD_DC   = 2'd1;
  localparam [1:0] RD_IC   = 2'd2;

  reg [1:0] rd_grant_r;

  wire        m_arready;
  wire        m_arvalid = (rd_grant_r == RD_DC) ? dc_arvalid :
                          (rd_grant_r == RD_IC) ? ic_arvalid : 1'b0;
  wire [31:0] m_araddr  = (rd_grant_r == RD_DC) ? dc_araddr  : ic_araddr;
  wire [3:0]  m_arid    = (rd_grant_r == RD_DC) ? dc_arid    : ic_arid;
  wire [7:0]  m_arlen   = (rd_grant_r == RD_DC) ? dc_arlen   : ic_arlen;
  wire [2:0]  m_arsize  = (rd_grant_r == RD_DC) ? dc_arsize  : ic_arsize;
  wire [1:0]  m_arburst = (rd_grant_r == RD_DC) ? dc_arburst : ic_arburst;

  wire        m_rready  = (rd_grant_r == RD_DC) ? dc_rready  :
                          (rd_grant_r == RD_IC) ? ic_rready  : 1'b0;
  wire        m_rvalid;
  wire [1:0]  m_rresp;
  wire [31:0] m_rdata;
  wire        m_rlast;
  wire [3:0]  m_rid;

  assign dc_arready = (rd_grant_r == RD_DC) ? m_arready : 1'b0;
  assign ic_arready = (rd_grant_r == RD_IC) ? m_arready : 1'b0;
  assign dc_rvalid  = (rd_grant_r == RD_DC) ? m_rvalid  : 1'b0;
  assign ic_rvalid  = (rd_grant_r == RD_IC) ? m_rvalid  : 1'b0;
  assign dc_rresp   = m_rresp;
  assign ic_rresp   = m_rresp;
  assign dc_rdata   = m_rdata;
  assign ic_rdata   = m_rdata;
  assign dc_rlast   = m_rlast;
  assign ic_rlast   = m_rlast;
  assign dc_rid     = m_rid;
  assign ic_rid     = m_rid;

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
          if (m_rvalid && m_rready && m_rlast) begin
            rd_grant_r <= RD_NONE;
          end
        end
        default: rd_grant_r <= RD_NONE;
      endcase
    end
  end

  // Write channel goes directly from DCache (independent of Read Arbiter)
  wire        m_awvalid = dc_awvalid;
  wire [31:0] m_awaddr  = dc_awaddr;
  wire [3:0]  m_awid    = dc_awid;
  wire [7:0]  m_awlen   = dc_awlen;
  wire [2:0]  m_awsize  = dc_awsize;
  wire [1:0]  m_awburst = dc_awburst;
  wire        m_wvalid  = dc_wvalid;
  wire [31:0] m_wdata   = dc_wdata;
  wire [3:0]  m_wstrb   = dc_wstrb;
  wire        m_wlast   = dc_wlast;
  wire        m_bready  = dc_bready;

  wire core_interrupt;

  // Open Address Space (specialized from ysyx_26070001_pipe_top.v OPEN_ADDR_SPACE=1):
  // 100% of external addresses traverse io_master_* directly; io_interrupt -> MEIP.
  localparam integer OPEN_ADDR_SPACE = 1;
  // Open Address Space: 100% of external addresses traverse io_master_* directly.
  // External io_interrupt maps to MEIP (bit 11, mcause=0x8000_000B) via EXT_IRQ_AS_MEIP=1.
  assign io_master_arvalid = m_arvalid;
  assign io_master_araddr  = m_araddr;
  assign io_master_arid    = m_arid;
  assign io_master_arlen   = m_arlen;
  assign io_master_arsize  = m_arsize;
  assign io_master_arburst = m_arburst;
  assign io_master_rready  = m_rready;

  assign m_arready         = io_master_arready;
  assign m_rvalid          = io_master_rvalid;
  assign m_rresp           = io_master_rresp;
  assign m_rdata           = io_master_rdata;
  assign m_rlast           = io_master_rlast;
  assign m_rid             = io_master_rid;

  assign io_master_awvalid = m_awvalid;
  assign io_master_awaddr  = m_awaddr;
  assign io_master_awid    = m_awid;
  assign io_master_awlen   = m_awlen;
  assign io_master_awsize  = m_awsize;
  assign io_master_awburst = m_awburst;

  assign io_master_wvalid  = m_wvalid;
  assign io_master_wdata   = m_wdata;
  assign io_master_wstrb   = m_wstrb;
  assign io_master_wlast   = m_wlast;

  assign io_master_bready  = m_bready;

  assign dc_awready        = io_master_awready;
  assign dc_wready         = io_master_wready;
  assign dc_bvalid         = io_master_bvalid;
  assign dc_bresp          = io_master_bresp;
  assign dc_bid            = io_master_bid;

  assign core_interrupt    = io_interrupt;
  assign dbg_clint_access  = 1'b0;

  // =========================================================================
  // Submodule Instantiations
  // =========================================================================
  ysyx_26070001_pipe_core #(
    .RESET_PC        (RESET_PC),
    .MARCHID         (MARCHID),
    .BP_ENTRIES      (BP_ENTRIES),
    .EXT_IRQ_AS_MEIP (OPEN_ADDR_SPACE)
  ) u_core (
    .clock             (clock),
    .reset             (reset),
    .io_interrupt      (core_interrupt),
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
    .dbg_pc            (dbg_pc),
    .dbg_retire_pc     (dbg_retire_pc),
    .dbg_next_pc       (dbg_next_pc),
    .dbg_gprs          (dbg_gprs),
    .dbg_retire        (dbg_retire),
    .dbg_halted        (dbg_halted),
    .dbg_inst          (dbg_inst),
    .dbg_retire_mmio   (dbg_retire_mmio),
    .dbg_intr_taken    (dbg_intr_taken),
    .dbg_intr_cause    (dbg_intr_cause),
    .perf_cycles       (perf_cycles),
    .perf_insts        (perf_insts),
    .perf_load_stalls  (perf_load_stalls),
    .perf_br_total     (perf_br_total),
    .perf_br_mispred   (perf_br_mispred)
  );

  ysyx_26070001_icache #(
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
    .perf_ic_hits   (perf_ic_hits),
    .perf_ic_misses (perf_ic_misses),
    .dbg_axi_err    (ic_axi_err)
  );

  ysyx_26070001_dcache #(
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
    .perf_dc_hits    (perf_dc_hits),
    .perf_dc_misses  (perf_dc_misses),
    .dbg_mmio_access (dbg_mmio_access),
    .dbg_axi_err     (dc_axi_err)
  );
endmodule

// Synthesizable 5-stage pipelined RV32EM + Zicsr processor (IF -> ID -> EX -> MEM -> WB)
// Features:
// - Full RV32EM ISA with multi-cycle synthesizable multiplier/divider (ysyx_26070001_muldiv)
// - 128-entry 2-bit Gshare BHT + 128-entry typed BTB + 8-entry Return Address Stack (RAS)
// - Wrong-path ICache miss gating on ex_flush/intr_take & ICache RRESP error propagation
// - Full EX-to-EX / MEM-to-EX / WB-to-ID forwarding, load-use & CSR/system hazard stalls
// - Full M-mode CSRs with WARL masks, RO CSR write trap, misaligned PC trap, clean trap/halt
// - Precise Machine Timer (MTIP, mcause=0x80000007) / External (MEIP, mcause=0x8000000B) IRQ
module ysyx_26070001_pipe_core #(
  parameter [31:0]  RESET_PC        = 32'h80000000,
  parameter [31:0]  MARCHID         = 32'h6d696368,
  parameter integer BP_ENTRIES      = 128,
  parameter integer EXT_IRQ_AS_MEIP = 0
) (
  input          clock,
  input          reset,
  input          io_interrupt,

  // ICache interface
  output         io_ifu_reqValid,
  output [31:0]  io_ifu_addr,
  output         io_ifu_fence_i,
  input          io_ifu_respValid,
  input  [31:0]  io_ifu_rdata,
  input          io_ifu_respErr,

  // DCache interface
  output         io_lsu_reqValid,
  output [31:0]  io_lsu_addr,
  output [1:0]   io_lsu_size,
  output         io_lsu_wen,
  output [31:0]  io_lsu_wdata,
  output [3:0]   io_lsu_wmask,
  input          io_lsu_respValid,
  input  [31:0]  io_lsu_rdata,
  output         io_lsu_flush_req,
  input          io_lsu_flush_done,

  // Debug / DiffTest outputs (post-WB architectural state on dbg_retire)
  output [31:0]  dbg_pc,
  output [31:0]  dbg_retire_pc,
  output [31:0]  dbg_next_pc,
  output [511:0] dbg_gprs,
  output         dbg_retire,
  output         dbg_halted,
  output [31:0]  dbg_inst,
  output         dbg_retire_mmio,
  output         dbg_intr_taken,
  output [31:0]  dbg_intr_cause,

  // Hardware performance counters
  output [63:0]  perf_cycles,
  output [63:0]  perf_insts,
  output [63:0]  perf_load_stalls,
  output [63:0]  perf_br_total,
  output [63:0]  perf_br_mispred
);
  integer i;

  // Architectural state
  reg [31:0] gpr [1:15];
  reg [63:0] mcycle_r;
  reg [31:0] csr_mstatus;
  reg [31:0] csr_mie;
  reg [31:0] csr_mtvec;
  reg [31:0] csr_mscratch;
  reg [31:0] csr_mepc;
  reg [31:0] csr_mcause;

  // Branch predictor: parameterized Gshare BHT + typed BTB (default 128) + 8-entry RAS
  localparam integer BP_BITS      = $clog2(BP_ENTRIES);
  localparam integer BTB_TAG_BITS = 30 - BP_BITS;
  reg [1:0]              bht_r           [0:BP_ENTRIES-1];
  reg [BP_BITS-1:0]      ghr_r;
  reg                    btb_valid_r     [0:BP_ENTRIES-1];
  reg [BTB_TAG_BITS-1:0] btb_tag_r       [0:BP_ENTRIES-1];
  reg [31:0]             btb_target_r    [0:BP_ENTRIES-1];
  reg                    btb_is_branch_r [0:BP_ENTRIES-1];
  reg                    btb_is_call_r   [0:BP_ENTRIES-1];
  reg                    btb_is_ret_r    [0:BP_ENTRIES-1];
  reg [31:0] ras_r           [0:7];
  reg [2:0]  ras_sp_r;

  // IF stage registers
  reg [31:0] pc_r;
  reg        stop_fetch_r;
  reg        if_done_r;
  reg [31:0] if_inst_buf_r;
  reg        if_err_buf_r;

  // IF/ID pipeline registers
  reg        if_id_valid;
  reg [31:0] if_id_pc;
  reg [31:0] if_id_inst;
  reg [31:0] if_id_pred_pc;
  reg        if_id_pred_taken;
  reg [BP_BITS-1:0] if_id_bht_idx;
  reg [2:0]  if_id_ras_sp;
  reg        if_id_fetch_err;

  // ID/EX pipeline registers
  reg        id_ex_valid;
  reg [31:0] id_ex_pc;
  reg [31:0] id_ex_inst;
  reg [31:0] id_ex_pred_pc;
  reg        id_ex_pred_taken;
  reg [BP_BITS-1:0] id_ex_bht_idx;
  reg [2:0]  id_ex_ras_sp;
  reg        id_ex_fetch_err;
  reg [31:0] id_ex_rs1_val;
  reg [31:0] id_ex_rs2_val;
  reg [31:0] id_ex_imm;
  reg [4:0]  id_ex_rs1;
  reg [4:0]  id_ex_rs2;
  reg [4:0]  id_ex_rd;
  reg [2:0]  id_ex_funct3;
  reg        id_ex_funct7_b5;
  reg [11:0] id_ex_csr_addr;
  reg        id_ex_is_lui;
  reg        id_ex_is_auipc;
  reg        id_ex_is_jal;
  reg        id_ex_is_jalr;
  reg        id_ex_is_branch;
  reg        id_ex_is_load;
  reg        id_ex_is_store;
  reg        id_ex_is_alu_imm;
  reg        id_ex_is_alu_reg;
  reg        id_ex_is_muldiv;
  reg        id_ex_is_fence_i;
  reg        id_ex_is_ecall;
  reg        id_ex_is_ebreak;
  reg        id_ex_is_mret;
  reg        id_ex_is_csr;
  reg        id_ex_is_valid;
  reg        id_ex_is_sys;

  // EX/MEM pipeline registers
  reg        ex_mem_valid;
  reg [31:0] ex_mem_pc;
  reg [31:0] ex_mem_next_pc;
  reg [31:0] ex_mem_inst;
  reg [31:0] ex_mem_alu_res;
  reg [31:0] ex_mem_wdata;
  reg [4:0]  ex_mem_rd;
  reg [2:0]  ex_mem_funct3;
  reg        ex_mem_regwrite;
  reg        ex_mem_is_load;
  reg        ex_mem_is_store;
  reg        ex_mem_is_fence_i;
  reg        ex_mem_is_ebreak;
  reg        ex_mem_is_fatal;
  reg        ex_mem_is_sys;

  // MEM/WB pipeline registers
  reg        mem_wb_valid;
  reg [31:0] mem_wb_pc;
  reg [31:0] mem_wb_next_pc;
  reg [31:0] mem_wb_inst;
  reg [31:0] mem_wb_wdata;
  reg [4:0]  mem_wb_rd;
  reg        mem_wb_regwrite;
  reg        mem_wb_mmio;
  reg        mem_wb_is_ebreak;
  reg        mem_wb_is_fatal;

  // Registered debug & perf counters
  reg        dbg_retire_r;
  reg [31:0] dbg_retire_pc_r;
  reg [31:0] dbg_next_pc_r;
  reg [31:0] dbg_inst_r;
  reg        dbg_retire_mmio_r;
  reg        dbg_intr_taken_r;
  reg [31:0] dbg_intr_cause_r;
  reg        halted_r;

  reg [63:0] perf_cycles_r;
  reg [63:0] perf_insts_r;
  reg [63:0] perf_load_stalls_r;
  reg [63:0] perf_br_total_r;
  reg [63:0] perf_br_mispred_r;

  // =========================================================================
  // Interrupt & MEM Stall Signals
  // - EXT_IRQ_AS_MEIP == 0: io_interrupt -> MTIP (bit 7, mcause=0x8000_0007),
  //   mie writable mask = 32'h0000_0080 (preserves Stage B/Dir-B NEMU DiffTest).
  // - EXT_IRQ_AS_MEIP != 0: io_interrupt -> MEIP (bit 11, mcause=0x8000_000B),
  //   mie writable mask = 32'h0000_0880 (both MEIE bit 11 and MTIE bit 7).
  // =========================================================================
  wire        irq_meip      = (EXT_IRQ_AS_MEIP != 0) ? io_interrupt : 1'b0;
  wire        irq_mtip      = (EXT_IRQ_AS_MEIP != 0) ? 1'b0         : io_interrupt;
  wire        meip_pending  = csr_mstatus[3] && csr_mie[11] && irq_meip;
  wire        mtip_pending  = csr_mstatus[3] && csr_mie[7]  && irq_mtip;
  wire        intr_pending  = meip_pending || mtip_pending;
  wire [31:0] intr_cause    = meip_pending ? 32'h8000_000B : 32'h8000_0007;
  wire [31:0] mie_wr_mask   = (EXT_IRQ_AS_MEIP != 0) ? 32'h0000_0880 : 32'h0000_0080;
  wire        intr_id_stall = intr_pending && !stop_fetch_r;
  wire        intr_take     = intr_pending && !stop_fetch_r &&
                              !id_ex_valid && !ex_mem_valid && !mem_wb_valid;

  wire mem_need_dcache = ex_mem_valid && !ex_mem_is_fatal && (ex_mem_is_load || ex_mem_is_store);
  wire mem_need_flush  = ex_mem_valid && !ex_mem_is_fatal && ex_mem_is_fence_i;
  wire mem_stall       = (mem_need_dcache && !io_lsu_respValid) ||
                         (mem_need_flush  && !io_lsu_flush_done);

  // =========================================================================
  // Stage 1: IF (Gshare + Typed BTB + 8-entry RAS + ICache request)
  // =========================================================================
  wire [BP_BITS-1:0] if_btb_idx = pc_r[BP_BITS+1:2];
  wire [BP_BITS-1:0] if_bht_idx = ghr_r ^ pc_r[BP_BITS+1:2];
  wire        if_btb_hit       = btb_valid_r[if_btb_idx] && (btb_tag_r[if_btb_idx] == pc_r[31:BP_BITS+2]);
  wire        if_btb_is_branch = btb_is_branch_r[if_btb_idx];
  wire        if_btb_is_call   = btb_is_call_r[if_btb_idx];
  wire        if_btb_is_ret    = btb_is_ret_r[if_btb_idx];
  wire        if_pred_tkn      = if_btb_hit && (if_btb_is_branch ? bht_r[if_bht_idx][1] : 1'b1);
  wire [2:0]  if_ras_top       = ras_sp_r - 3'd1;
  wire [31:0] if_pred_pc       = !if_pred_tkn ? (pc_r + 32'd4) :
                                 if_btb_is_ret ? ras_r[if_ras_top] : btb_target_r[if_btb_idx];

  wire        if_ready     = if_done_r || io_ifu_respValid;
  wire [31:0] if_inst      = if_done_r ? if_inst_buf_r : io_ifu_rdata;
  wire        if_fetch_err = if_done_r ? if_err_buf_r  : io_ifu_respErr;

  // =========================================================================
  // Stage 2: ID (Decode + Register File Read with WB-to-ID Forwarding + Hazard)
  // =========================================================================
  wire [6:0]  id_opcode   = if_id_inst[6:0];
  wire [2:0]  id_funct3   = if_id_inst[14:12];
  wire [6:0]  id_funct7   = if_id_inst[31:25];
  wire [4:0]  id_rd       = if_id_inst[11:7];
  wire [4:0]  id_rs1      = if_id_inst[19:15];
  wire [4:0]  id_rs2      = if_id_inst[24:20];
  wire [11:0] id_csr_addr = if_id_inst[31:20];

  wire [31:0] id_imm_i = {{20{if_id_inst[31]}}, if_id_inst[31:20]};
  wire [31:0] id_imm_s = {{20{if_id_inst[31]}}, if_id_inst[31:25], if_id_inst[11:7]};
  wire [31:0] id_imm_b = {{19{if_id_inst[31]}}, if_id_inst[31], if_id_inst[7], if_id_inst[30:25], if_id_inst[11:8], 1'b0};
  wire [31:0] id_imm_u = {if_id_inst[31:12], 12'd0};
  wire [31:0] id_imm_j = {{11{if_id_inst[31]}}, if_id_inst[31], if_id_inst[19:12], if_id_inst[20], if_id_inst[30:21], 1'b0};

  wire id_is_lui    = (id_opcode == 7'b0110111);
  wire id_is_auipc  = (id_opcode == 7'b0010111);
  wire id_is_jal    = (id_opcode == 7'b1101111);
  wire id_is_jalr   = (id_opcode == 7'b1100111) && (id_funct3 == 3'b000);
  wire id_is_branch = (id_opcode == 7'b1100011) && (id_funct3 != 3'b010) && (id_funct3 != 3'b011);
  wire id_is_load   = (id_opcode == 7'b0000011) &&
                      ((id_funct3 == 3'b000) || (id_funct3 == 3'b001) || (id_funct3 == 3'b010) ||
                       (id_funct3 == 3'b100) || (id_funct3 == 3'b101));
  wire id_is_store  = (id_opcode == 7'b0100011) &&
                      ((id_funct3 == 3'b000) || (id_funct3 == 3'b001) || (id_funct3 == 3'b010));

  wire id_is_alu_imm = (id_opcode == 7'b0010011) && (
                         (id_funct3 == 3'b000) || (id_funct3 == 3'b010) || (id_funct3 == 3'b011) ||
                         (id_funct3 == 3'b100) || (id_funct3 == 3'b110) || (id_funct3 == 3'b111) ||
                         ((id_funct3 == 3'b001) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b101) && ((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000)))
                       );

  wire id_is_alu_reg = (id_opcode == 7'b0110011) && (
                         ((id_funct3 == 3'b000) && ((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000))) ||
                         ((id_funct3 == 3'b001) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b010) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b011) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b100) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b101) && ((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000))) ||
                         ((id_funct3 == 3'b110) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b111) && (id_funct7 == 7'b0000000))
                       );

  wire id_is_muldiv  = (id_opcode == 7'b0110011) && (id_funct7 == 7'b0000001);

  wire id_is_fence   = (id_opcode == 7'b0001111) && (id_funct3 == 3'b000);
  wire id_is_fence_i = (id_opcode == 7'b0001111) && (id_funct3 == 3'b001);
  wire id_is_ecall   = (if_id_inst == 32'h00000073);
  wire id_is_ebreak  = (if_id_inst == 32'h00100073);
  wire id_is_mret    = (if_id_inst == 32'h30200073);
  wire id_is_csr     = (id_opcode == 7'b1110011) &&
                       ((id_funct3 == 3'b001) || (id_funct3 == 3'b010) || (id_funct3 == 3'b011) ||
                        (id_funct3 == 3'b101) || (id_funct3 == 3'b110) || (id_funct3 == 3'b111));

  wire id_uses_rs1 = id_is_jalr || id_is_branch || id_is_load || id_is_store ||
                     id_is_alu_imm || id_is_alu_reg || id_is_muldiv ||
                     (id_is_csr && !id_funct3[2]);
  wire id_uses_rs2 = id_is_branch || id_is_store || id_is_alu_reg || id_is_muldiv;
  wire id_uses_rd  = id_is_lui || id_is_auipc || id_is_jal || id_is_jalr ||
                     id_is_load || id_is_alu_imm || id_is_alu_reg || id_is_muldiv || id_is_csr;

  wire id_reg_bounds_ok = (!id_uses_rs1 || !id_rs1[4]) &&
                          (!id_uses_rs2 || !id_rs2[4]) &&
                          (!id_uses_rd  || !id_rd[4]);

  wire id_is_valid = (id_is_lui || id_is_auipc || id_is_jal || id_is_jalr || id_is_branch ||
                      id_is_load || id_is_store || id_is_alu_imm || id_is_alu_reg || id_is_muldiv ||
                      id_is_fence || id_is_fence_i || id_is_ecall || id_is_ebreak ||
                      id_is_mret || id_is_csr) && id_reg_bounds_ok;

  wire id_is_sys = id_is_csr || id_is_ecall || id_is_mret || id_is_fence_i ||
                   id_is_ebreak || !id_is_valid || if_id_fetch_err;

  reg [31:0] id_imm;
  always @(*) begin
    if (id_is_lui || id_is_auipc) id_imm = id_imm_u;
    else if (id_is_jal)           id_imm = id_imm_j;
    else if (id_is_branch)        id_imm = id_imm_b;
    else if (id_is_store)         id_imm = id_imm_s;
    else                          id_imm = id_imm_i;
  end

  // Register file read + WB-to-ID internal forwarding
  wire [31:0] rf_rs1 = (id_rs1 == 5'd0 || id_rs1[4]) ? 32'd0 : gpr[id_rs1[3:0]];
  wire [31:0] rf_rs2 = (id_rs2 == 5'd0 || id_rs2[4]) ? 32'd0 : gpr[id_rs2[3:0]];

  wire wb_fwd_rs1 = mem_wb_valid && mem_wb_regwrite &&
                    (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_rs1);
  wire wb_fwd_rs2 = mem_wb_valid && mem_wb_regwrite &&
                    (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_rs2);

  wire [31:0] id_rs1_val = wb_fwd_rs1 ? mem_wb_wdata : rf_rs1;
  wire [31:0] id_rs2_val = wb_fwd_rs2 ? mem_wb_wdata : rf_rs2;

  // Hazard detection in ID
  wire load_use_hazard = if_id_valid && id_ex_valid && id_ex_is_load &&
                         (id_ex_rd != 5'd0) && !id_ex_rd[4] &&
                         ((id_uses_rs1 && (id_rs1 == id_ex_rd)) ||
                          (id_uses_rs2 && (id_rs2 == id_ex_rd)));
  wire sys_hazard = if_id_valid && ((id_ex_valid && id_ex_is_sys) || (ex_mem_valid && ex_mem_is_sys));
  wire id_stall   = load_use_hazard || sys_hazard || intr_id_stall;

  // =========================================================================
  // Stage 3: EX (Forwarding + ALU + RV32M MulDiv + Branch/Jump + CSR + Traps)
  // =========================================================================
  wire ex_fwd_mem_rs1 = ex_mem_valid && ex_mem_regwrite && !ex_mem_is_load &&
                        (ex_mem_rd != 5'd0) && !ex_mem_rd[4] && (ex_mem_rd == id_ex_rs1);
  wire ex_fwd_wb_rs1  = mem_wb_valid && mem_wb_regwrite &&
                        (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_ex_rs1);
  wire [31:0] ex_rs1_val = ex_fwd_mem_rs1 ? ex_mem_alu_res :
                           ex_fwd_wb_rs1  ? mem_wb_wdata   : id_ex_rs1_val;

  wire ex_fwd_mem_rs2 = ex_mem_valid && ex_mem_regwrite && !ex_mem_is_load &&
                        (ex_mem_rd != 5'd0) && !ex_mem_rd[4] && (ex_mem_rd == id_ex_rs2);
  wire ex_fwd_wb_rs2  = mem_wb_valid && mem_wb_regwrite &&
                        (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_ex_rs2);
  wire [31:0] ex_rs2_val = ex_fwd_mem_rs2 ? ex_mem_alu_res :
                           ex_fwd_wb_rs2  ? mem_wb_wdata   : id_ex_rs2_val;

  // RV32M Multi-cycle Multiplier/Divider instance
  wire        md_req    = id_ex_valid && !id_ex_fetch_err && id_ex_is_valid && id_ex_is_muldiv;
  wire        md_busy;
  wire        md_active;
  wire        md_done;
  wire [31:0] md_result;
  wire        md_start  = md_req && !md_active && !mem_stall && !halted_r;
  wire        md_ack    = !mem_stall && !halted_r;
  wire        ex_stall  = md_req && !md_done;

  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_md_busy = md_busy;
  /* verilator lint_on UNUSEDSIGNAL */

  ysyx_26070001_muldiv u_muldiv (
    .clock  (clock),
    .reset  (reset),
    .start  (md_start),
    .ack    (md_ack),
    .funct3 (id_ex_funct3),
    .op_a   (ex_rs1_val),
    .op_b   (ex_rs2_val),
    .busy   (md_busy),
    .active (md_active),
    .done   (md_done),
    .result (md_result)
  );

  wire [31:0] ex_zimm = {27'd0, id_ex_rs1};

  // CSR read & write data + RO CSR write fault check
  reg [31:0] ex_csr_rdata;
  always @(*) begin
    case (id_ex_csr_addr)
      12'h300: ex_csr_rdata = csr_mstatus;
      12'h301: ex_csr_rdata = 32'h4000_1010; // MXL=32 (bit 30), M (bit 12), E (bit 4)
      12'h304: ex_csr_rdata = csr_mie;
      12'h305: ex_csr_rdata = csr_mtvec;
      12'h340: ex_csr_rdata = csr_mscratch;
      12'h341: ex_csr_rdata = csr_mepc;
      12'h342: ex_csr_rdata = csr_mcause;
      12'h344: ex_csr_rdata = {20'd0, irq_meip, 3'd0, irq_mtip, 7'd0};
      12'hB00: ex_csr_rdata = mcycle_r[31:0];
      12'hB80: ex_csr_rdata = mcycle_r[63:32];
      12'hB02: ex_csr_rdata = perf_insts_r[31:0];
      12'hB82: ex_csr_rdata = perf_insts_r[63:32];
      12'hF11: ex_csr_rdata = 32'h79737978; // "ysyx"
      12'hF12: ex_csr_rdata = MARCHID;
      12'hF14: ex_csr_rdata = 32'd0;        // mhartid = 0
      default: ex_csr_rdata = 32'd0;
    endcase
  end

  wire ex_csr_is_write = id_ex_is_csr && (
                           (id_ex_funct3 == 3'b001) || (id_ex_funct3 == 3'b101) ||
                           (id_ex_rs1 != 5'd0)
                         );
  wire ex_csr_ro_fault = id_ex_is_valid && ex_csr_is_write && (id_ex_csr_addr[11:10] == 2'b11);
  wire ex_csr_wen      = !id_ex_fetch_err && id_ex_is_valid && ex_csr_is_write && !ex_csr_ro_fault;

  reg [31:0] ex_csr_wdata;
  always @(*) begin
    case (id_ex_funct3)
      3'b001:  ex_csr_wdata = ex_rs1_val;
      3'b010:  ex_csr_wdata = ex_csr_rdata | ex_rs1_val;
      3'b011:  ex_csr_wdata = ex_csr_rdata & ~ex_rs1_val;
      3'b101:  ex_csr_wdata = ex_zimm;
      3'b110:  ex_csr_wdata = ex_csr_rdata | ex_zimm;
      3'b111:  ex_csr_wdata = ex_csr_rdata & ~ex_zimm;
      default: ex_csr_wdata = ex_csr_rdata;
    endcase
  end

  // Branch comparator
  reg ex_branch_taken;
  always @(*) begin
    case (id_ex_funct3)
      3'b000:  ex_branch_taken = (ex_rs1_val == ex_rs2_val);
      3'b001:  ex_branch_taken = (ex_rs1_val != ex_rs2_val);
      3'b100:  ex_branch_taken = ($signed(ex_rs1_val) <  $signed(ex_rs2_val));
      3'b101:  ex_branch_taken = ($signed(ex_rs1_val) >= $signed(ex_rs2_val));
      3'b110:  ex_branch_taken = (ex_rs1_val <  ex_rs2_val);
      3'b111:  ex_branch_taken = (ex_rs1_val >= ex_rs2_val);
      default: ex_branch_taken = 1'b0;
    endcase
  end

  wire [31:0] ex_pc_plus4     = id_ex_pc + 32'd4;
  wire [31:0] ex_jal_target   = id_ex_pc + id_ex_imm;
  wire [31:0] ex_jalr_target  = (ex_rs1_val + id_ex_imm) & 32'hfffffffe;
  wire [31:0] ex_br_target    = id_ex_pc + id_ex_imm;

  wire ex_target_misaligned = id_ex_is_valid && (
                                (id_ex_is_jal    && ex_jal_target[1]) ||
                                (id_ex_is_jalr   && ex_jalr_target[1]) ||
                                (id_ex_is_branch && ex_branch_taken && ex_br_target[1])
                              );

  // Exception classification in EX
  wire ex_exc_fetch_fault = id_ex_fetch_err;
  wire ex_exc_illegal     = !id_ex_fetch_err && (!id_ex_is_valid || ex_csr_ro_fault);
  wire ex_exc_misaligned  = !id_ex_fetch_err && id_ex_is_valid && !ex_csr_ro_fault && ex_target_misaligned;
  wire ex_exc_ecall       = !id_ex_fetch_err && id_ex_is_valid && id_ex_is_ecall;

  wire ex_is_fault      = ex_exc_fetch_fault || ex_exc_illegal || ex_exc_misaligned;
  wire ex_trap_to_mtvec = ex_exc_ecall || (ex_is_fault && (csr_mtvec != 32'd0));
  wire ex_fatal_halt    = ex_is_fault && (csr_mtvec == 32'd0);
  wire [31:0] ex_trap_cause = ex_exc_fetch_fault ? 32'd1 :
                              ex_exc_illegal     ? 32'd2 :
                              ex_exc_misaligned  ? 32'd0 : 32'd11;

  // ALU & Next-PC computation
  reg [31:0] ex_alu_res;
  reg [31:0] ex_actual_next_pc;
  reg        ex_regwrite;

  wire [4:0] ex_shamt = id_ex_is_alu_imm ? id_ex_rs2 : ex_rs2_val[4:0];

  always @(*) begin
    ex_alu_res        = 32'd0;
    ex_actual_next_pc = ex_pc_plus4;
    ex_regwrite       = 1'b0;

    if (ex_is_fault) begin
      // Suppress all side effects on fault; redirect to mtvec if configured
      ex_alu_res        = 32'd0;
      ex_regwrite       = 1'b0;
      ex_actual_next_pc = (csr_mtvec != 32'd0) ? csr_mtvec : ex_pc_plus4;
    end else if (id_ex_is_lui) begin
      ex_alu_res  = id_ex_imm;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_auipc) begin
      ex_alu_res  = id_ex_pc + id_ex_imm;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_jal) begin
      ex_alu_res        = ex_pc_plus4;
      ex_actual_next_pc = ex_jal_target;
      ex_regwrite       = 1'b1;
    end else if (id_ex_is_jalr) begin
      ex_alu_res        = ex_pc_plus4;
      ex_actual_next_pc = ex_jalr_target;
      ex_regwrite       = 1'b1;
    end else if (id_ex_is_branch) begin
      ex_actual_next_pc = ex_branch_taken ? ex_br_target : ex_pc_plus4;
    end else if (id_ex_is_load || id_ex_is_store) begin
      ex_alu_res  = ex_rs1_val + id_ex_imm;
      ex_regwrite = id_ex_is_load;
    end else if (id_ex_is_alu_imm) begin
      ex_regwrite = 1'b1;
      case (id_ex_funct3)
        3'b000: ex_alu_res = ex_rs1_val + id_ex_imm;
        3'b010: ex_alu_res = ($signed(ex_rs1_val) < $signed(id_ex_imm)) ? 32'd1 : 32'd0;
        3'b011: ex_alu_res = (ex_rs1_val < id_ex_imm) ? 32'd1 : 32'd0;
        3'b100: ex_alu_res = ex_rs1_val ^ id_ex_imm;
        3'b110: ex_alu_res = ex_rs1_val | id_ex_imm;
        3'b111: ex_alu_res = ex_rs1_val & id_ex_imm;
        3'b001: ex_alu_res = ex_rs1_val << ex_shamt;
        3'b101: ex_alu_res = id_ex_funct7_b5 ? $unsigned($signed(ex_rs1_val) >>> ex_shamt)
                                             : (ex_rs1_val >> ex_shamt);
        default: ex_alu_res = 32'd0;
      endcase
    end else if (id_ex_is_alu_reg) begin
      ex_regwrite = 1'b1;
      case (id_ex_funct3)
        3'b000: ex_alu_res = id_ex_funct7_b5 ? (ex_rs1_val - ex_rs2_val) : (ex_rs1_val + ex_rs2_val);
        3'b001: ex_alu_res = ex_rs1_val << ex_shamt;
        3'b010: ex_alu_res = ($signed(ex_rs1_val) < $signed(ex_rs2_val)) ? 32'd1 : 32'd0;
        3'b011: ex_alu_res = (ex_rs1_val < ex_rs2_val) ? 32'd1 : 32'd0;
        3'b100: ex_alu_res = ex_rs1_val ^ ex_rs2_val;
        3'b101: ex_alu_res = id_ex_funct7_b5 ? $unsigned($signed(ex_rs1_val) >>> ex_shamt)
                                             : (ex_rs1_val >> ex_shamt);
        3'b110: ex_alu_res = ex_rs1_val | ex_rs2_val;
        3'b111: ex_alu_res = ex_rs1_val & ex_rs2_val;
        default: ex_alu_res = 32'd0;
      endcase
    end else if (id_ex_is_muldiv) begin
      ex_alu_res  = md_result;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_csr) begin
      ex_alu_res  = ex_csr_rdata;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_ecall) begin
      ex_actual_next_pc = csr_mtvec;
    end else if (id_ex_is_mret) begin
      ex_actual_next_pc = csr_mepc;
    end
  end

  wire ex_mispred = (ex_actual_next_pc != id_ex_pred_pc);
  wire ex_flush   = id_ex_valid && !ex_stall &&
                    (ex_mispred || id_ex_is_fence_i || id_ex_is_ebreak || ex_trap_to_mtvec || ex_fatal_halt);

  // RAS call/ret classification in EX
  wire ex_rd_link  = (id_ex_rd == 5'd1) || (id_ex_rd == 5'd5);
  wire ex_rs1_link = (id_ex_rs1 == 5'd1) || (id_ex_rs1 == 5'd5);
  wire ex_is_call  = !ex_is_fault && (id_ex_is_jal || id_ex_is_jalr) && ex_rd_link;
  wire ex_is_ret   = !ex_is_fault && id_ex_is_jalr && ex_rs1_link && (id_ex_rd != id_ex_rs1);
  wire [2:0] ex_post_ras_sp = (ex_is_call && !ex_is_ret) ? (id_ex_ras_sp + 3'd1) :
                              (ex_is_ret && !ex_is_call) ? (id_ex_ras_sp - 3'd1) : id_ex_ras_sp;

  wire [BP_BITS-1:0] ex_btb_idx = id_ex_pc[BP_BITS+1:2];

  // Gate ICache request on !ex_flush and !intr_take to prevent wrong-path ICache miss leaks!
  assign io_ifu_fence_i  = mem_need_flush;
  assign io_ifu_reqValid = !reset && !halted_r && !stop_fetch_r && !if_done_r &&
                           !mem_need_flush && !ex_flush && !intr_take;
  assign io_ifu_addr     = pc_r;

  // =========================================================================
  // Stage 4: MEM (DCache interface + Load sign/zero extension)
  // =========================================================================
  assign io_lsu_reqValid  = !reset && !halted_r && mem_need_dcache;
  assign io_lsu_addr      = ex_mem_alu_res;
  assign io_lsu_size      = (ex_mem_funct3[1:0] == 2'b10) ? 2'b10 :
                            (ex_mem_funct3[1:0] == 2'b01) ? 2'b01 : 2'b00;
  assign io_lsu_wen       = ex_mem_is_store;
  assign io_lsu_wdata     = ex_mem_wdata;
  assign io_lsu_wmask     = (ex_mem_funct3 == 3'b010) ? 4'b1111 :
                            (ex_mem_funct3 == 3'b001) ? 4'b0011 :
                            (ex_mem_funct3 == 3'b000) ? 4'b0001 : 4'b0000;
  assign io_lsu_flush_req = !reset && !halted_r && mem_need_flush;

  reg [31:0] mem_load_data;
  always @(*) begin
    case (ex_mem_funct3)
      3'b000:  mem_load_data = {{24{io_lsu_rdata[7]}},  io_lsu_rdata[7:0]};
      3'b001:  mem_load_data = {{16{io_lsu_rdata[15]}}, io_lsu_rdata[15:0]};
      3'b010:  mem_load_data = io_lsu_rdata;
      3'b100:  mem_load_data = {24'd0, io_lsu_rdata[7:0]};
      default: mem_load_data = {16'd0, io_lsu_rdata[15:0]};
    endcase
  end

  wire [31:0] mem_wb_data_in = ex_mem_is_load ? mem_load_data : ex_mem_alu_res;
  wire        mem_is_mmio    = !ex_mem_is_fatal && (ex_mem_is_load || ex_mem_is_store) &&
                               (ex_mem_alu_res[31:27] != 5'b10000);

  // =========================================================================
  // Debug & Perf Outputs
  // =========================================================================
  assign dbg_pc          = pc_r;
  assign dbg_retire_pc   = dbg_retire_pc_r;
  assign dbg_next_pc     = dbg_next_pc_r;
  assign dbg_gprs        = {gpr[15], gpr[14], gpr[13], gpr[12], gpr[11], gpr[10], gpr[9], gpr[8],
                            gpr[7],  gpr[6],  gpr[5],  gpr[4],  gpr[3],  gpr[2],  gpr[1], 32'd0};
  assign dbg_retire      = dbg_retire_r;
  assign dbg_halted      = halted_r;
  assign dbg_inst        = dbg_inst_r;
  assign dbg_retire_mmio = dbg_retire_mmio_r;
  assign dbg_intr_taken  = dbg_intr_taken_r;
  assign dbg_intr_cause  = dbg_intr_cause_r;

  assign perf_cycles      = perf_cycles_r;
  assign perf_insts       = perf_insts_r;
  assign perf_load_stalls = perf_load_stalls_r;
  assign perf_br_total    = perf_br_total_r;
  assign perf_br_mispred  = perf_br_mispred_r;

  // =========================================================================
  // Sequential Pipeline Update
  // =========================================================================
  always @(posedge clock) begin
    if (reset) begin
      for (i = 1; i < 16; i = i + 1) gpr[i] <= 32'd0;
      for (i = 0; i < BP_ENTRIES; i = i + 1) begin
        bht_r[i]           <= 2'b01;
        btb_valid_r[i]     <= 1'b0;
        btb_tag_r[i]       <= {BTB_TAG_BITS{1'b0}};
        btb_target_r[i]    <= 32'd0;
        btb_is_branch_r[i] <= 1'b0;
        btb_is_call_r[i]   <= 1'b0;
        btb_is_ret_r[i]    <= 1'b0;
      end
      ghr_r <= {BP_BITS{1'b0}};
      for (i = 0; i < 8; i = i + 1) begin
        ras_r[i] <= 32'd0;
      end
      ras_sp_r          <= 3'd0;

      mcycle_r          <= 64'd0;
      csr_mstatus       <= 32'h00001800;
      csr_mie           <= 32'd0;
      csr_mtvec         <= 32'd0;
      csr_mscratch      <= 32'd0;
      csr_mepc          <= 32'd0;
      csr_mcause        <= 32'd0;

      pc_r              <= RESET_PC;
      stop_fetch_r      <= 1'b0;
      if_done_r         <= 1'b0;
      if_inst_buf_r     <= 32'd0;
      if_err_buf_r      <= 1'b0;

      if_id_valid       <= 1'b0;
      if_id_pc          <= 32'd0;
      if_id_inst        <= 32'd0;
      if_id_pred_pc     <= 32'd0;
      if_id_pred_taken  <= 1'b0;
      if_id_bht_idx     <= {BP_BITS{1'b0}};
      if_id_ras_sp      <= 3'd0;
      if_id_fetch_err   <= 1'b0;

      id_ex_valid       <= 1'b0;
      id_ex_pc          <= 32'd0;
      id_ex_inst        <= 32'd0;
      id_ex_pred_pc     <= 32'd0;
      id_ex_pred_taken  <= 1'b0;
      id_ex_bht_idx     <= {BP_BITS{1'b0}};
      id_ex_ras_sp      <= 3'd0;
      id_ex_fetch_err   <= 1'b0;
      id_ex_rs1_val     <= 32'd0;
      id_ex_rs2_val     <= 32'd0;
      id_ex_imm         <= 32'd0;
      id_ex_rs1         <= 5'd0;
      id_ex_rs2         <= 5'd0;
      id_ex_rd          <= 5'd0;
      id_ex_funct3      <= 3'd0;
      id_ex_funct7_b5   <= 1'b0;
      id_ex_csr_addr    <= 12'd0;
      id_ex_is_lui      <= 1'b0;
      id_ex_is_auipc    <= 1'b0;
      id_ex_is_jal      <= 1'b0;
      id_ex_is_jalr     <= 1'b0;
      id_ex_is_branch   <= 1'b0;
      id_ex_is_load     <= 1'b0;
      id_ex_is_store    <= 1'b0;
      id_ex_is_alu_imm  <= 1'b0;
      id_ex_is_alu_reg  <= 1'b0;
      id_ex_is_muldiv   <= 1'b0;
      id_ex_is_fence_i  <= 1'b0;
      id_ex_is_ecall    <= 1'b0;
      id_ex_is_ebreak   <= 1'b0;
      id_ex_is_mret     <= 1'b0;
      id_ex_is_csr      <= 1'b0;
      id_ex_is_valid    <= 1'b1;
      id_ex_is_sys      <= 1'b0;

      ex_mem_valid      <= 1'b0;
      ex_mem_pc         <= 32'd0;
      ex_mem_next_pc    <= 32'd0;
      ex_mem_inst       <= 32'd0;
      ex_mem_alu_res    <= 32'd0;
      ex_mem_wdata      <= 32'd0;
      ex_mem_rd         <= 5'd0;
      ex_mem_funct3     <= 3'd0;
      ex_mem_regwrite   <= 1'b0;
      ex_mem_is_load    <= 1'b0;
      ex_mem_is_store   <= 1'b0;
      ex_mem_is_fence_i <= 1'b0;
      ex_mem_is_ebreak  <= 1'b0;
      ex_mem_is_fatal   <= 1'b0;
      ex_mem_is_sys     <= 1'b0;

      mem_wb_valid      <= 1'b0;
      mem_wb_pc         <= 32'd0;
      mem_wb_next_pc    <= 32'd0;
      mem_wb_inst       <= 32'd0;
      mem_wb_wdata      <= 32'd0;
      mem_wb_rd         <= 5'd0;
      mem_wb_regwrite   <= 1'b0;
      mem_wb_mmio       <= 1'b0;
      mem_wb_is_ebreak  <= 1'b0;
      mem_wb_is_fatal   <= 1'b0;

      dbg_retire_r      <= 1'b0;
      dbg_retire_pc_r   <= RESET_PC;
      dbg_next_pc_r     <= RESET_PC;
      dbg_inst_r        <= 32'd0;
      dbg_retire_mmio_r <= 1'b0;
      dbg_intr_taken_r  <= 1'b0;
      dbg_intr_cause_r  <= 32'd0;
      halted_r          <= 1'b0;

      perf_cycles_r      <= 64'd0;
      perf_insts_r       <= 64'd0;
      perf_load_stalls_r <= 64'd0;
      perf_br_total_r    <= 64'd0;
      perf_br_mispred_r  <= 64'd0;
    end else if (!halted_r) begin
      mcycle_r         <= mcycle_r + 64'd1;
      perf_cycles_r    <= perf_cycles_r + 64'd1;
      dbg_retire_r     <= 1'b0;
      dbg_intr_taken_r <= 1'b0;

      if (mem_stall) begin
        // Pipeline frozen while MEM waits on DCache / fence.i flush.
        if (io_ifu_respValid && !if_done_r) begin
          if_done_r     <= 1'b1;
          if_inst_buf_r <= io_ifu_rdata;
          if_err_buf_r  <= io_ifu_respErr;
        end
      end else if (intr_take) begin
        // Precise Machine Interrupt entry (MEIP or MTIP; back-end completely drained)
        csr_mepc         <= if_id_valid ? if_id_pc : pc_r;
        csr_mcause       <= intr_cause;
        csr_mstatus      <= 32'h0000_1800 | {24'd0, csr_mstatus[3], 3'b000, 1'b0, 3'b000};
        pc_r             <= csr_mtvec;
        if_id_valid      <= 1'b0;
        if_done_r        <= 1'b0;
        ras_sp_r         <= if_id_valid ? if_id_ras_sp : ras_sp_r;
        dbg_intr_taken_r <= 1'b1;
        dbg_intr_cause_r <= intr_cause;
        dbg_next_pc_r    <= csr_mtvec;
      end else begin
        // -------------------------------------------------------------------
        // WB stage: retire instruction & commit GPR write
        // -------------------------------------------------------------------
        if (mem_wb_valid) begin
          dbg_retire_r      <= 1'b1;
          dbg_retire_pc_r   <= mem_wb_pc;
          dbg_next_pc_r     <= mem_wb_next_pc;
          dbg_inst_r        <= mem_wb_inst;
          dbg_retire_mmio_r <= mem_wb_mmio;
          perf_insts_r      <= perf_insts_r + 64'd1;

          if (mem_wb_is_fatal) begin
            gpr[10]  <= 32'hdead0bad;
            halted_r <= 1'b1;
          end else if (mem_wb_is_ebreak) begin
            halted_r <= 1'b1;
          end else if (mem_wb_regwrite && (mem_wb_rd != 5'd0) && !mem_wb_rd[4]) begin
            gpr[mem_wb_rd[3:0]] <= mem_wb_wdata;
          end
        end

        // -------------------------------------------------------------------
        // MEM -> WB
        // -------------------------------------------------------------------
        mem_wb_valid     <= ex_mem_valid;
        mem_wb_pc        <= ex_mem_pc;
        mem_wb_next_pc   <= ex_mem_next_pc;
        mem_wb_inst      <= ex_mem_inst;
        mem_wb_wdata     <= mem_wb_data_in;
        mem_wb_rd        <= ex_mem_rd;
        mem_wb_regwrite  <= ex_mem_regwrite;
        mem_wb_mmio      <= mem_is_mmio;
        mem_wb_is_ebreak <= ex_mem_is_ebreak;
        mem_wb_is_fatal  <= ex_mem_is_fatal;

        // -------------------------------------------------------------------
        // EX -> MEM (+ CSR / Exception / Branch Predictor Training)
        // -------------------------------------------------------------------
        if (ex_stall) begin
          // Hold IF/ID/EX while multi-cycle RV32M op executes; insert bubble to MEM
          ex_mem_valid <= 1'b0;
          if (io_ifu_respValid && !if_done_r) begin
            if_done_r     <= 1'b1;
            if_inst_buf_r <= io_ifu_rdata;
            if_err_buf_r  <= io_ifu_respErr;
          end
        end else begin
          ex_mem_valid      <= id_ex_valid;
          ex_mem_pc         <= id_ex_pc;
          ex_mem_next_pc    <= ex_actual_next_pc;
          ex_mem_inst       <= id_ex_inst;
          ex_mem_alu_res    <= ex_alu_res;
          ex_mem_wdata      <= ex_rs2_val;
          ex_mem_rd         <= id_ex_rd;
          ex_mem_funct3     <= id_ex_funct3;
          ex_mem_regwrite   <= ex_regwrite;
          ex_mem_is_load    <= !ex_is_fault && id_ex_is_load;
          ex_mem_is_store   <= !ex_is_fault && id_ex_is_store;
          ex_mem_is_fence_i <= !ex_is_fault && id_ex_is_fence_i;
          ex_mem_is_ebreak  <= !ex_is_fault && id_ex_is_ebreak;
          ex_mem_is_fatal   <= ex_fatal_halt;
          ex_mem_is_sys     <= id_ex_is_sys || ex_is_fault;

          if (id_ex_valid) begin
            // CSR & trap updates (with WARL masks matching NEMU)
            if (ex_trap_to_mtvec) begin
              csr_mepc    <= id_ex_pc;
              csr_mcause  <= ex_trap_cause;
              csr_mstatus <= 32'h0000_1800 | {24'd0, csr_mstatus[3], 3'b000, 1'b0, 3'b000};
            end else if (!ex_is_fault && id_ex_is_mret) begin
              csr_mstatus <= 32'h0000_1800 | {24'd0, 1'b1, 3'b000, csr_mstatus[7], 3'b000};
            end else if (ex_csr_wen) begin
              case (id_ex_csr_addr)
                12'h300: csr_mstatus  <= 32'h0000_1800 | (ex_csr_wdata & 32'h0000_0088);
                12'h304: csr_mie      <= ex_csr_wdata & mie_wr_mask;
                12'h305: csr_mtvec    <= ex_csr_wdata & ~32'h3;
                12'h340: csr_mscratch <= ex_csr_wdata;
                12'h341: csr_mepc     <= ex_csr_wdata & ~32'h3;
                12'h342: csr_mcause   <= ex_csr_wdata;
                12'hB00: mcycle_r     <= {mcycle_r[63:32], ex_csr_wdata};
                12'hB80: mcycle_r     <= {ex_csr_wdata, mcycle_r[31:0]};
                default: ;
              endcase
            end

            // Branch predictor training (Gshare BHT, typed BTB, fence.i invalidate)
            if (!ex_is_fault && id_ex_is_fence_i) begin
              for (i = 0; i < BP_ENTRIES; i = i + 1) begin
                btb_valid_r[i] <= 1'b0;
              end
            end else if (!ex_is_fault && id_ex_is_branch) begin
              perf_br_total_r <= perf_br_total_r + 64'd1;
              if (ex_mispred) begin
                perf_br_mispred_r <= perf_br_mispred_r + 64'd1;
              end
              ghr_r <= {ghr_r[BP_BITS-2:0], ex_branch_taken};
              if (ex_branch_taken) begin
                if (bht_r[id_ex_bht_idx] != 2'b11) bht_r[id_ex_bht_idx] <= bht_r[id_ex_bht_idx] + 2'd1;
                btb_valid_r[ex_btb_idx]     <= 1'b1;
                btb_tag_r[ex_btb_idx]       <= id_ex_pc[31:BP_BITS+2];
                btb_target_r[ex_btb_idx]    <= ex_br_target;
                btb_is_branch_r[ex_btb_idx] <= 1'b1;
                btb_is_call_r[ex_btb_idx]   <= 1'b0;
                btb_is_ret_r[ex_btb_idx]    <= 1'b0;
              end else begin
                if (bht_r[id_ex_bht_idx] != 2'b00) bht_r[id_ex_bht_idx] <= bht_r[id_ex_bht_idx] - 2'd1;
              end
            end else if (!ex_is_fault && id_ex_is_jal) begin
              // Unconditional JAL: install typed BTB entry, do NOT pollute BHT!
              btb_valid_r[ex_btb_idx]     <= 1'b1;
              btb_tag_r[ex_btb_idx]       <= id_ex_pc[31:BP_BITS+2];
              btb_target_r[ex_btb_idx]    <= ex_jal_target;
              btb_is_branch_r[ex_btb_idx] <= 1'b0;
              btb_is_call_r[ex_btb_idx]   <= ex_is_call;
              btb_is_ret_r[ex_btb_idx]    <= 1'b0;
            end else if (!ex_is_fault && id_ex_is_jalr) begin
              // Indirect JALR / RET: track accuracy, install typed BTB entry, do NOT pollute BHT!
              perf_br_total_r <= perf_br_total_r + 64'd1;
              if (ex_mispred) begin
                perf_br_mispred_r <= perf_br_mispred_r + 64'd1;
              end
              btb_valid_r[ex_btb_idx]     <= 1'b1;
              btb_tag_r[ex_btb_idx]       <= id_ex_pc[31:BP_BITS+2];
              btb_target_r[ex_btb_idx]    <= ex_jalr_target;
              btb_is_branch_r[ex_btb_idx] <= 1'b0;
              btb_is_call_r[ex_btb_idx]   <= ex_is_call;
              btb_is_ret_r[ex_btb_idx]    <= ex_is_ret;
            end else if (id_ex_pred_taken) begin
              btb_valid_r[ex_btb_idx] <= 1'b0;
            end
          end

          // -----------------------------------------------------------------
          // ID -> EX and IF -> ID and PC / RAS update
          // -----------------------------------------------------------------
          if (ex_flush) begin
            id_ex_valid <= 1'b0;
            if_id_valid <= 1'b0;
            if_done_r   <= 1'b0;
            pc_r        <= ex_actual_next_pc;

            // Recover RAS pointer (and push return addr if cold-miss call flushed)
            if (ex_is_fault || ex_trap_to_mtvec) begin
              ras_sp_r <= id_ex_ras_sp;
            end else begin
              ras_sp_r <= ex_post_ras_sp;
              if (ex_is_call) begin
                ras_r[ex_is_ret ? (id_ex_ras_sp - 3'd1) : id_ex_ras_sp] <= ex_pc_plus4;
              end
            end

            if ((!ex_is_fault && id_ex_is_ebreak) || ex_fatal_halt) begin
              stop_fetch_r <= 1'b1;
            end
          end else if (id_stall) begin
            id_ex_valid <= 1'b0;
            if (load_use_hazard) begin
              perf_load_stalls_r <= perf_load_stalls_r + 64'd1;
            end
            if (io_ifu_respValid && !if_done_r) begin
              if_done_r     <= 1'b1;
              if_inst_buf_r <= io_ifu_rdata;
              if_err_buf_r  <= io_ifu_respErr;
            end
          end else begin
            // Advance ID -> EX
            id_ex_valid      <= if_id_valid;
            id_ex_pc         <= if_id_pc;
            id_ex_inst       <= if_id_inst;
            id_ex_pred_pc    <= if_id_pred_pc;
            id_ex_pred_taken <= if_id_pred_taken;
            id_ex_bht_idx    <= if_id_bht_idx;
            id_ex_ras_sp     <= if_id_ras_sp;
            id_ex_fetch_err  <= if_id_fetch_err;
            id_ex_rs1_val    <= id_rs1_val;
            id_ex_rs2_val    <= id_rs2_val;
            id_ex_imm        <= id_imm;
            id_ex_rs1        <= id_rs1;
            id_ex_rs2        <= id_rs2;
            id_ex_rd         <= id_rd;
            id_ex_funct3     <= id_funct3;
            id_ex_funct7_b5  <= id_funct7[5];
            id_ex_csr_addr   <= id_csr_addr;
            id_ex_is_lui     <= id_is_lui;
            id_ex_is_auipc   <= id_is_auipc;
            id_ex_is_jal     <= id_is_jal;
            id_ex_is_jalr    <= id_is_jalr;
            id_ex_is_branch  <= id_is_branch;
            id_ex_is_load    <= id_is_load;
            id_ex_is_store   <= id_is_store;
            id_ex_is_alu_imm <= id_is_alu_imm;
            id_ex_is_alu_reg <= id_is_alu_reg;
            id_ex_is_muldiv  <= id_is_muldiv;
            id_ex_is_fence_i <= id_is_fence_i;
            id_ex_is_ecall   <= id_is_ecall;
            id_ex_is_ebreak  <= id_is_ebreak;
            id_ex_is_mret    <= id_is_mret;
            id_ex_is_csr     <= id_is_csr;
            id_ex_is_valid   <= id_is_valid;
            id_ex_is_sys     <= id_is_sys;

            // Advance IF -> ID
            if (if_ready && !stop_fetch_r) begin
              if_id_valid      <= 1'b1;
              if_id_pc         <= pc_r;
              if_id_inst       <= if_inst;
              if_id_pred_pc    <= if_pred_pc;
              if_id_pred_taken <= if_pred_tkn;
              if_id_bht_idx    <= if_bht_idx;
              if_id_ras_sp     <= ras_sp_r;
              if_id_fetch_err  <= if_fetch_err;
              pc_r             <= if_pred_pc;
              if_done_r        <= 1'b0;

              // Speculative RAS push/pop on BTB hit
              if (if_btb_hit && if_btb_is_call && if_btb_is_ret) begin
                ras_r[if_ras_top] <= pc_r + 32'd4;
              end else if (if_btb_hit && if_btb_is_call) begin
                ras_r[ras_sp_r] <= pc_r + 32'd4;
                ras_sp_r        <= ras_sp_r + 3'd1;
              end else if (if_btb_hit && if_btb_is_ret) begin
                ras_sp_r <= ras_sp_r - 3'd1;
              end
            end else begin
              if_id_valid <= 1'b0;
            end
          end
        end
      end
    end else begin
      dbg_retire_r     <= 1'b0;
      dbg_intr_taken_r <= 1'b0;
    end
  end
endmodule

// Synthesizable High-Speed RV32M Multiplier & Divider (55nm 200+ MHz)
// - Multiplier: 2-cycle pipelined 16x16 partial-product multiplier (1-cycle zero early-out)
//     * Cycle 1: 4x 16x16 unsigned partial products + parallel upper-32 2s-complement sign correction
//     * Cycle 2: 48-bit 4:2 CSA + single 48-bit CPA -> result (no 32b abs or 64b negate!)
// - Divider:    Radix-4 (2-bit/cycle) CLZ early-out binary restoring divider (1-cycle early-out, 2..17 cycles total)
//     * Cycle 1: div-by-0, INT_MIN/-1, |b|==1, |a|<|b| early-out in 1 cycle;
//                else parallel nibble-tree CLZ32 pre-aligns dividend to skip leading zero bit-pairs
//     * Loop:    ceil((lz_b - lz_a + 1)/2) radix-4 parallel {1B,2B,3B} subtract steps with merged final sign-fix
// - Supports all 8 RV32M ops: mul, mulh, mulhsu, mulhu, div, divu, rem, remu
module ysyx_26070001_muldiv (
  input         clock,
  input         reset,

  input         start,
  input         ack,        // 1 when consumer accepts done result (i.e. !mem_stall)
  input  [2:0]  funct3,
  input  [31:0] op_a,
  input  [31:0] op_b,

  output        busy,       // 1 while operation in flight (not IDLE and not DONE)
  output        active,     // 1 whenever state != IDLE
  output        done,       // 1 when result is valid (held until ack)
  output [31:0] result
);
  localparam [1:0] ST_IDLE = 2'd0;
  localparam [1:0] ST_MUL2 = 2'd1;
  localparam [1:0] ST_DIV  = 2'd2;
  localparam [1:0] ST_DONE = 2'd3;

  // Parallel 8-nibble-tree 32-bit Count Leading Zeros (valid for all non-zero val;
  // bit 0 is redundant because if val[31:1]==0 then bit 0 must be 1 -> clz=31).
  function automatic [4:0] clz32;
    input [31:1] val;
    reg [7:1]  nz;
    reg [15:0] nlz;
    reg        hi_half;
    reg [3:1]  q_hi;
    reg        q_top2;
    reg [2:0]  nib_lz;
    reg [2:0]  nib_idx;
    integer    i;
    begin
      nlz[1] = ~(val[3] | val[2]);
      nlz[0] = (~val[3] & val[2]) | (~val[3] & ~val[1]);
      for (i = 1; i < 8; i = i + 1) begin
        nz[i]        = |val[4*i +: 4];
        nlz[2*i + 1] = ~(val[4*i + 3] | val[4*i + 2]);
        nlz[2*i]     = (~val[4*i + 3] & val[4*i + 2]) |
                       (~val[4*i + 3] & ~val[4*i + 1]);
      end
      hi_half   = |nz[7:4];
      q_hi      = hi_half ? nz[7:5] : nz[3:1];
      q_top2    = |q_hi[3:2];
      nib_lz[2] = ~hi_half;
      nib_lz[1] = ~q_top2;
      nib_lz[0] = q_top2 ? ~q_hi[3] : ~q_hi[1];
      nib_idx   = ~nib_lz;
      clz32     = {nib_lz, nlz[{nib_idx, 1'b0} +: 2]};
    end
  endfunction

  // Control registers
  reg [1:0]  state_r;
  reg [2:0]  funct3_r;
  reg [3:0]  cnt_r;        // 0..15 -> 1..16 radix-4 divider iterations
  reg        q_neg_r;
  reg        r_neg_r;
  reg [31:0] result_r;

  // Multiplier Stage-1 -> Stage-2 pipeline registers
  reg [31:0] p00_r;
  reg [31:0] p01_r;
  reg [31:0] p10_r;
  reg [31:0] p11_r;
  reg [31:0] mul_corr_r;

  // Divider datapath registers
  reg [31:0] acc_hi_r;     // partial remainder
  reg [31:0] acc_lo_r;     // shifted dividend / quotient
  reg [31:0] operand_r;    // |divisor|
  reg [33:0] op_b_x3_r;    // 3 * |divisor| for radix-4 parallel compare-subtract

  // =========================================================================
  // Cycle 1 (ST_IDLE) Combinational Logic
  // =========================================================================
  wire is_div_in = funct3[2];

  // --- Multiplier Stage 1: 4x 16x16 unsigned partial products + sign correction ---
  wire [15:0] a_lo = op_a[15:0];
  wire [15:0] a_hi = op_a[31:16];
  wire [15:0] b_lo = op_b[15:0];
  wire [15:0] b_hi = op_b[31:16];

  wire [31:0] pp00 = a_lo * b_lo;
  wire [31:0] pp01 = a_lo * b_hi;
  wire [31:0] pp10 = a_hi * b_lo;
  wire [31:0] pp11 = a_hi * b_hi;

  wire mul_sgn_a = (funct3 == 3'b001) || (funct3 == 3'b010);
  wire mul_sgn_b = (funct3 == 3'b001);
  wire mul_a_neg = mul_sgn_a && op_a[31];
  wire mul_b_neg = mul_sgn_b && op_b[31];

  wire [31:0] mul_corr_in = (mul_a_neg ? ~op_b : 32'd0) +
                            (mul_b_neg ? ~op_a : 32'd0) +
                            {30'd0, mul_a_neg & mul_b_neg, mul_a_neg ^ mul_b_neg};

  wire mul_zero_in = (op_a == 32'd0) || (op_b == 32'd0);

  // --- Divider Stage 1: Early-out detect + CLZ32 radix-4 pre-alignment ---
  wire        div_sgn_in  = !funct3[0];
  wire        div_a_neg   = div_sgn_in && op_a[31];
  wire        div_b_neg   = div_sgn_in && op_b[31];
  wire [31:0] neg_op_a    = ~op_a + 32'd1;
  wire [31:0] div_a_abs   = div_a_neg ? neg_op_a : op_a;
  wire [31:0] div_b_abs   = div_b_neg ? (~op_b + 32'd1) : op_b;
  wire [33:0] div_b_x3    = {2'd0, div_b_abs} + {1'd0, div_b_abs, 1'b0};

  wire div_by_zero = (op_b == 32'd0);
  wire div_ovf     = div_sgn_in && (op_a == 32'h8000_0000) && (op_b == 32'hFFFF_FFFF);
  wire div_by_one  = (div_b_abs == 32'd1);
  wire div_a_lt_b  = (div_a_abs < div_b_abs);

  wire [4:0]  lz_a          = clz32(div_a_abs[31:1]);
  wire [4:0]  lz_b          = clz32(div_b_abs[31:1]);
  // (lz_b - lz_a) >> 1 = iters - 1 in 0..15; skip_even = 30 - 2*(iters-1) = {~iters_m1, 1'b0}
  wire        div_b0_borrow = ~lz_b[0] & lz_a[0];
  wire [3:0]  div_iters_m1  = lz_b[4:1] - lz_a[4:1] - {3'd0, div_b0_borrow};
  wire [4:0]  div_skip_even = {~div_iters_m1, 1'b0};
  wire [63:0] div_aligned   = {32'd0, div_a_abs} << div_skip_even;

  // =========================================================================
  // Cycle 2 (ST_MUL2) Combinational Logic: 48-bit 4:2 CSA + 48-bit CPA
  // =========================================================================
  wire [47:0] mul_t0 = {p11_r, p00_r[31:16]};
  wire [47:0] mul_t1 = {16'd0, p01_r};
  wire [47:0] mul_t2 = {16'd0, p10_r};
  wire [47:0] mul_t3 = {mul_corr_r, 16'd0};

  wire [47:0] csa1_s = mul_t0 ^ mul_t1 ^ mul_t2;
  wire [47:0] csa1_c = {((mul_t0[46:0] & mul_t1[46:0]) |
                         (mul_t1[46:0] & mul_t2[46:0]) |
                         (mul_t0[46:0] & mul_t2[46:0])), 1'b0};

  wire [47:0] csa2_s = csa1_s ^ csa1_c ^ mul_t3;
  wire [47:0] csa2_c = {((csa1_s[46:0] & csa1_c[46:0]) |
                         (csa1_c[46:0] & mul_t3[46:0]) |
                         (csa1_s[46:0] & mul_t3[46:0])), 1'b0};

  wire [47:0] mul_upper48 = csa2_s + csa2_c;
  wire [31:0] mul_res_lo  = {mul_upper48[15:0], p00_r[15:0]};
  wire [31:0] mul_res_hi  = mul_upper48[47:16];
  wire [31:0] mul_res     = (funct3_r == 3'b000) ? mul_res_lo : mul_res_hi;

  // =========================================================================
  // Radix-4 (2-bit/cycle) Divider Iteration (ST_DIV) + Merged Final Sign-Fix
  // =========================================================================
  wire [33:0] div_rem_s2 = {acc_hi_r, acc_lo_r[31:30]};
  /* verilator lint_off UNUSEDSIGNAL */
  wire [34:0] div_sub1   = {1'b0, div_rem_s2} - {3'd0, operand_r};
  wire [34:0] div_sub2   = {1'b0, div_rem_s2} - {2'd0, operand_r, 1'b0};
  wire [34:0] div_sub3   = {1'b0, div_rem_s2} - {1'b0, op_b_x3_r};
  /* verilator lint_on UNUSEDSIGNAL */
  wire        div_ge1    = !div_sub1[34];
  wire        div_ge2    = !div_sub2[34];
  wire        div_ge3    = !div_sub3[34];

  reg [1:0]  div_q2;
  reg [31:0] div_rem_next;
  always @(*) begin
    if (div_ge3) begin
      div_q2       = 2'd3;
      div_rem_next = div_sub3[31:0];
    end else if (div_ge2) begin
      div_q2       = 2'd2;
      div_rem_next = div_sub2[31:0];
    end else if (div_ge1) begin
      div_q2       = 2'd1;
      div_rem_next = div_sub1[31:0];
    end else begin
      div_q2       = 2'd0;
      div_rem_next = div_rem_s2[31:0];
    end
  end
  wire [31:0] div_quo_next  = {acc_lo_r[29:0], div_q2};

  wire [31:0] div_raw_res   = funct3_r[1] ? div_rem_next : div_quo_next;
  wire        div_res_neg   = funct3_r[1] ? r_neg_r : q_neg_r;
  wire [31:0] div_final_res = div_res_neg ? (~div_raw_res + 32'd1) : div_raw_res;

  // =========================================================================
  // Outputs (100% pin & protocol compatible with rv32e_pipe_core & rv32imac_core)
  // =========================================================================
  assign active = (state_r != ST_IDLE);
  assign busy   = (state_r != ST_IDLE) && (state_r != ST_DONE);
  assign done   = (state_r == ST_DONE);
  assign result = result_r;

  always @(posedge clock) begin
    if (reset) begin
      state_r    <= ST_IDLE;
      funct3_r   <= 3'd0;
      cnt_r      <= 4'd0;
      q_neg_r    <= 1'b0;
      r_neg_r    <= 1'b0;
      result_r   <= 32'd0;
      p00_r      <= 32'd0;
      p01_r      <= 32'd0;
      p10_r      <= 32'd0;
      p11_r      <= 32'd0;
      mul_corr_r <= 32'd0;
      acc_hi_r   <= 32'd0;
      acc_lo_r   <= 32'd0;
      operand_r  <= 32'd0;
      op_b_x3_r  <= 34'd0;
    end else begin
      case (state_r)
        ST_IDLE: begin
          if (start) begin
            funct3_r <= funct3;
            if (!is_div_in) begin
              if (mul_zero_in) begin
                result_r <= 32'd0;
                state_r  <= ST_DONE;
              end else begin
                p00_r      <= pp00;
                p01_r      <= pp01;
                p10_r      <= pp10;
                p11_r      <= pp11;
                mul_corr_r <= mul_corr_in;
                state_r    <= ST_MUL2;
              end
            end else if (div_by_zero) begin
              result_r <= funct3[1] ? op_a : 32'hFFFF_FFFF;
              state_r  <= ST_DONE;
            end else if (div_ovf) begin
              result_r <= funct3[1] ? 32'd0 : 32'h8000_0000;
              state_r  <= ST_DONE;
            end else if (div_by_one) begin
              result_r <= funct3[1] ? 32'd0 : (div_b_neg ? neg_op_a : op_a);
              state_r  <= ST_DONE;
            end else if (div_a_lt_b) begin
              result_r <= funct3[1] ? op_a : 32'd0;
              state_r  <= ST_DONE;
            end else begin
              acc_hi_r  <= div_aligned[63:32];
              acc_lo_r  <= div_aligned[31:0];
              operand_r <= div_b_abs;
              op_b_x3_r <= div_b_x3;
              q_neg_r   <= div_a_neg ^ div_b_neg;
              r_neg_r   <= div_a_neg;
              cnt_r     <= div_iters_m1;
              state_r   <= ST_DIV;
            end
          end
        end

        ST_MUL2: begin
          result_r <= mul_res;
          state_r  <= ST_DONE;
        end

        ST_DIV: begin
          acc_hi_r <= div_rem_next;
          acc_lo_r <= div_quo_next;
          if (cnt_r == 4'd0) begin
            result_r <= div_final_res;
            state_r  <= ST_DONE;
          end else begin
            cnt_r <= cnt_r - 4'd1;
          end
        end

        ST_DONE: begin
          if (ack) begin
            state_r <= ST_IDLE;
          end
        end

        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule

// Parameterized Direct-Mapped / 2-Way Set-Associative ICache (NUM_SETS x NUM_WAYS x 16 B/line)
// with AXI4 INCR4 refill, 1-bit per-set LRU (NUM_WAYS=2), SYNC_READ=0/1, optional Flash XIP
// caching (CACHE_FLASH_EN=1), tight 128MB PMEM window, and RRESP error propagation.
module ysyx_26070001_icache #(
  parameter integer NUM_SETS       = 64,
  parameter integer NUM_WAYS       = 2,
  parameter integer SYNC_READ      = 0,
  parameter integer CACHE_FLASH_EN = 0
) (
  input         clock,
  input         reset,

  // CPU IFU interface
  input         req_valid,
  input  [31:0] req_addr,
  input         fence_i,
  output        resp_valid,
  output [31:0] resp_rdata,
  output        resp_err,

  // AXI4 Read-only Master interface (all outputs registered)
  input         io_axi_arready,
  output        io_axi_arvalid,
  output [31:0] io_axi_araddr,
  output [3:0]  io_axi_arid,
  output [7:0]  io_axi_arlen,
  output [2:0]  io_axi_arsize,
  output [1:0]  io_axi_arburst,

  output        io_axi_rready,
  input         io_axi_rvalid,
  input  [1:0]  io_axi_rresp,
  input  [31:0] io_axi_rdata,
  input         io_axi_rlast,
  input  [3:0]  io_axi_rid,

  // Performance counters & debug
  output [63:0] perf_ic_hits,
  output [63:0] perf_ic_misses,
  output        dbg_axi_err
);
  localparam integer IDX_BITS    = $clog2(NUM_SETS);
  localparam integer TAG_BITS    = 32 - 4 - IDX_BITS;
  localparam integer TOTAL_WORDS = NUM_SETS * 4;

  /* verilator lint_off UNUSEDSIGNAL */
  wire [3:0] unused_rid     = io_axi_rid;
  wire [1:0] unused_addr_lo = req_addr[1:0];
  /* verilator lint_on UNUSEDSIGNAL */

  localparam [2:0] ST_IDLE    = 3'd0;
  localparam [2:0] ST_TAG_CMP = 3'd1;
  localparam [2:0] ST_AR      = 3'd2;
  localparam [2:0] ST_R       = 3'd3;
  localparam [2:0] ST_RESP    = 3'd4;

  // Way 0 arrays (always instantiated)
  reg                valid_w0_r [0:NUM_SETS-1];
  reg [TAG_BITS-1:0] tag_w0_r   [0:NUM_SETS-1];
  reg [31:0]         data_w0_r  [0:TOTAL_WORDS-1];

  // Way 0 registered read buffers (used when SYNC_READ != 0)
  reg                rd_valid_w0_r;
  reg [TAG_BITS-1:0] rd_tag_w0_r;
  reg [31:0]         rd_data_w0_r;

  // Way 1 + LRU read wires (driven by generate block below)
  wire                w1_req_valid;
  wire [TAG_BITS-1:0] w1_req_tag;
  wire [31:0]         w1_req_data;
  wire                lru_req;
  wire                rd_valid_w1;
  wire [TAG_BITS-1:0] rd_tag_w1;
  wire [31:0]         rd_data_w1;
  wire                rd_lru;

  reg [2:0]  state_r;
  reg [31:0] miss_addr_r;
  reg        miss_cacheable_r;
  reg        fill_way_r;
  reg        fence_seen_r;
  reg        refill_err_r;
  reg [1:0]  beat_cnt_r;
  reg [31:0] resp_data_r;

  // Registered AXI4 outputs
  reg        arvalid_r;
  reg [31:0] araddr_r;
  reg [7:0]  arlen_r;
  reg        rready_r;

  reg [63:0] hits_r;
  reg [63:0] misses_r;
  reg        axi_err_r;

  integer i;

  wire [IDX_BITS-1:0] req_idx  = req_addr[3+IDX_BITS:4];
  wire [TAG_BITS-1:0] req_tag  = req_addr[31:4+IDX_BITS];
  wire [1:0]          req_word = req_addr[3:2];

  wire req_is_pmem   = (req_addr[31:27] == 5'b10000);
  wire req_is_flash  = (CACHE_FLASH_EN != 0) && (req_addr[31:28] == 4'h3);
  wire req_cacheable = req_is_pmem || req_is_flash;

  wire [IDX_BITS-1:0] miss_idx  = miss_addr_r[3+IDX_BITS:4];
  wire [TAG_BITS-1:0] miss_tag  = miss_addr_r[31:4+IDX_BITS];
  wire [1:0]          miss_word = miss_addr_r[3:2];

  // Combinational fast hit (SYNC_READ == 0)
  wire comb_lookup = (SYNC_READ == 0) && (state_r == ST_IDLE) && req_valid && !fence_i && req_cacheable;
  wire comb_hit_w0 = comb_lookup && valid_w0_r[req_idx] && (tag_w0_r[req_idx] == req_tag);
  wire comb_hit_w1 = (NUM_WAYS == 2) && comb_lookup && w1_req_valid && (w1_req_tag == req_tag);
  wire comb_hit    = comb_hit_w0 || comb_hit_w1;

  // Registered tag-compare hit (SYNC_READ != 0)
  wire sync_match  = (SYNC_READ != 0) && (state_r == ST_TAG_CMP) && req_valid &&
                     !fence_i && !fence_seen_r && (req_addr == miss_addr_r);
  wire sync_hit_w0 = sync_match && rd_valid_w0_r && (rd_tag_w0_r == miss_tag);
  wire sync_hit_w1 = (NUM_WAYS == 2) && sync_match && rd_valid_w1 && (rd_tag_w1 == miss_tag);
  wire sync_hit    = sync_hit_w0 || sync_hit_w1;

  // Victim / refill way selection: prefer invalid way first, else LRU
  wire comb_fill_way = (NUM_WAYS == 2) ?
                       (!valid_w0_r[req_idx] ? 1'b0 : (!w1_req_valid ? 1'b1 : lru_req)) : 1'b0;
  wire sync_fill_way = (NUM_WAYS == 2) ?
                       (!rd_valid_w0_r ? 1'b0 : (!rd_valid_w1 ? 1'b1 : rd_lru)) : 1'b0;

  wire resp_match = (state_r == ST_RESP) && req_valid && !fence_i && !fence_seen_r &&
                    (req_addr == miss_addr_r);

  assign resp_valid = comb_hit || sync_hit || resp_match;
  assign resp_rdata = comb_hit_w0 ? data_w0_r[{req_idx, req_word}] :
                      comb_hit_w1 ? w1_req_data :
                      sync_hit_w0 ? rd_data_w0_r :
                      sync_hit_w1 ? rd_data_w1 : resp_data_r;
  assign resp_err   = resp_match && refill_err_r;

  assign io_axi_arvalid = arvalid_r;
  assign io_axi_araddr  = araddr_r;
  assign io_axi_arid    = 4'd0;
  assign io_axi_arlen   = arlen_r;
  assign io_axi_arsize  = 3'b010;
  assign io_axi_arburst = 2'b01;
  assign io_axi_rready  = rready_r;

  assign perf_ic_hits   = hits_r;
  assign perf_ic_misses = misses_r;
  assign dbg_axi_err    = axi_err_r;

  // =========================================================================
  // Way 1 Storage + 1-Bit Per-Set LRU (only instantiated when NUM_WAYS == 2)
  // =========================================================================
  generate
    if (NUM_WAYS == 2) begin : gen_way1
      reg                valid_w1_r [0:NUM_SETS-1];
      reg [TAG_BITS-1:0] tag_w1_r   [0:NUM_SETS-1];
      reg [31:0]         data_w1_r  [0:TOTAL_WORDS-1];
      reg                lru_r      [0:NUM_SETS-1];

      reg                rd_valid_w1_r;
      reg [TAG_BITS-1:0] rd_tag_w1_r;
      reg [31:0]         rd_data_w1_r;
      reg                rd_lru_r;

      integer j;

      assign w1_req_valid = valid_w1_r[req_idx];
      assign w1_req_tag   = tag_w1_r[req_idx];
      assign w1_req_data  = data_w1_r[{req_idx, req_word}];
      assign lru_req      = lru_r[req_idx];

      assign rd_valid_w1  = rd_valid_w1_r;
      assign rd_tag_w1    = rd_tag_w1_r;
      assign rd_data_w1   = rd_data_w1_r;
      assign rd_lru       = rd_lru_r;

      always @(posedge clock) begin
        if (reset) begin
          for (j = 0; j < NUM_SETS; j = j + 1) begin
            valid_w1_r[j] <= 1'b0;
            tag_w1_r[j]   <= {TAG_BITS{1'b0}};
            lru_r[j]      <= 1'b0;
          end
          rd_valid_w1_r <= 1'b0;
          rd_tag_w1_r   <= {TAG_BITS{1'b0}};
          rd_data_w1_r  <= 32'd0;
          rd_lru_r      <= 1'b0;
        end else begin
          if (fence_i) begin
            for (j = 0; j < NUM_SETS; j = j + 1) begin
              valid_w1_r[j] <= 1'b0;
              lru_r[j]      <= 1'b0;
            end
          end

          case (state_r)
            ST_IDLE: begin
              if (req_valid && !fence_i) begin
                if (SYNC_READ == 0) begin
                  if (comb_hit) begin
                    lru_r[req_idx] <= comb_hit_w0 ? 1'b1 : 1'b0;
                  end else if (req_cacheable && comb_fill_way) begin
                    valid_w1_r[req_idx] <= 1'b0;
                  end
                end else if (req_cacheable) begin
                  rd_valid_w1_r <= valid_w1_r[req_idx];
                  rd_tag_w1_r   <= tag_w1_r[req_idx];
                  rd_data_w1_r  <= data_w1_r[{req_idx, req_word}];
                  rd_lru_r      <= lru_r[req_idx];
                end
              end
            end

            ST_TAG_CMP: begin
              if (sync_match) begin
                if (sync_hit) begin
                  lru_r[miss_idx] <= sync_hit_w0 ? 1'b1 : 1'b0;
                end else if (sync_fill_way) begin
                  valid_w1_r[miss_idx] <= 1'b0;
                end
              end
            end

            ST_R: begin
              if (io_axi_rvalid && rready_r) begin
                if (miss_cacheable_r && fill_way_r) begin
                  data_w1_r[{miss_idx, beat_cnt_r}] <= io_axi_rdata;
                end
                if (io_axi_rlast && miss_cacheable_r && !fence_seen_r && !fence_i &&
                    !refill_err_r && (io_axi_rresp == 2'b00)) begin
                  if (fill_way_r) begin
                    valid_w1_r[miss_idx] <= 1'b1;
                    tag_w1_r[miss_idx]   <= miss_tag;
                  end
                  lru_r[miss_idx] <= ~fill_way_r;
                end
              end
            end

            default: ;
          endcase
        end
      end
    end else begin : gen_way1_off
      assign w1_req_valid = 1'b0;
      assign w1_req_tag   = {TAG_BITS{1'b0}};
      assign w1_req_data  = 32'd0;
      assign lru_req      = 1'b0;
      assign rd_valid_w1  = 1'b0;
      assign rd_tag_w1    = {TAG_BITS{1'b0}};
      assign rd_data_w1   = 32'd0;
      assign rd_lru       = 1'b0;
    end
  endgenerate

  // =========================================================================
  // Main ICache FSM & Way 0 Storage
  // =========================================================================
  always @(posedge clock) begin
    if (reset) begin
      for (i = 0; i < NUM_SETS; i = i + 1) begin
        valid_w0_r[i] <= 1'b0;
        tag_w0_r[i]   <= {TAG_BITS{1'b0}};
      end
      rd_valid_w0_r    <= 1'b0;
      rd_tag_w0_r      <= {TAG_BITS{1'b0}};
      rd_data_w0_r     <= 32'd0;
      state_r          <= ST_IDLE;
      miss_addr_r      <= 32'd0;
      miss_cacheable_r <= 1'b0;
      fill_way_r       <= 1'b0;
      fence_seen_r     <= 1'b0;
      refill_err_r     <= 1'b0;
      beat_cnt_r       <= 2'd0;
      resp_data_r      <= 32'd0;
      arvalid_r        <= 1'b0;
      araddr_r         <= 32'd0;
      arlen_r          <= 8'd0;
      rready_r         <= 1'b0;
      hits_r           <= 64'd0;
      misses_r         <= 64'd0;
      axi_err_r        <= 1'b0;
    end else begin
      if (fence_i) begin
        for (i = 0; i < NUM_SETS; i = i + 1) begin
          valid_w0_r[i] <= 1'b0;
        end
        if (state_r != ST_IDLE) begin
          fence_seen_r <= 1'b1;
        end
      end

      case (state_r)
        ST_IDLE: begin
          arvalid_r    <= 1'b0;
          rready_r     <= 1'b0;
          fence_seen_r <= 1'b0;
          if (req_valid && !fence_i) begin
            if (SYNC_READ == 0) begin
              if (comb_hit) begin
                hits_r <= hits_r + 64'd1;
              end else begin
                misses_r         <= misses_r + 64'd1;
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= req_cacheable;
                fill_way_r       <= comb_fill_way;
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                beat_cnt_r       <= 2'd0;
                if (req_cacheable && !comb_fill_way) begin
                  valid_w0_r[req_idx] <= 1'b0;
                end
                arvalid_r        <= 1'b1;
                araddr_r         <= req_cacheable ? {req_addr[31:4], 4'b0000} : {req_addr[31:2], 2'b00};
                arlen_r          <= req_cacheable ? 8'd3 : 8'd0;
                state_r          <= ST_AR;
              end
            end else begin
              if (req_cacheable) begin
                rd_valid_w0_r    <= valid_w0_r[req_idx];
                rd_tag_w0_r      <= tag_w0_r[req_idx];
                rd_data_w0_r     <= data_w0_r[{req_idx, req_word}];
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= 1'b1;
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                state_r          <= ST_TAG_CMP;
              end else begin
                misses_r         <= misses_r + 64'd1;
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= 1'b0;
                fill_way_r       <= 1'b0;
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                beat_cnt_r       <= 2'd0;
                arvalid_r        <= 1'b1;
                araddr_r         <= {req_addr[31:2], 2'b00};
                arlen_r          <= 8'd0;
                state_r          <= ST_AR;
              end
            end
          end
        end

        ST_TAG_CMP: begin
          if (!sync_match) begin
            // Request was flushed/changed/fenced before tag compare completed
            state_r <= ST_IDLE;
          end else if (sync_hit) begin
            hits_r  <= hits_r + 64'd1;
            state_r <= ST_IDLE;
          end else begin
            misses_r     <= misses_r + 64'd1;
            fill_way_r   <= sync_fill_way;
            refill_err_r <= 1'b0;
            beat_cnt_r   <= 2'd0;
            if (!sync_fill_way) begin
              valid_w0_r[miss_idx] <= 1'b0;
            end
            arvalid_r    <= 1'b1;
            araddr_r     <= {miss_addr_r[31:4], 4'b0000};
            arlen_r      <= 8'd3;
            state_r      <= ST_AR;
          end
        end

        ST_AR: begin
          if (arvalid_r && io_axi_arready) begin
            arvalid_r <= 1'b0;
            rready_r  <= 1'b1;
            state_r   <= ST_R;
          end
        end

        ST_R: begin
          if (io_axi_rvalid && rready_r) begin
            if (io_axi_rresp != 2'b00) begin
              axi_err_r    <= 1'b1;
              refill_err_r <= 1'b1;
            end
            if (miss_cacheable_r) begin
              if (!fill_way_r) begin
                data_w0_r[{miss_idx, beat_cnt_r}] <= io_axi_rdata;
              end
              if (beat_cnt_r == miss_word) begin
                resp_data_r <= io_axi_rdata;
              end
            end else begin
              resp_data_r <= io_axi_rdata;
            end

            if (io_axi_rlast) begin
              rready_r <= 1'b0;
              if (miss_cacheable_r && !fence_seen_r && !fence_i && !refill_err_r && (io_axi_rresp == 2'b00)) begin
                if (!fill_way_r) begin
                  valid_w0_r[miss_idx] <= 1'b1;
                  tag_w0_r[miss_idx]   <= miss_tag;
                end
              end
              state_r <= ST_RESP;
            end else begin
              beat_cnt_r <= beat_cnt_r + 2'd1;
            end
          end
        end

        ST_RESP: begin
          state_r <= ST_IDLE;
        end

        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule

// Parameterized Direct-Mapped / 2-Way Set-Associative Write-Back DCache
// (NUM_SETS x NUM_WAYS x 4 words = 16 B/line)
// Features:
// - Parameterized NUM_SETS (default 64) & NUM_WAYS (default 2 => 2KB 2-way; 1 => direct-mapped)
// - 1-bit per-set LRU replacement (invalid-way-first on miss, LRU update on hit & refill)
// - SYNC_READ=0 (1-cycle combinational hit) or SYNC_READ=1 (registered SRAM-style read)
// - 1-line Non-Blocking Write Buffer: evicts dirty victim from chosen way into WB buffer and
//   immediately issues AR/R refill concurrently with background AW/W/B drain; drains on
//   WB-full, addr-match, MMIO write, and fence.i (sweeping BOTH ways cleanly)
// - Tight 128MB PMEM cacheability checked on BOTH low and high words for unaligned accesses
// - Aborts high-word sub-step on low-word refill/bus error; preserves dirty bit on failed writeback
module ysyx_26070001_dcache #(
  parameter integer NUM_SETS  = 64,
  parameter integer NUM_WAYS  = 2,
  parameter integer SYNC_READ = 0
) (
  input         clock,
  input         reset,

  // CPU LSU interface
  input         req_valid,
  input  [31:0] req_addr,
  input  [1:0]  req_size,   // 0=1B, 1=2B, 2=4B
  input         req_wen,
  input  [31:0] req_wdata,  // right-aligned store data
  input  [3:0]  req_wmask,  // right-aligned store mask
  output        resp_valid,
  output [31:0] resp_rdata, // right-aligned load data

  // Flush interface (for fence.i)
  input         flush_req,
  output        flush_done,

  // AXI4 Master interface (all outputs registered)
  input         io_axi_awready,
  output        io_axi_awvalid,
  output [31:0] io_axi_awaddr,
  output [3:0]  io_axi_awid,
  output [7:0]  io_axi_awlen,
  output [2:0]  io_axi_awsize,
  output [1:0]  io_axi_awburst,

  input         io_axi_wready,
  output        io_axi_wvalid,
  output [31:0] io_axi_wdata,
  output [3:0]  io_axi_wstrb,
  output        io_axi_wlast,

  output        io_axi_bready,
  input         io_axi_bvalid,
  input  [1:0]  io_axi_bresp,
  input  [3:0]  io_axi_bid,

  input         io_axi_arready,
  output        io_axi_arvalid,
  output [31:0] io_axi_araddr,
  output [3:0]  io_axi_arid,
  output [7:0]  io_axi_arlen,
  output [2:0]  io_axi_arsize,
  output [1:0]  io_axi_arburst,

  output        io_axi_rready,
  input         io_axi_rvalid,
  input  [1:0]  io_axi_rresp,
  input  [31:0] io_axi_rdata,
  input         io_axi_rlast,
  input  [3:0]  io_axi_rid,

  // Performance counters & debug
  output [63:0] perf_dc_hits,
  output [63:0] perf_dc_misses,
  output        dbg_mmio_access,
  output        dbg_axi_err
);
  localparam integer IDX_BITS    = $clog2(NUM_SETS);
  localparam integer TAG_BITS    = 32 - 4 - IDX_BITS;
  localparam integer TOTAL_WORDS = NUM_SETS * 4;
  localparam [IDX_BITS-1:0] LAST_SET = {IDX_BITS{1'b1}};
  localparam [IDX_BITS-1:0] IDX_ONE  = {{(IDX_BITS-1){1'b0}}, 1'b1};

  /* verilator lint_off UNUSEDSIGNAL */
  wire [3:0] unused_ids = io_axi_bid | io_axi_rid;
  /* verilator lint_on UNUSEDSIGNAL */

  // Main FSM states
  localparam [3:0] ST_IDLE          = 4'd0;
  localparam [3:0] ST_TAG_CMP       = 4'd1;
  localparam [3:0] ST_WAIT_WB       = 4'd2;
  localparam [3:0] ST_EVICT_RD      = 4'd3;
  localparam [3:0] ST_REFILL_AR     = 4'd4;
  localparam [3:0] ST_REFILL_R      = 4'd5;
  localparam [3:0] ST_FINISH        = 4'd6;
  localparam [3:0] ST_UNALIGN_RD    = 4'd7;
  localparam [3:0] ST_UNALIGN_CHECK = 4'd8;
  localparam [3:0] ST_MMIO_AR       = 4'd9;
  localparam [3:0] ST_MMIO_R        = 4'd10;
  localparam [3:0] ST_MMIO_AW       = 4'd11;
  localparam [3:0] ST_MMIO_B        = 4'd12;
  localparam [3:0] ST_RESP          = 4'd13;
  localparam [3:0] ST_FLUSH_SCAN    = 4'd14;

  // Background Write-Buffer FSM states
  localparam [1:0] WBS_IDLE = 2'd0;
  localparam [1:0] WBS_AW   = 2'd1;
  localparam [1:0] WBS_B    = 2'd2;

  // Way 0 arrays (always instantiated)
  reg                valid_w0_r [0:NUM_SETS-1];
  reg                dirty_w0_r [0:NUM_SETS-1];
  reg [TAG_BITS-1:0] tag_w0_r   [0:NUM_SETS-1];
  reg [31:0]         data_w0_r  [0:TOTAL_WORDS-1];

  // Way 0 registered read buffers (used when SYNC_READ != 0)
  reg                rd_valid_w0_r;
  reg                rd_dirty_w0_r;
  reg [TAG_BITS-1:0] rd_tag_w0_r;
  reg [31:0]         rd_data_w0_r;
  reg [31:0]         evict_rd_data_r;

  // Way 1 + LRU read wires (driven by generate block below)
  wire                w1_req_valid;
  wire                w1_req_dirty;
  wire [TAG_BITS-1:0] w1_req_tag;
  wire [31:0]         w1_req_data;
  wire [31:0]         w1_req_line0;
  wire [31:0]         w1_req_line1;
  wire [31:0]         w1_req_line2;
  wire [31:0]         w1_req_line3;
  wire                lru_req;

  wire                w1_cur_valid;
  wire                w1_cur_dirty;
  wire [TAG_BITS-1:0] w1_cur_tag;
  wire [31:0]         w1_cur_data;
  wire [31:0]         w1_cur_line0;
  wire [31:0]         w1_cur_line1;
  wire [31:0]         w1_cur_line2;
  wire [31:0]         w1_cur_line3;
  wire                lru_cur;

  wire                w1_flush_valid;
  wire                w1_flush_dirty;
  wire [TAG_BITS-1:0] w1_flush_tag;
  wire [31:0]         w1_flush_line0;
  wire [31:0]         w1_flush_line1;
  wire [31:0]         w1_flush_line2;
  wire [31:0]         w1_flush_line3;

  wire [31:0]         w1_evict_next_word;

  wire                rd_valid_w1;
  wire                rd_dirty_w1;
  wire [TAG_BITS-1:0] rd_tag_w1;
  wire [31:0]         rd_data_w1;
  wire                rd_lru;

  // Main FSM registers
  reg [3:0]  state_r;
  reg        flush_done_r;
  reg [31:0] req_addr_r;
  reg [1:0]  req_size_r;
  reg        req_wen_r;
  reg [31:0] req_wdata_r;
  reg [3:0]  req_wmask_r;
  reg        req_mmio_word_r;
  reg        wait_for_mmio_r;
  reg        wait_for_flush_r;
  reg        fill_way_r;

  // Unaligned 2-word split state
  reg        unaligned_r;
  reg        sub_step_r;     // 0 = low word, 1 = high word
  reg [29:0] cur_waddr_r;
  reg [23:0] lo_word_hi_r;

  // Flush & evict-read state
  reg [IDX_BITS-1:0] flush_idx_r;
  reg                flush_way_r;
  reg                flush_rd_wait_r;
  reg                flush_last_r;
  reg [1:0]          evict_beat_r;
  reg                evict_for_flush_r;
  reg                evict_way_r;
  reg [TAG_BITS-1:0] evict_tag_r;
  reg [IDX_BITS-1:0] evict_idx_r;

  // Refill & response state
  reg [1:0]  beat_cnt_r;
  reg        refill_err_r;
  reg [31:0] refill_word_r;
  reg [31:0] resp_data_r;
  reg        mmio_pulse_r;

  // 1-Line Non-Blocking Write Buffer state
  reg                wb_valid_r;
  reg [1:0]          wb_state_r;
  reg [27:0]         wb_line_addr_r;
  reg [31:0]         wb_data_r [0:3];
  reg [1:0]          wb_beat_r;
  reg                wb_aw_done_r;
  reg                wb_w_done_r;
  reg                wb_is_flush_r;
  reg                wb_flush_way_r;
  reg [IDX_BITS-1:0] wb_flush_idx_r;
  reg                mmio_aw_done_r;
  reg                mmio_w_done_r;

  // Registered AXI4 outputs
  reg        awvalid_r;
  reg [31:0] awaddr_r;
  reg [7:0]  awlen_r;
  reg [2:0]  awsize_r;
  reg        wvalid_r;
  reg [31:0] wdata_r;
  reg [3:0]  wstrb_r;
  reg        wlast_r;
  reg        bready_r;
  reg        arvalid_r;
  reg [31:0] araddr_r;
  reg [7:0]  arlen_r;
  reg [2:0]  arsize_r;
  reg        rready_r;

  reg [63:0] hits_r;
  reg [63:0] misses_r;
  reg        axi_err_r;

  integer i;

  // Combinational decode for incoming request
  wire [IDX_BITS-1:0] req_idx  = req_addr[3+IDX_BITS:4];
  wire [TAG_BITS-1:0] req_tag  = req_addr[31:4+IDX_BITS];
  wire [1:0]          req_word = req_addr[3:2];
  wire [1:0]          req_boff = req_addr[1:0];

  wire        req_unaligned    = (req_size == 2'b10 && req_boff != 2'b00) ||
                                 (req_size == 2'b01 && req_boff == 2'b11);
  wire        req_lo_cacheable = (req_addr[31:27] == 5'b10000);
  wire [4:0]  req_hi_top5      = req_addr[31:27] + {4'd0, &req_addr[26:2]};
  wire        req_hi_cacheable = (req_hi_top5 == 5'b10000);
  wire        req_cacheable    = req_unaligned ? (req_lo_cacheable && req_hi_cacheable) : req_lo_cacheable;
  wire        req_mmio_word    = req_unaligned || (req_size == 2'b01 && req_boff == 2'b01);

  // Combinational fast hit (SYNC_READ == 0)
  wire fast_lookup = (SYNC_READ == 0) && (state_r == ST_IDLE) && req_valid && !flush_req &&
                     req_cacheable && !req_unaligned;
  wire fast_hit_w0 = fast_lookup && valid_w0_r[req_idx] && (tag_w0_r[req_idx] == req_tag);
  wire fast_hit_w1 = (NUM_WAYS == 2) && fast_lookup && w1_req_valid && (w1_req_tag == req_tag);
  wire fast_hit    = fast_hit_w0 || fast_hit_w1;

  wire [31:0] fast_wdata_sh = req_wdata << {req_boff, 3'b000};
  wire [3:0]  fast_wmask_sh = req_wmask << req_boff;
  wire [31:0] fast_old_word = fast_hit_w1 ? w1_req_data : data_w0_r[{req_idx, req_word}];
  wire [31:0] fast_new_word = {
    fast_wmask_sh[3] ? fast_wdata_sh[31:24] : fast_old_word[31:24],
    fast_wmask_sh[2] ? fast_wdata_sh[23:16] : fast_old_word[23:16],
    fast_wmask_sh[1] ? fast_wdata_sh[15:8]  : fast_old_word[15:8],
    fast_wmask_sh[0] ? fast_wdata_sh[7:0]   : fast_old_word[7:0]
  };
  wire [31:0] fast_rdata = fast_old_word >> {req_boff, 3'b000};

  // Victim selection in ST_IDLE (SYNC_READ == 0 aligned miss)
  wire                idle_fill_way  = (NUM_WAYS == 2) ?
                                       (!valid_w0_r[req_idx] ? 1'b0 : (!w1_req_valid ? 1'b1 : lru_req)) : 1'b0;
  wire                idle_vic_valid = idle_fill_way ? w1_req_valid : valid_w0_r[req_idx];
  wire                idle_vic_dirty = idle_fill_way ? w1_req_dirty : dirty_w0_r[req_idx];
  wire [TAG_BITS-1:0] idle_vic_tag   = idle_fill_way ? w1_req_tag   : tag_w0_r[req_idx];

  // Latched-request helpers
  wire [IDX_BITS-1:0] cur_idx   = cur_waddr_r[1+IDX_BITS:2];
  wire [TAG_BITS-1:0] cur_tag   = cur_waddr_r[29:2+IDX_BITS];
  wire [1:0]          cur_word  = cur_waddr_r[1:0];
  wire [1:0]          lat_boff  = req_addr_r[1:0];

  wire                cur_valid_w0 = (SYNC_READ != 0) ? rd_valid_w0_r : valid_w0_r[cur_idx];
  wire                cur_dirty_w0 = (SYNC_READ != 0) ? rd_dirty_w0_r : dirty_w0_r[cur_idx];
  wire [TAG_BITS-1:0] cur_tag_w0   = (SYNC_READ != 0) ? rd_tag_w0_r   : tag_w0_r[cur_idx];

  wire                cur_valid_w1 = (SYNC_READ != 0) ? rd_valid_w1   : w1_cur_valid;
  wire                cur_dirty_w1 = (SYNC_READ != 0) ? rd_dirty_w1   : w1_cur_dirty;
  wire [TAG_BITS-1:0] cur_tag_w1   = (SYNC_READ != 0) ? rd_tag_w1     : w1_cur_tag;
  wire                cur_lru_v    = (SYNC_READ != 0) ? rd_lru        : lru_cur;

  wire cur_hit_w0 = cur_valid_w0 && (cur_tag_w0 == cur_tag);
  wire cur_hit_w1 = (NUM_WAYS == 2) && cur_valid_w1 && (cur_tag_w1 == cur_tag);
  wire cur_hit    = cur_hit_w0 || cur_hit_w1;

  wire                cur_fill_way  = (NUM_WAYS == 2) ?
                                      (!cur_valid_w0 ? 1'b0 : (!cur_valid_w1 ? 1'b1 : cur_lru_v)) : 1'b0;
  wire                cur_vic_valid = cur_fill_way ? cur_valid_w1 : cur_valid_w0;
  wire                cur_vic_dirty = cur_fill_way ? cur_dirty_w1 : cur_dirty_w0;
  wire [TAG_BITS-1:0] cur_vic_tag   = cur_fill_way ? cur_tag_w1   : cur_tag_w0;

  // Victim metadata for ST_WAIT_WB (uses already-latched fill_way_r)
  wire                wait_vic_valid = fill_way_r ? cur_valid_w1 : cur_valid_w0;
  wire                wait_vic_dirty = fill_way_r ? cur_dirty_w1 : cur_dirty_w0;
  wire [TAG_BITS-1:0] wait_vic_tag   = fill_way_r ? cur_tag_w1   : cur_tag_w0;

  // Flush scan helpers (sweeps way 0 sets 0..NUM_SETS-1, then way 1 sets 0..NUM_SETS-1 if NUM_WAYS==2)
  wire                flush_valid_w0 = (SYNC_READ != 0) ? rd_valid_w0_r : valid_w0_r[flush_idx_r];
  wire                flush_dirty_w0 = (SYNC_READ != 0) ? rd_dirty_w0_r : dirty_w0_r[flush_idx_r];
  wire [TAG_BITS-1:0] flush_tag_w0   = (SYNC_READ != 0) ? rd_tag_w0_r   : tag_w0_r[flush_idx_r];
  wire                flush_valid_w1 = (SYNC_READ != 0) ? rd_valid_w1   : w1_flush_valid;
  wire                flush_dirty_w1 = (SYNC_READ != 0) ? rd_dirty_w1   : w1_flush_dirty;
  wire [TAG_BITS-1:0] flush_tag_w1   = (SYNC_READ != 0) ? rd_tag_w1     : w1_flush_tag;

  wire                flush_cur_valid = flush_way_r ? flush_valid_w1 : flush_valid_w0;
  wire                flush_cur_dirty = flush_way_r ? flush_dirty_w1 : flush_dirty_w0;
  wire [TAG_BITS-1:0] flush_cur_tag   = flush_way_r ? flush_tag_w1   : flush_tag_w0;
  wire                flush_at_last   = (flush_idx_r == LAST_SET) && ((NUM_WAYS == 1) || flush_way_r);

  // Sync-mode aligned hit response in ST_TAG_CMP
  wire sync_hit_resp = (SYNC_READ != 0) && (state_r == ST_TAG_CMP) && cur_hit;

  wire [63:0] w64_shifted = {32'd0, req_wdata_r} << {lat_boff, 3'b000};
  wire [7:0]  m8_shifted  = {4'd0,  req_wmask_r} << lat_boff;
  wire [31:0] sub_wdata   = (!unaligned_r || !sub_step_r) ? w64_shifted[31:0] : w64_shifted[63:32];
  wire [3:0]  sub_wmask   = (!unaligned_r || !sub_step_r) ? m8_shifted[3:0]   : m8_shifted[7:4];

  wire [31:0] cur_data_w0  = (SYNC_READ != 0) ? rd_data_w0_r : data_w0_r[{cur_idx, cur_word}];
  wire [31:0] cur_data_w1  = (SYNC_READ != 0) ? rd_data_w1   : w1_cur_data;
  wire [31:0] cur_old_word = cur_hit_w1 ? cur_data_w1 : cur_data_w0;

  wire [31:0] cur_new_word = {
    sub_wmask[3] ? sub_wdata[31:24] : cur_old_word[31:24],
    sub_wmask[2] ? sub_wdata[23:16] : cur_old_word[23:16],
    sub_wmask[1] ? sub_wdata[15:8]  : cur_old_word[15:8],
    sub_wmask[0] ? sub_wdata[7:0]   : cur_old_word[7:0]
  };
  wire [31:0] ref_new_word = {
    sub_wmask[3] ? sub_wdata[31:24] : refill_word_r[31:24],
    sub_wmask[2] ? sub_wdata[23:16] : refill_word_r[23:16],
    sub_wmask[1] ? sub_wdata[15:8]  : refill_word_r[15:8],
    sub_wmask[0] ? sub_wdata[7:0]   : refill_word_r[7:0]
  };

  wire [31:0] sync_hit_rdata = (cur_hit_w1 ? rd_data_w1 : rd_data_w0_r) >> {lat_boff, 3'b000};

  reg [31:0] unalign_combined;
  always @(*) begin
    case (lat_boff)
      2'd1:    unalign_combined = {cur_old_word[7:0],  lo_word_hi_r};
      2'd2:    unalign_combined = {cur_old_word[15:0], lo_word_hi_r[23:8]};
      default: unalign_combined = {cur_old_word[23:0], lo_word_hi_r[23:16]};
    endcase
  end

  reg [31:0] ref_unalign_combined;
  always @(*) begin
    case (lat_boff)
      2'd1:    ref_unalign_combined = {refill_word_r[7:0],  lo_word_hi_r};
      2'd2:    ref_unalign_combined = {refill_word_r[15:0], lo_word_hi_r[23:8]};
      default: ref_unalign_combined = {refill_word_r[23:0], lo_word_hi_r[23:16]};
    endcase
  end

  reg [31:0] mmio_unalign_combined;
  always @(*) begin
    case (lat_boff)
      2'd1:    mmio_unalign_combined = {io_axi_rdata[7:0],  lo_word_hi_r};
      2'd2:    mmio_unalign_combined = {io_axi_rdata[15:0], lo_word_hi_r[23:8]};
      default: mmio_unalign_combined = {io_axi_rdata[23:0], lo_word_hi_r[23:16]};
    endcase
  end

  wire [29:0] next_hi_waddr = req_addr_r[31:2] + 30'd1;
  wire [1:0]  evict_next_beat = evict_beat_r + 2'd1;

  // WB hazard checks for current miss
  wire wb_addr_match_req = wb_valid_r && (wb_line_addr_r == req_addr[31:4]);
  wire wb_addr_match_cur = wb_valid_r && (wb_line_addr_r == cur_waddr_r[29:2]);

  // AMBA AXI4 §A3.3.1 independent AW / W handshake tracking (simultaneous AWVALID && WVALID)
  wire wbs_aw_fire       = (wb_state_r == WBS_AW) && awvalid_r && io_axi_awready;
  wire wbs_w_fire        = (wb_state_r == WBS_AW) && wvalid_r  && io_axi_wready;
  wire wbs_aw_done_next  = wb_aw_done_r || wbs_aw_fire;
  wire wbs_w_done_next   = wb_w_done_r  || (wbs_w_fire && (wb_beat_r == 2'd3));

  wire mmio_aw_fire      = (state_r == ST_MMIO_AW) && awvalid_r && io_axi_awready;
  wire mmio_w_fire       = (state_r == ST_MMIO_AW) && wvalid_r  && io_axi_wready;
  wire mmio_aw_done_next = mmio_aw_done_r || mmio_aw_fire;
  wire mmio_w_done_next  = mmio_w_done_r  || mmio_w_fire;

  assign resp_valid = fast_hit || sync_hit_resp || (state_r == ST_RESP);
  assign resp_rdata = fast_hit ? fast_rdata :
                      sync_hit_resp ? sync_hit_rdata : resp_data_r;
  assign flush_done = flush_done_r;

  assign io_axi_awvalid = awvalid_r;
  assign io_axi_awaddr  = awaddr_r;
  assign io_axi_awid    = 4'd1;
  assign io_axi_awlen   = awlen_r;
  assign io_axi_awsize  = awsize_r;
  assign io_axi_awburst = 2'b01;

  assign io_axi_wvalid  = wvalid_r;
  assign io_axi_wdata   = wdata_r;
  assign io_axi_wstrb   = wstrb_r;
  assign io_axi_wlast   = wlast_r;

  assign io_axi_bready  = bready_r;

  assign io_axi_arvalid = arvalid_r;
  assign io_axi_araddr  = araddr_r;
  assign io_axi_arid    = 4'd1;
  assign io_axi_arlen   = arlen_r;
  assign io_axi_arsize  = arsize_r;
  assign io_axi_arburst = 2'b01;

  assign io_axi_rready  = rready_r;

  assign perf_dc_hits    = hits_r;
  assign perf_dc_misses  = misses_r;
  assign dbg_mmio_access = mmio_pulse_r;
  assign dbg_axi_err     = axi_err_r;

  // =========================================================================
  // Way 1 Storage + 1-Bit Per-Set LRU (only instantiated when NUM_WAYS == 2)
  // =========================================================================
  generate
    if (NUM_WAYS == 2) begin : gen_way1
      reg                valid_w1_r [0:NUM_SETS-1];
      reg                dirty_w1_r [0:NUM_SETS-1];
      reg [TAG_BITS-1:0] tag_w1_r   [0:NUM_SETS-1];
      reg [31:0]         data_w1_r  [0:TOTAL_WORDS-1];
      reg                lru_r      [0:NUM_SETS-1];

      reg                rd_valid_w1_r;
      reg                rd_dirty_w1_r;
      reg [TAG_BITS-1:0] rd_tag_w1_r;
      reg [31:0]         rd_data_w1_r;
      reg                rd_lru_r;

      integer j;

      assign w1_req_valid       = valid_w1_r[req_idx];
      assign w1_req_dirty       = dirty_w1_r[req_idx];
      assign w1_req_tag         = tag_w1_r[req_idx];
      assign w1_req_data        = data_w1_r[{req_idx, req_word}];
      assign w1_req_line0       = data_w1_r[{req_idx, 2'd0}];
      assign w1_req_line1       = data_w1_r[{req_idx, 2'd1}];
      assign w1_req_line2       = data_w1_r[{req_idx, 2'd2}];
      assign w1_req_line3       = data_w1_r[{req_idx, 2'd3}];
      assign lru_req            = lru_r[req_idx];

      assign w1_cur_valid       = valid_w1_r[cur_idx];
      assign w1_cur_dirty       = dirty_w1_r[cur_idx];
      assign w1_cur_tag         = tag_w1_r[cur_idx];
      assign w1_cur_data        = data_w1_r[{cur_idx, cur_word}];
      assign w1_cur_line0       = data_w1_r[{cur_idx, 2'd0}];
      assign w1_cur_line1       = data_w1_r[{cur_idx, 2'd1}];
      assign w1_cur_line2       = data_w1_r[{cur_idx, 2'd2}];
      assign w1_cur_line3       = data_w1_r[{cur_idx, 2'd3}];
      assign lru_cur            = lru_r[cur_idx];

      assign w1_flush_valid     = valid_w1_r[flush_idx_r];
      assign w1_flush_dirty     = dirty_w1_r[flush_idx_r];
      assign w1_flush_tag       = tag_w1_r[flush_idx_r];
      assign w1_flush_line0     = data_w1_r[{flush_idx_r, 2'd0}];
      assign w1_flush_line1     = data_w1_r[{flush_idx_r, 2'd1}];
      assign w1_flush_line2     = data_w1_r[{flush_idx_r, 2'd2}];
      assign w1_flush_line3     = data_w1_r[{flush_idx_r, 2'd3}];

      assign w1_evict_next_word = data_w1_r[{evict_idx_r, evict_next_beat}];

      assign rd_valid_w1        = rd_valid_w1_r;
      assign rd_dirty_w1        = rd_dirty_w1_r;
      assign rd_tag_w1          = rd_tag_w1_r;
      assign rd_data_w1         = rd_data_w1_r;
      assign rd_lru             = rd_lru_r;

      always @(posedge clock) begin
        if (reset) begin
          for (j = 0; j < NUM_SETS; j = j + 1) begin
            valid_w1_r[j] <= 1'b0;
            dirty_w1_r[j] <= 1'b0;
            tag_w1_r[j]   <= {TAG_BITS{1'b0}};
            lru_r[j]      <= 1'b0;
          end
          rd_valid_w1_r <= 1'b0;
          rd_dirty_w1_r <= 1'b0;
          rd_tag_w1_r   <= {TAG_BITS{1'b0}};
          rd_data_w1_r  <= 32'd0;
          rd_lru_r      <= 1'b0;
        end else begin
          // Background Write-Buffer B-channel completion for way 1 flush
          if (wb_state_r == WBS_B && io_axi_bvalid && bready_r &&
              (io_axi_bresp == 2'b00) && wb_is_flush_r && wb_flush_way_r) begin
            dirty_w1_r[wb_flush_idx_r] <= 1'b0;
          end

          case (state_r)
            ST_IDLE: begin
              if (!(flush_req && !flush_done_r) && req_valid && !flush_req) begin
                if (fast_hit) begin
                  lru_r[req_idx] <= fast_hit_w0 ? 1'b1 : 1'b0;
                  if (fast_hit_w1 && req_wen) begin
                    data_w1_r[{req_idx, req_word}] <= fast_new_word;
                    dirty_w1_r[req_idx]            <= 1'b1;
                  end
                end else if (req_cacheable && req_unaligned) begin
                  if (SYNC_READ != 0) begin
                    rd_valid_w1_r <= valid_w1_r[req_idx];
                    rd_dirty_w1_r <= dirty_w1_r[req_idx];
                    rd_tag_w1_r   <= tag_w1_r[req_idx];
                    rd_data_w1_r  <= data_w1_r[{req_idx, req_word}];
                    rd_lru_r      <= lru_r[req_idx];
                  end
                end else if (req_cacheable) begin
                  if (SYNC_READ != 0) begin
                    rd_valid_w1_r <= valid_w1_r[req_idx];
                    rd_dirty_w1_r <= dirty_w1_r[req_idx];
                    rd_tag_w1_r   <= tag_w1_r[req_idx];
                    rd_data_w1_r  <= data_w1_r[{req_idx, req_word}];
                    rd_lru_r      <= lru_r[req_idx];
                  end else begin
                    if (!(wb_addr_match_req || (idle_vic_valid && idle_vic_dirty && wb_valid_r)) &&
                        idle_vic_valid && idle_vic_dirty && idle_fill_way) begin
                      valid_w1_r[req_idx] <= 1'b0;
                      dirty_w1_r[req_idx] <= 1'b0;
                    end
                  end
                end
              end
            end

            ST_TAG_CMP: begin
              if (cur_hit) begin
                lru_r[cur_idx] <= cur_hit_w0 ? 1'b1 : 1'b0;
                if (cur_hit_w1 && req_wen_r) begin
                  data_w1_r[{cur_idx, cur_word}] <= cur_new_word;
                  dirty_w1_r[cur_idx]            <= 1'b1;
                end
              end
            end

            ST_WAIT_WB: begin
              if (!wb_valid_r && !wait_for_flush_r && !wait_for_mmio_r &&
                  (SYNC_READ == 0) && wait_vic_valid && wait_vic_dirty && fill_way_r) begin
                valid_w1_r[cur_idx] <= 1'b0;
                dirty_w1_r[cur_idx] <= 1'b0;
              end
            end

            ST_EVICT_RD: begin
              if ((evict_beat_r == 2'd3) && !evict_for_flush_r && evict_way_r) begin
                valid_w1_r[evict_idx_r] <= 1'b0;
                dirty_w1_r[evict_idx_r] <= 1'b0;
              end
            end

            ST_UNALIGN_RD: begin
              rd_valid_w1_r <= valid_w1_r[cur_idx];
              rd_dirty_w1_r <= dirty_w1_r[cur_idx];
              rd_tag_w1_r   <= tag_w1_r[cur_idx];
              rd_data_w1_r  <= data_w1_r[{cur_idx, cur_word}];
              rd_lru_r      <= lru_r[cur_idx];
            end

            ST_UNALIGN_CHECK: begin
              if (cur_hit) begin
                lru_r[cur_idx] <= cur_hit_w0 ? 1'b1 : 1'b0;
                if (cur_hit_w1 && req_wen_r) begin
                  data_w1_r[{cur_idx, cur_word}] <= cur_new_word;
                  dirty_w1_r[cur_idx]            <= 1'b1;
                end
              end else begin
                if (!(wb_addr_match_cur || (cur_vic_valid && cur_vic_dirty && wb_valid_r)) &&
                    cur_vic_valid && cur_vic_dirty && (SYNC_READ == 0) && cur_fill_way) begin
                  valid_w1_r[cur_idx] <= 1'b0;
                  dirty_w1_r[cur_idx] <= 1'b0;
                end
              end
            end

            ST_REFILL_R: begin
              if (io_axi_rvalid && rready_r) begin
                if (fill_way_r) begin
                  data_w1_r[{cur_idx, beat_cnt_r}] <= io_axi_rdata;
                end
                if (io_axi_rlast) begin
                  if (!refill_err_r && (io_axi_rresp == 2'b00)) begin
                    if (fill_way_r) begin
                      valid_w1_r[cur_idx] <= 1'b1;
                      dirty_w1_r[cur_idx] <= 1'b0;
                      tag_w1_r[cur_idx]   <= cur_tag;
                    end
                    lru_r[cur_idx] <= ~fill_way_r;
                  end else if (fill_way_r) begin
                    valid_w1_r[cur_idx] <= 1'b0;
                    dirty_w1_r[cur_idx] <= 1'b0;
                  end
                end
              end
            end

            ST_FINISH: begin
              if (!refill_err_r && req_wen_r && fill_way_r) begin
                data_w1_r[{cur_idx, cur_word}] <= ref_new_word;
                dirty_w1_r[cur_idx]            <= 1'b1;
              end
            end

            ST_FLUSH_SCAN: begin
              if (!wb_valid_r && !flush_last_r && (SYNC_READ != 0) && !flush_rd_wait_r) begin
                rd_valid_w1_r <= valid_w1_r[flush_idx_r];
                rd_dirty_w1_r <= dirty_w1_r[flush_idx_r];
                rd_tag_w1_r   <= tag_w1_r[flush_idx_r];
              end
            end

            default: ;
          endcase
        end
      end
    end else begin : gen_way1_off
      assign w1_req_valid       = 1'b0;
      assign w1_req_dirty       = 1'b0;
      assign w1_req_tag         = {TAG_BITS{1'b0}};
      assign w1_req_data        = 32'd0;
      assign w1_req_line0       = 32'd0;
      assign w1_req_line1       = 32'd0;
      assign w1_req_line2       = 32'd0;
      assign w1_req_line3       = 32'd0;
      assign lru_req            = 1'b0;

      assign w1_cur_valid       = 1'b0;
      assign w1_cur_dirty       = 1'b0;
      assign w1_cur_tag         = {TAG_BITS{1'b0}};
      assign w1_cur_data        = 32'd0;
      assign w1_cur_line0       = 32'd0;
      assign w1_cur_line1       = 32'd0;
      assign w1_cur_line2       = 32'd0;
      assign w1_cur_line3       = 32'd0;
      assign lru_cur            = 1'b0;

      assign w1_flush_valid     = 1'b0;
      assign w1_flush_dirty     = 1'b0;
      assign w1_flush_tag       = {TAG_BITS{1'b0}};
      assign w1_flush_line0     = 32'd0;
      assign w1_flush_line1     = 32'd0;
      assign w1_flush_line2     = 32'd0;
      assign w1_flush_line3     = 32'd0;

      assign w1_evict_next_word = 32'd0;

      assign rd_valid_w1        = 1'b0;
      assign rd_dirty_w1        = 1'b0;
      assign rd_tag_w1          = {TAG_BITS{1'b0}};
      assign rd_data_w1         = 32'd0;
      assign rd_lru             = 1'b0;
    end
  endgenerate

  // =========================================================================
  // Main DCache FSM, Background Write-Buffer FSM & Way 0 Storage
  // =========================================================================
  always @(posedge clock) begin
    if (reset) begin
      for (i = 0; i < NUM_SETS; i = i + 1) begin
        valid_w0_r[i] <= 1'b0;
        dirty_w0_r[i] <= 1'b0;
        tag_w0_r[i]   <= {TAG_BITS{1'b0}};
      end
      rd_valid_w0_r     <= 1'b0;
      rd_dirty_w0_r     <= 1'b0;
      rd_tag_w0_r       <= {TAG_BITS{1'b0}};
      rd_data_w0_r      <= 32'd0;
      evict_rd_data_r   <= 32'd0;
      state_r           <= ST_IDLE;
      flush_done_r      <= 1'b0;
      req_addr_r        <= 32'd0;
      req_size_r        <= 2'd0;
      req_wen_r         <= 1'b0;
      req_wdata_r       <= 32'd0;
      req_wmask_r       <= 4'd0;
      req_mmio_word_r   <= 1'b0;
      wait_for_mmio_r   <= 1'b0;
      wait_for_flush_r  <= 1'b0;
      fill_way_r        <= 1'b0;
      unaligned_r       <= 1'b0;
      sub_step_r        <= 1'b0;
      cur_waddr_r       <= 30'd0;
      lo_word_hi_r      <= 24'd0;
      flush_idx_r       <= {IDX_BITS{1'b0}};
      flush_way_r       <= 1'b0;
      flush_rd_wait_r   <= 1'b0;
      flush_last_r      <= 1'b0;
      evict_beat_r      <= 2'd0;
      evict_for_flush_r <= 1'b0;
      evict_way_r       <= 1'b0;
      evict_tag_r       <= {TAG_BITS{1'b0}};
      evict_idx_r       <= {IDX_BITS{1'b0}};
      beat_cnt_r        <= 2'd0;
      refill_err_r      <= 1'b0;
      refill_word_r     <= 32'd0;
      resp_data_r       <= 32'd0;
      mmio_pulse_r      <= 1'b0;
      wb_valid_r        <= 1'b0;
      wb_state_r        <= WBS_IDLE;
      wb_line_addr_r    <= 28'd0;
      wb_data_r[0]      <= 32'd0;
      wb_data_r[1]      <= 32'd0;
      wb_data_r[2]      <= 32'd0;
      wb_data_r[3]      <= 32'd0;
      wb_beat_r         <= 2'd0;
      wb_aw_done_r      <= 1'b0;
      wb_w_done_r       <= 1'b0;
      wb_is_flush_r     <= 1'b0;
      wb_flush_way_r    <= 1'b0;
      wb_flush_idx_r    <= {IDX_BITS{1'b0}};
      mmio_aw_done_r    <= 1'b0;
      mmio_w_done_r     <= 1'b0;
      awvalid_r         <= 1'b0;
      awaddr_r          <= 32'd0;
      awlen_r           <= 8'd0;
      awsize_r          <= 3'b010;
      wvalid_r          <= 1'b0;
      wdata_r           <= 32'd0;
      wstrb_r           <= 4'd0;
      wlast_r           <= 1'b0;
      bready_r          <= 1'b0;
      arvalid_r         <= 1'b0;
      araddr_r          <= 32'd0;
      arlen_r           <= 8'd0;
      arsize_r          <= 3'b010;
      rready_r          <= 1'b0;
      hits_r            <= 64'd0;
      misses_r          <= 64'd0;
      axi_err_r         <= 1'b0;
    end else begin
      mmio_pulse_r <= 1'b0;
      flush_done_r <= 1'b0;

      // =====================================================================
      // Independent Background Write-Buffer FSM (drives AXI4 AW/W/B)
      // =====================================================================
      case (wb_state_r)
        WBS_IDLE: ;

        WBS_AW: begin
          // AMBA AXI4 §A3.3.1: AWVALID and WVALID asserted simultaneously from beat 0;
          // complete AW and all 4 W beats independently (same-cycle, AW-first, or W-first).
          if (wbs_aw_fire) begin
            awvalid_r    <= 1'b0;
            wb_aw_done_r <= 1'b1;
          end
          if (wbs_w_fire) begin
            if (wb_beat_r == 2'd3) begin
              wvalid_r    <= 1'b0;
              wlast_r     <= 1'b0;
              wb_w_done_r <= 1'b1;
            end else begin
              wb_beat_r <= wb_beat_r + 2'd1;
              wdata_r   <= wb_data_r[wb_beat_r + 2'd1];
              wstrb_r   <= 4'hF;
              wlast_r   <= (wb_beat_r == 2'd2);
            end
          end
          if (wbs_aw_done_next && wbs_w_done_next) begin
            bready_r   <= 1'b1;
            wb_state_r <= WBS_B;
          end
        end

        WBS_B: begin
          if (io_axi_bvalid && bready_r) begin
            bready_r <= 1'b0;
            if (io_axi_bresp != 2'b00) begin
              axi_err_r <= 1'b1;
              // Do NOT clear dirty bit on failed writeback!
            end else if (wb_is_flush_r) begin
              if (!wb_flush_way_r) begin
                dirty_w0_r[wb_flush_idx_r] <= 1'b0;
              end
            end
            wb_valid_r    <= 1'b0;
            wb_is_flush_r <= 1'b0;
            wb_state_r    <= WBS_IDLE;
          end
        end

        default: wb_state_r <= WBS_IDLE;
      endcase

      // =====================================================================
      // Main DCache FSM
      // =====================================================================
      case (state_r)
        ST_IDLE: begin
          arvalid_r        <= 1'b0;
          rready_r         <= 1'b0;
          wait_for_mmio_r  <= 1'b0;
          wait_for_flush_r <= 1'b0;

          if (flush_req && !flush_done_r) begin
            flush_idx_r     <= {IDX_BITS{1'b0}};
            flush_way_r     <= 1'b0;
            flush_rd_wait_r <= 1'b0;
            flush_last_r    <= 1'b0;
            if (wb_valid_r) begin
              wait_for_flush_r <= 1'b1;
              state_r          <= ST_WAIT_WB;
            end else begin
              state_r <= ST_FLUSH_SCAN;
            end
          end else if (req_valid && !flush_req) begin
            if (fast_hit) begin
              hits_r <= hits_r + 64'd1;
              if (req_wen && fast_hit_w0) begin
                data_w0_r[{req_idx, req_word}] <= fast_new_word;
                dirty_w0_r[req_idx]            <= 1'b1;
              end
            end else if (req_cacheable && req_unaligned) begin
              req_addr_r  <= req_addr;
              req_size_r  <= req_size;
              req_wen_r   <= req_wen;
              req_wdata_r <= req_wdata;
              req_wmask_r <= req_wmask;
              unaligned_r <= 1'b1;
              sub_step_r  <= 1'b0;
              cur_waddr_r <= req_addr[31:2];
              if (SYNC_READ != 0) begin
                rd_valid_w0_r <= valid_w0_r[req_idx];
                rd_dirty_w0_r <= dirty_w0_r[req_idx];
                rd_tag_w0_r   <= tag_w0_r[req_idx];
                rd_data_w0_r  <= data_w0_r[{req_idx, req_word}];
                state_r       <= ST_UNALIGN_CHECK;
              end else begin
                state_r       <= ST_UNALIGN_CHECK;
              end
            end else if (req_cacheable) begin
              req_addr_r  <= req_addr;
              req_size_r  <= req_size;
              req_wen_r   <= req_wen;
              req_wdata_r <= req_wdata;
              req_wmask_r <= req_wmask;
              unaligned_r <= 1'b0;
              sub_step_r  <= 1'b0;
              cur_waddr_r <= req_addr[31:2];
              if (SYNC_READ != 0) begin
                rd_valid_w0_r <= valid_w0_r[req_idx];
                rd_dirty_w0_r <= dirty_w0_r[req_idx];
                rd_tag_w0_r   <= tag_w0_r[req_idx];
                rd_data_w0_r  <= data_w0_r[{req_idx, req_word}];
                state_r       <= ST_TAG_CMP;
              end else begin
                // SYNC_READ == 0 aligned miss
                misses_r   <= misses_r + 64'd1;
                fill_way_r <= idle_fill_way;
                if (wb_addr_match_req || (idle_vic_valid && idle_vic_dirty && wb_valid_r)) begin
                  state_r <= ST_WAIT_WB;
                end else begin
                  if (idle_vic_valid && idle_vic_dirty) begin
                    // Move dirty victim from idle_fill_way to WB buffer & start background AW/W/B drain
                    wb_valid_r     <= 1'b1;
                    wb_is_flush_r  <= 1'b0;
                    wb_line_addr_r <= {idle_vic_tag, req_idx};
                    wb_data_r[0]   <= idle_fill_way ? w1_req_line0 : data_w0_r[{req_idx, 2'd0}];
                    wb_data_r[1]   <= idle_fill_way ? w1_req_line1 : data_w0_r[{req_idx, 2'd1}];
                    wb_data_r[2]   <= idle_fill_way ? w1_req_line2 : data_w0_r[{req_idx, 2'd2}];
                    wb_data_r[3]   <= idle_fill_way ? w1_req_line3 : data_w0_r[{req_idx, 2'd3}];
                    wb_state_r     <= WBS_AW;
                    wb_beat_r      <= 2'd0;
                    wb_aw_done_r   <= 1'b0;
                    wb_w_done_r    <= 1'b0;
                    awvalid_r      <= 1'b1;
                    awaddr_r       <= {idle_vic_tag, req_idx, 4'b0000};
                    awlen_r        <= 8'd3;
                    awsize_r       <= 3'b010;
                    wvalid_r       <= 1'b1;
                    wdata_r        <= idle_fill_way ? w1_req_line0 : data_w0_r[{req_idx, 2'd0}];
                    wstrb_r        <= 4'hF;
                    wlast_r        <= 1'b0;
                    if (!idle_fill_way) begin
                      valid_w0_r[req_idx] <= 1'b0;
                      dirty_w0_r[req_idx] <= 1'b0;
                    end
                  end
                  // Immediately issue AR refill concurrently!
                  beat_cnt_r   <= 2'd0;
                  refill_err_r <= 1'b0;
                  arvalid_r    <= 1'b1;
                  araddr_r     <= {req_addr[31:4], 4'b0000};
                  arlen_r      <= 8'd3;
                  arsize_r     <= 3'b010;
                  state_r      <= ST_REFILL_AR;
                end
              end
            end else begin
              // Uncached MMIO (or non-PMEM straddling unaligned)
              mmio_pulse_r    <= 1'b1;
              req_addr_r      <= req_addr;
              req_size_r      <= req_size;
              req_wen_r       <= req_wen;
              req_wdata_r     <= req_wdata;
              req_wmask_r     <= req_wmask;
              req_mmio_word_r <= req_mmio_word;
              unaligned_r     <= req_unaligned;
              sub_step_r      <= 1'b0;
              if (req_wen) begin
                if (wb_valid_r) begin
                  wait_for_mmio_r <= 1'b1;
                  state_r         <= ST_WAIT_WB;
                end else begin
                  awvalid_r      <= 1'b1;
                  awaddr_r       <= req_mmio_word ? {req_addr[31:2], 2'b00} : req_addr;
                  awlen_r        <= 8'd0;
                  awsize_r       <= req_mmio_word ? 3'b010 : {1'b0, req_size};
                  wvalid_r       <= 1'b1;
                  wdata_r        <= fast_wdata_sh;
                  wstrb_r        <= fast_wmask_sh;
                  wlast_r        <= 1'b1;
                  mmio_aw_done_r <= 1'b0;
                  mmio_w_done_r  <= 1'b0;
                  state_r        <= ST_MMIO_AW;
                end
              end else begin
                arvalid_r <= 1'b1;
                araddr_r  <= req_mmio_word ? {req_addr[31:2], 2'b00} : req_addr;
                arlen_r   <= 8'd0;
                arsize_r  <= req_mmio_word ? 3'b010 : {1'b0, req_size};
                state_r   <= ST_MMIO_AR;
              end
            end
          end
        end

        ST_TAG_CMP: begin
          // Only entered when SYNC_READ != 0 for aligned cacheable access
          if (cur_hit) begin
            hits_r <= hits_r + 64'd1;
            if (req_wen_r && cur_hit_w0) begin
              data_w0_r[{cur_idx, cur_word}] <= cur_new_word;
              dirty_w0_r[cur_idx]            <= 1'b1;
            end
            state_r <= ST_IDLE;
          end else begin
            misses_r   <= misses_r + 64'd1;
            fill_way_r <= cur_fill_way;
            if (wb_addr_match_cur || (cur_vic_valid && cur_vic_dirty && wb_valid_r)) begin
              state_r <= ST_WAIT_WB;
            end else if (cur_vic_valid && cur_vic_dirty) begin
              evict_for_flush_r <= 1'b0;
              evict_way_r       <= cur_fill_way;
              evict_tag_r       <= cur_vic_tag;
              evict_idx_r       <= cur_idx;
              evict_beat_r      <= 2'd0;
              evict_rd_data_r   <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
              state_r           <= ST_EVICT_RD;
            end else begin
              beat_cnt_r   <= 2'd0;
              refill_err_r <= 1'b0;
              arvalid_r    <= 1'b1;
              araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
              arlen_r      <= 8'd3;
              arsize_r     <= 3'b010;
              state_r      <= ST_REFILL_AR;
            end
          end
        end

        ST_WAIT_WB: begin
          if (!wb_valid_r) begin
            if (wait_for_flush_r) begin
              wait_for_flush_r <= 1'b0;
              state_r          <= ST_FLUSH_SCAN;
            end else if (wait_for_mmio_r) begin
              wait_for_mmio_r <= 1'b0;
              awvalid_r       <= 1'b1;
              awaddr_r        <= req_mmio_word_r ? {req_addr_r[31:2], 2'b00} : req_addr_r;
              awlen_r         <= 8'd0;
              awsize_r        <= req_mmio_word_r ? 3'b010 : {1'b0, req_size_r};
              wvalid_r        <= 1'b1;
              wdata_r         <= sub_wdata;
              wstrb_r         <= sub_wmask;
              wlast_r         <= 1'b1;
              mmio_aw_done_r  <= 1'b0;
              mmio_w_done_r   <= 1'b0;
              state_r         <= ST_MMIO_AW;
            end else begin
              // Cache miss waited for WB buffer to become free / drain matching line
              if (wait_vic_valid && wait_vic_dirty) begin
                if (SYNC_READ != 0) begin
                  evict_for_flush_r <= 1'b0;
                  evict_way_r       <= fill_way_r;
                  evict_tag_r       <= wait_vic_tag;
                  evict_idx_r       <= cur_idx;
                  evict_beat_r      <= 2'd0;
                  evict_rd_data_r   <= fill_way_r ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                  state_r           <= ST_EVICT_RD;
                end else begin
                  wb_valid_r     <= 1'b1;
                  wb_is_flush_r  <= 1'b0;
                  wb_line_addr_r <= {wait_vic_tag, cur_idx};
                  wb_data_r[0]   <= fill_way_r ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                  wb_data_r[1]   <= fill_way_r ? w1_cur_line1 : data_w0_r[{cur_idx, 2'd1}];
                  wb_data_r[2]   <= fill_way_r ? w1_cur_line2 : data_w0_r[{cur_idx, 2'd2}];
                  wb_data_r[3]   <= fill_way_r ? w1_cur_line3 : data_w0_r[{cur_idx, 2'd3}];
                  wb_state_r     <= WBS_AW;
                  wb_beat_r      <= 2'd0;
                  wb_aw_done_r   <= 1'b0;
                  wb_w_done_r    <= 1'b0;
                  awvalid_r      <= 1'b1;
                  awaddr_r       <= {wait_vic_tag, cur_idx, 4'b0000};
                  awlen_r        <= 8'd3;
                  awsize_r       <= 3'b010;
                  wvalid_r       <= 1'b1;
                  wdata_r        <= fill_way_r ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                  wstrb_r        <= 4'hF;
                  wlast_r        <= 1'b0;
                  if (!fill_way_r) begin
                    valid_w0_r[cur_idx] <= 1'b0;
                    dirty_w0_r[cur_idx] <= 1'b0;
                  end
                  beat_cnt_r     <= 2'd0;
                  refill_err_r   <= 1'b0;
                  arvalid_r      <= 1'b1;
                  araddr_r       <= {cur_waddr_r[29:2], 4'b0000};
                  arlen_r        <= 8'd3;
                  arsize_r       <= 3'b010;
                  state_r        <= ST_REFILL_AR;
                end
              end else begin
                beat_cnt_r   <= 2'd0;
                refill_err_r <= 1'b0;
                arvalid_r    <= 1'b1;
                araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
                arlen_r      <= 8'd3;
                arsize_r     <= 3'b010;
                state_r      <= ST_REFILL_AR;
              end
            end
          end
        end

        ST_EVICT_RD: begin
          // Single-port SRAM sequential read of 4 words into wb_data_r (SYNC_READ != 0)
          wb_data_r[evict_beat_r] <= evict_rd_data_r;
          if (evict_beat_r == 2'd3) begin
            wb_valid_r     <= 1'b1;
            wb_is_flush_r  <= evict_for_flush_r;
            wb_flush_way_r <= evict_way_r;
            wb_flush_idx_r <= evict_idx_r;
            wb_line_addr_r <= {evict_tag_r, evict_idx_r};
            wb_state_r     <= WBS_AW;
            wb_beat_r      <= 2'd0;
            wb_aw_done_r   <= 1'b0;
            wb_w_done_r    <= 1'b0;
            awvalid_r      <= 1'b1;
            awaddr_r       <= {evict_tag_r, evict_idx_r, 4'b0000};
            awlen_r        <= 8'd3;
            awsize_r       <= 3'b010;
            wvalid_r       <= 1'b1;
            wdata_r        <= wb_data_r[0];
            wstrb_r        <= 4'hF;
            wlast_r        <= 1'b0;
            if (evict_for_flush_r) begin
              wait_for_flush_r <= 1'b1;
              state_r          <= ST_WAIT_WB;
              if (flush_at_last) begin
                flush_last_r <= 1'b1;
              end else if (flush_idx_r == LAST_SET) begin
                flush_idx_r <= {IDX_BITS{1'b0}};
                flush_way_r <= 1'b1;
              end else begin
                flush_idx_r <= flush_idx_r + IDX_ONE;
              end
            end else begin
              if (!evict_way_r) begin
                valid_w0_r[evict_idx_r] <= 1'b0;
                dirty_w0_r[evict_idx_r] <= 1'b0;
              end
              beat_cnt_r   <= 2'd0;
              refill_err_r <= 1'b0;
              arvalid_r    <= 1'b1;
              araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
              arlen_r      <= 8'd3;
              arsize_r     <= 3'b010;
              state_r      <= ST_REFILL_AR;
            end
          end else begin
            evict_beat_r    <= evict_next_beat;
            evict_rd_data_r <= evict_way_r ? w1_evict_next_word : data_w0_r[{evict_idx_r, evict_next_beat}];
          end
        end

        ST_UNALIGN_RD: begin
          // Registered read for high-word check in SYNC_READ != 0
          rd_valid_w0_r <= valid_w0_r[cur_idx];
          rd_dirty_w0_r <= dirty_w0_r[cur_idx];
          rd_tag_w0_r   <= tag_w0_r[cur_idx];
          rd_data_w0_r  <= data_w0_r[{cur_idx, cur_word}];
          state_r       <= ST_UNALIGN_CHECK;
        end

        ST_UNALIGN_CHECK: begin
          if (cur_hit) begin
            hits_r <= hits_r + 64'd1;
            if (req_wen_r) begin
              if (cur_hit_w0) begin
                data_w0_r[{cur_idx, cur_word}] <= cur_new_word;
                dirty_w0_r[cur_idx]            <= 1'b1;
              end
              if (!sub_step_r) begin
                sub_step_r  <= 1'b1;
                cur_waddr_r <= next_hi_waddr;
                state_r     <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= 32'd0;
                state_r     <= ST_RESP;
              end
            end else begin
              if (!sub_step_r) begin
                lo_word_hi_r <= cur_old_word[31:8];
                sub_step_r   <= 1'b1;
                cur_waddr_r  <= next_hi_waddr;
                state_r      <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= unalign_combined;
                state_r     <= ST_RESP;
              end
            end
          end else begin
            misses_r   <= misses_r + 64'd1;
            fill_way_r <= cur_fill_way;
            if (wb_addr_match_cur || (cur_vic_valid && cur_vic_dirty && wb_valid_r)) begin
              state_r <= ST_WAIT_WB;
            end else if (cur_vic_valid && cur_vic_dirty) begin
              if (SYNC_READ != 0) begin
                evict_for_flush_r <= 1'b0;
                evict_way_r       <= cur_fill_way;
                evict_tag_r       <= cur_vic_tag;
                evict_idx_r       <= cur_idx;
                evict_beat_r      <= 2'd0;
                evict_rd_data_r   <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                state_r           <= ST_EVICT_RD;
              end else begin
                wb_valid_r     <= 1'b1;
                wb_is_flush_r  <= 1'b0;
                wb_line_addr_r <= {cur_vic_tag, cur_idx};
                wb_data_r[0]   <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                wb_data_r[1]   <= cur_fill_way ? w1_cur_line1 : data_w0_r[{cur_idx, 2'd1}];
                wb_data_r[2]   <= cur_fill_way ? w1_cur_line2 : data_w0_r[{cur_idx, 2'd2}];
                wb_data_r[3]   <= cur_fill_way ? w1_cur_line3 : data_w0_r[{cur_idx, 2'd3}];
                wb_state_r     <= WBS_AW;
                wb_beat_r      <= 2'd0;
                wb_aw_done_r   <= 1'b0;
                wb_w_done_r    <= 1'b0;
                awvalid_r      <= 1'b1;
                awaddr_r       <= {cur_vic_tag, cur_idx, 4'b0000};
                awlen_r        <= 8'd3;
                awsize_r       <= 3'b010;
                wvalid_r       <= 1'b1;
                wdata_r        <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                wstrb_r        <= 4'hF;
                wlast_r        <= 1'b0;
                if (!cur_fill_way) begin
                  valid_w0_r[cur_idx] <= 1'b0;
                  dirty_w0_r[cur_idx] <= 1'b0;
                end
                beat_cnt_r     <= 2'd0;
                refill_err_r   <= 1'b0;
                arvalid_r      <= 1'b1;
                araddr_r       <= {cur_waddr_r[29:2], 4'b0000};
                arlen_r        <= 8'd3;
                arsize_r       <= 3'b010;
                state_r        <= ST_REFILL_AR;
              end
            end else begin
              beat_cnt_r   <= 2'd0;
              refill_err_r <= 1'b0;
              arvalid_r    <= 1'b1;
              araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
              arlen_r      <= 8'd3;
              arsize_r     <= 3'b010;
              state_r      <= ST_REFILL_AR;
            end
          end
        end

        ST_REFILL_AR: begin
          if (arvalid_r && io_axi_arready) begin
            arvalid_r <= 1'b0;
            rready_r  <= 1'b1;
            state_r   <= ST_REFILL_R;
          end
        end

        ST_REFILL_R: begin
          if (io_axi_rvalid && rready_r) begin
            if (io_axi_rresp != 2'b00) begin
              axi_err_r    <= 1'b1;
              refill_err_r <= 1'b1;
            end
            if (!fill_way_r) begin
              data_w0_r[{cur_idx, beat_cnt_r}] <= io_axi_rdata;
            end
            if (beat_cnt_r == cur_word) begin
              refill_word_r <= io_axi_rdata;
            end
            if (io_axi_rlast) begin
              rready_r <= 1'b0;
              if (!refill_err_r && (io_axi_rresp == 2'b00)) begin
                if (!fill_way_r) begin
                  valid_w0_r[cur_idx] <= 1'b1;
                  dirty_w0_r[cur_idx] <= 1'b0;
                  tag_w0_r[cur_idx]   <= cur_tag;
                end
              end else if (!fill_way_r) begin
                valid_w0_r[cur_idx] <= 1'b0;
                dirty_w0_r[cur_idx] <= 1'b0;
              end
              state_r <= ST_FINISH;
            end else begin
              beat_cnt_r <= beat_cnt_r + 2'd1;
            end
          end
        end

        ST_FINISH: begin
          if (refill_err_r) begin
            // Abort immediately on refill error (prevents torn unaligned stores)
            resp_data_r <= 32'd0;
            state_r     <= ST_RESP;
          end else if (!unaligned_r) begin
            if (req_wen_r) begin
              if (!fill_way_r) begin
                data_w0_r[{cur_idx, cur_word}] <= ref_new_word;
                dirty_w0_r[cur_idx]            <= 1'b1;
              end
              resp_data_r <= 32'd0;
            end else begin
              resp_data_r <= refill_word_r >> {lat_boff, 3'b000};
            end
            state_r <= ST_RESP;
          end else begin
            if (req_wen_r) begin
              if (!fill_way_r) begin
                data_w0_r[{cur_idx, cur_word}] <= ref_new_word;
                dirty_w0_r[cur_idx]            <= 1'b1;
              end
              if (!sub_step_r) begin
                sub_step_r  <= 1'b1;
                cur_waddr_r <= next_hi_waddr;
                state_r     <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= 32'd0;
                state_r     <= ST_RESP;
              end
            end else begin
              if (!sub_step_r) begin
                lo_word_hi_r <= refill_word_r[31:8];
                sub_step_r   <= 1'b1;
                cur_waddr_r  <= next_hi_waddr;
                state_r      <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= ref_unalign_combined;
                state_r     <= ST_RESP;
              end
            end
          end
        end

        ST_MMIO_AR: begin
          if (arvalid_r && io_axi_arready) begin
            arvalid_r <= 1'b0;
            rready_r  <= 1'b1;
            state_r   <= ST_MMIO_R;
          end
        end

        ST_MMIO_R: begin
          if (io_axi_rvalid && rready_r) begin
            rready_r <= 1'b0;
            if (io_axi_rresp != 2'b00) begin
              axi_err_r   <= 1'b1;
              resp_data_r <= 32'd0;
              state_r     <= ST_RESP;
            end else if (!unaligned_r) begin
              resp_data_r <= io_axi_rdata >> {lat_boff, 3'b000};
              state_r     <= ST_RESP;
            end else if (!sub_step_r) begin
              lo_word_hi_r <= io_axi_rdata[31:8];
              sub_step_r   <= 1'b1;
              arvalid_r    <= 1'b1;
              araddr_r     <= {next_hi_waddr, 2'b00};
              arlen_r      <= 8'd0;
              arsize_r     <= 3'b010;
              state_r      <= ST_MMIO_AR;
            end else begin
              resp_data_r <= mmio_unalign_combined;
              state_r     <= ST_RESP;
            end
          end
        end

        ST_MMIO_AW: begin
          // AMBA AXI4 §A3.3.1: AWVALID and WVALID asserted simultaneously;
          // latch AW and W handshakes independently (same-cycle, AW-first, or W-first).
          if (mmio_aw_fire) begin
            awvalid_r      <= 1'b0;
            mmio_aw_done_r <= 1'b1;
          end
          if (mmio_w_fire) begin
            wvalid_r      <= 1'b0;
            wlast_r       <= 1'b0;
            mmio_w_done_r <= 1'b1;
          end
          if (mmio_aw_done_next && mmio_w_done_next) begin
            bready_r <= 1'b1;
            state_r  <= ST_MMIO_B;
          end
        end

        ST_MMIO_B: begin
          if (io_axi_bvalid && bready_r) begin
            bready_r <= 1'b0;
            if (io_axi_bresp != 2'b00) begin
              axi_err_r   <= 1'b1;
              resp_data_r <= 32'd0;
              state_r     <= ST_RESP;
            end else if (unaligned_r && !sub_step_r) begin
              sub_step_r     <= 1'b1;
              awvalid_r      <= 1'b1;
              awaddr_r       <= {next_hi_waddr, 2'b00};
              awlen_r        <= 8'd0;
              awsize_r       <= 3'b010;
              wvalid_r       <= 1'b1;
              wdata_r        <= w64_shifted[63:32];
              wstrb_r        <= m8_shifted[7:4];
              wlast_r        <= 1'b1;
              mmio_aw_done_r <= 1'b0;
              mmio_w_done_r  <= 1'b0;
              state_r        <= ST_MMIO_AW;
            end else begin
              resp_data_r <= 32'd0;
              state_r     <= ST_RESP;
            end
          end
        end

        ST_RESP: begin
          state_r <= ST_IDLE;
        end

        ST_FLUSH_SCAN: begin
          // Flush all dirty lines across way 0 (and way 1 when NUM_WAYS==2) via WB buffer
          // (waits for each line so bresp failure preserves dirty_w0_r / dirty_w1_r)
          if (wb_valid_r) begin
            // Wait for WB buffer to finish
          end else if (flush_last_r) begin
            flush_last_r <= 1'b0;
            flush_done_r <= 1'b1;
            state_r      <= ST_IDLE;
          end else if (SYNC_READ != 0 && !flush_rd_wait_r) begin
            rd_valid_w0_r   <= valid_w0_r[flush_idx_r];
            rd_dirty_w0_r   <= dirty_w0_r[flush_idx_r];
            rd_tag_w0_r     <= tag_w0_r[flush_idx_r];
            flush_rd_wait_r <= 1'b1;
          end else begin
            flush_rd_wait_r <= 1'b0;
            if (flush_cur_valid && flush_cur_dirty) begin
              if (SYNC_READ != 0) begin
                evict_for_flush_r <= 1'b1;
                evict_way_r       <= flush_way_r;
                evict_tag_r       <= flush_cur_tag;
                evict_idx_r       <= flush_idx_r;
                evict_beat_r      <= 2'd0;
                evict_rd_data_r   <= flush_way_r ? w1_flush_line0 : data_w0_r[{flush_idx_r, 2'd0}];
                state_r           <= ST_EVICT_RD;
              end else begin
                wb_valid_r     <= 1'b1;
                wb_is_flush_r  <= 1'b1;
                wb_flush_way_r <= flush_way_r;
                wb_flush_idx_r <= flush_idx_r;
                wb_line_addr_r <= {flush_cur_tag, flush_idx_r};
                wb_data_r[0]   <= flush_way_r ? w1_flush_line0 : data_w0_r[{flush_idx_r, 2'd0}];
                wb_data_r[1]   <= flush_way_r ? w1_flush_line1 : data_w0_r[{flush_idx_r, 2'd1}];
                wb_data_r[2]   <= flush_way_r ? w1_flush_line2 : data_w0_r[{flush_idx_r, 2'd2}];
                wb_data_r[3]   <= flush_way_r ? w1_flush_line3 : data_w0_r[{flush_idx_r, 2'd3}];
                wb_state_r     <= WBS_AW;
                wb_beat_r      <= 2'd0;
                wb_aw_done_r   <= 1'b0;
                wb_w_done_r    <= 1'b0;
                awvalid_r      <= 1'b1;
                awaddr_r       <= {flush_cur_tag, flush_idx_r, 4'b0000};
                awlen_r        <= 8'd3;
                awsize_r       <= 3'b010;
                wvalid_r       <= 1'b1;
                wdata_r        <= flush_way_r ? w1_flush_line0 : data_w0_r[{flush_idx_r, 2'd0}];
                wstrb_r        <= 4'hF;
                wlast_r        <= 1'b0;
                if (flush_at_last) begin
                  flush_last_r <= 1'b1;
                end else if (flush_idx_r == LAST_SET) begin
                  flush_idx_r <= {IDX_BITS{1'b0}};
                  flush_way_r <= 1'b1;
                end else begin
                  flush_idx_r <= flush_idx_r + IDX_ONE;
                end
              end
            end else if (flush_at_last) begin
              flush_done_r <= 1'b1;
              state_r      <= ST_IDLE;
            end else if (flush_idx_r == LAST_SET) begin
              flush_idx_r <= {IDX_BITS{1'b0}};
              flush_way_r <= 1'b1;
            end else begin
              flush_idx_r <= flush_idx_r + IDX_ONE;
            end
          end
        end

        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule
/* verilator lint_on DECLFILENAME */
