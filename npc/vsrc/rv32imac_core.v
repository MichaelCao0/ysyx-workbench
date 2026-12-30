// Synthesizable 5-stage Pipelined RV32IMAC + M/S/U + Sv32 Core
// Stages: IF -> ID -> EX -> MEM -> WB
// Features:
// - Full RV32I + RV32M (via rv32e_muldiv) + RV32A (lr.w/sc.w/amo*.w) + RV32C (16-bit RVC)
// - Hardware 2-byte-aligned RVC/RV32 fetch including 4B & 4KB cross-page straddling
// - Hardware unaligned load/store (lb/lh/lw/lbu/lhu/sb/sh/sw) with atomic cross-page fault check
// - Full M/S/U privilege modes, CSR map, medeleg/mideleg, direct & vectored traps, PMP CSRs
// - IF predecode + Parameterized Tournament Gshare/Bimodal BHT + ASID/Priv BTB + Spec/Checkpointed RAS
// - 16-bit RVC fetch buffer + dual-word ICache hit support + WB->MEM store-data forwarding
// - Single ordered post-WB architectural commit & interrupt tap for live DiffTest
module rv32imac_core #(
  parameter integer BTB_ENTRIES        = 256,
  parameter integer BHT_GSHARE_ENTRIES = 2048,
  parameter integer BHT_BIMOD_ENTRIES  = 1024,
  parameter integer RAS_ENTRIES        = 16
) (
  input         clock,
  input         reset,

  // MMU CSR & TLB interfaces
  output [31:0] csr_satp_o,
  output [1:0]  csr_priv_o,
  output        csr_mstatus_mprv_o,
  output [1:0]  csr_mstatus_mpp_o,
  output        csr_mstatus_sum_o,
  output        csr_mstatus_mxr_o,
  output        tlb_flush_o,
  output        tlb_flush_by_va_o,
  output [19:0] tlb_flush_vpn_o,
  output        tlb_flush_by_asid_o,
  output [8:0]  tlb_flush_asid_o,

  output        itlb_req_o,
  output [31:0] itlb_va_o,
  output        itlb_cancel_o,
  output        itlb_fault_ack_o,
  input         itlb_ready_i,
  input  [31:2] itlb_pa_w_i,
  input         itlb_fault_i,
  input  [3:0]  itlb_fault_cause_i,
  input         itlb_hit_i,

  output        dtlb_req_o,
  output        dtlb_is_store_o,
  output [31:0] dtlb_va_o,
  output        dtlb_fault_ack_o,
  input         dtlb_ready_i,
  input  [31:0] dtlb_pa_i,
  input         dtlb_fault_i,
  input  [3:0]  dtlb_fault_cause_i,
  input         dtlb_hit_i,

  // ICache interface
  output        ic_req_o,
  output [31:2] ic_paddr_w_o,
  output        ic_cancel_o,
  input         ic_valid_i,
  input  [31:0] ic_rdata_i,
  input         ic_next_valid_i,
  input  [31:0] ic_rdata_hi_i,
  input         ic_err_i,

  // DCache / MMIO interface
  output reg        dc_req_o,
  output reg        dc_we_o,
  output reg [31:0] dc_paddr_o,
  output reg [31:0] dc_wdata_o,
  output reg [3:0]  dc_wstrb_o,
  output reg [1:0]  dc_size_o,
  input             dc_valid_i,
  input      [31:0] dc_rdata_i,
  input             dc_err_i,
  input             dc_paddr_ok_i,

  // fence.i cache sync
  output        fencei_req_o,
  input         fencei_done_i,

  // On-chip CLINT & PLIC signals
  input         hw_msip_i,
  input         hw_mtip_i,
  input         hw_meip_i,
  input         hw_seip_i,
  input  [63:0] clint_mtime_i,

  // Architectural post-WB commit & DiffTest tap
  output reg        dbg_commit_valid_o,
  output reg [31:0] dbg_commit_pc_o,
  output reg [31:0] dbg_commit_next_pc_o,
  output reg [31:0] dbg_commit_inst_o,
  output reg        dbg_commit_trapped_o,
  output reg [31:0] dbg_commit_trap_cause_o,
  output reg        dbg_commit_skip_diff_o,
  output reg        dbg_commit_sync_rd_diff_o,

  output reg        dbg_commit_intr_valid_o,
  output reg [31:0] dbg_commit_intr_cause_o,
  output reg [31:0] dbg_commit_intr_pc_o,
  output reg [31:0] dbg_commit_intr_target_o,

  output reg        dbg_commit_store_valid_o,
  output reg [31:0] dbg_commit_store_paddr_o,
  output reg [31:0] dbg_commit_store_wdata_o,

  output [1:0]      dbg_priv_o,
  output [31:0]     dbg_satp_o,
  output [1023:0]   dbg_gpr_flat_o,

  // Performance event pulses
  output            perf_itlb_hit_o,
  output            perf_dtlb_hit_o,
  output            perf_br_total_o,
  output            perf_br_mispred_o,
  output            perf_irq_o
);
  // =========================================================================
  // Constants & Encodings
  // =========================================================================
  localparam integer BTB_IDX_W     = $clog2(BTB_ENTRIES);
  localparam integer BTB_TAG_PC_LO = 1 + BTB_IDX_W;
  localparam integer BTB_TAG_W     = 1 + 2 + 9 + (32 - BTB_TAG_PC_LO);
  localparam integer GSHARE_W      = $clog2(BHT_GSHARE_ENTRIES);
  localparam integer BIMOD_W       = $clog2(BHT_BIMOD_ENTRIES);
  localparam integer RAS_W         = $clog2(RAS_ENTRIES);
  localparam [RAS_W-1:0] RAS_SP_ZERO  = {RAS_W{1'b0}};
  localparam [RAS_W-1:0] RAS_SP_ONE   = {{(RAS_W-1){1'b0}}, 1'b1};
  localparam [RAS_W:0]   RAS_CNT_ZERO = {(RAS_W+1){1'b0}};
  localparam [RAS_W:0]   RAS_CNT_ONE  = {{RAS_W{1'b0}}, 1'b1};
  localparam [RAS_W:0]   RAS_CNT_MAX  = {1'b1, {RAS_W{1'b0}}};

  localparam [31:0] RESET_PC = 32'h8000_0000;

  localparam [1:0] PRIV_U = 2'd0;
  localparam [1:0] PRIV_S = 2'd1;
  localparam [1:0] PRIV_M = 2'd3;

  localparam [3:0] EXC_INST_MISALIGNED  = 4'd0;
  localparam [3:0] EXC_INST_ACCESS      = 4'd1;
  localparam [3:0] EXC_ILLEGAL_INST     = 4'd2;
  localparam [3:0] EXC_BREAKPOINT       = 4'd3;
  localparam [3:0] EXC_LOAD_MISALIGNED  = 4'd4;
  localparam [3:0] EXC_LOAD_ACCESS      = 4'd5;
  localparam [3:0] EXC_STORE_MISALIGNED = 4'd6;
  localparam [3:0] EXC_STORE_ACCESS     = 4'd7;
  localparam [3:0] EXC_ECALL_U          = 4'd8;
  localparam [3:0] EXC_ECALL_S          = 4'd9;
  localparam [3:0] EXC_ECALL_M          = 4'd11;

  localparam [31:0] MSTATUS_WRITABLE_MASK = 32'h007E_19AA;
  localparam [31:0] SSTATUS_MASK          = 32'h000C_0122;
  localparam [31:0] MIP_SW_MASK           = 32'h0000_0222;
  localparam [31:0] MIE_WRITABLE_MASK     = 32'h0000_0AAA;

  // ALU ops
  localparam [3:0] ALU_ADD   = 4'd0;
  localparam [3:0] ALU_SUB   = 4'd1;
  localparam [3:0] ALU_SLL   = 4'd2;
  localparam [3:0] ALU_SLT   = 4'd3;
  localparam [3:0] ALU_SLTU  = 4'd4;
  localparam [3:0] ALU_XOR   = 4'd5;
  localparam [3:0] ALU_SRL   = 4'd6;
  localparam [3:0] ALU_SRA   = 4'd7;
  localparam [3:0] ALU_OR    = 4'd8;
  localparam [3:0] ALU_AND   = 4'd9;
  localparam [3:0] ALU_LUI   = 4'd10;
  localparam [3:0] ALU_AUIPC = 4'd11;
  localparam [3:0] ALU_LINK  = 4'd12;

  // System op types
  localparam [3:0] SYS_NONE   = 4'd0;
  localparam [3:0] SYS_CSR    = 4'd1;
  localparam [3:0] SYS_ECALL  = 4'd2;
  localparam [3:0] SYS_EBREAK = 4'd3;
  localparam [3:0] SYS_MRET   = 4'd4;
  localparam [3:0] SYS_SRET   = 4'd5;
  localparam [3:0] SYS_WFI    = 4'd6;
  localparam [3:0] SYS_SFENCE = 4'd7;
  localparam [3:0] SYS_FENCEI = 4'd8;

  // =========================================================================
  // Architectural State: GPRs, Privilege, Reservation, CSRs
  // =========================================================================
  reg [31:0] gpr_r [0:31];
  reg [1:0]  priv_r;
  reg        lr_valid_r;
  reg [31:0] lr_paddr_r;

  reg [31:0] csr_mstatus_r;
  reg [31:0] csr_medeleg_r;
  reg [31:0] csr_mideleg_r;
  reg [31:0] csr_mie_r;
  reg [31:0] csr_mtvec_r;
  reg [31:0] csr_mcounteren_r;
  reg [31:0] csr_mcountinhibit_r;
  reg [31:0] csr_mscratch_r;
  reg [31:0] csr_mepc_r;
  reg [31:0] csr_mcause_r;
  reg [31:0] csr_mtval_r;
  reg [31:0] csr_sw_mip_r;

  reg [31:0] csr_stvec_r;
  reg [31:0] csr_scounteren_r;
  reg [31:0] csr_sscratch_r;
  reg [31:0] csr_sepc_r;
  reg [31:0] csr_scause_r;
  reg [31:0] csr_stval_r;
  reg [31:0] csr_satp_r;

  reg [31:0] csr_pmpcfg_r  [0:3];
  reg [31:0] csr_pmpaddr_r [0:15];

  reg [63:0] csr_mcycle_r;
  reg [63:0] csr_minstret_r;

  // Export GPR flat vector for DiffTest
  genvar gi;
  generate
    for (gi = 0; gi < 32; gi = gi + 1) begin : gen_gpr_flat
      assign dbg_gpr_flat_o[gi*32 +: 32] = (gi == 0) ? 32'd0 : gpr_r[gi];
    end
  endgenerate

  // Export CSR state to MMU & debug
  assign csr_satp_o         = csr_satp_r;
  assign csr_priv_o         = priv_r;
  assign csr_mstatus_mprv_o = csr_mstatus_r[17];
  assign csr_mstatus_mpp_o  = csr_mstatus_r[12:11];
  assign csr_mstatus_sum_o  = csr_mstatus_r[18];
  assign csr_mstatus_mxr_o  = csr_mstatus_r[19];
  assign dbg_priv_o         = priv_r;
  assign dbg_satp_o         = csr_satp_r;

  // Effective mip = (sw_mip & MIP_SW_MASK) | hw_mip
  wire [31:0] hw_mip = {
    20'd0,
    hw_meip_i, 1'b0, hw_seip_i, 1'b0,
    hw_mtip_i, 1'b0, 1'b0,      1'b0,
    hw_msip_i, 1'b0, 1'b0,      1'b0
  };
  wire [31:0] effective_mip = (csr_sw_mip_r & MIP_SW_MASK) | hw_mip;

  // Interrupt priority arbitration (exact match to RISC-V spec & NEMU intr.c)
  wire [31:0] irq_pending_all = effective_mip & csr_mie_r;
  wire [31:0] irq_m_pend      = irq_pending_all & ~csr_mideleg_r;
  wire [31:0] irq_s_pend      = irq_pending_all &  csr_mideleg_r;
  wire        irq_m_en        = (priv_r < PRIV_M) || csr_mstatus_r[3];
  wire        irq_s_en        = (priv_r < PRIV_S) || ((priv_r == PRIV_S) && csr_mstatus_r[1]);

  reg        intr_any_pending;
  reg [31:0] intr_cause;

  always @(*) begin
    intr_any_pending = 1'b0;
    intr_cause       = 32'd0;
    if (irq_m_en && (irq_m_pend != 32'd0)) begin
      intr_any_pending = 1'b1;
      if      (irq_m_pend[11]) intr_cause = 32'h8000_000B; // MEI
      else if (irq_m_pend[3])  intr_cause = 32'h8000_0003; // MSI
      else if (irq_m_pend[7])  intr_cause = 32'h8000_0007; // MTI
      else if (irq_m_pend[9])  intr_cause = 32'h8000_0009; // SEI (non-deleg)
      else if (irq_m_pend[1])  intr_cause = 32'h8000_0001; // SSI (non-deleg)
      else                     intr_cause = 32'h8000_0005; // STI (non-deleg)
    end else if (irq_s_en && (irq_s_pend != 32'd0)) begin
      intr_any_pending = 1'b1;
      if      (irq_s_pend[9])  intr_cause = 32'h8000_0009; // SEI
      else if (irq_s_pend[1])  intr_cause = 32'h8000_0001; // SSI
      else                     intr_cause = 32'h8000_0005; // STI
    end
  end

  // =========================================================================
  // Pipeline Registers Declarations
  // =========================================================================
  // IF/ID
  reg        if_id_valid_r;
  reg [31:0] if_id_pc_r;
  reg [31:0] if_id_snpc_r;
  reg [31:0] if_id_raw_inst_r;
  reg        if_id_is_rvc_r;
  reg        if_id_trap_r;
  reg [3:0]  if_id_trap_cause_r;
  reg [31:0] if_id_trap_tval_r;
  reg                 if_id_pred_taken_r;
  reg [31:0]          if_id_pred_target_r;
  reg [GSHARE_W-1:0]  if_id_ghr_r;
  reg                 if_id_bimod_pred_r;
  reg                 if_id_gshare_pred_r;

  // ID/EX
  reg                 id_ex_valid_r;
  reg [31:0]          id_ex_pc_r;
  reg [31:0]          id_ex_snpc_r;
  reg [31:0]          id_ex_raw_inst_r;
  reg                 id_ex_trap_r;
  reg [3:0]           id_ex_trap_cause_r;
  reg [31:0]          id_ex_trap_tval_r;
  reg                 id_ex_pred_taken_r;
  reg [31:0]          id_ex_pred_target_r;
  reg [GSHARE_W-1:0]  id_ex_ghr_r;
  reg                 id_ex_bimod_pred_r;
  reg                 id_ex_gshare_pred_r;
  reg [4:0]  id_ex_rs1_r;
  reg [4:0]  id_ex_rs2_r;
  reg [4:0]  id_ex_rd_r;
  reg        id_ex_rd_we_r;
  reg [31:0] id_ex_rs1_val_r;
  reg [31:0] id_ex_rs2_val_r;
  reg [31:0] id_ex_imm_r;
  reg [3:0]  id_ex_alu_op_r;
  reg        id_ex_alu_use_imm_r;
  reg        id_ex_is_branch_r;
  reg        id_ex_is_jal_r;
  reg        id_ex_is_jalr_r;
  reg        id_ex_is_load_r;
  reg        id_ex_is_store_r;
  reg        id_ex_is_amo_r;
  reg [4:0]  id_ex_amo_op_r;
  reg        id_ex_is_muldiv_r;
  reg [2:0]  id_ex_funct3_r;
  reg [3:0]  id_ex_sys_op_r;
  reg        id_ex_sys_stall_r;
  reg [11:0] id_ex_csr_addr_r;
  reg        id_ex_csr_use_imm_r;
  reg        id_ex_is_call_r;
  reg        id_ex_is_ret_r;

  // EX/MEM
  reg        ex_mem_valid_r;
  reg [31:0] ex_mem_pc_r;
  reg [31:0] ex_mem_snpc_r;
  reg [31:0] ex_mem_next_pc_r;
  reg [31:0] ex_mem_raw_inst_r;
  reg        ex_mem_trap_r;
  reg [3:0]  ex_mem_trap_cause_r;
  reg [31:0] ex_mem_trap_tval_r;
  reg [4:0]  ex_mem_rd_r;
  reg        ex_mem_rd_we_r;
  reg [31:0] ex_mem_alu_res_r;
  reg [4:0]  ex_mem_rs2_r;
  reg [31:0] ex_mem_rs2_val_r;
  reg        ex_mem_is_load_r;
  reg        ex_mem_is_store_r;
  reg        ex_mem_is_amo_r;
  reg [4:0]  ex_mem_amo_op_r;
  reg [2:0]  ex_mem_funct3_r;
  reg [3:0]  ex_mem_sys_op_r;
  reg        ex_mem_sys_stall_r;
  reg [11:0] ex_mem_csr_addr_r;
  reg [4:0]  ex_mem_csr_rs1_r;
  reg        ex_mem_csr_use_imm_r;
  reg [31:0] ex_mem_csr_wval_r;
  reg        ex_mem_is_branch_r;
  reg        ex_mem_br_taken_r;
  reg        ex_mem_is_call_r;
  reg        ex_mem_is_ret_r;

  // MEM/WB
  reg        mem_wb_valid_r;
  reg        mem_wb_intr_valid_r;
  reg [31:0] mem_wb_intr_cause_r;
  reg [31:0] mem_wb_pc_r;
  reg [31:0] mem_wb_next_pc_r;
  reg [31:0] mem_wb_inst_r;
  reg [4:0]  mem_wb_rd_r;
  reg        mem_wb_rd_we_r;
  reg [31:0] mem_wb_wdata_r;
  reg        mem_wb_trapped_r;
  reg [31:0] mem_wb_trap_cause_r;
  reg        mem_wb_skip_diff_r;
  reg        mem_wb_sync_rd_diff_r;
  reg        mem_wb_suppress_minstret_r;
  reg        mem_wb_store_valid_r;
  reg [31:0] mem_wb_store_paddr_r;
  reg [31:0] mem_wb_store_wdata_r;

  // Forward declarations for cross-stage control
  wire        flush_mem;
  wire [31:0] mem_redirect_pc;
  wire        flush_ex;
  wire [31:0] ex_redirect_pc;
  wire        stall_mem;
  wire        stall_ex;
  wire        stall_id;
  wire        id_is_sys_stall;

  // Serializing/trapping instruction in flight pauses speculative IF fetches (pure CSR reads do not)
  wire pipe_sys_inflight =
    (if_id_valid_r && id_is_sys_stall) ||
    (id_ex_valid_r && id_ex_sys_stall_r) ||
    (ex_mem_valid_r && ex_mem_sys_stall_r);

  // =========================================================================
  // Branch Predictor:
  // - IF Combinational Predecoder (0-miss JAL/C.J/C.JAL/Bxx/C.BEQZ/C.BNEZ/RET targets)
  // - Parameterized ASID/Priv/SatpMode-tagged Indirect BTB (2-byte indexed)
  // - Tournament Direction Predictor: Bimodal + Gshare + Chooser
  //   with speculative + EX/MEM checkpointed GHR
  // - Parameterized Speculative + EX/MEM Checkpointed RAS
  // =========================================================================
  reg [BTB_ENTRIES-1:0] btb_valid_r;
  reg [BTB_TAG_W-1:0]   btb_tag_r    [0:BTB_ENTRIES-1]; // {satp_mode, priv[1:0], ctx[8:0], pc[31:BTB_TAG_PC_LO]}
  reg [31:0]            btb_target_r [0:BTB_ENTRIES-1];

  reg [1:0]             bht_bimod_r  [0:BHT_BIMOD_ENTRIES-1];
  reg [1:0]             bht_gshare_r [0:BHT_GSHARE_ENTRIES-1];
  reg [1:0]             bht_choice_r [0:BHT_BIMOD_ENTRIES-1];
  reg [GSHARE_W-1:0]    spec_ghr_r;
  reg [GSHARE_W-1:0]    ex_ghr_r;
  reg [GSHARE_W-1:0]    arch_ghr_r;

  reg [31:0]            spec_ras_stack_r [0:RAS_ENTRIES-1];
  reg [RAS_W-1:0]       spec_ras_sp_r;
  reg [RAS_W:0]         spec_ras_cnt_r;
  reg [31:0]            ex_ras_stack_r   [0:RAS_ENTRIES-1];
  reg [RAS_W-1:0]       ex_ras_sp_r;
  reg [RAS_W:0]         ex_ras_cnt_r;
  reg [31:0]            arch_ras_stack_r [0:RAS_ENTRIES-1];
  reg [RAS_W-1:0]       arch_ras_sp_r;
  reg [RAS_W:0]         arch_ras_cnt_r;

  // Context tag for BTB: kernel (S/M) stays warm across user process switches;
  // user (U) isolates processes via ASID ^ root_ppn[8:0] ^ root_ppn[17:9] even when ASID==0
  wire [8:0] btb_ctx = (priv_r == PRIV_U) ? (csr_satp_r[30:22] ^ csr_satp_r[8:0] ^ csr_satp_r[17:9]) : 9'd0;

  // =========================================================================
  // STAGE 1: IF (2-byte aligned RVC/RV32 fetch + 16-bit fetch buffer + dual-word + skid)
  // =========================================================================
  localparam [0:0] IF_LO = 1'b0;
  localparam [0:0] IF_HI = 1'b1;

  reg [31:0] pc_r;
  reg        if_state_r;
  reg [15:0] if_lo16_r;
  reg [31:0] if_lo_pc_r;

  // 16-bit upper-halfword fetch buffer (eliminates RVC/RV32 straddling bubbles)
  reg        if_buf_valid_r;
  reg [31:0] if_buf_pc_r;
  reg [15:0] if_buf_hi16_r;

  // 1-entry skid buffer to decouple IF completion from stall_id
  reg        if_skid_valid_r;
  reg [31:0] if_skid_pc_r;
  reg [31:0] if_skid_snpc_r;
  reg [31:0] if_skid_raw_r;
  reg        if_skid_rvc_r;
  reg        if_skid_trap_r;
  reg [3:0]  if_skid_cause_r;
  reg [31:0] if_skid_tval_r;
  reg                 if_skid_pred_taken_r;
  reg [31:0]          if_skid_pred_target_r;
  reg [GSHARE_W-1:0]  if_skid_ghr_r;
  reg                 if_skid_bimod_pred_r;
  reg                 if_skid_gshare_pred_r;

  wire        if_flush_any   = flush_mem || flush_ex;
  wire [31:0] if_flush_pc    = flush_mem ? mem_redirect_pc : ex_redirect_pc;
  wire        if_can_fetch   = !if_skid_valid_r && !pipe_sys_inflight && !if_flush_any;

  wire        if_buf_hit     = (if_state_r == IF_LO) && if_buf_valid_r && (if_buf_pc_r == pc_r);
  wire        if_buf_is_rvc  = if_buf_hit && (if_buf_hi16_r[1:0] != 2'b11);
  wire        if_buf_is_32   = if_buf_hit && (if_buf_hi16_r[1:0] == 2'b11);

  wire [31:0] if_fetch_va    = (if_state_r == IF_HI) ? (if_lo_pc_r + 32'd2) :
                               if_buf_is_32          ? (pc_r + 32'd2) :
                                                       pc_r;
  wire [31:0] if_inst_pc     = (if_state_r == IF_HI) ? if_lo_pc_r : pc_r;
  wire        if_misaligned  = (if_state_r == IF_LO) && pc_r[0];

  assign itlb_req_o       = if_can_fetch && !if_misaligned && !if_buf_is_rvc;
  assign itlb_va_o        = if_fetch_va;
  assign itlb_cancel_o    = if_flush_any;

  assign ic_req_o         = if_can_fetch && !if_misaligned && !if_buf_is_rvc && itlb_ready_i && !itlb_fault_i;
  assign ic_paddr_w_o     = itlb_pa_w_i;
  assign ic_cancel_o      = if_flush_any;

  wire        if_lo_sel_hi   = pc_r[1];
  wire [15:0] if_lo16_comb   = if_lo_sel_hi ? ic_rdata_i[31:16] : ic_rdata_i[15:0];
  wire        if_lo_is_32    = (if_lo16_comb[1:0] == 2'b11);
  wire        if_dual_32     = (if_state_r == IF_LO) && !if_buf_hit && if_lo_sel_hi && if_lo_is_32 && ic_next_valid_i;
  wire        if_need_hi     = (if_state_r == IF_LO) && !if_buf_hit && if_lo_sel_hi && if_lo_is_32 && !ic_next_valid_i;

  wire if_got_itlb_fault     = if_can_fetch && !if_misaligned && !if_buf_is_rvc && itlb_ready_i && itlb_fault_i;
  wire if_got_ic_resp        = ic_req_o && ic_valid_i;
  wire if_got_ic_err         = if_got_ic_resp && ic_err_i;
  wire if_got_ic_ok          = if_got_ic_resp && !ic_err_i;

  wire if_inst_done          = if_can_fetch && (if_misaligned || if_buf_is_rvc || if_got_itlb_fault ||
                                                if_got_ic_err || (if_got_ic_ok && !if_need_hi));
  wire if_adv_to_hi          = if_got_ic_ok && if_need_hi;

  assign itlb_fault_ack_o    = if_got_itlb_fault;
  assign perf_itlb_hit_o     = if_got_ic_resp && itlb_hit_i;

  // Assemble completed instruction in IF
  reg [31:0] if_done_raw;
  reg        if_done_rvc;
  reg [31:0] if_done_snpc;
  reg        if_done_trap;
  reg [3:0]  if_done_cause;
  reg [31:0] if_done_tval;
  reg        if_done_has_hi16;
  reg [15:0] if_done_next_hi16;

  always @(*) begin
    if_done_raw       = 32'd0;
    if_done_rvc       = 1'b0;
    if_done_snpc      = if_inst_pc + 32'd4;
    if_done_trap      = 1'b0;
    if_done_cause     = 4'd0;
    if_done_tval      = 32'd0;
    if_done_has_hi16  = 1'b0;
    if_done_next_hi16 = 16'd0;

    if (if_misaligned) begin
      if_done_trap  = 1'b1;
      if_done_cause = EXC_INST_MISALIGNED;
      if_done_tval  = pc_r;
    end else if (if_buf_is_rvc) begin
      if_done_raw   = {16'd0, if_buf_hi16_r};
      if_done_rvc   = 1'b1;
      if_done_snpc  = pc_r + 32'd2;
    end else if (if_got_itlb_fault) begin
      if_done_trap  = 1'b1;
      if_done_cause = itlb_fault_cause_i;
      if_done_tval  = if_fetch_va;
    end else if (if_got_ic_err) begin
      if_done_trap  = 1'b1;
      if_done_cause = EXC_INST_ACCESS;
      if_done_tval  = if_fetch_va;
    end else if (if_state_r == IF_HI) begin
      if_done_raw       = {ic_rdata_i[15:0], if_lo16_r};
      if_done_rvc       = 1'b0;
      if_done_snpc      = if_lo_pc_r + 32'd4;
      if_done_has_hi16  = 1'b1;
      if_done_next_hi16 = ic_rdata_i[31:16];
    end else if (if_buf_is_32) begin
      if_done_raw       = {ic_rdata_i[15:0], if_buf_hi16_r};
      if_done_rvc       = 1'b0;
      if_done_snpc      = pc_r + 32'd4;
      if_done_has_hi16  = 1'b1;
      if_done_next_hi16 = ic_rdata_i[31:16];
    end else if (if_dual_32) begin
      if_done_raw       = {ic_rdata_hi_i[15:0], ic_rdata_i[31:16]};
      if_done_rvc       = 1'b0;
      if_done_snpc      = pc_r + 32'd4;
      if_done_has_hi16  = 1'b1;
      if_done_next_hi16 = ic_rdata_hi_i[31:16];
    end else if (!if_lo_is_32) begin
      if_done_raw       = {16'd0, if_lo16_comb};
      if_done_rvc       = 1'b1;
      if_done_snpc      = pc_r + 32'd2;
      if (!if_lo_sel_hi) begin
        if_done_has_hi16  = 1'b1;
        if_done_next_hi16 = ic_rdata_i[31:16];
      end
    end else begin
      if_done_raw   = ic_rdata_i;
      if_done_rvc   = 1'b0;
      if_done_snpc  = pc_r + 32'd4;
    end
  end

  // IF Combinational Control-Flow Predecoder (handles RV32I + RV32C exact targets)
  wire [15:0] pre_c = if_done_raw[15:0];
  wire [31:0] pre_w = if_done_raw;
  wire [31:0] pre_c_j_imm = {{20{pre_c[12]}}, pre_c[12], pre_c[8], pre_c[10:9], pre_c[6],
                             pre_c[7], pre_c[2], pre_c[11], pre_c[5:3], 1'b0};
  wire [31:0] pre_c_b_imm = {{23{pre_c[12]}}, pre_c[12], pre_c[6:5], pre_c[2],
                             pre_c[11:10], pre_c[4:3], 1'b0};
  wire [31:0] pre_w_j_imm = {{11{pre_w[31]}}, pre_w[31], pre_w[19:12], pre_w[20], pre_w[30:21], 1'b0};
  wire [31:0] pre_w_b_imm = {{19{pre_w[31]}}, pre_w[31], pre_w[7], pre_w[30:25], pre_w[11:8], 1'b0};

  reg        pre_is_jal;
  reg        pre_is_br;
  reg        pre_is_jalr;
  reg        pre_is_call;
  reg        pre_is_ret;
  reg [31:0] pre_imm;

  wire       pre_w_rd_link  = (pre_w[11:7]  == 5'd1) || (pre_w[11:7]  == 5'd5);
  wire       pre_w_rs1_link = (pre_w[19:15] == 5'd1) || (pre_w[19:15] == 5'd5);

  always @(*) begin
    pre_is_jal  = 1'b0;
    pre_is_br   = 1'b0;
    pre_is_jalr = 1'b0;
    pre_is_call = 1'b0;
    pre_is_ret  = 1'b0;
    pre_imm     = 32'd0;

    if (!if_done_trap) begin
      if (if_done_rvc) begin
        if (pre_c[1:0] == 2'b01) begin
          case (pre_c[15:13])
            3'b001: begin // c.jal
              pre_is_jal  = 1'b1;
              pre_is_call = 1'b1;
              pre_imm     = pre_c_j_imm;
            end
            3'b101: begin // c.j
              pre_is_jal  = 1'b1;
              pre_imm     = pre_c_j_imm;
            end
            3'b110, 3'b111: begin // c.beqz, c.bnez
              pre_is_br   = 1'b1;
              pre_imm     = pre_c_b_imm;
            end
            default: ;
          endcase
        end else if ((pre_c[1:0] == 2'b10) && (pre_c[15:13] == 3'b100) &&
                     (pre_c[6:2] == 5'd0) && (pre_c[11:7] != 5'd0)) begin
          pre_is_jalr = 1'b1;
          if (!pre_c[12]) begin
            // c.jr rs1 (rd=x0)
            pre_is_ret  = (pre_c[11:7] == 5'd1) || (pre_c[11:7] == 5'd5);
          end else begin
            // c.jalr rs1 (rd=x1)
            pre_is_call = 1'b1;
            pre_is_ret  = (pre_c[11:7] == 5'd5);
          end
        end
      end else begin
        case (pre_w[6:0])
          7'b1101111: begin // jal
            pre_is_jal  = 1'b1;
            pre_is_call = pre_w_rd_link;
            pre_imm     = pre_w_j_imm;
          end
          7'b1100011: begin // branch
            if ((pre_w[14:12] != 3'b010) && (pre_w[14:12] != 3'b011)) begin
              pre_is_br = 1'b1;
              pre_imm   = pre_w_b_imm;
            end
          end
          7'b1100111: begin // jal
            if (pre_w[14:12] == 3'b000) begin
              pre_is_jalr = 1'b1;
              pre_is_call = pre_w_rd_link;
              pre_is_ret  = pre_w_rs1_link && (!pre_w_rd_link || (pre_w[11:7] != pre_w[19:15]));
            end
          end
          default: ;
        endcase
      end
    end
  end

  // Branch predictor lookup on completed IF instruction
  wire [BTB_IDX_W-1:0] bp_idx         = if_inst_pc[BTB_IDX_W:1];
  wire [BTB_TAG_W-1:0] bp_tag         = {csr_satp_r[31], priv_r, btb_ctx, if_inst_pc[31:BTB_TAG_PC_LO]};
  wire                 bp_btb_hit     = btb_valid_r[bp_idx] && (btb_tag_r[bp_idx] == bp_tag);
  wire [BIMOD_W-1:0]   if_bimod_idx   = if_inst_pc[BIMOD_W:1];
  wire [GSHARE_W-1:0]  if_gshare_idx  = if_inst_pc[GSHARE_W:1] ^ spec_ghr_r;
  wire                 if_bimod_pred  = bht_bimod_r[if_bimod_idx][1];
  wire                 if_gshare_pred = bht_gshare_r[if_gshare_idx][1];
  wire                 if_use_gshare  = bht_choice_r[if_bimod_idx][1];
  wire                 if_br_pred     = if_use_gshare ? if_gshare_pred : if_bimod_pred;
  wire [RAS_W-1:0]     spec_ras_top   = spec_ras_sp_r - RAS_SP_ONE;
  wire                 spec_ras_valid = (spec_ras_cnt_r != RAS_CNT_ZERO);
  wire                 pre_ret_pred   = pre_is_ret && spec_ras_valid;
  wire [31:0]          pre_direct_t   = if_inst_pc + pre_imm;

  wire        if_pred_taken = !if_done_trap && (
                                pre_is_jal ||
                                (pre_is_br && if_br_pred) ||
                                pre_ret_pred ||
                                (pre_is_jalr && !pre_is_ret && bp_btb_hit)
                              );
  wire [31:0] if_pred_targ  = pre_ret_pred ? spec_ras_stack_r[spec_ras_top] :
                              pre_is_jalr  ? btb_target_r[bp_idx] :
                                             pre_direct_t;
  wire [31:0] if_next_pc    = if_pred_taken ? if_pred_targ : if_done_snpc;

  // =========================================================================
  // STAGE 2: ID (RVC Decompression + Full RV32IMAC Decode + RegFile Read)
  // =========================================================================
  wire [31:0] rvc_inst32;
  wire        rvc_illegal;

  rv32imac_rvc_dec u_rvc_dec (
    .c_inst  (if_id_raw_inst_r[15:0]),
    .inst32  (rvc_inst32),
    .illegal (rvc_illegal)
  );

  wire [31:0] id_inst   = if_id_is_rvc_r ? rvc_inst32 : if_id_raw_inst_r;
  wire [6:0]  id_opcode = id_inst[6:0];
  wire [4:0]  id_rd     = id_inst[11:7];
  wire [2:0]  id_funct3 = id_inst[14:12];
  wire [4:0]  id_rs1    = id_inst[19:15];
  wire [4:0]  id_rs2    = id_inst[24:20];
  wire [6:0]  id_funct7 = id_inst[31:25];
  wire [4:0]  id_funct5 = id_inst[31:27];
  wire [11:0] id_csr    = id_inst[31:20];

  wire [31:0] imm_i = {{20{id_inst[31]}}, id_inst[31:20]};
  wire [31:0] imm_s = {{20{id_inst[31]}}, id_inst[31:25], id_inst[11:7]};
  wire [31:0] imm_b = {{19{id_inst[31]}}, id_inst[31], id_inst[7], id_inst[30:25], id_inst[11:8], 1'b0};
  wire [31:0] imm_u = {id_inst[31:12], 12'd0};
  wire [31:0] imm_j = {{11{id_inst[31]}}, id_inst[31], id_inst[19:12], id_inst[20], id_inst[30:21], 1'b0};

  reg        dec_illegal;
  reg        dec_rd_we;
  reg        dec_uses_rs1;
  reg        dec_uses_rs2;
  reg [31:0] dec_imm;
  reg [3:0]  dec_alu_op;
  reg        dec_alu_use_imm;
  reg        dec_is_branch;
  reg        dec_is_jal;
  reg        dec_is_jalr;
  reg        dec_is_load;
  reg        dec_is_store;
  reg        dec_is_amo;
  reg        dec_is_muldiv;
  reg [3:0]  dec_sys_op;
  reg        dec_csr_use_imm;

  always @(*) begin
    dec_illegal     = 1'b0;
    dec_rd_we       = 1'b0;
    dec_uses_rs1    = 1'b0;
    dec_uses_rs2    = 1'b0;
    dec_imm         = 32'd0;
    dec_alu_op      = ALU_ADD;
    dec_alu_use_imm = 1'b0;
    dec_is_branch   = 1'b0;
    dec_is_jal      = 1'b0;
    dec_is_jalr     = 1'b0;
    dec_is_load     = 1'b0;
    dec_is_store    = 1'b0;
    dec_is_amo      = 1'b0;
    dec_is_muldiv   = 1'b0;
    dec_sys_op      = SYS_NONE;
    dec_csr_use_imm = 1'b0;

    if (if_id_is_rvc_r && rvc_illegal) begin
      dec_illegal = 1'b1;
    end else begin
      case (id_opcode)
        7'b0110111: begin // LUI
          dec_rd_we       = 1'b1;
          dec_imm         = imm_u;
          dec_alu_op      = ALU_LUI;
          dec_alu_use_imm = 1'b1;
        end

        7'b0010111: begin // AUIPC
          dec_rd_we       = 1'b1;
          dec_imm         = imm_u;
          dec_alu_op      = ALU_AUIPC;
          dec_alu_use_imm = 1'b1;
        end

        7'b1101111: begin // JAL
          dec_rd_we  = 1'b1;
          dec_imm    = imm_j;
          dec_alu_op = ALU_LINK;
          dec_is_jal = 1'b1;
        end

        7'b1100111: begin // JALR
          if (id_funct3 == 3'b000) begin
            dec_rd_we    = 1'b1;
            dec_uses_rs1 = 1'b1;
            dec_imm      = imm_i;
            dec_alu_op   = ALU_LINK;
            dec_is_jalr  = 1'b1;
          end else begin
            dec_illegal = 1'b1;
          end
        end

        7'b1100011: begin // BRANCH
          if ((id_funct3 == 3'b010) || (id_funct3 == 3'b011)) begin
            dec_illegal = 1'b1;
          end else begin
            dec_uses_rs1  = 1'b1;
            dec_uses_rs2  = 1'b1;
            dec_imm       = imm_b;
            dec_is_branch = 1'b1;
          end
        end

        7'b0000011: begin // LOAD
          if ((id_funct3 == 3'b011) || (id_funct3 == 3'b110) || (id_funct3 == 3'b111)) begin
            dec_illegal = 1'b1;
          end else begin
            dec_rd_we       = 1'b1;
            dec_uses_rs1    = 1'b1;
            dec_imm         = imm_i;
            dec_alu_op      = ALU_ADD;
            dec_alu_use_imm = 1'b1;
            dec_is_load     = 1'b1;
          end
        end

        7'b0100011: begin // STORE
          if ((id_funct3 == 3'b000) || (id_funct3 == 3'b001) || (id_funct3 == 3'b010)) begin
            dec_uses_rs1    = 1'b1;
            dec_uses_rs2    = 1'b1;
            dec_imm         = imm_s;
            dec_alu_op      = ALU_ADD;
            dec_alu_use_imm = 1'b1;
            dec_is_store    = 1'b1;
          end else begin
            dec_illegal = 1'b1;
          end
        end

        7'b0010011: begin // OP-IMM
          dec_rd_we       = 1'b1;
          dec_uses_rs1    = 1'b1;
          dec_imm         = imm_i;
          dec_alu_use_imm = 1'b1;
          case (id_funct3)
            3'b000: dec_alu_op = ALU_ADD;
            3'b010: dec_alu_op = ALU_SLT;
            3'b011: dec_alu_op = ALU_SLTU;
            3'b100: dec_alu_op = ALU_XOR;
            3'b110: dec_alu_op = ALU_OR;
            3'b111: dec_alu_op = ALU_AND;
            3'b001: begin
              if (id_funct7 == 7'b0000000) dec_alu_op = ALU_SLL;
              else dec_illegal = 1'b1;
            end
            default: begin // 3'b101
              if (id_funct7 == 7'b0000000)      dec_alu_op = ALU_SRL;
              else if (id_funct7 == 7'b0100000) dec_alu_op = ALU_SRA;
              else                              dec_illegal = 1'b1;
            end
          endcase
        end

        7'b0110011: begin // OP (RV32I + RV32M)
          dec_rd_we    = 1'b1;
          dec_uses_rs1 = 1'b1;
          dec_uses_rs2 = 1'b1;
          if (id_funct7 == 7'b0000000) begin
            case (id_funct3)
              3'b000: dec_alu_op = ALU_ADD;
              3'b001: dec_alu_op = ALU_SLL;
              3'b010: dec_alu_op = ALU_SLT;
              3'b011: dec_alu_op = ALU_SLTU;
              3'b100: dec_alu_op = ALU_XOR;
              3'b101: dec_alu_op = ALU_SRL;
              3'b110: dec_alu_op = ALU_OR;
              3'b111: dec_alu_op = ALU_AND;
            endcase
          end else if (id_funct7 == 7'b0100000) begin
            if (id_funct3 == 3'b000)      dec_alu_op = ALU_SUB;
            else if (id_funct3 == 3'b101) dec_alu_op = ALU_SRA;
            else                          dec_illegal = 1'b1;
          end else if (id_funct7 == 7'b0000001) begin
            dec_is_muldiv = 1'b1;
          end else begin
            dec_illegal = 1'b1;
          end
        end

        7'b0101111: begin // RV32A (lr.w, sc.w, amo*.w)
          if (id_funct3 == 3'b010) begin
            case (id_funct5)
              5'b00010: begin // lr.w (rs2 must be 0)
                if (id_rs2 == 5'd0) begin
                  dec_rd_we    = 1'b1;
                  dec_uses_rs1 = 1'b1;
                  dec_alu_op   = ALU_ADD;
                  dec_alu_use_imm = 1'b1;
                  dec_imm      = 32'd0;
                  dec_is_amo   = 1'b1;
                end else begin
                  dec_illegal = 1'b1;
                end
              end
              5'b00011, 5'b00001, 5'b00000, 5'b00100, 5'b01100,
              5'b01000, 5'b10000, 5'b10100, 5'b11000, 5'b11100: begin
                dec_rd_we       = 1'b1;
                dec_uses_rs1    = 1'b1;
                dec_uses_rs2    = 1'b1;
                dec_alu_op      = ALU_ADD;
                dec_alu_use_imm = 1'b1;
                dec_imm         = 32'd0;
                dec_is_amo      = 1'b1;
              end
              default: dec_illegal = 1'b1;
            endcase
          end else begin
            dec_illegal = 1'b1;
          end
        end

        7'b0001111: begin // MISC-MEM: fence / fence.i
          if (id_funct3 == 3'b000) begin
            dec_sys_op = SYS_NONE; // fence is NOP on single in-order hart
          end else if (id_funct3 == 3'b001) begin
            dec_sys_op = SYS_FENCEI;
          end else begin
            dec_illegal = 1'b1;
          end
        end

        7'b1110011: begin // SYSTEM
          case (id_funct3)
            3'b001, 3'b010, 3'b011: begin // csrrw/s/c
              dec_rd_we       = 1'b1;
              dec_uses_rs1    = 1'b1;
              dec_sys_op      = SYS_CSR;
              dec_csr_use_imm = 1'b0;
            end
            3'b101, 3'b110, 3'b111: begin // csrrwi/si/ci
              dec_rd_we       = 1'b1;
              dec_sys_op      = SYS_CSR;
              dec_csr_use_imm = 1'b1;
              dec_imm         = {27'd0, id_rs1};
            end
            3'b000: begin
              if (id_inst == 32'h0000_0073)      dec_sys_op = SYS_ECALL;
              else if (id_inst == 32'h0010_0073) dec_sys_op = SYS_EBREAK;
              else if (id_inst == 32'h3020_0073) dec_sys_op = SYS_MRET;
              else if (id_inst == 32'h1020_0073) dec_sys_op = SYS_SRET;
              else if (id_inst == 32'h1050_0073) dec_sys_op = SYS_WFI;
              else if ((id_funct7 == 7'b0001001) && (id_rd == 5'd0)) begin
                dec_sys_op   = SYS_SFENCE;
                dec_uses_rs1 = (id_rs1 != 5'd0);
                dec_uses_rs2 = (id_rs2 != 5'd0);
              end
              else dec_illegal = 1'b1;
            end
            default: dec_illegal = 1'b1;
          endcase
        end

        default: dec_illegal = 1'b1;
      endcase
    end
  end

  wire        id_trap       = if_id_trap_r || dec_illegal;
  wire [3:0]  id_trap_cause = if_id_trap_r ? if_id_trap_cause_r : EXC_ILLEGAL_INST;
  wire [31:0] id_trap_tval  = if_id_trap_r ? if_id_trap_tval_r  : if_id_raw_inst_r;

  wire id_is_pure_csr_read  = (dec_sys_op == SYS_CSR) && (id_funct3[1:0] != 2'b01) && (id_rs1 == 5'd0);
  assign id_is_sys_stall    = id_trap || ((dec_sys_op != SYS_NONE) && !id_is_pure_csr_read);

  // Register file read with WB -> ID bypass
  wire wb_write_en = mem_wb_valid_r && !mem_wb_trapped_r && mem_wb_rd_we_r && (mem_wb_rd_r != 5'd0);
  wire [31:0] id_rs1_val = (id_rs1 == 5'd0) ? 32'd0 :
                           (wb_write_en && (mem_wb_rd_r == id_rs1)) ? mem_wb_wdata_r : gpr_r[id_rs1];
  wire [31:0] id_rs2_val = (id_rs2 == 5'd0) ? 32'd0 :
                           (wb_write_en && (mem_wb_rd_r == id_rs2)) ? mem_wb_wdata_r : gpr_r[id_rs2];

  // Load-use / AMO-use / CSR-use 1-cycle stall detection (Store rs2 forwarded WB->MEM, no stall!)
  wire id_ex_produces_in_mem = id_ex_valid_r && !id_ex_trap_r &&
                               (id_ex_is_load_r || id_ex_is_amo_r || (id_ex_sys_op_r == SYS_CSR)) &&
                               (id_ex_rd_r != 5'd0);
  wire id_load_use_hazard    = if_id_valid_r && !id_trap && id_ex_produces_in_mem &&
                               ((dec_uses_rs1 && (id_ex_rd_r == id_rs1)) ||
                                (dec_uses_rs2 && !dec_is_store && (id_ex_rd_r == id_rs2)));

  // Call/Return classification for RAS (exact RISC-V Spec Table 2.1 parity with IF predecode)
  wire id_rd_is_link  = (id_rd == 5'd1) || (id_rd == 5'd5);
  wire id_rs1_is_link = (id_rs1 == 5'd1) || (id_rs1 == 5'd5);
  wire id_is_call     = (dec_is_jal || dec_is_jalr) && id_rd_is_link;
  wire id_is_ret      = dec_is_jalr && id_rs1_is_link && (!id_rd_is_link || (id_rd != id_rs1));

  // =========================================================================
  // STAGE 3: EX (Forwarding + ALU + RV32M MulDiv + Branch Resolution)
  // =========================================================================
  wire ex_mem_can_fwd = ex_mem_valid_r && !ex_mem_trap_r && ex_mem_rd_we_r && (ex_mem_rd_r != 5'd0) &&
                        !ex_mem_is_load_r && !ex_mem_is_amo_r && (ex_mem_sys_op_r != SYS_CSR);

  wire [31:0] ex_rs1_fwd =
    (id_ex_rs1_r == 5'd0) ? 32'd0 :
    (ex_mem_can_fwd && (ex_mem_rd_r == id_ex_rs1_r)) ? ex_mem_alu_res_r :
    (wb_write_en    && (mem_wb_rd_r == id_ex_rs1_r)) ? mem_wb_wdata_r   :
    id_ex_rs1_val_r;

  wire [31:0] ex_rs2_fwd =
    (id_ex_rs2_r == 5'd0) ? 32'd0 :
    (ex_mem_can_fwd && (ex_mem_rd_r == id_ex_rs2_r)) ? ex_mem_alu_res_r :
    (wb_write_en    && (mem_wb_rd_r == id_ex_rs2_r)) ? mem_wb_wdata_r   :
    id_ex_rs2_val_r;

  wire [31:0] ex_op_b = id_ex_alu_use_imm_r ? id_ex_imm_r : ex_rs2_fwd;

  reg [31:0] ex_alu_res;
  always @(*) begin
    case (id_ex_alu_op_r)
      ALU_ADD:   ex_alu_res = ex_rs1_fwd + ex_op_b;
      ALU_SUB:   ex_alu_res = ex_rs1_fwd - ex_op_b;
      ALU_SLL:   ex_alu_res = ex_rs1_fwd << ex_op_b[4:0];
      ALU_SLT:   ex_alu_res = {31'd0, ($signed(ex_rs1_fwd) < $signed(ex_op_b))};
      ALU_SLTU:  ex_alu_res = {31'd0, (ex_rs1_fwd < ex_op_b)};
      ALU_XOR:   ex_alu_res = ex_rs1_fwd ^ ex_op_b;
      ALU_SRL:   ex_alu_res = ex_rs1_fwd >> ex_op_b[4:0];
      ALU_SRA:   ex_alu_res = $signed(ex_rs1_fwd) >>> ex_op_b[4:0];
      ALU_OR:    ex_alu_res = ex_rs1_fwd | ex_op_b;
      ALU_AND:   ex_alu_res = ex_rs1_fwd & ex_op_b;
      ALU_LUI:   ex_alu_res = id_ex_imm_r;
      ALU_AUIPC: ex_alu_res = id_ex_pc_r + id_ex_imm_r;
      ALU_LINK:  ex_alu_res = id_ex_snpc_r;
      default:   ex_alu_res = 32'd0;
    endcase
  end

  // RV32M Multiplier / Divider (reuses verified npc/vsrc/rv32e_muldiv.v)
  reg        muldiv_owned_r;
  reg        muldiv_discard_r;
  wire       muldiv_busy;
  wire       muldiv_active;
  wire       muldiv_done;
  wire [31:0] muldiv_result;

  wire ex_is_valid_muldiv = id_ex_valid_r && !id_ex_trap_r && id_ex_is_muldiv_r && !flush_mem;
  wire muldiv_start       = ex_is_valid_muldiv && !muldiv_owned_r && !muldiv_active && !muldiv_busy && !muldiv_discard_r;
  wire muldiv_ready_ex    = muldiv_owned_r && muldiv_done && !muldiv_discard_r;
  wire muldiv_ack         = (muldiv_discard_r && muldiv_done) || (muldiv_ready_ex && !stall_mem);
  wire ex_muldiv_stall    = ex_is_valid_muldiv && !muldiv_ready_ex;

  rv32e_muldiv u_muldiv (
    .clock  (clock),
    .reset  (reset),
    .start  (muldiv_start),
    .ack    (muldiv_ack),
    .funct3 (id_ex_funct3_r),
    .op_a   (ex_rs1_fwd),
    .op_b   (ex_rs2_fwd),
    .busy   (muldiv_busy),
    .active (muldiv_active),
    .done   (muldiv_done),
    .result (muldiv_result)
  );

  wire [31:0] ex_final_res = id_ex_is_muldiv_r ? muldiv_result : ex_alu_res;

  // Branch & Jump Evaluation
  reg ex_br_cond;
  always @(*) begin
    case (id_ex_funct3_r)
      3'b000:  ex_br_cond = (ex_rs1_fwd == ex_rs2_fwd);
      3'b001:  ex_br_cond = (ex_rs1_fwd != ex_rs2_fwd);
      3'b100:  ex_br_cond = ($signed(ex_rs1_fwd) <  $signed(ex_rs2_fwd));
      3'b101:  ex_br_cond = ($signed(ex_rs1_fwd) >= $signed(ex_rs2_fwd));
      3'b110:  ex_br_cond = (ex_rs1_fwd <  ex_rs2_fwd);
      3'b111:  ex_br_cond = (ex_rs1_fwd >= ex_rs2_fwd);
      default: ex_br_cond = 1'b0;
    endcase
  end

  wire        ex_is_cf        = id_ex_is_branch_r || id_ex_is_jal_r || id_ex_is_jalr_r;
  wire        ex_actual_taken = id_ex_is_jal_r || id_ex_is_jalr_r || (id_ex_is_branch_r && ex_br_cond);
  wire [31:0] ex_jalr_target  = (ex_rs1_fwd + id_ex_imm_r) & 32'hFFFF_FFFE;
  wire [31:0] ex_br_target    = id_ex_pc_r + id_ex_imm_r;
  wire [31:0] ex_actual_targ  = id_ex_is_jalr_r ? ex_jalr_target : ex_br_target;
  wire [31:0] ex_next_pc      = ex_actual_taken ? ex_actual_targ : id_ex_snpc_r;

  wire        ex_mispred      = (ex_actual_taken != id_ex_pred_taken_r) ||
                                (ex_actual_taken && (ex_actual_targ != id_ex_pred_target_r));
  wire        ex_resolve_fire = id_ex_valid_r && !id_ex_trap_r && !stall_ex && !flush_mem;

  assign flush_ex          = ex_resolve_fire && ex_mispred;
  assign ex_redirect_pc    = ex_next_pc;
  assign perf_br_total_o   = ex_resolve_fire && ex_is_cf;
  assign perf_br_mispred_o = ex_resolve_fire && ex_mispred;

  // Stall chain
  assign stall_ex = stall_mem || ex_muldiv_stall;
  assign stall_id = stall_ex  || id_load_use_hazard;

  // =========================================================================
  // STAGE 4: MEM (Interrupts + Traps + CSRs + D-MMU + Unaligned L/S + RV32A)
  // =========================================================================
  localparam [2:0] MEM_IDLE         = 3'd0;
  localparam [2:0] MEM_UNAL_LD1     = 3'd1;
  localparam [2:0] MEM_UNAL_ST_CHK1 = 3'd2;
  localparam [2:0] MEM_UNAL_ST_WR0  = 3'd3;
  localparam [2:0] MEM_UNAL_ST_WR1  = 3'd4;
  localparam [2:0] MEM_AMO_WR       = 3'd5;
  localparam [2:0] MEM_FENCEI       = 3'd6;

  reg [2:0]  mem_state_r;
  reg        mem_started_r;
  reg [31:0] mem_pa0_r;
  reg [31:0] mem_pa1_r;
  reg [31:0] mem_tmp_data_r;
  reg        mem_tmp_mmio_r;

  // Physical MMIO address classifier (for DiffTest skip tagging)
  // Cacheable RAM is [0x8000_0000, 0x87FF_FFFF]; everything else valid is MMIO
  function is_mmio_hi;
    input [4:0] pa_hi;
    begin
      is_mmio_hi = (pa_hi != 5'b1000_0);
    end
  endfunction

  // CSR Read & Legality Decoder (exact parity with NEMU inst.c)
  wire [11:0] csr_c       = ex_mem_csr_addr_r;
  wire [1:0]  csr_req_prv = csr_c[9:8];
  wire        csr_is_ro   = (csr_c[11:10] == 2'b11);
  wire        csr_priv_ok = (priv_r >= csr_req_prv) &&
                            !((csr_c == 12'h180) && (priv_r == PRIV_S) && csr_mstatus_r[20]);
  wire        csr_is_rw   = (ex_mem_funct3_r[1:0] == 2'b01);
  wire        csr_do_read = !csr_is_rw || (ex_mem_rd_r != 5'd0);
  wire        csr_do_wr   = csr_is_rw || (ex_mem_csr_rs1_r != 5'd0);

  reg        csr_rd_valid;
  reg [31:0] csr_rd_val;
  reg        csr_wr_valid;
  reg        csr_is_volatile; // timing/hw-dependent CSR (DiffTest sync)

  wire [2:0] cnt_bit_mask = (csr_c[1:0] == 2'd0) ? 3'b001 :
                            (csr_c[1:0] == 2'd1) ? 3'b010 : 3'b100;
  wire       cnt_allowed  = (priv_r == PRIV_M) ||
                            ((priv_r == PRIV_S) && ((csr_mcounteren_r[2:0] & cnt_bit_mask) != 3'd0)) ||
                            ((priv_r == PRIV_U) && ((csr_mcounteren_r[2:0] & csr_scounteren_r[2:0] & cnt_bit_mask) != 3'd0));

  always @(*) begin
    csr_rd_valid    = 1'b0;
    csr_rd_val      = 32'd0;
    csr_wr_valid    = 1'b0;
    csr_is_volatile = 1'b0;

    if (csr_priv_ok) begin
      // Read decode
      case (csr_c)
        // U-mode counters
        12'hC00: begin csr_rd_valid = cnt_allowed; csr_rd_val = csr_mcycle_r[31:0];    csr_is_volatile = 1'b1; end
        12'hC01: begin csr_rd_valid = cnt_allowed; csr_rd_val = clint_mtime_i[31:0];   csr_is_volatile = 1'b1; end
        12'hC02: begin csr_rd_valid = cnt_allowed; csr_rd_val = csr_minstret_r[31:0];  csr_is_volatile = 1'b1; end
        12'hC80: begin csr_rd_valid = cnt_allowed; csr_rd_val = csr_mcycle_r[63:32];   csr_is_volatile = 1'b1; end
        12'hC81: begin csr_rd_valid = cnt_allowed; csr_rd_val = clint_mtime_i[63:32];  csr_is_volatile = 1'b1; end
        12'hC82: begin csr_rd_valid = cnt_allowed; csr_rd_val = csr_minstret_r[63:32]; csr_is_volatile = 1'b1; end

        // S-mode CSRs
        12'h100: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mstatus_r & SSTATUS_MASK; end
        12'h104: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mie_r & csr_mideleg_r; end
        12'h105: begin csr_rd_valid = 1'b1; csr_rd_val = csr_stvec_r; end
        12'h106: begin csr_rd_valid = 1'b1; csr_rd_val = csr_scounteren_r; end
        12'h10A: begin csr_rd_valid = 1'b1; csr_rd_val = 32'd0; end
        12'h140: begin csr_rd_valid = 1'b1; csr_rd_val = csr_sscratch_r; end
        12'h141: begin csr_rd_valid = 1'b1; csr_rd_val = csr_sepc_r; end
        12'h142: begin csr_rd_valid = 1'b1; csr_rd_val = csr_scause_r; end
        12'h143: begin csr_rd_valid = 1'b1; csr_rd_val = csr_stval_r; end
        12'h144: begin csr_rd_valid = 1'b1; csr_rd_val = effective_mip & csr_mideleg_r; csr_is_volatile = 1'b1; end
        12'h180: begin csr_rd_valid = 1'b1; csr_rd_val = csr_satp_r; end

        // M-mode CSRs
        12'h300: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mstatus_r; end
        12'h301: begin csr_rd_valid = 1'b1; csr_rd_val = 32'h4014_1105; end // RV32IMAC + S + U
        12'h302: begin csr_rd_valid = 1'b1; csr_rd_val = csr_medeleg_r; end
        12'h303: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mideleg_r; end
        12'h304: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mie_r; end
        12'h305: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mtvec_r; end
        12'h306: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mcounteren_r; end
        12'h30A: begin csr_rd_valid = 1'b1; csr_rd_val = 32'd0; end
        12'h310: begin csr_rd_valid = 1'b1; csr_rd_val = 32'd0; end
        12'h31A: begin csr_rd_valid = 1'b1; csr_rd_val = 32'd0; end
        12'h320: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mcountinhibit_r; end
        12'h340: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mscratch_r; end
        12'h341: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mepc_r; end
        12'h342: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mcause_r; end
        12'h343: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mtval_r; end
        12'h344: begin csr_rd_valid = 1'b1; csr_rd_val = effective_mip; csr_is_volatile = 1'b1; end

        // PMP CSRs
        12'h3A0, 12'h3A1, 12'h3A2, 12'h3A3: begin
          csr_rd_valid = 1'b1;
          csr_rd_val   = csr_pmpcfg_r[csr_c[1:0]];
        end
        12'h3B0, 12'h3B1, 12'h3B2, 12'h3B3,
        12'h3B4, 12'h3B5, 12'h3B6, 12'h3B7,
        12'h3B8, 12'h3B9, 12'h3BA, 12'h3BB,
        12'h3BC, 12'h3BD, 12'h3BE, 12'h3BF: begin
          csr_rd_valid = 1'b1;
          csr_rd_val   = csr_pmpaddr_r[csr_c[3:0]];
        end

        // M-mode counters
        12'hB00: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mcycle_r[31:0];    csr_is_volatile = 1'b1; end
        12'hB02: begin csr_rd_valid = 1'b1; csr_rd_val = csr_minstret_r[31:0];  csr_is_volatile = 1'b1; end
        12'hB80: begin csr_rd_valid = 1'b1; csr_rd_val = csr_mcycle_r[63:32];   csr_is_volatile = 1'b1; end
        12'hB82: begin csr_rd_valid = 1'b1; csr_rd_val = csr_minstret_r[63:32]; csr_is_volatile = 1'b1; end

        // M-mode RO IDs
        12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15: begin
          csr_rd_valid = 1'b1;
          csr_rd_val   = 32'd0;
        end

        default: begin
          // HPM counters & events (0xB03..0xB1F, 0xB83..0xB9F, 0x323..0x33F)
          if (((csr_c >= 12'hB03) && (csr_c <= 12'hB1F)) ||
              ((csr_c >= 12'hB83) && (csr_c <= 12'hB9F)) ||
              ((csr_c >= 12'h323) && (csr_c <= 12'h33F))) begin
            csr_rd_valid = 1'b1;
            csr_rd_val   = 32'd0;
          end
        end
      endcase

      // Write legality (same set of addresses minus RO CSRs)
      if (!csr_is_ro) begin
        csr_wr_valid = csr_rd_valid;
      end
    end
  end

  wire csr_access_legal = (!csr_do_read || csr_rd_valid) && (!csr_do_wr || csr_wr_valid);

  // CSR write new value calculation
  // RISC-V Priv Spec §3.1.9: mip RMW base must use raw software-writable bits (never hw_seip_i)
  wire [31:0] csr_rmw_base = (csr_c == 12'h344) ? (csr_sw_mip_r & MIP_SW_MASK) :
                             (csr_c == 12'h144) ? (csr_sw_mip_r & csr_mideleg_r & 32'h0000_0002) :
                                                  csr_rd_val;
  wire [31:0] csr_wr_src = ex_mem_csr_use_imm_r ? {27'd0, ex_mem_csr_rs1_r} : ex_mem_csr_wval_r;
  reg  [31:0] csr_new_val;
  always @(*) begin
    case (ex_mem_funct3_r[1:0])
      2'b01:   csr_new_val = csr_wr_src;
      2'b10:   csr_new_val = csr_rmw_base | csr_wr_src;
      2'b11:   csr_new_val = csr_rmw_base & ~csr_wr_src;
      default: csr_new_val = csr_rmw_base;
    endcase
  end

  // Load/Store/AMO helpers
  wire [31:0] mem_va         = ex_mem_alu_res_r;
  wire [31:0] mem_va1        = {mem_va[31:2] + 30'd1, 2'b00};
  wire [1:0]  mem_size       = ex_mem_funct3_r[1:0]; // 0=B, 1=H, 2=W
  // Narrow-unaligned halfword at va[1:0]==2'b01 spans lanes [2:1], requiring a 4B AXI containe
  wire [1:0]  mem_dc_size    = ((mem_size == 2'd1) && (mem_va[1:0] == 2'b01)) ? 2'd2 : mem_size;
  wire        mem_cross_word = ((mem_size == 2'd1) && (mem_va[1:0] == 2'b11)) ||
                               ((mem_size == 2'd2) && (mem_va[1:0] != 2'b00));
  wire        mem_is_lr      = ex_mem_is_amo_r && (ex_mem_amo_op_r == 5'b00010);
  wire        mem_is_sc      = ex_mem_is_amo_r && (ex_mem_amo_op_r == 5'b00011);
  wire        mem_is_rmw_amo = ex_mem_is_amo_r && !mem_is_lr && !mem_is_sc;

  // WB -> MEM store-data / sfence rs2 forwarding
  wire [31:0] mem_rs2_fwd = ((ex_mem_rs2_r != 5'd0) && wb_write_en && (mem_wb_rd_r == ex_mem_rs2_r))
                            ? mem_wb_wdata_r : ex_mem_rs2_val_r;

  // Aligned store lane formatting
  reg [31:0] st_aligned_wdata;
  reg [3:0]  st_aligned_wstrb;
  always @(*) begin
    st_aligned_wdata = mem_rs2_fwd;
    st_aligned_wstrb = 4'b1111;
    case (mem_size)
      2'd0: begin // sb
        st_aligned_wdata = {4{mem_rs2_fwd[7:0]}};
        st_aligned_wstrb = 4'b0001 << mem_va[1:0];
      end
      2'd1: begin // sh (aligned within word: off 0,1,2)
        case (mem_va[1:0])
          2'b00: begin st_aligned_wdata = {16'd0, mem_rs2_fwd[15:0]};        st_aligned_wstrb = 4'b0011; end
          2'b01: begin st_aligned_wdata = {8'd0,  mem_rs2_fwd[15:0], 8'd0};  st_aligned_wstrb = 4'b0110; end
          default: begin st_aligned_wdata = {mem_rs2_fwd[15:0], 16'd0};      st_aligned_wstrb = 4'b1100; end
        endcase
      end
      default: begin // sw (aligned)
        st_aligned_wdata = mem_rs2_fwd;
        st_aligned_wstrb = 4'b1111;
      end
    endcase
  end

  // Unaligned cross-word store formatting
  reg [31:0] st_unal_wdata0, st_unal_wdata1;
  reg [3:0]  st_unal_wstrb0, st_unal_wstrb1;
  always @(*) begin
    st_unal_wdata0 = 32'd0; st_unal_wstrb0 = 4'b0000;
    st_unal_wdata1 = 32'd0; st_unal_wstrb1 = 4'b0000;
    if (mem_size == 2'd1) begin
      // sh at va[1:0] == 3
      st_unal_wdata0 = {mem_rs2_fwd[7:0], 24'd0};
      st_unal_wstrb0 = 4'b1000;
      st_unal_wdata1 = {24'd0, mem_rs2_fwd[15:8]};
      st_unal_wstrb1 = 4'b0001;
    end else begin
      // sw at va[1:0] == 1, 2, 3
      case (mem_va[1:0])
        2'b01: begin
          st_unal_wdata0 = {mem_rs2_fwd[23:0], 8'd0};  st_unal_wstrb0 = 4'b1110;
          st_unal_wdata1 = {24'd0, mem_rs2_fwd[31:24]}; st_unal_wstrb1 = 4'b0001;
        end
        2'b10: begin
          st_unal_wdata0 = {mem_rs2_fwd[15:0], 16'd0}; st_unal_wstrb0 = 4'b1100;
          st_unal_wdata1 = {16'd0, mem_rs2_fwd[31:16]}; st_unal_wstrb1 = 4'b0011;
        end
        default: begin // 2'b11
          st_unal_wdata0 = {mem_rs2_fwd[7:0], 24'd0};  st_unal_wstrb0 = 4'b1000;
          st_unal_wdata1 = {8'd0, mem_rs2_fwd[31:8]}; st_unal_wstrb1 = 4'b0111;
        end
      endcase
    end
  end

  // Load extraction (aligned or cross-word combined)
  reg [31:0] ld_unal_word;
  always @(*) begin
    case (mem_va[1:0])
      2'b01:   ld_unal_word = {dc_rdata_i[7:0],  mem_tmp_data_r[31:8]};
      2'b10:   ld_unal_word = {dc_rdata_i[15:0], mem_tmp_data_r[31:16]};
      2'b11:   ld_unal_word = {dc_rdata_i[23:0], mem_tmp_data_r[31:24]};
      default: ld_unal_word = mem_tmp_data_r;
    endcase
  end
  wire [31:0] ld_raw_shift = (mem_state_r == MEM_UNAL_LD1)
                             ? ld_unal_word
                             : (dc_rdata_i >> {mem_va[1:0], 3'b000});

  reg [31:0] ld_formatted;
  always @(*) begin
    case (ex_mem_funct3_r)
      3'b000:  ld_formatted = {{24{ld_raw_shift[7]}},  ld_raw_shift[7:0]};  // lb
      3'b001:  ld_formatted = {{16{ld_raw_shift[15]}}, ld_raw_shift[15:0]}; // lh
      3'b010:  ld_formatted = ld_raw_shift;                                 // lw
      3'b100:  ld_formatted = {24'd0, ld_raw_shift[7:0]};                   // lbu
      3'b101:  ld_formatted = {16'd0, ld_raw_shift[15:0]};                  // lhu
      default: ld_formatted = ld_raw_shift;
    endcase
  end

  // AMO ALU computation
  reg [31:0] amo_new_val;
  always @(*) begin
    case (ex_mem_amo_op_r)
      5'b00001: amo_new_val = mem_rs2_fwd;                                                            // amoswap
      5'b00000: amo_new_val = mem_tmp_data_r + mem_rs2_fwd;                                           // amoadd
      5'b00100: amo_new_val = mem_tmp_data_r ^ mem_rs2_fwd;                                           // amoxo
      5'b01100: amo_new_val = mem_tmp_data_r & mem_rs2_fwd;                                           // amoand
      5'b01000: amo_new_val = mem_tmp_data_r | mem_rs2_fwd;                                           // amoo
      5'b10000: amo_new_val = ($signed(mem_tmp_data_r) < $signed(mem_rs2_fwd)) ? mem_tmp_data_r : mem_rs2_fwd; // amomin
      5'b10100: amo_new_val = ($signed(mem_tmp_data_r) > $signed(mem_rs2_fwd)) ? mem_tmp_data_r : mem_rs2_fwd; // amomax
      5'b11000: amo_new_val = (mem_tmp_data_r < mem_rs2_fwd) ? mem_tmp_data_r : mem_rs2_fwd;          // amominu
      5'b11100: amo_new_val = (mem_tmp_data_r > mem_rs2_fwd) ? mem_tmp_data_r : mem_rs2_fwd;          // amomaxu
      default:  amo_new_val = mem_tmp_data_r;
    endcase
  end

  // Main MEM stage combinational controlle
  wire mem_intr_take = ex_mem_valid_r && (mem_state_r == MEM_IDLE) && !mem_started_r && intr_any_pending;

  reg        mem_stall_c;
  reg        mem_flush_c;
  reg [31:0] mem_redir_pc_c;
  reg        mem_retire_c;
  reg        mem_trap_fire_c;
  reg [31:0] mem_trap_cause_c;
  reg [31:0] mem_trap_tval_c;
  reg [31:0] mem_wdata_c;
  reg        mem_skip_diff_c;
  reg        mem_sync_rd_c;
  reg        mem_do_mret_c;
  reg        mem_do_sret_c;
  reg        mem_do_csr_wr_c;
  reg        mem_tlb_flush_c;
  reg        mem_tlb_flush_by_va_c;
  reg [19:0] mem_tlb_flush_vpn_c;
  reg        mem_tlb_flush_by_asid_c;
  reg [8:0]  mem_tlb_flush_asid_c;
  reg        mem_dtlb_req_c;
  reg        mem_dtlb_store_c;
  reg [31:0] mem_dtlb_va_c;
  reg        mem_dtlb_ack_c;
  reg        mem_fencei_req_c;
  reg        mem_lr_set_c;
  reg [31:0] mem_lr_pa_c;
  reg        mem_lr_clr_c;
  reg        mem_lr_chk_clr_c;
  reg [29:0] mem_lr_chk_pa_w_c;
  reg        mem_store_tap_v_c;
  reg [31:0] mem_store_tap_pa_c;
  reg [31:0] mem_store_tap_wd_c;
  reg        mem_perf_dtlb_hit_c;
  reg [2:0]  mem_next_state_c;

  // Trap delegation & vector computation
  wire        trap_is_intr = mem_trap_cause_c[31];
  wire [4:0]  trap_code    = mem_trap_cause_c[4:0];
  wire        trap_deleg   = (priv_r <= PRIV_S) && (mem_trap_cause_c[30:5] == 26'd0) &&
                             (trap_is_intr ? csr_mideleg_r[trap_code] : csr_medeleg_r[trap_code]);
  wire [31:0] tvec_sel     = trap_deleg ? csr_stvec_r : csr_mtvec_r;
  wire [31:0] trap_target  = (trap_is_intr && (tvec_sel[1:0] == 2'b01))
                             ? ({tvec_sel[31:2], 2'b00} + {25'd0, trap_code, 2'b00})
                             : {tvec_sel[31:2], 2'b00};

  always @(*) begin
    mem_stall_c         = 1'b0;
    mem_flush_c         = 1'b0;
    mem_redir_pc_c      = ex_mem_next_pc_r;
    mem_retire_c        = 1'b0;
    mem_trap_fire_c     = 1'b0;
    mem_trap_cause_c    = 32'd0;
    mem_trap_tval_c     = 32'd0;
    mem_wdata_c         = ex_mem_alu_res_r;
    mem_skip_diff_c     = 1'b0;
    mem_sync_rd_c       = 1'b0;
    mem_do_mret_c       = 1'b0;
    mem_do_sret_c       = 1'b0;
    mem_do_csr_wr_c         = 1'b0;
    mem_tlb_flush_c         = 1'b0;
    mem_tlb_flush_by_va_c   = 1'b0;
    mem_tlb_flush_vpn_c     = 20'd0;
    mem_tlb_flush_by_asid_c = 1'b0;
    mem_tlb_flush_asid_c    = 9'd0;
    mem_dtlb_req_c          = 1'b0;
    mem_dtlb_store_c    = 1'b0;
    mem_dtlb_va_c       = mem_va;
    mem_dtlb_ack_c      = 1'b0;
    mem_fencei_req_c    = 1'b0;
    mem_lr_set_c        = 1'b0;
    mem_lr_pa_c         = 32'd0;
    mem_lr_clr_c        = 1'b0;
    mem_lr_chk_clr_c    = 1'b0;
    mem_lr_chk_pa_w_c   = 30'd0;
    mem_store_tap_v_c   = 1'b0;
    mem_store_tap_pa_c  = 32'd0;
    mem_store_tap_wd_c  = 32'd0;
    mem_perf_dtlb_hit_c = 1'b0;
    mem_next_state_c    = mem_state_r;

    dc_req_o            = 1'b0;
    dc_we_o             = 1'b0;
    dc_paddr_o          = 32'd0;
    dc_wdata_o          = 32'd0;
    dc_wstrb_o          = 4'b0000;
    dc_size_o           = 2'd2;

    if (ex_mem_valid_r) begin
      case (mem_state_r)
        MEM_IDLE: begin
          if (mem_intr_take) begin
            // Asynchronous interrupt preempts instruction in MEM (no side effects yet)
            mem_trap_fire_c  = 1'b1;
            mem_trap_cause_c = intr_cause;
            mem_trap_tval_c  = 32'd0;
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = trap_target;
            mem_lr_clr_c     = 1'b1;
          end else if (ex_mem_trap_r) begin
            // Pre-existing IF or ID trap
            mem_trap_fire_c  = 1'b1;
            mem_trap_cause_c = {28'd0, ex_mem_trap_cause_r};
            mem_trap_tval_c  = ex_mem_trap_tval_r;
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = trap_target;
            mem_retire_c     = 1'b1;
            mem_lr_clr_c     = 1'b1;
          end else if (ex_mem_sys_op_r != SYS_NONE) begin
            case (ex_mem_sys_op_r)
              SYS_ECALL: begin
                mem_trap_fire_c  = 1'b1;
                mem_trap_cause_c = (priv_r == PRIV_U) ? {28'd0, EXC_ECALL_U} :
                                   (priv_r == PRIV_S) ? {28'd0, EXC_ECALL_S} :
                                                        {28'd0, EXC_ECALL_M};
                mem_trap_tval_c  = 32'd0;
                mem_flush_c      = 1'b1;
                mem_redir_pc_c   = trap_target;
                mem_retire_c     = 1'b1;
                mem_lr_clr_c     = 1'b1;
              end
              SYS_EBREAK: begin
                mem_trap_fire_c  = 1'b1;
                mem_trap_cause_c = {28'd0, EXC_BREAKPOINT};
                mem_trap_tval_c  = ex_mem_pc_r;
                mem_flush_c      = 1'b1;
                mem_redir_pc_c   = trap_target;
                mem_retire_c     = 1'b1;
                mem_lr_clr_c     = 1'b1;
              end
              SYS_MRET: begin
                if (priv_r != PRIV_M) begin
                  mem_trap_fire_c  = 1'b1;
                  mem_trap_cause_c = {28'd0, EXC_ILLEGAL_INST};
                  mem_trap_tval_c  = ex_mem_raw_inst_r;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = trap_target;
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end else begin
                  mem_do_mret_c    = 1'b1;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = {csr_mepc_r[31:1], 1'b0};
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end
              end
              SYS_SRET: begin
                if ((priv_r < PRIV_S) || ((priv_r == PRIV_S) && csr_mstatus_r[22])) begin
                  mem_trap_fire_c  = 1'b1;
                  mem_trap_cause_c = {28'd0, EXC_ILLEGAL_INST};
                  mem_trap_tval_c  = ex_mem_raw_inst_r;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = trap_target;
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end else begin
                  mem_do_sret_c    = 1'b1;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = {csr_sepc_r[31:1], 1'b0};
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end
              end
              SYS_WFI: begin
                if ((priv_r < PRIV_M) && csr_mstatus_r[21]) begin
                  mem_trap_fire_c  = 1'b1;
                  mem_trap_cause_c = {28'd0, EXC_ILLEGAL_INST};
                  mem_trap_tval_c  = ex_mem_raw_inst_r;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = trap_target;
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end else begin
                  mem_retire_c     = 1'b1;
                end
              end
              SYS_SFENCE: begin
                if ((priv_r == PRIV_U) || ((priv_r == PRIV_S) && csr_mstatus_r[20])) begin
                  mem_trap_fire_c  = 1'b1;
                  mem_trap_cause_c = {28'd0, EXC_ILLEGAL_INST};
                  mem_trap_tval_c  = ex_mem_raw_inst_r;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = trap_target;
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end else begin
                  mem_tlb_flush_c         = 1'b1;
                  mem_tlb_flush_by_va_c   = (ex_mem_csr_rs1_r != 5'd0);
                  mem_tlb_flush_vpn_c     = ex_mem_csr_wval_r[31:12];
                  mem_tlb_flush_by_asid_c = (ex_mem_rs2_r != 5'd0);
                  mem_tlb_flush_asid_c    = mem_rs2_fwd[8:0];
                  mem_flush_c             = 1'b1;
                  mem_redir_pc_c          = ex_mem_snpc_r;
                  mem_retire_c            = 1'b1;
                end
              end
              SYS_FENCEI: begin
                mem_fencei_req_c = 1'b1;
                mem_stall_c      = 1'b1;
                mem_next_state_c = MEM_FENCEI;
              end
              SYS_CSR: begin
                if (!csr_access_legal) begin
                  mem_trap_fire_c  = 1'b1;
                  mem_trap_cause_c = {28'd0, EXC_ILLEGAL_INST};
                  mem_trap_tval_c  = ex_mem_raw_inst_r;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = trap_target;
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end else begin
                  mem_wdata_c      = csr_rd_val;
                  mem_do_csr_wr_c  = csr_do_wr;
                  mem_retire_c     = 1'b1;
                  if (csr_do_wr) begin
                    mem_flush_c    = 1'b1;
                    mem_redir_pc_c = ex_mem_snpc_r;
                    if ((csr_c == 12'h180) && (csr_new_val[31] != csr_satp_r[31])) begin
                      // Flush TLB on Sv32 enable/disable; non-global entries are tagged by (asid, root_ppn)
                      mem_tlb_flush_c = 1'b1;
                    end
                  end
                  if (csr_is_volatile) begin
                    if (csr_do_wr) mem_sync_rd_c   = 1'b1;
                    else           mem_skip_diff_c = 1'b1;
                  end
                end
              end
              default: mem_retire_c = 1'b1;
            endcase
          end else if (ex_mem_is_load_r && !mem_cross_word) begin
            // Fast path: aligned / intra-word load
            mem_dtlb_req_c   = 1'b1;
            mem_dtlb_store_c = 1'b0;
            mem_dtlb_va_c    = mem_va;
            if (!dtlb_ready_i) begin
              mem_stall_c = 1'b1;
            end else if (dtlb_fault_i) begin
              mem_dtlb_ack_c   = 1'b1;
              mem_trap_fire_c  = 1'b1;
              mem_trap_cause_c = {28'd0, dtlb_fault_cause_i};
              mem_trap_tval_c  = mem_va;
              mem_flush_c      = 1'b1;
              mem_redir_pc_c   = trap_target;
              mem_retire_c     = 1'b1;
              mem_lr_clr_c     = 1'b1;
            end else begin
              dc_req_o   = 1'b1;
              dc_we_o    = 1'b0;
              dc_paddr_o = dtlb_pa_i;
              dc_size_o  = mem_dc_size;
              if (!dc_valid_i) begin
                mem_stall_c = 1'b1;
              end else if (dc_err_i) begin
                mem_trap_fire_c  = 1'b1;
                mem_trap_cause_c = {28'd0, EXC_LOAD_ACCESS};
                mem_trap_tval_c  = mem_va;
                mem_flush_c      = 1'b1;
                mem_redir_pc_c   = trap_target;
                mem_retire_c     = 1'b1;
                mem_lr_clr_c     = 1'b1;
              end else begin
                mem_wdata_c         = ld_formatted;
                mem_skip_diff_c     = is_mmio_hi(dtlb_pa_i[31:27]);
                mem_perf_dtlb_hit_c = dtlb_hit_i;
                mem_retire_c        = 1'b1;
              end
            end
          end else if (ex_mem_is_store_r && !mem_cross_word) begin
            // Fast path: aligned / intra-word store
            mem_dtlb_req_c   = 1'b1;
            mem_dtlb_store_c = 1'b1;
            mem_dtlb_va_c    = mem_va;
            if (!dtlb_ready_i) begin
              mem_stall_c = 1'b1;
            end else if (dtlb_fault_i) begin
              mem_dtlb_ack_c   = 1'b1;
              mem_trap_fire_c  = 1'b1;
              mem_trap_cause_c = {28'd0, dtlb_fault_cause_i};
              mem_trap_tval_c  = mem_va;
              mem_flush_c      = 1'b1;
              mem_redir_pc_c   = trap_target;
              mem_retire_c     = 1'b1;
              mem_lr_clr_c     = 1'b1;
            end else begin
              dc_req_o   = 1'b1;
              dc_we_o    = 1'b1;
              dc_paddr_o = dtlb_pa_i;
              dc_wdata_o = st_aligned_wdata;
              dc_wstrb_o = st_aligned_wstrb;
              dc_size_o  = mem_dc_size;
              if (!dc_valid_i) begin
                mem_stall_c = 1'b1;
              end else if (dc_err_i) begin
                mem_trap_fire_c  = 1'b1;
                mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
                mem_trap_tval_c  = mem_va;
                mem_flush_c      = 1'b1;
                mem_redir_pc_c   = trap_target;
                mem_retire_c     = 1'b1;
                mem_lr_clr_c     = 1'b1;
              end else begin
                mem_lr_chk_clr_c    = 1'b1;
                mem_lr_chk_pa_w_c   = dtlb_pa_i[31:2];
                mem_skip_diff_c     = is_mmio_hi(dtlb_pa_i[31:27]);
                mem_store_tap_v_c   = 1'b1;
                mem_store_tap_pa_c  = dtlb_pa_i;
                mem_store_tap_wd_c  = mem_rs2_fwd;
                mem_perf_dtlb_hit_c = dtlb_hit_i;
                mem_retire_c        = 1'b1;
              end
            end
          end else if (ex_mem_is_load_r && mem_cross_word) begin
            // Slow path: cross-word / cross-page unaligned load (Word 0)
            mem_dtlb_req_c   = 1'b1;
            mem_dtlb_store_c = 1'b0;
            mem_dtlb_va_c    = mem_va;
            if (!dtlb_ready_i) begin
              mem_stall_c = 1'b1;
            end else if (dtlb_fault_i) begin
              mem_dtlb_ack_c   = 1'b1;
              mem_trap_fire_c  = 1'b1;
              mem_trap_cause_c = {28'd0, dtlb_fault_cause_i};
              mem_trap_tval_c  = mem_va;
              mem_flush_c      = 1'b1;
              mem_redir_pc_c   = trap_target;
              mem_retire_c     = 1'b1;
              mem_lr_clr_c     = 1'b1;
            end else begin
              dc_req_o   = 1'b1;
              dc_we_o    = 1'b0;
              dc_paddr_o = {dtlb_pa_i[31:2], 2'b00};
              dc_size_o  = 2'd2;
              if (!dc_valid_i) begin
                mem_stall_c = 1'b1;
              end else if (dc_err_i) begin
                mem_trap_fire_c  = 1'b1;
                mem_trap_cause_c = {28'd0, EXC_LOAD_ACCESS};
                mem_trap_tval_c  = mem_va;
                mem_flush_c      = 1'b1;
                mem_redir_pc_c   = trap_target;
                mem_retire_c     = 1'b1;
                mem_lr_clr_c     = 1'b1;
              end else begin
                mem_stall_c      = 1'b1;
                mem_next_state_c = MEM_UNAL_LD1;
              end
            end
          end else if (ex_mem_is_store_r && mem_cross_word) begin
            // Slow path: cross-word / cross-page unaligned store (Validate Word 0 first)
            mem_dtlb_req_c   = 1'b1;
            mem_dtlb_store_c = 1'b1;
            mem_dtlb_va_c    = mem_va;
            if (!dtlb_ready_i) begin
              mem_stall_c = 1'b1;
            end else if (dtlb_fault_i) begin
              mem_dtlb_ack_c   = 1'b1;
              mem_trap_fire_c  = 1'b1;
              mem_trap_cause_c = {28'd0, dtlb_fault_cause_i};
              mem_trap_tval_c  = mem_va;
              mem_flush_c      = 1'b1;
              mem_redir_pc_c   = trap_target;
              mem_retire_c     = 1'b1;
              mem_lr_clr_c     = 1'b1;
            end else begin
              dc_paddr_o = {dtlb_pa_i[31:2], 2'b00};
              if (!dc_paddr_ok_i) begin
                mem_trap_fire_c  = 1'b1;
                mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
                mem_trap_tval_c  = mem_va;
                mem_flush_c      = 1'b1;
                mem_redir_pc_c   = trap_target;
                mem_retire_c     = 1'b1;
                mem_lr_clr_c     = 1'b1;
              end else begin
                mem_stall_c      = 1'b1;
                mem_next_state_c = MEM_UNAL_ST_CHK1;
              end
            end
          end else if (ex_mem_is_amo_r) begin
            // RV32A: lr.w, sc.w, amo*.w
            if (mem_va[1:0] != 2'b00) begin
              mem_trap_fire_c  = 1'b1;
              mem_trap_cause_c = {28'd0, mem_is_lr ? EXC_LOAD_MISALIGNED : EXC_STORE_MISALIGNED};
              mem_trap_tval_c  = mem_va;
              mem_flush_c      = 1'b1;
              mem_redir_pc_c   = trap_target;
              mem_retire_c     = 1'b1;
              mem_lr_clr_c     = 1'b1;
            end else begin
              mem_dtlb_req_c   = 1'b1;
              mem_dtlb_store_c = !mem_is_lr;
              mem_dtlb_va_c    = mem_va;
              if (!dtlb_ready_i) begin
                mem_stall_c = 1'b1;
              end else if (dtlb_fault_i) begin
                mem_dtlb_ack_c   = 1'b1;
                mem_trap_fire_c  = 1'b1;
                mem_trap_cause_c = {28'd0, dtlb_fault_cause_i};
                mem_trap_tval_c  = mem_va;
                mem_flush_c      = 1'b1;
                mem_redir_pc_c   = trap_target;
                mem_retire_c     = 1'b1;
                mem_lr_clr_c     = 1'b1;
              end else if (mem_is_lr) begin
                dc_req_o   = 1'b1;
                dc_we_o    = 1'b0;
                dc_paddr_o = dtlb_pa_i;
                dc_size_o  = 2'd2;
                if (!dc_valid_i) begin
                  mem_stall_c = 1'b1;
                end else if (dc_err_i) begin
                  mem_trap_fire_c  = 1'b1;
                  mem_trap_cause_c = {28'd0, EXC_LOAD_ACCESS};
                  mem_trap_tval_c  = mem_va;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = trap_target;
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end else begin
                  mem_lr_set_c        = 1'b1;
                  mem_lr_pa_c         = dtlb_pa_i;
                  mem_wdata_c         = dc_rdata_i;
                  mem_skip_diff_c     = is_mmio_hi(dtlb_pa_i[31:27]);
                  mem_perf_dtlb_hit_c = dtlb_hit_i;
                  mem_retire_c        = 1'b1;
                end
              end else if (mem_is_sc) begin
                if (lr_valid_r && (lr_paddr_r == dtlb_pa_i)) begin
                  dc_req_o   = 1'b1;
                  dc_we_o    = 1'b1;
                  dc_paddr_o = dtlb_pa_i;
                  dc_wdata_o = mem_rs2_fwd;
                  dc_wstrb_o = 4'b1111;
                  dc_size_o  = 2'd2;
                  if (!dc_valid_i) begin
                    mem_stall_c = 1'b1;
                  end else if (dc_err_i) begin
                    mem_trap_fire_c  = 1'b1;
                    mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
                    mem_trap_tval_c  = mem_va;
                    mem_flush_c      = 1'b1;
                    mem_redir_pc_c   = trap_target;
                    mem_retire_c     = 1'b1;
                    mem_lr_clr_c     = 1'b1;
                  end else begin
                    mem_lr_clr_c        = 1'b1;
                    mem_wdata_c         = 32'd0; // sc.w success
                    mem_skip_diff_c     = is_mmio_hi(dtlb_pa_i[31:27]);
                    mem_store_tap_v_c   = 1'b1;
                    mem_store_tap_pa_c  = dtlb_pa_i;
                    mem_store_tap_wd_c  = mem_rs2_fwd;
                    mem_perf_dtlb_hit_c = dtlb_hit_i;
                    mem_retire_c        = 1'b1;
                  end
                end else begin
                  mem_lr_clr_c        = 1'b1;
                  mem_wdata_c         = 32'd1; // sc.w fail
                  mem_perf_dtlb_hit_c = dtlb_hit_i;
                  mem_retire_c        = 1'b1;
                end
              end else if (mem_is_rmw_amo) begin
                // Step 1 of AMO: read old value
                dc_req_o   = 1'b1;
                dc_we_o    = 1'b0;
                dc_paddr_o = dtlb_pa_i;
                dc_size_o  = 2'd2;
                if (!dc_valid_i) begin
                  mem_stall_c = 1'b1;
                end else if (dc_err_i) begin
                  mem_trap_fire_c  = 1'b1;
                  mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
                  mem_trap_tval_c  = mem_va;
                  mem_flush_c      = 1'b1;
                  mem_redir_pc_c   = trap_target;
                  mem_retire_c     = 1'b1;
                  mem_lr_clr_c     = 1'b1;
                end else begin
                  mem_stall_c      = 1'b1;
                  mem_next_state_c = MEM_AMO_WR;
                end
              end
            end
          end else begin
            // Normal ALU / Branch / Jump / MulDiv / Fence
            mem_retire_c = 1'b1;
          end
        end

        MEM_UNAL_LD1: begin
          mem_dtlb_req_c   = 1'b1;
          mem_dtlb_store_c = 1'b0;
          mem_dtlb_va_c    = mem_va1;
          if (!dtlb_ready_i) begin
            mem_stall_c = 1'b1;
          end else if (dtlb_fault_i) begin
            mem_dtlb_ack_c   = 1'b1;
            mem_trap_fire_c  = 1'b1;
            mem_trap_cause_c = {28'd0, dtlb_fault_cause_i};
            mem_trap_tval_c  = mem_va1;
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = trap_target;
            mem_retire_c     = 1'b1;
            mem_lr_clr_c     = 1'b1;
            mem_next_state_c = MEM_IDLE;
          end else begin
            dc_req_o   = 1'b1;
            dc_we_o    = 1'b0;
            dc_paddr_o = {dtlb_pa_i[31:2], 2'b00};
            dc_size_o  = 2'd2;
            if (!dc_valid_i) begin
              mem_stall_c = 1'b1;
            end else if (dc_err_i) begin
              mem_trap_fire_c  = 1'b1;
              mem_trap_cause_c = {28'd0, EXC_LOAD_ACCESS};
              mem_trap_tval_c  = mem_va1;
              mem_flush_c      = 1'b1;
              mem_redir_pc_c   = trap_target;
              mem_retire_c     = 1'b1;
              mem_lr_clr_c     = 1'b1;
              mem_next_state_c = MEM_IDLE;
            end else begin
              mem_wdata_c         = ld_formatted;
              mem_skip_diff_c     = mem_tmp_mmio_r || is_mmio_hi(dtlb_pa_i[31:27]);
              mem_perf_dtlb_hit_c = dtlb_hit_i;
              mem_retire_c        = 1'b1;
              mem_next_state_c    = MEM_IDLE;
            end
          end
        end

        MEM_UNAL_ST_CHK1: begin
          mem_dtlb_req_c   = 1'b1;
          mem_dtlb_store_c = 1'b1;
          mem_dtlb_va_c    = mem_va1;
          if (!dtlb_ready_i) begin
            mem_stall_c = 1'b1;
          end else if (dtlb_fault_i) begin
            mem_dtlb_ack_c   = 1'b1;
            mem_trap_fire_c  = 1'b1;
            mem_trap_cause_c = {28'd0, dtlb_fault_cause_i};
            mem_trap_tval_c  = mem_va1;
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = trap_target;
            mem_retire_c     = 1'b1;
            mem_lr_clr_c     = 1'b1;
            mem_next_state_c = MEM_IDLE;
          end else begin
            dc_paddr_o = {dtlb_pa_i[31:2], 2'b00};
            if (!dc_paddr_ok_i) begin
              mem_trap_fire_c  = 1'b1;
              mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
              mem_trap_tval_c  = mem_va1;
              mem_flush_c      = 1'b1;
              mem_redir_pc_c   = trap_target;
              mem_retire_c     = 1'b1;
              mem_lr_clr_c     = 1'b1;
              mem_next_state_c = MEM_IDLE;
            end else begin
              mem_stall_c      = 1'b1;
              mem_next_state_c = MEM_UNAL_ST_WR0;
            end
          end
        end

        MEM_UNAL_ST_WR0: begin
          dc_req_o   = 1'b1;
          dc_we_o    = 1'b1;
          dc_paddr_o = mem_pa0_r;
          dc_wdata_o = st_unal_wdata0;
          dc_wstrb_o = st_unal_wstrb0;
          dc_size_o  = 2'd2;
          if (!dc_valid_i) begin
            mem_stall_c = 1'b1;
          end else if (dc_err_i) begin
            mem_trap_fire_c  = 1'b1;
            mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
            mem_trap_tval_c  = mem_va;
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = trap_target;
            mem_retire_c     = 1'b1;
            mem_lr_clr_c     = 1'b1;
            mem_next_state_c = MEM_IDLE;
          end else begin
            mem_stall_c       = 1'b1;
            mem_lr_chk_clr_c  = 1'b1;
            mem_lr_chk_pa_w_c = mem_pa0_r[31:2];
            mem_next_state_c  = MEM_UNAL_ST_WR1;
          end
        end

        MEM_UNAL_ST_WR1: begin
          dc_req_o   = 1'b1;
          dc_we_o    = 1'b1;
          dc_paddr_o = mem_pa1_r;
          dc_wdata_o = st_unal_wdata1;
          dc_wstrb_o = st_unal_wstrb1;
          dc_size_o  = 2'd2;
          if (!dc_valid_i) begin
            mem_stall_c = 1'b1;
          end else if (dc_err_i) begin
            mem_trap_fire_c  = 1'b1;
            mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
            mem_trap_tval_c  = mem_va1;
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = trap_target;
            mem_retire_c     = 1'b1;
            mem_lr_clr_c     = 1'b1;
            mem_next_state_c = MEM_IDLE;
          end else begin
            mem_lr_chk_clr_c  = 1'b1;
            mem_lr_chk_pa_w_c = mem_pa1_r[31:2];
            mem_skip_diff_c   = is_mmio_hi(mem_pa0_r[31:27]) || is_mmio_hi(mem_pa1_r[31:27]);
            mem_retire_c      = 1'b1;
            mem_next_state_c  = MEM_IDLE;
          end
        end

        MEM_AMO_WR: begin
          dc_req_o   = 1'b1;
          dc_we_o    = 1'b1;
          dc_paddr_o = mem_pa0_r;
          dc_wdata_o = amo_new_val;
          dc_wstrb_o = 4'b1111;
          dc_size_o  = 2'd2;
          if (!dc_valid_i) begin
            mem_stall_c = 1'b1;
          end else if (dc_err_i) begin
            mem_trap_fire_c  = 1'b1;
            mem_trap_cause_c = {28'd0, EXC_STORE_ACCESS};
            mem_trap_tval_c  = mem_va;
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = trap_target;
            mem_retire_c     = 1'b1;
            mem_lr_clr_c     = 1'b1;
            mem_next_state_c = MEM_IDLE;
          end else begin
            mem_lr_chk_clr_c   = 1'b1;
            mem_lr_chk_pa_w_c  = mem_pa0_r[31:2];
            mem_wdata_c        = mem_tmp_data_r; // AMO returns old memory value
            mem_skip_diff_c    = is_mmio_hi(mem_pa0_r[31:27]);
            mem_store_tap_v_c  = 1'b1;
            mem_store_tap_pa_c = mem_pa0_r;
            mem_store_tap_wd_c = amo_new_val;
            mem_retire_c       = 1'b1;
            mem_next_state_c   = MEM_IDLE;
          end
        end

        MEM_FENCEI: begin
          mem_fencei_req_c = 1'b1;
          if (!fencei_done_i) begin
            mem_stall_c = 1'b1;
          end else begin
            mem_flush_c      = 1'b1;
            mem_redir_pc_c   = ex_mem_snpc_r;
            mem_retire_c     = 1'b1;
            mem_next_state_c = MEM_IDLE;
          end
        end

        default: mem_next_state_c = MEM_IDLE;
      endcase
    end
  end

  assign stall_mem           = mem_stall_c;
  assign flush_mem           = mem_flush_c;
  assign mem_redirect_pc     = mem_redir_pc_c;
  assign tlb_flush_o         = mem_tlb_flush_c;
  assign tlb_flush_by_va_o   = mem_tlb_flush_by_va_c;
  assign tlb_flush_vpn_o     = mem_tlb_flush_vpn_c;
  assign tlb_flush_by_asid_o = mem_tlb_flush_by_asid_c;
  assign tlb_flush_asid_o    = mem_tlb_flush_asid_c;
  assign dtlb_req_o          = mem_dtlb_req_c;
  assign dtlb_is_store_o     = mem_dtlb_store_c;
  assign dtlb_va_o           = mem_dtlb_va_c;
  assign dtlb_fault_ack_o    = mem_dtlb_ack_c;
  assign fencei_req_o        = mem_fencei_req_c;
  assign perf_dtlb_hit_o     = mem_perf_dtlb_hit_c;
  assign perf_irq_o          = mem_intr_take;

  // =========================================================================
  // Sequential State Updates
  // =========================================================================
  wire [BTB_IDX_W-1:0] ex_bp_idx     = id_ex_pc_r[BTB_IDX_W:1];
  wire [BTB_TAG_W-1:0] ex_bp_tag     = {csr_satp_r[31], priv_r, btb_ctx, id_ex_pc_r[31:BTB_TAG_PC_LO]};
  wire [BIMOD_W-1:0]   ex_bimod_idx  = id_ex_pc_r[BIMOD_W:1];
  wire [GSHARE_W-1:0]  ex_gshare_idx = id_ex_pc_r[GSHARE_W:1] ^ id_ex_ghr_r;

  wire                 mem_arch_br   = mem_retire_c && !mem_trap_fire_c && ex_mem_is_branch_r;
  wire [GSHARE_W-1:0]  next_arch_ghr = mem_arch_br ? {arch_ghr_r[GSHARE_W-2:0], ex_mem_br_taken_r} : arch_ghr_r;
  wire                 ex_upd_br     = ex_resolve_fire && id_ex_is_branch_r;
  wire [GSHARE_W-1:0]  next_ex_ghr   = ex_upd_br ? {ex_ghr_r[GSHARE_W-2:0], ex_actual_taken} : ex_ghr_r;

  wire                 mem_arch_call = mem_retire_c && !mem_trap_fire_c && ex_mem_is_call_r;
  wire                 mem_arch_ret  = mem_retire_c && !mem_trap_fire_c && ex_mem_is_ret_r;
  wire [RAS_W-1:0]     next_arch_sp  = (mem_arch_call && mem_arch_ret)                  ? arch_ras_sp_r :
                                       mem_arch_call                                    ? (arch_ras_sp_r + RAS_SP_ONE) :
                                       (mem_arch_ret && (arch_ras_cnt_r != RAS_CNT_ZERO)) ? (arch_ras_sp_r - RAS_SP_ONE) :
                                                                                          arch_ras_sp_r;
  wire [RAS_W:0]       next_arch_cnt = (mem_arch_call && mem_arch_ret)                  ? ((arch_ras_cnt_r == RAS_CNT_ZERO) ? RAS_CNT_ONE : arch_ras_cnt_r) :
                                       mem_arch_call                                    ? ((arch_ras_cnt_r == RAS_CNT_MAX)  ? RAS_CNT_MAX : (arch_ras_cnt_r + RAS_CNT_ONE)) :
                                       mem_arch_ret                                     ? ((arch_ras_cnt_r == RAS_CNT_ZERO) ? RAS_CNT_ZERO : (arch_ras_cnt_r - RAS_CNT_ONE)) :
                                                                                          arch_ras_cnt_r;
  wire                 ex_upd_call   = ex_resolve_fire && id_ex_is_call_r;
  wire                 ex_upd_ret    = ex_resolve_fire && id_ex_is_ret_r;
  wire [RAS_W-1:0]     next_ex_sp    = (ex_upd_call && ex_upd_ret)                      ? ex_ras_sp_r :
                                       ex_upd_call                                      ? (ex_ras_sp_r + RAS_SP_ONE) :
                                       (ex_upd_ret && (ex_ras_cnt_r != RAS_CNT_ZERO))   ? (ex_ras_sp_r - RAS_SP_ONE) :
                                                                                          ex_ras_sp_r;
  wire [RAS_W:0]       next_ex_cnt   = (ex_upd_call && ex_upd_ret)                      ? ((ex_ras_cnt_r == RAS_CNT_ZERO) ? RAS_CNT_ONE : ex_ras_cnt_r) :
                                       ex_upd_call                                      ? ((ex_ras_cnt_r == RAS_CNT_MAX)  ? RAS_CNT_MAX : (ex_ras_cnt_r + RAS_CNT_ONE)) :
                                       ex_upd_ret                                       ? ((ex_ras_cnt_r == RAS_CNT_ZERO) ? RAS_CNT_ZERO : (ex_ras_cnt_r - RAS_CNT_ONE)) :
                                                                                          ex_ras_cnt_r;

  integer i;
  always @(posedge clock) begin
    if (reset) begin
      for (i = 0; i < 32; i = i + 1) gpr_r[i] <= 32'd0;
      priv_r              <= PRIV_M;
      lr_valid_r          <= 1'b0;
      lr_paddr_r          <= 32'd0;

      csr_mstatus_r       <= 32'd0;
      csr_medeleg_r       <= 32'd0;
      csr_mideleg_r       <= 32'd0;
      csr_mie_r           <= 32'd0;
      csr_mtvec_r         <= 32'd0;
      csr_mcounteren_r    <= 32'd0;
      csr_mcountinhibit_r <= 32'd0;
      csr_mscratch_r      <= 32'd0;
      csr_mepc_r          <= 32'd0;
      csr_mcause_r        <= 32'd0;
      csr_mtval_r         <= 32'd0;
      csr_sw_mip_r        <= 32'd0;

      csr_stvec_r         <= 32'd0;
      csr_scounteren_r    <= 32'd0;
      csr_sscratch_r      <= 32'd0;
      csr_sepc_r          <= 32'd0;
      csr_scause_r        <= 32'd0;
      csr_stval_r         <= 32'd0;
      csr_satp_r          <= 32'd0;

      for (i = 0; i < 4;  i = i + 1) csr_pmpcfg_r[i]  <= 32'd0;
      for (i = 0; i < 16; i = i + 1) csr_pmpaddr_r[i] <= 32'd0;
      csr_mcycle_r        <= 64'd0;
      csr_minstret_r      <= 64'd0;

      // Branch predictor reset
      btb_valid_r    <= {BTB_ENTRIES{1'b0}};
      spec_ghr_r     <= {GSHARE_W{1'b0}};
      ex_ghr_r       <= {GSHARE_W{1'b0}};
      arch_ghr_r     <= {GSHARE_W{1'b0}};
      spec_ras_sp_r  <= RAS_SP_ZERO;
      spec_ras_cnt_r <= RAS_CNT_ZERO;
      ex_ras_sp_r    <= RAS_SP_ZERO;
      ex_ras_cnt_r   <= RAS_CNT_ZERO;
      arch_ras_sp_r  <= RAS_SP_ZERO;
      arch_ras_cnt_r <= RAS_CNT_ZERO;
      for (i = 0; i < BTB_ENTRIES; i = i + 1) begin
        btb_tag_r[i]    <= {BTB_TAG_W{1'b0}};
        btb_target_r[i] <= 32'd0;
      end
      for (i = 0; i < BHT_BIMOD_ENTRIES; i = i + 1) begin
        bht_bimod_r[i]  <= 2'b01;
        bht_choice_r[i] <= 2'b01;
      end
      for (i = 0; i < BHT_GSHARE_ENTRIES; i = i + 1) begin
        bht_gshare_r[i] <= 2'b01;
      end
      for (i = 0; i < RAS_ENTRIES; i = i + 1) begin
        spec_ras_stack_r[i] <= 32'd0;
        ex_ras_stack_r[i]   <= 32'd0;
        arch_ras_stack_r[i] <= 32'd0;
      end

      // IF
      pc_r                  <= RESET_PC;
      if_state_r            <= IF_LO;
      if_lo16_r             <= 16'd0;
      if_lo_pc_r            <= 32'd0;
      if_buf_valid_r        <= 1'b0;
      if_buf_pc_r           <= 32'd0;
      if_buf_hi16_r         <= 16'd0;
      if_skid_valid_r       <= 1'b0;
      if_skid_pc_r          <= 32'd0;
      if_skid_snpc_r        <= 32'd0;
      if_skid_raw_r         <= 32'd0;
      if_skid_rvc_r         <= 1'b0;
      if_skid_trap_r        <= 1'b0;
      if_skid_cause_r       <= 4'd0;
      if_skid_tval_r        <= 32'd0;
      if_skid_pred_taken_r  <= 1'b0;
      if_skid_pred_target_r <= 32'd0;
      if_skid_ghr_r         <= {GSHARE_W{1'b0}};
      if_skid_bimod_pred_r  <= 1'b0;
      if_skid_gshare_pred_r <= 1'b0;

      // IF/ID
      if_id_valid_r       <= 1'b0;
      if_id_pc_r          <= 32'd0;
      if_id_snpc_r        <= 32'd0;
      if_id_raw_inst_r    <= 32'd0;
      if_id_is_rvc_r      <= 1'b0;
      if_id_trap_r        <= 1'b0;
      if_id_trap_cause_r  <= 4'd0;
      if_id_trap_tval_r   <= 32'd0;
      if_id_pred_taken_r  <= 1'b0;
      if_id_pred_target_r <= 32'd0;
      if_id_ghr_r         <= {GSHARE_W{1'b0}};
      if_id_bimod_pred_r  <= 1'b0;
      if_id_gshare_pred_r <= 1'b0;

      // ID/EX
      id_ex_valid_r       <= 1'b0;
      id_ex_pc_r          <= 32'd0;
      id_ex_snpc_r        <= 32'd0;
      id_ex_raw_inst_r    <= 32'd0;
      id_ex_trap_r        <= 1'b0;
      id_ex_trap_cause_r  <= 4'd0;
      id_ex_trap_tval_r   <= 32'd0;
      id_ex_pred_taken_r  <= 1'b0;
      id_ex_pred_target_r <= 32'd0;
      id_ex_ghr_r         <= {GSHARE_W{1'b0}};
      id_ex_bimod_pred_r  <= 1'b0;
      id_ex_gshare_pred_r <= 1'b0;
      id_ex_rs1_r         <= 5'd0;
      id_ex_rs2_r         <= 5'd0;
      id_ex_rd_r          <= 5'd0;
      id_ex_rd_we_r       <= 1'b0;
      id_ex_rs1_val_r     <= 32'd0;
      id_ex_rs2_val_r     <= 32'd0;
      id_ex_imm_r         <= 32'd0;
      id_ex_alu_op_r      <= 4'd0;
      id_ex_alu_use_imm_r <= 1'b0;
      id_ex_is_branch_r   <= 1'b0;
      id_ex_is_jal_r      <= 1'b0;
      id_ex_is_jalr_r     <= 1'b0;
      id_ex_is_load_r     <= 1'b0;
      id_ex_is_store_r    <= 1'b0;
      id_ex_is_amo_r      <= 1'b0;
      id_ex_amo_op_r      <= 5'd0;
      id_ex_is_muldiv_r   <= 1'b0;
      id_ex_funct3_r      <= 3'd0;
      id_ex_sys_op_r      <= SYS_NONE;
      id_ex_sys_stall_r   <= 1'b0;
      id_ex_csr_addr_r    <= 12'd0;
      id_ex_csr_use_imm_r <= 1'b0;
      id_ex_is_call_r     <= 1'b0;
      id_ex_is_ret_r      <= 1'b0;
      muldiv_owned_r      <= 1'b0;
      muldiv_discard_r    <= 1'b0;

      // EX/MEM
      ex_mem_valid_r       <= 1'b0;
      ex_mem_pc_r          <= 32'd0;
      ex_mem_snpc_r        <= 32'd0;
      ex_mem_next_pc_r     <= 32'd0;
      ex_mem_raw_inst_r    <= 32'd0;
      ex_mem_trap_r        <= 1'b0;
      ex_mem_trap_cause_r  <= 4'd0;
      ex_mem_trap_tval_r   <= 32'd0;
      ex_mem_rd_r          <= 5'd0;
      ex_mem_rd_we_r       <= 1'b0;
      ex_mem_alu_res_r     <= 32'd0;
      ex_mem_rs2_r         <= 5'd0;
      ex_mem_rs2_val_r     <= 32'd0;
      ex_mem_is_load_r     <= 1'b0;
      ex_mem_is_store_r    <= 1'b0;
      ex_mem_is_amo_r      <= 1'b0;
      ex_mem_amo_op_r      <= 5'd0;
      ex_mem_funct3_r      <= 3'd0;
      ex_mem_sys_op_r      <= SYS_NONE;
      ex_mem_sys_stall_r   <= 1'b0;
      ex_mem_csr_addr_r    <= 12'd0;
      ex_mem_csr_rs1_r     <= 5'd0;
      ex_mem_csr_use_imm_r <= 1'b0;
      ex_mem_csr_wval_r    <= 32'd0;
      ex_mem_is_branch_r   <= 1'b0;
      ex_mem_br_taken_r    <= 1'b0;
      ex_mem_is_call_r     <= 1'b0;
      ex_mem_is_ret_r      <= 1'b0;

      mem_state_r          <= MEM_IDLE;
      mem_started_r        <= 1'b0;
      mem_pa0_r            <= 32'd0;
      mem_pa1_r            <= 32'd0;
      mem_tmp_data_r       <= 32'd0;
      mem_tmp_mmio_r       <= 1'b0;

      // MEM/WB & post-WB commit tap
      mem_wb_valid_r        <= 1'b0;
      mem_wb_intr_valid_r   <= 1'b0;
      mem_wb_intr_cause_r   <= 32'd0;
      mem_wb_pc_r           <= 32'd0;
      mem_wb_next_pc_r      <= 32'd0;
      mem_wb_inst_r         <= 32'd0;
      mem_wb_rd_r           <= 5'd0;
      mem_wb_rd_we_r        <= 1'b0;
      mem_wb_wdata_r        <= 32'd0;
      mem_wb_trapped_r      <= 1'b0;
      mem_wb_trap_cause_r   <= 32'd0;
      mem_wb_skip_diff_r         <= 1'b0;
      mem_wb_sync_rd_diff_r      <= 1'b0;
      mem_wb_suppress_minstret_r <= 1'b0;
      mem_wb_store_valid_r       <= 1'b0;
      mem_wb_store_paddr_r  <= 32'd0;
      mem_wb_store_wdata_r  <= 32'd0;

      dbg_commit_valid_o        <= 1'b0;
      dbg_commit_pc_o           <= 32'd0;
      dbg_commit_next_pc_o      <= 32'd0;
      dbg_commit_inst_o         <= 32'd0;
      dbg_commit_trapped_o      <= 1'b0;
      dbg_commit_trap_cause_o   <= 32'd0;
      dbg_commit_skip_diff_o    <= 1'b0;
      dbg_commit_sync_rd_diff_o <= 1'b0;
      dbg_commit_intr_valid_o   <= 1'b0;
      dbg_commit_intr_cause_o   <= 32'd0;
      dbg_commit_intr_pc_o      <= 32'd0;
      dbg_commit_intr_target_o  <= 32'd0;
      dbg_commit_store_valid_o  <= 1'b0;
      dbg_commit_store_paddr_o  <= 32'd0;
      dbg_commit_store_wdata_o  <= 32'd0;
    end else begin
      // ---------------------------------------------------------------------
      // Counters
      // ---------------------------------------------------------------------
      if (!csr_mcountinhibit_r[0]) begin
        csr_mcycle_r <= csr_mcycle_r + 64'd1;
      end
      if (mem_wb_valid_r && !mem_wb_trapped_r && !mem_wb_suppress_minstret_r && !csr_mcountinhibit_r[2]) begin
        csr_minstret_r <= csr_minstret_r + 64'd1;
      end

      // ---------------------------------------------------------------------
      // WB -> GPR Write + Post-WB Ordered Commit / Interrupt Tap
      // ---------------------------------------------------------------------
      if (wb_write_en) begin
        gpr_r[mem_wb_rd_r] <= mem_wb_wdata_r;
      end

      dbg_commit_valid_o        <= mem_wb_valid_r;
      dbg_commit_pc_o           <= mem_wb_pc_r;
      dbg_commit_next_pc_o      <= mem_wb_next_pc_r;
      dbg_commit_inst_o         <= mem_wb_inst_r;
      dbg_commit_trapped_o      <= mem_wb_trapped_r;
      dbg_commit_trap_cause_o   <= mem_wb_trap_cause_r;
      dbg_commit_skip_diff_o    <= mem_wb_skip_diff_r;
      dbg_commit_sync_rd_diff_o <= mem_wb_sync_rd_diff_r;
      dbg_commit_intr_valid_o   <= mem_wb_intr_valid_r;
      dbg_commit_intr_cause_o   <= mem_wb_intr_cause_r;
      dbg_commit_intr_pc_o      <= mem_wb_pc_r;
      dbg_commit_intr_target_o  <= mem_wb_next_pc_r;
      dbg_commit_store_valid_o  <= mem_wb_store_valid_r;
      dbg_commit_store_paddr_o  <= mem_wb_store_paddr_r;
      dbg_commit_store_wdata_o  <= mem_wb_store_wdata_r;

      // ---------------------------------------------------------------------
      // MEM -> MEM/WB + Architectural CSR / Priv / Reservation Updates
      // ---------------------------------------------------------------------
      mem_state_r <= mem_next_state_c;

      if (mem_state_r == MEM_IDLE) begin
        if (ex_mem_valid_r && mem_stall_c) begin
          mem_started_r <= 1'b1;
        end else begin
          mem_started_r <= 1'b0;
        end
        // Latch intermediate values when transitioning out of MEM_IDLE
        if (mem_next_state_c == MEM_UNAL_LD1) begin
          mem_tmp_data_r <= dc_rdata_i;
          mem_tmp_mmio_r <= is_mmio_hi(dtlb_pa_i[31:27]);
        end else if (mem_next_state_c == MEM_UNAL_ST_CHK1) begin
          mem_pa0_r <= {dtlb_pa_i[31:2], 2'b00};
        end else if (mem_next_state_c == MEM_AMO_WR) begin
          mem_tmp_data_r <= dc_rdata_i;
          mem_pa0_r      <= dtlb_pa_i;
        end
      end else begin
        if (mem_next_state_c == MEM_IDLE) begin
          mem_started_r <= 1'b0;
        end
        if (mem_state_r == MEM_UNAL_ST_CHK1 && mem_next_state_c == MEM_UNAL_ST_WR0) begin
          mem_pa1_r <= {dtlb_pa_i[31:2], 2'b00};
        end
      end

      // Reservation updates
      if (mem_lr_clr_c) begin
        lr_valid_r <= 1'b0;
      end else if (mem_lr_set_c) begin
        lr_valid_r <= 1'b1;
        lr_paddr_r <= mem_lr_pa_c;
      end else if (mem_lr_chk_clr_c && lr_valid_r && (lr_paddr_r[31:2] == mem_lr_chk_pa_w_c)) begin
        lr_valid_r <= 1'b0;
      end

      // Trap / MRET / SRET / CSR updates
      if (mem_trap_fire_c) begin
        if (trap_deleg) begin
          csr_sepc_r   <= {ex_mem_pc_r[31:1], 1'b0};
          csr_scause_r <= mem_trap_cause_c;
          csr_stval_r  <= mem_trap_tval_c;
          // SIE -> SPIE, SIE=0, SPP=(priv==S)
          csr_mstatus_r <= (csr_mstatus_r & ~32'h0000_0122) |
                           (csr_mstatus_r[1] ? 32'h0000_0020 : 32'd0) |
                           ((priv_r == PRIV_S) ? 32'h0000_0100 : 32'd0);
          priv_r <= PRIV_S;
        end else begin
          csr_mepc_r   <= {ex_mem_pc_r[31:1], 1'b0};
          csr_mcause_r <= mem_trap_cause_c;
          csr_mtval_r  <= mem_trap_tval_c;
          // MIE -> MPIE, MIE=0, MPP=priv
          csr_mstatus_r <= (csr_mstatus_r & ~32'h0000_1888) |
                           (csr_mstatus_r[3] ? 32'h0000_0080 : 32'd0) |
                           {19'd0, priv_r, 11'd0};
          priv_r <= PRIV_M;
        end
      end else if (mem_do_mret_c) begin
        // MIE=MPIE, MPIE=1, MPP=0, MPRV=(MPP==M ? MPRV : 0)
        csr_mstatus_r <= (csr_mstatus_r & ~32'h0002_1888) |
                         (csr_mstatus_r[7] ? 32'h0000_0008 : 32'd0) |
                         32'h0000_0080 |
                         ((csr_mstatus_r[12:11] == PRIV_M) ? (csr_mstatus_r & 32'h0002_0000) : 32'd0);
        priv_r <= (csr_mstatus_r[12:11] == 2'd2) ? PRIV_U : csr_mstatus_r[12:11];
      end else if (mem_do_sret_c) begin
        // SIE=SPIE, SPIE=1, SPP=0, MPRV=0
        csr_mstatus_r <= (csr_mstatus_r & ~32'h0002_0122) |
                         (csr_mstatus_r[5] ? 32'h0000_0002 : 32'd0) |
                         32'h0000_0020;
        priv_r <= csr_mstatus_r[8] ? PRIV_S : PRIV_U;
      end else if (mem_do_csr_wr_c) begin
        case (csr_c)
          12'h100: csr_mstatus_r    <= (csr_mstatus_r & ~SSTATUS_MASK) | (csr_new_val & SSTATUS_MASK);
          12'h104: csr_mie_r        <= (csr_mie_r & ~(csr_mideleg_r & MIE_WRITABLE_MASK)) |
                                       (csr_new_val & csr_mideleg_r & MIE_WRITABLE_MASK);
          12'h105: csr_stvec_r      <= {csr_new_val[31:2], (csr_new_val[1:0] <= 2'd1) ? csr_new_val[1:0] : 2'd0};
          12'h106: csr_scounteren_r <= {29'd0, csr_new_val[2:0]};
          12'h140: csr_sscratch_r   <= csr_new_val;
          12'h141: csr_sepc_r       <= {csr_new_val[31:1], 1'b0};
          12'h142: csr_scause_r     <= csr_new_val;
          12'h143: csr_stval_r      <= csr_new_val;
          12'h144: csr_sw_mip_r     <= (csr_sw_mip_r & ~(csr_mideleg_r & 32'h0000_0002)) |
                                       (csr_new_val & csr_mideleg_r & 32'h0000_0002);
          12'h180: csr_satp_r       <= csr_new_val;

          12'h300: begin
            if (csr_new_val[12:11] == 2'd2) begin
              // Reserved MPP=2: keep previous MPP
              csr_mstatus_r <= ((csr_new_val & MSTATUS_WRITABLE_MASK) & ~32'h0000_1800) |
                               (csr_mstatus_r & 32'h0000_1800);
            end else begin
              csr_mstatus_r <= csr_new_val & MSTATUS_WRITABLE_MASK;
            end
          end
          12'h302: csr_medeleg_r       <= csr_new_val & 32'h0000_B3FF;
          12'h303: csr_mideleg_r       <= csr_new_val & 32'h0000_0222;
          12'h304: csr_mie_r           <= csr_new_val & MIE_WRITABLE_MASK;
          12'h305: csr_mtvec_r         <= {csr_new_val[31:2], (csr_new_val[1:0] <= 2'd1) ? csr_new_val[1:0] : 2'd0};
          12'h306: csr_mcounteren_r    <= {29'd0, csr_new_val[2:0]};
          12'h320: csr_mcountinhibit_r <= csr_new_val & 32'h0000_0005;
          12'h340: csr_mscratch_r      <= csr_new_val;
          12'h341: csr_mepc_r          <= {csr_new_val[31:1], 1'b0};
          12'h342: csr_mcause_r        <= csr_new_val;
          12'h343: csr_mtval_r         <= csr_new_val;
          12'h344: csr_sw_mip_r        <= csr_new_val & MIP_SW_MASK;

          12'h3A0, 12'h3A1, 12'h3A2, 12'h3A3: csr_pmpcfg_r[csr_c[1:0]]  <= csr_new_val;
          12'h3B0, 12'h3B1, 12'h3B2, 12'h3B3,
          12'h3B4, 12'h3B5, 12'h3B6, 12'h3B7,
          12'h3B8, 12'h3B9, 12'h3BA, 12'h3BB,
          12'h3BC, 12'h3BD, 12'h3BE, 12'h3BF: csr_pmpaddr_r[csr_c[3:0]] <= csr_new_val;
          12'hB00: csr_mcycle_r[31:0]    <= csr_new_val;
          12'hB80: csr_mcycle_r[63:32]   <= csr_new_val;
          12'hB02: csr_minstret_r[31:0]  <= csr_new_val;
          12'hB82: csr_minstret_r[63:32] <= csr_new_val;
          default: ;
        endcase
      end

      // Populate MEM/WB registe
      if (mem_intr_take) begin
        mem_wb_valid_r        <= 1'b0;
        mem_wb_intr_valid_r   <= 1'b1;
        mem_wb_intr_cause_r   <= intr_cause;
        mem_wb_pc_r           <= ex_mem_pc_r;
        mem_wb_next_pc_r      <= mem_redir_pc_c;
        mem_wb_inst_r         <= ex_mem_raw_inst_r;
        mem_wb_rd_r           <= 5'd0;
        mem_wb_rd_we_r        <= 1'b0;
        mem_wb_wdata_r        <= 32'd0;
        mem_wb_trapped_r      <= 1'b0;
        mem_wb_trap_cause_r   <= 32'd0;
        mem_wb_skip_diff_r         <= 1'b0;
        mem_wb_sync_rd_diff_r      <= 1'b0;
        mem_wb_suppress_minstret_r <= 1'b0;
        mem_wb_store_valid_r       <= 1'b0;
      end else if (mem_retire_c) begin
        mem_wb_valid_r             <= 1'b1;
        mem_wb_intr_valid_r        <= 1'b0;
        mem_wb_intr_cause_r        <= 32'd0;
        mem_wb_pc_r                <= ex_mem_pc_r;
        mem_wb_next_pc_r           <= mem_flush_c ? mem_redir_pc_c : ex_mem_next_pc_r;
        mem_wb_inst_r              <= ex_mem_raw_inst_r;
        mem_wb_rd_r                <= ex_mem_rd_r;
        mem_wb_rd_we_r             <= ex_mem_rd_we_r && !mem_trap_fire_c;
        mem_wb_wdata_r             <= mem_wdata_c;
        mem_wb_trapped_r           <= mem_trap_fire_c;
        mem_wb_trap_cause_r        <= mem_trap_fire_c ? mem_trap_cause_c : 32'd0;
        mem_wb_skip_diff_r         <= mem_skip_diff_c && !mem_trap_fire_c;
        mem_wb_sync_rd_diff_r      <= mem_sync_rd_c && !mem_trap_fire_c;
        mem_wb_suppress_minstret_r <= mem_do_csr_wr_c && ((csr_c == 12'hB02) || (csr_c == 12'hB82));
        mem_wb_store_valid_r       <= mem_store_tap_v_c;
        mem_wb_store_paddr_r       <= mem_store_tap_pa_c;
        mem_wb_store_wdata_r       <= mem_store_tap_wd_c;
      end else begin
        mem_wb_valid_r             <= 1'b0;
        mem_wb_intr_valid_r        <= 1'b0;
        mem_wb_rd_we_r             <= 1'b0;
        mem_wb_suppress_minstret_r <= 1'b0;
        mem_wb_store_valid_r       <= 1'b0;
      end

      // ---------------------------------------------------------------------
      // EX -> EX/MEM + MulDiv Lifecycle + Branch Predictor Training
      // ---------------------------------------------------------------------
      // MulDiv ownership & flush discard tracking
      if (flush_mem) begin
        muldiv_owned_r <= 1'b0;
        if (muldiv_active || muldiv_start) begin
          muldiv_discard_r <= !muldiv_ack;
        end else if (muldiv_discard_r && muldiv_done) begin
          muldiv_discard_r <= 1'b0;
        end
      end else begin
        if (muldiv_discard_r && muldiv_done) begin
          muldiv_discard_r <= 1'b0;
        end
        if (muldiv_start) begin
          muldiv_owned_r <= 1'b1;
        end else if (muldiv_ready_ex && !stall_mem) begin
          muldiv_owned_r <= 1'b0;
        end
      end

      // BTB / Tournament BHT / Checkpointed GHR & RAS Updates
      // Indirect BTB only flushed on fence.i (ASID/Priv/SatpMode tags keep entries warm across switches!)
      if (mem_state_r == MEM_FENCEI && fencei_done_i) begin
        btb_valid_r <= {BTB_ENTRIES{1'b0}};
      end else if (ex_resolve_fire && id_ex_is_jalr_r && !id_ex_is_ret_r) begin
        btb_valid_r[ex_bp_idx]  <= 1'b1;
        btb_tag_r[ex_bp_idx]    <= ex_bp_tag;
        btb_target_r[ex_bp_idx] <= ex_actual_targ;
      end

      // Tournament BHT training ONLY on conditional branches (never on JAL/JALR)
      if (ex_resolve_fire && id_ex_is_branch_r) begin
        if (ex_actual_taken) begin
          if (bht_bimod_r[ex_bimod_idx]   != 2'b11) bht_bimod_r[ex_bimod_idx]   <= bht_bimod_r[ex_bimod_idx]   + 2'd1;
          if (bht_gshare_r[ex_gshare_idx] != 2'b11) bht_gshare_r[ex_gshare_idx] <= bht_gshare_r[ex_gshare_idx] + 2'd1;
        end else begin
          if (bht_bimod_r[ex_bimod_idx]   != 2'b00) bht_bimod_r[ex_bimod_idx]   <= bht_bimod_r[ex_bimod_idx]   - 2'd1;
          if (bht_gshare_r[ex_gshare_idx] != 2'b00) bht_gshare_r[ex_gshare_idx] <= bht_gshare_r[ex_gshare_idx] - 2'd1;
        end
        if (id_ex_gshare_pred_r != id_ex_bimod_pred_r) begin
          if (id_ex_gshare_pred_r == ex_actual_taken) begin
            if (bht_choice_r[ex_bimod_idx] != 2'b11) bht_choice_r[ex_bimod_idx] <= bht_choice_r[ex_bimod_idx] + 2'd1;
          end else begin
            if (bht_choice_r[ex_bimod_idx] != 2'b00) bht_choice_r[ex_bimod_idx] <= bht_choice_r[ex_bimod_idx] - 2'd1;
          end
        end
      end

      // Architectural, EX, and Speculative GHR with exact flush rollback
      arch_ghr_r <= next_arch_ghr;
      if (flush_mem) begin
        ex_ghr_r   <= next_arch_ghr;
        spec_ghr_r <= next_arch_ghr;
      end else begin
        ex_ghr_r <= next_ex_ghr;
        if (flush_ex) begin
          spec_ghr_r <= next_ex_ghr;
        end else if (if_inst_done && !if_done_trap && pre_is_br) begin
          spec_ghr_r <= {spec_ghr_r[GSHARE_W-2:0], if_pred_taken};
        end
      end

      // Architectural, EX, and Speculative RAS with exact flush rollback
      arch_ras_sp_r  <= next_arch_sp;
      arch_ras_cnt_r <= next_arch_cnt;
      if (mem_arch_call) begin
        if (mem_arch_ret) arch_ras_stack_r[arch_ras_sp_r - RAS_SP_ONE] <= ex_mem_snpc_r;
        else              arch_ras_stack_r[arch_ras_sp_r]              <= ex_mem_snpc_r;
      end

      if (flush_mem) begin
        ex_ras_sp_r    <= next_arch_sp;
        ex_ras_cnt_r   <= next_arch_cnt;
        spec_ras_sp_r  <= next_arch_sp;
        spec_ras_cnt_r <= next_arch_cnt;
        for (i = 0; i < RAS_ENTRIES; i = i + 1) begin
          ex_ras_stack_r[i]   <= arch_ras_stack_r[i];
          spec_ras_stack_r[i] <= arch_ras_stack_r[i];
        end
        if (mem_arch_call) begin
          if (mem_arch_ret) begin
            ex_ras_stack_r[arch_ras_sp_r - RAS_SP_ONE]   <= ex_mem_snpc_r;
            spec_ras_stack_r[arch_ras_sp_r - RAS_SP_ONE] <= ex_mem_snpc_r;
          end else begin
            ex_ras_stack_r[arch_ras_sp_r]                <= ex_mem_snpc_r;
            spec_ras_stack_r[arch_ras_sp_r]              <= ex_mem_snpc_r;
          end
        end
      end else begin
        ex_ras_sp_r  <= next_ex_sp;
        ex_ras_cnt_r <= next_ex_cnt;
        if (ex_upd_call) begin
          if (ex_upd_ret) ex_ras_stack_r[ex_ras_sp_r - RAS_SP_ONE] <= id_ex_snpc_r;
          else            ex_ras_stack_r[ex_ras_sp_r]              <= id_ex_snpc_r;
        end

        if (flush_ex) begin
          spec_ras_sp_r  <= next_ex_sp;
          spec_ras_cnt_r <= next_ex_cnt;
          for (i = 0; i < RAS_ENTRIES; i = i + 1) begin
            spec_ras_stack_r[i] <= ex_ras_stack_r[i];
          end
          if (ex_upd_call) begin
            if (ex_upd_ret) spec_ras_stack_r[ex_ras_sp_r - RAS_SP_ONE] <= id_ex_snpc_r;
            else            spec_ras_stack_r[ex_ras_sp_r]              <= id_ex_snpc_r;
          end
        end else if (if_inst_done && !if_done_trap) begin
          if (pre_is_call && pre_is_ret) begin
            spec_ras_stack_r[spec_ras_sp_r - RAS_SP_ONE] <= if_done_snpc;
            if (spec_ras_cnt_r == RAS_CNT_ZERO) spec_ras_cnt_r <= RAS_CNT_ONE;
          end else if (pre_is_call) begin
            spec_ras_stack_r[spec_ras_sp_r] <= if_done_snpc;
            spec_ras_sp_r                   <= spec_ras_sp_r + RAS_SP_ONE;
            if (spec_ras_cnt_r != RAS_CNT_MAX) spec_ras_cnt_r <= spec_ras_cnt_r + RAS_CNT_ONE;
          end else if (pre_is_ret && (spec_ras_cnt_r != RAS_CNT_ZERO)) begin
            spec_ras_sp_r  <= spec_ras_sp_r - RAS_SP_ONE;
            spec_ras_cnt_r <= spec_ras_cnt_r - RAS_CNT_ONE;
          end
        end
      end

      // EX/MEM register update
      if (flush_mem) begin
        ex_mem_valid_r <= 1'b0;
      end else if (!stall_mem) begin
        if (stall_ex) begin
          ex_mem_valid_r <= 1'b0;
        end else begin
          ex_mem_valid_r       <= id_ex_valid_r;
          ex_mem_pc_r          <= id_ex_pc_r;
          ex_mem_snpc_r        <= id_ex_snpc_r;
          ex_mem_next_pc_r     <= ex_next_pc;
          ex_mem_raw_inst_r    <= id_ex_raw_inst_r;
          ex_mem_trap_r        <= id_ex_trap_r;
          ex_mem_trap_cause_r  <= id_ex_trap_cause_r;
          ex_mem_trap_tval_r   <= id_ex_trap_tval_r;
          ex_mem_rd_r          <= id_ex_rd_r;
          ex_mem_rd_we_r       <= id_ex_rd_we_r;
          ex_mem_alu_res_r     <= ex_final_res;
          ex_mem_rs2_r         <= id_ex_rs2_r;
          ex_mem_rs2_val_r     <= ex_rs2_fwd;
          ex_mem_is_load_r     <= id_ex_is_load_r;
          ex_mem_is_store_r    <= id_ex_is_store_r;
          ex_mem_is_amo_r      <= id_ex_is_amo_r;
          ex_mem_amo_op_r      <= id_ex_amo_op_r;
          ex_mem_funct3_r      <= id_ex_funct3_r;
          ex_mem_sys_op_r      <= id_ex_sys_op_r;
          ex_mem_sys_stall_r   <= id_ex_sys_stall_r;
          ex_mem_csr_addr_r    <= id_ex_csr_addr_r;
          ex_mem_csr_rs1_r     <= id_ex_rs1_r;
          ex_mem_csr_use_imm_r <= id_ex_csr_use_imm_r;
          ex_mem_csr_wval_r    <= ex_rs1_fwd;
          ex_mem_is_branch_r   <= id_ex_is_branch_r;
          ex_mem_br_taken_r    <= ex_actual_taken;
          ex_mem_is_call_r     <= id_ex_is_call_r;
          ex_mem_is_ret_r      <= id_ex_is_ret_r;
        end
      end else if (ex_mem_valid_r) begin
        // Capture WB-forwarded store data if EX/MEM stalls while WB retires
        if (wb_write_en && (mem_wb_rd_r == ex_mem_rs2_r) && (ex_mem_rs2_r != 5'd0))
          ex_mem_rs2_val_r <= mem_wb_wdata_r;
      end

      // ---------------------------------------------------------------------
      // ID -> ID/EX
      // ---------------------------------------------------------------------
      if (flush_mem || flush_ex) begin
        id_ex_valid_r <= 1'b0;
      end else if (!stall_ex) begin
        if (stall_id) begin
          id_ex_valid_r <= 1'b0;
        end else begin
          id_ex_valid_r       <= if_id_valid_r;
          id_ex_pc_r          <= if_id_pc_r;
          id_ex_snpc_r        <= if_id_snpc_r;
          id_ex_raw_inst_r    <= if_id_raw_inst_r;
          id_ex_trap_r        <= id_trap;
          id_ex_trap_cause_r  <= id_trap_cause;
          id_ex_trap_tval_r   <= id_trap_tval;
          id_ex_pred_taken_r  <= if_id_pred_taken_r;
          id_ex_pred_target_r <= if_id_pred_target_r;
          id_ex_ghr_r         <= if_id_ghr_r;
          id_ex_bimod_pred_r  <= if_id_bimod_pred_r;
          id_ex_gshare_pred_r <= if_id_gshare_pred_r;
          id_ex_rs1_r         <= id_rs1;
          id_ex_rs2_r         <= id_rs2;
          id_ex_rd_r          <= id_rd;
          id_ex_rd_we_r       <= dec_rd_we && !id_trap;
          id_ex_rs1_val_r     <= id_rs1_val;
          id_ex_rs2_val_r     <= id_rs2_val;
          id_ex_imm_r         <= dec_imm;
          id_ex_alu_op_r      <= dec_alu_op;
          id_ex_alu_use_imm_r <= dec_alu_use_imm;
          id_ex_is_branch_r   <= dec_is_branch && !id_trap;
          id_ex_is_jal_r      <= dec_is_jal && !id_trap;
          id_ex_is_jalr_r     <= dec_is_jalr && !id_trap;
          id_ex_is_load_r     <= dec_is_load && !id_trap;
          id_ex_is_store_r    <= dec_is_store && !id_trap;
          id_ex_is_amo_r      <= dec_is_amo && !id_trap;
          id_ex_amo_op_r      <= id_funct5;
          id_ex_is_muldiv_r   <= dec_is_muldiv && !id_trap;
          id_ex_funct3_r      <= id_funct3;
          id_ex_sys_op_r      <= id_trap ? SYS_NONE : dec_sys_op;
          id_ex_sys_stall_r   <= id_is_sys_stall;
          id_ex_csr_addr_r    <= id_csr;
          id_ex_csr_use_imm_r <= dec_csr_use_imm;
          id_ex_is_call_r     <= id_is_call && !id_trap;
          id_ex_is_ret_r      <= id_is_ret && !id_trap;
        end
      end else if (id_ex_valid_r) begin
        // Capture WB-forwarded operands if ID/EX stalls while WB retires
        if (wb_write_en && (mem_wb_rd_r == id_ex_rs1_r)) id_ex_rs1_val_r <= mem_wb_wdata_r;
        if (wb_write_en && (mem_wb_rd_r == id_ex_rs2_r)) id_ex_rs2_val_r <= mem_wb_wdata_r;
      end

      // ---------------------------------------------------------------------
      // IF -> IF/ID + 16-bit Fetch Buffer + Skid Buffe
      // ---------------------------------------------------------------------
      if (if_flush_any) begin
        pc_r            <= if_flush_pc;
        if_state_r      <= IF_LO;
        if_buf_valid_r  <= 1'b0;
        if_skid_valid_r <= 1'b0;
        if_id_valid_r   <= 1'b0;
      end else begin
        if (!stall_id) begin
          if (if_skid_valid_r) begin
            if_id_valid_r       <= 1'b1;
            if_id_pc_r          <= if_skid_pc_r;
            if_id_snpc_r        <= if_skid_snpc_r;
            if_id_raw_inst_r    <= if_skid_raw_r;
            if_id_is_rvc_r      <= if_skid_rvc_r;
            if_id_trap_r        <= if_skid_trap_r;
            if_id_trap_cause_r  <= if_skid_cause_r;
            if_id_trap_tval_r   <= if_skid_tval_r;
            if_id_pred_taken_r  <= if_skid_pred_taken_r;
            if_id_pred_target_r <= if_skid_pred_target_r;
            if_id_ghr_r         <= if_skid_ghr_r;
            if_id_bimod_pred_r  <= if_skid_bimod_pred_r;
            if_id_gshare_pred_r <= if_skid_gshare_pred_r;
            if_skid_valid_r     <= 1'b0;
          end else if (if_inst_done) begin
            if_id_valid_r       <= 1'b1;
            if_id_pc_r          <= if_inst_pc;
            if_id_snpc_r        <= if_done_snpc;
            if_id_raw_inst_r    <= if_done_raw;
            if_id_is_rvc_r      <= if_done_rvc;
            if_id_trap_r        <= if_done_trap;
            if_id_trap_cause_r  <= if_done_cause;
            if_id_trap_tval_r   <= if_done_tval;
            if_id_pred_taken_r  <= if_pred_taken;
            if_id_pred_target_r <= if_pred_targ;
            if_id_ghr_r         <= spec_ghr_r;
            if_id_bimod_pred_r  <= if_bimod_pred;
            if_id_gshare_pred_r <= if_gshare_pred;
            pc_r                <= if_next_pc;
            if_state_r          <= IF_LO;
            if (if_done_has_hi16 && !if_done_trap && !if_pred_taken) begin
              if_buf_valid_r <= 1'b1;
              if_buf_pc_r    <= if_done_snpc;
              if_buf_hi16_r  <= if_done_next_hi16;
            end else begin
              if_buf_valid_r <= 1'b0;
            end
          end else begin
            if_id_valid_r <= 1'b0;
            if (if_adv_to_hi) begin
              if_lo16_r      <= if_lo16_comb;
              if_lo_pc_r     <= pc_r;
              if_state_r     <= IF_HI;
              if_buf_valid_r <= 1'b0;
            end
          end
        end else begin
          // stall_id == 1: capture any completing fetch into skid buffe
          if (!if_skid_valid_r) begin
            if (if_inst_done) begin
              if_skid_valid_r       <= 1'b1;
              if_skid_pc_r          <= if_inst_pc;
              if_skid_snpc_r        <= if_done_snpc;
              if_skid_raw_r         <= if_done_raw;
              if_skid_rvc_r         <= if_done_rvc;
              if_skid_trap_r        <= if_done_trap;
              if_skid_cause_r       <= if_done_cause;
              if_skid_tval_r        <= if_done_tval;
              if_skid_pred_taken_r  <= if_pred_taken;
              if_skid_pred_target_r <= if_pred_targ;
              if_skid_ghr_r         <= spec_ghr_r;
              if_skid_bimod_pred_r  <= if_bimod_pred;
              if_skid_gshare_pred_r <= if_gshare_pred;
              pc_r                  <= if_next_pc;
              if_state_r            <= IF_LO;
              if (if_done_has_hi16 && !if_done_trap && !if_pred_taken) begin
                if_buf_valid_r <= 1'b1;
                if_buf_pc_r    <= if_done_snpc;
                if_buf_hi16_r  <= if_done_next_hi16;
              end else begin
                if_buf_valid_r <= 1'b0;
              end
            end else if (if_adv_to_hi) begin
              if_lo16_r      <= if_lo16_comb;
              if_lo_pc_r     <= pc_r;
              if_state_r     <= IF_HI;
              if_buf_valid_r <= 1'b0;
            end
          end
        end
      end
    end
  end
endmodule
