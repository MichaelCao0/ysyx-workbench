`timescale 1ns/1ns
module tb_netlist;
  localparam [31:0] RAM_BASE      = 32'h8000_0000;
  localparam [31:0] RAM_WORDS     = 8192; // 32 KiB (0x8000_0000 .. 0x8000_7FFF)
  localparam [31:0] SV32_PA_ADDR  = 32'h8000_6000;
  localparam [31:0] SV32_EXPECT   = 32'hCAFE_BABE;
  localparam [31:0] IRQ_TRIG_ADDR = 32'h8000_7FE0;
  localparam [31:0] MARKER_ADDR   = 32'h8000_7FF0;
  localparam [31:0] PHASE_ADDR    = 32'h8000_7FF4;
  localparam [31:0] PASS_MAGIC    = 32'h5A1A_C0DE;
  localparam [31:0] PHASE_EXPECT  = 32'h0000_003F;

  reg clock = 1'b0;
  reg reset = 1'b1;
  always #5 clock = ~clock;

  // Driven TB inputs to DUT
  reg [31:1] ext_irq_r       = 31'd0;

  reg        ic_valid_r      = 1'b0;
  reg [31:2] ic_addr_r       = 30'd0;
  reg [31:0] ic_rdata_r      = 32'd0;
  reg        ic_next_valid_r = 1'b0;
  reg [31:0] ic_rdata_hi_r   = 32'd0;
  reg        ic_err_r        = 1'b0;

  reg        dc_valid_r      = 1'b0;
  reg [31:0] dc_rdata_r      = 32'd0;
  reg        dc_err_r        = 1'b0;

  reg        ptw_valid_r     = 1'b0;
  reg [31:0] ptw_rdata_r     = 32'd0;
  reg        ptw_err_r       = 1'b0;

  reg        fencei_done_r   = 1'b0;

  // Observed DUT outputs (ALL checked for 4-state X/Z every cycle after reset)
  wire        io_ic_req;
  wire [31:2] io_ic_paddr_w;
  wire        io_ic_cancel;

  wire        io_dc_req;
  wire        io_dc_we;
  wire [31:0] io_dc_paddr;
  wire [31:0] io_dc_wdata;
  wire [3:0]  io_dc_wstrb;
  wire [1:0]  io_dc_size;

  wire        io_ptw_req;
  wire [31:0] io_ptw_addr;

  wire        io_fencei_req;

  rv32imac_asic_slim dut (
    .clock            (clock),
    .reset            (reset),
    .io_ext_irq       (ext_irq_r),

    .io_ic_req        (io_ic_req),
    .io_ic_paddr_w    (io_ic_paddr_w),
    .io_ic_cancel     (io_ic_cancel),
    .io_ic_valid      (ic_valid_r),
    .io_ic_rdata      (ic_rdata_r),
    .io_ic_next_valid (ic_next_valid_r),
    .io_ic_rdata_hi   (ic_rdata_hi_r),
    .io_ic_err        (ic_err_r),

    .io_dc_req        (io_dc_req),
    .io_dc_we         (io_dc_we),
    .io_dc_paddr      (io_dc_paddr),
    .io_dc_wdata      (io_dc_wdata),
    .io_dc_wstrb      (io_dc_wstrb),
    .io_dc_size       (io_dc_size),
    .io_dc_valid      (dc_valid_r),
    .io_dc_rdata      (dc_rdata_r),
    .io_dc_err        (dc_err_r),

    .io_ptw_req       (io_ptw_req),
    .io_ptw_addr      (io_ptw_addr),
    .io_ptw_valid     (ptw_valid_r),
    .io_ptw_rdata     (ptw_rdata_r),
    .io_ptw_err       (ptw_err_r),

    .io_fencei_req    (io_fencei_req),
    .io_fencei_done   (fencei_done_r)
  );

  // Unified 32 KiB backing RAM shared coherently across ICache, DCache, and PTW
  reg [31:0] mem [0:RAM_WORDS-1];
  integer init_i;

  integer cyc         = 0;
  integer ic_cnt      = 0;
  integer dc_rd_cnt   = 0;
  integer dc_wr_cnt   = 0;
  integer ptw_cnt     = 0;
  integer fencei_cnt  = 0;
  integer ic_addr_err = 0;
  integer xz_errors   = 0;

  reg        watch_hit = 1'b0;
  reg [31:0] watch_val = 32'd0;

  function in_ram(input [31:0] addr);
    begin
      in_ram = (addr >= RAM_BASE) && (addr < (RAM_BASE + (RAM_WORDS << 2)));
    end
  endfunction

  function [31:0] mem_read(input [31:0] addr);
    reg [31:0] widx;
    begin
      if (in_ram(addr)) begin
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
      if (in_ram(addr)) begin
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

  reg [31:0] ic_byte_addr;
  reg [31:0] ic_next_addr;

  always @(posedge clock) begin
    if (reset) begin
      ext_irq_r       <= 31'd0;
      ic_valid_r      <= 1'b0;
      ic_addr_r       <= 30'd0;
      ic_rdata_r      <= 32'd0;
      ic_next_valid_r <= 1'b0;
      ic_rdata_hi_r   <= 32'd0;
      ic_err_r        <= 1'b0;
      dc_valid_r      <= 1'b0;
      dc_rdata_r      <= 32'd0;
      dc_err_r        <= 1'b0;
      ptw_valid_r     <= 1'b0;
      ptw_rdata_r     <= 32'd0;
      ptw_err_r       <= 1'b0;
      fencei_done_r   <= 1'b0;
    end else begin
      cyc <= cyc + 1;

      // Strict 4-state X/Z check across EVERY output port of rv32imac_asic_slim
      if ((^io_ic_req     === 1'bx) ||
          (^io_ic_paddr_w === 1'bx) ||
          (^io_ic_cancel  === 1'bx) ||
          (^io_dc_req     === 1'bx) ||
          (^io_dc_we      === 1'bx) ||
          (^io_dc_paddr   === 1'bx) ||
          (^io_dc_wdata   === 1'bx) ||
          (^io_dc_wstrb   === 1'bx) ||
          (^io_dc_size    === 1'bx) ||
          (^io_ptw_req    === 1'bx) ||
          (^io_ptw_addr   === 1'bx) ||
          (^io_fencei_req === 1'bx)) begin
        xz_errors = xz_errors + 1;
        $display("IVERILOG 4STATE FAIL X/Z detected at cycle=%0d ic_req=%b ic_pa=%h ic_can=%b dc_req=%b dc_we=%b dc_pa=%h dc_wd=%h dc_ws=%b dc_sz=%b ptw_req=%b ptw_a=%h fi_req=%b",
                 cyc + 1, io_ic_req, io_ic_paddr_w, io_ic_cancel,
                 io_dc_req, io_dc_we, io_dc_paddr, io_dc_wdata, io_dc_wstrb, io_dc_size,
                 io_ptw_req, io_ptw_addr, io_fencei_req);
        $fatal(1);
      end

      // --- 1-cycle synchronous ICache responder ---
      if (ic_valid_r) begin
        if (io_ic_req && !io_ic_cancel && (io_ic_paddr_w !== ic_addr_r)) begin
          ic_addr_err <= ic_addr_err + 1;
        end
        ic_valid_r      <= 1'b0;
        ic_next_valid_r <= 1'b0;
        ic_err_r        <= 1'b0;
      end else if (io_ic_req && !io_ic_cancel) begin
        ic_cnt       <= ic_cnt + 1;
        ic_valid_r   <= 1'b1;
        ic_addr_r    <= io_ic_paddr_w;
        ic_byte_addr  = {io_ic_paddr_w, 2'b00};
        ic_next_addr  = ic_byte_addr + 32'd4;
        if (in_ram(ic_byte_addr)) begin
          ic_rdata_r <= mem_read(ic_byte_addr);
          if ((io_ic_paddr_w[4:2] != 3'd7) && in_ram(ic_next_addr)) begin
            ic_next_valid_r <= 1'b1;
            ic_rdata_hi_r   <= mem_read(ic_next_addr);
          end else begin
            ic_next_valid_r <= 1'b0;
            ic_rdata_hi_r   <= 32'd0;
          end
          ic_err_r <= 1'b0;
        end else begin
          ic_rdata_r      <= 32'd0;
          ic_next_valid_r <= 1'b0;
          ic_rdata_hi_r   <= 32'd0;
          ic_err_r        <= 1'b1;
        end
      end

      // --- 1-cycle synchronous DCache responder ---
      if (dc_valid_r) begin
        dc_valid_r <= 1'b0;
        dc_err_r   <= 1'b0;
      end else if (io_dc_req) begin
        dc_valid_r <= 1'b1;
        if (in_ram(io_dc_paddr)) begin
          dc_err_r <= 1'b0;
          if (io_dc_we) begin
            dc_wr_cnt  <= dc_wr_cnt + 1;
            mem_write(io_dc_paddr, io_dc_wdata, io_dc_wstrb);
            dc_rdata_r <= 32'd0;
            if ({io_dc_paddr[31:2], 2'b00} == IRQ_TRIG_ADDR) begin
              ext_irq_r[10] <= (io_dc_wdata[0] != 1'b0);
            end else if ({io_dc_paddr[31:2], 2'b00} == MARKER_ADDR) begin
              watch_hit <= 1'b1;
              watch_val <= io_dc_wdata;
            end
          end else begin
            dc_rd_cnt  <= dc_rd_cnt + 1;
            dc_rdata_r <= mem_read(io_dc_paddr);
          end
        end else begin
          dc_rdata_r <= 32'd0;
          dc_err_r   <= 1'b1;
        end
      end

      // --- 1-cycle synchronous PTW memory responder ---
      if (ptw_valid_r) begin
        ptw_valid_r <= 1'b0;
        ptw_err_r   <= 1'b0;
      end else if (io_ptw_req) begin
        ptw_cnt     <= ptw_cnt + 1;
        ptw_valid_r <= 1'b1;
        if (in_ram(io_ptw_addr)) begin
          ptw_rdata_r <= mem_read(io_ptw_addr);
          ptw_err_r   <= 1'b0;
        end else begin
          ptw_rdata_r <= 32'd0;
          ptw_err_r   <= 1'b1;
        end
      end

      // --- 1-cycle synchronous fence.i responder ---
      if (fencei_done_r) begin
        fencei_done_r <= 1'b0;
      end else if (io_fencei_req) begin
        fencei_cnt    <= fencei_cnt + 1;
        fencei_done_r <= 1'b1;
      end
    end
  end

  reg [31:0] phase_val;
  reg [31:0] sv32_val;

  initial begin
    for (init_i = 0; init_i < RAM_WORDS; init_i = init_i + 1) begin
      mem[init_i] = 32'd0;
    end
    $readmemh("program.hex", mem);

    reset = 1'b1;
    repeat (64) @(posedge clock);
    @(negedge clock);
    reset = 1'b0;

    begin : sim_loop
      integer k;
      for (k = 0; k < 10000; k = k + 1) begin
        @(posedge clock);
        if (watch_hit) begin
          repeat (16) @(posedge clock);
          disable sim_loop;
        end
      end
    end

    phase_val = mem[(PHASE_ADDR   - RAM_BASE) >> 2];
    sv32_val  = mem[(SV32_PA_ADDR - RAM_BASE) >> 2];

    if (watch_hit &&
        (watch_val === PASS_MAGIC) &&
        (phase_val === PHASE_EXPECT) &&
        (sv32_val  === SV32_EXPECT) &&
        (ptw_cnt >= 3) &&
        (ic_addr_err == 0) &&
        (xz_errors == 0)) begin
      $display("IVERILOG 4STATE PASS marker=0x%08x phase_mask=0x%02x sv32_pa=0x%08x cycles=%0d ic=%0d dc_rd=%0d dc_wr=%0d ptw=%0d fencei=%0d xz_err=%0d",
               watch_val, phase_val[7:0], sv32_val, cyc,
               ic_cnt, dc_rd_cnt, dc_wr_cnt, ptw_cnt, fencei_cnt, xz_errors);
    end else begin
      $display("IVERILOG 4STATE FAIL watch_hit=%0d marker=0x%08x phase_mask=0x%08x sv32_pa=0x%08x cycles=%0d ic=%0d dc_rd=%0d dc_wr=%0d ptw=%0d fencei=%0d ic_addr_err=%0d xz_err=%0d",
               watch_hit, watch_val, phase_val, sv32_val, cyc,
               ic_cnt, dc_rd_cnt, dc_wr_cnt, ptw_cnt, fencei_cnt, ic_addr_err, xz_errors);
      $fatal(1);
    end
    $finish;
  end
endmodule
