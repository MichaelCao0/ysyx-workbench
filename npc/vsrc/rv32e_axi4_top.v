// Stage D3: Synthesizable RV32E AXI4 Top with internal CLINT slave (0x02000000..0x0200FFFF)
module rv32e_axi4_top #(
  parameter [31:0] RESET_PC = 32'h80000000
) (
  input          clock,
  input          reset,
  input          io_interrupt,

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

  output [31:0]  dbg_pc,
  output [31:0]  dbg_retire_pc,
  output [511:0] dbg_gprs,
  output         dbg_retire,
  output         dbg_halted,
  output [31:0]  dbg_inst,
  output         dbg_clint_access,
  output         dbg_axi_err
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

  // Core <-> Master SimpleBus wires
  wire        ifu_reqValid;
  wire [31:0] ifu_addr;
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

  // Internal Master AXI4 wires
  wire        m_awready;
  wire        m_awvalid;
  wire [31:0] m_awaddr;
  wire [3:0]  m_awid;
  wire [7:0]  m_awlen;
  wire [2:0]  m_awsize;
  wire [1:0]  m_awburst;

  wire        m_wready;
  wire        m_wvalid;
  wire [31:0] m_wdata;
  wire [3:0]  m_wstrb;
  wire        m_wlast;

  wire        m_bready;
  wire        m_bvalid;
  wire [1:0]  m_bresp;
  wire [3:0]  m_bid;

  wire        m_arready;
  wire        m_arvalid;
  wire [31:0] m_araddr;
  wire [3:0]  m_arid;
  wire [7:0]  m_arlen;
  wire [2:0]  m_arsize;
  wire [1:0]  m_arburst;

  wire        m_rready;
  wire        m_rvalid;
  wire [1:0]  m_rresp;
  wire [31:0] m_rdata;
  wire        m_rlast;
  wire [3:0]  m_rid;

  // On-chip synthesizable CLINT slave (0x0200_0000..0x0200_FFFF, 64-bit mtime)
  reg [63:0] clint_mtime_r;
  reg        clint_rvalid_r;
  reg [31:0] clint_rdata_r;
  reg [3:0]  clint_rid_r;
  reg        clint_aw_seen_r;
  reg        clint_w_seen_r;
  reg [3:0]  clint_bid_r;
  reg        clint_bvalid_r;

  // 1-to-2 AXI4 router: 0x0200_0000..0x0200_FFFF -> CLINT, else -> io_master_*
  // Safe because m_araddr and m_awaddr are registered and constant per transaction.
  wire rd_to_clint = (m_araddr[31:16] == 16'h0200);
  wire wr_to_clint = (m_awaddr[31:16] == 16'h0200);

  wire c_arready = !clint_rvalid_r;
  wire c_awready = !clint_aw_seen_r && !clint_bvalid_r;
  wire c_wready  = !clint_w_seen_r  && !clint_bvalid_r;
  wire c_ar_fire = m_arvalid && rd_to_clint && c_arready;
  wire c_aw_fire = m_awvalid && wr_to_clint && c_awready;
  wire c_w_fire  = m_wvalid  && wr_to_clint && c_wready;
  wire c_read_lo = (m_araddr[15:0] == 16'h0000) || (m_araddr[15:0] == 16'hBFF8);
  wire c_read_hi = (m_araddr[15:0] == 16'h0004) || (m_araddr[15:0] == 16'hBFFC);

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

  assign m_awready = wr_to_clint ? c_awready      : io_master_awready;
  assign m_wready  = wr_to_clint ? c_wready       : io_master_wready;
  assign m_bvalid  = wr_to_clint ? clint_bvalid_r : io_master_bvalid;
  assign m_bresp   = wr_to_clint ? 2'b00          : io_master_bresp;
  assign m_bid     = wr_to_clint ? clint_bid_r    : io_master_bid;

  assign m_arready = rd_to_clint ? c_arready      : io_master_arready;
  assign m_rvalid  = rd_to_clint ? clint_rvalid_r : io_master_rvalid;
  assign m_rresp   = rd_to_clint ? 2'b00          : io_master_rresp;
  assign m_rdata   = rd_to_clint ? clint_rdata_r  : io_master_rdata;
  assign m_rlast   = rd_to_clint ? 1'b1           : io_master_rlast;
  assign m_rid     = rd_to_clint ? clint_rid_r    : io_master_rid;

  rv32e_core #(.RESET_PC(RESET_PC)) core (
    .clock            (clock),
    .reset            (reset),
    .io_ifu_reqValid  (ifu_reqValid),
    .io_ifu_addr      (ifu_addr),
    .io_ifu_respValid (ifu_respValid),
    .io_ifu_rdata     (ifu_rdata),
    .io_lsu_reqValid  (lsu_reqValid),
    .io_lsu_addr      (lsu_addr),
    .io_lsu_size      (lsu_size),
    .io_lsu_wen       (lsu_wen),
    .io_lsu_wdata     (lsu_wdata),
    .io_lsu_wmask     (lsu_wmask),
    .io_lsu_respValid (lsu_respValid),
    .io_lsu_rdata     (lsu_rdata),
    .dbg_pc           (dbg_pc),
    .dbg_retire_pc    (dbg_retire_pc),
    .dbg_gprs         (dbg_gprs),
    .dbg_retire       (dbg_retire),
    .dbg_halted       (dbg_halted),
    .dbg_inst         (dbg_inst)
  );

  rv32e_axi4_master master (
    .clock             (clock),
    .reset             (reset),
    .io_ifu_reqValid   (ifu_reqValid),
    .io_ifu_addr       (ifu_addr),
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
    .io_master_awready (m_awready),
    .io_master_awvalid (m_awvalid),
    .io_master_awaddr  (m_awaddr),
    .io_master_awid    (m_awid),
    .io_master_awlen   (m_awlen),
    .io_master_awsize  (m_awsize),
    .io_master_awburst (m_awburst),
    .io_master_wready  (m_wready),
    .io_master_wvalid  (m_wvalid),
    .io_master_wdata   (m_wdata),
    .io_master_wstrb   (m_wstrb),
    .io_master_wlast   (m_wlast),
    .io_master_bready  (m_bready),
    .io_master_bvalid  (m_bvalid),
    .io_master_bresp   (m_bresp),
    .io_master_bid     (m_bid),
    .io_master_arready (m_arready),
    .io_master_arvalid (m_arvalid),
    .io_master_araddr  (m_araddr),
    .io_master_arid    (m_arid),
    .io_master_arlen   (m_arlen),
    .io_master_arsize  (m_arsize),
    .io_master_arburst (m_arburst),
    .io_master_rready  (m_rready),
    .io_master_rvalid  (m_rvalid),
    .io_master_rresp   (m_rresp),
    .io_master_rdata   (m_rdata),
    .io_master_rlast   (m_rlast),
    .io_master_rid     (m_rid),
    .dbg_axi_err       (dbg_axi_err)
  );
endmodule
