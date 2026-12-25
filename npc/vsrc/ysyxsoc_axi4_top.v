// Real ysyxSoC 2607 AXI4 Hardware Top (Opt-3: Native AXI4-Burst QSPI PSRAM + Direct SPI Flash XIP)
// Instantiates:
//   - ysyx_26070001 (rv32e_pipe_top, RESET_PC=0x3000_0000, CACHE_FLASH_EN=1)
//   - Top-level Independent Read & Write AXI4 Crossbar:
//       0x8000_0000..0x807F_FFFF : Native AXI4-Burst-to-QSPI PSRAM Controller -> tc_io_tri_pad -> real ESP_PSRAM64H (8 MB QSPI)
//       0x3000_0000..0x3FFF_FFFF : Direct AXI4-Burst-to-SPI Flash XIP + 4-Word Prefetch -> real flash.v (SPI Mode 0)
//       0x0202_0000..0x0202_1FFF : AXI4SRAM (8 KB, via single-beat fragmenter)
//       0x2000_0000..0x2000_0FFF : AXI4MROM (4 KB, via single-beat fragmenter)
//       APB Peripheral Fabric (via single-beat fragmenter + AXI4ToAPB):
//         0x1000_0000..0x1000_0FFF : uart_top_apb (real UART16550)
//         0x1000_1000..0x1000_1FFF : spi_top_apb (SPI regs -> real bitrev & flash fallback)
//         0x2000_1000..0x2000_100F : mygpio_top_apb
//         0x2000_2000..0x2000_2007 : mykbd_top_apb
//         0x2100_0000..0x211F_FFFF : myvga_top_apb

import "DPI-C" function void mrom_read(input int raddr, output int rdata);

// =============================================================================
// Top-Level Real ysyxSoC 2607 AXI4 Hardware Wrapper
// =============================================================================
module ysyxsoc_axi4_top (
  input          clock,
  /* verilator lint_off SYNCASYNCNET */
  input          reset,
  /* verilator lint_on SYNCASYNCNET */

  // External SoC pins
  input          uart_rx,
  output         uart_tx,
  input  [15:0]  gpio_in,
  output [15:0]  gpio_out,
  output [7:0]   gpio_seg_0,
  output [7:0]   gpio_seg_1,
  output [7:0]   gpio_seg_2,
  output [7:0]   gpio_seg_3,
  output [7:0]   gpio_seg_4,
  output [7:0]   gpio_seg_5,
  output [7:0]   gpio_seg_6,
  output [7:0]   gpio_seg_7,
  input          kbd_clk,
  input          kbd_data,
  output [7:0]   vga_r,
  output [7:0]   vga_g,
  output [7:0]   vga_b,
  output         vga_hsync,
  output         vga_vsync,
  output         vga_valid,

  // CPU Debug / DiffTest / Perf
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

  output [63:0]  perf_cycles,
  output [63:0]  perf_insts,
  output [63:0]  perf_load_stalls,
  output [63:0]  perf_br_total,
  output [63:0]  perf_br_mispred,
  output [63:0]  perf_ic_hits,
  output [63:0]  perf_ic_misses,
  output [63:0]  perf_dc_hits,
  output [63:0]  perf_dc_misses,

  // Peripheral & Bus Debug / Snoop
  output [31:0]  dbg_fb_syncs,
  output [31:0]  dbg_nonzero_pixels,
  output         dbg_vga_wr_valid,
  output [16:0]  dbg_vga_wr_idx,
  output [31:0]  dbg_vga_wr_data,
  output [3:0]   dbg_vga_wr_strb,
  output         dbg_psram_wr_valid,
  output [31:0]  dbg_psram_wr_addr,
  output [31:0]  dbg_psram_wr_data,
  output [3:0]   dbg_psram_wr_strb,
  output [63:0]  dbg_flash_xip_reads,
  output [63:0]  dbg_psram_reads,
  output [63:0]  dbg_psram_writes,
  output [63:0]  dbg_uart_tx_writes,
  output         dbg_uart_tx_valid,
  output [7:0]   dbg_uart_tx_data,
  output [15:0]  dbg_uart_dl
);

  // =========================================================================
  // 1. CPU Instantiation (ysyx_26070001)
  // =========================================================================
  wire        m_awready, m_awvalid;
  wire [31:0] m_awaddr;
  wire [3:0]  m_awid;
  wire [7:0]  m_awlen;
  wire [2:0]  m_awsize;
  wire [1:0]  m_awburst;

  wire        m_wready, m_wvalid, m_wlast;
  wire [31:0] m_wdata;
  wire [3:0]  m_wstrb;

  wire        m_bready, m_bvalid;
  wire [1:0]  m_bresp;
  wire [3:0]  m_bid;

  wire        m_arready, m_arvalid;
  wire [31:0] m_araddr;
  wire [3:0]  m_arid;
  wire [7:0]  m_arlen;
  wire [2:0]  m_arsize;
  wire [1:0]  m_arburst;

  wire        m_rready, m_rvalid, m_rlast;
  wire [1:0]  m_rresp;
  wire [31:0] m_rdata;
  wire [3:0]  m_rid;

  /* verilator lint_off UNUSEDSIGNAL */
  wire        s_awready_nc, s_wready_nc, s_bvalid_nc, s_arready_nc, s_rvalid_nc, s_rlast_nc;
  wire [1:0]  s_bresp_nc, s_rresp_nc;
  wire [3:0]  s_bid_nc, s_rid_nc;
  wire [31:0] s_rdata_nc;
  wire        spi_irq_nc;
  wire [6:1]  spi_ss_unused;
  /* verilator lint_on UNUSEDSIGNAL */

  ysyx_26070001 u_cpu (
    .clock             (clock),
    .reset             (reset),
    .io_interrupt      (1'b0),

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

    .io_slave_awready  (s_awready_nc),
    .io_slave_awvalid  (1'b0),
    .io_slave_awaddr   (32'd0),
    .io_slave_awid     (4'd0),
    .io_slave_awlen    (8'd0),
    .io_slave_awsize   (3'd0),
    .io_slave_awburst  (2'd0),

    .io_slave_wready   (s_wready_nc),
    .io_slave_wvalid   (1'b0),
    .io_slave_wdata    (32'd0),
    .io_slave_wstrb    (4'd0),
    .io_slave_wlast    (1'b0),

    .io_slave_bready   (1'b0),
    .io_slave_bvalid   (s_bvalid_nc),
    .io_slave_bresp    (s_bresp_nc),
    .io_slave_bid      (s_bid_nc),

    .io_slave_arready  (s_arready_nc),
    .io_slave_arvalid  (1'b0),
    .io_slave_araddr   (32'd0),
    .io_slave_arid     (4'd0),
    .io_slave_arlen    (8'd0),
    .io_slave_arsize   (3'd0),
    .io_slave_arburst  (2'd0),

    .io_slave_rready   (1'b0),
    .io_slave_rvalid   (s_rvalid_nc),
    .io_slave_rresp    (s_rresp_nc),
    .io_slave_rdata    (s_rdata_nc),
    .io_slave_rlast    (s_rlast_nc),
    .io_slave_rid      (s_rid_nc),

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
    .dbg_clint_access  (dbg_clint_access),
    .dbg_mmio_access   (dbg_mmio_access),
    .dbg_axi_err       (dbg_axi_err),

    .perf_cycles       (perf_cycles),
    .perf_insts        (perf_insts),
    .perf_load_stalls  (perf_load_stalls),
    .perf_br_total     (perf_br_total),
    .perf_br_mispred   (perf_br_mispred),
    .perf_ic_hits      (perf_ic_hits),
    .perf_ic_misses    (perf_ic_misses),
    .perf_dc_hits      (perf_dc_hits),
    .perf_dc_misses    (perf_dc_misses)
  );

  // =========================================================================
  // 2. Top-Level Burst-Preserving AXI4 Crossbar (PSRAM | Flash XIP | Slow Bus)
  // =========================================================================
  localparam [1:0] TOP_PSRAM = 2'd0;
  localparam [1:0] TOP_FLASH = 2'd1;
  localparam [1:0] TOP_SLOW  = 2'd2;

  function [1:0] decode_top_slave;
    input [31:0] addr;
    begin
      if (addr >= 32'h8000_0000 && addr <= 32'h807F_FFFF) begin
        decode_top_slave = TOP_PSRAM;
      end else if (addr >= 32'h3000_0000 && addr <= 32'h3FFF_FFFF) begin
        decode_top_slave = TOP_FLASH;
      end else begin
        decode_top_slave = TOP_SLOW;
      end
    end
  endfunction

  wire [1:0] top_ar_dec = decode_top_slave(m_araddr);
  wire [1:0] top_aw_dec = decode_top_slave(m_awaddr);

  reg        top_rd_active_r;
  reg [1:0]  top_rd_sel_r;
  reg        top_wr_active_r;
  reg [1:0]  top_wr_sel_r;

  // Slave handshakes
  wire        psram_arready, psram_rvalid, psram_rlast;
  wire [1:0]  psram_rresp;
  wire [31:0] psram_rdata;
  wire [3:0]  psram_rid;
  wire        psram_awready, psram_wready, psram_bvalid;
  wire [1:0]  psram_bresp;
  wire [3:0]  psram_bid;

  wire        flash_arready, flash_rvalid, flash_rlast;
  wire [1:0]  flash_rresp;
  wire [31:0] flash_rdata;
  wire [3:0]  flash_rid;
  wire        flash_awready, flash_wready, flash_bvalid;
  wire [1:0]  flash_bresp;
  wire [3:0]  flash_bid;

  wire        slow_arready, slow_rvalid, slow_rlast;
  wire [1:0]  slow_rresp;
  wire [31:0] slow_rdata;
  wire [3:0]  slow_rid;
  wire        slow_awready, slow_wready, slow_bvalid;
  wire [1:0]  slow_bresp;
  wire [3:0]  slow_bid;

  wire top_arready_mux = (top_ar_dec == TOP_PSRAM) ? psram_arready :
                         (top_ar_dec == TOP_FLASH) ? flash_arready : slow_arready;
  wire top_awready_mux = (top_aw_dec == TOP_PSRAM) ? psram_awready :
                         (top_aw_dec == TOP_FLASH) ? flash_awready : slow_awready;

  assign m_arready = !top_rd_active_r && top_arready_mux;
  assign m_awready = !top_wr_active_r && top_awready_mux;

  assign m_rvalid  = !top_rd_active_r ? 1'b0 :
                     (top_rd_sel_r == TOP_PSRAM) ? psram_rvalid :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rvalid : slow_rvalid;
  assign m_rresp   = (top_rd_sel_r == TOP_PSRAM) ? psram_rresp  :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rresp  : slow_rresp;
  assign m_rdata   = (top_rd_sel_r == TOP_PSRAM) ? psram_rdata  :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rdata  : slow_rdata;
  assign m_rlast   = (top_rd_sel_r == TOP_PSRAM) ? psram_rlast  :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rlast  : slow_rlast;
  assign m_rid     = (top_rd_sel_r == TOP_PSRAM) ? psram_rid    :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rid    : slow_rid;

  assign m_wready  = !top_wr_active_r ? 1'b0 :
                     (top_wr_sel_r == TOP_PSRAM) ? psram_wready :
                     (top_wr_sel_r == TOP_FLASH) ? flash_wready : slow_wready;
  assign m_bvalid  = !top_wr_active_r ? 1'b0 :
                     (top_wr_sel_r == TOP_PSRAM) ? psram_bvalid :
                     (top_wr_sel_r == TOP_FLASH) ? flash_bvalid : slow_bvalid;
  assign m_bresp   = (top_wr_sel_r == TOP_PSRAM) ? psram_bresp  :
                     (top_wr_sel_r == TOP_FLASH) ? flash_bresp  : slow_bresp;
  assign m_bid     = (top_wr_sel_r == TOP_PSRAM) ? psram_bid    :
                     (top_wr_sel_r == TOP_FLASH) ? flash_bid    : slow_bid;

  always @(posedge clock) begin
    if (reset) begin
      top_rd_active_r <= 1'b0;
      top_rd_sel_r    <= TOP_SLOW;
      top_wr_active_r <= 1'b0;
      top_wr_sel_r    <= TOP_SLOW;
    end else begin
      if (m_arvalid && m_arready) begin
        top_rd_active_r <= 1'b1;
        top_rd_sel_r    <= top_ar_dec;
      end else if (top_rd_active_r && m_rvalid && m_rready && m_rlast) begin
        top_rd_active_r <= 1'b0;
      end

      if (m_awvalid && m_awready) begin
        top_wr_active_r <= 1'b1;
        top_wr_sel_r    <= top_aw_dec;
      end else if (top_wr_active_r && m_bvalid && m_bready) begin
        top_wr_active_r <= 1'b0;
      end
    end
  end

  // =========================================================================
  // 3. Native AXI4-Burst-to-QSPI PSRAM Slave (0x8000_0000..0x807F_FFFF)
  // =========================================================================
  wire        psram_sck;
  wire        psram_csn;
  wire [3:0]  psram_io_oe;
  wire [3:0]  psram_io_di;
  wire [3:0]  psram_io_do;
  wire [3:0]  psram_dio;
  wire        psram_rd_beat;
  wire        psram_wr_beat;

  psram_axi4_qspi u_psram_axi4 (
    .clock         (clock),
    .reset         (reset),
    .s_awready     (psram_awready),
    .s_awvalid     (m_awvalid && !top_wr_active_r && (top_aw_dec == TOP_PSRAM)),
    .s_awaddr      (m_awaddr),
    .s_awid        (m_awid),
    .s_awlen       (m_awlen),
    .s_awsize      (m_awsize),
    .s_awburst     (m_awburst),
    .s_wready      (psram_wready),
    .s_wvalid      (m_wvalid && top_wr_active_r && (top_wr_sel_r == TOP_PSRAM)),
    .s_wdata       (m_wdata),
    .s_wstrb       (m_wstrb),
    .s_wlast       (m_wlast),
    .s_bready      (m_bready && top_wr_active_r && (top_wr_sel_r == TOP_PSRAM)),
    .s_bvalid      (psram_bvalid),
    .s_bresp       (psram_bresp),
    .s_bid         (psram_bid),
    .s_arready     (psram_arready),
    .s_arvalid     (m_arvalid && !top_rd_active_r && (top_ar_dec == TOP_PSRAM)),
    .s_araddr      (m_araddr),
    .s_arid        (m_arid),
    .s_arlen       (m_arlen),
    .s_arsize      (m_arsize),
    .s_arburst     (m_arburst),
    .s_rready      (m_rready && top_rd_active_r && (top_rd_sel_r == TOP_PSRAM)),
    .s_rvalid      (psram_rvalid),
    .s_rresp       (psram_rresp),
    .s_rdata       (psram_rdata),
    .s_rlast       (psram_rlast),
    .s_rid         (psram_rid),
    .psram_sck_o   (psram_sck),
    .psram_csn_o   (psram_csn),
    .psram_io_oe_o (psram_io_oe),
    .psram_io_di_i (psram_io_di),
    .psram_io_do_o (psram_io_do),
    .dbg_wr_valid  (dbg_psram_wr_valid),
    .dbg_wr_addr   (dbg_psram_wr_addr),
    .dbg_wr_data   (dbg_psram_wr_data),
    .dbg_wr_strb   (dbg_psram_wr_strb),
    .dbg_rd_beat   (psram_rd_beat),
    .dbg_wr_beat   (psram_wr_beat)
  );

  tc_io_tri_pad u_psram_pad0 (.pad(psram_dio[0]), .c2p(psram_io_do[0]), .c2p_en(psram_io_oe[0]), .p2c(psram_io_di[0]));
  tc_io_tri_pad u_psram_pad1 (.pad(psram_dio[1]), .c2p(psram_io_do[1]), .c2p_en(psram_io_oe[1]), .p2c(psram_io_di[1]));
  tc_io_tri_pad u_psram_pad2 (.pad(psram_dio[2]), .c2p(psram_io_do[2]), .c2p_en(psram_io_oe[2]), .p2c(psram_io_di[2]));
  tc_io_tri_pad u_psram_pad3 (.pad(psram_dio[3]), .c2p(psram_io_do[3]), .c2p_en(psram_io_oe[3]), .p2c(psram_io_di[3]));

  ESP_PSRAM64H #(.ID(0)) u_psram_chip (
    .sclk (psram_sck),
    .csn  (psram_csn),
    .sio  (psram_dio)
  );

  // =========================================================================
  // 4. Direct AXI4-Burst-to-SPI Flash XIP Slave (0x3000_0000..0x3FFF_FFFF)
  // =========================================================================
  wire       apb_spi_sck, apb_spi_mosi, apb_spi_miso;
  wire [7:0] apb_spi_ss;
  wire       xip_spi_active, xip_spi_sck, xip_spi_ss_n, xip_spi_mosi;
  wire       flash_miso, bitrev_miso;
  wire       flash_xip_rd_beat;
  wire       apb_spi_wants_flash;

  flash_xip_axi4_spi u_flash_xip (
    .clock            (clock),
    .reset            (reset),
    .s_awready        (flash_awready),
    .s_awvalid        (m_awvalid && !top_wr_active_r && (top_aw_dec == TOP_FLASH)),
    .s_awaddr         (m_awaddr),
    .s_awid           (m_awid),
    .s_awlen          (m_awlen),
    .s_awsize         (m_awsize),
    .s_awburst        (m_awburst),
    .s_wready         (flash_wready),
    .s_wvalid         (m_wvalid && top_wr_active_r && (top_wr_sel_r == TOP_FLASH)),
    .s_wdata          (m_wdata),
    .s_wstrb          (m_wstrb),
    .s_wlast          (m_wlast),
    .s_bready         (m_bready && top_wr_active_r && (top_wr_sel_r == TOP_FLASH)),
    .s_bvalid         (flash_bvalid),
    .s_bresp          (flash_bresp),
    .s_bid            (flash_bid),
    .s_arready        (flash_arready),
    .s_arvalid        (m_arvalid && !top_rd_active_r && (top_ar_dec == TOP_FLASH)),
    .s_araddr         (m_araddr),
    .s_arid           (m_arid),
    .s_arlen          (m_arlen),
    .s_arsize         (m_arsize),
    .s_arburst        (m_arburst),
    .s_rready         (m_rready && top_rd_active_r && (top_rd_sel_r == TOP_FLASH)),
    .s_rvalid         (flash_rvalid),
    .s_rresp          (flash_rresp),
    .s_rdata          (flash_rdata),
    .s_rlast          (flash_rlast),
    .s_rid            (flash_rid),
    .apb_spi_req_i    (apb_spi_wants_flash),
    .xip_spi_active_o (xip_spi_active),
    .xip_spi_sck_o    (xip_spi_sck),
    .xip_spi_ss_n_o   (xip_spi_ss_n),
    .xip_spi_mosi_o   (xip_spi_mosi),
    .xip_spi_miso_i   (flash_miso),
    .dbg_rd_beat      (flash_xip_rd_beat)
  );

  // =========================================================================
  // 5. Slow-Path AXI4 Burst Fragmenter (SRAM, MROM, APB Peripherals, Error)
  // =========================================================================
  wire slow_arvalid_in = m_arvalid && !top_rd_active_r && (top_ar_dec == TOP_SLOW);
  wire slow_rready_in  = m_rready  &&  top_rd_active_r && (top_rd_sel_r == TOP_SLOW);
  wire slow_awvalid_in = m_awvalid && !top_wr_active_r && (top_aw_dec == TOP_SLOW);
  wire slow_wvalid_in  = m_wvalid  &&  top_wr_active_r && (top_wr_sel_r == TOP_SLOW);
  wire slow_bready_in  = m_bready  &&  top_wr_active_r && (top_wr_sel_r == TOP_SLOW);

  localparam [1:0] RF_IDLE = 2'd0;
  localparam [1:0] RF_AR   = 2'd1;
  localparam [1:0] RF_R    = 2'd2;

  reg [1:0]  rf_state_r;
  reg [31:0] rf_addr_r;
  reg [3:0]  rf_id_r;
  reg [7:0]  rf_len_r;
  reg [2:0]  rf_size_r;
  reg [1:0]  rf_burst_r;
  reg [7:0]  rf_beat_r;

  wire        sb_arready;
  wire        sb_arvalid = (rf_state_r == RF_AR);
  wire [31:0] sb_araddr  = rf_addr_r;
  wire [3:0]  sb_arid    = rf_id_r;

  wire        sb_rvalid;
  wire [1:0]  sb_rresp;
  wire [31:0] sb_rdata;
  wire        sb_rready  = (rf_state_r == RF_R) && slow_rready_in;

  assign slow_arready = (rf_state_r == RF_IDLE);
  assign slow_rvalid  = (rf_state_r == RF_R) && sb_rvalid;
  assign slow_rdata   = sb_rdata;
  assign slow_rresp   = sb_rresp;
  assign slow_rid     = rf_id_r;
  assign slow_rlast   = (rf_beat_r == rf_len_r);

  wire [31:0] rf_step = (rf_burst_r == 2'b01) ? (32'd1 << rf_size_r) : 32'd0;

  always @(posedge clock) begin
    if (reset) begin
      rf_state_r <= RF_IDLE;
      rf_addr_r  <= 32'd0;
      rf_id_r    <= 4'd0;
      rf_len_r   <= 8'd0;
      rf_size_r  <= 3'd0;
      rf_burst_r <= 2'd0;
      rf_beat_r  <= 8'd0;
    end else begin
      case (rf_state_r)
        RF_IDLE: begin
          if (slow_arvalid_in) begin
            rf_addr_r  <= m_araddr;
            rf_id_r    <= m_arid;
            rf_len_r   <= m_arlen;
            rf_size_r  <= m_arsize;
            rf_burst_r <= m_arburst;
            rf_beat_r  <= 8'd0;
            rf_state_r <= RF_AR;
          end
        end
        RF_AR: begin
          if (sb_arready) begin
            rf_state_r <= RF_R;
          end
        end
        RF_R: begin
          if (sb_rvalid && slow_rready_in) begin
            if (rf_beat_r == rf_len_r) begin
              rf_state_r <= RF_IDLE;
            end else begin
              rf_beat_r  <= rf_beat_r + 8'd1;
              rf_addr_r  <= rf_addr_r + rf_step;
              rf_state_r <= RF_AR;
            end
          end
        end
        default: rf_state_r <= RF_IDLE;
      endcase
    end
  end

  // Write Fragmenter (Slow Bus)
  localparam [2:0] WF_IDLE  = 3'd0;
  localparam [2:0] WF_W     = 3'd1;
  localparam [2:0] WF_ISSUE = 3'd2;
  localparam [2:0] WF_B     = 3'd3;
  localparam [2:0] WF_RESP  = 3'd4;

  reg [2:0]  wf_state_r;
  reg [31:0] wf_addr_r;
  reg [3:0]  wf_id_r;
  reg [7:0]  wf_len_r;
  reg [2:0]  wf_size_r;
  reg [1:0]  wf_burst_r;
  reg [7:0]  wf_beat_r;
  reg [31:0] wf_wdata_r;
  reg [3:0]  wf_wstrb_r;
  reg        wf_aw_done_r;
  reg        wf_w_done_r;
  reg [1:0]  wf_bresp_r;

  wire        sb_awready;
  wire        sb_awvalid = (wf_state_r == WF_ISSUE) && !wf_aw_done_r;
  wire [31:0] sb_awaddr  = wf_addr_r;
  wire [3:0]  sb_awid    = wf_id_r;

  wire        sb_wready;
  wire        sb_wvalid  = (wf_state_r == WF_ISSUE) && !wf_w_done_r;
  wire [31:0] sb_wdata   = wf_wdata_r;
  wire [3:0]  sb_wstrb   = wf_wstrb_r;

  wire        sb_bvalid;
  wire [1:0]  sb_bresp;
  wire        sb_bready  = (wf_state_r == WF_B);

  assign slow_awready = (wf_state_r == WF_IDLE);
  assign slow_wready  = (wf_state_r == WF_W);
  assign slow_bvalid  = (wf_state_r == WF_RESP);
  assign slow_bresp   = wf_bresp_r;
  assign slow_bid     = wf_id_r;

  wire [31:0] wf_step      = (wf_burst_r == 2'b01) ? (32'd1 << wf_size_r) : 32'd0;
  wire        wf_aw_now    = wf_aw_done_r || sb_awready;
  wire        wf_w_now     = wf_w_done_r  || sb_wready;
  wire [1:0]  wf_next_resp = (wf_bresp_r != 2'b00) ? wf_bresp_r : sb_bresp;

  always @(posedge clock) begin
    if (reset) begin
      wf_state_r   <= WF_IDLE;
      wf_addr_r    <= 32'd0;
      wf_id_r      <= 4'd0;
      wf_len_r     <= 8'd0;
      wf_size_r    <= 3'd0;
      wf_burst_r   <= 2'd0;
      wf_beat_r    <= 8'd0;
      wf_wdata_r   <= 32'd0;
      wf_wstrb_r   <= 4'd0;
      wf_aw_done_r <= 1'b0;
      wf_w_done_r  <= 1'b0;
      wf_bresp_r   <= 2'b00;
    end else begin
      case (wf_state_r)
        WF_IDLE: begin
          if (slow_awvalid_in) begin
            wf_addr_r  <= m_awaddr;
            wf_id_r    <= m_awid;
            wf_len_r   <= m_awlen;
            wf_size_r  <= m_awsize;
            wf_burst_r <= m_awburst;
            wf_beat_r  <= 8'd0;
            wf_bresp_r <= 2'b00;
            wf_state_r <= WF_W;
          end
        end
        WF_W: begin
          if (slow_wvalid_in) begin
            wf_wdata_r   <= m_wdata;
            wf_wstrb_r   <= m_wstrb;
            wf_aw_done_r <= 1'b0;
            wf_w_done_r  <= 1'b0;
            wf_state_r   <= WF_ISSUE;
          end
        end
        WF_ISSUE: begin
          if (wf_aw_now && wf_w_now) begin
            wf_state_r <= WF_B;
          end else begin
            wf_aw_done_r <= wf_aw_now;
            wf_w_done_r  <= wf_w_now;
          end
        end
        WF_B: begin
          if (sb_bvalid) begin
            wf_bresp_r <= wf_next_resp;
            if (wf_beat_r == wf_len_r) begin
              wf_state_r <= WF_RESP;
            end else begin
              wf_beat_r  <= wf_beat_r + 8'd1;
              wf_addr_r  <= wf_addr_r + wf_step;
              wf_state_r <= WF_W;
            end
          end
        end
        WF_RESP: begin
          if (slow_bready_in) begin
            wf_state_r <= WF_IDLE;
          end
        end
        default: wf_state_r <= WF_IDLE;
      endcase
    end
  end

  // =========================================================================
  // 6. Slow-Path Address Decoding (SRAM | MROM | APB | ERR)
  // =========================================================================
  localparam [1:0] SLV_SRAM = 2'd0;
  localparam [1:0] SLV_MROM = 2'd1;
  localparam [1:0] SLV_APB  = 2'd2;
  localparam [1:0] SLV_ERR  = 2'd3;

  function [1:0] decode_axi_slave;
    input [31:0] addr;
    begin
      if (addr >= 32'h0202_0000 && addr <= 32'h0202_1FFF) begin
        decode_axi_slave = SLV_SRAM;
      end else if (addr >= 32'h2000_0000 && addr <= 32'h2000_0FFF) begin
        decode_axi_slave = SLV_MROM;
      end else if ((addr >= 32'h1000_0000 && addr <= 32'h1000_0FFF) || // UART16550
                   (addr >= 32'h1000_1000 && addr <= 32'h1000_1FFF) || // SPI regs
                   (addr >= 32'h2000_1000 && addr <= 32'h2000_100F) || // MyGPIO
                   (addr >= 32'h2000_2000 && addr <= 32'h2000_2007) || // MyKbd
                   (addr >= 32'h2100_0000 && addr <= 32'h211F_FFFF)) begin // MyVGA
        decode_axi_slave = SLV_APB;
      end else begin
        decode_axi_slave = SLV_ERR;
      end
    end
  endfunction

  wire [1:0] rd_dec = decode_axi_slave(sb_araddr);
  wire [1:0] wr_dec = decode_axi_slave(sb_awaddr);

  // =========================================================================
  // 7. On-Chip AXI4SRAM (8 KB @ 0x0202_0000..0x0202_1FFF)
  // =========================================================================
  reg [31:0] sram_mem [0:2047];
  integer sram_i;
  initial begin
    for (sram_i = 0; sram_i < 2048; sram_i = sram_i + 1) begin
      sram_mem[sram_i] = 32'd0;
    end
  end

  reg        sram_rvalid_r;
  reg [31:0] sram_rdata_r;
  reg        sram_bvalid_r;

  wire sram_arvalid = sb_arvalid && (rd_dec == SLV_SRAM);
  wire sram_arready = !sram_rvalid_r;
  wire sram_awvalid = sb_awvalid && sb_wvalid && (wr_dec == SLV_SRAM);
  wire sram_awready = !sram_bvalid_r;

  wire [10:0] sram_ridx = sb_araddr[12:2];
  wire [10:0] sram_widx = sb_awaddr[12:2];
  wire [31:0] sram_old  = sram_mem[sram_widx];
  wire [31:0] sram_new  = {
    sb_wstrb[3] ? sb_wdata[31:24] : sram_old[31:24],
    sb_wstrb[2] ? sb_wdata[23:16] : sram_old[23:16],
    sb_wstrb[1] ? sb_wdata[15:8]  : sram_old[15:8],
    sb_wstrb[0] ? sb_wdata[7:0]   : sram_old[7:0]
  };

  always @(posedge clock) begin
    if (reset) begin
      sram_rvalid_r <= 1'b0;
      sram_rdata_r  <= 32'd0;
      sram_bvalid_r <= 1'b0;
    end else begin
      if (sram_rvalid_r && sb_rready) begin
        sram_rvalid_r <= 1'b0;
      end else if (sram_arvalid && sram_arready) begin
        sram_rvalid_r <= 1'b1;
        sram_rdata_r  <= sram_mem[sram_ridx];
      end

      if (sram_bvalid_r && sb_bready) begin
        sram_bvalid_r <= 1'b0;
      end else if (sram_awvalid && sram_awready) begin
        sram_mem[sram_widx] <= sram_new;
        sram_bvalid_r       <= 1'b1;
      end
    end
  end

  // =========================================================================
  // 8. On-Chip AXI4MROM (4 KB @ 0x2000_0000..0x2000_0FFF, DPI-C mrom_read)
  // =========================================================================
  reg        mrom_rvalid_r;
  reg        mrom_bvalid_r;
  reg [31:0] mrom_rdata_w;

  wire mrom_arvalid = sb_arvalid && (rd_dec == SLV_MROM);
  wire mrom_arready = !mrom_rvalid_r;
  wire mrom_awvalid = sb_awvalid && sb_wvalid && (wr_dec == SLV_MROM);
  wire mrom_awready = !mrom_bvalid_r;

  always @(posedge clock) begin
    if (reset) begin
      mrom_rvalid_r <= 1'b0;
      mrom_bvalid_r <= 1'b0;
      mrom_rdata_w  <= 32'd0;
    end else begin
      if (mrom_rvalid_r && sb_rready) begin
        mrom_rvalid_r <= 1'b0;
      end else if (mrom_arvalid && mrom_arready) begin
        mrom_read({sb_araddr[31:2], 2'b00}, mrom_rdata_w);
        mrom_rvalid_r <= 1'b1;
      end

      if (mrom_bvalid_r && sb_bready) begin
        mrom_bvalid_r <= 1'b0;
      end else if (mrom_awvalid && mrom_awready) begin
        mrom_bvalid_r <= 1'b1;
      end
    end
  end

  // =========================================================================
  // 9. Error Responder for Unmapped Addresses (DECERR)
  // =========================================================================
  reg err_rvalid_r;
  reg err_bvalid_r;

  wire err_arvalid = sb_arvalid && (rd_dec == SLV_ERR);
  wire err_arready = !err_rvalid_r;
  wire err_awvalid = sb_awvalid && sb_wvalid && (wr_dec == SLV_ERR);
  wire err_awready = !err_bvalid_r;

  always @(posedge clock) begin
    if (reset) begin
      err_rvalid_r <= 1'b0;
      err_bvalid_r <= 1'b0;
    end else begin
      if (err_rvalid_r && sb_rready) err_rvalid_r <= 1'b0;
      else if (err_arvalid && err_arready) err_rvalid_r <= 1'b1;

      if (err_bvalid_r && sb_bready) err_bvalid_r <= 1'b0;
      else if (err_awvalid && err_awready) err_bvalid_r <= 1'b1;
    end
  end

  // =========================================================================
  // 10. AXI4ToAPB Bridge + APB Peripheral Fabric (UART, SPI-regs, GPIO, KBD, VGA)
  // =========================================================================
  localparam [1:0] APB_IDLE   = 2'd0;
  localparam [1:0] APB_SETUP  = 2'd1;
  localparam [1:0] APB_ACCESS = 2'd2;
  localparam [1:0] APB_RESP   = 2'd3;

  reg [1:0]  apb_state_r;
  reg        apb_pwrite_r;
  reg [31:0] apb_paddr_r;
  reg [31:0] apb_pwdata_r;
  reg [3:0]  apb_pstrb_r;
  reg [31:0] apb_rdata_r;
  reg [1:0]  apb_resp_r;

  /* verilator lint_off UNUSEDSIGNAL */
  wire [3:0] unused_sb_ids = sb_arid | sb_awid;
  /* verilator lint_on UNUSEDSIGNAL */

  wire apb_arvalid = sb_arvalid && (rd_dec == SLV_APB);
  wire apb_awvalid = sb_awvalid && sb_wvalid && (wr_dec == SLV_APB);

  wire apb_accept_rd = (apb_state_r == APB_IDLE) && apb_arvalid;
  wire apb_accept_wr = (apb_state_r == APB_IDLE) && !apb_arvalid && apb_awvalid;

  wire apb_psel_any = (apb_state_r == APB_SETUP) || (apb_state_r == APB_ACCESS);
  wire apb_penable  = (apb_state_r == APB_ACCESS);

  // APB peripheral decode (Flash XIP & PSRAM are direct AXI4 burst slaves above)
  wire sel_uart = (apb_paddr_r >= 32'h1000_0000 && apb_paddr_r <= 32'h1000_0FFF);
  wire sel_spi  = (apb_paddr_r >= 32'h1000_1000 && apb_paddr_r <= 32'h1000_1FFF);
  wire sel_gpio = (apb_paddr_r >= 32'h2000_1000 && apb_paddr_r <= 32'h2000_100F);
  wire sel_kbd  = (apb_paddr_r >= 32'h2000_2000 && apb_paddr_r <= 32'h2000_2007);
  wire sel_vga  = (apb_paddr_r >= 32'h2100_0000 && apb_paddr_r <= 32'h211F_FFFF);

  // Peripheral APB return wires
  wire        uart_pready, uart_pslverr;
  wire [31:0] uart_prdata;
  wire        spi_pready_raw, spi_pslverr;
  wire [31:0] spi_prdata;
  wire        gpio_pready, gpio_pslverr;
  wire [31:0] gpio_prdata;
  wire        kbd_pready,  kbd_pslverr;
  wire [31:0] kbd_prdata;
  wire        vga_pready,  vga_pslverr;
  wire [31:0] vga_prdata;

  // Wait for any in-flight Flash XIP SPI activity before granting u_spi APB access
  assign apb_spi_wants_flash = (apb_psel_any && sel_spi) || !apb_spi_ss[0];
  wire spi_pready = !xip_spi_active && spi_pready_raw;

  wire apb_pready = sel_uart ? uart_pready :
                    sel_spi  ? spi_pready  :
                    sel_gpio ? gpio_pready :
                    sel_kbd  ? kbd_pready  :
                    sel_vga  ? vga_pready  : 1'b1;

  wire [31:0] apb_prdata = sel_uart ? uart_prdata :
                           sel_spi  ? spi_prdata  :
                           sel_gpio ? gpio_prdata :
                           sel_kbd  ? kbd_prdata  :
                           sel_vga  ? vga_prdata  : 32'd0;

  wire apb_pslverr = sel_uart ? uart_pslverr :
                     sel_spi  ? spi_pslverr  :
                     sel_gpio ? gpio_pslverr :
                     sel_kbd  ? kbd_pslverr  :
                     sel_vga  ? vga_pslverr  : 1'b1;

  wire apb_rvalid = (apb_state_r == APB_RESP) && !apb_pwrite_r;
  wire apb_bvalid = (apb_state_r == APB_RESP) &&  apb_pwrite_r;

  always @(posedge clock) begin
    if (reset) begin
      apb_state_r  <= APB_IDLE;
      apb_pwrite_r <= 1'b0;
      apb_paddr_r  <= 32'd0;
      apb_pwdata_r <= 32'd0;
      apb_pstrb_r  <= 4'd0;
      apb_rdata_r  <= 32'd0;
      apb_resp_r   <= 2'b00;
    end else begin
      case (apb_state_r)
        APB_IDLE: begin
          if (apb_accept_rd) begin
            apb_pwrite_r <= 1'b0;
            apb_paddr_r  <= sb_araddr;
            apb_pwdata_r <= 32'd0;
            apb_pstrb_r  <= 4'd0;
            apb_state_r  <= APB_SETUP;
          end else if (apb_accept_wr) begin
            apb_pwrite_r <= 1'b1;
            apb_paddr_r  <= sb_awaddr;
            apb_pwdata_r <= sb_wdata;
            apb_pstrb_r  <= sb_wstrb;
            apb_state_r  <= APB_SETUP;
          end
        end
        APB_SETUP: begin
          if (!(sel_spi && xip_spi_active)) begin
            apb_state_r <= APB_ACCESS;
          end
        end
        APB_ACCESS: begin
          if (apb_pready) begin
            apb_rdata_r <= apb_prdata;
            apb_resp_r  <= apb_pslverr ? 2'b10 : 2'b00;
            apb_state_r <= APB_RESP;
          end
        end
        APB_RESP: begin
          if ((!apb_pwrite_r && sb_rready) || (apb_pwrite_r && sb_bready)) begin
            apb_state_r <= APB_IDLE;
          end
        end
        default: apb_state_r <= APB_IDLE;
      endcase
    end
  end

  // =========================================================================
  // 11. Slow-Path Crossbar Return Routing
  // =========================================================================
  reg [1:0] rd_sel_r;
  reg [1:0] wr_sel_r;

  assign sb_arready = (rd_dec == SLV_SRAM) ? sram_arready :
                      (rd_dec == SLV_MROM) ? mrom_arready :
                      (rd_dec == SLV_APB)  ? apb_accept_rd : err_arready;

  wire sb_wr_fire_ready = (wr_dec == SLV_SRAM) ? sram_awready :
                          (wr_dec == SLV_MROM) ? mrom_awready :
                          (wr_dec == SLV_APB)  ? apb_accept_wr : err_awready;

  assign sb_awready = sb_wvalid  && sb_wr_fire_ready;
  assign sb_wready  = sb_awvalid && sb_wr_fire_ready;

  always @(posedge clock) begin
    if (reset) begin
      rd_sel_r <= SLV_SRAM;
      wr_sel_r <= SLV_SRAM;
    end else begin
      if (sb_arvalid && sb_arready) rd_sel_r <= rd_dec;
      if (sb_awvalid && sb_awready) wr_sel_r <= wr_dec;
    end
  end

  assign sb_rvalid = (rd_sel_r == SLV_SRAM) ? sram_rvalid_r :
                     (rd_sel_r == SLV_MROM) ? mrom_rvalid_r :
                     (rd_sel_r == SLV_APB)  ? apb_rvalid    : err_rvalid_r;
  assign sb_rdata  = (rd_sel_r == SLV_SRAM) ? sram_rdata_r  :
                     (rd_sel_r == SLV_MROM) ? mrom_rdata_w  :
                     (rd_sel_r == SLV_APB)  ? apb_rdata_r   : 32'd0;
  assign sb_rresp  = (rd_sel_r == SLV_SRAM) ? 2'b00         :
                     (rd_sel_r == SLV_MROM) ? 2'b00         :
                     (rd_sel_r == SLV_APB)  ? apb_resp_r    : 2'b11;

  assign sb_bvalid = (wr_sel_r == SLV_SRAM) ? sram_bvalid_r :
                     (wr_sel_r == SLV_MROM) ? mrom_bvalid_r :
                     (wr_sel_r == SLV_APB)  ? apb_bvalid    : err_bvalid_r;
  assign sb_bresp  = (wr_sel_r == SLV_SRAM) ? 2'b00         :
                     (wr_sel_r == SLV_MROM) ? 2'b10         :
                     (wr_sel_r == SLV_APB)  ? apb_resp_r    : 2'b11;

  // =========================================================================
  // 12. Real ysyxSoC/perip Peripheral Instantiations
  // =========================================================================

  // 12a. Real UART16550 (0x1000_0000..0x1000_0FFF)
  uart_top_apb u_uart (
    .reset      (reset),
    .clock      (clock),
    .in_psel    (apb_psel_any && sel_uart),
    .in_penable (apb_penable),
    .in_pprot   (3'b001),
    .in_pready  (uart_pready),
    .in_pslverr (uart_pslverr),
    .in_paddr   (apb_paddr_r),
    .in_pwrite  (apb_pwrite_r),
    .in_prdata  (uart_prdata),
    .in_pwdata  (apb_pwdata_r),
    .in_pstrb   (apb_pstrb_r),
    .uart_rx    (uart_rx),
    .uart_tx    (uart_tx)
  );

  // 12b. Real SPI APB Controller (0x1000_1000) + Real Flash & BitRev
  assign spi_ss_unused = apb_spi_ss[6:1];

  spi_top_apb #(
    .flash_addr_start (32'h3000_0000),
    .flash_addr_end   (32'h3FFF_FFFF),
    .spi_ss_num       (8)
  ) u_spi (
    .clock       (clock),
    .reset       (reset),
    .in_paddr    (apb_paddr_r),
    .in_psel     (apb_psel_any && sel_spi && !xip_spi_active),
    .in_penable  (apb_penable && !xip_spi_active),
    .in_pprot    (3'b001),
    .in_pwrite   (apb_pwrite_r),
    .in_pwdata   (apb_pwdata_r),
    .in_pstrb    (apb_pstrb_r),
    .in_pready   (spi_pready_raw),
    .in_prdata   (spi_prdata),
    .in_pslverr  (spi_pslverr),
    .spi_sck     (apb_spi_sck),
    .spi_ss      (apb_spi_ss),
    .spi_mosi    (apb_spi_mosi),
    .spi_miso    (apb_spi_miso),
    .spi_irq_out (spi_irq_nc)
  );

  wire flash_pin_sck  = xip_spi_active ? xip_spi_sck  : (!apb_spi_ss[0] ? apb_spi_sck : 1'b0);
  wire flash_pin_ss   = xip_spi_active ? xip_spi_ss_n : apb_spi_ss[0];
  wire flash_pin_mosi = xip_spi_active ? xip_spi_mosi : apb_spi_mosi;

  flash u_flash (
    .sck  (flash_pin_sck),
    .ss   (flash_pin_ss),
    .mosi (flash_pin_mosi),
    .miso (flash_miso)
  );

  bitrev u_bitrev (
    .sck  (apb_spi_sck),
    .ss   (apb_spi_ss[7]),
    .mosi (apb_spi_mosi),
    .miso (bitrev_miso)
  );

  assign apb_spi_miso = (xip_spi_active ? 1'b1 : flash_miso) & bitrev_miso;

  // 12c. Real MyGPIO (0x2000_1000..0x2000_100F)
  mygpio_top_apb u_gpio (
    .clock      (clock),
    .reset      (reset),
    .in_paddr   (apb_paddr_r),
    .in_psel    (apb_psel_any && sel_gpio),
    .in_penable (apb_penable),
    .in_pprot   (3'b001),
    .in_pwrite  (apb_pwrite_r),
    .in_pwdata  (apb_pwdata_r),
    .in_pstrb   (apb_pstrb_r),
    .in_pready  (gpio_pready),
    .in_prdata  (gpio_prdata),
    .in_pslverr (gpio_pslverr),
    .gpio_out   (gpio_out),
    .gpio_in    (gpio_in),
    .gpio_seg_0 (gpio_seg_0),
    .gpio_seg_1 (gpio_seg_1),
    .gpio_seg_2 (gpio_seg_2),
    .gpio_seg_3 (gpio_seg_3),
    .gpio_seg_4 (gpio_seg_4),
    .gpio_seg_5 (gpio_seg_5),
    .gpio_seg_6 (gpio_seg_6),
    .gpio_seg_7 (gpio_seg_7)
  );

  // 12d. Real MyKbd (0x2000_2000..0x2000_2007)
  mykbd_top_apb u_kbd (
    .clock      (clock),
    .reset      (reset),
    .in_paddr   (apb_paddr_r),
    .in_psel    (apb_psel_any && sel_kbd),
    .in_penable (apb_penable),
    .in_pprot   (3'b001),
    .in_pwrite  (apb_pwrite_r),
    .in_pwdata  (apb_pwdata_r),
    .in_pstrb   (apb_pstrb_r),
    .in_pready  (kbd_pready),
    .in_prdata  (kbd_prdata),
    .in_pslverr (kbd_pslverr),
    .kbd_clk    (kbd_clk),
    .kbd_data   (kbd_data)
  );

  // 12e. Real MyVGA (0x2100_0000..0x211F_FFFF)
  myvga_top_apb u_vga (
    .clock              (clock),
    .reset              (reset),
    .in_paddr           (apb_paddr_r),
    .in_psel            (apb_psel_any && sel_vga),
    .in_penable         (apb_penable),
    .in_pprot           (3'b001),
    .in_pwrite          (apb_pwrite_r),
    .in_pwdata          (apb_pwdata_r),
    .in_pstrb           (apb_pstrb_r),
    .in_pready          (vga_pready),
    .in_prdata          (vga_prdata),
    .in_pslverr         (vga_pslverr),
    .vga_r              (vga_r),
    .vga_g              (vga_g),
    .vga_b              (vga_b),
    .vga_hsync          (vga_hsync),
    .vga_vsync          (vga_vsync),
    .vga_valid          (vga_valid),
    .dbg_fb_syncs       (dbg_fb_syncs),
    .dbg_nonzero_pixels (dbg_nonzero_pixels)
  );

  // =========================================================================
  // 13. SoC Telemetry & VGA/UART Snoop
  // =========================================================================
  reg        uart_dlab_r;
  reg [15:0] uart_dl_r;
  wire uart_lcr_wr = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite_r && (apb_paddr_r[2:0] == 3'd3);
  wire uart_dll_wr = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite_r && (apb_paddr_r[2:0] == 3'd0) && uart_dlab_r;
  wire uart_dlm_wr = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite_r && (apb_paddr_r[2:0] == 3'd1) && uart_dlab_r;

  wire uart_tx_fire = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                      apb_pwrite_r && (apb_paddr_r[2:0] == 3'd0) && !uart_dlab_r;

  wire vga_fb_wr    = apb_psel_any && sel_vga && apb_penable && vga_pready &&
                      apb_pwrite_r && (apb_paddr_r[20:2] < 19'd120000);

  assign dbg_vga_wr_valid = vga_fb_wr;
  assign dbg_vga_wr_idx   = apb_paddr_r[18:2];
  assign dbg_vga_wr_data  = apb_pwdata_r;
  assign dbg_vga_wr_strb  = apb_pstrb_r;

  reg [63:0] flash_xip_cnt_r;
  reg [63:0] psram_rd_cnt_r;
  reg [63:0] psram_wr_cnt_r;
  reg [63:0] uart_tx_cnt_r;

  always @(posedge clock) begin
    if (reset) begin
      uart_dlab_r     <= 1'b0;
      uart_dl_r       <= 16'd0;
      flash_xip_cnt_r <= 64'd0;
      psram_rd_cnt_r  <= 64'd0;
      psram_wr_cnt_r  <= 64'd0;
      uart_tx_cnt_r   <= 64'd0;
    end else begin
      if (uart_lcr_wr)       uart_dlab_r     <= apb_pwdata_r[31];
      if (uart_dll_wr)       uart_dl_r[7:0]  <= apb_pwdata_r[7:0];
      if (uart_dlm_wr)       uart_dl_r[15:8] <= apb_pwdata_r[15:8];
      if (flash_xip_rd_beat) flash_xip_cnt_r <= flash_xip_cnt_r + 64'd1;
      if (psram_rd_beat)     psram_rd_cnt_r  <= psram_rd_cnt_r  + 64'd1;
      if (psram_wr_beat)     psram_wr_cnt_r  <= psram_wr_cnt_r  + 64'd1;
      if (uart_tx_fire)      uart_tx_cnt_r   <= uart_tx_cnt_r   + 64'd1;
    end
  end

  assign dbg_flash_xip_reads = flash_xip_cnt_r;
  assign dbg_psram_reads     = psram_rd_cnt_r;
  assign dbg_psram_writes    = psram_wr_cnt_r;
  assign dbg_uart_tx_writes  = uart_tx_cnt_r;
  assign dbg_uart_tx_valid   = uart_tx_fire;
  assign dbg_uart_tx_data    = apb_pwdata_r[7:0];
  assign dbg_uart_dl         = uart_dl_r;
endmodule

// =============================================================================
// Submodule A: Synthesizable AXI4-Burst-to-QSPI PSRAM Controller
// Drives real tc_io_tri_pad -> ESP_PSRAM64H QSPI pins (sck, csn, dio[3:0]):
//   - Boot init: genuine 1-bit SPI 0x66 (RSTEN) -> 0x99 (RST) -> 0x35 (Enter QPI)
//   - Continuous QPI Burst Write (0x38): up to 16 bytes (4 words) in ONE csn=0 xfer,
//     plus general contiguous-run splitting for arbitrary narrow/partial wstrb
//   - Tight QPI Read (0xEB): 6 dummy cycles + 4-byte read matching ESP_PSRAM64H.sv
//   - Read-priority arbitration over background writebacks (with 16B line hazard check)
//   - Preserves exact per-beat dbg_wr_* snoop for FSBL ground-truth verification
// =============================================================================
/* verilator lint_off DECLFILENAME */
module psram_axi4_qspi (
/* verilator lint_on DECLFILENAME */
  input         clock,
  input         reset,

  // AXI4 Slave Interface
  output        s_awready,
  input         s_awvalid,
  input  [31:0] s_awaddr,
  input  [3:0]  s_awid,
  input  [7:0]  s_awlen,
  input  [2:0]  s_awsize,
  input  [1:0]  s_awburst,

  output        s_wready,
  input         s_wvalid,
  input  [31:0] s_wdata,
  input  [3:0]  s_wstrb,
  input         s_wlast,

  input         s_bready,
  output        s_bvalid,
  output [1:0]  s_bresp,
  output [3:0]  s_bid,

  output        s_arready,
  input         s_arvalid,
  input  [31:0] s_araddr,
  input  [3:0]  s_arid,
  input  [7:0]  s_arlen,
  input  [2:0]  s_arsize,
  input  [1:0]  s_arburst,

  input         s_rready,
  output        s_rvalid,
  output [1:0]  s_rresp,
  output [31:0] s_rdata,
  output        s_rlast,
  output [3:0]  s_rid,

  // Real QSPI Pads Interface (to tc_io_tri_pad -> ESP_PSRAM64H)
  output        psram_sck_o,
  output        psram_csn_o,
  output [3:0]  psram_io_oe_o,
  input  [3:0]  psram_io_di_i,
  output [3:0]  psram_io_do_o,

  // Telemetry & FSBL Snoop
  output        dbg_wr_valid,
  output [31:0] dbg_wr_addr,
  output [31:0] dbg_wr_data,
  output [3:0]  dbg_wr_strb,
  output        dbg_rd_beat,
  output        dbg_wr_beat
);
  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_axi = (|s_awaddr[31:23]) | (|s_awlen) |
                    (|s_araddr[31:23]) | (|wr_snoop_off[1:0]) | (|wr_run_beat_addr[1:0]);
  /* verilator lint_on UNUSEDSIGNAL */

  // -------------------------------------------------------------------------
  // 1. AXI4 Read Request Latch + R Skid Output
  // -------------------------------------------------------------------------
  reg        rd_pend_r;
  reg        rd_need_more_r;
  reg [23:0] rd_addr_r;
  reg [3:0]  rd_id_r;
  reg [7:0]  rd_len_r;
  reg [7:0]  rd_beat_r;
  reg [23:0] rd_step_r;

  reg        r_valid_r;
  reg [31:0] r_data_r;
  reg        r_last_r;
  reg [3:0]  r_id_r;

  assign s_arready   = !rd_pend_r;
  assign s_rvalid    = r_valid_r;
  assign s_rresp     = 2'b00;
  assign s_rdata     = r_data_r;
  assign s_rlast     = r_last_r;
  assign s_rid       = r_id_r;
  assign dbg_rd_beat = r_valid_r && s_rready;

  // -------------------------------------------------------------------------
  // 2. AXI4 Write Request + 4-Word (16-Byte) Burst Buffer
  // -------------------------------------------------------------------------
  localparam [1:0] WR_IDLE = 2'd0;
  localparam [1:0] WR_DATA = 2'd1;
  localparam [1:0] WR_PEND = 2'd2;
  localparam [1:0] WR_B    = 2'd3;

  reg [1:0]  wr_state_r;
  reg [23:0] wr_base_addr_r;
  reg [23:0] wr_step_r;
  reg [3:0]  wr_id_r;
  reg [1:0]  wr_burst_r;
  reg [31:0] wr_buf_data_r [0:3];
  reg [3:0]  wr_buf_strb_r [0:3];
  reg [1:0]  wr_collect_idx_r;
  reg [2:0]  wr_beats_r;
  reg        wr_last_chunk_r;

  wire [23:0] wr_snoop_off  = wr_base_addr_r + ({22'd0, wr_collect_idx_r} * wr_step_r);
  wire        wr_w_fire     = (wr_state_r == WR_DATA) && s_wvalid;

  assign s_awready    = (wr_state_r == WR_IDLE);
  assign s_wready     = (wr_state_r == WR_DATA);
  assign s_bvalid     = (wr_state_r == WR_B);
  assign s_bresp      = 2'b00;
  assign s_bid        = wr_id_r;

  assign dbg_wr_valid = wr_w_fire;
  assign dbg_wr_addr  = {8'h80, wr_snoop_off[23:2], 2'b00};
  assign dbg_wr_data  = s_wdata;
  assign dbg_wr_strb  = s_wstrb;
  assign dbg_wr_beat  = wr_w_fire;

  // Flatten active chunk byte strobes (masked to wr_beats_r * 4 bytes)
  wire [15:0] wr_flat_strb = {
    (wr_beats_r > 3'd3) ? wr_buf_strb_r[3] : 4'b0000,
    (wr_beats_r > 3'd2) ? wr_buf_strb_r[2] : 4'b0000,
    (wr_beats_r > 3'd1) ? wr_buf_strb_r[1] : 4'b0000,
    (wr_beats_r > 3'd0) ? wr_buf_strb_r[0] : 4'b0000
  };

  // Coherency checks (a non-16B-aligned multi-beat write can span wr_line and wr_line+1):
  wire [18:0] wr_line          = wr_base_addr_r[22:4];
  wire [18:0] wr_line_next     = wr_line + 19'd1;
  wire        wr_spans_next    = (wr_base_addr_r[3:2] != 2'b00);
  wire [18:0] rd_pend_line     = rd_addr_r[22:4];
  wire [18:0] rd_new_ar_line   = s_araddr[22:4];
  wire        rd_pend_line_hz  = (rd_pend_line == wr_line) ||
                                 (wr_spans_next && (rd_pend_line == wr_line_next));
  wire        rd_new_ar_hz     = (rd_new_ar_line == wr_line) ||
                                 (wr_spans_next && (rd_new_ar_line == wr_line_next));

  // 1) If pending read overlaps pending write's 16-byte line(s), drain write first
  wire wr_rd_hazard      = (wr_state_r == WR_PEND) && rd_pend_r && rd_pend_line_hz;
  // 2) If newly arriving AR overlaps pending write's 16-byte line(s), drain write first
  wire wr_new_ar_hazard  = (wr_state_r == WR_PEND) && !rd_pend_r && s_arvalid && rd_new_ar_hz;
  // 3) Pause starting a read if a write to the same 16B line(s) is still collecting W beats
  wire wr_collect_hazard = (wr_state_r == WR_DATA) && rd_pend_r && rd_pend_line_hz;
  wire new_ar_collect_hz = (wr_state_r == WR_DATA) && !rd_pend_r && s_arvalid && rd_new_ar_hz;
  wire new_ar_launch_ok  = !rd_pend_r && s_arvalid && !wr_new_ar_hazard && !new_ar_collect_hz;

  // -------------------------------------------------------------------------
  // 3. QSPI PHY Engine (1-bit SPI init + QPI 0xEB read + continuous 0x38 write)
  // -------------------------------------------------------------------------
  localparam [3:0] PHY_INIT_WAIT = 4'd0;
  localparam [3:0] PHY_INIT_CS   = 4'd1;
  localparam [3:0] PHY_INIT_SPI  = 4'd2;
  localparam [3:0] PHY_INIT_END  = 4'd3;
  localparam [3:0] PHY_IDLE      = 4'd4;
  localparam [3:0] PHY_RD_CA     = 4'd5;
  localparam [3:0] PHY_RD_DUMMY  = 4'd6;
  localparam [3:0] PHY_RD_DATA   = 4'd7;
  localparam [3:0] PHY_RD_HOLD   = 4'd8;
  localparam [3:0] PHY_RD_CSH    = 4'd9;
  localparam [3:0] PHY_WR_SCAN   = 4'd10;
  localparam [3:0] PHY_WR_CA     = 4'd11;
  localparam [3:0] PHY_WR_DATA   = 4'd12;
  localparam [3:0] PHY_WR_CSH    = 4'd13;

  reg [3:0]  phy_state_r;
  reg [2:0]  init_wait_r;
  reg [1:0]  init_step_r;
  reg [7:0]  init_shift_r;
  /* verilator lint_off SYNCASYNCNET */
  reg        sclk_r;
  /* verilator lint_on SYNCASYNCNET */
  reg        csn_r;
  reg        oe_r;
  reg [31:0] ca_shift_r;
  reg [5:0]  cnt_r;
  reg [31:0] rd_word_r;
  reg [4:0]  wr_byte_cursor_r;
  reg [4:0]  wr_nib_idx_r;
  reg [4:0]  wr_last_nib_r;
  reg [4:0]  wr_next_cursor_r;

  wire wr_fixed_mode = (wr_burst_r == 2'b00);
  wire wr_no_merge   = wr_fixed_mode || (wr_step_r != 24'd4);

  // Find next contiguous run of enabled bytes in wr_flat_strb[15:0] at/after wr_byte_cursor_r
  reg        wr_has_more;
  reg [3:0]  wr_run_start;
  reg [3:0]  wr_run_end;
  reg        wr_found_start;
  reg        wr_found_end;
  integer    bi;

  always @(*) begin
    wr_has_more    = 1'b0;
    wr_run_start   = 4'd0;
    wr_run_end     = 4'd0;
    wr_found_start = 1'b0;
    wr_found_end   = 1'b0;
    for (bi = 0; bi < 16; bi = bi + 1) begin
      if ({1'b0, bi[3:0]} >= wr_byte_cursor_r) begin
        if (!wr_found_start) begin
          if (wr_flat_strb[bi]) begin
            wr_has_more    = 1'b1;
            wr_found_start = 1'b1;
            wr_run_start   = bi[3:0];
            wr_run_end     = bi[3:0];
          end
        end else if (!wr_found_end) begin
          // Only merge contiguous runs across beat boundaries for 4-byte INCR bursts
          if (wr_flat_strb[bi] && (!wr_no_merge || (bi[3:2] == wr_run_start[3:2]))) begin
            wr_run_end = bi[3:0];
          end else begin
            wr_found_end = 1'b1;
          end
        end
      end
    end
  end

  // Combinational write data nibble mux
  wire [1:0]  wr_mux_word_idx = wr_nib_idx_r[4:3];
  wire [1:0]  wr_mux_byte_idx = wr_nib_idx_r[2:1];
  wire [31:0] wr_mux_word     = wr_buf_data_r[wr_mux_word_idx];
  reg  [7:0]  wr_mux_byte;
  always @(*) begin
    case (wr_mux_byte_idx)
      2'd0: wr_mux_byte = wr_mux_word[7:0];
      2'd1: wr_mux_byte = wr_mux_word[15:8];
      2'd2: wr_mux_byte = wr_mux_word[23:16];
      2'd3: wr_mux_byte = wr_mux_word[31:24];
    endcase
  end
  wire [3:0] wr_mux_nibble = wr_nib_idx_r[0] ? wr_mux_byte[3:0] : wr_mux_byte[7:4];

  // QSPI pad output mux
  reg [3:0] io_do_mux;
  always @(*) begin
    case (phy_state_r)
      PHY_INIT_CS,
      PHY_INIT_SPI: io_do_mux = {3'b000, init_shift_r[7]};
      PHY_RD_CA,
      PHY_WR_CA:    io_do_mux = ca_shift_r[31:28];
      PHY_WR_DATA:  io_do_mux = wr_mux_nibble;
      default:      io_do_mux = 4'h0;
    endcase
  end

  assign psram_sck_o   = sclk_r;
  assign psram_csn_o   = csn_r;
  assign psram_io_oe_o = {4{oe_r}};
  assign psram_io_do_o = io_do_mux;

  wire [23:0] ar_step_calc     = (s_arburst == 2'b01) ? (24'd1 << s_arsize) : 24'd0;
  wire [23:0] aw_step_calc     = (s_awburst == 2'b01) ? (24'd1 << s_awsize) : 24'd0;
  wire [23:0] wr_run_beat_addr = wr_base_addr_r + ({22'd0, wr_run_start[3:2]} * wr_step_r);
  wire [23:0] wr_run_addr      = {wr_run_beat_addr[23:2], wr_run_start[1:0]};

  always @(posedge clock) begin
    if (reset) begin
      rd_pend_r        <= 1'b0;
      rd_need_more_r   <= 1'b0;
      rd_addr_r        <= 24'd0;
      rd_id_r          <= 4'd0;
      rd_len_r         <= 8'd0;
      rd_beat_r        <= 8'd0;
      rd_step_r        <= 24'd0;
      r_valid_r        <= 1'b0;
      r_data_r         <= 32'd0;
      r_last_r         <= 1'b0;
      r_id_r           <= 4'd0;

      wr_state_r       <= WR_IDLE;
      wr_base_addr_r   <= 24'd0;
      wr_step_r        <= 24'd0;
      wr_id_r          <= 4'd0;
      wr_burst_r       <= 2'd0;
      wr_buf_data_r[0] <= 32'd0;
      wr_buf_data_r[1] <= 32'd0;
      wr_buf_data_r[2] <= 32'd0;
      wr_buf_data_r[3] <= 32'd0;
      wr_buf_strb_r[0] <= 4'd0;
      wr_buf_strb_r[1] <= 4'd0;
      wr_buf_strb_r[2] <= 4'd0;
      wr_buf_strb_r[3] <= 4'd0;
      wr_collect_idx_r <= 2'd0;
      wr_beats_r       <= 3'd0;
      wr_last_chunk_r  <= 1'b0;

      phy_state_r      <= PHY_INIT_WAIT;
      init_wait_r      <= 3'd4;
      init_step_r      <= 2'd0;
      init_shift_r     <= 8'h66;
      sclk_r           <= 1'b0;
      csn_r            <= 1'b1;
      oe_r             <= 1'b0;
      ca_shift_r       <= 32'd0;
      cnt_r            <= 6'd0;
      rd_word_r        <= 32'd0;
      wr_byte_cursor_r <= 5'd0;
      wr_nib_idx_r     <= 5'd0;
      wr_last_nib_r    <= 5'd0;
      wr_next_cursor_r <= 5'd0;
    end else begin
      // ---------------------------------------------------------------------
      // AXI4 R-channel handshake & AR acceptance
      // ---------------------------------------------------------------------
      if (r_valid_r && s_rready) begin
        r_valid_r <= 1'b0;
        if (r_last_r) begin
          rd_pend_r <= 1'b0;
        end
      end

      if (!rd_pend_r && s_arvalid) begin
        rd_pend_r      <= 1'b1;
        rd_need_more_r <= 1'b1;
        rd_addr_r      <= {1'b0, s_araddr[22:0]};
        rd_id_r        <= s_arid;
        rd_len_r       <= s_arlen;
        rd_beat_r      <= 8'd0;
        rd_step_r      <= ar_step_calc;
      end

      // ---------------------------------------------------------------------
      // AXI4 Write acceptance (AW -> W[0..3] -> WR_PEND -> B)
      // ---------------------------------------------------------------------
      case (wr_state_r)
        WR_IDLE: begin
          if (s_awvalid) begin
            wr_base_addr_r   <= {1'b0, s_awaddr[22:0]};
            wr_step_r        <= aw_step_calc;
            wr_id_r          <= s_awid;
            wr_burst_r       <= s_awburst;
            wr_collect_idx_r <= 2'd0;
            wr_beats_r       <= 3'd0;
            wr_last_chunk_r  <= 1'b0;
            wr_state_r       <= WR_DATA;
          end
        end

        WR_DATA: begin
          if (s_wvalid) begin
            wr_buf_data_r[wr_collect_idx_r] <= s_wdata;
            wr_buf_strb_r[wr_collect_idx_r] <= s_wstrb;
            if (s_wlast || (wr_collect_idx_r == 2'd3)) begin
              wr_beats_r      <= {1'b0, wr_collect_idx_r} + 3'd1;
              wr_last_chunk_r <= s_wlast;
              wr_state_r      <= WR_PEND;
            end else begin
              wr_collect_idx_r <= wr_collect_idx_r + 2'd1;
            end
          end
        end

        WR_PEND: begin
          // Cleared by PHY_WR_CSH / PHY_IDLE / PHY_WR_SCAN when chunk completes
        end

        WR_B: begin
          if (s_bready) begin
            wr_state_r <= WR_IDLE;
          end
        end

        default: wr_state_r <= WR_IDLE;
      endcase

      // ---------------------------------------------------------------------
      // QSPI PHY FSM
      // ---------------------------------------------------------------------
      case (phy_state_r)
        PHY_INIT_WAIT: begin
          sclk_r <= 1'b0;
          csn_r  <= 1'b1;
          oe_r   <= 1'b0;
          if (init_wait_r != 3'd0) begin
            init_wait_r <= init_wait_r - 3'd1;
          end else begin
            init_step_r  <= 2'd0;
            init_shift_r <= 8'h66; // SPI Reset Enable
            phy_state_r  <= PHY_INIT_CS;
          end
        end

        PHY_INIT_CS: begin
          csn_r       <= 1'b0;
          sclk_r      <= 1'b0;
          oe_r        <= 1'b1;
          cnt_r       <= 6'd7;
          phy_state_r <= PHY_INIT_SPI;
        end

        PHY_INIT_SPI: begin
          sclk_r <= ~sclk_r;
          if (sclk_r) begin
            init_shift_r <= {init_shift_r[6:0], 1'b0};
            if (cnt_r == 6'd0) begin
              oe_r        <= 1'b0;
              phy_state_r <= PHY_INIT_END;
            end else begin
              cnt_r <= cnt_r - 6'd1;
            end
          end
        end

        PHY_INIT_END: begin
          csn_r  <= 1'b1;
          sclk_r <= 1'b0;
          oe_r   <= 1'b0;
          if (init_step_r == 2'd0) begin
            init_step_r  <= 2'd1;
            init_shift_r <= 8'h99; // SPI Reset
            phy_state_r  <= PHY_INIT_CS;
          end else if (init_step_r == 2'd1) begin
            init_step_r  <= 2'd2;
            init_shift_r <= 8'h35; // Enter QPI Mode
            phy_state_r  <= PHY_INIT_CS;
          end else begin
            phy_state_r  <= PHY_IDLE;
          end
        end

        PHY_IDLE: begin
          sclk_r           <= 1'b0;
          csn_r            <= 1'b1;
          oe_r             <= 1'b0;
          wr_byte_cursor_r <= 5'd0;
          if (wr_rd_hazard || wr_new_ar_hazard) begin
            // Drain hazarding write to ESP_PSRAM64H before reading same 16B line (0-cycle launch)
            if (wr_has_more) begin
              csn_r            <= 1'b0;
              oe_r             <= 1'b1;
              ca_shift_r       <= {8'h38, wr_run_addr};
              cnt_r            <= 6'd7;
              wr_nib_idx_r     <= {wr_run_start, 1'b0};
              wr_last_nib_r    <= {wr_run_end,   1'b1};
              wr_next_cursor_r <= {1'b0, wr_run_end} + 5'd1;
              phy_state_r      <= PHY_WR_CA;
            end else begin
              if (wr_last_chunk_r) begin
                wr_state_r <= WR_B;
              end else begin
                wr_base_addr_r   <= wr_base_addr_r + ({21'd0, wr_beats_r} * wr_step_r);
                wr_collect_idx_r <= 2'd0;
                wr_state_r       <= WR_DATA;
              end
            end
          end else if (rd_pend_r && rd_need_more_r && !wr_collect_hazard) begin
            // Read-priority arbitration: start QPI 0xEB 4-byte read immediately
            csn_r       <= 1'b0;
            oe_r        <= 1'b1;
            ca_shift_r  <= {8'hEB, rd_addr_r[23:2], 2'b00};
            cnt_r       <= 6'd7;
            rd_word_r   <= 32'd0;
            phy_state_r <= PHY_RD_CA;
          end else if (new_ar_launch_ok) begin
            // 0-cycle AR launch: assert csn_r=0 on the exact cycle s_arvalid handshakes
            csn_r       <= 1'b0;
            oe_r        <= 1'b1;
            ca_shift_r  <= {8'hEB, 1'b0, s_araddr[22:2], 2'b00};
            cnt_r       <= 6'd7;
            rd_word_r   <= 32'd0;
            phy_state_r <= PHY_RD_CA;
          end else if (wr_state_r == WR_PEND) begin
            // Background writeback / single-beat write (0-cycle launch into continuous 0x38)
            if (wr_has_more) begin
              csn_r            <= 1'b0;
              oe_r             <= 1'b1;
              ca_shift_r       <= {8'h38, wr_run_addr};
              cnt_r            <= 6'd7;
              wr_nib_idx_r     <= {wr_run_start, 1'b0};
              wr_last_nib_r    <= {wr_run_end,   1'b1};
              wr_next_cursor_r <= {1'b0, wr_run_end} + 5'd1;
              phy_state_r      <= PHY_WR_CA;
            end else begin
              if (wr_last_chunk_r) begin
                wr_state_r <= WR_B;
              end else begin
                wr_base_addr_r   <= wr_base_addr_r + ({21'd0, wr_beats_r} * wr_step_r);
                wr_collect_idx_r <= 2'd0;
                wr_state_r       <= WR_DATA;
              end
            end
          end
        end

        // --- QPI Read (0xEB + 24-bit addr + 6 dummy sclk + 4 data bytes) ---
        PHY_RD_CA: begin
          sclk_r <= ~sclk_r;
          if (sclk_r) begin
            ca_shift_r <= {ca_shift_r[27:0], 4'h0};
            if (cnt_r == 6'd0) begin
              oe_r        <= 1'b0; // Tri-state bus for 6-cycle dummy turnaround
              cnt_r       <= 6'd12;
              phy_state_r <= PHY_RD_DUMMY;
            end else begin
              cnt_r <= cnt_r - 6'd1;
            end
          end
        end

        PHY_RD_DUMMY: begin
          sclk_r <= ~sclk_r;
          if (cnt_r == 6'd0) begin
            cnt_r       <= 6'd0;
            phy_state_r <= PHY_RD_DATA;
          end else begin
            cnt_r <= cnt_r - 6'd1;
          end
        end

        PHY_RD_DATA: begin
          sclk_r <= ~sclk_r;
          if (sclk_r) begin
            case (cnt_r[2:0])
              3'd0: rd_word_r[7:4]   <= psram_io_di_i;
              3'd1: rd_word_r[3:0]   <= psram_io_di_i;
              3'd2: rd_word_r[15:12] <= psram_io_di_i;
              3'd3: rd_word_r[11:8]  <= psram_io_di_i;
              3'd4: rd_word_r[23:20] <= psram_io_di_i;
              3'd5: rd_word_r[19:16] <= psram_io_di_i;
              3'd6: rd_word_r[31:28] <= psram_io_di_i;
              3'd7: rd_word_r[27:24] <= psram_io_di_i;
            endcase
            if (cnt_r == 6'd7) begin
              // All 8 nibbles sampled; sclk just fell 1->0 so ESP_PSRAM64H releases sio
              if (!r_valid_r || s_rready) begin
                r_valid_r <= 1'b1;
                r_data_r  <= {rd_word_r[31:28], psram_io_di_i, rd_word_r[23:0]};
                r_last_r  <= (rd_beat_r == rd_len_r);
                r_id_r    <= rd_id_r;
                if (rd_beat_r == rd_len_r) begin
                  rd_need_more_r <= 1'b0;
                end else begin
                  rd_beat_r <= rd_beat_r + 8'd1;
                  rd_addr_r <= rd_addr_r + rd_step_r;
                end
                phy_state_r <= PHY_RD_CSH;
              end else begin
                phy_state_r <= PHY_RD_HOLD;
              end
            end else begin
              cnt_r <= cnt_r + 6'd1;
            end
          end
        end

        PHY_RD_HOLD: begin
          csn_r  <= 1'b1;
          sclk_r <= 1'b0;
          if (!r_valid_r || s_rready) begin
            r_valid_r <= 1'b1;
            r_data_r  <= rd_word_r;
            r_last_r  <= (rd_beat_r == rd_len_r);
            r_id_r    <= rd_id_r;
            if (rd_beat_r == rd_len_r) begin
              rd_need_more_r <= 1'b0;
            end else begin
              rd_beat_r <= rd_beat_r + 8'd1;
              rd_addr_r <= rd_addr_r + rd_step_r;
            end
            phy_state_r <= PHY_IDLE;
          end
        end

        PHY_RD_CSH: begin
          csn_r       <= 1'b1;
          sclk_r      <= 1'b0;
          phy_state_r <= PHY_IDLE;
        end

        // --- Continuous QPI Write (0x38 + 24-bit addr + up to 16 continuous bytes) ---
        PHY_WR_SCAN: begin
          csn_r  <= 1'b1;
          sclk_r <= 1'b0;
          oe_r   <= 1'b0;
          if (wr_has_more) begin
            csn_r            <= 1'b0;
            oe_r             <= 1'b1;
            ca_shift_r       <= {8'h38, wr_run_addr};
            cnt_r            <= 6'd7;
            wr_nib_idx_r     <= {wr_run_start, 1'b0};
            wr_last_nib_r    <= {wr_run_end,   1'b1};
            wr_next_cursor_r <= {1'b0, wr_run_end} + 5'd1;
            phy_state_r      <= PHY_WR_CA;
          end else begin
            // Entire buffered chunk committed to ESP_PSRAM64H!
            wr_byte_cursor_r <= 5'd0;
            if (wr_last_chunk_r) begin
              wr_state_r <= WR_B;
            end else begin
              wr_base_addr_r   <= wr_base_addr_r + ({21'd0, wr_beats_r} * wr_step_r);
              wr_collect_idx_r <= 2'd0;
              wr_state_r       <= WR_DATA;
            end
            phy_state_r <= PHY_IDLE;
          end
        end

        PHY_WR_CA: begin
          sclk_r <= ~sclk_r;
          if (sclk_r) begin
            ca_shift_r <= {ca_shift_r[27:0], 4'h0};
            if (cnt_r == 6'd0) begin
              phy_state_r <= PHY_WR_DATA;
            end else begin
              cnt_r <= cnt_r - 6'd1;
            end
          end
        end

        PHY_WR_DATA: begin
          sclk_r <= ~sclk_r;
          if (sclk_r) begin
            if (wr_nib_idx_r == wr_last_nib_r) begin
              oe_r             <= 1'b0;
              wr_byte_cursor_r <= wr_next_cursor_r;
              phy_state_r      <= PHY_WR_CSH;
            end else begin
              wr_nib_idx_r <= wr_nib_idx_r + 5'd1;
            end
          end
        end

        PHY_WR_CSH: begin
          csn_r  <= 1'b1;
          sclk_r <= 1'b0;
          oe_r   <= 1'b0;
          if (wr_has_more) begin
            // More non-contiguous byte runs remain in this chunk
            phy_state_r <= PHY_WR_SCAN;
          end else begin
            wr_byte_cursor_r <= 5'd0;
            if (wr_last_chunk_r) begin
              wr_state_r <= WR_B;
            end else begin
              wr_base_addr_r   <= wr_base_addr_r + ({21'd0, wr_beats_r} * wr_step_r);
              wr_collect_idx_r <= 2'd0;
              wr_state_r       <= WR_DATA;
            end
            phy_state_r <= PHY_IDLE;
          end
        end

        default: phy_state_r <= PHY_IDLE;
      endcase
    end
  end
endmodule

// =============================================================================
// Submodule B: Direct AXI4-Burst-to-SPI Flash XIP Controller + 4-Word Prefetch
// Drives real flash.v pins (sck, ss, mosi, miso) with 100% genuine 64-clock
// Mode-0 SPI 0x03 Read Data transfers (no Wishbone/APB setup overhead):
//   - Serves both 4-beat ICache bursts and single-beat FSBL loads directly
//   - 4-word sliding sequential read-ahead prefetch queue executes strictly
//     over real flash.v SPI pins in parallel with PSRAM QSPI traffic
//   - Cleanly aborts speculative prefetches on demand miss or APB SPI request
//   - Returns AXI4 SLVERR on writes to read-only Flash window
// =============================================================================
/* verilator lint_off DECLFILENAME */
module flash_xip_axi4_spi (
/* verilator lint_on DECLFILENAME */
  input         clock,
  input         reset,

  // AXI4 Slave Interface
  output        s_awready,
  input         s_awvalid,
  input  [31:0] s_awaddr,
  input  [3:0]  s_awid,
  input  [7:0]  s_awlen,
  input  [2:0]  s_awsize,
  input  [1:0]  s_awburst,

  output        s_wready,
  input         s_wvalid,
  input  [31:0] s_wdata,
  input  [3:0]  s_wstrb,
  input         s_wlast,

  input         s_bready,
  output        s_bvalid,
  output [1:0]  s_bresp,
  output [3:0]  s_bid,

  output        s_arready,
  input         s_arvalid,
  input  [31:0] s_araddr,
  input  [3:0]  s_arid,
  input  [7:0]  s_arlen,
  input  [2:0]  s_arsize,
  input  [1:0]  s_arburst,

  input         s_rready,
  output        s_rvalid,
  output [1:0]  s_rresp,
  output [31:0] s_rdata,
  output        s_rlast,
  output [3:0]  s_rid,

  // Real Flash SPI Pins + APB SPI Arbitration
  input         apb_spi_req_i,
  output        xip_spi_active_o,
  output        xip_spi_sck_o,
  output        xip_spi_ss_n_o,
  output        xip_spi_mosi_o,
  input         xip_spi_miso_i,

  // Telemetry
  output        dbg_rd_beat
);
  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_axi = (|s_awaddr) | (|s_awlen) | (|s_awsize) | (|s_awburst) |
                    (|s_wdata)  | (|s_wstrb) |
                    (|s_araddr[31:24]) | (|s_araddr[1:0]);
  /* verilator lint_on UNUSEDSIGNAL */

  // -------------------------------------------------------------------------
  // 1. Read-Only Flash Write Error Responder (SLVERR)
  // -------------------------------------------------------------------------
  localparam [1:0] FW_IDLE = 2'd0;
  localparam [1:0] FW_W    = 2'd1;
  localparam [1:0] FW_B    = 2'd2;

  reg [1:0] fw_state_r;
  reg [3:0] fw_id_r;

  assign s_awready = (fw_state_r == FW_IDLE);
  assign s_wready  = (fw_state_r == FW_W);
  assign s_bvalid  = (fw_state_r == FW_B);
  assign s_bresp   = 2'b10; // SLVERR: Flash is read-only
  assign s_bid     = fw_id_r;

  // -------------------------------------------------------------------------
  // 2. AXI4 Read State + 4-Word Sliding Sequential Prefetch Queue
  // -------------------------------------------------------------------------
  reg        rd_active_r;
  reg        rd_need_more_r;
  reg [21:0] rd_word_r;
  reg [3:0]  rd_id_r;
  reg [7:0]  rd_len_r;
  reg [7:0]  rd_beat_r;
  reg        rd_incr_r;

  reg        r_valid_r;
  reg [31:0] r_data_r;
  reg        r_last_r;
  reg [3:0]  r_id_r;

  reg        pf_en_r;
  reg [31:0] pf_data_r [0:3];
  reg [1:0]  pf_head_r;
  reg [2:0]  pf_cnt_r;
  reg [22:0] pf_head_word_r;

  // -------------------------------------------------------------------------
  // 3. Direct SPI Mode-0 Engine (64 sck cycles per 32-bit word on flash.v)
  // -------------------------------------------------------------------------
  localparam [2:0] SPI_IDLE  = 3'd0;
  localparam [2:0] SPI_TX    = 3'd1;
  localparam [2:0] SPI_RX    = 3'd2;
  localparam [2:0] SPI_CSH   = 3'd3;
  localparam [2:0] SPI_HOLD  = 3'd4;
  localparam [2:0] SPI_ABORT = 3'd5;

  reg [2:0]  spi_state_r;
  reg        spi_is_pf_r;
  reg [21:0] spi_word_r;
  reg        spi_ss_n_r;
  reg        spi_sck_r;
  reg [31:0] spi_tx_shift_r;
  reg [31:0] spi_rx_shift_r;
  reg [4:0]  spi_bit_cnt_r;

  assign s_arready        = !rd_active_r;
  assign s_rvalid         = r_valid_r;
  assign s_rresp          = 2'b00;
  assign s_rdata          = r_data_r;
  assign s_rlast          = r_last_r;
  assign s_rid            = r_id_r;
  assign dbg_rd_beat      = r_valid_r && s_rready;

  assign xip_spi_active_o = (spi_state_r != SPI_IDLE) && (spi_state_r != SPI_HOLD);
  assign xip_spi_sck_o    = spi_sck_r;
  assign xip_spi_ss_n_o   = spi_ss_n_r;
  assign xip_spi_mosi_o   = spi_tx_shift_r[31];

  // Prefetch queue lookup (23-bit word index prevents wrap at 16 MB boundary 0x40_0000)
  wire [22:0] rd_word_ext  = {1'b0, rd_word_r};
  wire [22:0] pf_diff      = rd_word_ext - pf_head_word_r;
  wire        pf_hit       = (pf_cnt_r != 3'd0) && (rd_word_ext >= pf_head_word_r) &&
                             (pf_diff < {20'd0, pf_cnt_r});
  wire [1:0]  pf_hit_idx   = pf_head_r + pf_diff[1:0];
  wire [2:0]  pf_pop_cnt   = pf_diff[2:0] + 3'd1;
  wire [22:0] pf_tail_word = pf_head_word_r + {20'd0, pf_cnt_r};
  wire [1:0]  pf_tail_idx  = pf_head_r + pf_cnt_r[1:0];

  wire r_can_push      = !r_valid_r || s_rready;
  wire do_pf_hit_pop   = rd_need_more_r && r_can_push && pf_hit;
  wire [31:0] spi_word_le = {
    spi_rx_shift_r[7:0], spi_rx_shift_r[15:8], spi_rx_shift_r[23:16], spi_rx_shift_r[31:24]
  };
  wire spi_pf_mismatch_abort = spi_is_pf_r &&
                               (apb_spi_req_i || (rd_need_more_r && !pf_hit && (spi_word_r != rd_word_r)));
  wire spi_pf_promote        = spi_is_pf_r && !apb_spi_req_i &&
                               rd_need_more_r && !pf_hit && (spi_word_r == rd_word_r);

  always @(posedge clock) begin
    if (reset) begin
      fw_state_r     <= FW_IDLE;
      fw_id_r        <= 4'd0;

      rd_active_r    <= 1'b0;
      rd_need_more_r <= 1'b0;
      rd_word_r      <= 22'd0;
      rd_id_r        <= 4'd0;
      rd_len_r       <= 8'd0;
      rd_beat_r      <= 8'd0;
      rd_incr_r      <= 1'b0;

      r_valid_r      <= 1'b0;
      r_data_r       <= 32'd0;
      r_last_r       <= 1'b0;
      r_id_r         <= 4'd0;

      pf_en_r        <= 1'b0;
      pf_data_r[0]   <= 32'd0;
      pf_data_r[1]   <= 32'd0;
      pf_data_r[2]   <= 32'd0;
      pf_data_r[3]   <= 32'd0;
      pf_head_r      <= 2'd0;
      pf_cnt_r       <= 3'd0;
      pf_head_word_r <= 23'd0;

      spi_state_r    <= SPI_IDLE;
      spi_is_pf_r    <= 1'b0;
      spi_word_r     <= 22'd0;
      spi_ss_n_r     <= 1'b1;
      spi_sck_r      <= 1'b0;
      spi_tx_shift_r <= 32'd0;
      spi_rx_shift_r <= 32'd0;
      spi_bit_cnt_r  <= 5'd0;
    end else begin
      // ---------------------------------------------------------------------
      // Write SLVERR responder
      // ---------------------------------------------------------------------
      case (fw_state_r)
        FW_IDLE: if (s_awvalid) begin
          fw_id_r    <= s_awid;
          fw_state_r <= FW_W;
        end
        FW_W: if (s_wvalid && s_wlast) begin
          fw_state_r <= FW_B;
        end
        FW_B: if (s_bready) begin
          fw_state_r <= FW_IDLE;
        end
        default: fw_state_r <= FW_IDLE;
      endcase

      // ---------------------------------------------------------------------
      // R-channel handshake & AR acceptance
      // ---------------------------------------------------------------------
      if (r_valid_r && s_rready) begin
        r_valid_r <= 1'b0;
        if (r_last_r) begin
          rd_active_r <= 1'b0;
        end
      end

      if (!rd_active_r && s_arvalid) begin
        rd_active_r    <= 1'b1;
        rd_need_more_r <= 1'b1;
        rd_word_r      <= s_araddr[23:2];
        rd_id_r        <= s_arid;
        rd_len_r       <= s_arlen;
        rd_beat_r      <= 8'd0;
        rd_incr_r      <= (s_arburst == 2'b01) && (s_arsize >= 3'd2);
        pf_en_r        <= 1'b1;
      end

      // ---------------------------------------------------------------------
      // Instant Prefetch Queue Hit Delivery (0-wait!)
      // ---------------------------------------------------------------------
      if (do_pf_hit_pop) begin
        r_valid_r      <= 1'b1;
        r_data_r       <= pf_data_r[pf_hit_idx];
        r_last_r       <= (rd_beat_r == rd_len_r);
        r_id_r         <= rd_id_r;
        pf_head_r      <= pf_head_r + pf_pop_cnt[1:0];
        pf_head_word_r <= pf_head_word_r + {20'd0, pf_pop_cnt};
        pf_cnt_r       <= pf_cnt_r - pf_pop_cnt;
        if (rd_beat_r == rd_len_r) begin
          rd_need_more_r <= 1'b0;
        end else begin
          rd_beat_r <= rd_beat_r + 8'd1;
          rd_word_r <= rd_word_r + (rd_incr_r ? 22'd1 : 22'd0);
        end
      end

      // ---------------------------------------------------------------------
      // Direct SPI Engine FSM (64 sck cycles on real flash.v)
      // ---------------------------------------------------------------------
      case (spi_state_r)
        SPI_IDLE: begin
          spi_ss_n_r <= 1'b1;
          spi_sck_r  <= 1'b0;
          if (!apb_spi_req_i) begin
            if (rd_need_more_r && !pf_hit) begin
              // Demand Flash read miss: flush stale prefetch queue and fetch rd_word_r
              pf_head_r      <= 2'd0;
              pf_cnt_r       <= 3'd0;
              pf_head_word_r <= {1'b0, rd_word_r} + 23'd1;
              spi_is_pf_r    <= 1'b0;
              spi_word_r     <= rd_word_r;
              spi_tx_shift_r <= {8'h03, rd_word_r, 2'b00};
              spi_bit_cnt_r  <= 5'd31;
              spi_ss_n_r     <= 1'b0;
              spi_sck_r      <= 1'b0;
              spi_state_r    <= SPI_TX;
            end else if (pf_en_r && (pf_cnt_r < 3'd4) && (pf_tail_word < 23'h40_0000)) begin
              // Background sequential prefetch into tail of 4-word sliding queue
              spi_is_pf_r    <= 1'b1;
              spi_word_r     <= pf_tail_word[21:0];
              spi_tx_shift_r <= {8'h03, pf_tail_word[21:0], 2'b00};
              spi_bit_cnt_r  <= 5'd31;
              spi_ss_n_r     <= 1'b0;
              spi_sck_r      <= 1'b0;
              spi_state_r    <= SPI_TX;
            end
          end
        end

        SPI_TX: begin
          if (spi_pf_promote) begin
            spi_is_pf_r    <= 1'b0;
            pf_head_r      <= 2'd0;
            pf_cnt_r       <= 3'd0;
            pf_head_word_r <= {1'b0, spi_word_r} + 23'd1;
          end
          if (spi_pf_mismatch_abort) begin
            spi_sck_r <= 1'b0;
            if (!spi_sck_r) begin
              spi_ss_n_r  <= 1'b1;
              pf_cnt_r    <= 3'd0;
              spi_state_r <= SPI_IDLE;
            end else begin
              spi_state_r <= SPI_ABORT;
            end
          end else begin
            spi_sck_r <= ~spi_sck_r;
            if (spi_sck_r) begin
              spi_tx_shift_r <= {spi_tx_shift_r[30:0], 1'b0};
              if (spi_bit_cnt_r == 5'd0) begin
                spi_bit_cnt_r <= 5'd31;
                spi_state_r   <= SPI_RX;
              end else begin
                spi_bit_cnt_r <= spi_bit_cnt_r - 5'd1;
              end
            end
          end
        end

        SPI_RX: begin
          if (spi_pf_promote) begin
            spi_is_pf_r    <= 1'b0;
            pf_head_r      <= 2'd0;
            pf_cnt_r       <= 3'd0;
            pf_head_word_r <= {1'b0, spi_word_r} + 23'd1;
          end
          if (spi_pf_mismatch_abort) begin
            spi_sck_r <= 1'b0;
            if (!spi_sck_r) begin
              spi_ss_n_r  <= 1'b1;
              pf_cnt_r    <= 3'd0;
              spi_state_r <= SPI_IDLE;
            end else begin
              spi_state_r <= SPI_ABORT;
            end
          end else begin
            spi_sck_r <= ~spi_sck_r;
            if (!spi_sck_r) begin
              // Sample miso right before posedge sck (flash.v shifts on posedge sck)
              spi_rx_shift_r <= {spi_rx_shift_r[30:0], xip_spi_miso_i};
            end else begin
              if (spi_bit_cnt_r == 5'd0) begin
                spi_state_r <= SPI_CSH;
              end else begin
                spi_bit_cnt_r <= spi_bit_cnt_r - 5'd1;
              end
            end
          end
        end

        SPI_CSH: begin
          spi_ss_n_r <= 1'b1;
          spi_sck_r  <= 1'b0;
          if (!spi_is_pf_r) begin
            // Demand fetch complete: deliver to AXI4 R channel or release SPI bus into SPI_HOLD
            if (r_can_push) begin
              r_valid_r      <= 1'b1;
              r_data_r       <= spi_word_le;
              r_last_r       <= (rd_beat_r == rd_len_r);
              r_id_r         <= rd_id_r;
              pf_head_r      <= 2'd0;
              pf_cnt_r       <= 3'd0;
              pf_head_word_r <= {1'b0, spi_word_r} + 23'd1;
              if (rd_beat_r == rd_len_r) begin
                rd_need_more_r <= 1'b0;
              end else begin
                rd_beat_r <= rd_beat_r + 8'd1;
                rd_word_r <= rd_word_r + (rd_incr_r ? 22'd1 : 22'd0);
              end
              spi_state_r <= SPI_IDLE;
            end else begin
              spi_state_r <= SPI_HOLD;
            end
          end else begin
            // Speculative prefetch complete
            if (rd_need_more_r && !pf_hit && (spi_word_r == rd_word_r)) begin
              if (r_can_push) begin
                r_valid_r      <= 1'b1;
                r_data_r       <= spi_word_le;
                r_last_r       <= (rd_beat_r == rd_len_r);
                r_id_r         <= rd_id_r;
                pf_head_r      <= 2'd0;
                pf_cnt_r       <= 3'd0;
                pf_head_word_r <= {1'b0, spi_word_r} + 23'd1;
                if (rd_beat_r == rd_len_r) begin
                  rd_need_more_r <= 1'b0;
                end else begin
                  rd_beat_r <= rd_beat_r + 8'd1;
                  rd_word_r <= rd_word_r + (rd_incr_r ? 22'd1 : 22'd0);
                end
                spi_state_r <= SPI_IDLE;
              end else begin
                // Promote to demand, release SPI bus, and hold until R channel accepts
                spi_is_pf_r    <= 1'b0;
                pf_head_r      <= 2'd0;
                pf_cnt_r       <= 3'd0;
                pf_head_word_r <= {1'b0, spi_word_r} + 23'd1;
                spi_state_r    <= SPI_HOLD;
              end
            end else if (rd_need_more_r && !pf_hit && (spi_word_r != rd_word_r)) begin
              // CPU demanded a different address: discard and return to IDLE
              pf_cnt_r    <= 3'd0;
              spi_state_r <= SPI_IDLE;
            end else if (({1'b0, spi_word_r} == pf_tail_word) && ((pf_cnt_r < 3'd4) || do_pf_hit_pop)) begin
              // Push into sliding queue tail (simultaneously handles any pf_hit pop!)
              pf_data_r[pf_tail_idx] <= spi_word_le;
              if (do_pf_hit_pop) begin
                pf_cnt_r <= pf_cnt_r - pf_pop_cnt + 3'd1;
              end else begin
                pf_cnt_r <= pf_cnt_r + 3'd1;
              end
              spi_state_r <= SPI_IDLE;
            end else begin
              spi_state_r <= SPI_IDLE;
            end
          end
        end

        SPI_HOLD: begin
          spi_ss_n_r <= 1'b1;
          spi_sck_r  <= 1'b0;
          if (r_can_push) begin
            r_valid_r      <= 1'b1;
            r_data_r       <= spi_word_le;
            r_last_r       <= (rd_beat_r == rd_len_r);
            r_id_r         <= rd_id_r;
            pf_head_r      <= 2'd0;
            pf_cnt_r       <= 3'd0;
            pf_head_word_r <= {1'b0, spi_word_r} + 23'd1;
            if (rd_beat_r == rd_len_r) begin
              rd_need_more_r <= 1'b0;
            end else begin
              rd_beat_r <= rd_beat_r + 8'd1;
              rd_word_r <= rd_word_r + (rd_incr_r ? 22'd1 : 22'd0);
            end
            spi_state_r <= SPI_IDLE;
          end
        end

        SPI_ABORT: begin
          spi_ss_n_r  <= 1'b1;
          spi_sck_r   <= 1'b0;
          pf_cnt_r    <= 3'd0;
          spi_state_r <= SPI_IDLE;
        end

        default: spi_state_r <= SPI_IDLE;
      endcase
    end
  end
endmodule

