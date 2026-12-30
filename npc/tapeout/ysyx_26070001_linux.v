// =========================================================================
// Single-File Tapeout Deliverable: ysyx_26070001_linux.v
// Generated deterministically by npc/tapeout/pack_tapeout.py
// Sources: npc/vsrc/rv32e_muldiv.v + npc/vsrc/rv32imac_{rvc_dec,mmu,plic_clint,core,top}.v
// Interface: ysyxSoC/spec/cpu-interface.md AXI4 ports + io_ext_irq[31:1]
// =========================================================================

// =========================================================================
// ysyx_26070001_linux: Stage A RV32IMAC + Sv32 + PLIC/CLINT Tapeout Top Module
// - Exposes the exact 61 official ysyxSoC cpu-interface.md ports plus
//   io_ext_irq[31:1] (for on-chip PLIC external IRQ sources; bit 10 = UART).
// - Zero dbg_*/perf_* top-level ports, zero latches, posedge-only clocking.
// =========================================================================
module ysyx_26070001_linux #(
  parameter integer CLINT_DIV          = 8,
  parameter integer IC_SETS            = 256,
  parameter integer DC_SETS            = 256,
  parameter integer BTB_ENTRIES        = 256,
  parameter integer BHT_GSHARE_ENTRIES = 2048,
  parameter integer BHT_BIMOD_ENTRIES  = 1024,
  parameter integer RAS_ENTRIES        = 16,
  parameter integer TLB_ENTRIES        = 32
) (
  input          clock,
  input          reset,
  input          io_interrupt,
  input  [31:1]  io_ext_irq,

  // AXI4 Master
  input          io_master_awready,
  output         io_master_awvalid,
  output [31:0]  io_master_awaddr,
  output [3:0]   io_master_awid,
  output [7:0]   io_master_awlen,
  output [2:0]   io_master_awsize,
  output [1:0]   io_master_awburst,

  input          io_master_wready,
  output         io_master_wvalid,
  output [31:0]  io_master_wdata,
  output [3:0]   io_master_wstrb,
  output         io_master_wlast,

  output         io_master_bready,
  input          io_master_bvalid,
  input  [1:0]   io_master_bresp,
  input  [3:0]   io_master_bid,

  input          io_master_arready,
  output         io_master_arvalid,
  output [31:0]  io_master_araddr,
  output [3:0]   io_master_arid,
  output [7:0]   io_master_arlen,
  output [2:0]   io_master_arsize,
  output [1:0]   io_master_arburst,

  output         io_master_rready,
  input          io_master_rvalid,
  input  [1:0]   io_master_rresp,
  input  [31:0]  io_master_rdata,
  input          io_master_rlast,
  input  [3:0]   io_master_rid,

  // AXI4 Slave (tied off for ysyxSoC cpu-interface.md compliance)
  output         io_slave_awready,
  input          io_slave_awvalid,
  input  [31:0]  io_slave_awaddr,
  input  [3:0]   io_slave_awid,
  input  [7:0]   io_slave_awlen,
  input  [2:0]   io_slave_awsize,
  input  [1:0]   io_slave_awburst,

  output         io_slave_wready,
  input          io_slave_wvalid,
  input  [31:0]  io_slave_wdata,
  input  [3:0]   io_slave_wstrb,
  input          io_slave_wlast,

  input          io_slave_bready,
  output         io_slave_bvalid,
  output [1:0]   io_slave_bresp,
  output [3:0]   io_slave_bid,

  output         io_slave_arready,
  input          io_slave_arvalid,
  input  [31:0]  io_slave_araddr,
  input  [3:0]   io_slave_arid,
  input  [7:0]   io_slave_arlen,
  input  [2:0]   io_slave_arsize,
  input  [1:0]   io_slave_arburst,

  input          io_slave_rready,
  output         io_slave_rvalid,
  output [1:0]   io_slave_rresp,
  output [31:0]  io_slave_rdata,
  output         io_slave_rlast,
  output [3:0]   io_slave_rid
);
  /* verilator lint_off UNUSEDSIGNAL */
  wire unused_inputs = io_interrupt |
                       io_slave_awvalid | (|io_slave_awaddr) | (|io_slave_awid) |
                       (|io_slave_awlen) | (|io_slave_awsize) | (|io_slave_awburst) |
                       io_slave_wvalid | (|io_slave_wdata) | (|io_slave_wstrb) |
                       io_slave_wlast | io_slave_bready |
                       io_slave_arvalid | (|io_slave_araddr) | (|io_slave_arid) |
                       (|io_slave_arlen) | (|io_slave_arsize) | (|io_slave_arburst) |
                       io_slave_rready;
  /* verilator lint_on UNUSEDSIGNAL */

  assign io_slave_awready = 1'b0;
  assign io_slave_wready  = 1'b0;
  assign io_slave_bvalid  = 1'b0;
  assign io_slave_bresp   = 2'b00;
  assign io_slave_bid     = 4'd0;
  assign io_slave_arready = 1'b0;
  assign io_slave_rvalid  = 1'b0;
  assign io_slave_rresp   = 2'b00;
  assign io_slave_rdata   = 32'd0;
  assign io_slave_rlast   = 1'b0;
  assign io_slave_rid     = 4'd0;

  ysyx_26070001_linux_top #(
    .CLINT_DIV          (CLINT_DIV),
    .IC_SETS            (IC_SETS),
    .DC_SETS            (DC_SETS),
    .BTB_ENTRIES        (BTB_ENTRIES),
    .BHT_GSHARE_ENTRIES (BHT_GSHARE_ENTRIES),
    .BHT_BIMOD_ENTRIES  (BHT_BIMOD_ENTRIES),
    .RAS_ENTRIES        (RAS_ENTRIES),
    .TLB_ENTRIES        (TLB_ENTRIES)
  ) u_linux_top (
    .clock                   (clock),
    .reset                   (reset),
    .io_ext_irq              (io_ext_irq),

    .io_master_arvalid       (io_master_arvalid),
    .io_master_arready       (io_master_arready),
    .io_master_araddr        (io_master_araddr),
    .io_master_arid          (io_master_arid),
    .io_master_arlen         (io_master_arlen),
    .io_master_arsize        (io_master_arsize),
    .io_master_arburst       (io_master_arburst),

    .io_master_rvalid        (io_master_rvalid),
    .io_master_rready        (io_master_rready),
    .io_master_rresp         (io_master_rresp),
    .io_master_rdata         (io_master_rdata),
    .io_master_rlast         (io_master_rlast),
    .io_master_rid           (io_master_rid),

    .io_master_awvalid       (io_master_awvalid),
    .io_master_awready       (io_master_awready),
    .io_master_awaddr        (io_master_awaddr),
    .io_master_awid          (io_master_awid),
    .io_master_awlen         (io_master_awlen),
    .io_master_awsize        (io_master_awsize),
    .io_master_awburst       (io_master_awburst),

    .io_master_wvalid        (io_master_wvalid),
    .io_master_wready        (io_master_wready),
    .io_master_wdata         (io_master_wdata),
    .io_master_wstrb         (io_master_wstrb),
    .io_master_wlast         (io_master_wlast),

    .io_master_bvalid        (io_master_bvalid),
    .io_master_bready        (io_master_bready),
    .io_master_bresp         (io_master_bresp),
    .io_master_bid           (io_master_bid),

    /* verilator lint_off PINCONNECTEMPTY */
    .dbg_commit_valid        (),
    .dbg_commit_pc           (),
    .dbg_commit_next_pc      (),
    .dbg_commit_inst         (),
    .dbg_commit_trapped      (),
    .dbg_commit_trap_cause   (),
    .dbg_commit_skip_diff    (),
    .dbg_commit_sync_rd_diff (),
    .dbg_commit_intr_valid   (),
    .dbg_commit_intr_cause   (),
    .dbg_commit_intr_pc      (),
    .dbg_commit_intr_target  (),
    .dbg_commit_store_valid  (),
    .dbg_commit_store_paddr  (),
    .dbg_commit_store_wdata  (),
    .dbg_priv                (),
    .dbg_satp                (),
    .dbg_gpr_flat            (),

    .perf_cycles             (),
    .perf_insts              (),
    .perf_itlb_hits          (),
    .perf_itlb_misses        (),
    .perf_dtlb_hits          (),
    .perf_dtlb_misses        (),
    .perf_icache_hits        (),
    .perf_icache_misses      (),
    .perf_dcache_hits        (),
    .perf_dcache_misses      (),
    .perf_br_total           (),
    .perf_br_mispred         (),
    .perf_irq_count          ()
    /* verilator lint_on PINCONNECTEMPTY */
  );
endmodule

/* verilator lint_off DECLFILENAME */
// Top-level synthesizable RV32IMAC + Sv32 Linux SoC Processor
// Integrates:
// - ysyx_26070001_linux_core       (5-stage RV32IMAC + M/S/U + IF predecode + Tournament Gshare/Bimodal +
//                        256-entry ASID/Priv BTB + 16-entry Spec/Checkpointed RAS + RVC fetch buffer)
// - ysyx_26070001_linux_mmu        (32-entry I-TLB + 32-entry D-TLB + NRU + selective sfence.vma + Sv32 PTW)
// - ysyx_26070001_linux_plic_clint (on-chip CLINT @ 0x0200_0000 + 32-source PLIC @ 0x0C00_0000)
// - Parameterized 2-way ICache (default 256 sets = 16 KiB, 32B line, 1-cycle dual-word hit + 1-line next-line prefetch)
// - Parameterized 2-way WB-DCache (default 256 sets = 16 KiB, 32B line, 1-cycle hit, 1-line non-blocking WB buffer,
//                                  PTW-coherent incl. WB-buffer read forwarding, fence.i flush)
// - Full-duplex AXI4 Master with independent zero-wait Read (AR/R) and Write (AW/W/B) arbiters
module ysyx_26070001_linux_top #(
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
  ysyx_26070001_linux_core #(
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

  ysyx_26070001_linux_mmu #(.TLB_ENTRIES(TLB_ENTRIES)) u_mmu (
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

  ysyx_26070001_linux_plic_clint #(.CLINT_DIV(CLINT_DIV)) u_plic_clint (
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

// Synthesizable 5-stage Pipelined RV32IMAC + M/S/U + Sv32 Core
// Stages: IF -> ID -> EX -> MEM -> WB
// Features:
// - Full RV32I + RV32M (via ysyx_26070001_linux_muldiv) + RV32A (lr.w/sc.w/amo*.w) + RV32C (16-bit RVC)
// - Hardware 2-byte-aligned RVC/RV32 fetch including 4B & 4KB cross-page straddling
// - Hardware unaligned load/store (lb/lh/lw/lbu/lhu/sb/sh/sw) with atomic cross-page fault check
// - Full M/S/U privilege modes, CSR map, medeleg/mideleg, direct & vectored traps, PMP CSRs
// - IF predecode + Parameterized Tournament Gshare/Bimodal BHT + ASID/Priv BTB + Spec/Checkpointed RAS
// - 16-bit RVC fetch buffer + dual-word ICache hit support + WB->MEM store-data forwarding
// - Single ordered post-WB architectural commit & interrupt tap for live DiffTest
module ysyx_26070001_linux_core #(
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

  ysyx_26070001_linux_rvc_dec u_rvc_dec (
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

  // RV32M Multiplier / Divider (reuses verified npc/vsrc/ysyx_26070001_linux_muldiv.v)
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

  ysyx_26070001_linux_muldiv u_muldiv (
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

// Synthesizable High-Speed RV32M Multiplier & Divider (55nm 200+ MHz)
// - Multiplier: 2-cycle pipelined 16x16 partial-product multiplier (1-cycle zero early-out)
//     * Cycle 1: 4x 16x16 unsigned partial products + parallel upper-32 2s-complement sign correction
//     * Cycle 2: 48-bit 4:2 CSA + single 48-bit CPA -> result (no 32b abs or 64b negate!)
// - Divider:    Radix-4 (2-bit/cycle) CLZ early-out binary restoring divider (1-cycle early-out, 2..17 cycles total)
//     * Cycle 1: div-by-0, INT_MIN/-1, |b|==1, |a|<|b| early-out in 1 cycle;
//                else parallel nibble-tree CLZ32 pre-aligns dividend to skip leading zero bit-pairs
//     * Loop:    ceil((lz_b - lz_a + 1)/2) radix-4 parallel {1B,2B,3B} subtract steps with merged final sign-fix
// - Supports all 8 RV32M ops: mul, mulh, mulhsu, mulhu, div, divu, rem, remu
module ysyx_26070001_linux_muldiv (
  input         clock,
  input         reset,

  input         start,
  input         ack,        // 1 when consumer accepts done result (i.e. !mem_stall)
  input  [2:0]  funct3,
  input  [31:0] op_a,
  input  [31:0] op_b,

  output        busy,       // 1 while operation in flight (not IDLE and not DONE)
  output        active,     // 1 whenever state != IDLE
  output        done,       // 1 when result is valid (held until ack)
  output [31:0] result
);
  localparam [1:0] ST_IDLE = 2'd0;
  localparam [1:0] ST_MUL2 = 2'd1;
  localparam [1:0] ST_DIV  = 2'd2;
  localparam [1:0] ST_DONE = 2'd3;

  // Parallel 8-nibble-tree 32-bit Count Leading Zeros (valid for all non-zero val;
  // bit 0 is redundant because if val[31:1]==0 then bit 0 must be 1 -> clz=31).
  function automatic [4:0] clz32;
    input [31:1] val;
    reg [7:1]  nz;
    reg [15:0] nlz;
    reg        hi_half;
    reg [3:1]  q_hi;
    reg        q_top2;
    reg [2:0]  nib_lz;
    reg [2:0]  nib_idx;
    integer    i;
    begin
      nlz[1] = ~(val[3] | val[2]);
      nlz[0] = (~val[3] & val[2]) | (~val[3] & ~val[1]);
      for (i = 1; i < 8; i = i + 1) begin
        nz[i]        = |val[4*i +: 4];
        nlz[2*i + 1] = ~(val[4*i + 3] | val[4*i + 2]);
        nlz[2*i]     = (~val[4*i + 3] & val[4*i + 2]) |
                       (~val[4*i + 3] & ~val[4*i + 1]);
      end
      hi_half   = |nz[7:4];
      q_hi      = hi_half ? nz[7:5] : nz[3:1];
      q_top2    = |q_hi[3:2];
      nib_lz[2] = ~hi_half;
      nib_lz[1] = ~q_top2;
      nib_lz[0] = q_top2 ? ~q_hi[3] : ~q_hi[1];
      nib_idx   = ~nib_lz;
      clz32     = {nib_lz, nlz[{nib_idx, 1'b0} +: 2]};
    end
  endfunction

  // Control registers
  reg [1:0]  state_r;
  reg [2:0]  funct3_r;
  reg [3:0]  cnt_r;        // 0..15 -> 1..16 radix-4 divider iterations
  reg        q_neg_r;
  reg        r_neg_r;
  reg [31:0] result_r;

  // Multiplier Stage-1 -> Stage-2 pipeline registers
  reg [31:0] p00_r;
  reg [31:0] p01_r;
  reg [31:0] p10_r;
  reg [31:0] p11_r;
  reg [31:0] mul_corr_r;

  // Divider datapath registers
  reg [31:0] acc_hi_r;     // partial remainder
  reg [31:0] acc_lo_r;     // shifted dividend / quotient
  reg [31:0] operand_r;    // |divisor|
  reg [33:0] op_b_x3_r;    // 3 * |divisor| for radix-4 parallel compare-subtract

  // =========================================================================
  // Cycle 1 (ST_IDLE) Combinational Logic
  // =========================================================================
  wire is_div_in = funct3[2];

  // --- Multiplier Stage 1: 4x 16x16 unsigned partial products + sign correction ---
  wire [15:0] a_lo = op_a[15:0];
  wire [15:0] a_hi = op_a[31:16];
  wire [15:0] b_lo = op_b[15:0];
  wire [15:0] b_hi = op_b[31:16];

  wire [31:0] pp00 = a_lo * b_lo;
  wire [31:0] pp01 = a_lo * b_hi;
  wire [31:0] pp10 = a_hi * b_lo;
  wire [31:0] pp11 = a_hi * b_hi;

  wire mul_sgn_a = (funct3 == 3'b001) || (funct3 == 3'b010);
  wire mul_sgn_b = (funct3 == 3'b001);
  wire mul_a_neg = mul_sgn_a && op_a[31];
  wire mul_b_neg = mul_sgn_b && op_b[31];

  wire [31:0] mul_corr_in = (mul_a_neg ? ~op_b : 32'd0) +
                            (mul_b_neg ? ~op_a : 32'd0) +
                            {30'd0, mul_a_neg & mul_b_neg, mul_a_neg ^ mul_b_neg};

  wire mul_zero_in = (op_a == 32'd0) || (op_b == 32'd0);

  // --- Divider Stage 1: Early-out detect + CLZ32 radix-4 pre-alignment ---
  wire        div_sgn_in  = !funct3[0];
  wire        div_a_neg   = div_sgn_in && op_a[31];
  wire        div_b_neg   = div_sgn_in && op_b[31];
  wire [31:0] neg_op_a    = ~op_a + 32'd1;
  wire [31:0] div_a_abs   = div_a_neg ? neg_op_a : op_a;
  wire [31:0] div_b_abs   = div_b_neg ? (~op_b + 32'd1) : op_b;
  wire [33:0] div_b_x3    = {2'd0, div_b_abs} + {1'd0, div_b_abs, 1'b0};

  wire div_by_zero = (op_b == 32'd0);
  wire div_ovf     = div_sgn_in && (op_a == 32'h8000_0000) && (op_b == 32'hFFFF_FFFF);
  wire div_by_one  = (div_b_abs == 32'd1);
  wire div_a_lt_b  = (div_a_abs < div_b_abs);

  wire [4:0]  lz_a          = clz32(div_a_abs[31:1]);
  wire [4:0]  lz_b          = clz32(div_b_abs[31:1]);
  // (lz_b - lz_a) >> 1 = iters - 1 in 0..15; skip_even = 30 - 2*(iters-1) = {~iters_m1, 1'b0}
  wire        div_b0_borrow = ~lz_b[0] & lz_a[0];
  wire [3:0]  div_iters_m1  = lz_b[4:1] - lz_a[4:1] - {3'd0, div_b0_borrow};
  wire [4:0]  div_skip_even = {~div_iters_m1, 1'b0};
  wire [63:0] div_aligned   = {32'd0, div_a_abs} << div_skip_even;

  // =========================================================================
  // Cycle 2 (ST_MUL2) Combinational Logic: 48-bit 4:2 CSA + 48-bit CPA
  // =========================================================================
  wire [47:0] mul_t0 = {p11_r, p00_r[31:16]};
  wire [47:0] mul_t1 = {16'd0, p01_r};
  wire [47:0] mul_t2 = {16'd0, p10_r};
  wire [47:0] mul_t3 = {mul_corr_r, 16'd0};

  wire [47:0] csa1_s = mul_t0 ^ mul_t1 ^ mul_t2;
  wire [47:0] csa1_c = {((mul_t0[46:0] & mul_t1[46:0]) |
                         (mul_t1[46:0] & mul_t2[46:0]) |
                         (mul_t0[46:0] & mul_t2[46:0])), 1'b0};

  wire [47:0] csa2_s = csa1_s ^ csa1_c ^ mul_t3;
  wire [47:0] csa2_c = {((csa1_s[46:0] & csa1_c[46:0]) |
                         (csa1_c[46:0] & mul_t3[46:0]) |
                         (csa1_s[46:0] & mul_t3[46:0])), 1'b0};

  wire [47:0] mul_upper48 = csa2_s + csa2_c;
  wire [31:0] mul_res_lo  = {mul_upper48[15:0], p00_r[15:0]};
  wire [31:0] mul_res_hi  = mul_upper48[47:16];
  wire [31:0] mul_res     = (funct3_r == 3'b000) ? mul_res_lo : mul_res_hi;

  // =========================================================================
  // Radix-4 (2-bit/cycle) Divider Iteration (ST_DIV) + Merged Final Sign-Fix
  // =========================================================================
  wire [33:0] div_rem_s2 = {acc_hi_r, acc_lo_r[31:30]};
  /* verilator lint_off UNUSEDSIGNAL */
  wire [34:0] div_sub1   = {1'b0, div_rem_s2} - {3'd0, operand_r};
  wire [34:0] div_sub2   = {1'b0, div_rem_s2} - {2'd0, operand_r, 1'b0};
  wire [34:0] div_sub3   = {1'b0, div_rem_s2} - {1'b0, op_b_x3_r};
  /* verilator lint_on UNUSEDSIGNAL */
  wire        div_ge1    = !div_sub1[34];
  wire        div_ge2    = !div_sub2[34];
  wire        div_ge3    = !div_sub3[34];

  reg [1:0]  div_q2;
  reg [31:0] div_rem_next;
  always @(*) begin
    if (div_ge3) begin
      div_q2       = 2'd3;
      div_rem_next = div_sub3[31:0];
    end else if (div_ge2) begin
      div_q2       = 2'd2;
      div_rem_next = div_sub2[31:0];
    end else if (div_ge1) begin
      div_q2       = 2'd1;
      div_rem_next = div_sub1[31:0];
    end else begin
      div_q2       = 2'd0;
      div_rem_next = div_rem_s2[31:0];
    end
  end
  wire [31:0] div_quo_next  = {acc_lo_r[29:0], div_q2};

  wire [31:0] div_raw_res   = funct3_r[1] ? div_rem_next : div_quo_next;
  wire        div_res_neg   = funct3_r[1] ? r_neg_r : q_neg_r;
  wire [31:0] div_final_res = div_res_neg ? (~div_raw_res + 32'd1) : div_raw_res;

  // =========================================================================
  // Outputs (100% pin & protocol compatible with rv32e_pipe_core & rv32imac_core)
  // =========================================================================
  assign active = (state_r != ST_IDLE);
  assign busy   = (state_r != ST_IDLE) && (state_r != ST_DONE);
  assign done   = (state_r == ST_DONE);
  assign result = result_r;

  always @(posedge clock) begin
    if (reset) begin
      state_r    <= ST_IDLE;
      funct3_r   <= 3'd0;
      cnt_r      <= 4'd0;
      q_neg_r    <= 1'b0;
      r_neg_r    <= 1'b0;
      result_r   <= 32'd0;
      p00_r      <= 32'd0;
      p01_r      <= 32'd0;
      p10_r      <= 32'd0;
      p11_r      <= 32'd0;
      mul_corr_r <= 32'd0;
      acc_hi_r   <= 32'd0;
      acc_lo_r   <= 32'd0;
      operand_r  <= 32'd0;
      op_b_x3_r  <= 34'd0;
    end else begin
      case (state_r)
        ST_IDLE: begin
          if (start) begin
            funct3_r <= funct3;
            if (!is_div_in) begin
              if (mul_zero_in) begin
                result_r <= 32'd0;
                state_r  <= ST_DONE;
              end else begin
                p00_r      <= pp00;
                p01_r      <= pp01;
                p10_r      <= pp10;
                p11_r      <= pp11;
                mul_corr_r <= mul_corr_in;
                state_r    <= ST_MUL2;
              end
            end else if (div_by_zero) begin
              result_r <= funct3[1] ? op_a : 32'hFFFF_FFFF;
              state_r  <= ST_DONE;
            end else if (div_ovf) begin
              result_r <= funct3[1] ? 32'd0 : 32'h8000_0000;
              state_r  <= ST_DONE;
            end else if (div_by_one) begin
              result_r <= funct3[1] ? 32'd0 : (div_b_neg ? neg_op_a : op_a);
              state_r  <= ST_DONE;
            end else if (div_a_lt_b) begin
              result_r <= funct3[1] ? op_a : 32'd0;
              state_r  <= ST_DONE;
            end else begin
              acc_hi_r  <= div_aligned[63:32];
              acc_lo_r  <= div_aligned[31:0];
              operand_r <= div_b_abs;
              op_b_x3_r <= div_b_x3;
              q_neg_r   <= div_a_neg ^ div_b_neg;
              r_neg_r   <= div_a_neg;
              cnt_r     <= div_iters_m1;
              state_r   <= ST_DIV;
            end
          end
        end

        ST_MUL2: begin
          result_r <= mul_res;
          state_r  <= ST_DONE;
        end

        ST_DIV: begin
          acc_hi_r <= div_rem_next;
          acc_lo_r <= div_quo_next;
          if (cnt_r == 4'd0) begin
            result_r <= div_final_res;
            state_r  <= ST_DONE;
          end else begin
            cnt_r <= cnt_r - 4'd1;
          end
        end

        ST_DONE: begin
          if (ack) begin
            state_r <= ST_IDLE;
          end
        end

        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule

// Synthesizable combinational RV32C (16-bit compressed) -> canonical RV32I 32-bit decompressor
// Exact parity with RISC-V C-extension spec & NEMU rv32c_expand()
module ysyx_26070001_linux_rvc_dec (
  input  [15:0] c_inst,
  output reg [31:0] inst32,
  output reg        illegal
);
  wire [1:0] op       = c_inst[1:0];
  wire [2:0] f3       = c_inst[15:13];
  wire [4:0] rdp      = {2'b01, c_inst[4:2]};
  wire [4:0] rs1p     = {2'b01, c_inst[9:7]};
  wire [4:0] rd_full  = c_inst[11:7];
  wire [4:0] rs2_full = c_inst[6:2];

  // Signed/unsigned immediates used across quadrants
  wire [11:0] imm_ci      = {{6{c_inst[12]}}, c_inst[12], c_inst[6:2]};
  wire [11:0] imm_addi4sp = {2'b00, c_inst[10:7], c_inst[12:11], c_inst[5], c_inst[6], 2'b00};
  wire [11:0] imm_lw_sw   = {5'b00000, c_inst[5], c_inst[12:10], c_inst[6], 2'b00};
  wire [11:0] imm_addi16  = {{3{c_inst[12]}}, c_inst[4:3], c_inst[5], c_inst[2], c_inst[6], 4'b0000};
  wire [19:0] imm_lui     = {{15{c_inst[12]}}, c_inst[6:2]};
  wire [11:0] imm_lwsp    = {4'b0000, c_inst[3:2], c_inst[12], c_inst[6:4], 2'b00};
  wire [11:0] imm_swsp    = {4'b0000, c_inst[8:7], c_inst[12:9], 2'b00};

  // J-type immediate fields for c.jal / c.j:
  // j_imm[11:1] = {c[12], c[8], c[10:9], c[6], c[7], c[2], c[11], c[5:3]}
  wire [31:0] enc_c_jal = {
    c_inst[12],
    c_inst[8], c_inst[10:9], c_inst[6], c_inst[7], c_inst[2], c_inst[11], c_inst[5:3],
    c_inst[12],
    {8{c_inst[12]}},
    5'd1,
    7'b1101111
  };
  wire [31:0] enc_c_j = {
    c_inst[12],
    c_inst[8], c_inst[10:9], c_inst[6], c_inst[7], c_inst[2], c_inst[11], c_inst[5:3],
    c_inst[12],
    {8{c_inst[12]}},
    5'd0,
    7'b1101111
  };

  // B-type immediate fields for c.beqz / c.bnez:
  // b_imm[8:1] = {c[12], c[6:5], c[2], c[11:10], c[4:3]}
  wire [31:0] enc_c_beqz = {
    c_inst[12],
    {3{c_inst[12]}}, c_inst[6:5], c_inst[2],
    5'd0,
    rs1p,
    3'b000,
    c_inst[11:10], c_inst[4:3],
    c_inst[12],
    7'b1100011
  };
  wire [31:0] enc_c_bnez = {
    c_inst[12],
    {3{c_inst[12]}}, c_inst[6:5], c_inst[2],
    5'd0,
    rs1p,
    3'b001,
    c_inst[11:10], c_inst[4:3],
    c_inst[12],
    7'b1100011
  };

  always @(*) begin
    inst32  = 32'h0000_0013; // NOP default
    illegal = 1'b1;

    case (op)
      2'b00: begin
        // Quadrant 0
        case (f3)
          3'b000: begin
            // c.addi4spn
            if (imm_addi4sp != 12'd0) begin
              inst32  = {imm_addi4sp, 5'd2, 3'b000, rdp, 7'b0010011};
              illegal = 1'b0;
            end
          end
          3'b010: begin
            // c.lw
            inst32  = {imm_lw_sw, rs1p, 3'b010, rdp, 7'b0000011};
            illegal = 1'b0;
          end
          3'b110: begin
            // c.sw
            inst32  = {imm_lw_sw[11:5], rdp, rs1p, 3'b010, imm_lw_sw[4:0], 7'b0100011};
            illegal = 1'b0;
          end
          default: begin
            illegal = 1'b1;
          end
        endcase
      end

      2'b01: begin
        // Quadrant 1
        case (f3)
          3'b000: begin
            // c.nop / c.addi
            inst32  = {imm_ci, rd_full, 3'b000, rd_full, 7'b0010011};
            illegal = 1'b0;
          end
          3'b001: begin
            // c.jal
            inst32  = enc_c_jal;
            illegal = 1'b0;
          end
          3'b010: begin
            // c.li
            inst32  = {imm_ci, 5'd0, 3'b000, rd_full, 7'b0010011};
            illegal = 1'b0;
          end
          3'b011: begin
            if (rd_full == 5'd2) begin
              // c.addi16sp
              if ({c_inst[12], c_inst[6:2]} != 6'd0) begin
                inst32  = {imm_addi16, 5'd2, 3'b000, 5'd2, 7'b0010011};
                illegal = 1'b0;
              end
            end else begin
              // c.lui
              if ({c_inst[12], c_inst[6:2]} != 6'd0) begin
                inst32  = {imm_lui, rd_full, 7'b0110111};
                illegal = 1'b0;
              end
            end
          end
          3'b100: begin
            case (c_inst[11:10])
              2'b00: begin
                // c.srli
                if (!c_inst[12]) begin
                  inst32  = {7'b0000000, c_inst[6:2], rs1p, 3'b101, rs1p, 7'b0010011};
                  illegal = 1'b0;
                end
              end
              2'b01: begin
                // c.srai
                if (!c_inst[12]) begin
                  inst32  = {7'b0100000, c_inst[6:2], rs1p, 3'b101, rs1p, 7'b0010011};
                  illegal = 1'b0;
                end
              end
              2'b10: begin
                // c.andi
                inst32  = {imm_ci, rs1p, 3'b111, rs1p, 7'b0010011};
                illegal = 1'b0;
              end
              default: begin
                // c.sub / c.xor / c.or / c.and
                if (!c_inst[12]) begin
                  illegal = 1'b0;
                  case (c_inst[6:5])
                    2'b00: inst32 = {7'b0100000, rdp, rs1p, 3'b000, rs1p, 7'b0110011};
                    2'b01: inst32 = {7'b0000000, rdp, rs1p, 3'b100, rs1p, 7'b0110011};
                    2'b10: inst32 = {7'b0000000, rdp, rs1p, 3'b110, rs1p, 7'b0110011};
                    2'b11: inst32 = {7'b0000000, rdp, rs1p, 3'b111, rs1p, 7'b0110011};
                  endcase
                end
              end
            endcase
          end
          3'b101: begin
            // c.j
            inst32  = enc_c_j;
            illegal = 1'b0;
          end
          3'b110: begin
            // c.beqz
            inst32  = enc_c_beqz;
            illegal = 1'b0;
          end
          default: begin
            // 3'b111: c.bnez
            inst32  = enc_c_bnez;
            illegal = 1'b0;
          end
        endcase
      end

      2'b10: begin
        // Quadrant 2
        case (f3)
          3'b000: begin
            // c.slli
            if (!c_inst[12]) begin
              inst32  = {7'b0000000, c_inst[6:2], rd_full, 3'b001, rd_full, 7'b0010011};
              illegal = 1'b0;
            end
          end
          3'b010: begin
            // c.lwsp
            if (rd_full != 5'd0) begin
              inst32  = {imm_lwsp, 5'd2, 3'b010, rd_full, 7'b0000011};
              illegal = 1'b0;
            end
          end
          3'b100: begin
            if (!c_inst[12]) begin
              if (rs2_full == 5'd0) begin
                // c.jr
                if (rd_full != 5'd0) begin
                  inst32  = {12'd0, rd_full, 3'b000, 5'd0, 7'b1100111};
                  illegal = 1'b0;
                end
              end else begin
                // c.mv
                inst32  = {7'b0000000, rs2_full, 5'd0, 3'b000, rd_full, 7'b0110011};
                illegal = 1'b0;
              end
            end else begin
              if (rs2_full == 5'd0) begin
                if (rd_full == 5'd0) begin
                  // c.ebreak
                  inst32  = 32'h0010_0073;
                  illegal = 1'b0;
                end else begin
                  // c.jalr
                  inst32  = {12'd0, rd_full, 3'b000, 5'd1, 7'b1100111};
                  illegal = 1'b0;
                end
              end else begin
                // c.add
                inst32  = {7'b0000000, rs2_full, rd_full, 3'b000, rd_full, 7'b0110011};
                illegal = 1'b0;
              end
            end
          end
          3'b110: begin
            // c.swsp
            inst32  = {imm_swsp[11:5], rs2_full, 5'd2, 3'b010, imm_swsp[4:0], 7'b0100011};
            illegal = 1'b0;
          end
          default: begin
            illegal = 1'b1;
          end
        endcase
      end

      default: begin
        illegal = 1'b1;
      end
    endcase
  end
endmodule

// Synthesizable Sv32 MMU with 32-entry fully-associative I-TLB & 32-entry D-TLB
// and shared 2-level hardware Page Table Walker (PTW)
// - Supports 4 KiB pages & 4 MiB superpages, ASID + Global (G) bit
// - Selective sfence.vma invalidation (all / by-VA / by-ASID / by-VA+ASID)
// - Second-chance NRU (Clock) replacement to keep hot kernel superpages resident
// - Exact RISC-V Privileged Spec & NEMU mmu.c parity: MPRV/MPP, SUM, MXR, R/W/X/U/A/D,
//   34-bit PA bounds check (>32-bit PA -> access fault), exact page-fault causes 12/13/15
module ysyx_26070001_linux_mmu #(
  parameter integer TLB_ENTRIES = 32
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
  input         tlb_flush_by_va,
  input  [19:0] tlb_flush_vpn,
  input         tlb_flush_by_asid,
  input  [8:0]  tlb_flush_asid,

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
  localparam integer TLB_IDX_W = $clog2(TLB_ENTRIES);
  localparam [TLB_IDX_W-1:0] TLB_IDX_ONE = {{(TLB_IDX_W-1){1'b0}}, 1'b1};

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
  // 1. 32-entry Fully-Associative I-TLB & D-TLB Arrays
  // =========================================================================
  reg [TLB_ENTRIES-1:0] itlb_valid_r;
  reg [TLB_ENTRIES-1:0] itlb_used_r;
  reg [19:0] itlb_vpn_r      [0:TLB_ENTRIES-1];
  reg [19:0] itlb_ppn_r      [0:TLB_ENTRIES-1]; // Validated 32-bit PA PPN (ppn[21:20] == 0)
  reg [8:0]  itlb_asid_r     [0:TLB_ENTRIES-1];
  reg [21:0] itlb_root_ppn_r [0:TLB_ENTRIES-1];
  reg [TLB_ENTRIES-1:0] itlb_super_r;
  reg [TLB_ENTRIES-1:0] itlb_g_r;
  reg [TLB_ENTRIES-1:0] itlb_u_r;
  reg [TLB_ENTRIES-1:0] itlb_x_r;
  reg [TLB_ENTRIES-1:0] itlb_a_r;
  reg [TLB_IDX_W-1:0]   itlb_rep_r;

  reg [TLB_ENTRIES-1:0] dtlb_valid_r;
  reg [TLB_ENTRIES-1:0] dtlb_used_r;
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
  reg [TLB_IDX_W-1:0]   dtlb_rep_r;

  // =========================================================================
  // 2. Combinational I-TLB & D-TLB Lookup + Second-Chance Victim Selection
  // =========================================================================
  reg                  itlb_tag_hit;
  reg [TLB_IDX_W-1:0]  itlb_hit_idx;
  reg                  itlb_perm_ok;
  reg [31:2]           itlb_hit_pa_w;

  reg                  dtlb_tag_hit;
  reg [TLB_IDX_W-1:0]  dtlb_hit_idx;
  reg                  dtlb_perm_ok;
  reg [31:0]           dtlb_hit_pa;

  reg                  itlb_inv_found;
  reg [TLB_IDX_W-1:0]  itlb_inv_idx;
  reg                  itlb_nru_found;
  reg [TLB_IDX_W-1:0]  itlb_nru_idx;

  reg                  dtlb_inv_found;
  reg [TLB_IDX_W-1:0]  dtlb_inv_idx;
  reg                  dtlb_nru_found;
  reg [TLB_IDX_W-1:0]  dtlb_nru_idx;

  integer ti;
  reg [TLB_IDX_W-1:0] scan_i;
  reg [TLB_IDX_W-1:0] scan_d;
  always @(*) begin
    itlb_tag_hit   = 1'b0;
    itlb_hit_idx   = {TLB_IDX_W{1'b0}};
    itlb_perm_ok   = 1'b0;
    itlb_hit_pa_w  = itlb_va[31:2];

    dtlb_tag_hit   = 1'b0;
    dtlb_hit_idx   = {TLB_IDX_W{1'b0}};
    dtlb_perm_ok   = 1'b0;
    dtlb_hit_pa    = dtlb_va;

    itlb_inv_found = 1'b0;
    itlb_inv_idx   = itlb_rep_r;
    itlb_nru_found = 1'b0;
    itlb_nru_idx   = itlb_rep_r;

    dtlb_inv_found = 1'b0;
    dtlb_inv_idx   = dtlb_rep_r;
    dtlb_nru_found = 1'b0;
    dtlb_nru_idx   = dtlb_rep_r;

    scan_i         = {TLB_IDX_W{1'b0}};
    scan_d         = {TLB_IDX_W{1'b0}};

    for (ti = 0; ti < TLB_ENTRIES; ti = ti + 1) begin
      if (itlb_valid_r[ti] &&
          (itlb_super_r[ti] ? (itlb_vpn_r[ti][19:10] == itlb_va[31:22])
                            : (itlb_vpn_r[ti] == itlb_va[31:12])) &&
          (itlb_g_r[ti] || ((itlb_asid_r[ti] == satp_asid) && (itlb_root_ppn_r[ti] == satp_ppn)))) begin
        itlb_tag_hit  = 1'b1;
        itlb_hit_idx  = ti[TLB_IDX_W-1:0];
        itlb_hit_pa_w = itlb_super_r[ti] ? {itlb_ppn_r[ti][19:10], itlb_va[21:2]}
                                         : {itlb_ppn_r[ti],        itlb_va[11:2]};
        itlb_perm_ok  = itlb_x_r[ti] && itlb_a_r[ti] &&
                        ((i_eff_priv == PRIV_U) ? itlb_u_r[ti] : !itlb_u_r[ti]);
      end

      if (dtlb_valid_r[ti] &&
          (dtlb_super_r[ti] ? (dtlb_vpn_r[ti][19:10] == dtlb_va[31:22])
                            : (dtlb_vpn_r[ti] == dtlb_va[31:12])) &&
          (dtlb_g_r[ti] || ((dtlb_asid_r[ti] == satp_asid) && (dtlb_root_ppn_r[ti] == satp_ppn)))) begin
        dtlb_tag_hit = 1'b1;
        dtlb_hit_idx = ti[TLB_IDX_W-1:0];
        dtlb_hit_pa  = dtlb_super_r[ti] ? {dtlb_ppn_r[ti][19:10], dtlb_va[21:0]}
                                        : {dtlb_ppn_r[ti],        dtlb_va[11:0]};
        dtlb_perm_ok = dtlb_a_r[ti] &&
                       ((d_eff_priv == PRIV_U) ? dtlb_u_r[ti]
                                               : (!dtlb_u_r[ti] || csr_mstatus_sum)) &&
                       (dtlb_is_store ? (dtlb_w_r[ti] && dtlb_d_r[ti])
                                      : (dtlb_r_r[ti] || (csr_mstatus_mxr && dtlb_x_r[ti])));
      end

      // Rotating victim scan (prefer invalid slot, then !used slot, else rep_r)
      scan_i = itlb_rep_r + ti[TLB_IDX_W-1:0];
      if (!itlb_inv_found && !itlb_valid_r[scan_i]) begin
        itlb_inv_found = 1'b1;
        itlb_inv_idx   = scan_i;
      end
      if (!itlb_nru_found && !itlb_used_r[scan_i]) begin
        itlb_nru_found = 1'b1;
        itlb_nru_idx   = scan_i;
      end

      scan_d = dtlb_rep_r + ti[TLB_IDX_W-1:0];
      if (!dtlb_inv_found && !dtlb_valid_r[scan_d]) begin
        dtlb_inv_found = 1'b1;
        dtlb_inv_idx   = scan_d;
      end
      if (!dtlb_nru_found && !dtlb_used_r[scan_d]) begin
        dtlb_nru_found = 1'b1;
        dtlb_nru_idx   = scan_d;
      end
    end
  end

  wire [TLB_IDX_W-1:0] itlb_vic_idx = itlb_inv_found ? itlb_inv_idx :
                                      (itlb_nru_found ? itlb_nru_idx : itlb_rep_r);
  wire                 itlb_clr_used = !itlb_inv_found && !itlb_nru_found;

  wire [TLB_IDX_W-1:0] dtlb_vic_idx = dtlb_inv_found ? dtlb_inv_idx :
                                      (dtlb_nru_found ? dtlb_nru_idx : dtlb_rep_r);
  wire                 dtlb_clr_used = !dtlb_inv_found && !dtlb_nru_found;

  wire itlb_fast_hit = itlb_req && i_trans_en && itlb_tag_hit && itlb_perm_ok;
  wire dtlb_fast_hit = dtlb_req && d_trans_en && dtlb_tag_hit && dtlb_perm_ok;

  // =========================================================================
  // 3. Selective sfence.vma Invalidation Masks
  // =========================================================================
  reg [TLB_ENTRIES-1:0] itlb_flush_mask;
  reg [TLB_ENTRIES-1:0] dtlb_flush_mask;

  integer fi;
  reg i_va_match, i_asid_match;
  reg d_va_match, d_asid_match;
  always @(*) begin
    itlb_flush_mask = {TLB_ENTRIES{1'b0}};
    dtlb_flush_mask = {TLB_ENTRIES{1'b0}};
    i_va_match      = 1'b0;
    i_asid_match    = 1'b0;
    d_va_match      = 1'b0;
    d_asid_match    = 1'b0;
    if (tlb_flush) begin
      for (fi = 0; fi < TLB_ENTRIES; fi = fi + 1) begin
        i_va_match   = !tlb_flush_by_va ||
                       (itlb_super_r[fi] ? (itlb_vpn_r[fi][19:10] == tlb_flush_vpn[19:10])
                                         : (itlb_vpn_r[fi] == tlb_flush_vpn));
        i_asid_match = !tlb_flush_by_asid ||
                       (!itlb_g_r[fi] && (itlb_asid_r[fi] == tlb_flush_asid));
        itlb_flush_mask[fi] = i_va_match && i_asid_match;

        d_va_match   = !tlb_flush_by_va ||
                       (dtlb_super_r[fi] ? (dtlb_vpn_r[fi][19:10] == tlb_flush_vpn[19:10])
                                         : (dtlb_vpn_r[fi] == tlb_flush_vpn));
        d_asid_match = !tlb_flush_by_asid ||
                       (!dtlb_g_r[fi] && (dtlb_asid_r[fi] == tlb_flush_asid));
        dtlb_flush_mask[fi] = d_va_match && d_asid_match;
      end
    end
  end

  // =========================================================================
  // 4. Hardware 2-Level Sv32 Page Table Walker (PTW)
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
      itlb_used_r       <= {TLB_ENTRIES{1'b0}};
      dtlb_valid_r      <= {TLB_ENTRIES{1'b0}};
      dtlb_used_r       <= {TLB_ENTRIES{1'b0}};
      itlb_rep_r        <= {TLB_IDX_W{1'b0}};
      dtlb_rep_r        <= {TLB_IDX_W{1'b0}};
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
      // Update second-chance accessed bits on fast hits
      if (itlb_fast_hit) itlb_used_r[itlb_hit_idx] <= 1'b1;
      if (dtlb_fast_hit) dtlb_used_r[dtlb_hit_idx] <= 1'b1;

      if (tlb_flush) begin
        itlb_valid_r <= itlb_valid_r & ~itlb_flush_mask;
        itlb_used_r  <= itlb_used_r  & ~itlb_flush_mask;
        dtlb_valid_r <= dtlb_valid_r & ~dtlb_flush_mask;
        dtlb_used_r  <= dtlb_used_r  & ~dtlb_flush_mask;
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
                dtlb_used_r[dtlb_hit_idx]  <= 1'b0;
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
                itlb_used_r[itlb_hit_idx]  <= 1'b0;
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
          if ((!ptw_is_d_r && itlb_cancel) || tlb_flush) begin
            ptw_aborted_r <= 1'b1;
          end
          if (pte_pa_oob_l1) begin
            if (ptw_aborted_r || (!ptw_is_d_r && itlb_cancel) || tlb_flush) begin
              ptw_state_r <= PTW_IDLE;
            end else begin
              ptw_fault_cause_r <= ptw_acc_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end
          end else if (ptw_mem_valid) begin
            if (ptw_aborted_r || (!ptw_is_d_r && itlb_cancel) || tlb_flush) begin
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
                  if (dtlb_clr_used) dtlb_used_r <= {TLB_ENTRIES{1'b0}};
                  dtlb_valid_r[dtlb_vic_idx]    <= 1'b1;
                  dtlb_used_r[dtlb_vic_idx]     <= 1'b1;
                  dtlb_vpn_r[dtlb_vic_idx]      <= ptw_va_r[31:12];
                  dtlb_ppn_r[dtlb_vic_idx]      <= pte_ppn[19:0];
                  dtlb_asid_r[dtlb_vic_idx]     <= ptw_asid_r;
                  dtlb_root_ppn_r[dtlb_vic_idx] <= ptw_root_ppn_r;
                  dtlb_super_r[dtlb_vic_idx]    <= 1'b1;
                  dtlb_g_r[dtlb_vic_idx]        <= pte_g;
                  dtlb_u_r[dtlb_vic_idx]        <= pte_u;
                  dtlb_r_r[dtlb_vic_idx]        <= pte_r;
                  dtlb_w_r[dtlb_vic_idx]        <= pte_w;
                  dtlb_x_r[dtlb_vic_idx]        <= pte_x;
                  dtlb_a_r[dtlb_vic_idx]        <= pte_a;
                  dtlb_d_r[dtlb_vic_idx]        <= pte_d;
                  dtlb_rep_r                    <= dtlb_vic_idx + TLB_IDX_ONE;
                end else begin
                  if (itlb_clr_used) itlb_used_r <= {TLB_ENTRIES{1'b0}};
                  itlb_valid_r[itlb_vic_idx]    <= 1'b1;
                  itlb_used_r[itlb_vic_idx]     <= 1'b1;
                  itlb_vpn_r[itlb_vic_idx]      <= ptw_va_r[31:12];
                  itlb_ppn_r[itlb_vic_idx]      <= pte_ppn[19:0];
                  itlb_asid_r[itlb_vic_idx]     <= ptw_asid_r;
                  itlb_root_ppn_r[itlb_vic_idx] <= ptw_root_ppn_r;
                  itlb_super_r[itlb_vic_idx]    <= 1'b1;
                  itlb_g_r[itlb_vic_idx]        <= pte_g;
                  itlb_u_r[itlb_vic_idx]        <= pte_u;
                  itlb_x_r[itlb_vic_idx]        <= pte_x;
                  itlb_a_r[itlb_vic_idx]        <= pte_a;
                  itlb_rep_r                    <= itlb_vic_idx + TLB_IDX_ONE;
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
          if ((!ptw_is_d_r && itlb_cancel) || tlb_flush) begin
            ptw_aborted_r <= 1'b1;
          end
          if (pte_pa_oob_l1) begin
            if (ptw_aborted_r || (!ptw_is_d_r && itlb_cancel) || tlb_flush) begin
              ptw_state_r <= PTW_IDLE;
            end else begin
              ptw_fault_cause_r <= ptw_acc_cause;
              ptw_state_r       <= PTW_DONE_FAULT;
            end
          end else if (ptw_mem_valid) begin
            if (ptw_aborted_r || (!ptw_is_d_r && itlb_cancel) || tlb_flush) begin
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
                if (dtlb_clr_used) dtlb_used_r <= {TLB_ENTRIES{1'b0}};
                dtlb_valid_r[dtlb_vic_idx]    <= 1'b1;
                dtlb_used_r[dtlb_vic_idx]     <= 1'b1;
                dtlb_vpn_r[dtlb_vic_idx]      <= ptw_va_r[31:12];
                dtlb_ppn_r[dtlb_vic_idx]      <= pte_ppn[19:0];
                dtlb_asid_r[dtlb_vic_idx]     <= ptw_asid_r;
                dtlb_root_ppn_r[dtlb_vic_idx] <= ptw_root_ppn_r;
                dtlb_super_r[dtlb_vic_idx]    <= 1'b0;
                dtlb_g_r[dtlb_vic_idx]        <= ptw_l1_g_r | pte_g;
                dtlb_u_r[dtlb_vic_idx]        <= pte_u;
                dtlb_r_r[dtlb_vic_idx]        <= pte_r;
                dtlb_w_r[dtlb_vic_idx]        <= pte_w;
                dtlb_x_r[dtlb_vic_idx]        <= pte_x;
                dtlb_a_r[dtlb_vic_idx]        <= pte_a;
                dtlb_d_r[dtlb_vic_idx]        <= pte_d;
                dtlb_rep_r                    <= dtlb_vic_idx + TLB_IDX_ONE;
              end else begin
                if (itlb_clr_used) itlb_used_r <= {TLB_ENTRIES{1'b0}};
                itlb_valid_r[itlb_vic_idx]    <= 1'b1;
                itlb_used_r[itlb_vic_idx]     <= 1'b1;
                itlb_vpn_r[itlb_vic_idx]      <= ptw_va_r[31:12];
                itlb_ppn_r[itlb_vic_idx]      <= pte_ppn[19:0];
                itlb_asid_r[itlb_vic_idx]     <= ptw_asid_r;
                itlb_root_ppn_r[itlb_vic_idx] <= ptw_root_ppn_r;
                itlb_super_r[itlb_vic_idx]    <= 1'b0;
                itlb_g_r[itlb_vic_idx]        <= ptw_l1_g_r | pte_g;
                itlb_u_r[itlb_vic_idx]        <= pte_u;
                itlb_x_r[itlb_vic_idx]        <= pte_x;
                itlb_a_r[itlb_vic_idx]        <= pte_a;
                itlb_rep_r                    <= itlb_vic_idx + TLB_IDX_ONE;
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

// Synthesizable on-chip RISC-V CLINT (0x0200_0000) & PLIC (0x0C00_0000)
// - CLINT: msip (+0x0000), mtimecmp (+0x4000/+0x4004), mtime (+0xBFF8/+0xBFFC)
// - PLIC:  32 IRQ sources (1..31), 3-bit priority (0..7), 2 contexts (M=0, S=1),
//          level-triggered gateway with claim/complete matching QEMU virt & NEMU linux_soc.c
module ysyx_26070001_linux_plic_clint #(
  parameter integer CLINT_DIV = 8
) (
  input         clock,
  input         reset,

  // Single-cycle synchronous MMIO request interface (combinational rdata, side effects on posedge)
  input         clint_req,
  input         plic_req,
  input         we,
  input  [21:2] addr_w,
  input  [31:0] wdata,
  output reg [31:0] rdata,

  // External level-triggered IRQ inputs (bit 10 = NS16550A UART; bit 0 unused)
  input  [31:1] ext_irq,

  // Hardware interrupt & time outputs to core
  output        msip_o,
  output        mtip_o,
  output        meip_o,
  output        seip_o,
  output [63:0] mtime_o
);
  // =========================================================================
  // 1. CLINT State
  // =========================================================================
  reg        msip_r;
  reg [63:0] mtimecmp_r;
  reg [63:0] mtime_r;
  reg [7:0]  subtick_r;

  wire [15:0] clint_off = {addr_w[15:2], 2'b00};

  assign msip_o  = msip_r;
  assign mtip_o  = (mtime_r >= mtimecmp_r);
  assign mtime_o = mtime_r;

  // =========================================================================
  // 2. PLIC State (32 sources, 2 contexts: ctx0=M, ctx1=S)
  // =========================================================================
  reg [2:0]  prio_r [1:31];
  reg [31:0] enable0_r;
  reg [31:0] enable1_r;
  reg [2:0]  thresh0_r;
  reg [2:0]  thresh1_r;
  reg [31:0] pending_r;
  reg [31:0] claimed_r;

  wire [21:0] plic_off = {addr_w[21:2], 2'b00};

  // Combinational highest-priority active IRQ selector for ctx0 (M) and ctx1 (S)
  reg [4:0] best_id0;
  reg [2:0] best_prio0;
  reg [4:0] best_id1;
  reg [2:0] best_prio1;

  integer pi;
  always @(*) begin
    best_id0   = 5'd0;
    best_prio0 = thresh0_r;
    best_id1   = 5'd0;
    best_prio1 = thresh1_r;

    for (pi = 1; pi < 32; pi = pi + 1) begin
      if (pending_r[pi] && !claimed_r[pi] && enable0_r[pi]) begin
        if (prio_r[pi] > best_prio0) begin
          best_prio0 = prio_r[pi];
          best_id0   = pi[4:0];
        end
      end
      if (pending_r[pi] && !claimed_r[pi] && enable1_r[pi]) begin
        if (prio_r[pi] > best_prio1) begin
          best_prio1 = prio_r[pi];
          best_id1   = pi[4:0];
        end
      end
    end
  end

  assign meip_o = (best_id0 != 5'd0);
  assign seip_o = (best_id1 != 5'd0);

  // =========================================================================
  // 3. Combinational Read Mux
  // =========================================================================
  wire [4:0] prio_idx = plic_off[6:2];

  always @(*) begin
    rdata = 32'd0;
    if (clint_req) begin
      case (clint_off)
        16'h0000: rdata = {31'd0, msip_r};
        16'h4000: rdata = mtimecmp_r[31:0];
        16'h4004: rdata = mtimecmp_r[63:32];
        16'hBFF8: rdata = mtime_r[31:0];
        16'hBFFC: rdata = mtime_r[63:32];
        default:  rdata = 32'd0;
      endcase
    end else if (plic_req) begin
      if (plic_off < 22'h00_1000) begin
        if (plic_off[21:7] == 15'd0 && prio_idx != 5'd0) begin
          rdata = {29'd0, prio_r[prio_idx]};
        end else begin
          rdata = 32'd0;
        end
      end else if (plic_off == 22'h00_1000) begin
        rdata = pending_r;
      end else if (plic_off == 22'h00_2000) begin
        rdata = enable0_r;
      end else if (plic_off == 22'h00_2080) begin
        rdata = enable1_r;
      end else if (plic_off == 22'h20_0000) begin
        rdata = {29'd0, thresh0_r};
      end else if (plic_off == 22'h20_0004) begin
        rdata = {27'd0, best_id0};
      end else if (plic_off == 22'h20_1000) begin
        rdata = {29'd0, thresh1_r};
      end else if (plic_off == 22'h20_1004) begin
        rdata = {27'd0, best_id1};
      end else begin
        rdata = 32'd0;
      end
    end
  end

  // =========================================================================
  // 4. Sequential Register Updates & Level-Triggered Gateway
  // =========================================================================
  wire [7:0] clint_div_m1 = CLINT_DIV[7:0] - 8'd1;
  wire       do_claim0    = plic_req && !we && (plic_off == 22'h20_0004) && (best_id0 != 5'd0);
  wire       do_claim1    = plic_req && !we && (plic_off == 22'h20_1004) && (best_id1 != 5'd0);
  wire [4:0] comp_id      = wdata[4:0];
  wire       comp_id_ok   = (wdata[31:5] == 27'd0) && (comp_id != 5'd0);
  // PLIC Spec §8: ignore complete if source ID is not enabled for that context
  wire       do_complete0 = plic_req && we && (plic_off == 22'h20_0004) && comp_id_ok && enable0_r[comp_id];
  wire       do_complete1 = plic_req && we && (plic_off == 22'h20_1004) && comp_id_ok && enable1_r[comp_id];
  wire       do_complete  = do_complete0 || do_complete1;

  reg [31:0] next_claimed;
  reg [31:0] next_pending;
  integer si;

  always @(*) begin
    next_claimed = claimed_r;
    if (do_claim0) begin
      next_claimed[best_id0] = 1'b1;
    end
    if (do_claim1) begin
      next_claimed[best_id1] = 1'b1;
    end
    if (do_complete) begin
      next_claimed[comp_id] = 1'b0;
    end

    // Level-triggered pending update: pending[i] = ext_irq[i] && !next_claimed[i]
    next_pending = 32'd0;
    for (si = 1; si < 32; si = si + 1) begin
      next_pending[si] = ext_irq[si] && !next_claimed[si];
    end
  end

  integer ri;
  always @(posedge clock) begin
    if (reset) begin
      msip_r     <= 1'b0;
      mtimecmp_r <= 64'hFFFF_FFFF_FFFF_FFFF;
      mtime_r    <= 64'd0;
      subtick_r  <= 8'd0;
      enable0_r  <= 32'd0;
      enable1_r  <= 32'd0;
      thresh0_r  <= 3'd0;
      thresh1_r  <= 3'd0;
      pending_r  <= 32'd0;
      claimed_r  <= 32'd0;
      for (ri = 1; ri < 32; ri = ri + 1) begin
        prio_r[ri] <= 3'd0;
      end
    end else begin
      // CLINT subtick divider
      if (subtick_r >= clint_div_m1) begin
        subtick_r <= 8'd0;
      end else begin
        subtick_r <= subtick_r + 8'd1;
      end

      // CLINT mtime MMIO write vs auto-increment (mutually exclusive to avoid 0xFFFF_FFFF carry race)
      if (clint_req && we && (clint_off == 16'hBFF8)) begin
        mtime_r <= {mtime_r[63:32], wdata};
      end else if (clint_req && we && (clint_off == 16'hBFFC)) begin
        mtime_r <= {wdata, mtime_r[31:0]};
      end else if (subtick_r >= clint_div_m1) begin
        mtime_r <= mtime_r + 64'd1;
      end

      // Other CLINT MMIO writes
      if (clint_req && we) begin
        case (clint_off)
          16'h0000: msip_r            <= wdata[0];
          16'h4000: mtimecmp_r[31:0]  <= wdata;
          16'h4004: mtimecmp_r[63:32] <= wdata;
          default: ;
        endcase
      end

      // PLIC MMIO writes
      if (plic_req && we) begin
        if (plic_off < 22'h00_1000) begin
          if (plic_off[21:7] == 15'd0 && prio_idx != 5'd0) begin
            prio_r[prio_idx] <= wdata[2:0];
          end
        end else if (plic_off == 22'h00_2000) begin
          enable0_r <= {wdata[31:1], 1'b0};
        end else if (plic_off == 22'h00_2080) begin
          enable1_r <= {wdata[31:1], 1'b0};
        end else if (plic_off == 22'h20_0000) begin
          thresh0_r <= wdata[2:0];
        end else if (plic_off == 22'h20_1000) begin
          thresh1_r <= wdata[2:0];
        end
      end

      claimed_r <= next_claimed;
      pending_r <= next_pending;
    end
  end
endmodule
/* verilator lint_on DECLFILENAME */
