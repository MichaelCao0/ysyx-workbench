`timescale 1ns/1ns
module tb_minirv_bus;
  localparam [31:0] BASE = 32'h80000000;
  localparam [31:0] MEM_BYTES = 32'h00100000;
  reg clock = 0;
  reg reset = 1;
  always #5 clock = ~clock;

  wire io_ifu_reqValid;
  wire [31:0] io_ifu_addr;
  reg  io_ifu_respValid = 0;
  reg  [31:0] io_ifu_rdata = 0;
  wire io_lsu_reqValid;
  wire [31:0] io_lsu_addr;
  wire [1:0] io_lsu_size;
  wire io_lsu_wen;
  wire [31:0] io_lsu_wdata;
  wire [3:0] io_lsu_wmask;
  reg  io_lsu_respValid = 0;
  reg  [31:0] io_lsu_rdata = 0;
  wire [31:0] dbg_pc;
  wire [511:0] dbg_gprs;
  wire dbg_retire;
  wire dbg_halted;
  wire [31:0] dbg_inst;

  reg [31:0] mem [0:262143];
  wire [31:0] ifu_widx = (io_ifu_addr - BASE) >> 2;
  wire [31:0] lsu_widx = (io_lsu_addr - BASE) >> 2;
  wire [31:0] a0 = dbg_gprs[32*10 +: 32];

  npc_bus dut (
    .clock(clock), .reset(reset),
    .io_ifu_reqValid(io_ifu_reqValid), .io_ifu_addr(io_ifu_addr),
    .io_ifu_respValid(io_ifu_respValid), .io_ifu_rdata(io_ifu_rdata),
    .io_lsu_reqValid(io_lsu_reqValid), .io_lsu_addr(io_lsu_addr),
    .io_lsu_size(io_lsu_size), .io_lsu_wen(io_lsu_wen),
    .io_lsu_wdata(io_lsu_wdata), .io_lsu_wmask(io_lsu_wmask),
    .io_lsu_respValid(io_lsu_respValid), .io_lsu_rdata(io_lsu_rdata),
    .dbg_pc(dbg_pc), .dbg_gprs(dbg_gprs), .dbg_retire(dbg_retire),
    .dbg_halted(dbg_halted), .dbg_inst(dbg_inst)
  );

  always @(posedge clock) begin
    if (reset) begin
      io_ifu_respValid <= 0;
      io_lsu_respValid <= 0;
    end else begin
      io_ifu_respValid <= io_ifu_reqValid;
      if (io_ifu_reqValid) begin
        if ((io_ifu_addr >= BASE) && (io_ifu_addr < BASE + MEM_BYTES))
          io_ifu_rdata <= mem[ifu_widx[17:0]];
        else io_ifu_rdata <= 32'h0;
      end
      io_lsu_respValid <= io_lsu_reqValid;
      if (io_lsu_reqValid) begin
        if (io_lsu_wen) begin
          if ((io_lsu_addr >= BASE) && (io_lsu_addr < BASE + MEM_BYTES)) begin
            if (io_lsu_wmask[0]) mem[lsu_widx[17:0]][7:0]   <= io_lsu_wdata[7:0];
            if (io_lsu_wmask[1]) mem[lsu_widx[17:0]][15:8]  <= io_lsu_wdata[15:8];
            if (io_lsu_wmask[2]) mem[lsu_widx[17:0]][23:16] <= io_lsu_wdata[23:16];
            if (io_lsu_wmask[3]) mem[lsu_widx[17:0]][31:24] <= io_lsu_wdata[31:24];
          end
          io_lsu_rdata <= 32'h0;
        end else if ((io_lsu_addr >= BASE) && (io_lsu_addr < BASE + MEM_BYTES)) begin
          io_lsu_rdata <= mem[lsu_widx[17:0]];
        end else io_lsu_rdata <= 32'h0;
      end
    end
  end

  initial begin
    $readmemh("program.hex", mem);
    reset = 1;
    repeat (100) @(posedge clock);
    reset = 0;
  end

  initial begin
    $display("RTL 4-state simulation starting");
    wait (dbg_halted === 1'b1);
    #1;
    if (a0 === 32'd0) $display("HIT GOOD TRAP at pc = 0x%08x", dbg_pc);
    else $display("HIT BAD TRAP at pc = 0x%08x a0 = %0d", dbg_pc, a0);
    $finish;
  end

  initial begin
    #200000000;
    $display("TIMEOUT pc=0x%08x state=0x%0x", dbg_pc, dut.core.state_r);
    $finish;
  end
endmodule
