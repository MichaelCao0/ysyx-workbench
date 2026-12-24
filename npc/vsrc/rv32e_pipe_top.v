// Stage C: Synthesizable 5-stage RV32E Pipe Top with ICache, Write-Back DCache,
// 2-to-1 AXI4 INCR Burst Arbiter (DCache priority), and on-chip CLINT (0x0200_0000..0x0200_FFFF).
module rv32e_pipe_top #(
  parameter [31:0] RESET_PC = 32'h80000000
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
  wire unused_interrupt = io_interrupt;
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

  // Write channel goes directly from DCache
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

  // =========================================================================
  // On-chip Synthesizable CLINT Slave (0x0200_0000..0x0200_FFFF, 64-bit mtime)
  // =========================================================================
  reg [63:0] clint_mtime_r;
  reg        clint_rvalid_r;
  reg [31:0] clint_rdata_r;
  reg [3:0]  clint_rid_r;
  reg        clint_aw_seen_r;
  reg        clint_w_seen_r;
  reg [3:0]  clint_bid_r;
  reg        clint_bvalid_r;

  wire rd_to_clint = (m_araddr[31:16] == 16'h0200);
  wire wr_to_clint = (m_awaddr[31:16] == 16'h0200);

  wire c_arready = !clint_rvalid_r;
  wire c_awready = !clint_aw_seen_r && !clint_bvalid_r;
  wire c_wready  = !clint_w_seen_r  && !clint_bvalid_r;
  wire c_ar_fire = m_arvalid && rd_to_clint && c_arready;
  wire c_aw_fire = m_awvalid && wr_to_clint && c_awready;
  wire c_w_fire  = m_wvalid  && wr_to_clint && c_wready;
  wire c_read_lo = (m_araddr[15:2] == 14'h0000) || (m_araddr[15:2] == 14'h2FFE);
  wire c_read_hi = (m_araddr[15:2] == 14'h0001) || (m_araddr[15:2] == 14'h2FFF);

  assign dbg_clint_access = c_ar_fire || c_aw_fire;

  always @(posedge clock) begin
    if (reset) begin
      clint_mtime_r   <= 64'd0;
      clint_rvalid_r  <= 1'b0;
      clint_rdata_r   <= 32'd0;
      clint_rid_r     <= 4'd0;
      clint_aw_seen_r <= 1'b0;
      clint_w_seen_r  <= 1'b0;
      clint_bid_r     <= 4'd0;
      clint_bvalid_r  <= 1'b0;
    end else begin
      clint_mtime_r <= clint_mtime_r + 64'd1;

      if (c_ar_fire) begin
        clint_rvalid_r <= 1'b1;
        clint_rid_r    <= m_arid;
        clint_rdata_r  <= c_read_lo ? clint_mtime_r[31:0] :
                          c_read_hi ? clint_mtime_r[63:32] : 32'd0;
      end else if (clint_rvalid_r && m_rready && rd_to_clint) begin
        clint_rvalid_r <= 1'b0;
      end

      if (clint_bvalid_r && m_bready && wr_to_clint) begin
        clint_bvalid_r <= 1'b0;
      end else begin
        if (c_aw_fire) begin
          clint_aw_seen_r <= 1'b1;
          clint_bid_r     <= m_awid;
        end
        if (c_w_fire) begin
          clint_w_seen_r <= 1'b1;
        end
        if ((clint_aw_seen_r || c_aw_fire) && (clint_w_seen_r || c_w_fire)) begin
          clint_aw_seen_r <= 1'b0;
          clint_w_seen_r  <= 1'b0;
          clint_bvalid_r  <= 1'b1;
        end
      end
    end
  end

  assign io_master_awvalid = m_awvalid && !wr_to_clint;
  assign io_master_awaddr  = m_awaddr;
  assign io_master_awid    = m_awid;
  assign io_master_awlen   = m_awlen;
  assign io_master_awsize  = m_awsize;
  assign io_master_awburst = m_awburst;

  assign io_master_wvalid  = m_wvalid && !wr_to_clint;
  assign io_master_wdata   = m_wdata;
  assign io_master_wstrb   = m_wstrb;
  assign io_master_wlast   = m_wlast;

  assign io_master_bready  = m_bready && !wr_to_clint;

  assign io_master_arvalid = m_arvalid && !rd_to_clint;
  assign io_master_araddr  = m_araddr;
  assign io_master_arid    = m_arid;
  assign io_master_arlen   = m_arlen;
  assign io_master_arsize  = m_arsize;
  assign io_master_arburst = m_arburst;

  assign io_master_rready  = m_rready && !rd_to_clint;

  assign dc_awready = wr_to_clint ? c_awready      : io_master_awready;
  assign dc_wready  = wr_to_clint ? c_wready       : io_master_wready;
  assign dc_bvalid  = wr_to_clint ? clint_bvalid_r : io_master_bvalid;
  assign dc_bresp   = wr_to_clint ? 2'b00          : io_master_bresp;
  assign dc_bid     = wr_to_clint ? clint_bid_r    : io_master_bid;

  assign m_arready  = rd_to_clint ? c_arready      : io_master_arready;
  assign m_rvalid   = rd_to_clint ? clint_rvalid_r : io_master_rvalid;
  assign m_rresp    = rd_to_clint ? 2'b00          : io_master_rresp;
  assign m_rdata    = rd_to_clint ? clint_rdata_r  : io_master_rdata;
  assign m_rlast    = rd_to_clint ? 1'b1           : io_master_rlast;
  assign m_rid      = rd_to_clint ? clint_rid_r    : io_master_rid;

  // =========================================================================
  // Submodule Instantiations
  // =========================================================================
  rv32e_pipe_core #(.RESET_PC(RESET_PC)) u_core (
    .clock             (clock),
    .reset             (reset),
    .io_ifu_reqValid   (ifu_reqValid),
    .io_ifu_addr       (ifu_addr),
    .io_ifu_fence_i    (ifu_fence_i),
    .io_ifu_respValid  (ifu_respValid),
    .io_ifu_rdata      (ifu_rdata),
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
    .perf_cycles       (perf_cycles),
    .perf_insts        (perf_insts),
    .perf_load_stalls  (perf_load_stalls),
    .perf_br_total     (perf_br_total),
    .perf_br_mispred   (perf_br_mispred)
  );

  rv32e_icache u_icache (
    .clock          (clock),
    .reset          (reset),
    .req_valid      (ifu_reqValid),
    .req_addr       (ifu_addr),
    .fence_i        (ifu_fence_i),
    .resp_valid     (ifu_respValid),
    .resp_rdata     (ifu_rdata),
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

  rv32e_dcache u_dcache (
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
