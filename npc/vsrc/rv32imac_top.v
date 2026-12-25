// Top-level synthesizable RV32IMAC + Sv32 Linux SoC Processor
// Integrates:
// - rv32imac_core       (5-stage pipelined RV32IMAC + M/S/U + BTB/BHT/RAS + rv32e_muldiv)
// - rv32imac_mmu        (16-entry I-TLB + 16-entry D-TLB + 2-level Sv32 PTW)
// - rv32imac_plic_clint (on-chip CLINT @ 0x0200_0000 + 32-source PLIC @ 0x0C00_0000)
// - 4 KiB 2-way ICache  (128 sets x 2 ways x 16B line, 1-cycle hit)
// - 4 KiB 2-way WB-DCache (128 sets x 2 ways x 16B line, 1-cycle hit, PTW-coherent, fence.i flush)
// - Standard AXI4 Master interface for external DRAM + NS16550A UART + SiFive Test Finisher
module rv32imac_top #(
  parameter integer CLINT_DIV = 8
) (
  input         clock,
  input         reset,

  // External IRQ lines into on-chip PLIC (bit 10 = NS16550A UART)
  input  [31:1] io_ext_irq,

  // AXI4 Master Read Address Channel
  output reg        io_master_arvalid,
  input             io_master_arready,
  output reg [31:0] io_master_araddr,
  output     [3:0]  io_master_arid,
  output reg [7:0]  io_master_arlen,
  output reg [2:0]  io_master_arsize,
  output reg [1:0]  io_master_arburst,

  // AXI4 Master Read Data Channel
  input             io_master_rvalid,
  output            io_master_rready,
  input      [1:0]  io_master_rresp,
  input      [31:0] io_master_rdata,
  input             io_master_rlast,
  input      [3:0]  io_master_rid,

  // AXI4 Master Write Address Channel
  output reg        io_master_awvalid,
  input             io_master_awready,
  output reg [31:0] io_master_awaddr,
  output     [3:0]  io_master_awid,
  output reg [7:0]  io_master_awlen,
  output reg [2:0]  io_master_awsize,
  output reg [1:0]  io_master_awburst,

  // AXI4 Master Write Data Channel
  output reg        io_master_wvalid,
  input             io_master_wready,
  output reg [31:0] io_master_wdata,
  output reg [3:0]  io_master_wstrb,
  output reg        io_master_wlast,

  // AXI4 Master Write Response Channel
  input             io_master_bvalid,
  output            io_master_bready,
  input      [1:0]  io_master_bresp,
  input      [3:0]  io_master_bid,

  // Commit / DiffTest / Perf debug outputs
  output        dbg_commit_valid,
  output [31:0] dbg_commit_pc,
  output [31:0] dbg_commit_next_pc,
  output [31:0] dbg_commit_inst,
  output        dbg_commit_trapped,
  output [31:0] dbg_commit_trap_cause,
  output        dbg_commit_skip_diff,
  output        dbg_commit_sync_rd_diff,

  output        dbg_commit_intr_valid,
  output [31:0] dbg_commit_intr_cause,
  output [31:0] dbg_commit_intr_pc,
  output [31:0] dbg_commit_intr_target,

  output        dbg_commit_store_valid,
  output [31:0] dbg_commit_store_paddr,
  output [31:0] dbg_commit_store_wdata,

  output [1:0]    dbg_priv,
  output [31:0]   dbg_satp,
  output [1023:0] dbg_gpr_flat,

  // Perf counters (64-bit hardware counters inside top)
  output reg [63:0] perf_cycles,
  output reg [63:0] perf_insts,
  output reg [63:0] perf_itlb_hits,
  output reg [63:0] perf_itlb_misses,
  output reg [63:0] perf_dtlb_hits,
  output reg [63:0] perf_dtlb_misses,
  output reg [63:0] perf_icache_hits,
  output reg [63:0] perf_icache_misses,
  output reg [63:0] perf_dcache_hits,
  output reg [63:0] perf_dcache_misses,
  output reg [63:0] perf_br_total,
  output reg [63:0] perf_br_mispred,
  output reg [63:0] perf_irq_count
);
  // Suppress unused AXI ID inputs
  /* verilator lint_off UNUSEDSIGNAL */
  wire [3:0] _unused_rid = io_master_rid;
  wire [3:0] _unused_bid = io_master_bid;
  /* verilator lint_on UNUSEDSIGNAL */

  assign io_master_arid = 4'd0;
  assign io_master_awid = 4'd0;

  // =========================================================================
  // Address Map Helpers
  // =========================================================================
  // RAM:      0x8000_0000 .. 0x87FF_FFFF (128 MiB, cacheable)
  // CLINT:    0x0200_0000 .. 0x0200_FFFF (64 KiB, on-chip)
  // PLIC:     0x0C00_0000 .. 0x0C3F_FFFF (4 MiB, on-chip)
  // Finisher: 0x0010_0000 .. 0x0010_0FFF (4 KiB, external AXI4)
  // UART:     0x1000_0000 .. 0x1000_00FF (256 B, external AXI4)
  function is_ram_hi;
    input [4:0] pa_hi;
    begin
      is_ram_hi = (pa_hi == 5'b1000_0);
    end
  endfunction

  function is_clint_hi;
    input [15:0] pa_hi;
    begin
      is_clint_hi = (pa_hi == 16'h0200);
    end
  endfunction

  function is_plic_hi;
    input [9:0] pa_hi;
    begin
      is_plic_hi = (pa_hi == 10'b0000_1100_00);
    end
  endfunction

  function is_valid_hi;
    input [23:0] pa_hi;
    begin
      is_valid_hi = is_ram_hi(pa_hi[23:19]) || is_clint_hi(pa_hi[23:8]) || is_plic_hi(pa_hi[23:14]) ||
                    (pa_hi[23:4] == 20'h00100) || (pa_hi == 24'h100000);
    end
  endfunction

  // =========================================================================
  // Core <-> MMU <-> CLINT/PLIC Interconnect Wires
  // =========================================================================
  wire [31:0] csr_satp;
  wire [1:0]  csr_priv;
  wire        csr_mstatus_mprv;
  wire [1:0]  csr_mstatus_mpp;
  wire        csr_mstatus_sum;
  wire        csr_mstatus_mxr;
  wire        tlb_flush;

  wire        itlb_req;
  wire [31:0] itlb_va;
  wire        itlb_cancel;
  wire        itlb_fault_ack;
  wire        itlb_ready;
  wire [31:2] itlb_pa_w;
  wire        itlb_fault;
  wire [3:0]  itlb_fault_cause;
  wire        itlb_hit;

  wire        dtlb_req;
  wire        dtlb_is_store;
  wire [31:0] dtlb_va;
  wire        dtlb_fault_ack;
  wire        dtlb_ready;
  wire [31:0] dtlb_pa;
  wire        dtlb_fault;
  wire [3:0]  dtlb_fault_cause;
  wire        dtlb_hit;

  wire        ptw_mem_req;
  wire [31:0] ptw_mem_addr;
  wire        ptw_mem_valid;
  wire [31:0] ptw_mem_rdata;
  wire        ptw_mem_err;

  wire        ic_req;
  wire [31:2] ic_paddr_w;
  wire        ic_cancel;
  reg         ic_valid;
  reg  [31:0] ic_rdata;
  reg         ic_err;

  wire        core_dc_req;
  wire        core_dc_we;
  wire [31:0] core_dc_paddr;
  wire [31:0] core_dc_wdata;
  wire [3:0]  core_dc_wstrb;
  wire [1:0]  core_dc_size;
  wire        core_dc_valid;
  wire [31:0] core_dc_rdata;
  wire        core_dc_err;
  wire        core_dc_paddr_ok = is_valid_hi(core_dc_paddr[31:8]);

  wire        fencei_req;
  wire        fencei_done;

  wire        hw_msip;
  wire        hw_mtip;
  wire        hw_meip;
  wire        hw_seip;
  wire [63:0] clint_mtime;

  wire        p_itlb_hit, p_itlb_miss;
  wire        p_dtlb_hit, p_dtlb_miss;
  wire        p_br_total, p_br_mispred, p_irq;

  // =========================================================================
  // Instantiate Core, MMU, and On-Chip CLINT/PLIC
  // =========================================================================
  rv32imac_core u_core (
    .clock                    (clock),
    .reset                    (reset),
    .csr_satp_o               (csr_satp),
    .csr_priv_o               (csr_priv),
    .csr_mstatus_mprv_o       (csr_mstatus_mprv),
    .csr_mstatus_mpp_o        (csr_mstatus_mpp),
    .csr_mstatus_sum_o        (csr_mstatus_sum),
    .csr_mstatus_mxr_o        (csr_mstatus_mxr),
    .tlb_flush_o              (tlb_flush),
    .itlb_req_o               (itlb_req),
    .itlb_va_o                (itlb_va),
    .itlb_cancel_o            (itlb_cancel),
    .itlb_fault_ack_o         (itlb_fault_ack),
    .itlb_ready_i             (itlb_ready),
    .itlb_pa_w_i              (itlb_pa_w),
    .itlb_fault_i             (itlb_fault),
    .itlb_fault_cause_i       (itlb_fault_cause),
    .itlb_hit_i               (itlb_hit),
    .dtlb_req_o               (dtlb_req),
    .dtlb_is_store_o          (dtlb_is_store),
    .dtlb_va_o                (dtlb_va),
    .dtlb_fault_ack_o         (dtlb_fault_ack),
    .dtlb_ready_i             (dtlb_ready),
    .dtlb_pa_i                (dtlb_pa),
    .dtlb_fault_i             (dtlb_fault),
    .dtlb_fault_cause_i       (dtlb_fault_cause),
    .dtlb_hit_i               (dtlb_hit),
    .ic_req_o                 (ic_req),
    .ic_paddr_w_o             (ic_paddr_w),
    .ic_cancel_o              (ic_cancel),
    .ic_valid_i               (ic_valid),
    .ic_rdata_i               (ic_rdata),
    .ic_err_i                 (ic_err),
    .dc_req_o                 (core_dc_req),
    .dc_we_o                  (core_dc_we),
    .dc_paddr_o               (core_dc_paddr),
    .dc_wdata_o               (core_dc_wdata),
    .dc_wstrb_o               (core_dc_wstrb),
    .dc_size_o                (core_dc_size),
    .dc_valid_i               (core_dc_valid),
    .dc_rdata_i               (core_dc_rdata),
    .dc_err_i                 (core_dc_err),
    .dc_paddr_ok_i            (core_dc_paddr_ok),
    .fencei_req_o             (fencei_req),
    .fencei_done_i            (fencei_done),
    .hw_msip_i                (hw_msip),
    .hw_mtip_i                (hw_mtip),
    .hw_meip_i                (hw_meip),
    .hw_seip_i                (hw_seip),
    .clint_mtime_i            (clint_mtime),
    .dbg_commit_valid_o       (dbg_commit_valid),
    .dbg_commit_pc_o          (dbg_commit_pc),
    .dbg_commit_next_pc_o     (dbg_commit_next_pc),
    .dbg_commit_inst_o        (dbg_commit_inst),
    .dbg_commit_trapped_o     (dbg_commit_trapped),
    .dbg_commit_trap_cause_o  (dbg_commit_trap_cause),
    .dbg_commit_skip_diff_o   (dbg_commit_skip_diff),
    .dbg_commit_sync_rd_diff_o(dbg_commit_sync_rd_diff),
    .dbg_commit_intr_valid_o  (dbg_commit_intr_valid),
    .dbg_commit_intr_cause_o  (dbg_commit_intr_cause),
    .dbg_commit_intr_pc_o     (dbg_commit_intr_pc),
    .dbg_commit_intr_target_o (dbg_commit_intr_target),
    .dbg_commit_store_valid_o (dbg_commit_store_valid),
    .dbg_commit_store_paddr_o (dbg_commit_store_paddr),
    .dbg_commit_store_wdata_o (dbg_commit_store_wdata),
    .dbg_priv_o               (dbg_priv),
    .dbg_satp_o               (dbg_satp),
    .dbg_gpr_flat_o           (dbg_gpr_flat),
    .perf_itlb_hit_o          (p_itlb_hit),
    .perf_dtlb_hit_o          (p_dtlb_hit),
    .perf_br_total_o          (p_br_total),
    .perf_br_mispred_o        (p_br_mispred),
    .perf_irq_o               (p_irq)
  );

  rv32imac_mmu #(.TLB_ENTRIES(16)) u_mmu (
    .clock            (clock),
    .reset            (reset),
    .csr_satp         (csr_satp),
    .csr_priv         (csr_priv),
    .csr_mstatus_mprv (csr_mstatus_mprv),
    .csr_mstatus_mpp  (csr_mstatus_mpp),
    .csr_mstatus_sum  (csr_mstatus_sum),
    .csr_mstatus_mxr  (csr_mstatus_mxr),
    .tlb_flush        (tlb_flush),
    .itlb_req         (itlb_req),
    .itlb_va          (itlb_va),
    .itlb_cancel      (itlb_cancel),
    .itlb_fault_ack   (itlb_fault_ack),
    .itlb_ready       (itlb_ready),
    .itlb_pa_w        (itlb_pa_w),
    .itlb_fault       (itlb_fault),
    .itlb_fault_cause (itlb_fault_cause),
    .itlb_hit_o       (itlb_hit),
    .dtlb_req         (dtlb_req),
    .dtlb_is_store    (dtlb_is_store),
    .dtlb_va          (dtlb_va),
    .dtlb_fault_ack   (dtlb_fault_ack),
    .dtlb_ready       (dtlb_ready),
    .dtlb_pa          (dtlb_pa),
    .dtlb_fault       (dtlb_fault),
    .dtlb_fault_cause (dtlb_fault_cause),
    .dtlb_hit_o       (dtlb_hit),
    .ptw_mem_req      (ptw_mem_req),
    .ptw_mem_addr     (ptw_mem_addr),
    .ptw_mem_valid    (ptw_mem_valid),
    .ptw_mem_rdata    (ptw_mem_rdata),
    .ptw_mem_err      (ptw_mem_err),
    .perf_itlb_miss   (p_itlb_miss),
    .perf_dtlb_miss   (p_dtlb_miss)
  );

  // On-chip CLINT & PLIC
  wire        onchip_clint_req;
  wire        onchip_plic_req;
  wire        onchip_we;
  wire [21:2] onchip_addr_w;
  wire [31:0] onchip_wdata;
  wire [31:0] onchip_rdata;

  rv32imac_plic_clint #(.CLINT_DIV(CLINT_DIV)) u_plic_clint (
    .clock     (clock),
    .reset     (reset),
    .clint_req (onchip_clint_req),
    .plic_req  (onchip_plic_req),
    .we        (onchip_we),
    .addr_w    (onchip_addr_w),
    .wdata     (onchip_wdata),
    .rdata     (onchip_rdata),
    .ext_irq   (io_ext_irq),
    .msip_o    (hw_msip),
    .mtip_o    (hw_mtip),
    .meip_o    (hw_meip),
    .seip_o    (hw_seip),
    .mtime_o   (clint_mtime)
  );

  // =========================================================================
  // 4 KiB 2-Way Set-Associative ICache (128 sets x 2 ways x 4 words = 4096 B)
  // =========================================================================
  reg [31:0]  ic_data0 [0:511];
  reg [31:0]  ic_data1 [0:511];
  reg [20:0]  ic_tag0  [0:127];
  reg [20:0]  ic_tag1  [0:127];
  reg [127:0] ic_val0_r;
  reg [127:0] ic_val1_r;
  reg [127:0] ic_lru_r;

  localparam [2:0] IC_IDLE    = 3'd0;
  localparam [2:0] IC_AR      = 3'd1;
  localparam [2:0] IC_R       = 3'd2;

  reg [2:0]  ic_state_r;
  reg [31:0] ic_req_pa_r;
  reg        ic_req_cached_r;
  reg        ic_vic_way_r;
  reg [1:0]  ic_beat_r;
  reg [31:0] ic_saved_word_r;
  reg        ic_err_acc_r;
  reg        ic_aborted_r;

  wire [6:0]  ic_set      = ic_paddr_w[10:4];
  wire [20:0] ic_tag      = ic_paddr_w[31:11];
  wire [1:0]  ic_woff     = ic_paddr_w[3:2];
  wire        ic_is_ram   = is_ram_hi(ic_paddr_w[31:27]);
  wire        ic_hit0     = ic_val0_r[ic_set] && (ic_tag0[ic_set] == ic_tag);
  wire        ic_hit1     = ic_val1_r[ic_set] && (ic_tag1[ic_set] == ic_tag);
  wire        ic_fast_hit = (ic_state_r == IC_IDLE) && ic_req && !ic_cancel && !fencei_req &&
                            ic_is_ram && (ic_hit0 || ic_hit1);

  // =========================================================================
  // 4 KiB 2-Way Set-Associative WB-DCache (128 sets x 2 ways x 4 words = 4096 B)
  // =========================================================================
  reg [31:0]  dc_data0 [0:511];
  reg [31:0]  dc_data1 [0:511];
  reg [20:0]  dc_tag0  [0:127];
  reg [20:0]  dc_tag1  [0:127];
  reg [127:0] dc_val0_r;
  reg [127:0] dc_val1_r;
  reg [127:0] dc_dirty0_r;
  reg [127:0] dc_dirty1_r;
  reg [127:0] dc_lru_r;

  localparam [3:0] DC_IDLE       = 4'd0;
  localparam [3:0] DC_WB_AW      = 4'd1;
  localparam [3:0] DC_WB_W       = 4'd2;
  localparam [3:0] DC_WB_B       = 4'd3;
  localparam [3:0] DC_REFILL_AR  = 4'd4;
  localparam [3:0] DC_REFILL_R   = 4'd5;
  localparam [3:0] DC_UNC_AR     = 4'd6;
  localparam [3:0] DC_UNC_R      = 4'd7;
  localparam [3:0] DC_UNC_AW     = 4'd8;
  localparam [3:0] DC_UNC_W      = 4'd9;
  localparam [3:0] DC_UNC_B      = 4'd10;
  localparam [3:0] DC_FLUSH_SCAN = 4'd11;
  localparam [3:0] DC_FLUSH_AW   = 4'd12;
  localparam [3:0] DC_FLUSH_W    = 4'd13;
  localparam [3:0] DC_FLUSH_B    = 4'd14;
  localparam [3:0] DC_FLUSH_DONE = 4'd15;

  reg [3:0]  dc_state_r;
  reg        dc_is_ptw_r;
  reg        dc_we_r;
  reg [31:0] dc_pa_r;
  reg [31:0] dc_wdata_r;
  reg [3:0]  dc_wstrb_r;
  reg [1:0]  dc_size_r;
  reg        dc_vic_way_r;
  reg [20:0] dc_wb_tag_r;
  reg [1:0]  dc_beat_r;
  reg [31:0] dc_saved_word_r;
  reg        dc_err_acc_r;
  reg [7:0]  dc_flush_idx_r; // [7]=way, [6:0]=set

  // Arbitrate between PTW (priority) and Core MEM in DC_IDLE
  wire        d_sel_ptw   = (dc_state_r == DC_IDLE) && !fencei_req && ptw_mem_req;
  wire        d_sel_core  = (dc_state_r == DC_IDLE) && !fencei_req && !ptw_mem_req && core_dc_req;
  wire        d_req_any   = d_sel_ptw || d_sel_core;
  wire        d_we_cur    = d_sel_ptw ? 1'b0 : core_dc_we;
  wire [31:0] d_pa_cur    = d_sel_ptw ? ptw_mem_addr : core_dc_paddr;
  wire [31:0] d_wdata_cur = core_dc_wdata;
  wire [3:0]  d_wstrb_cur = core_dc_wstrb;
  wire [1:0]  d_size_cur  = d_sel_ptw ? 2'd2 : core_dc_size;

  wire [6:0]  dc_set      = d_pa_cur[10:4];
  wire [20:0] dc_tag      = d_pa_cur[31:11];
  wire [1:0]  dc_woff     = d_pa_cur[3:2];
  wire        dc_is_ram   = is_ram_hi(d_pa_cur[31:27]);
  wire        dc_is_clint = is_clint_hi(d_pa_cur[31:16]);
  wire        dc_is_plic  = is_plic_hi(d_pa_cur[31:22]);
  wire        dc_hit0     = dc_val0_r[dc_set] && (dc_tag0[dc_set] == dc_tag);
  wire        dc_hit1     = dc_val1_r[dc_set] && (dc_tag1[dc_set] == dc_tag);
  wire        dc_fast_hit = d_req_any && dc_is_ram && (dc_hit0 || dc_hit1);
  wire        dc_onchip   = d_req_any && (dc_is_clint || dc_is_plic);

  assign onchip_clint_req = d_req_any && dc_is_clint;
  assign onchip_plic_req  = d_req_any && dc_is_plic;
  assign onchip_we        = d_we_cur;
  assign onchip_addr_w    = d_pa_cur[21:2];
  assign onchip_wdata     = d_wdata_cur;

  // Byte-masked word merge helper
  function [31:0] merge_bytes;
    input [31:0] old_w;
    input [31:0] new_w;
    input [3:0]  strb;
    begin
      merge_bytes = {
        strb[3] ? new_w[31:24] : old_w[31:24],
        strb[2] ? new_w[23:16] : old_w[23:16],
        strb[1] ? new_w[15:8]  : old_w[15:8],
        strb[0] ? new_w[7:0]   : old_w[7:0]
      };
    end
  endfunction

  // =========================================================================
  // Shared AXI4 Master Arbiter (DCache priority over ICache; single-owner)
  // =========================================================================
  localparam [1:0] AXI_NONE = 2'd0;
  localparam [1:0] AXI_DC   = 2'd1;
  localparam [1:0] AXI_IC   = 2'd2;

  reg [1:0] axi_owner_r;

  wire dc_wants_axi = (dc_state_r == DC_WB_AW) || (dc_state_r == DC_WB_W) || (dc_state_r == DC_WB_B) ||
                      (dc_state_r == DC_REFILL_AR) || (dc_state_r == DC_REFILL_R) ||
                      (dc_state_r == DC_UNC_AR) || (dc_state_r == DC_UNC_R) ||
                      (dc_state_r == DC_UNC_AW) || (dc_state_r == DC_UNC_W) || (dc_state_r == DC_UNC_B) ||
                      (dc_state_r == DC_FLUSH_AW) || (dc_state_r == DC_FLUSH_W) || (dc_state_r == DC_FLUSH_B);
  wire ic_wants_axi = (ic_state_r == IC_AR) || (ic_state_r == IC_R);

  wire dc_axi_grant = (axi_owner_r == AXI_DC);
  wire ic_axi_grant = (axi_owner_r == AXI_IC);

  assign io_master_rready = (dc_axi_grant && ((dc_state_r == DC_REFILL_R) || (dc_state_r == DC_UNC_R))) ||
                            (ic_axi_grant && (ic_state_r == IC_R));
  assign io_master_bready = dc_axi_grant &&
                            ((dc_state_r == DC_WB_B) || (dc_state_r == DC_UNC_B) || (dc_state_r == DC_FLUSH_B));

  wire [6:0]  dc_r_set    = dc_pa_r[10:4];
  wire [1:0]  dc_r_woff   = dc_pa_r[3:2];
  wire [6:0]  fl_set      = dc_flush_idx_r[6:0];
  wire        fl_way      = dc_flush_idx_r[7];
  wire [20:0] fl_tag      = fl_way ? dc_tag1[fl_set] : dc_tag0[fl_set];
  wire [31:0] fl_wdata        = fl_way ? dc_data1[{fl_set, dc_beat_r}] : dc_data0[{fl_set, dc_beat_r}];
  wire [31:0] wb_wdata        = dc_vic_way_r ? dc_data1[{dc_r_set, dc_beat_r}] : dc_data0[{dc_r_set, dc_beat_r}];
  wire [2:0]  dc_unc_axi_size = ((dc_size_r == 2'd1) && (dc_pa_r[1:0] == 2'b01)) ? 3'd2 : {1'b0, dc_size_r};

  // Drive AXI4 Master Request Channels
  always @(*) begin
    io_master_arvalid = 1'b0;
    io_master_araddr  = 32'd0;
    io_master_arlen   = 8'd0;
    io_master_arsize  = 3'd2;
    io_master_arburst = 2'b01;

    io_master_awvalid = 1'b0;
    io_master_awaddr  = 32'd0;
    io_master_awlen   = 8'd0;
    io_master_awsize  = 3'd2;
    io_master_awburst = 2'b01;

    io_master_wvalid  = 1'b0;
    io_master_wdata   = 32'd0;
    io_master_wstrb   = 4'b0000;
    io_master_wlast   = 1'b0;

    if (dc_axi_grant) begin
      case (dc_state_r)
        DC_WB_AW: begin
          io_master_awvalid = 1'b1;
          io_master_awaddr  = {dc_wb_tag_r, dc_r_set, 4'b0000};
          io_master_awlen   = 8'd3;
          io_master_awsize  = 3'd2;
          io_master_awburst = 2'b01;
        end
        DC_WB_W: begin
          io_master_wvalid = 1'b1;
          io_master_wdata  = wb_wdata;
          io_master_wstrb  = 4'b1111;
          io_master_wlast  = (dc_beat_r == 2'd3);
        end
        DC_REFILL_AR: begin
          io_master_arvalid = 1'b1;
          io_master_araddr  = {dc_pa_r[31:4], 4'b0000};
          io_master_arlen   = 8'd3;
          io_master_arsize  = 3'd2;
          io_master_arburst = 2'b01;
        end
        DC_UNC_AR: begin
          io_master_arvalid = 1'b1;
          io_master_araddr  = dc_pa_r;
          io_master_arlen   = 8'd0;
          io_master_arsize  = dc_unc_axi_size;
          io_master_arburst = 2'b01;
        end
        DC_UNC_AW: begin
          io_master_awvalid = 1'b1;
          io_master_awaddr  = dc_pa_r;
          io_master_awlen   = 8'd0;
          io_master_awsize  = dc_unc_axi_size;
          io_master_awburst = 2'b01;
        end
        DC_UNC_W: begin
          io_master_wvalid = 1'b1;
          io_master_wdata  = dc_wdata_r;
          io_master_wstrb  = dc_wstrb_r;
          io_master_wlast  = 1'b1;
        end
        DC_FLUSH_AW: begin
          io_master_awvalid = 1'b1;
          io_master_awaddr  = {fl_tag, fl_set, 4'b0000};
          io_master_awlen   = 8'd3;
          io_master_awsize  = 3'd2;
          io_master_awburst = 2'b01;
        end
        DC_FLUSH_W: begin
          io_master_wvalid = 1'b1;
          io_master_wdata  = fl_wdata;
          io_master_wstrb  = 4'b1111;
          io_master_wlast  = (dc_beat_r == 2'd3);
        end
        default: ;
      endcase
    end else if (ic_axi_grant) begin
      if (ic_state_r == IC_AR) begin
        io_master_arvalid = 1'b1;
        io_master_araddr  = ic_req_cached_r ? {ic_req_pa_r[31:4], 4'b0000} : ic_req_pa_r;
        io_master_arlen   = ic_req_cached_r ? 8'd3 : 8'd0;
        io_master_arsize  = 3'd2;
        io_master_arburst = 2'b01;
      end
    end
  end

  // =========================================================================
  // Combinational Responses to ICache, DCache, PTW, and fence.i
  // =========================================================================
  wire ic_r_last_fire = ic_axi_grant && (ic_state_r == IC_R) && io_master_rvalid &&
                        (ic_req_cached_r ? (io_master_rlast || (ic_beat_r == 2'd3)) : 1'b1);
  wire ic_r_err_final = ic_err_acc_r || (io_master_rresp != 2'b00);

  always @(*) begin
    ic_valid = 1'b0;
    ic_rdata = 32'd0;
    ic_err   = 1'b0;
    if (ic_fast_hit) begin
      ic_valid = 1'b1;
      ic_rdata = ic_hit0 ? ic_data0[{ic_set, ic_woff}] : ic_data1[{ic_set, ic_woff}];
      ic_err   = 1'b0;
    end else if (ic_r_last_fire && !ic_aborted_r && !ic_cancel && ic_req) begin
      ic_valid = 1'b1;
      ic_rdata = (!ic_req_cached_r || (ic_beat_r == ic_req_pa_r[3:2])) ? io_master_rdata : ic_saved_word_r;
      ic_err   = ic_r_err_final;
    end
  end

  wire dc_refill_last = dc_axi_grant && (dc_state_r == DC_REFILL_R) && io_master_rvalid &&
                        (io_master_rlast || (dc_beat_r == 2'd3));
  wire dc_unc_r_fire  = dc_axi_grant && (dc_state_r == DC_UNC_R) && io_master_rvalid;
  wire dc_unc_b_fire  = dc_axi_grant && (dc_state_r == DC_UNC_B) && io_master_bvalid;

  reg        d_resp_valid;
  reg [31:0] d_resp_rdata;
  reg        d_resp_err;
  reg        d_resp_is_ptw;

  always @(*) begin
    d_resp_valid  = 1'b0;
    d_resp_rdata  = 32'd0;
    d_resp_err    = 1'b0;
    d_resp_is_ptw = 1'b0;

    if (dc_onchip) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = onchip_rdata;
      d_resp_err    = 1'b0;
      d_resp_is_ptw = d_sel_ptw;
    end else if (dc_fast_hit) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = dc_hit0 ? dc_data0[{dc_set, dc_woff}] : dc_data1[{dc_set, dc_woff}];
      d_resp_err    = 1'b0;
      d_resp_is_ptw = d_sel_ptw;
    end else if (dc_refill_last) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = (dc_beat_r == dc_r_woff) ? io_master_rdata : dc_saved_word_r;
      d_resp_err    = dc_err_acc_r || (io_master_rresp != 2'b00);
      d_resp_is_ptw = dc_is_ptw_r;
    end else if (dc_unc_r_fire) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = io_master_rdata;
      d_resp_err    = (io_master_rresp != 2'b00);
      d_resp_is_ptw = dc_is_ptw_r;
    end else if (dc_unc_b_fire) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = 32'd0;
      d_resp_err    = (io_master_bresp != 2'b00);
      d_resp_is_ptw = dc_is_ptw_r;
    end
  end

  assign ptw_mem_valid = d_resp_valid && d_resp_is_ptw;
  assign ptw_mem_rdata = d_resp_rdata;
  assign ptw_mem_err   = d_resp_err;

  assign core_dc_valid = d_resp_valid && !d_resp_is_ptw;
  assign core_dc_rdata = d_resp_rdata;
  assign core_dc_err   = d_resp_err;

  assign fencei_done   = (dc_state_r == DC_FLUSH_DONE);

  // =========================================================================
  // Sequential Cache, Arbiter, and Performance Counter Updates
  // =========================================================================
  wire [6:0] ic_r_set    = ic_req_pa_r[10:4];
  wire       fl_is_dirty = fl_way ? (dc_val1_r[fl_set] && dc_dirty1_r[fl_set])
                                  : (dc_val0_r[fl_set] && dc_dirty0_r[fl_set]);

  wire       dc_miss_vic = !dc_val0_r[dc_set] ? 1'b0 :
                           (!dc_val1_r[dc_set] ? 1'b1 : dc_lru_r[dc_set]);
  wire       dc_vic_dirty = dc_miss_vic ? (dc_val1_r[dc_set] && dc_dirty1_r[dc_set])
                                        : (dc_val0_r[dc_set] && dc_dirty0_r[dc_set]);

  integer ci;
  always @(posedge clock) begin
    if (reset) begin
      ic_val0_r       <= 128'd0;
      ic_val1_r       <= 128'd0;
      ic_lru_r        <= 128'd0;
      ic_state_r      <= IC_IDLE;
      ic_req_pa_r     <= 32'd0;
      ic_req_cached_r <= 1'b0;
      ic_vic_way_r    <= 1'b0;
      ic_beat_r       <= 2'd0;
      ic_saved_word_r <= 32'd0;
      ic_err_acc_r    <= 1'b0;
      ic_aborted_r    <= 1'b0;

      dc_val0_r       <= 128'd0;
      dc_val1_r       <= 128'd0;
      dc_dirty0_r     <= 128'd0;
      dc_dirty1_r     <= 128'd0;
      dc_lru_r        <= 128'd0;
      dc_state_r      <= DC_IDLE;
      dc_is_ptw_r     <= 1'b0;
      dc_we_r         <= 1'b0;
      dc_pa_r         <= 32'd0;
      dc_wdata_r      <= 32'd0;
      dc_wstrb_r      <= 4'd0;
      dc_size_r       <= 2'd2;
      dc_vic_way_r    <= 1'b0;
      dc_wb_tag_r     <= 21'd0;
      dc_beat_r       <= 2'd0;
      dc_saved_word_r <= 32'd0;
      dc_err_acc_r    <= 1'b0;
      dc_flush_idx_r  <= 8'd0;

      axi_owner_r     <= AXI_NONE;

      perf_cycles        <= 64'd0;
      perf_insts         <= 64'd0;
      perf_itlb_hits     <= 64'd0;
      perf_itlb_misses   <= 64'd0;
      perf_dtlb_hits     <= 64'd0;
      perf_dtlb_misses   <= 64'd0;
      perf_icache_hits   <= 64'd0;
      perf_icache_misses <= 64'd0;
      perf_dcache_hits   <= 64'd0;
      perf_dcache_misses <= 64'd0;
      perf_br_total      <= 64'd0;
      perf_br_mispred    <= 64'd0;
      perf_irq_count     <= 64'd0;

      for (ci = 0; ci < 128; ci = ci + 1) begin
        ic_tag0[ci] <= 21'd0;
        ic_tag1[ci] <= 21'd0;
        dc_tag0[ci] <= 21'd0;
        dc_tag1[ci] <= 21'd0;
      end
    end else begin
      // ---------------------------------------------------------------------
      // Performance Counters
      // ---------------------------------------------------------------------
      perf_cycles <= perf_cycles + 64'd1;
      if (dbg_commit_valid) perf_insts       <= perf_insts + 64'd1;
      if (p_itlb_hit)       perf_itlb_hits   <= perf_itlb_hits + 64'd1;
      if (p_itlb_miss)      perf_itlb_misses <= perf_itlb_misses + 64'd1;
      if (p_dtlb_hit)       perf_dtlb_hits   <= perf_dtlb_hits + 64'd1;
      if (p_dtlb_miss)      perf_dtlb_misses <= perf_dtlb_misses + 64'd1;
      if (p_br_total)       perf_br_total    <= perf_br_total + 64'd1;
      if (p_br_mispred)     perf_br_mispred  <= perf_br_mispred + 64'd1;
      if (p_irq)            perf_irq_count   <= perf_irq_count + 64'd1;

      // ---------------------------------------------------------------------
      // AXI4 Arbiter Ownership
      // ---------------------------------------------------------------------
      case (axi_owner_r)
        AXI_NONE: begin
          if (dc_wants_axi)      axi_owner_r <= AXI_DC;
          else if (ic_wants_axi) axi_owner_r <= AXI_IC;
        end
        AXI_DC: begin
          if (!dc_wants_axi) begin
            axi_owner_r <= ic_wants_axi ? AXI_IC : AXI_NONE;
          end
        end
        AXI_IC: begin
          if (!ic_wants_axi) begin
            axi_owner_r <= dc_wants_axi ? AXI_DC : AXI_NONE;
          end
        end
        default: axi_owner_r <= AXI_NONE;
      endcase

      // ---------------------------------------------------------------------
      // ICache FSM
      // ---------------------------------------------------------------------
      case (ic_state_r)
        IC_IDLE: begin
          if (ic_fast_hit) begin
            ic_lru_r[ic_set] <= ic_hit0 ? 1'b1 : 1'b0;
            perf_icache_hits <= perf_icache_hits + 64'd1;
          end else if (ic_req && !ic_cancel && !fencei_req) begin
            ic_req_pa_r     <= {ic_paddr_w, 2'b00};
            ic_req_cached_r <= ic_is_ram;
            ic_vic_way_r    <= !ic_val0_r[ic_set] ? 1'b0 :
                               (!ic_val1_r[ic_set] ? 1'b1 : ic_lru_r[ic_set]);
            ic_beat_r       <= 2'd0;
            ic_err_acc_r    <= 1'b0;
            ic_aborted_r    <= 1'b0;
            ic_state_r      <= IC_AR;
            if (ic_is_ram) perf_icache_misses <= perf_icache_misses + 64'd1;
          end
        end

        IC_AR: begin
          if (ic_cancel) ic_aborted_r <= 1'b1;
          if (ic_axi_grant && io_master_arready) begin
            // Invalidate victim way before refill overwrites its data array
            if (ic_req_cached_r) begin
              if (ic_vic_way_r == 1'b0) ic_val0_r[ic_r_set] <= 1'b0;
              else                      ic_val1_r[ic_r_set] <= 1'b0;
            end
            ic_state_r <= IC_R;
          end
        end

        IC_R: begin
          if (ic_cancel) ic_aborted_r <= 1'b1;
          if (ic_axi_grant && io_master_rvalid) begin
            if (io_master_rresp != 2'b00) ic_err_acc_r <= 1'b1;
            if (ic_req_cached_r) begin
              if (ic_vic_way_r == 1'b0) ic_data0[{ic_r_set, ic_beat_r}] <= io_master_rdata;
              else                      ic_data1[{ic_r_set, ic_beat_r}] <= io_master_rdata;
              if (ic_beat_r == ic_req_pa_r[3:2]) begin
                ic_saved_word_r <= io_master_rdata;
              end
            end
            if (ic_r_last_fire) begin
              if (ic_req_cached_r) begin
                if (!ic_r_err_final) begin
                  if (ic_vic_way_r == 1'b0) begin
                    ic_tag0[ic_r_set]   <= ic_req_pa_r[31:11];
                    ic_val0_r[ic_r_set] <= 1'b1;
                    ic_lru_r[ic_r_set]  <= 1'b1;
                  end else begin
                    ic_tag1[ic_r_set]   <= ic_req_pa_r[31:11];
                    ic_val1_r[ic_r_set] <= 1'b1;
                    ic_lru_r[ic_r_set]  <= 1'b0;
                  end
                end else begin
                  if (ic_vic_way_r == 1'b0) ic_val0_r[ic_r_set] <= 1'b0;
                  else                      ic_val1_r[ic_r_set] <= 1'b0;
                end
              end
              ic_state_r <= IC_IDLE;
            end else begin
              ic_beat_r <= ic_beat_r + 2'd1;
            end
          end
        end

        default: ic_state_r <= IC_IDLE;
      endcase

      // ---------------------------------------------------------------------
      // DCache + fence.i Flush FSM
      // ---------------------------------------------------------------------
      case (dc_state_r)
        DC_IDLE: begin
          if (fencei_req) begin
            // Wait until any in-flight ICache refill settles before flushing
            if (ic_state_r == IC_IDLE) begin
              dc_flush_idx_r <= 8'd0;
              dc_state_r     <= DC_FLUSH_SCAN;
            end
          end else if (dc_fast_hit) begin
            perf_dcache_hits <= perf_dcache_hits + 64'd1;
            dc_lru_r[dc_set] <= dc_hit0 ? 1'b1 : 1'b0;
            if (d_we_cur) begin
              if (dc_hit0) begin
                dc_data0[{dc_set, dc_woff}] <= merge_bytes(dc_data0[{dc_set, dc_woff}], d_wdata_cur, d_wstrb_cur);
                dc_dirty0_r[dc_set]         <= 1'b1;
              end else begin
                dc_data1[{dc_set, dc_woff}] <= merge_bytes(dc_data1[{dc_set, dc_woff}], d_wdata_cur, d_wstrb_cur);
                dc_dirty1_r[dc_set]         <= 1'b1;
              end
            end
          end else if (d_req_any && !dc_onchip) begin
            dc_is_ptw_r  <= d_sel_ptw;
            dc_we_r      <= d_we_cur;
            dc_pa_r      <= d_pa_cur;
            dc_wdata_r   <= d_wdata_cur;
            dc_wstrb_r   <= d_wstrb_cur;
            dc_size_r    <= d_size_cur;
            dc_beat_r    <= 2'd0;
            dc_err_acc_r <= 1'b0;
            if (dc_is_ram) begin
              perf_dcache_misses <= perf_dcache_misses + 64'd1;
              dc_vic_way_r       <= dc_miss_vic;
              dc_wb_tag_r        <= dc_miss_vic ? dc_tag1[dc_set] : dc_tag0[dc_set];
              dc_state_r         <= dc_vic_dirty ? DC_WB_AW : DC_REFILL_AR;
            end else begin
              dc_state_r <= d_we_cur ? DC_UNC_AW : DC_UNC_AR;
            end
          end
        end

        DC_WB_AW: begin
          if (dc_axi_grant && io_master_awready) begin
            dc_beat_r  <= 2'd0;
            dc_state_r <= DC_WB_W;
          end
        end

        DC_WB_W: begin
          if (dc_axi_grant && io_master_wready) begin
            if (dc_beat_r == 2'd3) begin
              dc_state_r <= DC_WB_B;
            end else begin
              dc_beat_r <= dc_beat_r + 2'd1;
            end
          end
        end

        DC_WB_B: begin
          if (dc_axi_grant && io_master_bvalid) begin
            // Victim writeback completed; clear victim valid & dirty before refill
            if (dc_vic_way_r == 1'b0) begin
              dc_val0_r[dc_r_set]   <= 1'b0;
              dc_dirty0_r[dc_r_set] <= 1'b0;
            end else begin
              dc_val1_r[dc_r_set]   <= 1'b0;
              dc_dirty1_r[dc_r_set] <= 1'b0;
            end
            dc_beat_r  <= 2'd0;
            dc_state_r <= DC_REFILL_AR;
          end
        end

        DC_REFILL_AR: begin
          if (dc_axi_grant && io_master_arready) begin
            // Invalidate victim way before refill overwrites its data array
            if (dc_vic_way_r == 1'b0) begin
              dc_val0_r[dc_r_set]   <= 1'b0;
              dc_dirty0_r[dc_r_set] <= 1'b0;
            end else begin
              dc_val1_r[dc_r_set]   <= 1'b0;
              dc_dirty1_r[dc_r_set] <= 1'b0;
            end
            dc_beat_r  <= 2'd0;
            dc_state_r <= DC_REFILL_R;
          end
        end

        DC_REFILL_R: begin
          if (dc_axi_grant && io_master_rvalid) begin
            if (io_master_rresp != 2'b00) dc_err_acc_r <= 1'b1;
            if (dc_beat_r == dc_r_woff) begin
              dc_saved_word_r <= io_master_rdata;
            end
            if (dc_vic_way_r == 1'b0) begin
              dc_data0[{dc_r_set, dc_beat_r}] <= (dc_we_r && (dc_beat_r == dc_r_woff))
                ? merge_bytes(io_master_rdata, dc_wdata_r, dc_wstrb_r)
                : io_master_rdata;
            end else begin
              dc_data1[{dc_r_set, dc_beat_r}] <= (dc_we_r && (dc_beat_r == dc_r_woff))
                ? merge_bytes(io_master_rdata, dc_wdata_r, dc_wstrb_r)
                : io_master_rdata;
            end

            if (dc_refill_last) begin
              if (!(dc_err_acc_r || (io_master_rresp != 2'b00))) begin
                if (dc_vic_way_r == 1'b0) begin
                  dc_tag0[dc_r_set]    <= dc_pa_r[31:11];
                  dc_val0_r[dc_r_set]  <= 1'b1;
                  dc_dirty0_r[dc_r_set]<= dc_we_r;
                  dc_lru_r[dc_r_set]   <= 1'b1;
                end else begin
                  dc_tag1[dc_r_set]    <= dc_pa_r[31:11];
                  dc_val1_r[dc_r_set]  <= 1'b1;
                  dc_dirty1_r[dc_r_set]<= dc_we_r;
                  dc_lru_r[dc_r_set]   <= 1'b0;
                end
              end else begin
                if (dc_vic_way_r == 1'b0) begin
                  dc_val0_r[dc_r_set]   <= 1'b0;
                  dc_dirty0_r[dc_r_set] <= 1'b0;
                end else begin
                  dc_val1_r[dc_r_set]   <= 1'b0;
                  dc_dirty1_r[dc_r_set] <= 1'b0;
                end
              end
              dc_state_r <= DC_IDLE;
            end else begin
              dc_beat_r <= dc_beat_r + 2'd1;
            end
          end
        end

        DC_UNC_AR: begin
          if (dc_axi_grant && io_master_arready) begin
            dc_state_r <= DC_UNC_R;
          end
        end

        DC_UNC_R: begin
          if (dc_axi_grant && io_master_rvalid) begin
            dc_state_r <= DC_IDLE;
          end
        end

        DC_UNC_AW: begin
          if (dc_axi_grant && io_master_awready) begin
            dc_state_r <= DC_UNC_W;
          end
        end

        DC_UNC_W: begin
          if (dc_axi_grant && io_master_wready) begin
            dc_state_r <= DC_UNC_B;
          end
        end

        DC_UNC_B: begin
          if (dc_axi_grant && io_master_bvalid) begin
            dc_state_r <= DC_IDLE;
          end
        end

        // fence.i: writeback all dirty DCache lines & invalidate entire ICache
        DC_FLUSH_SCAN: begin
          if (fl_is_dirty) begin
            dc_beat_r  <= 2'd0;
            dc_state_r <= DC_FLUSH_AW;
          end else if (dc_flush_idx_r == 8'hFF) begin
            ic_val0_r  <= 128'd0;
            ic_val1_r  <= 128'd0;
            dc_state_r <= DC_FLUSH_DONE;
          end else begin
            dc_flush_idx_r <= dc_flush_idx_r + 8'd1;
          end
        end

        DC_FLUSH_AW: begin
          if (dc_axi_grant && io_master_awready) begin
            dc_beat_r  <= 2'd0;
            dc_state_r <= DC_FLUSH_W;
          end
        end

        DC_FLUSH_W: begin
          if (dc_axi_grant && io_master_wready) begin
            if (dc_beat_r == 2'd3) begin
              dc_state_r <= DC_FLUSH_B;
            end else begin
              dc_beat_r <= dc_beat_r + 2'd1;
            end
          end
        end

        DC_FLUSH_B: begin
          if (dc_axi_grant && io_master_bvalid) begin
            if (fl_way) dc_dirty1_r[fl_set] <= 1'b0;
            else        dc_dirty0_r[fl_set] <= 1'b0;
            if (dc_flush_idx_r == 8'hFF) begin
              ic_val0_r  <= 128'd0;
              ic_val1_r  <= 128'd0;
              dc_state_r <= DC_FLUSH_DONE;
            end else begin
              dc_flush_idx_r <= dc_flush_idx_r + 8'd1;
              dc_state_r     <= DC_FLUSH_SCAN;
            end
          end
        end

        DC_FLUSH_DONE: begin
          dc_state_r <= DC_IDLE;
        end

        default: dc_state_r <= DC_IDLE;
      endcase
    end
  end
endmodule
