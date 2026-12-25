`timescale 1ns/1ns
module tb_netlist;
  localparam [31:0] RAM_BASE   = 32'h8000_0000;
  localparam [31:0] RAM_WORDS  = 8192; // 32 KB (0x8000_0000 .. 0x8000_7FFF)
  localparam [31:0] WATCH_ADDR = 32'h1000_0000;
  localparam [31:0] PASS_MAGIC = 32'h600D_CAFE;

  reg clock = 1'b0;
  reg reset = 1'b1;
  always #5 clock = ~clock;

  // AXI4 Master signals from DUT
  wire        m_awvalid;
  wire [31:0] m_awaddr;
  wire [3:0]  m_awid;
  wire [7:0]  m_awlen;
  wire [2:0]  m_awsize;
  wire [1:0]  m_awburst;
  reg         m_awready = 1'b0;

  wire        m_wvalid;
  wire [31:0] m_wdata;
  wire [3:0]  m_wstrb;
  wire        m_wlast;
  reg         m_wready = 1'b0;

  wire        m_bready;
  reg         m_bvalid = 1'b0;
  reg  [1:0]  m_bresp  = 2'b00;
  reg  [3:0]  m_bid    = 4'd0;

  wire        m_arvalid;
  wire [31:0] m_araddr;
  wire [3:0]  m_arid;
  wire [7:0]  m_arlen;
  wire [2:0]  m_arsize;
  wire [1:0]  m_arburst;
  reg         m_arready = 1'b0;

  wire        m_rready;
  reg         m_rvalid = 1'b0;
  reg  [1:0]  m_rresp  = 2'b00;
  reg  [31:0] m_rdata  = 32'd0;
  reg         m_rlast  = 1'b0;
  reg  [3:0]  m_rid    = 4'd0;

  rv32e_pipe_asic_top dut (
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

    .io_slave_awready  (),
    .io_slave_awvalid  (1'b0),
    .io_slave_awaddr   (32'd0),
    .io_slave_awid     (4'd0),
    .io_slave_awlen    (8'd0),
    .io_slave_awsize   (3'd0),
    .io_slave_awburst  (2'd0),

    .io_slave_wready   (),
    .io_slave_wvalid   (1'b0),
    .io_slave_wdata    (32'd0),
    .io_slave_wstrb    (4'd0),
    .io_slave_wlast    (1'b0),

    .io_slave_bready   (1'b0),
    .io_slave_bvalid   (),
    .io_slave_bresp    (),
    .io_slave_bid      (),

    .io_slave_arready  (),
    .io_slave_arvalid  (1'b0),
    .io_slave_araddr   (32'd0),
    .io_slave_arid     (4'd0),
    .io_slave_arlen    (8'd0),
    .io_slave_arsize   (3'd0),
    .io_slave_arburst  (2'd0),

    .io_slave_rready   (1'b0),
    .io_slave_rvalid   (),
    .io_slave_rresp    (),
    .io_slave_rdata    (),
    .io_slave_rlast    (),
    .io_slave_rid      ()
  );

  // Backing memory
  reg [31:0] mem [0:RAM_WORDS-1];
  integer init_i;

  // Independent Read Channel FSM (supports AXI4 INCR bursts)
  reg        r_active  = 1'b0;
  reg [31:0] r_addr    = 32'd0;
  reg [7:0]  r_rem     = 8'd0;
  reg [2:0]  r_size    = 3'd2;
  reg [3:0]  r_id      = 4'd0;

  // Independent Write Channel FSM (supports AXI4 INCR bursts)
  reg        w_active  = 1'b0;
  reg [31:0] w_addr    = 32'd0;
  reg [7:0]  w_rem     = 8'd0;
  reg [2:0]  w_size    = 3'd2;
  reg [3:0]  w_id      = 4'd0;

  // Counters and watch state
  integer cyc          = 0;
  integer ar_cnt       = 0;
  integer aw_cnt       = 0;
  integer r_beats      = 0;
  integer w_beats      = 0;
  integer xz_errors    = 0;
  reg        watch_hit = 1'b0;
  reg [31:0] watch_val = 32'd0;

  function [31:0] mem_read(input [31:0] addr);
    reg [31:0] widx;
    begin
      if (addr >= RAM_BASE && addr < (RAM_BASE + (RAM_WORDS << 2))) begin
        widx = (addr - RAM_BASE) >> 2;
        mem_read = mem[widx[12:0]];
      end else begin
        mem_read = 32'd0;
      end
    end
  endfunction

  task mem_write(input [31:0] addr, input [31:0] data, input [3:0] strb);
    reg [31:0] widx;
    reg [31:0] cur;
    begin
      if (addr == WATCH_ADDR) begin
        watch_hit <= 1'b1;
        watch_val <= data;
      end else if (addr >= RAM_BASE && addr < (RAM_BASE + (RAM_WORDS << 2))) begin
        widx = (addr - RAM_BASE) >> 2;
        cur = mem[widx[12:0]];
        if (strb[0]) cur[7:0]   = data[7:0];
        if (strb[1]) cur[15:8]  = data[15:8];
        if (strb[2]) cur[23:16] = data[23:16];
        if (strb[3]) cur[31:24] = data[31:24];
        mem[widx[12:0]] <= cur;
      end
    end
  endtask

  always @(posedge clock) begin
    if (reset) begin
      m_arready <= 1'b0;
      m_rvalid  <= 1'b0;
      m_rresp   <= 2'b00;
      m_rdata   <= 32'd0;
      m_rlast   <= 1'b0;
      m_rid     <= 4'd0;
      r_active  <= 1'b0;

      m_awready <= 1'b0;
      m_wready  <= 1'b0;
      m_bvalid  <= 1'b0;
      m_bresp   <= 2'b00;
      m_bid     <= 4'd0;
      w_active  <= 1'b0;
    end else begin
      cyc <= cyc + 1;

      // 4-state X/Z integrity checks on all active AXI4 master outputs
      if (m_awvalid === 1'bx || m_awvalid === 1'bz ||
          m_wvalid  === 1'bx || m_wvalid  === 1'bz ||
          m_arvalid === 1'bx || m_arvalid === 1'bz ||
          m_bready  === 1'bx || m_bready  === 1'bz ||
          m_rready  === 1'bx || m_rready  === 1'bz) begin
        xz_errors <= xz_errors + 1;
      end
      if (m_arvalid === 1'b1 && ((^m_araddr === 1'bx) || (^m_arlen === 1'bx) || (^m_arsize === 1'bx))) begin
        xz_errors <= xz_errors + 1;
      end
      if (m_awvalid === 1'b1 && ((^m_awaddr === 1'bx) || (^m_awlen === 1'bx) || (^m_awsize === 1'bx))) begin
        xz_errors <= xz_errors + 1;
      end
      if (m_wvalid === 1'b1 && ((^m_wdata === 1'bx) || (^m_wstrb === 1'bx) || (^m_wlast === 1'bx))) begin
        xz_errors <= xz_errors + 1;
      end

      // --- Read Channel ---
      if (!r_active) begin
        m_arready <= 1'b1;
        m_rvalid  <= 1'b0;
        m_rlast   <= 1'b0;
        if (m_arvalid && m_arready) begin
          ar_cnt    <= ar_cnt + 1;
          m_arready <= 1'b0;
          r_active  <= 1'b1;
          r_addr    <= m_araddr;
          r_rem     <= m_arlen;
          r_size    <= m_arsize;
          r_id      <= m_arid;
          m_rvalid  <= 1'b1;
          m_rresp   <= 2'b00;
          m_rid     <= m_arid;
          m_rdata   <= mem_read(m_araddr);
          m_rlast   <= (m_arlen == 8'd0);
        end
      end else begin
        if (m_rvalid && m_rready) begin
          r_beats <= r_beats + 1;
          if (r_rem == 8'd0) begin
            r_active  <= 1'b0;
            m_rvalid  <= 1'b0;
            m_rlast   <= 1'b0;
            m_arready <= 1'b1;
          end else begin
            r_addr   <= r_addr + (32'd1 << r_size);
            r_rem    <= r_rem - 8'd1;
            m_rdata  <= mem_read(r_addr + (32'd1 << r_size));
            m_rlast  <= (r_rem == 8'd1);
          end
        end
      end

      // --- Write Channel ---
      if (!w_active && !m_bvalid) begin
        m_awready <= 1'b1;
        m_wready  <= 1'b0;
        if (m_awvalid && m_awready) begin
          aw_cnt    <= aw_cnt + 1;
          m_awready <= 1'b0;
          m_wready  <= 1'b1;
          w_active  <= 1'b1;
          w_addr    <= m_awaddr;
          w_rem     <= m_awlen;
          w_size    <= m_awsize;
          w_id      <= m_awid;
        end
      end else if (w_active) begin
        if (m_wvalid && m_wready) begin
          w_beats <= w_beats + 1;
          mem_write(w_addr, m_wdata, m_wstrb);
          if (m_wlast || w_rem == 8'd0) begin
            w_active <= 1'b0;
            m_wready <= 1'b0;
            m_bvalid <= 1'b1;
            m_bresp  <= 2'b00;
            m_bid    <= w_id;
          end else begin
            w_addr <= w_addr + (32'd1 << w_size);
            w_rem  <= w_rem - 8'd1;
          end
        end
      end else if (m_bvalid) begin
        if (m_bready) begin
          m_bvalid  <= 1'b0;
          m_awready <= 1'b1;
        end
      end
    end
  end

  initial begin
    for (init_i = 0; init_i < RAM_WORDS; init_i = init_i + 1) begin
      mem[init_i] = 32'd0;
    end
    $readmemh("program.hex", mem);

    reset = 1'b1;
    repeat (64) @(posedge clock);
    reset = 1'b0;

    begin : sim_loop
      integer k;
      for (k = 0; k < 20000; k = k + 1) begin
        @(posedge clock);
        if (watch_hit) begin
          repeat (20) @(posedge clock);
          disable sim_loop;
        end
      end
    end

    if (watch_hit && (watch_val === PASS_MAGIC) && (xz_errors == 0) &&
        (mem[32'h00002000 >> 2] === 32'hef223344) &&
        (mem[32'h00002004 >> 2] === 32'h556677be) &&
        (mem[32'h00002008 >> 2] === 32'h99cafecc) &&
        (mem[32'h0000200c >> 2] === 32'hddeeff00) &&
        (mem[32'h00002100 >> 2] === 32'ha5a55a5a)) begin
      $display("IVERILOG 4STATE PASS sentinel=0x%08x cycles=%0d ar=%0d aw=%0d r_beats=%0d w_beats=%0d xz_err=%0d",
               watch_val, cyc, ar_cnt, aw_cnt, r_beats, w_beats, xz_errors);
    end else begin
      $display("IVERILOG 4STATE FAIL watch_hit=%0d sentinel=0x%08x cycles=%0d ar=%0d aw=%0d r_beats=%0d w_beats=%0d xz_err=%0d m2000=0x%08x m2004=0x%08x m2008=0x%08x m200c=0x%08x m2100=0x%08x",
               watch_hit, watch_val, cyc, ar_cnt, aw_cnt, r_beats, w_beats, xz_errors,
               mem[32'h00002000 >> 2], mem[32'h00002004 >> 2],
               mem[32'h00002008 >> 2], mem[32'h0000200c >> 2],
               mem[32'h00002100 >> 2]);
      $fatal(1);
    end
    $finish;
  end
endmodule
