// Synthesizable 5-stage pipelined RV32EM + Zicsr processor (IF -> ID -> EX -> MEM -> WB)
// Features:
// - Full RV32EM ISA with multi-cycle synthesizable multiplier/divider (rv32e_muldiv)
// - 128-entry 2-bit Gshare BHT + 128-entry typed BTB + 8-entry Return Address Stack (RAS)
// - Wrong-path ICache miss gating on ex_flush/intr_take & ICache RRESP error propagation
// - Full EX-to-EX / MEM-to-EX / WB-to-ID forwarding, load-use & CSR/system hazard stalls
// - Full M-mode CSRs with WARL masks, RO CSR write trap, misaligned PC trap, clean trap/halt
// - Precise Machine Timer (MTIP, mcause=0x80000007) / External (MEIP, mcause=0x8000000B) IRQ
module rv32e_pipe_core #(
  parameter [31:0]  RESET_PC        = 32'h80000000,
  parameter [31:0]  MARCHID         = 32'h6d696368,
  parameter integer BP_ENTRIES      = 128,
  parameter integer EXT_IRQ_AS_MEIP = 0
) (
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
  input          io_lsu_flush_done,

  // Debug / DiffTest outputs (post-WB architectural state on dbg_retire)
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

  // Hardware performance counters
  output [63:0]  perf_cycles,
  output [63:0]  perf_insts,
  output [63:0]  perf_load_stalls,
  output [63:0]  perf_br_total,
  output [63:0]  perf_br_mispred
);
  integer i;

  // Architectural state
  reg [31:0] gpr [1:15];
  reg [63:0] mcycle_r;
  reg [31:0] csr_mstatus;
  reg [31:0] csr_mie;
  reg [31:0] csr_mtvec;
  reg [31:0] csr_mscratch;
  reg [31:0] csr_mepc;
  reg [31:0] csr_mcause;

  // Branch predictor: parameterized Gshare BHT + typed BTB (default 128) + 8-entry RAS
  localparam integer BP_BITS      = $clog2(BP_ENTRIES);
  localparam integer BTB_TAG_BITS = 30 - BP_BITS;
  reg [1:0]              bht_r           [0:BP_ENTRIES-1];
  reg [BP_BITS-1:0]      ghr_r;
  reg                    btb_valid_r     [0:BP_ENTRIES-1];
  reg [BTB_TAG_BITS-1:0] btb_tag_r       [0:BP_ENTRIES-1];
  reg [31:0]             btb_target_r    [0:BP_ENTRIES-1];
  reg                    btb_is_branch_r [0:BP_ENTRIES-1];
  reg                    btb_is_call_r   [0:BP_ENTRIES-1];
  reg                    btb_is_ret_r    [0:BP_ENTRIES-1];
  reg [31:0] ras_r           [0:7];
  reg [2:0]  ras_sp_r;

  // IF stage registers
  reg [31:0] pc_r;
  reg        stop_fetch_r;
  reg        if_done_r;
  reg [31:0] if_inst_buf_r;
  reg        if_err_buf_r;

  // IF/ID pipeline registers
  reg        if_id_valid;
  reg [31:0] if_id_pc;
  reg [31:0] if_id_inst;
  reg [31:0] if_id_pred_pc;
  reg        if_id_pred_taken;
  reg [BP_BITS-1:0] if_id_bht_idx;
  reg [2:0]  if_id_ras_sp;
  reg        if_id_fetch_err;

  // ID/EX pipeline registers
  reg        id_ex_valid;
  reg [31:0] id_ex_pc;
  reg [31:0] id_ex_inst;
  reg [31:0] id_ex_pred_pc;
  reg        id_ex_pred_taken;
  reg [BP_BITS-1:0] id_ex_bht_idx;
  reg [2:0]  id_ex_ras_sp;
  reg        id_ex_fetch_err;
  reg [31:0] id_ex_rs1_val;
  reg [31:0] id_ex_rs2_val;
  reg [31:0] id_ex_imm;
  reg [4:0]  id_ex_rs1;
  reg [4:0]  id_ex_rs2;
  reg [4:0]  id_ex_rd;
  reg [2:0]  id_ex_funct3;
  reg        id_ex_funct7_b5;
  reg [11:0] id_ex_csr_addr;
  reg        id_ex_is_lui;
  reg        id_ex_is_auipc;
  reg        id_ex_is_jal;
  reg        id_ex_is_jalr;
  reg        id_ex_is_branch;
  reg        id_ex_is_load;
  reg        id_ex_is_store;
  reg        id_ex_is_alu_imm;
  reg        id_ex_is_alu_reg;
  reg        id_ex_is_muldiv;
  reg        id_ex_is_fence_i;
  reg        id_ex_is_ecall;
  reg        id_ex_is_ebreak;
  reg        id_ex_is_mret;
  reg        id_ex_is_csr;
  reg        id_ex_is_valid;
  reg        id_ex_is_sys;

  // EX/MEM pipeline registers
  reg        ex_mem_valid;
  reg [31:0] ex_mem_pc;
  reg [31:0] ex_mem_next_pc;
  reg [31:0] ex_mem_inst;
  reg [31:0] ex_mem_alu_res;
  reg [31:0] ex_mem_wdata;
  reg [4:0]  ex_mem_rd;
  reg [2:0]  ex_mem_funct3;
  reg        ex_mem_regwrite;
  reg        ex_mem_is_load;
  reg        ex_mem_is_store;
  reg        ex_mem_is_fence_i;
  reg        ex_mem_is_ebreak;
  reg        ex_mem_is_fatal;
  reg        ex_mem_is_sys;

  // MEM/WB pipeline registers
  reg        mem_wb_valid;
  reg [31:0] mem_wb_pc;
  reg [31:0] mem_wb_next_pc;
  reg [31:0] mem_wb_inst;
  reg [31:0] mem_wb_wdata;
  reg [4:0]  mem_wb_rd;
  reg        mem_wb_regwrite;
  reg        mem_wb_mmio;
  reg        mem_wb_is_ebreak;
  reg        mem_wb_is_fatal;

  // Registered debug & perf counters
  reg        dbg_retire_r;
  reg [31:0] dbg_retire_pc_r;
  reg [31:0] dbg_next_pc_r;
  reg [31:0] dbg_inst_r;
  reg        dbg_retire_mmio_r;
  reg        dbg_intr_taken_r;
  reg [31:0] dbg_intr_cause_r;
  reg        halted_r;

  reg [63:0] perf_cycles_r;
  reg [63:0] perf_insts_r;
  reg [63:0] perf_load_stalls_r;
  reg [63:0] perf_br_total_r;
  reg [63:0] perf_br_mispred_r;

  // =========================================================================
  // Interrupt & MEM Stall Signals
  // - EXT_IRQ_AS_MEIP == 0: io_interrupt -> MTIP (bit 7, mcause=0x8000_0007),
  //   mie writable mask = 32'h0000_0080 (preserves Stage B/Dir-B NEMU DiffTest).
  // - EXT_IRQ_AS_MEIP != 0: io_interrupt -> MEIP (bit 11, mcause=0x8000_000B),
  //   mie writable mask = 32'h0000_0880 (both MEIE bit 11 and MTIE bit 7).
  // =========================================================================
  wire        irq_meip      = (EXT_IRQ_AS_MEIP != 0) ? io_interrupt : 1'b0;
  wire        irq_mtip      = (EXT_IRQ_AS_MEIP != 0) ? 1'b0         : io_interrupt;
  wire        meip_pending  = csr_mstatus[3] && csr_mie[11] && irq_meip;
  wire        mtip_pending  = csr_mstatus[3] && csr_mie[7]  && irq_mtip;
  wire        intr_pending  = meip_pending || mtip_pending;
  wire [31:0] intr_cause    = meip_pending ? 32'h8000_000B : 32'h8000_0007;
  wire [31:0] mie_wr_mask   = (EXT_IRQ_AS_MEIP != 0) ? 32'h0000_0880 : 32'h0000_0080;
  wire        intr_id_stall = intr_pending && !stop_fetch_r;
  wire        intr_take     = intr_pending && !stop_fetch_r &&
                              !id_ex_valid && !ex_mem_valid && !mem_wb_valid;

  wire mem_need_dcache = ex_mem_valid && !ex_mem_is_fatal && (ex_mem_is_load || ex_mem_is_store);
  wire mem_need_flush  = ex_mem_valid && !ex_mem_is_fatal && ex_mem_is_fence_i;
  wire mem_stall       = (mem_need_dcache && !io_lsu_respValid) ||
                         (mem_need_flush  && !io_lsu_flush_done);

  // =========================================================================
  // Stage 1: IF (Gshare + Typed BTB + 8-entry RAS + ICache request)
  // =========================================================================
  wire [BP_BITS-1:0] if_btb_idx = pc_r[BP_BITS+1:2];
  wire [BP_BITS-1:0] if_bht_idx = ghr_r ^ pc_r[BP_BITS+1:2];
  wire        if_btb_hit       = btb_valid_r[if_btb_idx] && (btb_tag_r[if_btb_idx] == pc_r[31:BP_BITS+2]);
  wire        if_btb_is_branch = btb_is_branch_r[if_btb_idx];
  wire        if_btb_is_call   = btb_is_call_r[if_btb_idx];
  wire        if_btb_is_ret    = btb_is_ret_r[if_btb_idx];
  wire        if_pred_tkn      = if_btb_hit && (if_btb_is_branch ? bht_r[if_bht_idx][1] : 1'b1);
  wire [2:0]  if_ras_top       = ras_sp_r - 3'd1;
  wire [31:0] if_pred_pc       = !if_pred_tkn ? (pc_r + 32'd4) :
                                 if_btb_is_ret ? ras_r[if_ras_top] : btb_target_r[if_btb_idx];

  wire        if_ready     = if_done_r || io_ifu_respValid;
  wire [31:0] if_inst      = if_done_r ? if_inst_buf_r : io_ifu_rdata;
  wire        if_fetch_err = if_done_r ? if_err_buf_r  : io_ifu_respErr;

  // =========================================================================
  // Stage 2: ID (Decode + Register File Read with WB-to-ID Forwarding + Hazard)
  // =========================================================================
  wire [6:0]  id_opcode   = if_id_inst[6:0];
  wire [2:0]  id_funct3   = if_id_inst[14:12];
  wire [6:0]  id_funct7   = if_id_inst[31:25];
  wire [4:0]  id_rd       = if_id_inst[11:7];
  wire [4:0]  id_rs1      = if_id_inst[19:15];
  wire [4:0]  id_rs2      = if_id_inst[24:20];
  wire [11:0] id_csr_addr = if_id_inst[31:20];

  wire [31:0] id_imm_i = {{20{if_id_inst[31]}}, if_id_inst[31:20]};
  wire [31:0] id_imm_s = {{20{if_id_inst[31]}}, if_id_inst[31:25], if_id_inst[11:7]};
  wire [31:0] id_imm_b = {{19{if_id_inst[31]}}, if_id_inst[31], if_id_inst[7], if_id_inst[30:25], if_id_inst[11:8], 1'b0};
  wire [31:0] id_imm_u = {if_id_inst[31:12], 12'd0};
  wire [31:0] id_imm_j = {{11{if_id_inst[31]}}, if_id_inst[31], if_id_inst[19:12], if_id_inst[20], if_id_inst[30:21], 1'b0};

  wire id_is_lui    = (id_opcode == 7'b0110111);
  wire id_is_auipc  = (id_opcode == 7'b0010111);
  wire id_is_jal    = (id_opcode == 7'b1101111);
  wire id_is_jalr   = (id_opcode == 7'b1100111) && (id_funct3 == 3'b000);
  wire id_is_branch = (id_opcode == 7'b1100011) && (id_funct3 != 3'b010) && (id_funct3 != 3'b011);
  wire id_is_load   = (id_opcode == 7'b0000011) &&
                      ((id_funct3 == 3'b000) || (id_funct3 == 3'b001) || (id_funct3 == 3'b010) ||
                       (id_funct3 == 3'b100) || (id_funct3 == 3'b101));
  wire id_is_store  = (id_opcode == 7'b0100011) &&
                      ((id_funct3 == 3'b000) || (id_funct3 == 3'b001) || (id_funct3 == 3'b010));

  wire id_is_alu_imm = (id_opcode == 7'b0010011) && (
                         (id_funct3 == 3'b000) || (id_funct3 == 3'b010) || (id_funct3 == 3'b011) ||
                         (id_funct3 == 3'b100) || (id_funct3 == 3'b110) || (id_funct3 == 3'b111) ||
                         ((id_funct3 == 3'b001) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b101) && ((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000)))
                       );

  wire id_is_alu_reg = (id_opcode == 7'b0110011) && (
                         ((id_funct3 == 3'b000) && ((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000))) ||
                         ((id_funct3 == 3'b001) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b010) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b011) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b100) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b101) && ((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000))) ||
                         ((id_funct3 == 3'b110) && (id_funct7 == 7'b0000000)) ||
                         ((id_funct3 == 3'b111) && (id_funct7 == 7'b0000000))
                       );

  wire id_is_muldiv  = (id_opcode == 7'b0110011) && (id_funct7 == 7'b0000001);

  wire id_is_fence   = (id_opcode == 7'b0001111) && (id_funct3 == 3'b000);
  wire id_is_fence_i = (id_opcode == 7'b0001111) && (id_funct3 == 3'b001);
  wire id_is_ecall   = (if_id_inst == 32'h00000073);
  wire id_is_ebreak  = (if_id_inst == 32'h00100073);
  wire id_is_mret    = (if_id_inst == 32'h30200073);
  wire id_is_csr     = (id_opcode == 7'b1110011) &&
                       ((id_funct3 == 3'b001) || (id_funct3 == 3'b010) || (id_funct3 == 3'b011) ||
                        (id_funct3 == 3'b101) || (id_funct3 == 3'b110) || (id_funct3 == 3'b111));

  wire id_uses_rs1 = id_is_jalr || id_is_branch || id_is_load || id_is_store ||
                     id_is_alu_imm || id_is_alu_reg || id_is_muldiv ||
                     (id_is_csr && !id_funct3[2]);
  wire id_uses_rs2 = id_is_branch || id_is_store || id_is_alu_reg || id_is_muldiv;
  wire id_uses_rd  = id_is_lui || id_is_auipc || id_is_jal || id_is_jalr ||
                     id_is_load || id_is_alu_imm || id_is_alu_reg || id_is_muldiv || id_is_csr;

  wire id_reg_bounds_ok = (!id_uses_rs1 || !id_rs1[4]) &&
                          (!id_uses_rs2 || !id_rs2[4]) &&
                          (!id_uses_rd  || !id_rd[4]);

  wire id_is_valid = (id_is_lui || id_is_auipc || id_is_jal || id_is_jalr || id_is_branch ||
                      id_is_load || id_is_store || id_is_alu_imm || id_is_alu_reg || id_is_muldiv ||
                      id_is_fence || id_is_fence_i || id_is_ecall || id_is_ebreak ||
                      id_is_mret || id_is_csr) && id_reg_bounds_ok;

  wire id_is_sys = id_is_csr || id_is_ecall || id_is_mret || id_is_fence_i ||
                   id_is_ebreak || !id_is_valid || if_id_fetch_err;

  reg [31:0] id_imm;
  always @(*) begin
    if (id_is_lui || id_is_auipc) id_imm = id_imm_u;
    else if (id_is_jal)           id_imm = id_imm_j;
    else if (id_is_branch)        id_imm = id_imm_b;
    else if (id_is_store)         id_imm = id_imm_s;
    else                          id_imm = id_imm_i;
  end

  // Register file read + WB-to-ID internal forwarding
  wire [31:0] rf_rs1 = (id_rs1 == 5'd0 || id_rs1[4]) ? 32'd0 : gpr[id_rs1[3:0]];
  wire [31:0] rf_rs2 = (id_rs2 == 5'd0 || id_rs2[4]) ? 32'd0 : gpr[id_rs2[3:0]];

  wire wb_fwd_rs1 = mem_wb_valid && mem_wb_regwrite &&
                    (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_rs1);
  wire wb_fwd_rs2 = mem_wb_valid && mem_wb_regwrite &&
                    (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_rs2);

  wire [31:0] id_rs1_val = wb_fwd_rs1 ? mem_wb_wdata : rf_rs1;
  wire [31:0] id_rs2_val = wb_fwd_rs2 ? mem_wb_wdata : rf_rs2;

  // Hazard detection in ID
  wire load_use_hazard = if_id_valid && id_ex_valid && id_ex_is_load &&
                         (id_ex_rd != 5'd0) && !id_ex_rd[4] &&
                         ((id_uses_rs1 && (id_rs1 == id_ex_rd)) ||
                          (id_uses_rs2 && (id_rs2 == id_ex_rd)));
  wire sys_hazard = if_id_valid && ((id_ex_valid && id_ex_is_sys) || (ex_mem_valid && ex_mem_is_sys));
  wire id_stall   = load_use_hazard || sys_hazard || intr_id_stall;

  // =========================================================================
  // Stage 3: EX (Forwarding + ALU + RV32M MulDiv + Branch/Jump + CSR + Traps)
  // =========================================================================
  wire ex_fwd_mem_rs1 = ex_mem_valid && ex_mem_regwrite && !ex_mem_is_load &&
                        (ex_mem_rd != 5'd0) && !ex_mem_rd[4] && (ex_mem_rd == id_ex_rs1);
  wire ex_fwd_wb_rs1  = mem_wb_valid && mem_wb_regwrite &&
                        (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_ex_rs1);
  wire [31:0] ex_rs1_val = ex_fwd_mem_rs1 ? ex_mem_alu_res :
                           ex_fwd_wb_rs1  ? mem_wb_wdata   : id_ex_rs1_val;

  wire ex_fwd_mem_rs2 = ex_mem_valid && ex_mem_regwrite && !ex_mem_is_load &&
                        (ex_mem_rd != 5'd0) && !ex_mem_rd[4] && (ex_mem_rd == id_ex_rs2);
  wire ex_fwd_wb_rs2  = mem_wb_valid && mem_wb_regwrite &&
                        (mem_wb_rd != 5'd0) && !mem_wb_rd[4] && (mem_wb_rd == id_ex_rs2);
  wire [31:0] ex_rs2_val = ex_fwd_mem_rs2 ? ex_mem_alu_res :
                           ex_fwd_wb_rs2  ? mem_wb_wdata   : id_ex_rs2_val;

  // RV32M Multi-cycle Multiplier/Divider instance
  wire        md_req    = id_ex_valid && !id_ex_fetch_err && id_ex_is_valid && id_ex_is_muldiv;
  wire        md_busy;
  wire        md_active;
  wire        md_done;
  wire [31:0] md_result;
  wire        md_start  = md_req && !md_active && !mem_stall && !halted_r;
  wire        md_ack    = !mem_stall && !halted_r;
  wire        ex_stall  = md_req && !md_done;

  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_md_busy = md_busy;
  /* verilator lint_on UNUSEDSIGNAL */

  rv32e_muldiv u_muldiv (
    .clock  (clock),
    .reset  (reset),
    .start  (md_start),
    .ack    (md_ack),
    .funct3 (id_ex_funct3),
    .op_a   (ex_rs1_val),
    .op_b   (ex_rs2_val),
    .busy   (md_busy),
    .active (md_active),
    .done   (md_done),
    .result (md_result)
  );

  wire [31:0] ex_zimm = {27'd0, id_ex_rs1};

  // CSR read & write data + RO CSR write fault check
  reg [31:0] ex_csr_rdata;
  always @(*) begin
    case (id_ex_csr_addr)
      12'h300: ex_csr_rdata = csr_mstatus;
      12'h301: ex_csr_rdata = 32'h4000_1010; // MXL=32 (bit 30), M (bit 12), E (bit 4)
      12'h304: ex_csr_rdata = csr_mie;
      12'h305: ex_csr_rdata = csr_mtvec;
      12'h340: ex_csr_rdata = csr_mscratch;
      12'h341: ex_csr_rdata = csr_mepc;
      12'h342: ex_csr_rdata = csr_mcause;
      12'h344: ex_csr_rdata = {20'd0, irq_meip, 3'd0, irq_mtip, 7'd0};
      12'hB00: ex_csr_rdata = mcycle_r[31:0];
      12'hB80: ex_csr_rdata = mcycle_r[63:32];
      12'hB02: ex_csr_rdata = perf_insts_r[31:0];
      12'hB82: ex_csr_rdata = perf_insts_r[63:32];
      12'hF11: ex_csr_rdata = 32'h79737978; // "ysyx"
      12'hF12: ex_csr_rdata = MARCHID;
      12'hF14: ex_csr_rdata = 32'd0;        // mhartid = 0
      default: ex_csr_rdata = 32'd0;
    endcase
  end

  wire ex_csr_is_write = id_ex_is_csr && (
                           (id_ex_funct3 == 3'b001) || (id_ex_funct3 == 3'b101) ||
                           (id_ex_rs1 != 5'd0)
                         );
  wire ex_csr_ro_fault = id_ex_is_valid && ex_csr_is_write && (id_ex_csr_addr[11:10] == 2'b11);
  wire ex_csr_wen      = !id_ex_fetch_err && id_ex_is_valid && ex_csr_is_write && !ex_csr_ro_fault;

  reg [31:0] ex_csr_wdata;
  always @(*) begin
    case (id_ex_funct3)
      3'b001:  ex_csr_wdata = ex_rs1_val;
      3'b010:  ex_csr_wdata = ex_csr_rdata | ex_rs1_val;
      3'b011:  ex_csr_wdata = ex_csr_rdata & ~ex_rs1_val;
      3'b101:  ex_csr_wdata = ex_zimm;
      3'b110:  ex_csr_wdata = ex_csr_rdata | ex_zimm;
      3'b111:  ex_csr_wdata = ex_csr_rdata & ~ex_zimm;
      default: ex_csr_wdata = ex_csr_rdata;
    endcase
  end

  // Branch comparator
  reg ex_branch_taken;
  always @(*) begin
    case (id_ex_funct3)
      3'b000:  ex_branch_taken = (ex_rs1_val == ex_rs2_val);
      3'b001:  ex_branch_taken = (ex_rs1_val != ex_rs2_val);
      3'b100:  ex_branch_taken = ($signed(ex_rs1_val) <  $signed(ex_rs2_val));
      3'b101:  ex_branch_taken = ($signed(ex_rs1_val) >= $signed(ex_rs2_val));
      3'b110:  ex_branch_taken = (ex_rs1_val <  ex_rs2_val);
      3'b111:  ex_branch_taken = (ex_rs1_val >= ex_rs2_val);
      default: ex_branch_taken = 1'b0;
    endcase
  end

  wire [31:0] ex_pc_plus4     = id_ex_pc + 32'd4;
  wire [31:0] ex_jal_target   = id_ex_pc + id_ex_imm;
  wire [31:0] ex_jalr_target  = (ex_rs1_val + id_ex_imm) & 32'hfffffffe;
  wire [31:0] ex_br_target    = id_ex_pc + id_ex_imm;

  wire ex_target_misaligned = id_ex_is_valid && (
                                (id_ex_is_jal    && ex_jal_target[1]) ||
                                (id_ex_is_jalr   && ex_jalr_target[1]) ||
                                (id_ex_is_branch && ex_branch_taken && ex_br_target[1])
                              );

  // Exception classification in EX
  wire ex_exc_fetch_fault = id_ex_fetch_err;
  wire ex_exc_illegal     = !id_ex_fetch_err && (!id_ex_is_valid || ex_csr_ro_fault);
  wire ex_exc_misaligned  = !id_ex_fetch_err && id_ex_is_valid && !ex_csr_ro_fault && ex_target_misaligned;
  wire ex_exc_ecall       = !id_ex_fetch_err && id_ex_is_valid && id_ex_is_ecall;

  wire ex_is_fault      = ex_exc_fetch_fault || ex_exc_illegal || ex_exc_misaligned;
  wire ex_trap_to_mtvec = ex_exc_ecall || (ex_is_fault && (csr_mtvec != 32'd0));
  wire ex_fatal_halt    = ex_is_fault && (csr_mtvec == 32'd0);
  wire [31:0] ex_trap_cause = ex_exc_fetch_fault ? 32'd1 :
                              ex_exc_illegal     ? 32'd2 :
                              ex_exc_misaligned  ? 32'd0 : 32'd11;

  // ALU & Next-PC computation
  reg [31:0] ex_alu_res;
  reg [31:0] ex_actual_next_pc;
  reg        ex_regwrite;

  wire [4:0] ex_shamt = id_ex_is_alu_imm ? id_ex_rs2 : ex_rs2_val[4:0];

  always @(*) begin
    ex_alu_res        = 32'd0;
    ex_actual_next_pc = ex_pc_plus4;
    ex_regwrite       = 1'b0;

    if (ex_is_fault) begin
      // Suppress all side effects on fault; redirect to mtvec if configured
      ex_alu_res        = 32'd0;
      ex_regwrite       = 1'b0;
      ex_actual_next_pc = (csr_mtvec != 32'd0) ? csr_mtvec : ex_pc_plus4;
    end else if (id_ex_is_lui) begin
      ex_alu_res  = id_ex_imm;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_auipc) begin
      ex_alu_res  = id_ex_pc + id_ex_imm;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_jal) begin
      ex_alu_res        = ex_pc_plus4;
      ex_actual_next_pc = ex_jal_target;
      ex_regwrite       = 1'b1;
    end else if (id_ex_is_jalr) begin
      ex_alu_res        = ex_pc_plus4;
      ex_actual_next_pc = ex_jalr_target;
      ex_regwrite       = 1'b1;
    end else if (id_ex_is_branch) begin
      ex_actual_next_pc = ex_branch_taken ? ex_br_target : ex_pc_plus4;
    end else if (id_ex_is_load || id_ex_is_store) begin
      ex_alu_res  = ex_rs1_val + id_ex_imm;
      ex_regwrite = id_ex_is_load;
    end else if (id_ex_is_alu_imm) begin
      ex_regwrite = 1'b1;
      case (id_ex_funct3)
        3'b000: ex_alu_res = ex_rs1_val + id_ex_imm;
        3'b010: ex_alu_res = ($signed(ex_rs1_val) < $signed(id_ex_imm)) ? 32'd1 : 32'd0;
        3'b011: ex_alu_res = (ex_rs1_val < id_ex_imm) ? 32'd1 : 32'd0;
        3'b100: ex_alu_res = ex_rs1_val ^ id_ex_imm;
        3'b110: ex_alu_res = ex_rs1_val | id_ex_imm;
        3'b111: ex_alu_res = ex_rs1_val & id_ex_imm;
        3'b001: ex_alu_res = ex_rs1_val << ex_shamt;
        3'b101: ex_alu_res = id_ex_funct7_b5 ? $unsigned($signed(ex_rs1_val) >>> ex_shamt)
                                             : (ex_rs1_val >> ex_shamt);
        default: ex_alu_res = 32'd0;
      endcase
    end else if (id_ex_is_alu_reg) begin
      ex_regwrite = 1'b1;
      case (id_ex_funct3)
        3'b000: ex_alu_res = id_ex_funct7_b5 ? (ex_rs1_val - ex_rs2_val) : (ex_rs1_val + ex_rs2_val);
        3'b001: ex_alu_res = ex_rs1_val << ex_shamt;
        3'b010: ex_alu_res = ($signed(ex_rs1_val) < $signed(ex_rs2_val)) ? 32'd1 : 32'd0;
        3'b011: ex_alu_res = (ex_rs1_val < ex_rs2_val) ? 32'd1 : 32'd0;
        3'b100: ex_alu_res = ex_rs1_val ^ ex_rs2_val;
        3'b101: ex_alu_res = id_ex_funct7_b5 ? $unsigned($signed(ex_rs1_val) >>> ex_shamt)
                                             : (ex_rs1_val >> ex_shamt);
        3'b110: ex_alu_res = ex_rs1_val | ex_rs2_val;
        3'b111: ex_alu_res = ex_rs1_val & ex_rs2_val;
        default: ex_alu_res = 32'd0;
      endcase
    end else if (id_ex_is_muldiv) begin
      ex_alu_res  = md_result;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_csr) begin
      ex_alu_res  = ex_csr_rdata;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_ecall) begin
      ex_actual_next_pc = csr_mtvec;
    end else if (id_ex_is_mret) begin
      ex_actual_next_pc = csr_mepc;
    end
  end

  wire ex_mispred = (ex_actual_next_pc != id_ex_pred_pc);
  wire ex_flush   = id_ex_valid && !ex_stall &&
                    (ex_mispred || id_ex_is_fence_i || id_ex_is_ebreak || ex_trap_to_mtvec || ex_fatal_halt);

  // RAS call/ret classification in EX
  wire ex_rd_link  = (id_ex_rd == 5'd1) || (id_ex_rd == 5'd5);
  wire ex_rs1_link = (id_ex_rs1 == 5'd1) || (id_ex_rs1 == 5'd5);
  wire ex_is_call  = !ex_is_fault && (id_ex_is_jal || id_ex_is_jalr) && ex_rd_link;
  wire ex_is_ret   = !ex_is_fault && id_ex_is_jalr && ex_rs1_link && (id_ex_rd != id_ex_rs1);
  wire [2:0] ex_post_ras_sp = (ex_is_call && !ex_is_ret) ? (id_ex_ras_sp + 3'd1) :
                              (ex_is_ret && !ex_is_call) ? (id_ex_ras_sp - 3'd1) : id_ex_ras_sp;

  wire [BP_BITS-1:0] ex_btb_idx = id_ex_pc[BP_BITS+1:2];

  // Gate ICache request on !ex_flush and !intr_take to prevent wrong-path ICache miss leaks!
  assign io_ifu_fence_i  = mem_need_flush;
  assign io_ifu_reqValid = !reset && !halted_r && !stop_fetch_r && !if_done_r &&
                           !mem_need_flush && !ex_flush && !intr_take;
  assign io_ifu_addr     = pc_r;

  // =========================================================================
  // Stage 4: MEM (DCache interface + Load sign/zero extension)
  // =========================================================================
  assign io_lsu_reqValid  = !reset && !halted_r && mem_need_dcache;
  assign io_lsu_addr      = ex_mem_alu_res;
  assign io_lsu_size      = (ex_mem_funct3[1:0] == 2'b10) ? 2'b10 :
                            (ex_mem_funct3[1:0] == 2'b01) ? 2'b01 : 2'b00;
  assign io_lsu_wen       = ex_mem_is_store;
  assign io_lsu_wdata     = ex_mem_wdata;
  assign io_lsu_wmask     = (ex_mem_funct3 == 3'b010) ? 4'b1111 :
                            (ex_mem_funct3 == 3'b001) ? 4'b0011 :
                            (ex_mem_funct3 == 3'b000) ? 4'b0001 : 4'b0000;
  assign io_lsu_flush_req = !reset && !halted_r && mem_need_flush;

  reg [31:0] mem_load_data;
  always @(*) begin
    case (ex_mem_funct3)
      3'b000:  mem_load_data = {{24{io_lsu_rdata[7]}},  io_lsu_rdata[7:0]};
      3'b001:  mem_load_data = {{16{io_lsu_rdata[15]}}, io_lsu_rdata[15:0]};
      3'b010:  mem_load_data = io_lsu_rdata;
      3'b100:  mem_load_data = {24'd0, io_lsu_rdata[7:0]};
      default: mem_load_data = {16'd0, io_lsu_rdata[15:0]};
    endcase
  end

  wire [31:0] mem_wb_data_in = ex_mem_is_load ? mem_load_data : ex_mem_alu_res;
  wire        mem_is_mmio    = !ex_mem_is_fatal && (ex_mem_is_load || ex_mem_is_store) &&
                               (ex_mem_alu_res[31:27] != 5'b10000);

  // =========================================================================
  // Debug & Perf Outputs
  // =========================================================================
  assign dbg_pc          = pc_r;
  assign dbg_retire_pc   = dbg_retire_pc_r;
  assign dbg_next_pc     = dbg_next_pc_r;
  assign dbg_gprs        = {gpr[15], gpr[14], gpr[13], gpr[12], gpr[11], gpr[10], gpr[9], gpr[8],
                            gpr[7],  gpr[6],  gpr[5],  gpr[4],  gpr[3],  gpr[2],  gpr[1], 32'd0};
  assign dbg_retire      = dbg_retire_r;
  assign dbg_halted      = halted_r;
  assign dbg_inst        = dbg_inst_r;
  assign dbg_retire_mmio = dbg_retire_mmio_r;
  assign dbg_intr_taken  = dbg_intr_taken_r;
  assign dbg_intr_cause  = dbg_intr_cause_r;

  assign perf_cycles      = perf_cycles_r;
  assign perf_insts       = perf_insts_r;
  assign perf_load_stalls = perf_load_stalls_r;
  assign perf_br_total    = perf_br_total_r;
  assign perf_br_mispred  = perf_br_mispred_r;

  // =========================================================================
  // Sequential Pipeline Update
  // =========================================================================
  always @(posedge clock) begin
    if (reset) begin
      for (i = 1; i < 16; i = i + 1) gpr[i] <= 32'd0;
      for (i = 0; i < BP_ENTRIES; i = i + 1) begin
        bht_r[i]           <= 2'b01;
        btb_valid_r[i]     <= 1'b0;
        btb_tag_r[i]       <= {BTB_TAG_BITS{1'b0}};
        btb_target_r[i]    <= 32'd0;
        btb_is_branch_r[i] <= 1'b0;
        btb_is_call_r[i]   <= 1'b0;
        btb_is_ret_r[i]    <= 1'b0;
      end
      ghr_r <= {BP_BITS{1'b0}};
      for (i = 0; i < 8; i = i + 1) begin
        ras_r[i] <= 32'd0;
      end
      ras_sp_r          <= 3'd0;

      mcycle_r          <= 64'd0;
      csr_mstatus       <= 32'h00001800;
      csr_mie           <= 32'd0;
      csr_mtvec         <= 32'd0;
      csr_mscratch      <= 32'd0;
      csr_mepc          <= 32'd0;
      csr_mcause        <= 32'd0;

      pc_r              <= RESET_PC;
      stop_fetch_r      <= 1'b0;
      if_done_r         <= 1'b0;
      if_inst_buf_r     <= 32'd0;
      if_err_buf_r      <= 1'b0;

      if_id_valid       <= 1'b0;
      if_id_pc          <= 32'd0;
      if_id_inst        <= 32'd0;
      if_id_pred_pc     <= 32'd0;
      if_id_pred_taken  <= 1'b0;
      if_id_bht_idx     <= {BP_BITS{1'b0}};
      if_id_ras_sp      <= 3'd0;
      if_id_fetch_err   <= 1'b0;

      id_ex_valid       <= 1'b0;
      id_ex_pc          <= 32'd0;
      id_ex_inst        <= 32'd0;
      id_ex_pred_pc     <= 32'd0;
      id_ex_pred_taken  <= 1'b0;
      id_ex_bht_idx     <= {BP_BITS{1'b0}};
      id_ex_ras_sp      <= 3'd0;
      id_ex_fetch_err   <= 1'b0;
      id_ex_rs1_val     <= 32'd0;
      id_ex_rs2_val     <= 32'd0;
      id_ex_imm         <= 32'd0;
      id_ex_rs1         <= 5'd0;
      id_ex_rs2         <= 5'd0;
      id_ex_rd          <= 5'd0;
      id_ex_funct3      <= 3'd0;
      id_ex_funct7_b5   <= 1'b0;
      id_ex_csr_addr    <= 12'd0;
      id_ex_is_lui      <= 1'b0;
      id_ex_is_auipc    <= 1'b0;
      id_ex_is_jal      <= 1'b0;
      id_ex_is_jalr     <= 1'b0;
      id_ex_is_branch   <= 1'b0;
      id_ex_is_load     <= 1'b0;
      id_ex_is_store    <= 1'b0;
      id_ex_is_alu_imm  <= 1'b0;
      id_ex_is_alu_reg  <= 1'b0;
      id_ex_is_muldiv   <= 1'b0;
      id_ex_is_fence_i  <= 1'b0;
      id_ex_is_ecall    <= 1'b0;
      id_ex_is_ebreak   <= 1'b0;
      id_ex_is_mret     <= 1'b0;
      id_ex_is_csr      <= 1'b0;
      id_ex_is_valid    <= 1'b1;
      id_ex_is_sys      <= 1'b0;

      ex_mem_valid      <= 1'b0;
      ex_mem_pc         <= 32'd0;
      ex_mem_next_pc    <= 32'd0;
      ex_mem_inst       <= 32'd0;
      ex_mem_alu_res    <= 32'd0;
      ex_mem_wdata      <= 32'd0;
      ex_mem_rd         <= 5'd0;
      ex_mem_funct3     <= 3'd0;
      ex_mem_regwrite   <= 1'b0;
      ex_mem_is_load    <= 1'b0;
      ex_mem_is_store   <= 1'b0;
      ex_mem_is_fence_i <= 1'b0;
      ex_mem_is_ebreak  <= 1'b0;
      ex_mem_is_fatal   <= 1'b0;
      ex_mem_is_sys     <= 1'b0;

      mem_wb_valid      <= 1'b0;
      mem_wb_pc         <= 32'd0;
      mem_wb_next_pc    <= 32'd0;
      mem_wb_inst       <= 32'd0;
      mem_wb_wdata      <= 32'd0;
      mem_wb_rd         <= 5'd0;
      mem_wb_regwrite   <= 1'b0;
      mem_wb_mmio       <= 1'b0;
      mem_wb_is_ebreak  <= 1'b0;
      mem_wb_is_fatal   <= 1'b0;

      dbg_retire_r      <= 1'b0;
      dbg_retire_pc_r   <= RESET_PC;
      dbg_next_pc_r     <= RESET_PC;
      dbg_inst_r        <= 32'd0;
      dbg_retire_mmio_r <= 1'b0;
      dbg_intr_taken_r  <= 1'b0;
      dbg_intr_cause_r  <= 32'd0;
      halted_r          <= 1'b0;

      perf_cycles_r      <= 64'd0;
      perf_insts_r       <= 64'd0;
      perf_load_stalls_r <= 64'd0;
      perf_br_total_r    <= 64'd0;
      perf_br_mispred_r  <= 64'd0;
    end else if (!halted_r) begin
      mcycle_r         <= mcycle_r + 64'd1;
      perf_cycles_r    <= perf_cycles_r + 64'd1;
      dbg_retire_r     <= 1'b0;
      dbg_intr_taken_r <= 1'b0;

      if (mem_stall) begin
        // Pipeline frozen while MEM waits on DCache / fence.i flush.
        if (io_ifu_respValid && !if_done_r) begin
          if_done_r     <= 1'b1;
          if_inst_buf_r <= io_ifu_rdata;
          if_err_buf_r  <= io_ifu_respErr;
        end
      end else if (intr_take) begin
        // Precise Machine Interrupt entry (MEIP or MTIP; back-end completely drained)
        csr_mepc         <= if_id_valid ? if_id_pc : pc_r;
        csr_mcause       <= intr_cause;
        csr_mstatus      <= 32'h0000_1800 | {24'd0, csr_mstatus[3], 3'b000, 1'b0, 3'b000};
        pc_r             <= csr_mtvec;
        if_id_valid      <= 1'b0;
        if_done_r        <= 1'b0;
        ras_sp_r         <= if_id_valid ? if_id_ras_sp : ras_sp_r;
        dbg_intr_taken_r <= 1'b1;
        dbg_intr_cause_r <= intr_cause;
        dbg_next_pc_r    <= csr_mtvec;
      end else begin
        // -------------------------------------------------------------------
        // WB stage: retire instruction & commit GPR write
        // -------------------------------------------------------------------
        if (mem_wb_valid) begin
          dbg_retire_r      <= 1'b1;
          dbg_retire_pc_r   <= mem_wb_pc;
          dbg_next_pc_r     <= mem_wb_next_pc;
          dbg_inst_r        <= mem_wb_inst;
          dbg_retire_mmio_r <= mem_wb_mmio;
          perf_insts_r      <= perf_insts_r + 64'd1;

          if (mem_wb_is_fatal) begin
            gpr[10]  <= 32'hdead0bad;
            halted_r <= 1'b1;
          end else if (mem_wb_is_ebreak) begin
            halted_r <= 1'b1;
          end else if (mem_wb_regwrite && (mem_wb_rd != 5'd0) && !mem_wb_rd[4]) begin
            gpr[mem_wb_rd[3:0]] <= mem_wb_wdata;
          end
        end

        // -------------------------------------------------------------------
        // MEM -> WB
        // -------------------------------------------------------------------
        mem_wb_valid     <= ex_mem_valid;
        mem_wb_pc        <= ex_mem_pc;
        mem_wb_next_pc   <= ex_mem_next_pc;
        mem_wb_inst      <= ex_mem_inst;
        mem_wb_wdata     <= mem_wb_data_in;
        mem_wb_rd        <= ex_mem_rd;
        mem_wb_regwrite  <= ex_mem_regwrite;
        mem_wb_mmio      <= mem_is_mmio;
        mem_wb_is_ebreak <= ex_mem_is_ebreak;
        mem_wb_is_fatal  <= ex_mem_is_fatal;

        // -------------------------------------------------------------------
        // EX -> MEM (+ CSR / Exception / Branch Predictor Training)
        // -------------------------------------------------------------------
        if (ex_stall) begin
          // Hold IF/ID/EX while multi-cycle RV32M op executes; insert bubble to MEM
          ex_mem_valid <= 1'b0;
          if (io_ifu_respValid && !if_done_r) begin
            if_done_r     <= 1'b1;
            if_inst_buf_r <= io_ifu_rdata;
            if_err_buf_r  <= io_ifu_respErr;
          end
        end else begin
          ex_mem_valid      <= id_ex_valid;
          ex_mem_pc         <= id_ex_pc;
          ex_mem_next_pc    <= ex_actual_next_pc;
          ex_mem_inst       <= id_ex_inst;
          ex_mem_alu_res    <= ex_alu_res;
          ex_mem_wdata      <= ex_rs2_val;
          ex_mem_rd         <= id_ex_rd;
          ex_mem_funct3     <= id_ex_funct3;
          ex_mem_regwrite   <= ex_regwrite;
          ex_mem_is_load    <= !ex_is_fault && id_ex_is_load;
          ex_mem_is_store   <= !ex_is_fault && id_ex_is_store;
          ex_mem_is_fence_i <= !ex_is_fault && id_ex_is_fence_i;
          ex_mem_is_ebreak  <= !ex_is_fault && id_ex_is_ebreak;
          ex_mem_is_fatal   <= ex_fatal_halt;
          ex_mem_is_sys     <= id_ex_is_sys || ex_is_fault;

          if (id_ex_valid) begin
            // CSR & trap updates (with WARL masks matching NEMU)
            if (ex_trap_to_mtvec) begin
              csr_mepc    <= id_ex_pc;
              csr_mcause  <= ex_trap_cause;
              csr_mstatus <= 32'h0000_1800 | {24'd0, csr_mstatus[3], 3'b000, 1'b0, 3'b000};
            end else if (!ex_is_fault && id_ex_is_mret) begin
              csr_mstatus <= 32'h0000_1800 | {24'd0, 1'b1, 3'b000, csr_mstatus[7], 3'b000};
            end else if (ex_csr_wen) begin
              case (id_ex_csr_addr)
                12'h300: csr_mstatus  <= 32'h0000_1800 | (ex_csr_wdata & 32'h0000_0088);
                12'h304: csr_mie      <= ex_csr_wdata & mie_wr_mask;
                12'h305: csr_mtvec    <= ex_csr_wdata & ~32'h3;
                12'h340: csr_mscratch <= ex_csr_wdata;
                12'h341: csr_mepc     <= ex_csr_wdata & ~32'h3;
                12'h342: csr_mcause   <= ex_csr_wdata;
                12'hB00: mcycle_r     <= {mcycle_r[63:32], ex_csr_wdata};
                12'hB80: mcycle_r     <= {ex_csr_wdata, mcycle_r[31:0]};
                default: ;
              endcase
            end

            // Branch predictor training (Gshare BHT, typed BTB, fence.i invalidate)
            if (!ex_is_fault && id_ex_is_fence_i) begin
              for (i = 0; i < BP_ENTRIES; i = i + 1) begin
                btb_valid_r[i] <= 1'b0;
              end
            end else if (!ex_is_fault && id_ex_is_branch) begin
              perf_br_total_r <= perf_br_total_r + 64'd1;
              if (ex_mispred) begin
                perf_br_mispred_r <= perf_br_mispred_r + 64'd1;
              end
              ghr_r <= {ghr_r[BP_BITS-2:0], ex_branch_taken};
              if (ex_branch_taken) begin
                if (bht_r[id_ex_bht_idx] != 2'b11) bht_r[id_ex_bht_idx] <= bht_r[id_ex_bht_idx] + 2'd1;
                btb_valid_r[ex_btb_idx]     <= 1'b1;
                btb_tag_r[ex_btb_idx]       <= id_ex_pc[31:BP_BITS+2];
                btb_target_r[ex_btb_idx]    <= ex_br_target;
                btb_is_branch_r[ex_btb_idx] <= 1'b1;
                btb_is_call_r[ex_btb_idx]   <= 1'b0;
                btb_is_ret_r[ex_btb_idx]    <= 1'b0;
              end else begin
                if (bht_r[id_ex_bht_idx] != 2'b00) bht_r[id_ex_bht_idx] <= bht_r[id_ex_bht_idx] - 2'd1;
              end
            end else if (!ex_is_fault && id_ex_is_jal) begin
              // Unconditional JAL: install typed BTB entry, do NOT pollute BHT!
              btb_valid_r[ex_btb_idx]     <= 1'b1;
              btb_tag_r[ex_btb_idx]       <= id_ex_pc[31:BP_BITS+2];
              btb_target_r[ex_btb_idx]    <= ex_jal_target;
              btb_is_branch_r[ex_btb_idx] <= 1'b0;
              btb_is_call_r[ex_btb_idx]   <= ex_is_call;
              btb_is_ret_r[ex_btb_idx]    <= 1'b0;
            end else if (!ex_is_fault && id_ex_is_jalr) begin
              // Indirect JALR / RET: track accuracy, install typed BTB entry, do NOT pollute BHT!
              perf_br_total_r <= perf_br_total_r + 64'd1;
              if (ex_mispred) begin
                perf_br_mispred_r <= perf_br_mispred_r + 64'd1;
              end
              btb_valid_r[ex_btb_idx]     <= 1'b1;
              btb_tag_r[ex_btb_idx]       <= id_ex_pc[31:BP_BITS+2];
              btb_target_r[ex_btb_idx]    <= ex_jalr_target;
              btb_is_branch_r[ex_btb_idx] <= 1'b0;
              btb_is_call_r[ex_btb_idx]   <= ex_is_call;
              btb_is_ret_r[ex_btb_idx]    <= ex_is_ret;
            end else if (id_ex_pred_taken) begin
              btb_valid_r[ex_btb_idx] <= 1'b0;
            end
          end

          // -----------------------------------------------------------------
          // ID -> EX and IF -> ID and PC / RAS update
          // -----------------------------------------------------------------
          if (ex_flush) begin
            id_ex_valid <= 1'b0;
            if_id_valid <= 1'b0;
            if_done_r   <= 1'b0;
            pc_r        <= ex_actual_next_pc;

            // Recover RAS pointer (and push return addr if cold-miss call flushed)
            if (ex_is_fault || ex_trap_to_mtvec) begin
              ras_sp_r <= id_ex_ras_sp;
            end else begin
              ras_sp_r <= ex_post_ras_sp;
              if (ex_is_call) begin
                ras_r[ex_is_ret ? (id_ex_ras_sp - 3'd1) : id_ex_ras_sp] <= ex_pc_plus4;
              end
            end

            if ((!ex_is_fault && id_ex_is_ebreak) || ex_fatal_halt) begin
              stop_fetch_r <= 1'b1;
            end
          end else if (id_stall) begin
            id_ex_valid <= 1'b0;
            if (load_use_hazard) begin
              perf_load_stalls_r <= perf_load_stalls_r + 64'd1;
            end
            if (io_ifu_respValid && !if_done_r) begin
              if_done_r     <= 1'b1;
              if_inst_buf_r <= io_ifu_rdata;
              if_err_buf_r  <= io_ifu_respErr;
            end
          end else begin
            // Advance ID -> EX
            id_ex_valid      <= if_id_valid;
            id_ex_pc         <= if_id_pc;
            id_ex_inst       <= if_id_inst;
            id_ex_pred_pc    <= if_id_pred_pc;
            id_ex_pred_taken <= if_id_pred_taken;
            id_ex_bht_idx    <= if_id_bht_idx;
            id_ex_ras_sp     <= if_id_ras_sp;
            id_ex_fetch_err  <= if_id_fetch_err;
            id_ex_rs1_val    <= id_rs1_val;
            id_ex_rs2_val    <= id_rs2_val;
            id_ex_imm        <= id_imm;
            id_ex_rs1        <= id_rs1;
            id_ex_rs2        <= id_rs2;
            id_ex_rd         <= id_rd;
            id_ex_funct3     <= id_funct3;
            id_ex_funct7_b5  <= id_funct7[5];
            id_ex_csr_addr   <= id_csr_addr;
            id_ex_is_lui     <= id_is_lui;
            id_ex_is_auipc   <= id_is_auipc;
            id_ex_is_jal     <= id_is_jal;
            id_ex_is_jalr    <= id_is_jalr;
            id_ex_is_branch  <= id_is_branch;
            id_ex_is_load    <= id_is_load;
            id_ex_is_store   <= id_is_store;
            id_ex_is_alu_imm <= id_is_alu_imm;
            id_ex_is_alu_reg <= id_is_alu_reg;
            id_ex_is_muldiv  <= id_is_muldiv;
            id_ex_is_fence_i <= id_is_fence_i;
            id_ex_is_ecall   <= id_is_ecall;
            id_ex_is_ebreak  <= id_is_ebreak;
            id_ex_is_mret    <= id_is_mret;
            id_ex_is_csr     <= id_is_csr;
            id_ex_is_valid   <= id_is_valid;
            id_ex_is_sys     <= id_is_sys;

            // Advance IF -> ID
            if (if_ready && !stop_fetch_r) begin
              if_id_valid      <= 1'b1;
              if_id_pc         <= pc_r;
              if_id_inst       <= if_inst;
              if_id_pred_pc    <= if_pred_pc;
              if_id_pred_taken <= if_pred_tkn;
              if_id_bht_idx    <= if_bht_idx;
              if_id_ras_sp     <= ras_sp_r;
              if_id_fetch_err  <= if_fetch_err;
              pc_r             <= if_pred_pc;
              if_done_r        <= 1'b0;

              // Speculative RAS push/pop on BTB hit
              if (if_btb_hit && if_btb_is_call && if_btb_is_ret) begin
                ras_r[if_ras_top] <= pc_r + 32'd4;
              end else if (if_btb_hit && if_btb_is_call) begin
                ras_r[ras_sp_r] <= pc_r + 32'd4;
                ras_sp_r        <= ras_sp_r + 3'd1;
              end else if (if_btb_hit && if_btb_is_ret) begin
                ras_sp_r <= ras_sp_r - 3'd1;
              end
            end else begin
              if_id_valid <= 1'b0;
            end
          end
        end
      end
    end else begin
      dbg_retire_r     <= 1'b0;
      dbg_intr_taken_r <= 1'b0;
    end
  end
endmodule
