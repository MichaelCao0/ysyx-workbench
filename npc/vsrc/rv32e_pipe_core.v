// Stage C: Synthesizable 5-stage pipelined RV32E + Zicsr processor (IF -> ID -> EX -> MEM -> WB)
// Features: 64-entry 2-bit BHT + BTB, full EX-to-EX / MEM-to-EX / WB-to-ID forwarding,
// load-use hazard stall, CSR/system serialization, precise retirement & DiffTest debug signals.
module rv32e_pipe_core #(
  parameter [31:0] RESET_PC = 32'h80000000,
  parameter [31:0] MARCHID  = 32'h6d696368
) (
  input          clock,
  input          reset,

  // ICache interface
  output         io_ifu_reqValid,
  output [31:0]  io_ifu_addr,
  output         io_ifu_fence_i,
  input          io_ifu_respValid,
  input  [31:0]  io_ifu_rdata,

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
  reg [31:0] csr_mip;

  // Branch predictor: 64-entry 2-bit BHT + BTB
  reg [1:0]  bht_r        [0:63];
  reg        btb_valid_r  [0:63];
  reg [23:0] btb_tag_r    [0:63];
  reg [31:0] btb_target_r [0:63];

  // IF stage registers
  reg [31:0] pc_r;
  reg        stop_fetch_r;
  reg        if_done_r;
  reg [31:0] if_inst_buf_r;

  // IF/ID pipeline registers
  reg        if_id_valid;
  reg [31:0] if_id_pc;
  reg [31:0] if_id_inst;
  reg [31:0] if_id_pred_pc;
  reg        if_id_pred_taken;

  // ID/EX pipeline registers
  reg        id_ex_valid;
  reg [31:0] id_ex_pc;
  reg [31:0] id_ex_inst;
  reg [31:0] id_ex_pred_pc;
  reg        id_ex_pred_taken;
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
  reg        ex_mem_is_valid;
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
  reg        mem_wb_is_valid;

  // Registered debug & perf counters
  reg        dbg_retire_r;
  reg [31:0] dbg_retire_pc_r;
  reg [31:0] dbg_next_pc_r;
  reg [31:0] dbg_inst_r;
  reg        dbg_retire_mmio_r;
  reg        halted_r;

  reg [63:0] perf_cycles_r;
  reg [63:0] perf_insts_r;
  reg [63:0] perf_load_stalls_r;
  reg [63:0] perf_br_total_r;
  reg [63:0] perf_br_mispred_r;

  // =========================================================================
  // Stage 1: IF (Branch Prediction + ICache request)
  // =========================================================================
  wire [5:0]  if_bht_idx   = pc_r[7:2];
  wire        if_btb_hit   = btb_valid_r[if_bht_idx] && (btb_tag_r[if_bht_idx] == pc_r[31:8]);
  wire        if_pred_tkn  = if_btb_hit && bht_r[if_bht_idx][1];
  wire [31:0] if_pred_pc   = if_pred_tkn ? btb_target_r[if_bht_idx] : (pc_r + 32'd4);

  wire        mem_need_dcache = ex_mem_valid && ex_mem_is_valid && (ex_mem_is_load || ex_mem_is_store);
  wire        mem_need_flush  = ex_mem_valid && ex_mem_is_valid && ex_mem_is_fence_i;
  wire        mem_stall       = (mem_need_dcache && !io_lsu_respValid) ||
                                (mem_need_flush  && !io_lsu_flush_done);

  assign io_ifu_fence_i  = mem_need_flush;
  assign io_ifu_reqValid = !reset && !halted_r && !stop_fetch_r && !if_done_r && !mem_need_flush;
  assign io_ifu_addr     = pc_r;

  wire        if_ready = if_done_r || io_ifu_respValid;
  wire [31:0] if_inst  = if_done_r ? if_inst_buf_r : io_ifu_rdata;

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

  wire id_is_fence   = (id_opcode == 7'b0001111) && (id_funct3 == 3'b000);
  wire id_is_fence_i = (id_opcode == 7'b0001111) && (id_funct3 == 3'b001);
  wire id_is_ecall   = (if_id_inst == 32'h00000073);
  wire id_is_ebreak  = (if_id_inst == 32'h00100073);
  wire id_is_mret    = (if_id_inst == 32'h30200073);
  wire id_is_csr     = (id_opcode == 7'b1110011) &&
                       ((id_funct3 == 3'b001) || (id_funct3 == 3'b010) || (id_funct3 == 3'b011) ||
                        (id_funct3 == 3'b101) || (id_funct3 == 3'b110) || (id_funct3 == 3'b111));

  wire id_uses_rs1 = id_is_jalr || id_is_branch || id_is_load || id_is_store ||
                     id_is_alu_imm || id_is_alu_reg ||
                     (id_is_csr && !id_funct3[2]);
  wire id_uses_rs2 = id_is_branch || id_is_store || id_is_alu_reg;
  wire id_uses_rd  = id_is_lui || id_is_auipc || id_is_jal || id_is_jalr ||
                     id_is_load || id_is_alu_imm || id_is_alu_reg || id_is_csr;

  wire id_reg_bounds_ok = (!id_uses_rs1 || !id_rs1[4]) &&
                          (!id_uses_rs2 || !id_rs2[4]) &&
                          (!id_uses_rd  || !id_rd[4]);

  wire id_is_valid = (id_is_lui || id_is_auipc || id_is_jal || id_is_jalr || id_is_branch ||
                      id_is_load || id_is_store || id_is_alu_imm || id_is_alu_reg ||
                      id_is_fence || id_is_fence_i || id_is_ecall || id_is_ebreak ||
                      id_is_mret || id_is_csr) && id_reg_bounds_ok;

  wire id_is_sys = id_is_csr || id_is_ecall || id_is_mret || id_is_fence_i || id_is_ebreak || !id_is_valid;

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
  wire id_stall   = load_use_hazard || sys_hazard;

  // =========================================================================
  // Stage 3: EX (Forwarding + ALU + Branch/Jump + CSR)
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

  wire [31:0] ex_zimm = {27'd0, id_ex_rs1};

  // CSR read & write data
  reg [31:0] ex_csr_rdata;
  always @(*) begin
    case (id_ex_csr_addr)
      12'h300: ex_csr_rdata = csr_mstatus;
      12'h304: ex_csr_rdata = csr_mie;
      12'h305: ex_csr_rdata = csr_mtvec;
      12'h340: ex_csr_rdata = csr_mscratch;
      12'h341: ex_csr_rdata = csr_mepc;
      12'h342: ex_csr_rdata = csr_mcause;
      12'h344: ex_csr_rdata = csr_mip;
      12'hB00: ex_csr_rdata = mcycle_r[31:0];
      12'hB80: ex_csr_rdata = mcycle_r[63:32];
      12'hF11: ex_csr_rdata = 32'h79737978; // "ysyx"
      12'hF12: ex_csr_rdata = MARCHID;
      default: ex_csr_rdata = 32'd0;
    endcase
  end

  wire ex_csr_wen = id_ex_is_valid && id_ex_is_csr && (
                      (id_ex_funct3 == 3'b001) || (id_ex_funct3 == 3'b101) ||
                      (id_ex_rs1 != 5'd0)
                    );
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

  // ALU & Next-PC computation
  reg [31:0] ex_alu_res;
  reg [31:0] ex_actual_next_pc;
  reg        ex_regwrite;

  wire [31:0] ex_pc_plus4 = id_ex_pc + 32'd4;
  wire [4:0]  ex_shamt    = id_ex_is_alu_imm ? id_ex_rs2 : ex_rs2_val[4:0];

  always @(*) begin
    ex_alu_res        = 32'd0;
    ex_actual_next_pc = ex_pc_plus4;
    ex_regwrite       = 1'b0;

    if (id_ex_is_lui) begin
      ex_alu_res  = id_ex_imm;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_auipc) begin
      ex_alu_res  = id_ex_pc + id_ex_imm;
      ex_regwrite = 1'b1;
    end else if (id_ex_is_jal) begin
      ex_alu_res        = ex_pc_plus4;
      ex_actual_next_pc = id_ex_pc + id_ex_imm;
      ex_regwrite       = 1'b1;
    end else if (id_ex_is_jalr) begin
      ex_alu_res        = ex_pc_plus4;
      ex_actual_next_pc = (ex_rs1_val + id_ex_imm) & 32'hfffffffe;
      ex_regwrite       = 1'b1;
    end else if (id_ex_is_branch) begin
      ex_actual_next_pc = ex_branch_taken ? (id_ex_pc + id_ex_imm) : ex_pc_plus4;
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
  wire ex_flush   = id_ex_valid && (ex_mispred || id_ex_is_fence_i || id_ex_is_ebreak || !id_ex_is_valid);
  wire [5:0] ex_bht_idx = id_ex_pc[7:2];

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
  wire        mem_is_mmio    = (ex_mem_is_load || ex_mem_is_store) && (ex_mem_alu_res[31:28] != 4'h8);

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
      for (i = 0; i < 64; i = i + 1) begin
        bht_r[i]        <= 2'b01;
        btb_valid_r[i]  <= 1'b0;
        btb_tag_r[i]    <= 24'd0;
        btb_target_r[i] <= 32'd0;
      end
      mcycle_r          <= 64'd0;
      csr_mstatus       <= 32'h00001800;
      csr_mie           <= 32'd0;
      csr_mtvec         <= 32'd0;
      csr_mscratch      <= 32'd0;
      csr_mepc          <= 32'd0;
      csr_mcause        <= 32'd0;
      csr_mip           <= 32'd0;

      pc_r              <= RESET_PC;
      stop_fetch_r      <= 1'b0;
      if_done_r         <= 1'b0;
      if_inst_buf_r     <= 32'd0;

      if_id_valid       <= 1'b0;
      if_id_pc          <= 32'd0;
      if_id_inst        <= 32'd0;
      if_id_pred_pc     <= 32'd0;
      if_id_pred_taken  <= 1'b0;

      id_ex_valid       <= 1'b0;
      id_ex_pc          <= 32'd0;
      id_ex_inst        <= 32'd0;
      id_ex_pred_pc     <= 32'd0;
      id_ex_pred_taken  <= 1'b0;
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
      ex_mem_is_valid   <= 1'b1;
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
      mem_wb_is_valid   <= 1'b1;

      dbg_retire_r      <= 1'b0;
      dbg_retire_pc_r   <= RESET_PC;
      dbg_next_pc_r     <= RESET_PC;
      dbg_inst_r        <= 32'd0;
      dbg_retire_mmio_r <= 1'b0;
      halted_r          <= 1'b0;

      perf_cycles_r      <= 64'd0;
      perf_insts_r       <= 64'd0;
      perf_load_stalls_r <= 64'd0;
      perf_br_total_r    <= 64'd0;
      perf_br_mispred_r  <= 64'd0;
    end else if (!halted_r) begin
      mcycle_r      <= mcycle_r + 64'd1;
      perf_cycles_r <= perf_cycles_r + 64'd1;
      dbg_retire_r  <= 1'b0;

      if (mem_stall) begin
        // Pipeline frozen while MEM waits on DCache / fence.i flush.
        // Capture ICache response if it arrives during MEM stall.
        if (io_ifu_respValid && !if_done_r) begin
          if_done_r     <= 1'b1;
          if_inst_buf_r <= io_ifu_rdata;
        end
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

          if (!mem_wb_is_valid) begin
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
        mem_wb_is_valid  <= ex_mem_is_valid;

        // -------------------------------------------------------------------
        // EX -> MEM (+ CSR / Exception / Branch Predictor Training)
        // -------------------------------------------------------------------
        ex_mem_valid      <= id_ex_valid;
        ex_mem_pc         <= id_ex_pc;
        ex_mem_next_pc    <= ex_actual_next_pc;
        ex_mem_inst       <= id_ex_inst;
        ex_mem_alu_res    <= ex_alu_res;
        ex_mem_wdata      <= ex_rs2_val;
        ex_mem_rd         <= id_ex_rd;
        ex_mem_funct3     <= id_ex_funct3;
        ex_mem_regwrite   <= ex_regwrite;
        ex_mem_is_load    <= id_ex_is_load;
        ex_mem_is_store   <= id_ex_is_store;
        ex_mem_is_fence_i <= id_ex_is_fence_i;
        ex_mem_is_ebreak  <= id_ex_is_ebreak;
        ex_mem_is_valid   <= id_ex_is_valid;
        ex_mem_is_sys     <= id_ex_is_sys;

        if (id_ex_valid) begin
          // CSR & trap updates
          if (id_ex_is_valid) begin
            if (id_ex_is_ecall) begin
              csr_mepc    <= id_ex_pc;
              csr_mcause  <= 32'd11;
              csr_mstatus <= {csr_mstatus[31:13], 2'b11, csr_mstatus[10:8], csr_mstatus[3], csr_mstatus[6:4], 1'b0, csr_mstatus[2:0]};
            end else if (id_ex_is_mret) begin
              csr_mstatus <= {csr_mstatus[31:13], 2'b11, csr_mstatus[10:8], 1'b1, csr_mstatus[6:4], csr_mstatus[7], csr_mstatus[2:0]};
            end else if (ex_csr_wen) begin
              case (id_ex_csr_addr)
                12'h300: csr_mstatus  <= ex_csr_wdata;
                12'h304: csr_mie      <= ex_csr_wdata;
                12'h305: csr_mtvec    <= ex_csr_wdata;
                12'h340: csr_mscratch <= ex_csr_wdata;
                12'h341: csr_mepc     <= ex_csr_wdata;
                12'h342: csr_mcause   <= ex_csr_wdata;
                12'h344: csr_mip      <= ex_csr_wdata;
                12'hB00: mcycle_r     <= {mcycle_r[63:32], ex_csr_wdata};
                12'hB80: mcycle_r     <= {ex_csr_wdata, mcycle_r[31:0]};
                default: ;
              endcase
            end
          end

          // Branch predictor training, fence.i invalidation & stale BTB cleanup
          if (id_ex_is_valid && id_ex_is_fence_i) begin
            for (i = 0; i < 64; i = i + 1) begin
              btb_valid_r[i] <= 1'b0;
            end
          end else if (id_ex_is_valid && id_ex_is_branch) begin
            perf_br_total_r <= perf_br_total_r + 64'd1;
            if (ex_mispred) begin
              perf_br_mispred_r <= perf_br_mispred_r + 64'd1;
            end
            if (ex_branch_taken) begin
              if (bht_r[ex_bht_idx] != 2'b11) bht_r[ex_bht_idx] <= bht_r[ex_bht_idx] + 2'd1;
              btb_valid_r[ex_bht_idx]  <= 1'b1;
              btb_tag_r[ex_bht_idx]    <= id_ex_pc[31:8];
              btb_target_r[ex_bht_idx] <= id_ex_pc + id_ex_imm;
            end else begin
              if (bht_r[ex_bht_idx] != 2'b00) bht_r[ex_bht_idx] <= bht_r[ex_bht_idx] - 2'd1;
            end
          end else if (id_ex_is_valid && id_ex_is_jal) begin
            bht_r[ex_bht_idx]        <= 2'b11;
            btb_valid_r[ex_bht_idx]  <= 1'b1;
            btb_tag_r[ex_bht_idx]    <= id_ex_pc[31:8];
            btb_target_r[ex_bht_idx] <= id_ex_pc + id_ex_imm;
          end else if (id_ex_pred_taken) begin
            btb_valid_r[ex_bht_idx]  <= 1'b0;
          end
        end

        // -------------------------------------------------------------------
        // ID -> EX and IF -> ID and PC update
        // -------------------------------------------------------------------
        if (ex_flush) begin
          id_ex_valid <= 1'b0;
          if_id_valid <= 1'b0;
          if_done_r   <= 1'b0;
          pc_r        <= ex_actual_next_pc;
          if (id_ex_is_ebreak || !id_ex_is_valid) begin
            stop_fetch_r <= 1'b1;
          end
        end else if (id_stall) begin
          id_ex_valid <= 1'b0;
          if (load_use_hazard) begin
            perf_load_stalls_r <= perf_load_stalls_r + 64'd1;
          end
          // Hold IF/ID and PC; buffer ICache response if it arrives during stall
          if (io_ifu_respValid && !if_done_r) begin
            if_done_r     <= 1'b1;
            if_inst_buf_r <= io_ifu_rdata;
          end
        end else begin
          // Advance ID -> EX
          id_ex_valid      <= if_id_valid;
          id_ex_pc         <= if_id_pc;
          id_ex_inst       <= if_id_inst;
          id_ex_pred_pc    <= if_id_pred_pc;
          id_ex_pred_taken <= if_id_pred_taken;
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
            pc_r             <= if_pred_pc;
            if_done_r        <= 1'b0;
          end else begin
            if_id_valid <= 1'b0;
          end
        end
      end
    end else begin
      dbg_retire_r <= 1'b0;
    end
  end
endmodule
