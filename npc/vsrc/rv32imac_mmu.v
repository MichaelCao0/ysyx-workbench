// Synthesizable Sv32 MMU with 16-entry fully-associative I-TLB & 16-entry D-TLB
// and shared 2-level hardware Page Table Walker (PTW)
// - Supports 4 KiB pages & 4 MiB superpages, ASID + Global (G) bit, sfence.vma flush
// - Exact RISC-V Privileged Spec & NEMU mmu.c parity: MPRV/MPP, SUM, MXR, R/W/X/U/A/D,
//   34-bit PA bounds check (>32-bit PA -> access fault), exact page-fault causes 12/13/15
module rv32imac_mmu #(
  parameter integer TLB_ENTRIES = 16
) (
  input         clock,
  input         reset,

  // CSR configuration
  input  [31:0] csr_satp,
  input  [1:0]  csr_priv,
  input         csr_mstatus_mprv,
  input  [1:0]  csr_mstatus_mpp,
  input         csr_mstatus_sum,
  input         csr_mstatus_mxr,
  input         tlb_flush,

  // I-side translation port
  input         itlb_req,
  input  [31:0] itlb_va,
  input         itlb_cancel,
  input         itlb_fault_ack,
  output        itlb_ready,
  output [31:2] itlb_pa_w,
  output        itlb_fault,
  output [3:0]  itlb_fault_cause,
  output        itlb_hit_o,

  // D-side translation port
  input         dtlb_req,
  input         dtlb_is_store,
  input  [31:0] dtlb_va,
  input         dtlb_fault_ack,
  output        dtlb_ready,
  output [31:0] dtlb_pa,
  output        dtlb_fault,
  output [3:0]  dtlb_fault_cause,
  output        dtlb_hit_o,

  // PTW physical memory read interface (routed through DCache for PTE coherency)
  output        ptw_mem_req,
  output [31:0] ptw_mem_addr,
  input         ptw_mem_valid,
  input  [31:0] ptw_mem_rdata,
  input         ptw_mem_err,

  // Performance event pulses
  output        perf_itlb_miss,
  output        perf_dtlb_miss
);
  localparam [1:0] PRIV_U = 2'd0;
  localparam [1:0] PRIV_M = 2'd3;

  localparam [3:0] EXC_INST_ACCESS      = 4'd1;
  localparam [3:0] EXC_LOAD_ACCESS      = 4'd5;
  localparam [3:0] EXC_STORE_ACCESS     = 4'd7;
  localparam [3:0] EXC_INST_PAGE_FAULT  = 4'd12;
  localparam [3:0] EXC_LOAD_PAGE_FAULT  = 4'd13;
  localparam [3:0] EXC_STORE_PAGE_FAULT = 4'd15;

  wire        satp_mode = csr_satp[31];
  wire [8:0]  satp_asid = csr_satp[30:22];
  wire [21:0] satp_ppn  = csr_satp[21:0];

  wire [1:0] i_eff_priv = csr_priv;
  wire [1:0] mpp_norm   = (csr_mstatus_mpp == 2'd2) ? PRIV_U : csr_mstatus_mpp;
  wire [1:0] d_eff_priv = ((csr_priv == PRIV_M) && csr_mstatus_mprv) ? mpp_norm : csr_priv;

  wire i_trans_en = satp_mode && (i_eff_priv != PRIV_M);
  wire d_trans_en = satp_mode && (d_eff_priv != PRIV_M);

  // =========================================================================
  // 1. 16-entry Fully-Associative I-TLB & D-TLB Arrays
  // =========================================================================
  reg [TLB_ENTRIES-1:0] itlb_valid_r;
  reg [19:0] itlb_vpn_r      [0:TLB_ENTRIES-1];
  reg [19:0] itlb_ppn_r      [0:TLB_ENTRIES-1]; // Validated 32-bit PA PPN (ppn[21:20] == 0)
  reg [8:0]  itlb_asid_r     [0:TLB_ENTRIES-1];
  reg [21:0] itlb_root_ppn_r [0:TLB_ENTRIES-1];
  reg [TLB_ENTRIES-1:0] itlb_super_r;
  reg [TLB_ENTRIES-1:0] itlb_g_r;
  reg [TLB_ENTRIES-1:0] itlb_u_r;
  reg [TLB_ENTRIES-1:0] itlb_x_r;
  reg [TLB_ENTRIES-1:0] itlb_a_r;
  reg [3:0]  itlb_rep_r;

  reg [TLB_ENTRIES-1:0] dtlb_valid_r;
  reg [19:0] dtlb_vpn_r      [0:TLB_ENTRIES-1];
  reg [19:0] dtlb_ppn_r      [0:TLB_ENTRIES-1];
  reg [8:0]  dtlb_asid_r     [0:TLB_ENTRIES-1];
  reg [21:0] dtlb_root_ppn_r [0:TLB_ENTRIES-1];
  reg [TLB_ENTRIES-1:0] dtlb_super_r;
  reg [TLB_ENTRIES-1:0] dtlb_g_r;
  reg [TLB_ENTRIES-1:0] dtlb_u_r;
  reg [TLB_ENTRIES-1:0] dtlb_r_r;
  reg [TLB_ENTRIES-1:0] dtlb_w_r;
  reg [TLB_ENTRIES-1:0] dtlb_x_r;
  reg [TLB_ENTRIES-1:0] dtlb_a_r;
  reg [TLB_ENTRIES-1:0] dtlb_d_r;
  reg [3:0]  dtlb_rep_r;

  // =========================================================================
  // 2. Combinational I-TLB & D-TLB Lookup
  // =========================================================================
  reg        itlb_tag_hit;
  reg [3:0]  itlb_hit_idx;
  reg        itlb_perm_ok;
  reg [31:2] itlb_hit_pa_w;

  reg        dtlb_tag_hit;
  reg [3:0]  dtlb_hit_idx;
  reg        dtlb_perm_ok;
  reg [31:0] dtlb_hit_pa;

  integer ti;
  always @(*) begin
    itlb_tag_hit  = 1'b0;
    itlb_hit_idx  = 4'd0;
    itlb_perm_ok  = 1'b0;
    itlb_hit_pa_w = itlb_va[31:2];

    for (ti = 0; ti < TLB_ENTRIES; ti = ti + 1) begin
      if (itlb_valid_r[ti] &&
          (itlb_super_r[ti] ? (itlb_vpn_r[ti][19:10] == itlb_va[31:22])
                            : (itlb_vpn_r[ti] == itlb_va[31:12])) &&
          (itlb_g_r[ti] || ((itlb_asid_r[ti] == satp_asid) && (itlb_root_ppn_r[ti] == satp_ppn)))) begin
        itlb_tag_hit  = 1'b1;
        itlb_hit_idx  = ti[3:0];
        itlb_hit_pa_w = itlb_super_r[ti] ? {itlb_ppn_r[ti][19:10], itlb_va[21:2]}
                                         : {itlb_ppn_r[ti],        itlb_va[11:2]};
        itlb_perm_ok  = itlb_x_r[ti] && itlb_a_r[ti] &&
                        ((i_eff_priv == PRIV_U) ? itlb_u_r[ti] : !itlb_u_r[ti]);
      end
    end

    dtlb_tag_hit = 1'b0;
    dtlb_hit_idx = 4'd0;
    dtlb_perm_ok = 1'b0;
    dtlb_hit_pa  = dtlb_va;

    for (ti = 0; ti < TLB_ENTRIES; ti = ti + 1) begin
      if (dtlb_valid_r[ti] &&
          (dtlb_super_r[ti] ? (dtlb_vpn_r[ti][19:10] == dtlb_va[31:22])
                            : (dtlb_vpn_r[ti] == dtlb_va[31:12])) &&
          (dtlb_g_r[ti] || ((dtlb_asid_r[ti] == satp_asid) && (dtlb_root_ppn_r[ti] == satp_ppn)))) begin
        dtlb_tag_hit = 1'b1;
        dtlb_hit_idx = ti[3:0];
        dtlb_hit_pa  = dtlb_super_r[ti] ? {dtlb_ppn_r[ti][19:10], dtlb_va[21:0]}
                                        : {dtlb_ppn_r[ti],        dtlb_va[11:0]};
        dtlb_perm_ok = dtlb_a_r[ti] &&
                       ((d_eff_priv == PRIV_U) ? dtlb_u_r[ti]
                                               : (!dtlb_u_r[ti] || csr_mstatus_sum)) &&
                       (dtlb_is_store ? (dtlb_w_r[ti] && dtlb_d_r[ti])
                                      : (dtlb_r_r[ti] || (csr_mstatus_mxr && dtlb_x_r[ti])));
      end
    end
  end

  wire itlb_fast_hit = itlb_req && i_trans_en && itlb_tag_hit && itlb_perm_ok;
  wire dtlb_fast_hit = dtlb_req && d_trans_en && dtlb_tag_hit && dtlb_perm_ok;

  // =========================================================================
  // 3. Hardware 2-Level Sv32 Page Table Walker (PTW)
  // =========================================================================
  localparam [2:0] PTW_IDLE       = 3'd0;
  localparam [2:0] PTW_L1_REQ     = 3'd1;
  localparam [2:0] PTW_L0_REQ     = 3'd2;
  localparam [2:0] PTW_DONE_FAULT = 3'd3;

  reg [2:0]  ptw_state_r;
  reg        ptw_is_d_r;
  reg        ptw_is_store_r;
  reg [1:0]  ptw_priv_r;
  reg [31:0] ptw_va_r;
  reg [21:0] ptw_root_ppn_r;
  reg [8:0]  ptw_asid_r;
  reg [33:0] ptw_pte_pa_r;
  reg        ptw_l1_g_r;
  reg [3:0]  ptw_fault_cause_r;
  reg        ptw_aborted_r;

  wire d_needs_ptw = dtlb_req && d_trans_en && !dtlb_fast_hit;
  wire i_needs_ptw = itlb_req && i_trans_en && !itlb_fast_hit && !itlb_cancel;

  wire [3:0] ptw_acc_cause = ptw_is_d_r ? (ptw_is_store_r ? EXC_STORE_ACCESS : EXC_LOAD_ACCESS)
                                        : EXC_INST_ACCESS;
  wire [3:0] ptw_pf_cause  = ptw_is_d_r ? (ptw_is_store_r ? EXC_STORE_PAGE_FAULT : EXC_LOAD_PAGE_FAULT)
                                        : EXC_INST_PAGE_FAULT;

  // Decode PTE returned by memory (bits [9:8] are architecturally ignored RSW)
  /* verilator lint_off UNUSEDSIGNAL */
  wire [1:0]  pte_rsw = ptw_mem_rdata[9:8];
  /* verilator lint_on UNUSEDSIGNAL */
  wire        pte_v   = ptw_mem_rdata[0];
  wire        pte_r   = ptw_mem_rdata[1];
  wire        pte_w   = ptw_mem_rdata[2];
  wire        pte_x   = ptw_mem_rdata[3];
  wire        pte_u   = ptw_mem_rdata[4];
  wire        pte_g   = ptw_mem_rdata[5];
  wire        pte_a   = ptw_mem_rdata[6];
  wire        pte_d   = ptw_mem_rdata[7];
  wire [21:0] pte_ppn = ptw_mem_rdata[31:10];

  wire pte_invalid = !pte_v || (!pte_r && pte_w);
  wire pte_is_leaf = pte_r || pte_x;

  wire pte_priv_ok = (ptw_priv_r == PRIV_U) ? pte_u
                                            : (!pte_u || (ptw_is_d_r && csr_mstatus_sum));
  wire pte_acc_ok  = ptw_is_d_r ? (ptw_is_store_r ? (pte_w && pte_d)
                                                  : (pte_r || (csr_mstatus_mxr && pte_x)))
                                : pte_x;
  wire pte_leaf_perm_ok = pte_priv_ok && pte_acc_ok && pte_a;

  // 34-bit physical address high bits check (PA must fit in 32-bit bus)
  wire pte_pa_oob_l1 = (ptw_pte_pa_r[33:32] != 2'b00);
  wire leaf_pa_oob   = (pte_ppn[21:20] != 2'b00);

  // PTW memory request is active when in L1/L0 and PTE PA is within 32-bit range
  assign ptw_mem_req  = ((ptw_state_r == PTW_L1_REQ) || (ptw_state_r == PTW_L0_REQ)) && !pte_pa_oob_l1;
  assign ptw_mem_addr = ptw_pte_pa_r[31:0];

  // Fault match outputs
  wire ptw_i_fault_ready = (ptw_state_r == PTW_DONE_FAULT) && !ptw_is_d_r &&
                           itlb_req && (ptw_va_r == itlb_va) && !itlb_cancel;
  wire ptw_d_fault_ready = (ptw_state_r == PTW_DONE_FAULT) && ptw_is_d_r &&
                           dtlb_req && (ptw_va_r == dtlb_va);

  // Final I-side outputs
  assign itlb_ready       = !i_trans_en || itlb_fast_hit || ptw_i_fault_ready;
  assign itlb_pa_w        = i_trans_en ? itlb_hit_pa_w : itlb_va[31:2];
  assign itlb_fault       = i_trans_en && ptw_i_fault_ready;
  assign itlb_fault_cause = ptw_fault_cause_r;
  assign itlb_hit_o       = itlb_fast_hit;

  // Final D-side outputs
  assign dtlb_ready       = !d_trans_en || dtlb_fast_hit || ptw_d_fault_ready;
  assign dtlb_pa          = d_trans_en ? dtlb_hit_pa : dtlb_va;
  assign dtlb_fault       = d_trans_en && ptw_d_fault_ready;
  assign dtlb_fault_cause = ptw_fault_cause_r;
  assign dtlb_hit_o       = dtlb_fast_hit;

  // Performance miss pulses (on PTW launch)
  assign perf_dtlb_miss = (ptw_state_r == PTW_IDLE) && !tlb_flush && d_needs_ptw;
  assign perf_itlb_miss = (ptw_state_r == PTW_IDLE) && !tlb_flush && !d_needs_ptw && i_needs_ptw;

  integer ki;
  always @(posedge clock) begin
    if (reset) begin
      itlb_valid_r      <= {TLB_ENTRIES{1'b0}};
      dtlb_valid_r      <= {TLB_ENTRIES{1'b0}};
      itlb_rep_r        <= 4'd0;
      dtlb_rep_r        <= 4'd0;
      ptw_state_r       <= PTW_IDLE;
      ptw_is_d_r        <= 1'b0;
      ptw_is_store_r    <= 1'b0;
      ptw_priv_r        <= PRIV_M;
      ptw_va_r          <= 32'd0;
      ptw_root_ppn_r    <= 22'd0;
      ptw_asid_r        <= 9'd0;
      ptw_pte_pa_r      <= 34'd0;
      ptw_l1_g_r        <= 1'b0;
      ptw_fault_cause_r <= 4'd0;
      ptw_aborted_r     <= 1'b0;
      for (ki = 0; ki < TLB_ENTRIES; ki = ki + 1) begin
        itlb_vpn_r[ki]      <= 20'd0;
        itlb_ppn_r[ki]      <= 20'd0;
        itlb_asid_r[ki]     <= 9'd0;
        itlb_root_ppn_r[ki] <= 22'd0;
        itlb_super_r[ki]    <= 1'b0;
        itlb_g_r[ki]        <= 1'b0;
        itlb_u_r[ki]        <= 1'b0;
        itlb_x_r[ki]        <= 1'b0;
        itlb_a_r[ki]        <= 1'b0;

        dtlb_vpn_r[ki]      <= 20'd0;
        dtlb_ppn_r[ki]      <= 20'd0;
        dtlb_asid_r[ki]     <= 9'd0;
        dtlb_root_ppn_r[ki] <= 22'd0;
        dtlb_super_r[ki]    <= 1'b0;
        dtlb_g_r[ki]        <= 1'b0;
        dtlb_u_r[ki]        <= 1'b0;
        dtlb_r_r[ki]        <= 1'b0;
        dtlb_w_r[ki]        <= 1'b0;
        dtlb_x_r[ki]        <= 1'b0;
        dtlb_a_r[ki]        <= 1'b0;
        dtlb_d_r[ki]        <= 1'b0;
      end
    end else begin
      if (tlb_flush) begin
        itlb_valid_r <= {TLB_ENTRIES{1'b0}};
        dtlb_valid_r <= {TLB_ENTRIES{1'b0}};
      end

      case (ptw_state_r)
        PTW_IDLE: begin
          ptw_aborted_r <= 1'b0;
          ptw_l1_g_r    <= 1'b0;
          if (!tlb_flush) begin
            if (d_needs_ptw) begin
              // Invalidate stale permission-mismatched entry if tag matched
              if (dtlb_tag_hit) begin
                dtlb_valid_r[dtlb_hit_idx] <= 1'b0;
              end
              ptw_is_d_r     <= 1'b1;
              ptw_is_store_r <= dtlb_is_store;
              ptw_priv_r     <= d_eff_priv;
              ptw_va_r       <= dtlb_va;
              ptw_root_ppn_r <= satp_ppn;
              ptw_asid_r     <= satp_asid;
              ptw_pte_pa_r   <= {satp_ppn, dtlb_va[31:22], 2'b00};
              ptw_state_r    <= PTW_L1_REQ;
            end else if (i_needs_ptw) begin
              if (itlb_tag_hit) begin
                itlb_valid_r[itlb_hit_idx] <= 1'b0;
              end
              ptw_is_d_r     <= 1'b0;
              ptw_is_store_r <= 1'b0;
              ptw_priv_r     <= i_eff_priv;
              ptw_va_r       <= itlb_va;
              ptw_root_ppn_r <= satp_ppn;
              ptw_asid_r     <= satp_asid;
              ptw_pte_pa_r   <= {satp_ppn, itlb_va[31:22], 2'b00};
              ptw_state_r    <= PTW_L1_REQ;
            end
          end
        end

        PTW_L1_REQ: begin
          if (!ptw_is_d_r && (itlb_cancel || tlb_flush)) begin
            ptw_aborted_r <= 1'b1;
          end
          if (pte_pa_oob_l1) begin
            if (ptw_aborted_r || (!ptw_is_d_r && (itlb_cancel || tlb_flush))) begin
              ptw_state_r <= PTW_IDLE;
            end else begin
              ptw_fault_cause_r <= ptw_acc_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end
          end else if (ptw_mem_valid) begin
            if (ptw_aborted_r || (!ptw_is_d_r && (itlb_cancel || tlb_flush))) begin
              ptw_state_r <= PTW_IDLE;
            end else if (ptw_mem_err) begin
              ptw_fault_cause_r <= ptw_acc_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end else if (pte_invalid) begin
              ptw_fault_cause_r <= ptw_pf_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end else if (pte_is_leaf) begin
              // Level-1 4 MiB superpage leaf
              if ((pte_ppn[9:0] != 10'd0) || !pte_leaf_perm_ok) begin
                ptw_fault_cause_r <= ptw_pf_cause;
                ptw_state_r       <= PTW_DONE_FAULT;
              end else if (leaf_pa_oob) begin
                ptw_fault_cause_r <= ptw_acc_cause;
                ptw_state_r       <= PTW_DONE_FAULT;
              end else begin
                if (ptw_is_d_r) begin
                  dtlb_valid_r[dtlb_rep_r]    <= 1'b1;
                  dtlb_vpn_r[dtlb_rep_r]      <= ptw_va_r[31:12];
                  dtlb_ppn_r[dtlb_rep_r]      <= pte_ppn[19:0];
                  dtlb_asid_r[dtlb_rep_r]     <= ptw_asid_r;
                  dtlb_root_ppn_r[dtlb_rep_r] <= ptw_root_ppn_r;
                  dtlb_super_r[dtlb_rep_r]    <= 1'b1;
                  dtlb_g_r[dtlb_rep_r]        <= pte_g;
                  dtlb_u_r[dtlb_rep_r]        <= pte_u;
                  dtlb_r_r[dtlb_rep_r]        <= pte_r;
                  dtlb_w_r[dtlb_rep_r]        <= pte_w;
                  dtlb_x_r[dtlb_rep_r]        <= pte_x;
                  dtlb_a_r[dtlb_rep_r]        <= pte_a;
                  dtlb_d_r[dtlb_rep_r]        <= pte_d;
                  dtlb_rep_r                  <= dtlb_rep_r + 4'd1;
                end else begin
                  itlb_valid_r[itlb_rep_r]    <= 1'b1;
                  itlb_vpn_r[itlb_rep_r]      <= ptw_va_r[31:12];
                  itlb_ppn_r[itlb_rep_r]      <= pte_ppn[19:0];
                  itlb_asid_r[itlb_rep_r]     <= ptw_asid_r;
                  itlb_root_ppn_r[itlb_rep_r] <= ptw_root_ppn_r;
                  itlb_super_r[itlb_rep_r]    <= 1'b1;
                  itlb_g_r[itlb_rep_r]        <= pte_g;
                  itlb_u_r[itlb_rep_r]        <= pte_u;
                  itlb_x_r[itlb_rep_r]        <= pte_x;
                  itlb_a_r[itlb_rep_r]        <= pte_a;
                  itlb_rep_r                  <= itlb_rep_r + 4'd1;
                end
                ptw_state_r <= PTW_IDLE;
              end
            end else if (pte_u || pte_a || pte_d) begin
              // Sv32 §4.3.1: D, A, U bits are reserved on non-leaf PTEs -> page fault
              ptw_fault_cause_r <= ptw_pf_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end else begin
              // Non-leaf pointer -> descend to Level 0, propagating L1 Global bit
              ptw_l1_g_r   <= pte_g;
              ptw_pte_pa_r <= {pte_ppn, ptw_va_r[21:12], 2'b00};
              ptw_state_r  <= PTW_L0_REQ;
            end
          end
        end

        PTW_L0_REQ: begin
          if (!ptw_is_d_r && (itlb_cancel || tlb_flush)) begin
            ptw_aborted_r <= 1'b1;
          end
          if (pte_pa_oob_l1) begin
            if (ptw_aborted_r || (!ptw_is_d_r && (itlb_cancel || tlb_flush))) begin
              ptw_state_r <= PTW_IDLE;
            end else begin
              ptw_fault_cause_r <= ptw_acc_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end
          end else if (ptw_mem_valid) begin
            if (ptw_aborted_r || (!ptw_is_d_r && (itlb_cancel || tlb_flush))) begin
              ptw_state_r <= PTW_IDLE;
            end else if (ptw_mem_err) begin
              ptw_fault_cause_r <= ptw_acc_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end else if (pte_invalid || !pte_is_leaf || !pte_leaf_perm_ok) begin
              ptw_fault_cause_r <= ptw_pf_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end else if (leaf_pa_oob) begin
              ptw_fault_cause_r <= ptw_acc_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end else begin
              if (ptw_is_d_r) begin
                dtlb_valid_r[dtlb_rep_r]    <= 1'b1;
                dtlb_vpn_r[dtlb_rep_r]      <= ptw_va_r[31:12];
                dtlb_ppn_r[dtlb_rep_r]      <= pte_ppn[19:0];
                dtlb_asid_r[dtlb_rep_r]     <= ptw_asid_r;
                dtlb_root_ppn_r[dtlb_rep_r] <= ptw_root_ppn_r;
                dtlb_super_r[dtlb_rep_r]    <= 1'b0;
                dtlb_g_r[dtlb_rep_r]        <= ptw_l1_g_r | pte_g;
                dtlb_u_r[dtlb_rep_r]        <= pte_u;
                dtlb_r_r[dtlb_rep_r]        <= pte_r;
                dtlb_w_r[dtlb_rep_r]        <= pte_w;
                dtlb_x_r[dtlb_rep_r]        <= pte_x;
                dtlb_a_r[dtlb_rep_r]        <= pte_a;
                dtlb_d_r[dtlb_rep_r]        <= pte_d;
                dtlb_rep_r                  <= dtlb_rep_r + 4'd1;
              end else begin
                itlb_valid_r[itlb_rep_r]    <= 1'b1;
                itlb_vpn_r[itlb_rep_r]      <= ptw_va_r[31:12];
                itlb_ppn_r[itlb_rep_r]      <= pte_ppn[19:0];
                itlb_asid_r[itlb_rep_r]     <= ptw_asid_r;
                itlb_root_ppn_r[itlb_rep_r] <= ptw_root_ppn_r;
                itlb_super_r[itlb_rep_r]    <= 1'b0;
                itlb_g_r[itlb_rep_r]        <= ptw_l1_g_r | pte_g;
                itlb_u_r[itlb_rep_r]        <= pte_u;
                itlb_x_r[itlb_rep_r]        <= pte_x;
                itlb_a_r[itlb_rep_r]        <= pte_a;
                itlb_rep_r                  <= itlb_rep_r + 4'd1;
              end
              ptw_state_r <= PTW_IDLE;
            end
          end
        end

        PTW_DONE_FAULT: begin
          if (ptw_is_d_r) begin
            if (dtlb_fault_ack || !dtlb_req || (dtlb_va != ptw_va_r) || tlb_flush) begin
              ptw_state_r <= PTW_IDLE;
            end
          end else begin
            if (itlb_fault_ack || itlb_cancel || !itlb_req || (itlb_va != ptw_va_r) || tlb_flush) begin
              ptw_state_r <= PTW_IDLE;
            end
          end
        end

        default: ptw_state_r <= PTW_IDLE;
      endcase
    end
  end
endmodule
