// E7: standalone SimpleBus wrapper used by npc_bus.cpp (AM memory at 0x80000000)
module npc_bus (
  input clock,
  input reset,
  output io_ifu_reqValid,
  output [31:0] io_ifu_addr,
  input io_ifu_respValid,
  input [31:0] io_ifu_rdata,
  output io_lsu_reqValid,
  output [31:0] io_lsu_addr,
  output [1:0] io_lsu_size,
  output io_lsu_wen,
  output [31:0] io_lsu_wdata,
  output [3:0] io_lsu_wmask,
  input io_lsu_respValid,
  input [31:0] io_lsu_rdata,
  output [31:0] dbg_pc,
  output [511:0] dbg_gprs,
  output dbg_retire,
  output dbg_halted,
  output [31:0] dbg_inst
);
  minirv_bus #(.RESET_PC(32'h80000000)) core (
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
endmodule
