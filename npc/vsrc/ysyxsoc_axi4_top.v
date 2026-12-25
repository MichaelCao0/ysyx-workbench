// Real ysyxSoC 2607 AXI4 Hardware Top
// Instantiates:
//   - ysyx_26070001 (rv32e_pipe_top, RESET_PC=0x3000_0000, CACHE_FLASH_EN=1)
//   - Independent AXI4 Read & Write Burst Fragmenters (INCR4 -> single-beat)
//   - AXI4 Crossbar + AXI4SRAM (8 KB @ 0x0202_0000) + AXI4MROM (4 KB @ 0x2000_0000)
//   - AXI4ToAPB Bridge + APB Peripheral Fabric:
//       0x1000_0000..0x1000_0FFF : uart_top_apb (real UART16550)
//       0x1000_1000..0x1000_1FFF : spi_top_apb (SPI regs)
//       0x3000_0000..0x3FFF_FFFF : spi_top_apb (Flash XIP -> real flash + bitrev)
//       0x2000_1000..0x2000_100F : mygpio_top_apb
//       0x2000_2000..0x2000_2007 : mykbd_top_apb
//       0x2100_0000..0x211F_FFFF : myvga_top_apb
//       0x8000_0000..0x807F_FFFF : APB->NMI PSRAMWrapper -> real nmi_psram -> real ESP_PSRAM64H (8 MB QSPI)

import "DPI-C" function void mrom_read(input int raddr, output int rdata);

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
  wire        psram_irq_nc;
  wire [3:1]  psram_nss_unused;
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
  // 2. AXI4 Burst Fragmenter (Independent Read & Write Paths -> Single-Beat)
  // =========================================================================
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
  wire        sb_rready  = (rf_state_r == RF_R) && m_rready;

  assign m_arready = (rf_state_r == RF_IDLE);
  assign m_rvalid  = (rf_state_r == RF_R) && sb_rvalid;
  assign m_rdata   = sb_rdata;
  assign m_rresp   = sb_rresp;
  assign m_rid     = rf_id_r;
  assign m_rlast   = (rf_beat_r == rf_len_r);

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
          if (m_arvalid) begin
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
          if (sb_rvalid && m_rready) begin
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

  // Write Fragmenter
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

  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_m_wlast = m_wlast;
  /* verilator lint_on UNUSEDSIGNAL */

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

  assign m_awready = (wf_state_r == WF_IDLE);
  assign m_wready  = (wf_state_r == WF_W);
  assign m_bvalid  = (wf_state_r == WF_RESP);
  assign m_bresp   = wf_bresp_r;
  assign m_bid     = wf_id_r;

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
          if (m_awvalid) begin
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
          if (m_wvalid) begin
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
          if (m_bready) begin
            wf_state_r <= WF_IDLE;
          end
        end
        default: wf_state_r <= WF_IDLE;
      endcase
    end
  end

  // =========================================================================
  // 3. Address Decoding (ysyxSoC 2607 Memory Map)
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
                   (addr >= 32'h3000_0000 && addr <= 32'h3FFF_FFFF) || // Flash XIP
                   (addr >= 32'h2000_1000 && addr <= 32'h2000_100F) || // MyGPIO
                   (addr >= 32'h2000_2000 && addr <= 32'h2000_2007) || // MyKbd
                   (addr >= 32'h2100_0000 && addr <= 32'h211F_FFFF) || // MyVGA
                   (addr >= 32'h8000_0000 && addr <= 32'h807F_FFFF)) begin // PSRAM 8MB
        decode_axi_slave = SLV_APB;
      end else begin
        decode_axi_slave = SLV_ERR;
      end
    end
  endfunction

  wire [1:0] rd_dec = decode_axi_slave(sb_araddr);
  wire [1:0] wr_dec = decode_axi_slave(sb_awaddr);

  // =========================================================================
  // 4. On-Chip AXI4SRAM (8 KB @ 0x0202_0000..0x0202_1FFF)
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
  // 5. On-Chip AXI4MROM (4 KB @ 0x2000_0000..0x2000_0FFF, DPI-C mrom_read)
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
  // 6. Error Responder for Unmapped Addresses (DECERR)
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
  // 7. AXI4ToAPB Bridge + APB Peripheral Fabric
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

  // APB peripheral decode
  wire sel_uart  = (apb_paddr_r >= 32'h1000_0000 && apb_paddr_r <= 32'h1000_0FFF);
  wire sel_spi   = (apb_paddr_r >= 32'h1000_1000 && apb_paddr_r <= 32'h1000_1FFF) ||
                   (apb_paddr_r >= 32'h3000_0000 && apb_paddr_r <= 32'h3FFF_FFFF);
  wire sel_gpio  = (apb_paddr_r >= 32'h2000_1000 && apb_paddr_r <= 32'h2000_100F);
  wire sel_kbd   = (apb_paddr_r >= 32'h2000_2000 && apb_paddr_r <= 32'h2000_2007);
  wire sel_vga   = (apb_paddr_r >= 32'h2100_0000 && apb_paddr_r <= 32'h211F_FFFF);
  wire sel_psram = (apb_paddr_r >= 32'h8000_0000 && apb_paddr_r <= 32'h807F_FFFF);

  // Peripheral APB return wires
  wire        uart_pready,  uart_pslverr;
  wire [31:0] uart_prdata;
  wire        spi_pready,   spi_pslverr;
  wire [31:0] spi_prdata;
  wire        gpio_pready,  gpio_pslverr;
  wire [31:0] gpio_prdata;
  wire        kbd_pready,   kbd_pslverr;
  wire [31:0] kbd_prdata;
  wire        vga_pready,   vga_pslverr;
  wire [31:0] vga_prdata;
  wire        psram_pready, psram_pslverr;
  wire [31:0] psram_prdata;

  wire apb_pready = sel_uart  ? uart_pready  :
                    sel_spi   ? spi_pready   :
                    sel_gpio  ? gpio_pready  :
                    sel_kbd   ? kbd_pready   :
                    sel_vga   ? vga_pready   :
                    sel_psram ? psram_pready : 1'b1;

  wire [31:0] apb_prdata = sel_uart  ? uart_prdata  :
                           sel_spi   ? spi_prdata   :
                           sel_gpio  ? gpio_prdata  :
                           sel_kbd   ? kbd_prdata   :
                           sel_vga   ? vga_prdata   :
                           sel_psram ? psram_prdata : 32'd0;

  wire apb_pslverr = sel_uart  ? uart_pslverr  :
                     sel_spi   ? spi_pslverr   :
                     sel_gpio  ? gpio_pslverr  :
                     sel_kbd   ? kbd_pslverr   :
                     sel_vga   ? vga_pslverr   :
                     sel_psram ? psram_pslverr : 1'b1;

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
          apb_state_r <= APB_ACCESS;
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
  // 8. Crossbar Latched Read / Write Return Routing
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
  // 9. Real ysyxSoC/perip Peripheral Instantiations
  // =========================================================================

  // 9a. Real UART16550 (0x1000_0000..0x1000_0FFF)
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

  // 9b. Real SPI Controller with XIP FSM + Real Flash & BitRev
  wire       spi_sck, spi_mosi, spi_miso;
  wire [7:0] spi_ss;
  wire       flash_miso, bitrev_miso;

  assign spi_ss_unused = spi_ss[6:1];

  spi_top_apb #(
    .flash_addr_start (32'h3000_0000),
    .flash_addr_end   (32'h3FFF_FFFF),
    .spi_ss_num       (8)
  ) u_spi (
    .clock       (clock),
    .reset       (reset),
    .in_paddr    (apb_paddr_r),
    .in_psel     (apb_psel_any && sel_spi),
    .in_penable  (apb_penable),
    .in_pprot    (3'b001),
    .in_pwrite   (apb_pwrite_r),
    .in_pwdata   (apb_pwdata_r),
    .in_pstrb    (apb_pstrb_r),
    .in_pready   (spi_pready),
    .in_prdata   (spi_prdata),
    .in_pslverr  (spi_pslverr),
    .spi_sck     (spi_sck),
    .spi_ss      (spi_ss),
    .spi_mosi    (spi_mosi),
    .spi_miso    (spi_miso),
    .spi_irq_out (spi_irq_nc)
  );

  flash u_flash (
    .sck  (spi_sck),
    .ss   (spi_ss[0]),
    .mosi (spi_mosi),
    .miso (flash_miso)
  );

  bitrev u_bitrev (
    .sck  (spi_sck),
    .ss   (spi_ss[7]),
    .mosi (spi_mosi),
    .miso (bitrev_miso)
  );

  assign spi_miso = flash_miso & bitrev_miso;

  // 9c. Real MyGPIO (0x2000_1000..0x2000_100F)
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

  // 9d. Real MyKbd (0x2000_2000..0x2000_2007)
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

  // 9e. Real MyVGA (0x2100_0000..0x211F_FFFF)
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

  // 9f. Real APB->NMI PSRAMWrapper + Real nmi_psram + Real QSPI ESP_PSRAM64H (8 MB @ 0x8000_0000)
  reg        psram_active_r;
  reg [31:0] psram_addr_r;
  reg [31:0] psram_wdata_r;
  reg [3:0]  psram_wstrb_r;

  wire        psram_nmi_ready;
  wire [31:0] psram_nmi_rdata;
  wire        psram_sck;
  wire [3:0]  psram_nss;
  wire [3:0]  psram_io_oe;
  wire [3:0]  psram_io_di;
  wire [3:0]  psram_io_do;
  wire [3:0]  psram_dio;

  assign psram_nss_unused = psram_nss[3:1];

  wire psram_setup = apb_psel_any && sel_psram && !apb_penable;

  always @(posedge clock) begin
    if (reset) begin
      psram_active_r <= 1'b0;
      psram_addr_r   <= 32'd0;
      psram_wdata_r  <= 32'd0;
      psram_wstrb_r  <= 4'd0;
    end else begin
      if (!psram_active_r) begin
        if (psram_setup) begin
          psram_active_r <= 1'b1;
          // Map 0x8000_0000..0x807F_FFFF -> 0x4000_0000..0x407F_FFFF (chip 0 of nmi_psram)
          psram_addr_r   <= {8'h40, 1'b0, apb_paddr_r[22:2], 2'b00};
          psram_wdata_r  <= apb_pwdata_r;
          psram_wstrb_r  <= apb_pwrite_r ? apb_pstrb_r : 4'd0;
        end
      end else begin
        if (psram_nmi_ready) begin
          psram_active_r <= 1'b0;
        end
      end
    end
  end

  assign psram_pready  = !psram_active_r || psram_nmi_ready;
  assign psram_prdata  = psram_nmi_rdata;
  assign psram_pslverr = 1'b0;

  nmi_psram #(.nss(4)) u_nmi_psram (
    .clk_i         (clock),
    .rst_n_i       (!reset),
    .nmi_valid     (psram_active_r),
    .nmi_addr      (psram_addr_r),
    .nmi_wdata     (psram_wdata_r),
    .nmi_wstrb     (psram_wstrb_r),
    .nmi_rdata     (psram_nmi_rdata),
    .nmi_ready     (psram_nmi_ready),
    .psram_sck_o   (psram_sck),
    .psram_nss_o   (psram_nss),
    .psram_io_oe_o (psram_io_oe),
    .psram_io_di_i (psram_io_di),
    .psram_io_do_o (psram_io_do),
    .psram_irq_o   (psram_irq_nc)
  );

  tc_io_tri_pad u_psram_pad0 (.pad(psram_dio[0]), .c2p(psram_io_do[0]), .c2p_en(psram_io_oe[0]), .p2c(psram_io_di[0]));
  tc_io_tri_pad u_psram_pad1 (.pad(psram_dio[1]), .c2p(psram_io_do[1]), .c2p_en(psram_io_oe[1]), .p2c(psram_io_di[1]));
  tc_io_tri_pad u_psram_pad2 (.pad(psram_dio[2]), .c2p(psram_io_do[2]), .c2p_en(psram_io_oe[2]), .p2c(psram_io_di[2]));
  tc_io_tri_pad u_psram_pad3 (.pad(psram_dio[3]), .c2p(psram_io_do[3]), .c2p_en(psram_io_oe[3]), .p2c(psram_io_di[3]));

  ESP_PSRAM64H #(.ID(0)) u_psram_chip (
    .sclk (psram_sck),
    .csn  (psram_nss[0]),
    .sio  (psram_dio)
  );

  // =========================================================================
  // 10. SoC Telemetry & PSRAM Write Snoop
  // =========================================================================
  reg        uart_dlab_r;
  reg [15:0] uart_dl_r;
  wire uart_lcr_wr = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite_r && (apb_paddr_r[2:0] == 3'd3);
  wire uart_dll_wr = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite_r && (apb_paddr_r[2:0] == 3'd0) && uart_dlab_r;
  wire uart_dlm_wr = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                     apb_pwrite_r && (apb_paddr_r[2:0] == 3'd1) && uart_dlab_r;

  wire psram_apb_fire = apb_psel_any && sel_psram && apb_penable && psram_pready;
  wire spi_xip_fire   = apb_psel_any && sel_spi && apb_penable && spi_pready &&
                        !apb_pwrite_r && (apb_paddr_r[31:28] == 4'h3);
  wire uart_tx_fire   = apb_psel_any && sel_uart && apb_penable && uart_pready &&
                        apb_pwrite_r && (apb_paddr_r[2:0] == 3'd0) && !uart_dlab_r;

  wire vga_fb_wr      = apb_psel_any && sel_vga && apb_penable && vga_pready &&
                        apb_pwrite_r && (apb_paddr_r[20:2] < 19'd120000);

  assign dbg_vga_wr_valid   = vga_fb_wr;
  assign dbg_vga_wr_idx     = apb_paddr_r[18:2];
  assign dbg_vga_wr_data    = apb_pwdata_r;
  assign dbg_vga_wr_strb    = apb_pstrb_r;

  assign dbg_psram_wr_valid = psram_apb_fire && apb_pwrite_r;
  assign dbg_psram_wr_addr  = {apb_paddr_r[31:2], 2'b00};
  assign dbg_psram_wr_data  = apb_pwdata_r;
  assign dbg_psram_wr_strb  = apb_pstrb_r;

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
      if (uart_lcr_wr)                      uart_dlab_r     <= apb_pwdata_r[31];
      if (uart_dll_wr)                      uart_dl_r[7:0]  <= apb_pwdata_r[7:0];
      if (uart_dlm_wr)                      uart_dl_r[15:8] <= apb_pwdata_r[15:8];
      if (spi_xip_fire)                     flash_xip_cnt_r <= flash_xip_cnt_r + 64'd1;
      if (psram_apb_fire && !apb_pwrite_r)  psram_rd_cnt_r  <= psram_rd_cnt_r  + 64'd1;
      if (psram_apb_fire &&  apb_pwrite_r)  psram_wr_cnt_r  <= psram_wr_cnt_r  + 64'd1;
      if (uart_tx_fire)                     uart_tx_cnt_r   <= uart_tx_cnt_r   + 64'd1;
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
