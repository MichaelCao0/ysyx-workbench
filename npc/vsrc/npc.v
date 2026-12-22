// E6: wrap minirv with the AM minirv-npc memory map base address
module npc (
  input  clk,
  input  rst,
  output [31:0] dbg_pc,
  output [511:0] dbg_gprs
);
  minirv #(.RESET_PC(32'h80000000)) core (
    .clk(clk),
    .rst(rst),
    .dbg_pc(dbg_pc),
    .dbg_gprs(dbg_gprs)
  );
endmodule
