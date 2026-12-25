// 55nm ASIC Top Wrapper for Full RV32EM 5-Stage Pipelined Core
// Instantiates rv32e_pipe_top with NUM_SETS=16 (256B ICache + 256B WB-DCache),
// SYNC_READ=1 (synchronous cache arrays), CACHE_FLASH_EN=1, BP_ENTRIES=16, and exposes only
// standard ysyxSoC AXI4 top-level pins (no dbg_*/perf_* taps).
module rv32e_pipe_asic_top (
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

  // AXI4 Slave (tied off inside rv32e_pipe_top for ysyxSoC compliance)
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

  rv32e_pipe_top #(
    .RESET_PC       (32'h8000_0000),
    .NUM_SETS       (16),
    .NUM_WAYS       (1),
    .SYNC_READ      (1),
    .CACHE_FLASH_EN (1),
    .BP_ENTRIES     (16)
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

    // Leave debug & perf taps unconnected for ASIC area/pin hygiene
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
