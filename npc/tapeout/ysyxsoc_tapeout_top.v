// =============================================================================
// Single-File Tapeout Real ysyxSoC Integration Top (ysyxsoc_tapeout_top.v)
//
// Proves that the EXACT UNMODIFIED single-file npc/tapeout/ysyx_26070001.v
// (exact 61 cpu-interface.md ports, OPEN_ADDR_SPACE=1, io_interrupt -> MEIP,
// MARCHID=32'h018dc9d1, RESET_PC=32'h3000_0000) drops directly into real
// ysyxSoC hardware with:
//   - Official ysyxSoC/src/amba/AXI4ToAPB.scala-exact coupled-handshake bridge
//     (awready = wready = !accept_read && (state == S_IDLE) && awvalid && wvalid)
//     connected directly to ysyx_26070001's boundary pins (zero write decoupling!)
//   - Real ysyxSoC/perip/* chips:
//       * flash.v (SPI Mode-0 Flash XIP @ 0x3000_0000..0x3FFF_FFFF)
//       * ESP_PSRAM64H.sv + 4x tc_io_tri_pad (8 MB QSPI PSRAM @ 0x8000_0000..0x807F_FFFF)
//       * uart_top_apb.v (real 8N1 UART16550 @ 0x1000_0000..0x1000_0FFF)
//       * spi_top_apb.v + bitrev.v (@ 0x1000_1000..0x1000_1FFF)
//       * mygpio_top_apb.v (@ 0x2000_1000..0x2000_100F)
//       * mykbd_top_apb.v (@ 0x2000_2000..0x2000_2007)
//       * myvga_top_apb.v (@ 0x2100_0000..0x211F_FFFF)
//   - External SoC CLINT @ 0x0200_0000..0x0200_FFFF (APB)
//   - External SoC PLIC  @ 0x0C00_0000..0x0C3F_FFFF (APB -> ysyx_26070001.io_interrupt)
//   - On-chip AXI4SRAM (8 KB @ 0x0202_0000..0x0202_1FFF) & AXI4MROM (4 KB @ 0x2000_0000..0x2000_0FFF)
// =============================================================================

import "DPI-C" function void mrom_read(input int raddr, output int rdata);

module ysyxsoc_tapeout_top (
  input          clock,
  /* verilator lint_off SYNCASYNCNET */
  input          reset,
  /* verilator lint_on SYNCASYNCNET */

  // External SoC Hardware Pins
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

  // Read-only wire taps of ysyx_26070001's exact 61 boundary pins for online AXI4 protocol checker
  output         mon_io_interrupt,
  output         mon_m_awready,
  output         mon_m_awvalid,
  output [31:0]  mon_m_awaddr,
  output [3:0]   mon_m_awid,
  output [7:0]   mon_m_awlen,
  output [2:0]   mon_m_awsize,
  output [1:0]   mon_m_awburst,
  output         mon_m_wready,
  output         mon_m_wvalid,
  output [31:0]  mon_m_wdata,
  output [3:0]   mon_m_wstrb,
  output         mon_m_wlast,
  output         mon_m_bready,
  output         mon_m_bvalid,
  output [1:0]   mon_m_bresp,
  output [3:0]   mon_m_bid,
  output         mon_m_arready,
  output         mon_m_arvalid,
  output [31:0]  mon_m_araddr,
  output [3:0]   mon_m_arid,
  output [7:0]   mon_m_arlen,
  output [2:0]   mon_m_arsize,
  output [1:0]   mon_m_arburst,
  output         mon_m_rready,
  output         mon_m_rvalid,
  output [1:0]   mon_m_rresp,
  output [31:0]  mon_m_rdata,
  output         mon_m_rlast,
  output [3:0]   mon_m_rid,
  output         mon_s_awready,
  output         mon_s_wready,
  output         mon_s_bvalid,
  output         mon_s_arready,
  output         mon_s_rvalid,

  // SoC Bus & Peripheral Telemetry (strictly outside ysyx_26070001)
  output         mon_apb_coupled_wr,
  output         mon_apb_protocol_err,
  output [15:0]  mon_uart_dl,
  output         mon_uart_tx_valid,
  output [7:0]   mon_uart_tx_data,
  output [63:0]  mon_uart_tx_writes,
  output [31:0]  mon_fb_syncs,
  output [31:0]  mon_nonzero_pixels,
  output         mon_psram_wr_valid,
  output [31:0]  mon_psram_wr_addr,
  output [31:0]  mon_psram_wr_data,
  output [3:0]   mon_psram_wr_strb,
  output [63:0]  mon_flash_xip_reads,
  output [63:0]  mon_psram_reads,
  output [63:0]  mon_psram_writes,
  output [63:0]  mon_clint_reads,
  output [63:0]  mon_clint_writes,
  output [63:0]  mon_plic_reads,
  output [63:0]  mon_plic_writes,
  output [63:0]  mon_apb_reads,
  output [63:0]  mon_apb_writes
);

  // =========================================================================
  // 1. EXACT UNMODIFIED Single-File Tapeout CPU (ysyx_26070001, 61 ports only)
  // =========================================================================
  wire        plic_irq_o;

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
    .io_interrupt      (plic_irq_o),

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
    .io_slave_rid      (s_rid_nc)
  );

  // Boundary monitor wire taps
  assign mon_io_interrupt = plic_irq_o;
  assign mon_m_awready    = m_awready;
  assign mon_m_awvalid    = m_awvalid;
  assign mon_m_awaddr     = m_awaddr;
  assign mon_m_awid       = m_awid;
  assign mon_m_awlen      = m_awlen;
  assign mon_m_awsize     = m_awsize;
  assign mon_m_awburst    = m_awburst;
  assign mon_m_wready     = m_wready;
  assign mon_m_wvalid     = m_wvalid;
  assign mon_m_wdata      = m_wdata;
  assign mon_m_wstrb      = m_wstrb;
  assign mon_m_wlast      = m_wlast;
  assign mon_m_bready     = m_bready;
  assign mon_m_bvalid     = m_bvalid;
  assign mon_m_bresp      = m_bresp;
  assign mon_m_bid        = m_bid;
  assign mon_m_arready    = m_arready;
  assign mon_m_arvalid    = m_arvalid;
  assign mon_m_araddr     = m_araddr;
  assign mon_m_arid       = m_arid;
  assign mon_m_arlen      = m_arlen;
  assign mon_m_arsize     = m_arsize;
  assign mon_m_arburst    = m_arburst;
  assign mon_m_rready     = m_rready;
  assign mon_m_rvalid     = m_rvalid;
  assign mon_m_rresp      = m_rresp;
  assign mon_m_rdata      = m_rdata;
  assign mon_m_rlast      = m_rlast;
  assign mon_m_rid        = m_rid;
  assign mon_s_awready    = s_awready_nc;
  assign mon_s_wready     = s_wready_nc;
  assign mon_s_bvalid     = s_bvalid_nc;
  assign mon_s_arready    = s_arready_nc;
  assign mon_s_rvalid     = s_rvalid_nc;

  // =========================================================================
  // 2. Top-Level AXI4 Crossbar (PSRAM | Flash XIP | Direct Coupled APB | MISC)
  //
  // Single-beat APB & MISC targets connect WITHOUT a write-decoupling
  // fragmenter, so ysyx_26070001's boundary pins directly face the exact
  // ysyxSoC/AXI4ToAPB coupled handshake: awready = wready = (awvalid && wvalid)!
  // =========================================================================
  localparam [1:0] TOP_PSRAM = 2'd0;
  localparam [1:0] TOP_FLASH = 2'd1;
  localparam [1:0] TOP_APB   = 2'd2;
  localparam [1:0] TOP_MISC  = 2'd3;

  function [1:0] decode_top_slave;
    input [31:0] addr;
    begin
      if (addr >= 32'h8000_0000 && addr <= 32'h807F_FFFF) begin
        decode_top_slave = TOP_PSRAM;
      end else if (addr >= 32'h3000_0000 && addr <= 32'h3FFF_FFFF) begin
        decode_top_slave = TOP_FLASH;
      end else if ((addr >= 32'h0200_0000 && addr <= 32'h0200_FFFF) || // External SoC CLINT
                   (addr >= 32'h0C00_0000 && addr <= 32'h0C3F_FFFF) || // External SoC PLIC
                   (addr >= 32'h1000_0000 && addr <= 32'h1000_0FFF) || // UART16550
                   (addr >= 32'h1000_1000 && addr <= 32'h1000_1FFF) || // SPI APB regs
                   (addr >= 32'h2000_1000 && addr <= 32'h2000_100F) || // MyGPIO
                   (addr >= 32'h2000_2000 && addr <= 32'h2000_2007) || // MyKbd
                   (addr >= 32'h2100_0000 && addr <= 32'h211F_FFFF)) begin // MyVGA
        decode_top_slave = TOP_APB;
      end else begin
        decode_top_slave = TOP_MISC;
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

  wire        apb_arready, apb_rvalid, apb_rlast;
  wire [1:0]  apb_rresp;
  wire [31:0] apb_rdata;
  wire [3:0]  apb_rid;
  wire        apb_awready, apb_wready, apb_bvalid;
  wire [1:0]  apb_bresp;
  wire [3:0]  apb_bid;

  wire        misc_arready, misc_rvalid, misc_rlast;
  wire [1:0]  misc_rresp;
  wire [31:0] misc_rdata;
  wire [3:0]  misc_rid;
  wire        misc_awready, misc_wready, misc_bvalid;
  wire [1:0]  misc_bresp;
  wire [3:0]  misc_bid;

  wire top_arready_mux = (top_ar_dec == TOP_PSRAM) ? psram_arready :
                         (top_ar_dec == TOP_FLASH) ? flash_arready :
                         (top_ar_dec == TOP_APB)   ? apb_arready   : misc_arready;

  wire top_awready_mux = (top_aw_dec == TOP_PSRAM) ? psram_awready :
                         (top_aw_dec == TOP_FLASH) ? flash_awready :
                         (top_aw_dec == TOP_APB)   ? apb_awready   : misc_awready;

  wire top_coupled_wready_mux = (top_aw_dec == TOP_APB)  ? apb_wready  :
                                (top_aw_dec == TOP_MISC) ? misc_wready : 1'b0;

  wire top_active_wready_mux  = (top_wr_sel_r == TOP_PSRAM) ? psram_wready :
                                (top_wr_sel_r == TOP_FLASH) ? flash_wready : 1'b0;

  assign m_arready = !top_rd_active_r && top_arready_mux;
  assign m_awready = !top_wr_active_r && top_awready_mux;
  assign m_wready  = !top_wr_active_r ? (m_awvalid ? top_coupled_wready_mux : 1'b0)
                                      : top_active_wready_mux;

  assign m_rvalid  = !top_rd_active_r ? 1'b0 :
                     (top_rd_sel_r == TOP_PSRAM) ? psram_rvalid :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rvalid :
                     (top_rd_sel_r == TOP_APB)   ? apb_rvalid   : misc_rvalid;
  assign m_rresp   = (top_rd_sel_r == TOP_PSRAM) ? psram_rresp  :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rresp  :
                     (top_rd_sel_r == TOP_APB)   ? apb_rresp    : misc_rresp;
  assign m_rdata   = (top_rd_sel_r == TOP_PSRAM) ? psram_rdata  :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rdata  :
                     (top_rd_sel_r == TOP_APB)   ? apb_rdata    : misc_rdata;
  assign m_rlast   = (top_rd_sel_r == TOP_PSRAM) ? psram_rlast  :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rlast  :
                     (top_rd_sel_r == TOP_APB)   ? apb_rlast    : misc_rlast;
  assign m_rid     = (top_rd_sel_r == TOP_PSRAM) ? psram_rid    :
                     (top_rd_sel_r == TOP_FLASH) ? flash_rid    :
                     (top_rd_sel_r == TOP_APB)   ? apb_rid      : misc_rid;

  assign m_bvalid  = !top_wr_active_r ? 1'b0 :
                     (top_wr_sel_r == TOP_PSRAM) ? psram_bvalid :
                     (top_wr_sel_r == TOP_FLASH) ? flash_bvalid :
                     (top_wr_sel_r == TOP_APB)   ? apb_bvalid   : misc_bvalid;
  assign m_bresp   = (top_wr_sel_r == TOP_PSRAM) ? psram_bresp  :
                     (top_wr_sel_r == TOP_FLASH) ? flash_bresp  :
                     (top_wr_sel_r == TOP_APB)   ? apb_bresp    : misc_bresp;
  assign m_bid     = (top_wr_sel_r == TOP_PSRAM) ? psram_bid    :
                     (top_wr_sel_r == TOP_FLASH) ? flash_bid    :
                     (top_wr_sel_r == TOP_APB)   ? apb_bid      : misc_bid;

  always @(posedge clock) begin
    if (reset) begin
      top_rd_active_r <= 1'b0;
      top_rd_sel_r    <= TOP_APB;
      top_wr_active_r <= 1'b0;
      top_wr_sel_r    <= TOP_APB;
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

  psram_axi4_qspi_tp u_psram_axi4 (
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
    .dbg_wr_valid  (mon_psram_wr_valid),
    .dbg_wr_addr   (mon_psram_wr_addr),
    .dbg_wr_data   (mon_psram_wr_data),
    .dbg_wr_strb   (mon_psram_wr_strb),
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

  flash_xip_axi4_spi_tp u_flash_xip (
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
  // 5. Official ysyxSoC/src/amba/AXI4ToAPB.scala-Exact Coupled APB Bridge
  // =========================================================================
  wire        apb_psel;
  wire        apb_penable;
  wire        apb_pwrite;
  wire [31:0] apb_paddr;
  wire [2:0]  apb_pprot;
  wire [31:0] apb_pwdata;
  wire [3:0]  apb_pstrb;
  wire        apb_pready;
  wire [31:0] apb_prdata;
  wire        apb_pslverr;
  wire        apb_accept_rd_pulse;
  wire        apb_accept_wr_pulse;

  wire sel_clint = (apb_paddr >= 32'h0200_0000 && apb_paddr <= 32'h0200_FFFF);
  wire sel_plic  = (apb_paddr >= 32'h0C00_0000 && apb_paddr <= 32'h0C3F_FFFF);
  wire sel_uart  = (apb_paddr >= 32'h1000_0000 && apb_paddr <= 32'h1000_0FFF);
  wire sel_spi   = (apb_paddr >= 32'h1000_1000 && apb_paddr <= 32'h1000_1FFF);
  wire sel_gpio  = (apb_paddr >= 32'h2000_1000 && apb_paddr <= 32'h2000_100F);
  wire sel_kbd   = (apb_paddr >= 32'h2000_2000 && apb_paddr <= 32'h2000_2007);
  wire sel_vga   = (apb_paddr >= 32'h2100_0000 && apb_paddr <= 32'h211F_FFFF);

  assign apb_spi_wants_flash = (apb_psel && sel_spi) || !apb_spi_ss[0];

  axi4_to_apb_official u_axi4_to_apb (
    .clock             (clock),
    .reset             (reset),
    .s_arready         (apb_arready),
    .s_arvalid         (m_arvalid && !top_rd_active_r && (top_ar_dec == TOP_APB)),
    .s_araddr          (m_araddr),
    .s_arid            (m_arid),
    .s_arlen           (m_arlen),
    .s_arsize          (m_arsize),
    .s_rready          (m_rready && top_rd_active_r && (top_rd_sel_r == TOP_APB)),
    .s_rvalid          (apb_rvalid),
    .s_rresp           (apb_rresp),
    .s_rdata           (apb_rdata),
    .s_rlast           (apb_rlast),
    .s_rid             (apb_rid),
    .s_awready         (apb_awready),
    .s_awvalid         (m_awvalid && !top_wr_active_r && (top_aw_dec == TOP_APB)),
    .s_awaddr          (m_awaddr),
    .s_awid            (m_awid),
    .s_awlen           (m_awlen),
    .s_awsize          (m_awsize),
    .s_wready          (apb_wready),
    .s_wvalid          (m_wvalid && !top_wr_active_r && m_awvalid && (top_aw_dec == TOP_APB)),
    .s_wdata           (m_wdata),
    .s_wstrb           (m_wstrb),
    .s_bready          (m_bready && top_wr_active_r && (top_wr_sel_r == TOP_APB)),
    .s_bvalid          (apb_bvalid),
    .s_bresp           (apb_bresp),
    .s_bid             (apb_bid),
    .stall_setup_i     (sel_spi && xip_spi_active),
    .m_psel            (apb_psel),
    .m_penable         (apb_penable),
    .m_pwrite          (apb_pwrite),
    .m_paddr           (apb_paddr),
    .m_pprot           (apb_pprot),
    .m_pwdata          (apb_pwdata),
    .m_pstrb           (apb_pstrb),
    .m_pready          (apb_pready),
    .m_prdata          (apb_prdata),
    .m_pslverr         (apb_pslverr),
    .mon_accept_rd     (apb_accept_rd_pulse),
    .mon_accept_wr     (apb_accept_wr_pulse),
    .mon_protocol_err  (mon_apb_protocol_err)
  );

  assign mon_apb_coupled_wr = apb_accept_wr_pulse;

  // APB peripheral return wires
  wire        clint_pready, clint_pslverr, clint_timer_irq;
  wire [31:0] clint_prdata;
  wire        plic_pready, plic_pslverr;
  wire [31:0] plic_prdata;
  wire        uart_pready, uart_pslverr;
  wire [31:0] uart_prdata;
  wire        spi_pready_raw, spi_pslverr;
  wire [31:0] spi_prdata;
  wire        gpio_pready, gpio_pslverr;
  wire [31:0] gpio_prdata;
  wire        kbd_pready, kbd_pslverr;
  wire [31:0] kbd_prdata;
  wire        vga_pready, vga_pslverr;
  wire [31:0] vga_prdata;

  wire spi_pready = !xip_spi_active && spi_pready_raw;

  assign apb_pready = sel_clint ? clint_pready :
                      sel_plic  ? plic_pready  :
                      sel_uart  ? uart_pready  :
                      sel_spi   ? spi_pready   :
                      sel_gpio  ? gpio_pready  :
                      sel_kbd   ? kbd_pready   :
                      sel_vga   ? vga_pready   : 1'b1;

  assign apb_prdata = sel_clint ? clint_prdata :
                      sel_plic  ? plic_prdata  :
                      sel_uart  ? uart_prdata  :
                      sel_spi   ? spi_prdata   :
                      sel_gpio  ? gpio_prdata  :
                      sel_kbd   ? kbd_prdata   :
                      sel_vga   ? vga_prdata   : 32'd0;

  assign apb_pslverr = sel_clint ? clint_pslverr :
                       sel_plic  ? plic_pslverr  :
                       sel_uart  ? uart_pslverr  :
                       sel_spi   ? spi_pslverr   :
                       sel_gpio  ? gpio_pslverr  :
                       sel_kbd   ? kbd_pslverr   :
                       sel_vga   ? vga_pslverr   : 1'b1;

  // =========================================================================
  // 6. External SoC CLINT (0x0200_0000) & External SoC PLIC (0x0C00_0000)
  // =========================================================================
  soc_clint_apb u_clint (
    .clock       (clock),
    .reset       (reset),
    .in_paddr    (apb_paddr),
    .in_psel     (apb_psel && sel_clint),
    .in_penable  (apb_penable),
    .in_pprot    (apb_pprot),
    .in_pwrite   (apb_pwrite),
    .in_pwdata   (apb_pwdata),
    .in_pstrb    (apb_pstrb),
    .in_pready   (clint_pready),
    .in_prdata   (clint_prdata),
    .in_pslverr  (clint_pslverr),
    .clint_irq_o (clint_timer_irq)
  );

  soc_plic_apb u_plic (
    .clock       (clock),
    .reset       (reset),
    .in_paddr    (apb_paddr),
    .in_psel     (apb_psel && sel_plic),
    .in_penable  (apb_penable),
    .in_pprot    (apb_pprot),
    .in_pwrite   (apb_pwrite),
    .in_pwdata   (apb_pwdata),
    .in_pstrb    (apb_pstrb),
    .in_pready   (plic_pready),
    .in_prdata   (plic_prdata),
    .in_pslverr  (plic_pslverr),
    .irq_src1_i  (clint_timer_irq),
    .plic_irq_o  (plic_irq_o)
  );

  // =========================================================================
  // 7. Real ysyxSoC/perip Peripheral Chips
  // =========================================================================
  uart_top_apb u_uart (
    .reset      (reset),
    .clock      (clock),
    .in_psel    (apb_psel && sel_uart),
    .in_penable (apb_penable),
    .in_pprot   (apb_pprot),
    .in_pready  (uart_pready),
    .in_pslverr (uart_pslverr),
    .in_paddr   (apb_paddr),
    .in_pwrite  (apb_pwrite),
    .in_prdata  (uart_prdata),
    .in_pwdata  (apb_pwdata),
    .in_pstrb   (apb_pstrb),
    .uart_rx    (uart_rx),
    .uart_tx    (uart_tx)
  );

  assign spi_ss_unused = apb_spi_ss[6:1];

  spi_top_apb #(
    .flash_addr_start (32'h3000_0000),
    .flash_addr_end   (32'h3FFF_FFFF),
    .spi_ss_num       (8)
  ) u_spi (
    .clock       (clock),
    .reset       (reset),
    .in_paddr    (apb_paddr),
    .in_psel     (apb_psel && sel_spi && !xip_spi_active),
    .in_penable  (apb_penable && !xip_spi_active),
    .in_pprot    (apb_pprot),
    .in_pwrite   (apb_pwrite),
    .in_pwdata   (apb_pwdata),
    .in_pstrb    (apb_pstrb),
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

  mygpio_top_apb u_gpio (
    .clock      (clock),
    .reset      (reset),
    .in_paddr   (apb_paddr),
    .in_psel    (apb_psel && sel_gpio),
    .in_penable (apb_penable),
    .in_pprot   (apb_pprot),
    .in_pwrite  (apb_pwrite),
    .in_pwdata  (apb_pwdata),
    .in_pstrb   (apb_pstrb),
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

  mykbd_top_apb u_kbd (
    .clock      (clock),
    .reset      (reset),
    .in_paddr   (apb_paddr),
    .in_psel    (apb_psel && sel_kbd),
    .in_penable (apb_penable),
    .in_pprot   (apb_pprot),
    .in_pwrite  (apb_pwrite),
    .in_pwdata  (apb_pwdata),
    .in_pstrb   (apb_pstrb),
    .in_pready  (kbd_pready),
    .in_prdata  (kbd_prdata),
    .in_pslverr (kbd_pslverr),
    .kbd_clk    (kbd_clk),
    .kbd_data   (kbd_data)
  );

  myvga_top_apb u_vga (
    .clock              (clock),
    .reset              (reset),
    .in_paddr           (apb_paddr),
    .in_psel            (apb_psel && sel_vga),
    .in_penable         (apb_penable),
    .in_pprot           (apb_pprot),
    .in_pwrite          (apb_pwrite),
    .in_pwdata          (apb_pwdata),
    .in_pstrb           (apb_pstrb),
    .in_pready          (vga_pready),
    .in_prdata          (vga_prdata),
    .in_pslverr         (vga_pslverr),
    .vga_r              (vga_r),
    .vga_g              (vga_g),
    .vga_b              (vga_b),
    .vga_hsync          (vga_hsync),
    .vga_vsync          (vga_vsync),
    .vga_valid          (vga_valid),
    .dbg_fb_syncs       (mon_fb_syncs),
    .dbg_nonzero_pixels (mon_nonzero_pixels)
  );

  // =========================================================================
  // 8. On-Chip Single-Beat AXI4SRAM (8 KB), AXI4MROM (4 KB), Unmapped DECERR
  //    (Also uses coupled AWVALID && WVALID acceptance)
  // =========================================================================
  reg [31:0] sram_mem [0:2047];
  integer sram_i;
  initial begin
    for (sram_i = 0; sram_i < 2048; sram_i = sram_i + 1) begin
      sram_mem[sram_i] = 32'd0;
    end
  end

  wire misc_arvalid_in = m_arvalid && !top_rd_active_r && (top_ar_dec == TOP_MISC);
  wire misc_rready_in  = m_rready  &&  top_rd_active_r && (top_rd_sel_r == TOP_MISC);
  wire misc_awvalid_in = m_awvalid && !top_wr_active_r && (top_aw_dec == TOP_MISC);
  wire misc_wvalid_in  = m_wvalid  && !top_wr_active_r && m_awvalid && (top_aw_dec == TOP_MISC);
  wire misc_bready_in  = m_bready  &&  top_wr_active_r && (top_wr_sel_r == TOP_MISC);

  wire ar_is_sram = (m_araddr >= 32'h0202_0000 && m_araddr <= 32'h0202_1FFF);
  wire ar_is_mrom = (m_araddr >= 32'h2000_0000 && m_araddr <= 32'h2000_0FFF);
  wire aw_is_sram = (m_awaddr >= 32'h0202_0000 && m_awaddr <= 32'h0202_1FFF);
  wire aw_is_mrom = (m_awaddr >= 32'h2000_0000 && m_awaddr <= 32'h2000_0FFF);

  reg        misc_rvalid_r;
  reg [31:0] misc_rdata_r;
  reg [1:0]  misc_rresp_r;
  reg [3:0]  misc_rid_r;

  reg        misc_bvalid_r;
  reg [1:0]  misc_bresp_r;
  reg [3:0]  misc_bid_r;

  wire [10:0] sram_ridx = m_araddr[12:2];
  wire [10:0] sram_widx = m_awaddr[12:2];
  wire [31:0] sram_old  = sram_mem[sram_widx];
  wire [31:0] sram_new  = {
    m_wstrb[3] ? m_wdata[31:24] : sram_old[31:24],
    m_wstrb[2] ? m_wdata[23:16] : sram_old[23:16],
    m_wstrb[1] ? m_wdata[15:8]  : sram_old[15:8],
    m_wstrb[0] ? m_wdata[7:0]   : sram_old[7:0]
  };

  wire misc_accept_rd = !misc_rvalid_r && misc_arvalid_in;
  wire misc_accept_wr = !misc_bvalid_r && misc_awvalid_in && misc_wvalid_in;

  assign misc_arready = misc_accept_rd;
  assign misc_rvalid  = misc_rvalid_r;
  assign misc_rdata   = misc_rdata_r;
  assign misc_rresp   = misc_rresp_r;
  assign misc_rlast   = 1'b1;
  assign misc_rid     = misc_rid_r;

  assign misc_awready = misc_accept_wr;
  assign misc_wready  = misc_accept_wr;
  assign misc_bvalid  = misc_bvalid_r;
  assign misc_bresp   = misc_bresp_r;
  assign misc_bid     = misc_bid_r;

  always @(posedge clock) begin
    if (reset) begin
      misc_rvalid_r <= 1'b0;
      misc_rdata_r  <= 32'd0;
      misc_rresp_r  <= 2'b00;
      misc_rid_r    <= 4'd0;
      misc_bvalid_r <= 1'b0;
      misc_bresp_r  <= 2'b00;
      misc_bid_r    <= 4'd0;
    end else begin
      if (misc_rvalid_r && misc_rready_in) begin
        misc_rvalid_r <= 1'b0;
      end else if (misc_accept_rd) begin
        misc_rvalid_r <= 1'b1;
        misc_rid_r    <= m_arid;
        if (ar_is_sram) begin
          misc_rdata_r <= sram_mem[sram_ridx];
          misc_rresp_r <= 2'b00;
        end else if (ar_is_mrom) begin
          mrom_read({m_araddr[31:2], 2'b00}, misc_rdata_r);
          misc_rresp_r <= 2'b00;
        end else begin
          misc_rdata_r <= 32'd0;
          misc_rresp_r <= 2'b11; // DECERR
        end
      end

      if (misc_bvalid_r && misc_bready_in) begin
        misc_bvalid_r <= 1'b0;
      end else if (misc_accept_wr) begin
        misc_bvalid_r <= 1'b1;
        misc_bid_r    <= m_awid;
        if (aw_is_sram) begin
          sram_mem[sram_widx] <= sram_new;
          misc_bresp_r        <= 2'b00;
        end else if (aw_is_mrom) begin
          misc_bresp_r        <= 2'b10; // SLVERR
        end else begin
          misc_bresp_r        <= 2'b11; // DECERR
        end
      end
    end
  end

  // =========================================================================
  // 9. SoC Bus & UART Telemetry (strictly outside ysyx_26070001)
  // =========================================================================
  reg        uart_dlab_r;
  reg [15:0] uart_dl_r;
  wire uart_lcr_wr = apb_psel && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite && (apb_paddr[2:0] == 3'd3);
  wire uart_dll_wr = apb_psel && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite && (apb_paddr[2:0] == 3'd0) && uart_dlab_r;
  wire uart_dlm_wr = apb_psel && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite && (apb_paddr[2:0] == 3'd1) && uart_dlab_r;
  wire uart_tx_fire = apb_psel && sel_uart && apb_penable && uart_pready &&
                      apb_pwrite && (apb_paddr[2:0] == 3'd0) && !uart_dlab_r;

  wire clint_rd_fire = apb_psel && sel_clint && apb_penable && clint_pready && !apb_pwrite;
  wire clint_wr_fire = apb_psel && sel_clint && apb_penable && clint_pready &&  apb_pwrite;
  wire plic_rd_fire  = apb_psel && sel_plic  && apb_penable && plic_pready  && !apb_pwrite;
  wire plic_wr_fire  = apb_psel && sel_plic  && apb_penable && plic_pready  &&  apb_pwrite;

  reg [63:0] flash_xip_cnt_r;
  reg [63:0] psram_rd_cnt_r;
  reg [63:0] psram_wr_cnt_r;
  reg [63:0] uart_tx_cnt_r;
  reg [63:0] clint_rd_cnt_r;
  reg [63:0] clint_wr_cnt_r;
  reg [63:0] plic_rd_cnt_r;
  reg [63:0] plic_wr_cnt_r;
  reg [63:0] apb_rd_cnt_r;
  reg [63:0] apb_wr_cnt_r;

  always @(posedge clock) begin
    if (reset) begin
      uart_dlab_r     <= 1'b0;
      uart_dl_r       <= 16'd0;
      flash_xip_cnt_r <= 64'd0;
      psram_rd_cnt_r  <= 64'd0;
      psram_wr_cnt_r  <= 64'd0;
      uart_tx_cnt_r   <= 64'd0;
      clint_rd_cnt_r  <= 64'd0;
      clint_wr_cnt_r  <= 64'd0;
      plic_rd_cnt_r   <= 64'd0;
      plic_wr_cnt_r   <= 64'd0;
      apb_rd_cnt_r    <= 64'd0;
      apb_wr_cnt_r    <= 64'd0;
    end else begin
      if (uart_lcr_wr)         uart_dlab_r     <= apb_pwdata[31];
      if (uart_dll_wr)         uart_dl_r[7:0]  <= apb_pwdata[7:0];
      if (uart_dlm_wr)         uart_dl_r[15:8] <= apb_pwdata[15:8];
      if (flash_xip_rd_beat)   flash_xip_cnt_r <= flash_xip_cnt_r + 64'd1;
      if (psram_rd_beat)       psram_rd_cnt_r  <= psram_rd_cnt_r  + 64'd1;
      if (psram_wr_beat)       psram_wr_cnt_r  <= psram_wr_cnt_r  + 64'd1;
      if (uart_tx_fire)        uart_tx_cnt_r   <= uart_tx_cnt_r   + 64'd1;
      if (clint_rd_fire)       clint_rd_cnt_r  <= clint_rd_cnt_r  + 64'd1;
      if (clint_wr_fire)       clint_wr_cnt_r  <= clint_wr_cnt_r  + 64'd1;
      if (plic_rd_fire)        plic_rd_cnt_r   <= plic_rd_cnt_r   + 64'd1;
      if (plic_wr_fire)        plic_wr_cnt_r   <= plic_wr_cnt_r   + 64'd1;
      if (apb_accept_rd_pulse) apb_rd_cnt_r    <= apb_rd_cnt_r    + 64'd1;
      if (apb_accept_wr_pulse) apb_wr_cnt_r    <= apb_wr_cnt_r    + 64'd1;
    end
  end

  assign mon_uart_dl         = uart_dl_r;
  assign mon_uart_tx_valid   = uart_tx_fire;
  assign mon_uart_tx_data    = apb_pwdata[7:0];
  assign mon_uart_tx_writes  = uart_tx_cnt_r;
  assign mon_flash_xip_reads = flash_xip_cnt_r;
  assign mon_psram_reads     = psram_rd_cnt_r;
  assign mon_psram_writes    = psram_wr_cnt_r;
  assign mon_clint_reads     = clint_rd_cnt_r;
  assign mon_clint_writes    = clint_wr_cnt_r;
  assign mon_plic_reads      = plic_rd_cnt_r;
  assign mon_plic_writes     = plic_wr_cnt_r;
  assign mon_apb_reads       = apb_rd_cnt_r;
  assign mon_apb_writes      = apb_wr_cnt_r;
endmodule

// =============================================================================
// Official ysyxSoC/src/amba/AXI4ToAPB.scala-Exact Coupled-Handshake Bridge
//
// Matches AXI4ToAPB.scala 1-for-1:
//   - States: S_IDLE -> S_BUF -> S_INFLIGHT -> (S_WAIT if !rready/!bready)
//   - accept_read  = (state == S_IDLE) && s_arvalid
//   - accept_write = !accept_read && (state == S_IDLE) && s_awvalid && s_wvalid
//   - s_arready = accept_read; s_awready = accept_write; s_wready = accept_write
//   - Flags mon_protocol_err if arlen!=0, awlen!=0, arsize>2, or awsize>2
// =============================================================================
/* verilator lint_off DECLFILENAME */
module axi4_to_apb_official (
/* verilator lint_on DECLFILENAME */
  input         clock,
  input         reset,

  output        s_arready,
  input         s_arvalid,
  input  [31:0] s_araddr,
  input  [3:0]  s_arid,
  input  [7:0]  s_arlen,
  input  [2:0]  s_arsize,

  input         s_rready,
  output        s_rvalid,
  output [1:0]  s_rresp,
  output [31:0] s_rdata,
  output        s_rlast,
  output [3:0]  s_rid,

  output        s_awready,
  input         s_awvalid,
  input  [31:0] s_awaddr,
  input  [3:0]  s_awid,
  input  [7:0]  s_awlen,
  input  [2:0]  s_awsize,

  output        s_wready,
  input         s_wvalid,
  input  [31:0] s_wdata,
  input  [3:0]  s_wstrb,

  input         s_bready,
  output        s_bvalid,
  output [1:0]  s_bresp,
  output [3:0]  s_bid,

  input         stall_setup_i,

  output        m_psel,
  output        m_penable,
  output        m_pwrite,
  output [31:0] m_paddr,
  output [2:0]  m_pprot,
  output [31:0] m_pwdata,
  output [3:0]  m_pstrb,
  input         m_pready,
  input  [31:0] m_prdata,
  input         m_pslverr,

  output        mon_accept_rd,
  output        mon_accept_wr,
  output        mon_protocol_err
);
  localparam [1:0] S_IDLE     = 2'd0;
  localparam [1:0] S_BUF      = 2'd1;
  localparam [1:0] S_INFLIGHT = 2'd2;
  localparam [1:0] S_WAIT     = 2'd3;

  reg [1:0]  state_r;
  reg        is_write_r;
  reg [3:0]  rid_r;
  reg [3:0]  bid_r;
  reg [31:0] araddr_r;
  reg [31:0] awaddr_r;
  reg [31:0] wdata_r;
  reg [3:0]  wstrb_r;
  reg [31:0] rdata_hold_r;
  reg [1:0]  resp_hold_r;
  reg        proto_err_r;

  wire accept_read  = (state_r == S_IDLE) && s_arvalid;
  wire accept_write = !accept_read && (state_r == S_IDLE) && s_awvalid && s_wvalid;

  wire [1:0] live_resp = m_pslverr ? 2'b10 : 2'b00;
  wire       in_flight = (state_r == S_INFLIGHT);

  assign s_arready = accept_read;
  assign s_awready = accept_write;
  assign s_wready  = accept_write;

  assign m_psel    = (state_r == S_BUF) || in_flight;
  assign m_penable = in_flight;
  assign m_pwrite  = is_write_r;
  assign m_paddr   = is_write_r ? awaddr_r : araddr_r;
  assign m_pprot   = 3'b001;
  assign m_pwdata  = wdata_r;
  assign m_pstrb   = is_write_r ? wstrb_r : 4'b0000;

  assign s_rvalid  = !is_write_r && ((in_flight && m_pready) || (state_r == S_WAIT));
  assign s_rdata   = in_flight ? m_prdata  : rdata_hold_r;
  assign s_rresp   = in_flight ? live_resp : resp_hold_r;
  assign s_rid     = rid_r;
  assign s_rlast   = 1'b1;

  assign s_bvalid  = is_write_r && ((in_flight && m_pready) || (state_r == S_WAIT));
  assign s_bresp   = in_flight ? live_resp : resp_hold_r;
  assign s_bid     = bid_r;

  assign mon_accept_rd    = accept_read;
  assign mon_accept_wr    = accept_write;
  assign mon_protocol_err = proto_err_r;

  wire r_fire = s_rvalid && s_rready;
  wire b_fire = s_bvalid && s_bready;

  wire bad_ar = s_arvalid && ((s_arlen != 8'd0) || (s_arsize > 3'd2));
  wire bad_aw = s_awvalid && ((s_awlen != 8'd0) || (s_awsize > 3'd2));

  always @(posedge clock) begin
    if (reset) begin
      state_r      <= S_IDLE;
      is_write_r   <= 1'b0;
      rid_r        <= 4'd0;
      bid_r        <= 4'd0;
      araddr_r     <= 32'd0;
      awaddr_r     <= 32'd0;
      wdata_r      <= 32'd0;
      wstrb_r      <= 4'd0;
      rdata_hold_r <= 32'd0;
      resp_hold_r  <= 2'b00;
      proto_err_r  <= 1'b0;
    end else begin
      if (bad_ar || bad_aw) begin
        proto_err_r <= 1'b1;
      end

      case (state_r)
        S_IDLE: begin
          if (accept_read) begin
            is_write_r <= 1'b0;
            rid_r      <= s_arid;
            araddr_r   <= s_araddr;
            state_r    <= S_BUF;
          end else if (accept_write) begin
            is_write_r <= 1'b1;
            bid_r      <= s_awid;
            awaddr_r   <= s_awaddr;
            wdata_r    <= s_wdata;
            wstrb_r    <= s_wstrb;
            state_r    <= S_BUF;
          end
        end

        S_BUF: begin
          if (!stall_setup_i) begin
            state_r <= S_INFLIGHT;
          end
        end

        S_INFLIGHT: begin
          if (m_pready) begin
            rdata_hold_r <= m_prdata;
            resp_hold_r  <= live_resp;
            if (r_fire || b_fire) begin
              state_r <= S_IDLE;
            end else begin
              state_r <= S_WAIT;
            end
          end
        end

        S_WAIT: begin
          if (r_fire || b_fire) begin
            state_r <= S_IDLE;
          end
        end

        default: state_r <= S_IDLE;
      endcase
    end
  end
endmodule

// =============================================================================
// External SoC CLINT (APB Slave @ 0x0200_0000..0x0200_FFFF)
//   - 0x0200_0000 / 0x0200_BFF8 : mtime[31:0]  (increments +1 per clock)
//   - 0x0200_0004 / 0x0200_BFFC : mtime[63:32]
//   - 0x0200_4000               : mtimecmp[31:0]
//   - 0x0200_4004               : mtimecmp[63:32]
// =============================================================================
/* verilator lint_off DECLFILENAME */
module soc_clint_apb (
/* verilator lint_on DECLFILENAME */
  input         clock,
  input         reset,
  input  [31:0] in_paddr,
  input         in_psel,
  input         in_penable,
  input  [2:0]  in_pprot,
  input         in_pwrite,
  input  [31:0] in_pwdata,
  input  [3:0]  in_pstrb,
  output        in_pready,
  output [31:0] in_prdata,
  output        in_pslverr,
  output        clint_irq_o
);
  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_clint = (|in_paddr[31:16]) | (|in_paddr[1:0]) | (|in_pprot);
  /* verilator lint_on UNUSEDSIGNAL */

  reg [63:0] mtime_r;
  reg [63:0] mtimecmp_r;

  wire [13:0] word_off = in_paddr[15:2];
  wire apb_wr = in_psel && in_penable && in_pwrite;

  function [31:0] merge_bytes;
    input [31:0] old_v;
    input [31:0] new_v;
    input [3:0]  strb;
    begin
      merge_bytes = {
        strb[3] ? new_v[31:24] : old_v[31:24],
        strb[2] ? new_v[23:16] : old_v[23:16],
        strb[1] ? new_v[15:8]  : old_v[15:8],
        strb[0] ? new_v[7:0]   : old_v[7:0]
      };
    end
  endfunction

  always @(posedge clock) begin
    if (reset) begin
      mtime_r    <= 64'd0;
      mtimecmp_r <= 64'hFFFF_FFFF_FFFF_FFFF;
    end else begin
      mtime_r <= mtime_r + 64'd1;
      if (apb_wr) begin
        case (word_off)
          14'h0000,
          14'h2FFE: mtime_r[31:0]     <= merge_bytes(mtime_r[31:0],     in_pwdata, in_pstrb);
          14'h0001,
          14'h2FFF: mtime_r[63:32]    <= merge_bytes(mtime_r[63:32],    in_pwdata, in_pstrb);
          14'h1000: mtimecmp_r[31:0]  <= merge_bytes(mtimecmp_r[31:0],  in_pwdata, in_pstrb);
          14'h1001: mtimecmp_r[63:32] <= merge_bytes(mtimecmp_r[63:32], in_pwdata, in_pstrb);
          default: ;
        endcase
      end
    end
  end

  reg [31:0] rdata_mux;
  always @(*) begin
    case (word_off)
      14'h0000,
      14'h2FFE: rdata_mux = mtime_r[31:0];
      14'h0001,
      14'h2FFF: rdata_mux = mtime_r[63:32];
      14'h1000: rdata_mux = mtimecmp_r[31:0];
      14'h1001: rdata_mux = mtimecmp_r[63:32];
      default:  rdata_mux = 32'd0;
    endcase
  end

  assign in_pready   = 1'b1;
  assign in_pslverr  = 1'b0;
  assign in_prdata   = in_psel ? rdata_mux : 32'd0;
  assign clint_irq_o = (mtime_r >= mtimecmp_r);
endmodule

// =============================================================================
// External SoC PLIC (SiFive-Compatible APB Slave @ 0x0C00_0000..0x0C3F_FFFF)
//   - 0x0C00_0004 : priority[1] (3-bit, Source 1 = external CLINT timer IRQ)
//   - 0x0C00_0008 : priority[2] (3-bit, Source 2 = SW-triggerable external IRQ)
//   - 0x0C00_1000 : pending     (bit 1 = src1 level, bit 2 = src2 R/W pending)
//   - 0x0C00_2000 : enable      (M-mode context 0 enable bits [2:1])
//   - 0x0C20_0000 : threshold   (M-mode context 0 priority threshold [2:0])
//   - 0x0C20_0004 : claim / complete (R: claim highest-prio ID, W: complete ID)
//   - Drives plic_irq_o -> ysyx_26070001.io_interrupt (MEIP, mcause=0x8000_000B)
// =============================================================================
/* verilator lint_off DECLFILENAME */
module soc_plic_apb (
/* verilator lint_on DECLFILENAME */
  input         clock,
  input         reset,
  input  [31:0] in_paddr,
  input         in_psel,
  input         in_penable,
  input  [2:0]  in_pprot,
  input         in_pwrite,
  input  [31:0] in_pwdata,
  input  [3:0]  in_pstrb,
  output        in_pready,
  output [31:0] in_prdata,
  output        in_pslverr,
  input         irq_src1_i,
  output        plic_irq_o
);
  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_plic = (|in_paddr[31:22]) | (|in_paddr[1:0]) | (|in_pprot) |
                     (|in_pwdata[31:3]) | (|in_pstrb[3:1]);
  /* verilator lint_on UNUSEDSIGNAL */

  reg [2:0] prio1_r;
  reg [2:0] prio2_r;
  reg       sw_pend2_r;
  reg [2:1] enable_r;
  reg [2:0] thresh_r;
  reg [2:1] claimed_r;

  wire src1_elig = irq_src1_i && enable_r[1] && !claimed_r[1] && (prio1_r > thresh_r);
  wire src2_elig = sw_pend2_r && enable_r[2] && !claimed_r[2] && (prio2_r > thresh_r);

  wire [31:0] best_id = (src1_elig && (!src2_elig || (prio1_r >= prio2_r))) ? 32'd1 :
                        src2_elig ? 32'd2 : 32'd0;

  wire [19:0] word_off = in_paddr[21:2];
  wire apb_wr = in_psel && in_penable &&  in_pwrite && in_pstrb[0];
  wire apb_rd = in_psel && in_penable && !in_pwrite;

  always @(posedge clock) begin
    if (reset) begin
      prio1_r    <= 3'd0;
      prio2_r    <= 3'd0;
      sw_pend2_r <= 1'b0;
      enable_r   <= 2'b00;
      thresh_r   <= 3'd0;
      claimed_r  <= 2'b00;
    end else begin
      if (apb_wr) begin
        case (word_off)
          20'h00001: prio1_r    <= in_pwdata[2:0];
          20'h00002: prio2_r    <= in_pwdata[2:0];
          20'h00400: sw_pend2_r <= in_pwdata[2];
          20'h00800: enable_r   <= in_pwdata[2:1];
          20'h80000: thresh_r   <= in_pwdata[2:0];
          20'h80001: begin
            if (in_pwdata[2:0] == 3'd1) claimed_r[1] <= 1'b0;
            if (in_pwdata[2:0] == 3'd2) claimed_r[2] <= 1'b0;
          end
          default: ;
        endcase
      end else if (apb_rd && (word_off == 20'h80001)) begin
        if (best_id == 32'd1) begin
          claimed_r[1] <= 1'b1;
        end else if (best_id == 32'd2) begin
          claimed_r[2] <= 1'b1;
          sw_pend2_r   <= 1'b0;
        end
      end
    end
  end

  reg [31:0] rdata_mux;
  always @(*) begin
    case (word_off)
      20'h00001: rdata_mux = {29'd0, prio1_r};
      20'h00002: rdata_mux = {29'd0, prio2_r};
      20'h00400: rdata_mux = {29'd0, sw_pend2_r, irq_src1_i, 1'b0};
      20'h00800: rdata_mux = {29'd0, enable_r, 1'b0};
      20'h80000: rdata_mux = {29'd0, thresh_r};
      20'h80001: rdata_mux = best_id;
      default:   rdata_mux = 32'd0;
    endcase
  end

  assign in_pready  = 1'b1;
  assign in_pslverr = 1'b0;
  assign in_prdata  = in_psel ? rdata_mux : 32'd0;
  assign plic_irq_o = src1_elig || src2_elig;
endmodule

// =============================================================================
// Submodule A: Synthesizable AXI4-Burst-to-QSPI PSRAM Controller
// Drives real tc_io_tri_pad -> ESP_PSRAM64H QSPI pins (sck, csn, dio[3:0])
// =============================================================================
/* verilator lint_off DECLFILENAME */
module psram_axi4_qspi_tp (
/* verilator lint_on DECLFILENAME */
  input         clock,
  input         reset,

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

  output        psram_sck_o,
  output        psram_csn_o,
  output [3:0]  psram_io_oe_o,
  input  [3:0]  psram_io_di_i,
  output [3:0]  psram_io_do_o,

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

  wire [15:0] wr_flat_strb = {
    (wr_beats_r > 3'd3) ? wr_buf_strb_r[3] : 4'b0000,
    (wr_beats_r > 3'd2) ? wr_buf_strb_r[2] : 4'b0000,
    (wr_beats_r > 3'd1) ? wr_buf_strb_r[1] : 4'b0000,
    (wr_beats_r > 3'd0) ? wr_buf_strb_r[0] : 4'b0000
  };

  wire [18:0] wr_line          = wr_base_addr_r[22:4];
  wire [18:0] wr_line_next     = wr_line + 19'd1;
  wire        wr_spans_next    = (wr_base_addr_r[3:2] != 2'b00);
  wire [18:0] rd_pend_line     = rd_addr_r[22:4];
  wire [18:0] rd_new_ar_line   = s_araddr[22:4];
  wire        rd_pend_line_hz  = (rd_pend_line == wr_line) ||
                                 (wr_spans_next && (rd_pend_line == wr_line_next));
  wire        rd_new_ar_hz     = (rd_new_ar_line == wr_line) ||
                                 (wr_spans_next && (rd_new_ar_line == wr_line_next));

  wire wr_rd_hazard      = (wr_state_r == WR_PEND) && rd_pend_r && rd_pend_line_hz;
  wire wr_new_ar_hazard  = (wr_state_r == WR_PEND) && !rd_pend_r && s_arvalid && rd_new_ar_hz;
  wire wr_collect_hazard = (wr_state_r == WR_DATA) && rd_pend_r && rd_pend_line_hz;
  wire new_ar_collect_hz = (wr_state_r == WR_DATA) && !rd_pend_r && s_arvalid && rd_new_ar_hz;
  wire new_ar_launch_ok  = !rd_pend_r && s_arvalid && !wr_new_ar_hazard && !new_ar_collect_hz;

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
          if (wr_flat_strb[bi] && (!wr_no_merge || (bi[3:2] == wr_run_start[3:2]))) begin
            wr_run_end = bi[3:0];
          end else begin
            wr_found_end = 1'b1;
          end
        end
      end
    end
  end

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
        end

        WR_B: begin
          if (s_bready) begin
            wr_state_r <= WR_IDLE;
          end
        end

        default: wr_state_r <= WR_IDLE;
      endcase

      case (phy_state_r)
        PHY_INIT_WAIT: begin
          sclk_r <= 1'b0;
          csn_r  <= 1'b1;
          oe_r   <= 1'b0;
          if (init_wait_r != 3'd0) begin
            init_wait_r <= init_wait_r - 3'd1;
          end else begin
            init_step_r  <= 2'd0;
            init_shift_r <= 8'h66;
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
            init_shift_r <= 8'h99;
            phy_state_r  <= PHY_INIT_CS;
          end else if (init_step_r == 2'd1) begin
            init_step_r  <= 2'd2;
            init_shift_r <= 8'h35;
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
            csn_r       <= 1'b0;
            oe_r        <= 1'b1;
            ca_shift_r  <= {8'hEB, rd_addr_r[23:2], 2'b00};
            cnt_r       <= 6'd7;
            rd_word_r   <= 32'd0;
            phy_state_r <= PHY_RD_CA;
          end else if (new_ar_launch_ok) begin
            csn_r       <= 1'b0;
            oe_r        <= 1'b1;
            ca_shift_r  <= {8'hEB, 1'b0, s_araddr[22:2], 2'b00};
            cnt_r       <= 6'd7;
            rd_word_r   <= 32'd0;
            phy_state_r <= PHY_RD_CA;
          end else if (wr_state_r == WR_PEND) begin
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

        PHY_RD_CA: begin
          sclk_r <= ~sclk_r;
          if (sclk_r) begin
            ca_shift_r <= {ca_shift_r[27:0], 4'h0};
            if (cnt_r == 6'd0) begin
              oe_r        <= 1'b0;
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
// Drives real flash.v pins (sck, ss, mosi, miso) with Mode-0 SPI 0x03 transfers
// =============================================================================
/* verilator lint_off DECLFILENAME */
module flash_xip_axi4_spi_tp (
/* verilator lint_on DECLFILENAME */
  input         clock,
  input         reset,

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

  input         apb_spi_req_i,
  output        xip_spi_active_o,
  output        xip_spi_sck_o,
  output        xip_spi_ss_n_o,
  output        xip_spi_mosi_o,
  input         xip_spi_miso_i,

  output        dbg_rd_beat
);
  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_axi = (|s_awaddr) | (|s_awlen) | (|s_awsize) | (|s_awburst) |
                    (|s_wdata)  | (|s_wstrb) |
                    (|s_araddr[31:24]) | (|s_araddr[1:0]);
  /* verilator lint_on UNUSEDSIGNAL */

  localparam [1:0] FW_IDLE = 2'd0;
  localparam [1:0] FW_W    = 2'd1;
  localparam [1:0] FW_B    = 2'd2;

  reg [1:0] fw_state_r;
  reg [3:0] fw_id_r;

  assign s_awready = (fw_state_r == FW_IDLE);
  assign s_wready  = (fw_state_r == FW_W);
  assign s_bvalid  = (fw_state_r == FW_B);
  assign s_bresp   = 2'b10;
  assign s_bid     = fw_id_r;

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

      case (spi_state_r)
        SPI_IDLE: begin
          spi_ss_n_r <= 1'b1;
          spi_sck_r  <= 1'b0;
          if (!apb_spi_req_i) begin
            if (rd_need_more_r && !pf_hit) begin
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
                spi_is_pf_r    <= 1'b0;
                pf_head_r      <= 2'd0;
                pf_cnt_r       <= 3'd0;
                pf_head_word_r <= {1'b0, spi_word_r} + 23'd1;
                spi_state_r    <= SPI_HOLD;
              end
            end else if (rd_need_more_r && !pf_hit && (spi_word_r != rd_word_r)) begin
              pf_cnt_r    <= 3'd0;
              spi_state_r <= SPI_IDLE;
            end else if (({1'b0, spi_word_r} == pf_tail_word) && ((pf_cnt_r < 3'd4) || do_pf_hit_pop)) begin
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
