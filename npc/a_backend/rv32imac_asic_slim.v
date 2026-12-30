// Embedded 55nm ASIC Slim Wrapper for Stage A Linux-Booting RV32IMAC + Sv32 Core Complex
// Integrates:
//   - rv32imac_core       (5-stage RV32IMAC + M/S/U + RVC decoder + Opt-2 rv32e_muldiv +
//                          Slim Tournament BHT [16 Gshare / 16 Bimodal / 16 Chooser] +
//                          4-entry ASID/Priv BTB + 4-entry Spec/Checkpointed RAS)
//   - rv32imac_mmu        (4-entry I-TLB + 4-entry D-TLB + NRU + selective sfence.vma + Sv32 PTW)
//   - rv32imac_plic_clint (on-chip CLINT @ 0x0200_0000 + 32-source PLIC @ 0x0C00_0000)
// Exposes clean external ICache, DCache/MMIO, PTW memory, fence.i, and IRQ ports
// without the behavioral FF cache arrays (which map to foundry SRAM macros in silicon)
// and without DiffTest dbg_*/perf_* taps.
module rv32imac_asic_slim #(
  parameter integer CLINT_DIV          = 8,
  parameter integer BTB_ENTRIES        = 4,
  parameter integer BHT_GSHARE_ENTRIES = 16,
  parameter integer BHT_BIMOD_ENTRIES  = 16,
  parameter integer RAS_ENTRIES        = 4,
  parameter integer TLB_ENTRIES        = 4
) (
  input         clock,
  input         reset,

  // External level-triggered IRQ lines into on-chip PLIC (bit 10 = UART)
  input  [31:1] io_ext_irq,

  // External ICache interface (physical word address from I-TLB)
  output        io_ic_req,
  output [31:2] io_ic_paddr_w,
  output        io_ic_cancel,
  input         io_ic_valid,
  input  [31:0] io_ic_rdata,
  input         io_ic_next_valid,
  input  [31:0] io_ic_rdata_hi,
  input         io_ic_err,

  // External DCache / external MMIO interface (non-CLINT, non-PLIC physical accesses)
  output        io_dc_req,
  output        io_dc_we,
  output [31:0] io_dc_paddr,
  output [31:0] io_dc_wdata,
  output [3:0]  io_dc_wstrb,
  output [1:0]  io_dc_size,
  input         io_dc_valid,
  input  [31:0] io_dc_rdata,
  input         io_dc_err,

  // External PTW memory read interface (for coherent PTE lookup in external DCache/bus)
  output        io_ptw_req,
  output [31:0] io_ptw_addr,
  input         io_ptw_valid,
  input  [31:0] io_ptw_rdata,
  input         io_ptw_err,

  // fence.i cache synchronization handshake
  output        io_fencei_req,
  input         io_fencei_done
);

  // Address map check matching rv32imac_top.v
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

  // Core <-> MMU wires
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

  // Core data port <-> on-chip CLINT/PLIC + external DCache mux
  wire        core_dc_req;
  wire        core_dc_we;
  wire [31:0] core_dc_paddr;
  wire [31:0] core_dc_wdata;
  wire [3:0]  core_dc_wstrb;
  wire [1:0]  core_dc_size;
  wire        core_dc_paddr_ok = is_valid_hi(core_dc_paddr[31:8]);

  wire        dc_is_clint = is_clint_hi(core_dc_paddr[31:16]);
  wire        dc_is_plic  = is_plic_hi(core_dc_paddr[31:22]);
  wire        dc_onchip   = core_dc_req && (dc_is_clint || dc_is_plic);

  wire [31:0] onchip_rdata;
  wire        core_dc_valid = dc_onchip ? 1'b1         : io_dc_valid;
  wire [31:0] core_dc_rdata = dc_onchip ? onchip_rdata : io_dc_rdata;
  wire        core_dc_err   = dc_onchip ? 1'b0         : io_dc_err;

  assign io_dc_req   = core_dc_req && !dc_onchip;
  assign io_dc_we    = core_dc_we;
  assign io_dc_paddr = core_dc_paddr;
  assign io_dc_wdata = core_dc_wdata;
  assign io_dc_wstrb = core_dc_wstrb;
  assign io_dc_size  = core_dc_size;

  // CLINT/PLIC -> Core interrupt & mtime signals
  wire        hw_msip;
  wire        hw_mtip;
  wire        hw_meip;
  wire        hw_seip;
  wire [63:0] clint_mtime;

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
    .ic_req_o                 (io_ic_req),
    .ic_paddr_w_o             (io_ic_paddr_w),
    .ic_cancel_o              (io_ic_cancel),
    .ic_valid_i               (io_ic_valid),
    .ic_rdata_i               (io_ic_rdata),
    .ic_next_valid_i          (io_ic_next_valid),
    .ic_rdata_hi_i            (io_ic_rdata_hi),
    .ic_err_i                 (io_ic_err),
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
    .fencei_req_o             (io_fencei_req),
    .fencei_done_i            (io_fencei_done),
    .hw_msip_i                (hw_msip),
    .hw_mtip_i                (hw_mtip),
    .hw_meip_i                (hw_meip),
    .hw_seip_i                (hw_seip),
    .clint_mtime_i            (clint_mtime),
    /* verilator lint_off PINCONNECTEMPTY */
    .dbg_commit_valid_o       (),
    .dbg_commit_pc_o          (),
    .dbg_commit_next_pc_o     (),
    .dbg_commit_inst_o        (),
    .dbg_commit_trapped_o     (),
    .dbg_commit_trap_cause_o  (),
    .dbg_commit_skip_diff_o   (),
    .dbg_commit_sync_rd_diff_o(),
    .dbg_commit_intr_valid_o  (),
    .dbg_commit_intr_cause_o  (),
    .dbg_commit_intr_pc_o     (),
    .dbg_commit_intr_target_o (),
    .dbg_commit_store_valid_o (),
    .dbg_commit_store_paddr_o (),
    .dbg_commit_store_wdata_o (),
    .dbg_priv_o               (),
    .dbg_satp_o               (),
    .dbg_gpr_flat_o           (),
    .perf_itlb_hit_o          (),
    .perf_dtlb_hit_o          (),
    .perf_br_total_o          (),
    .perf_br_mispred_o        (),
    .perf_irq_o               ()
    /* verilator lint_on PINCONNECTEMPTY */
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
    .ptw_mem_req       (io_ptw_req),
    .ptw_mem_addr      (io_ptw_addr),
    .ptw_mem_valid     (io_ptw_valid),
    .ptw_mem_rdata     (io_ptw_rdata),
    .ptw_mem_err       (io_ptw_err),
    /* verilator lint_off PINCONNECTEMPTY */
    .perf_itlb_miss    (),
    .perf_dtlb_miss    ()
    /* verilator lint_on PINCONNECTEMPTY */
  );

  rv32imac_plic_clint #(.CLINT_DIV(CLINT_DIV)) u_plic_clint (
    .clock     (clock),
    .reset     (reset),
    .clint_req (core_dc_req && dc_is_clint),
    .plic_req  (core_dc_req && dc_is_plic),
    .we        (core_dc_we),
    .addr_w    (core_dc_paddr[21:2]),
    .wdata     (core_dc_wdata),
    .rdata     (onchip_rdata),
    .ext_irq   (io_ext_irq),
    .msip_o    (hw_msip),
    .mtip_o    (hw_mtip),
    .meip_o    (hw_meip),
    .seip_o    (hw_seip),
    .mtime_o   (clint_mtime)
  );
endmodule
