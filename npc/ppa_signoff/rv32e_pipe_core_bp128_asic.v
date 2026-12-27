// Clean 55nm ASIC Core Wrapper for rv32e_pipe_core (BP_ENTRIES=128) + Opt-2 Fast MulDiv
// Exposes architectural IFU/LSU/interrupt interfaces only (no dbg_*/perf_* DiffTest taps).
module rv32e_pipe_core_bp128_asic (
  input          clock,
  input          reset,
  input          io_interrupt,

  // ICache interface
  output         io_ifu_reqValid,
  output [31:0]  io_ifu_addr,
  output         io_ifu_fence_i,
  input          io_ifu_respValid,
  input  [31:0]  io_ifu_rdata,
  input          io_ifu_respErr,

  // DCache interface
  output         io_lsu_reqValid,
  output [31:0]  io_lsu_addr,
  output [1:0]   io_lsu_size,
  output         io_lsu_wen,
  output [31:0]  io_lsu_wdata,
  output [3:0]   io_lsu_wmask,
  input          io_lsu_respValid,
  input  [31:0]  io_lsu_rdata,
  output         io_lsu_flush_req,
  input          io_lsu_flush_done
);
  rv32e_pipe_core #(
    .RESET_PC   (32'h8000_0000),
    .BP_ENTRIES (128)
  ) u_core (
    .clock             (clock),
    .reset             (reset),
    .io_interrupt      (io_interrupt),
    .io_ifu_reqValid   (io_ifu_reqValid),
    .io_ifu_addr       (io_ifu_addr),
    .io_ifu_fence_i    (io_ifu_fence_i),
    .io_ifu_respValid  (io_ifu_respValid),
    .io_ifu_rdata      (io_ifu_rdata),
    .io_ifu_respErr    (io_ifu_respErr),
    .io_lsu_reqValid   (io_lsu_reqValid),
    .io_lsu_addr       (io_lsu_addr),
    .io_lsu_size       (io_lsu_size),
    .io_lsu_wen        (io_lsu_wen),
    .io_lsu_wdata      (io_lsu_wdata),
    .io_lsu_wmask      (io_lsu_wmask),
    .io_lsu_respValid  (io_lsu_respValid),
    .io_lsu_rdata      (io_lsu_rdata),
    .io_lsu_flush_req  (io_lsu_flush_req),
    .io_lsu_flush_done (io_lsu_flush_done),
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
    .perf_cycles       (),
    .perf_insts        (),
    .perf_load_stalls  (),
    .perf_br_total     (),
    .perf_br_mispred   ()
  );
endmodule
