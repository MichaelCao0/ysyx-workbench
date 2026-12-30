// Top-level synthesizable RV32IMAC + Sv32 Linux SoC Processor
// Integrates:
// - rv32imac_core       (5-stage RV32IMAC + M/S/U + IF predecode + Tournament Gshare/Bimodal +
//                        256-entry ASID/Priv BTB + 16-entry Spec/Checkpointed RAS + RVC fetch buffer)
// - rv32imac_mmu        (32-entry I-TLB + 32-entry D-TLB + NRU + selective sfence.vma + Sv32 PTW)
// - rv32imac_plic_clint (on-chip CLINT @ 0x0200_0000 + 32-source PLIC @ 0x0C00_0000)
// - Parameterized 2-way ICache (default 256 sets = 16 KiB, 32B line, 1-cycle dual-word hit + 1-line next-line prefetch)
// - Parameterized 2-way WB-DCache (default 256 sets = 16 KiB, 32B line, 1-cycle hit, 1-line non-blocking WB buffer,
//                                  PTW-coherent incl. WB-buffer read forwarding, fence.i flush)
// - Full-duplex AXI4 Master with independent zero-wait Read (AR/R) and Write (AW/W/B) arbiters
module rv32imac_top #(
  parameter integer CLINT_DIV          = 8,
  parameter integer IC_SETS            = 256,
  parameter integer DC_SETS            = 256,
  parameter integer BTB_ENTRIES        = 256,
  parameter integer BHT_GSHARE_ENTRIES = 2048,
  parameter integer BHT_BIMOD_ENTRIES  = 1024,
  parameter integer RAS_ENTRIES        = 16,
  parameter integer TLB_ENTRIES        = 32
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
  // Address Map & Line Word Helpers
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

  function [31:0] get_line_word;
    input [255:0] line;
    input [2:0]   woff;
    begin
      case (woff)
        3'd0: get_line_word = line[31:0];
        3'd1: get_line_word = line[63:32];
        3'd2: get_line_word = line[95:64];
        3'd3: get_line_word = line[127:96];
        3'd4: get_line_word = line[159:128];
        3'd5: get_line_word = line[191:160];
        3'd6: get_line_word = line[223:192];
        default: get_line_word = line[255:224];
      endcase
    end
  endfunction

  function [255:0] set_line_word;
    input [255:0] line;
    input [2:0]   woff;
    input [31:0]  wdata;
    begin
      set_line_word = line;
      case (woff)
        3'd0: set_line_word[31:0]    = wdata;
        3'd1: set_line_word[63:32]   = wdata;
        3'd2: set_line_word[95:64]   = wdata;
        3'd3: set_line_word[127:96]  = wdata;
        3'd4: set_line_word[159:128] = wdata;
        3'd5: set_line_word[191:160] = wdata;
        3'd6: set_line_word[223:192] = wdata;
        default: set_line_word[255:224] = wdata;
      endcase
    end
  endfunction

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
  // Core <-> MMU <-> CLINT/PLIC Interconnect Wires
  // =========================================================================
  wire [31:0] csr_satp;
  wire [1:0]  csr_priv;
  wire        csr_mstatus_mprv;
  wire [1:0]  csr_mstatus_mpp;
  wire        csr_mstatus_sum;
  wire        csr_mstatus_mxr;
  wire        tlb_flush;
  wire        tlb_flush_by_va;
  wire [19:0] tlb_flush_vpn;
  wire        tlb_flush_by_asid;
  wire [8:0]  tlb_flush_asid;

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
  reg         ic_next_valid;
  reg  [31:0] ic_rdata_hi;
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
  // Instantiate Core, Parameterized MMU, and On-Chip CLINT/PLIC
  // =========================================================================
  rv32imac_core #(
    .BTB_ENTRIES        (BTB_ENTRIES),
    .BHT_GSHARE_ENTRIES (BHT_GSHARE_ENTRIES),
    .BHT_BIMOD_ENTRIES  (BHT_BIMOD_ENTRIES),
    .RAS_ENTRIES        (RAS_ENTRIES)
  ) u_core (
    .clock                    (clock),
    .reset                    (reset),
    .csr_satp_o               (csr_satp),
    .csr_priv_o               (csr_priv),
    .csr_mstatus_mprv_o       (csr_mstatus_mprv),
    .csr_mstatus_mpp_o        (csr_mstatus_mpp),
    .csr_mstatus_sum_o        (csr_mstatus_sum),
    .csr_mstatus_mxr_o        (csr_mstatus_mxr),
    .tlb_flush_o              (tlb_flush),
    .tlb_flush_by_va_o        (tlb_flush_by_va),
    .tlb_flush_vpn_o          (tlb_flush_vpn),
    .tlb_flush_by_asid_o      (tlb_flush_by_asid),
    .tlb_flush_asid_o         (tlb_flush_asid),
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
    .ic_next_valid_i          (ic_next_valid),
    .ic_rdata_hi_i            (ic_rdata_hi),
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

  rv32imac_mmu #(.TLB_ENTRIES(TLB_ENTRIES)) u_mmu (
    .clock             (clock),
    .reset             (reset),
    .csr_satp          (csr_satp),
    .csr_priv          (csr_priv),
    .csr_mstatus_mprv  (csr_mstatus_mprv),
    .csr_mstatus_mpp   (csr_mstatus_mpp),
    .csr_mstatus_sum   (csr_mstatus_sum),
    .csr_mstatus_mxr   (csr_mstatus_mxr),
    .tlb_flush         (tlb_flush),
    .tlb_flush_by_va   (tlb_flush_by_va),
    .tlb_flush_vpn     (tlb_flush_vpn),
    .tlb_flush_by_asid (tlb_flush_by_asid),
    .tlb_flush_asid    (tlb_flush_asid),
    .itlb_req          (itlb_req),
    .itlb_va           (itlb_va),
    .itlb_cancel       (itlb_cancel),
    .itlb_fault_ack    (itlb_fault_ack),
    .itlb_ready        (itlb_ready),
    .itlb_pa_w         (itlb_pa_w),
    .itlb_fault        (itlb_fault),
    .itlb_fault_cause  (itlb_fault_cause),
    .itlb_hit_o        (itlb_hit),
    .dtlb_req          (dtlb_req),
    .dtlb_is_store     (dtlb_is_store),
    .dtlb_va           (dtlb_va),
    .dtlb_fault_ack    (dtlb_fault_ack),
    .dtlb_ready        (dtlb_ready),
    .dtlb_pa           (dtlb_pa),
    .dtlb_fault        (dtlb_fault),
    .dtlb_fault_cause  (dtlb_fault_cause),
    .dtlb_hit_o        (dtlb_hit),
    .ptw_mem_req       (ptw_mem_req),
    .ptw_mem_addr      (ptw_mem_addr),
    .ptw_mem_valid     (ptw_mem_valid),
    .ptw_mem_rdata     (ptw_mem_rdata),
    .ptw_mem_err       (ptw_mem_err),
    .perf_itlb_miss    (p_itlb_miss),
    .perf_dtlb_miss    (p_dtlb_miss)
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
  // Parameterized 2-Way Set-Associative ICache (IC_SETS x 2 ways x 32 B/line)
  // + 1-Line Next-Line Prefetch Stream Buffer
  // =========================================================================
  localparam integer IC_IDX_BITS = $clog2(IC_SETS);
  localparam integer IC_TAG_BITS = 27 - IC_IDX_BITS;
  localparam integer DC_IDX_BITS = $clog2(DC_SETS);
  localparam integer DC_TAG_BITS = 27 - DC_IDX_BITS;
  localparam [DC_IDX_BITS:0] DC_FLUSH_LAST = {1'b1, {DC_IDX_BITS{1'b1}}};
  localparam [DC_IDX_BITS:0] DC_FLUSH_ONE  = {{DC_IDX_BITS{1'b0}}, 1'b1};

  reg [255:0]           ic_data0 [0:IC_SETS-1];
  reg [255:0]           ic_data1 [0:IC_SETS-1];
  reg [IC_TAG_BITS-1:0] ic_tag0  [0:IC_SETS-1];
  reg [IC_TAG_BITS-1:0] ic_tag1  [0:IC_SETS-1];
  reg [IC_SETS-1:0]     ic_val0_r;
  reg [IC_SETS-1:0]     ic_val1_r;
  reg [IC_SETS-1:0]     ic_lru_r;

  localparam [1:0] IC_IDLE = 2'd0;
  localparam [1:0] IC_AR   = 2'd1;
  localparam [1:0] IC_R    = 2'd2;

  reg [1:0]   ic_state_r;
  reg [31:0]  ic_req_pa_r;
  reg         ic_req_cached_r;
  reg         ic_vic_way_r;
  reg [2:0]   ic_beat_r;
  reg [255:0] ic_fill_line_r;
  reg [7:0]   ic_fill_mask_r;
  reg         ic_first_resp_r;
  reg         ic_err_acc_r;
  reg         ic_aborted_r;

  // 1-Line ICache Prefetch Stream Buffer
  localparam [1:0] PF_IDLE = 2'd0;
  localparam [1:0] PF_AR   = 2'd1;
  localparam [1:0] PF_R    = 2'd2;

  reg [1:0]   pf_state_r;
  reg         pf_valid_r;
  reg [26:0]  pf_line_r;
  reg [26:0]  pf_req_line_r;
  reg [2:0]   pf_beat_r;
  reg         pf_err_r;
  reg [255:0] pf_data_r;

  // =========================================================================
  // Parameterized 2-Way Set-Associative WB-DCache (DC_SETS x 2 ways x 32 B/line)
  // + 1-Line Non-Blocking Write Buffer (PTW-Coherent!)
  // =========================================================================
  reg [255:0]           dc_data0 [0:DC_SETS-1];
  reg [255:0]           dc_data1 [0:DC_SETS-1];
  reg [DC_TAG_BITS-1:0] dc_tag0  [0:DC_SETS-1];
  reg [DC_TAG_BITS-1:0] dc_tag1  [0:DC_SETS-1];
  reg [DC_SETS-1:0]     dc_val0_r;
  reg [DC_SETS-1:0]     dc_val1_r;
  reg [DC_SETS-1:0]     dc_dirty0_r;
  reg [DC_SETS-1:0]     dc_dirty1_r;
  reg [DC_SETS-1:0]     dc_lru_r;

  localparam [3:0] DC_IDLE       = 4'd0;
  localparam [3:0] DC_REFILL_AR  = 4'd1;
  localparam [3:0] DC_REFILL_R   = 4'd2;
  localparam [3:0] DC_UNC_AR     = 4'd3;
  localparam [3:0] DC_UNC_R      = 4'd4;
  localparam [3:0] DC_UNC_AW     = 4'd5;
  localparam [3:0] DC_UNC_B      = 4'd6;
  localparam [3:0] DC_FLUSH_SCAN = 4'd7;
  localparam [3:0] DC_FLUSH_AW   = 4'd8;
  localparam [3:0] DC_FLUSH_B    = 4'd9;
  localparam [3:0] DC_FLUSH_DONE = 4'd10;

  reg [3:0]           dc_state_r;
  reg                 dc_is_ptw_r;
  reg                 dc_we_r;
  reg [31:0]          dc_pa_r;
  reg [31:0]          dc_wdata_r;
  reg [3:0]           dc_wstrb_r;
  reg [1:0]           dc_size_r;
  reg                 dc_vic_way_r;
  reg [2:0]           dc_beat_r;
  reg                 dc_aw_done_r;
  reg                 dc_w_done_r;
  reg                 dc_resp_sent_r;
  reg                 dc_err_acc_r;
  reg [DC_IDX_BITS:0] dc_flush_idx_r; // [DC_IDX_BITS]=way, [DC_IDX_BITS-1:0]=set

  // 1-Line Non-Blocking Write Buffer FSM
  localparam [1:0] WB_IDLE = 2'd0;
  localparam [1:0] WB_AW   = 2'd1;
  localparam [1:0] WB_B    = 2'd2;

  reg [1:0]   wb_state_r;
  reg [26:0]  wb_line_r;
  reg [255:0] wb_data_r;
  reg [2:0]   wb_beat_r;
  reg         wb_aw_done_r;
  reg         wb_w_done_r;
  wire        wb_busy = (wb_state_r != WB_IDLE);

  // =========================================================================
  // Independent Zero-Wait AXI4 Read (AR/R) & Write (AW/W/B) Arbiters
  // =========================================================================
  localparam [1:0] AR_NONE = 2'd0;
  localparam [1:0] AR_DC   = 2'd1;
  localparam [1:0] AR_IC   = 2'd2;
  localparam [1:0] AR_PF   = 2'd3;

  localparam [1:0] AW_NONE  = 2'd0;
  localparam [1:0] AW_WB    = 2'd1;
  localparam [1:0] AW_UNC   = 2'd2;
  localparam [1:0] AW_FLUSH = 2'd3;

  reg [1:0] ar_owner_r;
  reg [1:0] aw_owner_r;

  wire dc_ar_grant    = (ar_owner_r == AR_DC);
  wire ic_ar_grant    = (ar_owner_r == AR_IC);
  wire pf_ar_grant    = (ar_owner_r == AR_PF);

  wire wb_aw_grant    = (aw_owner_r == AW_WB);
  wire unc_aw_grant   = (aw_owner_r == AW_UNC);
  wire flush_aw_grant = (aw_owner_r == AW_FLUSH);

  // =========================================================================
  // ICache & Prefetch Lookup (supports Hit-Under-Miss & Streaming Early Restart)
  // =========================================================================
  wire [IC_IDX_BITS-1:0] ic_set   = ic_paddr_w[4+IC_IDX_BITS:5];
  wire [IC_TAG_BITS-1:0] ic_tag   = ic_paddr_w[31:5+IC_IDX_BITS];
  wire [26:0]            ic_line  = ic_paddr_w[31:5];
  wire [2:0]   ic_woff     = ic_paddr_w[4:2];
  wire [2:0]   ic_woff_p1  = ic_woff + 3'd1;
  wire         ic_is_ram   = is_ram_hi(ic_paddr_w[31:27]);
  wire         ic_hit0     = ic_val0_r[ic_set] && (ic_tag0[ic_set] == ic_tag);
  wire         ic_hit1     = ic_val1_r[ic_set] && (ic_tag1[ic_set] == ic_tag);
  wire         ic_way_hit  = ic_req && !ic_cancel && !fencei_req &&
                             ic_is_ram && (ic_hit0 || ic_hit1);
  wire         ic_pf_hit   = ic_req && !ic_cancel && !fencei_req &&
                             ic_is_ram && !(ic_hit0 || ic_hit1) &&
                             pf_valid_r && (pf_line_r == ic_line);
  wire         ic_fast_hit = ic_way_hit || ic_pf_hit;
  wire         ic_fill_line_match = (ic_state_r == IC_R) && ic_req_cached_r && ic_req && !ic_cancel &&
                                    !fencei_req && ic_is_ram && (ic_line == ic_req_pa_r[31:5]);
  wire         ic_fill_buf_hit    = ic_fill_line_match && !ic_err_acc_r && ic_fill_mask_r[ic_woff];
  wire         ic_fill_stream_hit = ic_fill_line_match && !ic_fill_mask_r[ic_woff] &&
                                    ic_ar_grant && io_master_rvalid && (ic_beat_r == ic_woff);
  wire         ic_unc_resp_hit    = (ic_state_r == IC_R) && !ic_req_cached_r &&
                                    ic_ar_grant && io_master_rvalid && !ic_aborted_r && !ic_cancel && ic_req;
  wire         ic_pf_inflight_match = (pf_state_r != PF_IDLE) && ic_is_ram && (pf_req_line_r == ic_line);
  wire         ic_pf_prom_vic       = !ic_val0_r[ic_set] ? 1'b0 :
                                      (!ic_val1_r[ic_set] ? 1'b1 : ic_lru_r[ic_set]);

  wire [255:0] ic_hit_line = ic_hit0 ? ic_data0[ic_set] :
                             ic_hit1 ? ic_data1[ic_set] : pf_data_r;

  // =========================================================================
  // DCache + PTW + WB-Buffer Coherent Lookup
  // =========================================================================
  wire        d_sel_ptw   = (dc_state_r == DC_IDLE) && !fencei_req && ptw_mem_req;
  wire        d_sel_core  = (dc_state_r == DC_IDLE) && !fencei_req && !ptw_mem_req && core_dc_req;
  wire        d_req_any   = d_sel_ptw || d_sel_core;
  wire        d_we_cur    = d_sel_ptw ? 1'b0 : core_dc_we;
  wire [31:0] d_pa_cur    = d_sel_ptw ? ptw_mem_addr : core_dc_paddr;
  wire [31:0] d_wdata_cur = core_dc_wdata;
  wire [3:0]  d_wstrb_cur = core_dc_wstrb;
  wire [1:0]  d_size_cur  = d_sel_ptw ? 2'd2 : core_dc_size;

  wire [DC_IDX_BITS-1:0] dc_set      = d_pa_cur[4+DC_IDX_BITS:5];
  wire [DC_TAG_BITS-1:0] dc_tag      = d_pa_cur[31:5+DC_IDX_BITS];
  wire [26:0]            dc_line     = d_pa_cur[31:5];
  wire [2:0]             dc_woff     = d_pa_cur[4:2];
  wire                   dc_is_ram   = is_ram_hi(d_pa_cur[31:27]);
  wire                   dc_is_clint = is_clint_hi(d_pa_cur[31:16]);
  wire                   dc_is_plic  = is_plic_hi(d_pa_cur[31:22]);
  wire                   dc_hit0     = dc_val0_r[dc_set] && (dc_tag0[dc_set] == dc_tag);
  wire                   dc_hit1     = dc_val1_r[dc_set] && (dc_tag1[dc_set] == dc_tag);
  wire                   dc_wb_match = wb_busy && dc_is_ram && (dc_line == wb_line_r);
  wire                   dc_wb_rd_hit= d_req_any && !d_we_cur && dc_wb_match;
  wire                   dc_fast_hit = d_req_any && dc_is_ram && (dc_hit0 || dc_hit1);
  wire                   dc_onchip   = d_req_any && (dc_is_clint || dc_is_plic);

  wire                   dc_miss_vic   = !dc_val0_r[dc_set] ? 1'b0 :
                                         (!dc_val1_r[dc_set] ? 1'b1 : dc_lru_r[dc_set]);
  wire                   dc_vic_dirty  = dc_miss_vic ? (dc_val1_r[dc_set] && dc_dirty1_r[dc_set])
                                                     : (dc_val0_r[dc_set] && dc_dirty0_r[dc_set]);
  wire [DC_TAG_BITS-1:0] dc_vic_tag    = dc_miss_vic ? dc_tag1[dc_set] : dc_tag0[dc_set];

  // Stall DC miss launch if it needs WB buffer while WB is busy, writes a line currently in WB,
  // or performs an uncached write while WB is busy
  wire dc_miss_stall_wb = (dc_is_ram && ((d_we_cur && dc_wb_match) || (dc_vic_dirty && wb_busy))) ||
                          (!dc_is_ram && d_we_cur && wb_busy);
  wire dc_miss_launch   = d_req_any && !dc_onchip && !dc_fast_hit && !dc_wb_rd_hit && !dc_miss_stall_wb;
  wire dc_enter_refill  = dc_miss_launch && dc_is_ram;
  wire dc_enter_wb      = dc_enter_refill && dc_vic_dirty;
  wire dc_enter_unc_ar  = dc_miss_launch && !dc_is_ram && !d_we_cur;
  wire dc_enter_unc_aw  = dc_miss_launch && !dc_is_ram &&  d_we_cur;

  assign onchip_clint_req = d_req_any && dc_is_clint;
  assign onchip_plic_req  = d_req_any && dc_is_plic;
  assign onchip_we        = d_we_cur;
  assign onchip_addr_w    = d_pa_cur[21:2];
  assign onchip_wdata     = d_wdata_cur;

  // =========================================================================
  // Completion & Handshake Wires
  // =========================================================================
  wire [DC_IDX_BITS-1:0] dc_r_set    = dc_pa_r[4+DC_IDX_BITS:5];
  wire [2:0]             dc_r_woff   = dc_pa_r[4:2];
  wire [IC_IDX_BITS-1:0] ic_r_set    = ic_req_pa_r[4+IC_IDX_BITS:5];

  wire ic_r_last_fire = ic_ar_grant && (ic_state_r == IC_R) && io_master_rvalid &&
                        (ic_req_cached_r ? (io_master_rlast || (ic_beat_r == 3'd7)) : 1'b1);
  wire ic_r_err_final = ic_err_acc_r || (io_master_rresp != 2'b00);

  wire pf_r_last_fire = pf_ar_grant && (pf_state_r == PF_R) && io_master_rvalid &&
                        (io_master_rlast || (pf_beat_r == 3'd7));

  wire dc_refill_last = dc_ar_grant && (dc_state_r == DC_REFILL_R) && io_master_rvalid &&
                        (io_master_rlast || (dc_beat_r == 3'd7));
  // Critical-word early restart for loads & PTW only; write-allocate store misses
  // wait for dc_refill_last so a trailing-beat bus error never silently drops a committed store.
  wire dc_refill_crit_fire = dc_ar_grant && (dc_state_r == DC_REFILL_R) && io_master_rvalid &&
                             !dc_we_r && !dc_resp_sent_r && (dc_beat_r == dc_r_woff);
  wire dc_refill_st_done   = dc_refill_last && dc_we_r;
  wire dc_unc_r_fire  = dc_ar_grant && (dc_state_r == DC_UNC_R) && io_master_rvalid;
  wire dc_unc_b_fire  = unc_aw_grant && (dc_state_r == DC_UNC_B) && io_master_bvalid;
  wire wb_b_fire      = wb_aw_grant && (wb_state_r == WB_B) && io_master_bvalid;
  wire flush_b_fire   = flush_aw_grant && (dc_state_r == DC_FLUSH_B) && io_master_bvalid;

  // ICache miss hazard (including same-cycle DCache dirty eviction) & next-line prefetch candidate
  wire         ic_wb_hazard   = (wb_busy && ic_is_ram && (wb_line_r == ic_line)) ||
                                (dc_enter_wb && ic_is_ram && ({dc_vic_tag, dc_set} == ic_line));
  wire         ic_miss_launch = (ic_state_r == IC_IDLE) && ic_req && !ic_cancel && !fencei_req &&
                                !ic_fast_hit && !ic_pf_inflight_match && !ic_wb_hazard;

  wire         pf_trig_ic_hit = ic_way_hit || (ic_pf_hit && (ic_state_r == IC_IDLE));
  wire         pf_trig_ic_fin = ic_r_last_fire && ic_req_cached_r && !ic_r_err_final;
  wire [26:0]            pf_base_line   = pf_trig_ic_hit ? ic_line : ic_req_pa_r[31:5];
  wire [26:0]            pf_cand_line   = pf_base_line + 27'd1;
  wire [IC_IDX_BITS-1:0] pf_cand_set    = pf_cand_line[IC_IDX_BITS-1:0];
  wire [IC_TAG_BITS-1:0] pf_cand_tag    = pf_cand_line[26:IC_IDX_BITS];
  wire                   pf_cand_in_ic  = (ic_val0_r[pf_cand_set] && (ic_tag0[pf_cand_set] == pf_cand_tag)) ||
                                          (ic_val1_r[pf_cand_set] && (ic_tag1[pf_cand_set] == pf_cand_tag)) ||
                                          (ic_r_last_fire && ic_req_cached_r && !ic_r_err_final &&
                                           (pf_cand_line == ic_req_pa_r[31:5]));
  wire                   pf_cand_in_pf  = pf_valid_r && (pf_line_r == pf_cand_line) && !ic_pf_hit;
  wire                   pf_cand_in_wb  = wb_busy && (wb_line_r == pf_cand_line);
  wire                   pf_cand_ok     = (pf_trig_ic_hit || pf_trig_ic_fin) && (pf_base_line[6:0] != 7'h7F) &&
                                          !pf_cand_in_ic && !pf_cand_in_pf && !pf_cand_in_wb &&
                                          (pf_state_r == PF_IDLE) && !fencei_req;

  wire [DC_IDX_BITS-1:0] fl_set         = dc_flush_idx_r[DC_IDX_BITS-1:0];
  wire                   fl_way         = dc_flush_idx_r[DC_IDX_BITS];
  wire [DC_TAG_BITS-1:0] fl_tag         = fl_way ? dc_tag1[fl_set] : dc_tag0[fl_set];
  wire                   fl_is_dirty    = fl_way ? (dc_val1_r[fl_set] && dc_dirty1_r[fl_set])
                                                 : (dc_val0_r[fl_set] && dc_dirty0_r[fl_set]);
  wire [31:0]            fl_wdata       = get_line_word(fl_way ? dc_data1[fl_set] : dc_data0[fl_set], dc_beat_r);
  wire [31:0]            wb_wdata       = get_line_word(wb_data_r, wb_beat_r);
  wire [2:0]             dc_unc_axi_size= ((dc_size_r == 2'd1) && (dc_pa_r[1:0] == 2'b01)) ? 3'd2 : {1'b0, dc_size_r};
  wire [31:0]            dc_unc_axi_addr= (dc_unc_axi_size == 3'd2) ? {dc_pa_r[31:2], 2'b00} :
                                          (dc_unc_axi_size == 3'd1) ? {dc_pa_r[31:1], 1'b0}  : dc_pa_r;

  // AMBA AXI4 §A3.3.1 independent AW / W handshake tracking for WB, UNC, and FLUSH writes
  wire wb_aw_fire         = wb_aw_grant    && (wb_state_r == WB_AW)       && !wb_aw_done_r && io_master_awready;
  wire wb_w_fire          = wb_aw_grant    && (wb_state_r == WB_AW)       && !wb_w_done_r  && io_master_wready;
  wire wb_aw_done_next    = wb_aw_done_r   || wb_aw_fire;
  wire wb_w_done_next     = wb_w_done_r    || (wb_w_fire && (wb_beat_r == 3'd7));

  wire unc_aw_fire        = unc_aw_grant   && (dc_state_r == DC_UNC_AW)   && !dc_aw_done_r && io_master_awready;
  wire unc_w_fire         = unc_aw_grant   && (dc_state_r == DC_UNC_AW)   && !dc_w_done_r  && io_master_wready;
  wire unc_aw_done_next   = dc_aw_done_r   || unc_aw_fire;
  wire unc_w_done_next    = dc_w_done_r    || unc_w_fire;

  wire flush_aw_fire      = flush_aw_grant && (dc_state_r == DC_FLUSH_AW) && !dc_aw_done_r && io_master_awready;
  wire flush_w_fire       = flush_aw_grant && (dc_state_r == DC_FLUSH_AW) && !dc_w_done_r  && io_master_wready;
  wire flush_aw_done_next = dc_aw_done_r   || flush_aw_fire;
  wire flush_w_done_next  = dc_w_done_r    || (flush_w_fire && (dc_beat_r == 3'd7));

  // Next-cycle Read Arbiter Demand & Prefetch Launch Gating
  wire ar_free_next = (ar_owner_r == AR_NONE) ||
                      (dc_ar_grant && (dc_refill_last || dc_unc_r_fire)) ||
                      ic_r_last_fire ||
                      pf_r_last_fire;

  wire dc_ar_next = (dc_state_r == DC_REFILL_AR) || (dc_state_r == DC_UNC_AR) ||
                    ((dc_state_r == DC_REFILL_R) && !dc_refill_last) ||
                    ((dc_state_r == DC_UNC_R)    && !dc_unc_r_fire) ||
                    dc_enter_refill || dc_enter_unc_ar;
  wire ic_ar_next = (ic_state_r == IC_AR) ||
                    ((ic_state_r == IC_R) && !ic_r_last_fire) ||
                    ic_miss_launch;
  wire pf_launch  = pf_cand_ok && ar_free_next && !dc_ar_next && !ic_ar_next;
  wire pf_ar_next = (pf_state_r == PF_AR) ||
                    ((pf_state_r == PF_R) && !pf_r_last_fire) ||
                    pf_launch;

  // Next-cycle Write Arbiter Demand
  wire aw_free_next   = (aw_owner_r == AW_NONE) || wb_b_fire || dc_unc_b_fire || flush_b_fire;
  wire dc_enter_flush = (dc_state_r == DC_FLUSH_SCAN) && fl_is_dirty;
  wire wb_aw_next     = (wb_state_r == WB_AW) ||
                        ((wb_state_r == WB_B) && !wb_b_fire) || dc_enter_wb;
  wire unc_aw_next    = (dc_state_r == DC_UNC_AW) ||
                        ((dc_state_r == DC_UNC_B) && !dc_unc_b_fire) || dc_enter_unc_aw;
  wire flush_aw_next  = (dc_state_r == DC_FLUSH_AW) ||
                        ((dc_state_r == DC_FLUSH_B) && !flush_b_fire) || dc_enter_flush;

  // =========================================================================
  // Drive AXI4 Master Request & Ready Channels
  // =========================================================================
  assign io_master_rready = (dc_ar_grant && ((dc_state_r == DC_REFILL_R) || (dc_state_r == DC_UNC_R))) ||
                            (ic_ar_grant && (ic_state_r == IC_R)) ||
                            (pf_ar_grant && (pf_state_r == PF_R));
  assign io_master_bready = (wb_aw_grant    && (wb_state_r == WB_B)) ||
                            (unc_aw_grant   && (dc_state_r == DC_UNC_B)) ||
                            (flush_aw_grant && (dc_state_r == DC_FLUSH_B));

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

    // Independent Read Channel (AR)
    if (dc_ar_grant) begin
      if (dc_state_r == DC_REFILL_AR) begin
        io_master_arvalid = 1'b1;
        io_master_araddr  = {dc_pa_r[31:5], 5'b00000};
        io_master_arlen   = 8'd7;
        io_master_arsize  = 3'd2;
        io_master_arburst = 2'b01;
      end else if (dc_state_r == DC_UNC_AR) begin
        io_master_arvalid = 1'b1;
        io_master_araddr  = dc_unc_axi_addr;
        io_master_arlen   = 8'd0;
        io_master_arsize  = dc_unc_axi_size;
        io_master_arburst = 2'b01;
      end
    end else if (ic_ar_grant) begin
      if (ic_state_r == IC_AR) begin
        io_master_arvalid = 1'b1;
        io_master_araddr  = ic_req_cached_r ? {ic_req_pa_r[31:5], 5'b00000} : ic_req_pa_r;
        io_master_arlen   = ic_req_cached_r ? 8'd7 : 8'd0;
        io_master_arsize  = 3'd2;
        io_master_arburst = 2'b01;
      end
    end else if (pf_ar_grant) begin
      if (pf_state_r == PF_AR) begin
        io_master_arvalid = 1'b1;
        io_master_araddr  = {pf_req_line_r, 5'b00000};
        io_master_arlen   = 8'd7;
        io_master_arsize  = 3'd2;
        io_master_arburst = 2'b01;
      end
    end

    // Independent Write Channel (AW + W asserted simultaneously per AMBA AXI4 §A3.3.1)
    if (wb_aw_grant) begin
      if (wb_state_r == WB_AW) begin
        if (!wb_aw_done_r) begin
          io_master_awvalid = 1'b1;
          io_master_awaddr  = {wb_line_r, 5'b00000};
          io_master_awlen   = 8'd7;
          io_master_awsize  = 3'd2;
          io_master_awburst = 2'b01;
        end
        if (!wb_w_done_r) begin
          io_master_wvalid  = 1'b1;
          io_master_wdata   = wb_wdata;
          io_master_wstrb   = 4'b1111;
          io_master_wlast   = (wb_beat_r == 3'd7);
        end
      end
    end else if (unc_aw_grant) begin
      if (dc_state_r == DC_UNC_AW) begin
        if (!dc_aw_done_r) begin
          io_master_awvalid = 1'b1;
          io_master_awaddr  = dc_unc_axi_addr;
          io_master_awlen   = 8'd0;
          io_master_awsize  = dc_unc_axi_size;
          io_master_awburst = 2'b01;
        end
        if (!dc_w_done_r) begin
          io_master_wvalid  = 1'b1;
          io_master_wdata   = dc_wdata_r;
          io_master_wstrb   = dc_wstrb_r;
          io_master_wlast   = 1'b1;
        end
      end
    end else if (flush_aw_grant) begin
      if (dc_state_r == DC_FLUSH_AW) begin
        if (!dc_aw_done_r) begin
          io_master_awvalid = 1'b1;
          io_master_awaddr  = {fl_tag, fl_set, 5'b00000};
          io_master_awlen   = 8'd7;
          io_master_awsize  = 3'd2;
          io_master_awburst = 2'b01;
        end
        if (!dc_w_done_r) begin
          io_master_wvalid  = 1'b1;
          io_master_wdata   = fl_wdata;
          io_master_wstrb   = 4'b1111;
          io_master_wlast   = (dc_beat_r == 3'd7);
        end
      end
    end
  end

  // =========================================================================
  // Combinational Responses to ICache, DCache, PTW, and fence.i
  // =========================================================================
  always @(*) begin
    ic_valid      = 1'b0;
    ic_rdata      = 32'd0;
    ic_next_valid = 1'b0;
    ic_rdata_hi   = 32'd0;
    ic_err        = 1'b0;
    if (ic_fast_hit) begin
      ic_valid      = 1'b1;
      ic_rdata      = get_line_word(ic_hit_line, ic_woff);
      ic_next_valid = (ic_woff != 3'd7);
      ic_rdata_hi   = get_line_word(ic_hit_line, ic_woff_p1);
      ic_err        = 1'b0;
    end else if (ic_fill_buf_hit) begin
      ic_valid      = 1'b1;
      ic_rdata      = get_line_word(ic_fill_line_r, ic_woff);
      ic_next_valid = (ic_woff != 3'd7) &&
                      (ic_fill_mask_r[ic_woff_p1] ||
                       (ic_ar_grant && io_master_rvalid && (io_master_rresp == 2'b00) && (ic_beat_r == ic_woff_p1)));
      ic_rdata_hi   = ic_fill_mask_r[ic_woff_p1] ? get_line_word(ic_fill_line_r, ic_woff_p1) : io_master_rdata;
      ic_err        = 1'b0;
    end else if (ic_fill_stream_hit) begin
      ic_valid      = 1'b1;
      ic_rdata      = io_master_rdata;
      ic_next_valid = 1'b0;
      ic_rdata_hi   = 32'd0;
      ic_err        = (io_master_rresp != 2'b00);
    end else if (ic_unc_resp_hit) begin
      ic_valid      = 1'b1;
      ic_rdata      = io_master_rdata;
      ic_next_valid = 1'b0;
      ic_rdata_hi   = 32'd0;
      ic_err        = (io_master_rresp != 2'b00);
    end
  end

  reg        d_resp_valid;
  reg [31:0] d_resp_rdata;
  reg        d_resp_err;
  reg        d_resp_is_ptw;

  wire [31:0] dc_hit_word = get_line_word(dc_hit0 ? dc_data0[dc_set] : dc_data1[dc_set], dc_woff);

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
    end else if (dc_wb_rd_hit) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = get_line_word(wb_data_r, dc_woff);
      d_resp_err    = 1'b0;
      d_resp_is_ptw = d_sel_ptw;
    end else if (dc_fast_hit) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = dc_hit_word;
      d_resp_err    = 1'b0;
      d_resp_is_ptw = d_sel_ptw;
    end else if (dc_refill_crit_fire) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = io_master_rdata;
      d_resp_err    = (io_master_rresp != 2'b00);
      d_resp_is_ptw = dc_is_ptw_r;
    end else if (dc_refill_st_done) begin
      d_resp_valid  = 1'b1;
      d_resp_rdata  = 32'd0;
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
  // Sequential Cache, Prefetch, Write Buffer, Arbiter & Perf Updates
  // =========================================================================
  wire [31:0] dc_refill_wval = (dc_we_r && (dc_beat_r == dc_r_woff))
                               ? merge_bytes(io_master_rdata, dc_wdata_r, dc_wstrb_r)
                               : io_master_rdata;

  integer ci;
  always @(posedge clock) begin
    if (reset) begin
      ic_val0_r       <= {IC_SETS{1'b0}};
      ic_val1_r       <= {IC_SETS{1'b0}};
      ic_lru_r        <= {IC_SETS{1'b0}};
      ic_state_r      <= IC_IDLE;
      ic_req_pa_r     <= 32'd0;
      ic_req_cached_r <= 1'b0;
      ic_vic_way_r    <= 1'b0;
      ic_beat_r       <= 3'd0;
      ic_fill_line_r  <= 256'd0;
      ic_fill_mask_r  <= 8'd0;
      ic_first_resp_r <= 1'b0;
      ic_err_acc_r    <= 1'b0;
      ic_aborted_r    <= 1'b0;

      pf_state_r      <= PF_IDLE;
      pf_valid_r      <= 1'b0;
      pf_line_r       <= 27'd0;
      pf_req_line_r   <= 27'd0;
      pf_beat_r       <= 3'd0;
      pf_err_r        <= 1'b0;
      pf_data_r       <= 256'd0;

      dc_val0_r       <= {DC_SETS{1'b0}};
      dc_val1_r       <= {DC_SETS{1'b0}};
      dc_dirty0_r     <= {DC_SETS{1'b0}};
      dc_dirty1_r     <= {DC_SETS{1'b0}};
      dc_lru_r        <= {DC_SETS{1'b0}};
      dc_state_r      <= DC_IDLE;
      dc_is_ptw_r     <= 1'b0;
      dc_we_r         <= 1'b0;
      dc_pa_r         <= 32'd0;
      dc_wdata_r      <= 32'd0;
      dc_wstrb_r      <= 4'd0;
      dc_size_r       <= 2'd2;
      dc_vic_way_r    <= 1'b0;
      dc_beat_r       <= 3'd0;
      dc_aw_done_r    <= 1'b0;
      dc_w_done_r     <= 1'b0;
      dc_resp_sent_r  <= 1'b0;
      dc_err_acc_r    <= 1'b0;
      dc_flush_idx_r  <= {(DC_IDX_BITS+1){1'b0}};

      wb_state_r      <= WB_IDLE;
      wb_line_r       <= 27'd0;
      wb_data_r       <= 256'd0;
      wb_beat_r       <= 3'd0;
      wb_aw_done_r    <= 1'b0;
      wb_w_done_r     <= 1'b0;

      ar_owner_r      <= AR_NONE;
      aw_owner_r      <= AW_NONE;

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

      for (ci = 0; ci < IC_SETS; ci = ci + 1) begin
        ic_tag0[ci] <= {IC_TAG_BITS{1'b0}};
        ic_tag1[ci] <= {IC_TAG_BITS{1'b0}};
      end
      for (ci = 0; ci < DC_SETS; ci = ci + 1) begin
        dc_tag0[ci] <= {DC_TAG_BITS{1'b0}};
        dc_tag1[ci] <= {DC_TAG_BITS{1'b0}};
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
      // Independent Zero-Wait AXI4 Read & Write Arbiter Ownership
      // ---------------------------------------------------------------------
      if (ar_free_next) begin
        if (dc_ar_next)      ar_owner_r <= AR_DC;
        else if (ic_ar_next) ar_owner_r <= AR_IC;
        else if (pf_ar_next) ar_owner_r <= AR_PF;
        else                 ar_owner_r <= AR_NONE;
      end

      if (aw_free_next) begin
        if (wb_aw_next)         aw_owner_r <= AW_WB;
        else if (unc_aw_next)   aw_owner_r <= AW_UNC;
        else if (flush_aw_next) aw_owner_r <= AW_FLUSH;
        else                    aw_owner_r <= AW_NONE;
      end

      // ---------------------------------------------------------------------
      // 1-Line Non-Blocking DCache Write Buffer FSM
      // ---------------------------------------------------------------------
      case (wb_state_r)
        WB_IDLE: begin
          if (dc_enter_wb) begin
            wb_line_r    <= {dc_vic_tag, dc_set};
            wb_data_r    <= dc_miss_vic ? dc_data1[dc_set] : dc_data0[dc_set];
            wb_beat_r    <= 3'd0;
            wb_aw_done_r <= 1'b0;
            wb_w_done_r  <= 1'b0;
            wb_state_r   <= WB_AW;
          end
        end

        WB_AW: begin
          if (wb_aw_fire) wb_aw_done_r <= 1'b1;
          if (wb_w_fire) begin
            if (wb_beat_r == 3'd7) wb_w_done_r <= 1'b1;
            else                   wb_beat_r   <= wb_beat_r + 3'd1;
          end
          if (wb_aw_done_next && wb_w_done_next) begin
            wb_state_r <= WB_B;
          end
        end

        WB_B: begin
          if (wb_b_fire) begin
            wb_state_r <= WB_IDLE;
          end
        end

        default: wb_state_r <= WB_IDLE;
      endcase

      // ---------------------------------------------------------------------
      // 1-Line Next-Line ICache Prefetch Buffer FSM
      // ---------------------------------------------------------------------
      case (pf_state_r)
        PF_IDLE: begin
          if (pf_launch) begin
            pf_valid_r    <= 1'b0;
            pf_req_line_r <= pf_cand_line;
            pf_beat_r     <= 3'd0;
            pf_err_r      <= 1'b0;
            pf_state_r    <= PF_AR;
          end else if (ic_pf_hit && (ic_state_r == IC_IDLE)) begin
            // Line promoted into ICache below; clear stream buffer so next line can prefetch
            pf_valid_r <= 1'b0;
          end
        end

        PF_AR: begin
          if (pf_ar_grant && io_master_arready) begin
            pf_beat_r  <= 3'd0;
            pf_state_r <= PF_R;
          end
        end

        PF_R: begin
          if (pf_ar_grant && io_master_rvalid) begin
            if (io_master_rresp != 2'b00) pf_err_r <= 1'b1;
            pf_data_r <= set_line_word(pf_data_r, pf_beat_r, io_master_rdata);
            if (pf_r_last_fire) begin
              if (!(pf_err_r || (io_master_rresp != 2'b00)) && !fencei_req) begin
                pf_valid_r <= 1'b1;
                pf_line_r  <= pf_req_line_r;
              end else begin
                pf_valid_r <= 1'b0;
              end
              pf_state_r <= PF_IDLE;
            end else begin
              pf_beat_r <= pf_beat_r + 3'd1;
            end
          end
        end

        default: pf_state_r <= PF_IDLE;
      endcase

      // ---------------------------------------------------------------------
      // ICache Demand FSM (with Hit-Under-Miss & Streaming Early Restart)
      // ---------------------------------------------------------------------
      // Hit counters & LRU update work even while an older IC refill drains in background
      if (ic_way_hit) begin
        if (!(ic_r_last_fire && ic_req_cached_r && (ic_set == ic_r_set))) begin
          ic_lru_r[ic_set] <= ic_hit0 ? 1'b1 : 1'b0;
        end
        perf_icache_hits <= perf_icache_hits + 64'd1;
      end else if (ic_pf_hit) begin
        perf_icache_hits <= perf_icache_hits + 64'd1;
        if (ic_state_r == IC_IDLE) begin
          // Promote prefetched line into ICache victim way on 1-cycle hit
          if (ic_pf_prom_vic == 1'b0) begin
            ic_data0[ic_set]  <= pf_data_r;
            ic_tag0[ic_set]   <= ic_tag;
            ic_val0_r[ic_set] <= 1'b1;
            ic_lru_r[ic_set]  <= 1'b1;
          end else begin
            ic_data1[ic_set]  <= pf_data_r;
            ic_tag1[ic_set]   <= ic_tag;
            ic_val1_r[ic_set] <= 1'b1;
            ic_lru_r[ic_set]  <= 1'b0;
          end
        end
      end else if (ic_fill_buf_hit || ic_fill_stream_hit) begin
        if (ic_first_resp_r) begin
          perf_icache_hits <= perf_icache_hits + 64'd1;
        end else begin
          ic_first_resp_r <= 1'b1;
        end
      end

      case (ic_state_r)
        IC_IDLE: begin
          if (ic_miss_launch) begin
            ic_req_pa_r     <= {ic_paddr_w, 2'b00};
            ic_req_cached_r <= ic_is_ram;
            ic_vic_way_r    <= ic_pf_prom_vic;
            ic_beat_r       <= 3'd0;
            ic_fill_line_r  <= 256'd0;
            ic_fill_mask_r  <= 8'd0;
            ic_first_resp_r <= 1'b0;
            ic_err_acc_r    <= 1'b0;
            ic_aborted_r    <= 1'b0;
            ic_state_r      <= IC_AR;
            if (ic_is_ram) perf_icache_misses <= perf_icache_misses + 64'd1;
          end
        end

        IC_AR: begin
          if (ic_cancel) ic_aborted_r <= 1'b1;
          if (ic_ar_grant && io_master_arready) begin
            if (ic_req_cached_r) begin
              if (ic_vic_way_r == 1'b0) ic_val0_r[ic_r_set] <= 1'b0;
              else                      ic_val1_r[ic_r_set] <= 1'b0;
            end
            ic_beat_r      <= 3'd0;
            ic_fill_mask_r <= 8'd0;
            ic_state_r     <= IC_R;
          end
        end

        IC_R: begin
          if (ic_cancel) ic_aborted_r <= 1'b1;
          if (ic_ar_grant && io_master_rvalid) begin
            if (io_master_rresp != 2'b00) ic_err_acc_r <= 1'b1;
            if (ic_req_cached_r) begin
              ic_fill_line_r            <= set_line_word(ic_fill_line_r, ic_beat_r, io_master_rdata);
              ic_fill_mask_r[ic_beat_r] <= 1'b1;
            end
            if (ic_r_last_fire) begin
              if (ic_req_cached_r) begin
                if (!ic_r_err_final) begin
                  if (ic_vic_way_r == 1'b0) begin
                    ic_data0[ic_r_set]  <= set_line_word(ic_fill_line_r, ic_beat_r, io_master_rdata);
                    ic_tag0[ic_r_set]   <= ic_req_pa_r[31:5+IC_IDX_BITS];
                    ic_val0_r[ic_r_set] <= 1'b1;
                    ic_lru_r[ic_r_set]  <= 1'b1;
                  end else begin
                    ic_data1[ic_r_set]  <= set_line_word(ic_fill_line_r, ic_beat_r, io_master_rdata);
                    ic_tag1[ic_r_set]   <= ic_req_pa_r[31:5+IC_IDX_BITS];
                    ic_val1_r[ic_r_set] <= 1'b1;
                    ic_lru_r[ic_r_set]  <= 1'b0;
                  end
                end else begin
                  if (ic_vic_way_r == 1'b0) ic_val0_r[ic_r_set] <= 1'b0;
                  else                      ic_val1_r[ic_r_set] <= 1'b0;
                end
              end
              ic_fill_mask_r <= 8'd0;
              ic_state_r     <= IC_IDLE;
            end else begin
              ic_beat_r <= ic_beat_r + 3'd1;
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
            // Wait until WB buffer, in-flight ICache demand, and ICache prefetch settle
            if (!wb_busy && (ic_state_r == IC_IDLE) && (pf_state_r == PF_IDLE)) begin
              pf_valid_r     <= 1'b0;
              dc_flush_idx_r <= {(DC_IDX_BITS+1){1'b0}};
              dc_state_r     <= DC_FLUSH_SCAN;
            end
          end else if (dc_wb_rd_hit) begin
            perf_dcache_hits <= perf_dcache_hits + 64'd1;
          end else if (dc_fast_hit) begin
            perf_dcache_hits <= perf_dcache_hits + 64'd1;
            dc_lru_r[dc_set] <= dc_hit0 ? 1'b1 : 1'b0;
            if (d_we_cur) begin
              if (dc_hit0) begin
                dc_data0[dc_set]    <= set_line_word(dc_data0[dc_set], dc_woff,
                                         merge_bytes(dc_hit_word, d_wdata_cur, d_wstrb_cur));
                dc_dirty0_r[dc_set] <= 1'b1;
              end else begin
                dc_data1[dc_set]    <= set_line_word(dc_data1[dc_set], dc_woff,
                                         merge_bytes(dc_hit_word, d_wdata_cur, d_wstrb_cur));
                dc_dirty1_r[dc_set] <= 1'b1;
              end
            end
          end else if (dc_miss_launch) begin
            dc_is_ptw_r  <= d_sel_ptw;
            dc_we_r      <= d_we_cur;
            dc_pa_r      <= d_pa_cur;
            dc_wdata_r   <= d_wdata_cur;
            dc_wstrb_r   <= d_wstrb_cur;
            dc_size_r      <= d_size_cur;
            dc_beat_r      <= 3'd0;
            dc_aw_done_r   <= 1'b0;
            dc_w_done_r    <= 1'b0;
            dc_resp_sent_r <= 1'b0;
            dc_err_acc_r   <= 1'b0;
            if (dc_is_ram) begin
              perf_dcache_misses <= perf_dcache_misses + 64'd1;
              dc_vic_way_r       <= dc_miss_vic;
              // Victim immediately invalidated (dirty data already copied to WB buffer above)
              if (dc_miss_vic == 1'b0) begin
                dc_val0_r[dc_set]   <= 1'b0;
                dc_dirty0_r[dc_set] <= 1'b0;
              end else begin
                dc_val1_r[dc_set]   <= 1'b0;
                dc_dirty1_r[dc_set] <= 1'b0;
              end
              dc_state_r <= DC_REFILL_AR;
            end else begin
              dc_state_r <= d_we_cur ? DC_UNC_AW : DC_UNC_AR;
            end
          end
        end

        DC_REFILL_AR: begin
          if (dc_ar_grant && io_master_arready) begin
            dc_beat_r  <= 3'd0;
            dc_state_r <= DC_REFILL_R;
          end
        end

        DC_REFILL_R: begin
          if (dc_ar_grant && io_master_rvalid) begin
            if (io_master_rresp != 2'b00) dc_err_acc_r <= 1'b1;
            if (dc_refill_crit_fire) begin
              dc_resp_sent_r <= 1'b1;
            end
            if (dc_vic_way_r == 1'b0) begin
              dc_data0[dc_r_set] <= set_line_word(dc_data0[dc_r_set], dc_beat_r, dc_refill_wval);
            end else begin
              dc_data1[dc_r_set] <= set_line_word(dc_data1[dc_r_set], dc_beat_r, dc_refill_wval);
            end

            if (dc_refill_last) begin
              if (!(dc_err_acc_r || (io_master_rresp != 2'b00))) begin
                if (dc_vic_way_r == 1'b0) begin
                  dc_tag0[dc_r_set]     <= dc_pa_r[31:5+DC_IDX_BITS];
                  dc_val0_r[dc_r_set]   <= 1'b1;
                  dc_dirty0_r[dc_r_set] <= dc_we_r;
                  dc_lru_r[dc_r_set]    <= 1'b1;
                end else begin
                  dc_tag1[dc_r_set]     <= dc_pa_r[31:5+DC_IDX_BITS];
                  dc_val1_r[dc_r_set]   <= 1'b1;
                  dc_dirty1_r[dc_r_set] <= dc_we_r;
                  dc_lru_r[dc_r_set]    <= 1'b0;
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
              dc_beat_r <= dc_beat_r + 3'd1;
            end
          end
        end

        DC_UNC_AR: begin
          if (dc_ar_grant && io_master_arready) begin
            dc_state_r <= DC_UNC_R;
          end
        end

        DC_UNC_R: begin
          if (dc_unc_r_fire) begin
            dc_state_r <= DC_IDLE;
          end
        end

        DC_UNC_AW: begin
          if (unc_aw_fire) dc_aw_done_r <= 1'b1;
          if (unc_w_fire)  dc_w_done_r  <= 1'b1;
          if (unc_aw_done_next && unc_w_done_next) begin
            dc_state_r <= DC_UNC_B;
          end
        end

        DC_UNC_B: begin
          if (dc_unc_b_fire) begin
            dc_state_r <= DC_IDLE;
          end
        end

        // fence.i: writeback all dirty DCache lines & invalidate entire ICache + Prefetch buffer
        DC_FLUSH_SCAN: begin
          if (fl_is_dirty) begin
            dc_beat_r    <= 3'd0;
            dc_aw_done_r <= 1'b0;
            dc_w_done_r  <= 1'b0;
            dc_state_r   <= DC_FLUSH_AW;
          end else if (dc_flush_idx_r == DC_FLUSH_LAST) begin
            ic_val0_r  <= {IC_SETS{1'b0}};
            ic_val1_r  <= {IC_SETS{1'b0}};
            pf_valid_r <= 1'b0;
            dc_state_r <= DC_FLUSH_DONE;
          end else begin
            dc_flush_idx_r <= dc_flush_idx_r + DC_FLUSH_ONE;
          end
        end

        DC_FLUSH_AW: begin
          if (flush_aw_fire) dc_aw_done_r <= 1'b1;
          if (flush_w_fire) begin
            if (dc_beat_r == 3'd7) dc_w_done_r <= 1'b1;
            else                   dc_beat_r   <= dc_beat_r + 3'd1;
          end
          if (flush_aw_done_next && flush_w_done_next) begin
            dc_state_r <= DC_FLUSH_B;
          end
        end

        DC_FLUSH_B: begin
          if (flush_b_fire) begin
            if (fl_way) dc_dirty1_r[fl_set] <= 1'b0;
            else        dc_dirty0_r[fl_set] <= 1'b0;
            if (dc_flush_idx_r == DC_FLUSH_LAST) begin
              ic_val0_r  <= {IC_SETS{1'b0}};
              ic_val1_r  <= {IC_SETS{1'b0}};
              pf_valid_r <= 1'b0;
              dc_state_r <= DC_FLUSH_DONE;
            end else begin
              dc_flush_idx_r <= dc_flush_idx_r + DC_FLUSH_ONE;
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
