`timescale 1ns/1ns
module tb_netlist;
  localparam [31:0] BASE = 32'h80000000;
  localparam [31:0] MEM_BYTES = 32'h00100000;
  reg clock = 0;
  reg reset = 1;
  always #5 clock = ~clock;
  wire io_ifu_reqValid;
  wire [31:0] io_ifu_addr;
  reg io_ifu_respValid = 0;
  reg [31:0] io_ifu_rdata = 0;
  wire io_lsu_reqValid;
  wire [31:0] io_lsu_addr;
  wire [1:0] io_lsu_size;
  wire io_lsu_wen;
  wire [31:0] io_lsu_wdata;
  wire [3:0] io_lsu_wmask;
  reg io_lsu_respValid = 0;
  reg [31:0] io_lsu_rdata = 0;
  reg [31:0] mem [0:262143];
  wire [31:0] ifu_widx = (io_ifu_addr - BASE) >> 2;
  wire [31:0] lsu_widx = (io_lsu_addr - BASE) >> 2;
  ysyx_michaelcao_signoff_wrap dut (
    .clock(clock), .reset(reset),
    .io_ifu_reqValid(io_ifu_reqValid), .io_ifu_addr(io_ifu_addr),
    .io_ifu_respValid(io_ifu_respValid), .io_ifu_rdata(io_ifu_rdata),
    .io_lsu_reqValid(io_lsu_reqValid), .io_lsu_addr(io_lsu_addr),
    .io_lsu_size(io_lsu_size), .io_lsu_wen(io_lsu_wen),
    .io_lsu_wdata(io_lsu_wdata), .io_lsu_wmask(io_lsu_wmask),
    .io_lsu_respValid(io_lsu_respValid), .io_lsu_rdata(io_lsu_rdata)
  );
  always @(posedge clock) begin
    if (reset) begin io_ifu_respValid <= 0; io_lsu_respValid <= 0; end
    else begin
      io_ifu_respValid <= io_ifu_reqValid;
      if (io_ifu_reqValid) begin
        if (io_ifu_addr == 32'h30000000) io_ifu_rdata <= 32'h800002b7;
        else if (io_ifu_addr == 32'h30000004) io_ifu_rdata <= 32'h00028067;
        else if ((io_ifu_addr >= BASE) && (io_ifu_addr < BASE + MEM_BYTES)) io_ifu_rdata <= mem[ifu_widx[17:0]];
        else io_ifu_rdata <= 32'h0;
      end
      io_lsu_respValid <= io_lsu_reqValid;
      if (io_lsu_reqValid) begin
        if (io_lsu_wen) begin
          if ((io_lsu_addr >= BASE) && (io_lsu_addr < BASE + MEM_BYTES)) begin
            if (io_lsu_wmask[0]) mem[lsu_widx[17:0]][7:0] <= io_lsu_wdata[7:0];
            if (io_lsu_wmask[1]) mem[lsu_widx[17:0]][15:8] <= io_lsu_wdata[15:8];
            if (io_lsu_wmask[2]) mem[lsu_widx[17:0]][23:16] <= io_lsu_wdata[23:16];
            if (io_lsu_wmask[3]) mem[lsu_widx[17:0]][31:24] <= io_lsu_wdata[31:24];
          end
          io_lsu_rdata <= 32'h0;
        end else if ((io_lsu_addr >= BASE) && (io_lsu_addr < BASE + MEM_BYTES)) io_lsu_rdata <= mem[lsu_widx[17:0]];
        else io_lsu_rdata <= 32'h0;
      end
    end
  end
  initial begin
    $readmemh("program.hex", mem);
    reset = 1;
    repeat (100) @(posedge clock);
    reset = 0;
    repeat (1000) @(posedge clock);
    if (mem[32'h00080000 >> 2] === 32'h12345678) $display("NETLIST 4STATE PASS marker=0x12345678");
    else $display("NETLIST 4STATE FAIL marker=0x%08x", mem[32'h00080000 >> 2]);
    $finish;
  end
endmodule
