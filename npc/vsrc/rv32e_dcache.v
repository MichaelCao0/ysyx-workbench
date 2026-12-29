// Parameterized Direct-Mapped / 2-Way Set-Associative Write-Back DCache
// (NUM_SETS x NUM_WAYS x 4 words = 16 B/line)
// Features:
// - Parameterized NUM_SETS (default 64) & NUM_WAYS (default 2 => 2KB 2-way; 1 => direct-mapped)
// - 1-bit per-set LRU replacement (invalid-way-first on miss, LRU update on hit & refill)
// - SYNC_READ=0 (1-cycle combinational hit) or SYNC_READ=1 (registered SRAM-style read)
// - 1-line Non-Blocking Write Buffer: evicts dirty victim from chosen way into WB buffer and
//   immediately issues AR/R refill concurrently with background AW/W/B drain; drains on
//   WB-full, addr-match, MMIO write, and fence.i (sweeping BOTH ways cleanly)
// - Tight 128MB PMEM cacheability checked on BOTH low and high words for unaligned accesses
// - Aborts high-word sub-step on low-word refill/bus error; preserves dirty bit on failed writeback
module rv32e_dcache #(
  parameter integer NUM_SETS  = 64,
  parameter integer NUM_WAYS  = 2,
  parameter integer SYNC_READ = 0
) (
  input         clock,
  input         reset,

  // CPU LSU interface
  input         req_valid,
  input  [31:0] req_addr,
  input  [1:0]  req_size,   // 0=1B, 1=2B, 2=4B
  input         req_wen,
  input  [31:0] req_wdata,  // right-aligned store data
  input  [3:0]  req_wmask,  // right-aligned store mask
  output        resp_valid,
  output [31:0] resp_rdata, // right-aligned load data

  // Flush interface (for fence.i)
  input         flush_req,
  output        flush_done,

  // AXI4 Master interface (all outputs registered)
  input         io_axi_awready,
  output        io_axi_awvalid,
  output [31:0] io_axi_awaddr,
  output [3:0]  io_axi_awid,
  output [7:0]  io_axi_awlen,
  output [2:0]  io_axi_awsize,
  output [1:0]  io_axi_awburst,

  input         io_axi_wready,
  output        io_axi_wvalid,
  output [31:0] io_axi_wdata,
  output [3:0]  io_axi_wstrb,
  output        io_axi_wlast,

  output        io_axi_bready,
  input         io_axi_bvalid,
  input  [1:0]  io_axi_bresp,
  input  [3:0]  io_axi_bid,

  input         io_axi_arready,
  output        io_axi_arvalid,
  output [31:0] io_axi_araddr,
  output [3:0]  io_axi_arid,
  output [7:0]  io_axi_arlen,
  output [2:0]  io_axi_arsize,
  output [1:0]  io_axi_arburst,

  output        io_axi_rready,
  input         io_axi_rvalid,
  input  [1:0]  io_axi_rresp,
  input  [31:0] io_axi_rdata,
  input         io_axi_rlast,
  input  [3:0]  io_axi_rid,

  // Performance counters & debug
  output [63:0] perf_dc_hits,
  output [63:0] perf_dc_misses,
  output        dbg_mmio_access,
  output        dbg_axi_err
);
  localparam integer IDX_BITS    = $clog2(NUM_SETS);
  localparam integer TAG_BITS    = 32 - 4 - IDX_BITS;
  localparam integer TOTAL_WORDS = NUM_SETS * 4;
  localparam [IDX_BITS-1:0] LAST_SET = {IDX_BITS{1'b1}};
  localparam [IDX_BITS-1:0] IDX_ONE  = {{(IDX_BITS-1){1'b0}}, 1'b1};

  /* verilator lint_off UNUSEDSIGNAL */
  wire [3:0] unused_ids = io_axi_bid | io_axi_rid;
  /* verilator lint_on UNUSEDSIGNAL */

  // Main FSM states
  localparam [3:0] ST_IDLE          = 4'd0;
  localparam [3:0] ST_TAG_CMP       = 4'd1;
  localparam [3:0] ST_WAIT_WB       = 4'd2;
  localparam [3:0] ST_EVICT_RD      = 4'd3;
  localparam [3:0] ST_REFILL_AR     = 4'd4;
  localparam [3:0] ST_REFILL_R      = 4'd5;
  localparam [3:0] ST_FINISH        = 4'd6;
  localparam [3:0] ST_UNALIGN_RD    = 4'd7;
  localparam [3:0] ST_UNALIGN_CHECK = 4'd8;
  localparam [3:0] ST_MMIO_AR       = 4'd9;
  localparam [3:0] ST_MMIO_R        = 4'd10;
  localparam [3:0] ST_MMIO_AW       = 4'd11;
  localparam [3:0] ST_MMIO_B        = 4'd12;
  localparam [3:0] ST_RESP          = 4'd13;
  localparam [3:0] ST_FLUSH_SCAN    = 4'd14;

  // Background Write-Buffer FSM states
  localparam [1:0] WBS_IDLE = 2'd0;
  localparam [1:0] WBS_AW   = 2'd1;
  localparam [1:0] WBS_B    = 2'd2;

  // Way 0 arrays (always instantiated)
  reg                valid_w0_r [0:NUM_SETS-1];
  reg                dirty_w0_r [0:NUM_SETS-1];
  reg [TAG_BITS-1:0] tag_w0_r   [0:NUM_SETS-1];
  reg [31:0]         data_w0_r  [0:TOTAL_WORDS-1];

  // Way 0 registered read buffers (used when SYNC_READ != 0)
  reg                rd_valid_w0_r;
  reg                rd_dirty_w0_r;
  reg [TAG_BITS-1:0] rd_tag_w0_r;
  reg [31:0]         rd_data_w0_r;
  reg [31:0]         evict_rd_data_r;

  // Way 1 + LRU read wires (driven by generate block below)
  wire                w1_req_valid;
  wire                w1_req_dirty;
  wire [TAG_BITS-1:0] w1_req_tag;
  wire [31:0]         w1_req_data;
  wire [31:0]         w1_req_line0;
  wire [31:0]         w1_req_line1;
  wire [31:0]         w1_req_line2;
  wire [31:0]         w1_req_line3;
  wire                lru_req;

  wire                w1_cur_valid;
  wire                w1_cur_dirty;
  wire [TAG_BITS-1:0] w1_cur_tag;
  wire [31:0]         w1_cur_data;
  wire [31:0]         w1_cur_line0;
  wire [31:0]         w1_cur_line1;
  wire [31:0]         w1_cur_line2;
  wire [31:0]         w1_cur_line3;
  wire                lru_cur;

  wire                w1_flush_valid;
  wire                w1_flush_dirty;
  wire [TAG_BITS-1:0] w1_flush_tag;
  wire [31:0]         w1_flush_line0;
  wire [31:0]         w1_flush_line1;
  wire [31:0]         w1_flush_line2;
  wire [31:0]         w1_flush_line3;

  wire [31:0]         w1_evict_next_word;

  wire                rd_valid_w1;
  wire                rd_dirty_w1;
  wire [TAG_BITS-1:0] rd_tag_w1;
  wire [31:0]         rd_data_w1;
  wire                rd_lru;

  // Main FSM registers
  reg [3:0]  state_r;
  reg        flush_done_r;
  reg [31:0] req_addr_r;
  reg [1:0]  req_size_r;
  reg        req_wen_r;
  reg [31:0] req_wdata_r;
  reg [3:0]  req_wmask_r;
  reg        req_mmio_word_r;
  reg        wait_for_mmio_r;
  reg        wait_for_flush_r;
  reg        fill_way_r;

  // Unaligned 2-word split state
  reg        unaligned_r;
  reg        sub_step_r;     // 0 = low word, 1 = high word
  reg [29:0] cur_waddr_r;
  reg [23:0] lo_word_hi_r;

  // Flush & evict-read state
  reg [IDX_BITS-1:0] flush_idx_r;
  reg                flush_way_r;
  reg                flush_rd_wait_r;
  reg                flush_last_r;
  reg [1:0]          evict_beat_r;
  reg                evict_for_flush_r;
  reg                evict_way_r;
  reg [TAG_BITS-1:0] evict_tag_r;
  reg [IDX_BITS-1:0] evict_idx_r;

  // Refill & response state
  reg [1:0]  beat_cnt_r;
  reg        refill_err_r;
  reg [31:0] refill_word_r;
  reg [31:0] resp_data_r;
  reg        mmio_pulse_r;

  // 1-Line Non-Blocking Write Buffer state
  reg                wb_valid_r;
  reg [1:0]          wb_state_r;
  reg [27:0]         wb_line_addr_r;
  reg [31:0]         wb_data_r [0:3];
  reg [1:0]          wb_beat_r;
  reg                wb_aw_done_r;
  reg                wb_w_done_r;
  reg                wb_is_flush_r;
  reg                wb_flush_way_r;
  reg [IDX_BITS-1:0] wb_flush_idx_r;
  reg                mmio_aw_done_r;
  reg                mmio_w_done_r;

  // Registered AXI4 outputs
  reg        awvalid_r;
  reg [31:0] awaddr_r;
  reg [7:0]  awlen_r;
  reg [2:0]  awsize_r;
  reg        wvalid_r;
  reg [31:0] wdata_r;
  reg [3:0]  wstrb_r;
  reg        wlast_r;
  reg        bready_r;
  reg        arvalid_r;
  reg [31:0] araddr_r;
  reg [7:0]  arlen_r;
  reg [2:0]  arsize_r;
  reg        rready_r;

  reg [63:0] hits_r;
  reg [63:0] misses_r;
  reg        axi_err_r;

  integer i;

  // Combinational decode for incoming request
  wire [IDX_BITS-1:0] req_idx  = req_addr[3+IDX_BITS:4];
  wire [TAG_BITS-1:0] req_tag  = req_addr[31:4+IDX_BITS];
  wire [1:0]          req_word = req_addr[3:2];
  wire [1:0]          req_boff = req_addr[1:0];

  wire        req_unaligned    = (req_size == 2'b10 && req_boff != 2'b00) ||
                                 (req_size == 2'b01 && req_boff == 2'b11);
  wire        req_lo_cacheable = (req_addr[31:27] == 5'b10000);
  wire [4:0]  req_hi_top5      = req_addr[31:27] + {4'd0, &req_addr[26:2]};
  wire        req_hi_cacheable = (req_hi_top5 == 5'b10000);
  wire        req_cacheable    = req_unaligned ? (req_lo_cacheable && req_hi_cacheable) : req_lo_cacheable;
  wire        req_mmio_word    = req_unaligned || (req_size == 2'b01 && req_boff == 2'b01);

  // Combinational fast hit (SYNC_READ == 0)
  wire fast_lookup = (SYNC_READ == 0) && (state_r == ST_IDLE) && req_valid && !flush_req &&
                     req_cacheable && !req_unaligned;
  wire fast_hit_w0 = fast_lookup && valid_w0_r[req_idx] && (tag_w0_r[req_idx] == req_tag);
  wire fast_hit_w1 = (NUM_WAYS == 2) && fast_lookup && w1_req_valid && (w1_req_tag == req_tag);
  wire fast_hit    = fast_hit_w0 || fast_hit_w1;

  wire [31:0] fast_wdata_sh = req_wdata << {req_boff, 3'b000};
  wire [3:0]  fast_wmask_sh = req_wmask << req_boff;
  wire [31:0] fast_old_word = fast_hit_w1 ? w1_req_data : data_w0_r[{req_idx, req_word}];
  wire [31:0] fast_new_word = {
    fast_wmask_sh[3] ? fast_wdata_sh[31:24] : fast_old_word[31:24],
    fast_wmask_sh[2] ? fast_wdata_sh[23:16] : fast_old_word[23:16],
    fast_wmask_sh[1] ? fast_wdata_sh[15:8]  : fast_old_word[15:8],
    fast_wmask_sh[0] ? fast_wdata_sh[7:0]   : fast_old_word[7:0]
  };
  wire [31:0] fast_rdata = fast_old_word >> {req_boff, 3'b000};

  // Victim selection in ST_IDLE (SYNC_READ == 0 aligned miss)
  wire                idle_fill_way  = (NUM_WAYS == 2) ?
                                       (!valid_w0_r[req_idx] ? 1'b0 : (!w1_req_valid ? 1'b1 : lru_req)) : 1'b0;
  wire                idle_vic_valid = idle_fill_way ? w1_req_valid : valid_w0_r[req_idx];
  wire                idle_vic_dirty = idle_fill_way ? w1_req_dirty : dirty_w0_r[req_idx];
  wire [TAG_BITS-1:0] idle_vic_tag   = idle_fill_way ? w1_req_tag   : tag_w0_r[req_idx];

  // Latched-request helpers
  wire [IDX_BITS-1:0] cur_idx   = cur_waddr_r[1+IDX_BITS:2];
  wire [TAG_BITS-1:0] cur_tag   = cur_waddr_r[29:2+IDX_BITS];
  wire [1:0]          cur_word  = cur_waddr_r[1:0];
  wire [1:0]          lat_boff  = req_addr_r[1:0];

  wire                cur_valid_w0 = (SYNC_READ != 0) ? rd_valid_w0_r : valid_w0_r[cur_idx];
  wire                cur_dirty_w0 = (SYNC_READ != 0) ? rd_dirty_w0_r : dirty_w0_r[cur_idx];
  wire [TAG_BITS-1:0] cur_tag_w0   = (SYNC_READ != 0) ? rd_tag_w0_r   : tag_w0_r[cur_idx];

  wire                cur_valid_w1 = (SYNC_READ != 0) ? rd_valid_w1   : w1_cur_valid;
  wire                cur_dirty_w1 = (SYNC_READ != 0) ? rd_dirty_w1   : w1_cur_dirty;
  wire [TAG_BITS-1:0] cur_tag_w1   = (SYNC_READ != 0) ? rd_tag_w1     : w1_cur_tag;
  wire                cur_lru_v    = (SYNC_READ != 0) ? rd_lru        : lru_cur;

  wire cur_hit_w0 = cur_valid_w0 && (cur_tag_w0 == cur_tag);
  wire cur_hit_w1 = (NUM_WAYS == 2) && cur_valid_w1 && (cur_tag_w1 == cur_tag);
  wire cur_hit    = cur_hit_w0 || cur_hit_w1;

  wire                cur_fill_way  = (NUM_WAYS == 2) ?
                                      (!cur_valid_w0 ? 1'b0 : (!cur_valid_w1 ? 1'b1 : cur_lru_v)) : 1'b0;
  wire                cur_vic_valid = cur_fill_way ? cur_valid_w1 : cur_valid_w0;
  wire                cur_vic_dirty = cur_fill_way ? cur_dirty_w1 : cur_dirty_w0;
  wire [TAG_BITS-1:0] cur_vic_tag   = cur_fill_way ? cur_tag_w1   : cur_tag_w0;

  // Victim metadata for ST_WAIT_WB (uses already-latched fill_way_r)
  wire                wait_vic_valid = fill_way_r ? cur_valid_w1 : cur_valid_w0;
  wire                wait_vic_dirty = fill_way_r ? cur_dirty_w1 : cur_dirty_w0;
  wire [TAG_BITS-1:0] wait_vic_tag   = fill_way_r ? cur_tag_w1   : cur_tag_w0;

  // Flush scan helpers (sweeps way 0 sets 0..NUM_SETS-1, then way 1 sets 0..NUM_SETS-1 if NUM_WAYS==2)
  wire                flush_valid_w0 = (SYNC_READ != 0) ? rd_valid_w0_r : valid_w0_r[flush_idx_r];
  wire                flush_dirty_w0 = (SYNC_READ != 0) ? rd_dirty_w0_r : dirty_w0_r[flush_idx_r];
  wire [TAG_BITS-1:0] flush_tag_w0   = (SYNC_READ != 0) ? rd_tag_w0_r   : tag_w0_r[flush_idx_r];
  wire                flush_valid_w1 = (SYNC_READ != 0) ? rd_valid_w1   : w1_flush_valid;
  wire                flush_dirty_w1 = (SYNC_READ != 0) ? rd_dirty_w1   : w1_flush_dirty;
  wire [TAG_BITS-1:0] flush_tag_w1   = (SYNC_READ != 0) ? rd_tag_w1     : w1_flush_tag;

  wire                flush_cur_valid = flush_way_r ? flush_valid_w1 : flush_valid_w0;
  wire                flush_cur_dirty = flush_way_r ? flush_dirty_w1 : flush_dirty_w0;
  wire [TAG_BITS-1:0] flush_cur_tag   = flush_way_r ? flush_tag_w1   : flush_tag_w0;
  wire                flush_at_last   = (flush_idx_r == LAST_SET) && ((NUM_WAYS == 1) || flush_way_r);

  // Sync-mode aligned hit response in ST_TAG_CMP
  wire sync_hit_resp = (SYNC_READ != 0) && (state_r == ST_TAG_CMP) && cur_hit;

  wire [63:0] w64_shifted = {32'd0, req_wdata_r} << {lat_boff, 3'b000};
  wire [7:0]  m8_shifted  = {4'd0,  req_wmask_r} << lat_boff;
  wire [31:0] sub_wdata   = (!unaligned_r || !sub_step_r) ? w64_shifted[31:0] : w64_shifted[63:32];
  wire [3:0]  sub_wmask   = (!unaligned_r || !sub_step_r) ? m8_shifted[3:0]   : m8_shifted[7:4];

  wire [31:0] cur_data_w0  = (SYNC_READ != 0) ? rd_data_w0_r : data_w0_r[{cur_idx, cur_word}];
  wire [31:0] cur_data_w1  = (SYNC_READ != 0) ? rd_data_w1   : w1_cur_data;
  wire [31:0] cur_old_word = cur_hit_w1 ? cur_data_w1 : cur_data_w0;

  wire [31:0] cur_new_word = {
    sub_wmask[3] ? sub_wdata[31:24] : cur_old_word[31:24],
    sub_wmask[2] ? sub_wdata[23:16] : cur_old_word[23:16],
    sub_wmask[1] ? sub_wdata[15:8]  : cur_old_word[15:8],
    sub_wmask[0] ? sub_wdata[7:0]   : cur_old_word[7:0]
  };
  wire [31:0] ref_new_word = {
    sub_wmask[3] ? sub_wdata[31:24] : refill_word_r[31:24],
    sub_wmask[2] ? sub_wdata[23:16] : refill_word_r[23:16],
    sub_wmask[1] ? sub_wdata[15:8]  : refill_word_r[15:8],
    sub_wmask[0] ? sub_wdata[7:0]   : refill_word_r[7:0]
  };

  wire [31:0] sync_hit_rdata = (cur_hit_w1 ? rd_data_w1 : rd_data_w0_r) >> {lat_boff, 3'b000};

  reg [31:0] unalign_combined;
  always @(*) begin
    case (lat_boff)
      2'd1:    unalign_combined = {cur_old_word[7:0],  lo_word_hi_r};
      2'd2:    unalign_combined = {cur_old_word[15:0], lo_word_hi_r[23:8]};
      default: unalign_combined = {cur_old_word[23:0], lo_word_hi_r[23:16]};
    endcase
  end

  reg [31:0] ref_unalign_combined;
  always @(*) begin
    case (lat_boff)
      2'd1:    ref_unalign_combined = {refill_word_r[7:0],  lo_word_hi_r};
      2'd2:    ref_unalign_combined = {refill_word_r[15:0], lo_word_hi_r[23:8]};
      default: ref_unalign_combined = {refill_word_r[23:0], lo_word_hi_r[23:16]};
    endcase
  end

  reg [31:0] mmio_unalign_combined;
  always @(*) begin
    case (lat_boff)
      2'd1:    mmio_unalign_combined = {io_axi_rdata[7:0],  lo_word_hi_r};
      2'd2:    mmio_unalign_combined = {io_axi_rdata[15:0], lo_word_hi_r[23:8]};
      default: mmio_unalign_combined = {io_axi_rdata[23:0], lo_word_hi_r[23:16]};
    endcase
  end

  wire [29:0] next_hi_waddr = req_addr_r[31:2] + 30'd1;
  wire [1:0]  evict_next_beat = evict_beat_r + 2'd1;

  // WB hazard checks for current miss
  wire wb_addr_match_req = wb_valid_r && (wb_line_addr_r == req_addr[31:4]);
  wire wb_addr_match_cur = wb_valid_r && (wb_line_addr_r == cur_waddr_r[29:2]);

  // AMBA AXI4 §A3.3.1 independent AW / W handshake tracking (simultaneous AWVALID && WVALID)
  wire wbs_aw_fire       = (wb_state_r == WBS_AW) && awvalid_r && io_axi_awready;
  wire wbs_w_fire        = (wb_state_r == WBS_AW) && wvalid_r  && io_axi_wready;
  wire wbs_aw_done_next  = wb_aw_done_r || wbs_aw_fire;
  wire wbs_w_done_next   = wb_w_done_r  || (wbs_w_fire && (wb_beat_r == 2'd3));

  wire mmio_aw_fire      = (state_r == ST_MMIO_AW) && awvalid_r && io_axi_awready;
  wire mmio_w_fire       = (state_r == ST_MMIO_AW) && wvalid_r  && io_axi_wready;
  wire mmio_aw_done_next = mmio_aw_done_r || mmio_aw_fire;
  wire mmio_w_done_next  = mmio_w_done_r  || mmio_w_fire;

  assign resp_valid = fast_hit || sync_hit_resp || (state_r == ST_RESP);
  assign resp_rdata = fast_hit ? fast_rdata :
                      sync_hit_resp ? sync_hit_rdata : resp_data_r;
  assign flush_done = flush_done_r;

  assign io_axi_awvalid = awvalid_r;
  assign io_axi_awaddr  = awaddr_r;
  assign io_axi_awid    = 4'd1;
  assign io_axi_awlen   = awlen_r;
  assign io_axi_awsize  = awsize_r;
  assign io_axi_awburst = 2'b01;

  assign io_axi_wvalid  = wvalid_r;
  assign io_axi_wdata   = wdata_r;
  assign io_axi_wstrb   = wstrb_r;
  assign io_axi_wlast   = wlast_r;

  assign io_axi_bready  = bready_r;

  assign io_axi_arvalid = arvalid_r;
  assign io_axi_araddr  = araddr_r;
  assign io_axi_arid    = 4'd1;
  assign io_axi_arlen   = arlen_r;
  assign io_axi_arsize  = arsize_r;
  assign io_axi_arburst = 2'b01;

  assign io_axi_rready  = rready_r;

  assign perf_dc_hits    = hits_r;
  assign perf_dc_misses  = misses_r;
  assign dbg_mmio_access = mmio_pulse_r;
  assign dbg_axi_err     = axi_err_r;

  // =========================================================================
  // Way 1 Storage + 1-Bit Per-Set LRU (only instantiated when NUM_WAYS == 2)
  // =========================================================================
  generate
    if (NUM_WAYS == 2) begin : gen_way1
      reg                valid_w1_r [0:NUM_SETS-1];
      reg                dirty_w1_r [0:NUM_SETS-1];
      reg [TAG_BITS-1:0] tag_w1_r   [0:NUM_SETS-1];
      reg [31:0]         data_w1_r  [0:TOTAL_WORDS-1];
      reg                lru_r      [0:NUM_SETS-1];

      reg                rd_valid_w1_r;
      reg                rd_dirty_w1_r;
      reg [TAG_BITS-1:0] rd_tag_w1_r;
      reg [31:0]         rd_data_w1_r;
      reg                rd_lru_r;

      integer j;

      assign w1_req_valid       = valid_w1_r[req_idx];
      assign w1_req_dirty       = dirty_w1_r[req_idx];
      assign w1_req_tag         = tag_w1_r[req_idx];
      assign w1_req_data        = data_w1_r[{req_idx, req_word}];
      assign w1_req_line0       = data_w1_r[{req_idx, 2'd0}];
      assign w1_req_line1       = data_w1_r[{req_idx, 2'd1}];
      assign w1_req_line2       = data_w1_r[{req_idx, 2'd2}];
      assign w1_req_line3       = data_w1_r[{req_idx, 2'd3}];
      assign lru_req            = lru_r[req_idx];

      assign w1_cur_valid       = valid_w1_r[cur_idx];
      assign w1_cur_dirty       = dirty_w1_r[cur_idx];
      assign w1_cur_tag         = tag_w1_r[cur_idx];
      assign w1_cur_data        = data_w1_r[{cur_idx, cur_word}];
      assign w1_cur_line0       = data_w1_r[{cur_idx, 2'd0}];
      assign w1_cur_line1       = data_w1_r[{cur_idx, 2'd1}];
      assign w1_cur_line2       = data_w1_r[{cur_idx, 2'd2}];
      assign w1_cur_line3       = data_w1_r[{cur_idx, 2'd3}];
      assign lru_cur            = lru_r[cur_idx];

      assign w1_flush_valid     = valid_w1_r[flush_idx_r];
      assign w1_flush_dirty     = dirty_w1_r[flush_idx_r];
      assign w1_flush_tag       = tag_w1_r[flush_idx_r];
      assign w1_flush_line0     = data_w1_r[{flush_idx_r, 2'd0}];
      assign w1_flush_line1     = data_w1_r[{flush_idx_r, 2'd1}];
      assign w1_flush_line2     = data_w1_r[{flush_idx_r, 2'd2}];
      assign w1_flush_line3     = data_w1_r[{flush_idx_r, 2'd3}];

      assign w1_evict_next_word = data_w1_r[{evict_idx_r, evict_next_beat}];

      assign rd_valid_w1        = rd_valid_w1_r;
      assign rd_dirty_w1        = rd_dirty_w1_r;
      assign rd_tag_w1          = rd_tag_w1_r;
      assign rd_data_w1         = rd_data_w1_r;
      assign rd_lru             = rd_lru_r;

      always @(posedge clock) begin
        if (reset) begin
          for (j = 0; j < NUM_SETS; j = j + 1) begin
            valid_w1_r[j] <= 1'b0;
            dirty_w1_r[j] <= 1'b0;
            tag_w1_r[j]   <= {TAG_BITS{1'b0}};
            lru_r[j]      <= 1'b0;
          end
          rd_valid_w1_r <= 1'b0;
          rd_dirty_w1_r <= 1'b0;
          rd_tag_w1_r   <= {TAG_BITS{1'b0}};
          rd_data_w1_r  <= 32'd0;
          rd_lru_r      <= 1'b0;
        end else begin
          // Background Write-Buffer B-channel completion for way 1 flush
          if (wb_state_r == WBS_B && io_axi_bvalid && bready_r &&
              (io_axi_bresp == 2'b00) && wb_is_flush_r && wb_flush_way_r) begin
            dirty_w1_r[wb_flush_idx_r] <= 1'b0;
          end

          case (state_r)
            ST_IDLE: begin
              if (!(flush_req && !flush_done_r) && req_valid && !flush_req) begin
                if (fast_hit) begin
                  lru_r[req_idx] <= fast_hit_w0 ? 1'b1 : 1'b0;
                  if (fast_hit_w1 && req_wen) begin
                    data_w1_r[{req_idx, req_word}] <= fast_new_word;
                    dirty_w1_r[req_idx]            <= 1'b1;
                  end
                end else if (req_cacheable && req_unaligned) begin
                  if (SYNC_READ != 0) begin
                    rd_valid_w1_r <= valid_w1_r[req_idx];
                    rd_dirty_w1_r <= dirty_w1_r[req_idx];
                    rd_tag_w1_r   <= tag_w1_r[req_idx];
                    rd_data_w1_r  <= data_w1_r[{req_idx, req_word}];
                    rd_lru_r      <= lru_r[req_idx];
                  end
                end else if (req_cacheable) begin
                  if (SYNC_READ != 0) begin
                    rd_valid_w1_r <= valid_w1_r[req_idx];
                    rd_dirty_w1_r <= dirty_w1_r[req_idx];
                    rd_tag_w1_r   <= tag_w1_r[req_idx];
                    rd_data_w1_r  <= data_w1_r[{req_idx, req_word}];
                    rd_lru_r      <= lru_r[req_idx];
                  end else begin
                    if (!(wb_addr_match_req || (idle_vic_valid && idle_vic_dirty && wb_valid_r)) &&
                        idle_vic_valid && idle_vic_dirty && idle_fill_way) begin
                      valid_w1_r[req_idx] <= 1'b0;
                      dirty_w1_r[req_idx] <= 1'b0;
                    end
                  end
                end
              end
            end

            ST_TAG_CMP: begin
              if (cur_hit) begin
                lru_r[cur_idx] <= cur_hit_w0 ? 1'b1 : 1'b0;
                if (cur_hit_w1 && req_wen_r) begin
                  data_w1_r[{cur_idx, cur_word}] <= cur_new_word;
                  dirty_w1_r[cur_idx]            <= 1'b1;
                end
              end
            end

            ST_WAIT_WB: begin
              if (!wb_valid_r && !wait_for_flush_r && !wait_for_mmio_r &&
                  (SYNC_READ == 0) && wait_vic_valid && wait_vic_dirty && fill_way_r) begin
                valid_w1_r[cur_idx] <= 1'b0;
                dirty_w1_r[cur_idx] <= 1'b0;
              end
            end

            ST_EVICT_RD: begin
              if ((evict_beat_r == 2'd3) && !evict_for_flush_r && evict_way_r) begin
                valid_w1_r[evict_idx_r] <= 1'b0;
                dirty_w1_r[evict_idx_r] <= 1'b0;
              end
            end

            ST_UNALIGN_RD: begin
              rd_valid_w1_r <= valid_w1_r[cur_idx];
              rd_dirty_w1_r <= dirty_w1_r[cur_idx];
              rd_tag_w1_r   <= tag_w1_r[cur_idx];
              rd_data_w1_r  <= data_w1_r[{cur_idx, cur_word}];
              rd_lru_r      <= lru_r[cur_idx];
            end

            ST_UNALIGN_CHECK: begin
              if (cur_hit) begin
                lru_r[cur_idx] <= cur_hit_w0 ? 1'b1 : 1'b0;
                if (cur_hit_w1 && req_wen_r) begin
                  data_w1_r[{cur_idx, cur_word}] <= cur_new_word;
                  dirty_w1_r[cur_idx]            <= 1'b1;
                end
              end else begin
                if (!(wb_addr_match_cur || (cur_vic_valid && cur_vic_dirty && wb_valid_r)) &&
                    cur_vic_valid && cur_vic_dirty && (SYNC_READ == 0) && cur_fill_way) begin
                  valid_w1_r[cur_idx] <= 1'b0;
                  dirty_w1_r[cur_idx] <= 1'b0;
                end
              end
            end

            ST_REFILL_R: begin
              if (io_axi_rvalid && rready_r) begin
                if (fill_way_r) begin
                  data_w1_r[{cur_idx, beat_cnt_r}] <= io_axi_rdata;
                end
                if (io_axi_rlast) begin
                  if (!refill_err_r && (io_axi_rresp == 2'b00)) begin
                    if (fill_way_r) begin
                      valid_w1_r[cur_idx] <= 1'b1;
                      dirty_w1_r[cur_idx] <= 1'b0;
                      tag_w1_r[cur_idx]   <= cur_tag;
                    end
                    lru_r[cur_idx] <= ~fill_way_r;
                  end else if (fill_way_r) begin
                    valid_w1_r[cur_idx] <= 1'b0;
                    dirty_w1_r[cur_idx] <= 1'b0;
                  end
                end
              end
            end

            ST_FINISH: begin
              if (!refill_err_r && req_wen_r && fill_way_r) begin
                data_w1_r[{cur_idx, cur_word}] <= ref_new_word;
                dirty_w1_r[cur_idx]            <= 1'b1;
              end
            end

            ST_FLUSH_SCAN: begin
              if (!wb_valid_r && !flush_last_r && (SYNC_READ != 0) && !flush_rd_wait_r) begin
                rd_valid_w1_r <= valid_w1_r[flush_idx_r];
                rd_dirty_w1_r <= dirty_w1_r[flush_idx_r];
                rd_tag_w1_r   <= tag_w1_r[flush_idx_r];
              end
            end

            default: ;
          endcase
        end
      end
    end else begin : gen_way1_off
      assign w1_req_valid       = 1'b0;
      assign w1_req_dirty       = 1'b0;
      assign w1_req_tag         = {TAG_BITS{1'b0}};
      assign w1_req_data        = 32'd0;
      assign w1_req_line0       = 32'd0;
      assign w1_req_line1       = 32'd0;
      assign w1_req_line2       = 32'd0;
      assign w1_req_line3       = 32'd0;
      assign lru_req            = 1'b0;

      assign w1_cur_valid       = 1'b0;
      assign w1_cur_dirty       = 1'b0;
      assign w1_cur_tag         = {TAG_BITS{1'b0}};
      assign w1_cur_data        = 32'd0;
      assign w1_cur_line0       = 32'd0;
      assign w1_cur_line1       = 32'd0;
      assign w1_cur_line2       = 32'd0;
      assign w1_cur_line3       = 32'd0;
      assign lru_cur            = 1'b0;

      assign w1_flush_valid     = 1'b0;
      assign w1_flush_dirty     = 1'b0;
      assign w1_flush_tag       = {TAG_BITS{1'b0}};
      assign w1_flush_line0     = 32'd0;
      assign w1_flush_line1     = 32'd0;
      assign w1_flush_line2     = 32'd0;
      assign w1_flush_line3     = 32'd0;

      assign w1_evict_next_word = 32'd0;

      assign rd_valid_w1        = 1'b0;
      assign rd_dirty_w1        = 1'b0;
      assign rd_tag_w1          = {TAG_BITS{1'b0}};
      assign rd_data_w1         = 32'd0;
      assign rd_lru             = 1'b0;
    end
  endgenerate

  // =========================================================================
  // Main DCache FSM, Background Write-Buffer FSM & Way 0 Storage
  // =========================================================================
  always @(posedge clock) begin
    if (reset) begin
      for (i = 0; i < NUM_SETS; i = i + 1) begin
        valid_w0_r[i] <= 1'b0;
        dirty_w0_r[i] <= 1'b0;
        tag_w0_r[i]   <= {TAG_BITS{1'b0}};
      end
      rd_valid_w0_r     <= 1'b0;
      rd_dirty_w0_r     <= 1'b0;
      rd_tag_w0_r       <= {TAG_BITS{1'b0}};
      rd_data_w0_r      <= 32'd0;
      evict_rd_data_r   <= 32'd0;
      state_r           <= ST_IDLE;
      flush_done_r      <= 1'b0;
      req_addr_r        <= 32'd0;
      req_size_r        <= 2'd0;
      req_wen_r         <= 1'b0;
      req_wdata_r       <= 32'd0;
      req_wmask_r       <= 4'd0;
      req_mmio_word_r   <= 1'b0;
      wait_for_mmio_r   <= 1'b0;
      wait_for_flush_r  <= 1'b0;
      fill_way_r        <= 1'b0;
      unaligned_r       <= 1'b0;
      sub_step_r        <= 1'b0;
      cur_waddr_r       <= 30'd0;
      lo_word_hi_r      <= 24'd0;
      flush_idx_r       <= {IDX_BITS{1'b0}};
      flush_way_r       <= 1'b0;
      flush_rd_wait_r   <= 1'b0;
      flush_last_r      <= 1'b0;
      evict_beat_r      <= 2'd0;
      evict_for_flush_r <= 1'b0;
      evict_way_r       <= 1'b0;
      evict_tag_r       <= {TAG_BITS{1'b0}};
      evict_idx_r       <= {IDX_BITS{1'b0}};
      beat_cnt_r        <= 2'd0;
      refill_err_r      <= 1'b0;
      refill_word_r     <= 32'd0;
      resp_data_r       <= 32'd0;
      mmio_pulse_r      <= 1'b0;
      wb_valid_r        <= 1'b0;
      wb_state_r        <= WBS_IDLE;
      wb_line_addr_r    <= 28'd0;
      wb_data_r[0]      <= 32'd0;
      wb_data_r[1]      <= 32'd0;
      wb_data_r[2]      <= 32'd0;
      wb_data_r[3]      <= 32'd0;
      wb_beat_r         <= 2'd0;
      wb_aw_done_r      <= 1'b0;
      wb_w_done_r       <= 1'b0;
      wb_is_flush_r     <= 1'b0;
      wb_flush_way_r    <= 1'b0;
      wb_flush_idx_r    <= {IDX_BITS{1'b0}};
      mmio_aw_done_r    <= 1'b0;
      mmio_w_done_r     <= 1'b0;
      awvalid_r         <= 1'b0;
      awaddr_r          <= 32'd0;
      awlen_r           <= 8'd0;
      awsize_r          <= 3'b010;
      wvalid_r          <= 1'b0;
      wdata_r           <= 32'd0;
      wstrb_r           <= 4'd0;
      wlast_r           <= 1'b0;
      bready_r          <= 1'b0;
      arvalid_r         <= 1'b0;
      araddr_r          <= 32'd0;
      arlen_r           <= 8'd0;
      arsize_r          <= 3'b010;
      rready_r          <= 1'b0;
      hits_r            <= 64'd0;
      misses_r          <= 64'd0;
      axi_err_r         <= 1'b0;
    end else begin
      mmio_pulse_r <= 1'b0;
      flush_done_r <= 1'b0;

      // =====================================================================
      // Independent Background Write-Buffer FSM (drives AXI4 AW/W/B)
      // =====================================================================
      case (wb_state_r)
        WBS_IDLE: ;

        WBS_AW: begin
          // AMBA AXI4 §A3.3.1: AWVALID and WVALID asserted simultaneously from beat 0;
          // complete AW and all 4 W beats independently (same-cycle, AW-first, or W-first).
          if (wbs_aw_fire) begin
            awvalid_r    <= 1'b0;
            wb_aw_done_r <= 1'b1;
          end
          if (wbs_w_fire) begin
            if (wb_beat_r == 2'd3) begin
              wvalid_r    <= 1'b0;
              wlast_r     <= 1'b0;
              wb_w_done_r <= 1'b1;
            end else begin
              wb_beat_r <= wb_beat_r + 2'd1;
              wdata_r   <= wb_data_r[wb_beat_r + 2'd1];
              wstrb_r   <= 4'hF;
              wlast_r   <= (wb_beat_r == 2'd2);
            end
          end
          if (wbs_aw_done_next && wbs_w_done_next) begin
            bready_r   <= 1'b1;
            wb_state_r <= WBS_B;
          end
        end

        WBS_B: begin
          if (io_axi_bvalid && bready_r) begin
            bready_r <= 1'b0;
            if (io_axi_bresp != 2'b00) begin
              axi_err_r <= 1'b1;
              // Do NOT clear dirty bit on failed writeback!
            end else if (wb_is_flush_r) begin
              if (!wb_flush_way_r) begin
                dirty_w0_r[wb_flush_idx_r] <= 1'b0;
              end
            end
            wb_valid_r    <= 1'b0;
            wb_is_flush_r <= 1'b0;
            wb_state_r    <= WBS_IDLE;
          end
        end

        default: wb_state_r <= WBS_IDLE;
      endcase

      // =====================================================================
      // Main DCache FSM
      // =====================================================================
      case (state_r)
        ST_IDLE: begin
          arvalid_r        <= 1'b0;
          rready_r         <= 1'b0;
          wait_for_mmio_r  <= 1'b0;
          wait_for_flush_r <= 1'b0;

          if (flush_req && !flush_done_r) begin
            flush_idx_r     <= {IDX_BITS{1'b0}};
            flush_way_r     <= 1'b0;
            flush_rd_wait_r <= 1'b0;
            flush_last_r    <= 1'b0;
            if (wb_valid_r) begin
              wait_for_flush_r <= 1'b1;
              state_r          <= ST_WAIT_WB;
            end else begin
              state_r <= ST_FLUSH_SCAN;
            end
          end else if (req_valid && !flush_req) begin
            if (fast_hit) begin
              hits_r <= hits_r + 64'd1;
              if (req_wen && fast_hit_w0) begin
                data_w0_r[{req_idx, req_word}] <= fast_new_word;
                dirty_w0_r[req_idx]            <= 1'b1;
              end
            end else if (req_cacheable && req_unaligned) begin
              req_addr_r  <= req_addr;
              req_size_r  <= req_size;
              req_wen_r   <= req_wen;
              req_wdata_r <= req_wdata;
              req_wmask_r <= req_wmask;
              unaligned_r <= 1'b1;
              sub_step_r  <= 1'b0;
              cur_waddr_r <= req_addr[31:2];
              if (SYNC_READ != 0) begin
                rd_valid_w0_r <= valid_w0_r[req_idx];
                rd_dirty_w0_r <= dirty_w0_r[req_idx];
                rd_tag_w0_r   <= tag_w0_r[req_idx];
                rd_data_w0_r  <= data_w0_r[{req_idx, req_word}];
                state_r       <= ST_UNALIGN_CHECK;
              end else begin
                state_r       <= ST_UNALIGN_CHECK;
              end
            end else if (req_cacheable) begin
              req_addr_r  <= req_addr;
              req_size_r  <= req_size;
              req_wen_r   <= req_wen;
              req_wdata_r <= req_wdata;
              req_wmask_r <= req_wmask;
              unaligned_r <= 1'b0;
              sub_step_r  <= 1'b0;
              cur_waddr_r <= req_addr[31:2];
              if (SYNC_READ != 0) begin
                rd_valid_w0_r <= valid_w0_r[req_idx];
                rd_dirty_w0_r <= dirty_w0_r[req_idx];
                rd_tag_w0_r   <= tag_w0_r[req_idx];
                rd_data_w0_r  <= data_w0_r[{req_idx, req_word}];
                state_r       <= ST_TAG_CMP;
              end else begin
                // SYNC_READ == 0 aligned miss
                misses_r   <= misses_r + 64'd1;
                fill_way_r <= idle_fill_way;
                if (wb_addr_match_req || (idle_vic_valid && idle_vic_dirty && wb_valid_r)) begin
                  state_r <= ST_WAIT_WB;
                end else begin
                  if (idle_vic_valid && idle_vic_dirty) begin
                    // Move dirty victim from idle_fill_way to WB buffer & start background AW/W/B drain
                    wb_valid_r     <= 1'b1;
                    wb_is_flush_r  <= 1'b0;
                    wb_line_addr_r <= {idle_vic_tag, req_idx};
                    wb_data_r[0]   <= idle_fill_way ? w1_req_line0 : data_w0_r[{req_idx, 2'd0}];
                    wb_data_r[1]   <= idle_fill_way ? w1_req_line1 : data_w0_r[{req_idx, 2'd1}];
                    wb_data_r[2]   <= idle_fill_way ? w1_req_line2 : data_w0_r[{req_idx, 2'd2}];
                    wb_data_r[3]   <= idle_fill_way ? w1_req_line3 : data_w0_r[{req_idx, 2'd3}];
                    wb_state_r     <= WBS_AW;
                    wb_beat_r      <= 2'd0;
                    wb_aw_done_r   <= 1'b0;
                    wb_w_done_r    <= 1'b0;
                    awvalid_r      <= 1'b1;
                    awaddr_r       <= {idle_vic_tag, req_idx, 4'b0000};
                    awlen_r        <= 8'd3;
                    awsize_r       <= 3'b010;
                    wvalid_r       <= 1'b1;
                    wdata_r        <= idle_fill_way ? w1_req_line0 : data_w0_r[{req_idx, 2'd0}];
                    wstrb_r        <= 4'hF;
                    wlast_r        <= 1'b0;
                    if (!idle_fill_way) begin
                      valid_w0_r[req_idx] <= 1'b0;
                      dirty_w0_r[req_idx] <= 1'b0;
                    end
                  end
                  // Immediately issue AR refill concurrently!
                  beat_cnt_r   <= 2'd0;
                  refill_err_r <= 1'b0;
                  arvalid_r    <= 1'b1;
                  araddr_r     <= {req_addr[31:4], 4'b0000};
                  arlen_r      <= 8'd3;
                  arsize_r     <= 3'b010;
                  state_r      <= ST_REFILL_AR;
                end
              end
            end else begin
              // Uncached MMIO (or non-PMEM straddling unaligned)
              mmio_pulse_r    <= 1'b1;
              req_addr_r      <= req_addr;
              req_size_r      <= req_size;
              req_wen_r       <= req_wen;
              req_wdata_r     <= req_wdata;
              req_wmask_r     <= req_wmask;
              req_mmio_word_r <= req_mmio_word;
              unaligned_r     <= req_unaligned;
              sub_step_r      <= 1'b0;
              if (req_wen) begin
                if (wb_valid_r) begin
                  wait_for_mmio_r <= 1'b1;
                  state_r         <= ST_WAIT_WB;
                end else begin
                  awvalid_r      <= 1'b1;
                  awaddr_r       <= req_mmio_word ? {req_addr[31:2], 2'b00} : req_addr;
                  awlen_r        <= 8'd0;
                  awsize_r       <= req_mmio_word ? 3'b010 : {1'b0, req_size};
                  wvalid_r       <= 1'b1;
                  wdata_r        <= fast_wdata_sh;
                  wstrb_r        <= fast_wmask_sh;
                  wlast_r        <= 1'b1;
                  mmio_aw_done_r <= 1'b0;
                  mmio_w_done_r  <= 1'b0;
                  state_r        <= ST_MMIO_AW;
                end
              end else begin
                arvalid_r <= 1'b1;
                araddr_r  <= req_mmio_word ? {req_addr[31:2], 2'b00} : req_addr;
                arlen_r   <= 8'd0;
                arsize_r  <= req_mmio_word ? 3'b010 : {1'b0, req_size};
                state_r   <= ST_MMIO_AR;
              end
            end
          end
        end

        ST_TAG_CMP: begin
          // Only entered when SYNC_READ != 0 for aligned cacheable access
          if (cur_hit) begin
            hits_r <= hits_r + 64'd1;
            if (req_wen_r && cur_hit_w0) begin
              data_w0_r[{cur_idx, cur_word}] <= cur_new_word;
              dirty_w0_r[cur_idx]            <= 1'b1;
            end
            state_r <= ST_IDLE;
          end else begin
            misses_r   <= misses_r + 64'd1;
            fill_way_r <= cur_fill_way;
            if (wb_addr_match_cur || (cur_vic_valid && cur_vic_dirty && wb_valid_r)) begin
              state_r <= ST_WAIT_WB;
            end else if (cur_vic_valid && cur_vic_dirty) begin
              evict_for_flush_r <= 1'b0;
              evict_way_r       <= cur_fill_way;
              evict_tag_r       <= cur_vic_tag;
              evict_idx_r       <= cur_idx;
              evict_beat_r      <= 2'd0;
              evict_rd_data_r   <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
              state_r           <= ST_EVICT_RD;
            end else begin
              beat_cnt_r   <= 2'd0;
              refill_err_r <= 1'b0;
              arvalid_r    <= 1'b1;
              araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
              arlen_r      <= 8'd3;
              arsize_r     <= 3'b010;
              state_r      <= ST_REFILL_AR;
            end
          end
        end

        ST_WAIT_WB: begin
          if (!wb_valid_r) begin
            if (wait_for_flush_r) begin
              wait_for_flush_r <= 1'b0;
              state_r          <= ST_FLUSH_SCAN;
            end else if (wait_for_mmio_r) begin
              wait_for_mmio_r <= 1'b0;
              awvalid_r       <= 1'b1;
              awaddr_r        <= req_mmio_word_r ? {req_addr_r[31:2], 2'b00} : req_addr_r;
              awlen_r         <= 8'd0;
              awsize_r        <= req_mmio_word_r ? 3'b010 : {1'b0, req_size_r};
              wvalid_r        <= 1'b1;
              wdata_r         <= sub_wdata;
              wstrb_r         <= sub_wmask;
              wlast_r         <= 1'b1;
              mmio_aw_done_r  <= 1'b0;
              mmio_w_done_r   <= 1'b0;
              state_r         <= ST_MMIO_AW;
            end else begin
              // Cache miss waited for WB buffer to become free / drain matching line
              if (wait_vic_valid && wait_vic_dirty) begin
                if (SYNC_READ != 0) begin
                  evict_for_flush_r <= 1'b0;
                  evict_way_r       <= fill_way_r;
                  evict_tag_r       <= wait_vic_tag;
                  evict_idx_r       <= cur_idx;
                  evict_beat_r      <= 2'd0;
                  evict_rd_data_r   <= fill_way_r ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                  state_r           <= ST_EVICT_RD;
                end else begin
                  wb_valid_r     <= 1'b1;
                  wb_is_flush_r  <= 1'b0;
                  wb_line_addr_r <= {wait_vic_tag, cur_idx};
                  wb_data_r[0]   <= fill_way_r ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                  wb_data_r[1]   <= fill_way_r ? w1_cur_line1 : data_w0_r[{cur_idx, 2'd1}];
                  wb_data_r[2]   <= fill_way_r ? w1_cur_line2 : data_w0_r[{cur_idx, 2'd2}];
                  wb_data_r[3]   <= fill_way_r ? w1_cur_line3 : data_w0_r[{cur_idx, 2'd3}];
                  wb_state_r     <= WBS_AW;
                  wb_beat_r      <= 2'd0;
                  wb_aw_done_r   <= 1'b0;
                  wb_w_done_r    <= 1'b0;
                  awvalid_r      <= 1'b1;
                  awaddr_r       <= {wait_vic_tag, cur_idx, 4'b0000};
                  awlen_r        <= 8'd3;
                  awsize_r       <= 3'b010;
                  wvalid_r       <= 1'b1;
                  wdata_r        <= fill_way_r ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                  wstrb_r        <= 4'hF;
                  wlast_r        <= 1'b0;
                  if (!fill_way_r) begin
                    valid_w0_r[cur_idx] <= 1'b0;
                    dirty_w0_r[cur_idx] <= 1'b0;
                  end
                  beat_cnt_r     <= 2'd0;
                  refill_err_r   <= 1'b0;
                  arvalid_r      <= 1'b1;
                  araddr_r       <= {cur_waddr_r[29:2], 4'b0000};
                  arlen_r        <= 8'd3;
                  arsize_r       <= 3'b010;
                  state_r        <= ST_REFILL_AR;
                end
              end else begin
                beat_cnt_r   <= 2'd0;
                refill_err_r <= 1'b0;
                arvalid_r    <= 1'b1;
                araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
                arlen_r      <= 8'd3;
                arsize_r     <= 3'b010;
                state_r      <= ST_REFILL_AR;
              end
            end
          end
        end

        ST_EVICT_RD: begin
          // Single-port SRAM sequential read of 4 words into wb_data_r (SYNC_READ != 0)
          wb_data_r[evict_beat_r] <= evict_rd_data_r;
          if (evict_beat_r == 2'd3) begin
            wb_valid_r     <= 1'b1;
            wb_is_flush_r  <= evict_for_flush_r;
            wb_flush_way_r <= evict_way_r;
            wb_flush_idx_r <= evict_idx_r;
            wb_line_addr_r <= {evict_tag_r, evict_idx_r};
            wb_state_r     <= WBS_AW;
            wb_beat_r      <= 2'd0;
            wb_aw_done_r   <= 1'b0;
            wb_w_done_r    <= 1'b0;
            awvalid_r      <= 1'b1;
            awaddr_r       <= {evict_tag_r, evict_idx_r, 4'b0000};
            awlen_r        <= 8'd3;
            awsize_r       <= 3'b010;
            wvalid_r       <= 1'b1;
            wdata_r        <= wb_data_r[0];
            wstrb_r        <= 4'hF;
            wlast_r        <= 1'b0;
            if (evict_for_flush_r) begin
              wait_for_flush_r <= 1'b1;
              state_r          <= ST_WAIT_WB;
              if (flush_at_last) begin
                flush_last_r <= 1'b1;
              end else if (flush_idx_r == LAST_SET) begin
                flush_idx_r <= {IDX_BITS{1'b0}};
                flush_way_r <= 1'b1;
              end else begin
                flush_idx_r <= flush_idx_r + IDX_ONE;
              end
            end else begin
              if (!evict_way_r) begin
                valid_w0_r[evict_idx_r] <= 1'b0;
                dirty_w0_r[evict_idx_r] <= 1'b0;
              end
              beat_cnt_r   <= 2'd0;
              refill_err_r <= 1'b0;
              arvalid_r    <= 1'b1;
              araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
              arlen_r      <= 8'd3;
              arsize_r     <= 3'b010;
              state_r      <= ST_REFILL_AR;
            end
          end else begin
            evict_beat_r    <= evict_next_beat;
            evict_rd_data_r <= evict_way_r ? w1_evict_next_word : data_w0_r[{evict_idx_r, evict_next_beat}];
          end
        end

        ST_UNALIGN_RD: begin
          // Registered read for high-word check in SYNC_READ != 0
          rd_valid_w0_r <= valid_w0_r[cur_idx];
          rd_dirty_w0_r <= dirty_w0_r[cur_idx];
          rd_tag_w0_r   <= tag_w0_r[cur_idx];
          rd_data_w0_r  <= data_w0_r[{cur_idx, cur_word}];
          state_r       <= ST_UNALIGN_CHECK;
        end

        ST_UNALIGN_CHECK: begin
          if (cur_hit) begin
            hits_r <= hits_r + 64'd1;
            if (req_wen_r) begin
              if (cur_hit_w0) begin
                data_w0_r[{cur_idx, cur_word}] <= cur_new_word;
                dirty_w0_r[cur_idx]            <= 1'b1;
              end
              if (!sub_step_r) begin
                sub_step_r  <= 1'b1;
                cur_waddr_r <= next_hi_waddr;
                state_r     <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= 32'd0;
                state_r     <= ST_RESP;
              end
            end else begin
              if (!sub_step_r) begin
                lo_word_hi_r <= cur_old_word[31:8];
                sub_step_r   <= 1'b1;
                cur_waddr_r  <= next_hi_waddr;
                state_r      <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= unalign_combined;
                state_r     <= ST_RESP;
              end
            end
          end else begin
            misses_r   <= misses_r + 64'd1;
            fill_way_r <= cur_fill_way;
            if (wb_addr_match_cur || (cur_vic_valid && cur_vic_dirty && wb_valid_r)) begin
              state_r <= ST_WAIT_WB;
            end else if (cur_vic_valid && cur_vic_dirty) begin
              if (SYNC_READ != 0) begin
                evict_for_flush_r <= 1'b0;
                evict_way_r       <= cur_fill_way;
                evict_tag_r       <= cur_vic_tag;
                evict_idx_r       <= cur_idx;
                evict_beat_r      <= 2'd0;
                evict_rd_data_r   <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                state_r           <= ST_EVICT_RD;
              end else begin
                wb_valid_r     <= 1'b1;
                wb_is_flush_r  <= 1'b0;
                wb_line_addr_r <= {cur_vic_tag, cur_idx};
                wb_data_r[0]   <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                wb_data_r[1]   <= cur_fill_way ? w1_cur_line1 : data_w0_r[{cur_idx, 2'd1}];
                wb_data_r[2]   <= cur_fill_way ? w1_cur_line2 : data_w0_r[{cur_idx, 2'd2}];
                wb_data_r[3]   <= cur_fill_way ? w1_cur_line3 : data_w0_r[{cur_idx, 2'd3}];
                wb_state_r     <= WBS_AW;
                wb_beat_r      <= 2'd0;
                wb_aw_done_r   <= 1'b0;
                wb_w_done_r    <= 1'b0;
                awvalid_r      <= 1'b1;
                awaddr_r       <= {cur_vic_tag, cur_idx, 4'b0000};
                awlen_r        <= 8'd3;
                awsize_r       <= 3'b010;
                wvalid_r       <= 1'b1;
                wdata_r        <= cur_fill_way ? w1_cur_line0 : data_w0_r[{cur_idx, 2'd0}];
                wstrb_r        <= 4'hF;
                wlast_r        <= 1'b0;
                if (!cur_fill_way) begin
                  valid_w0_r[cur_idx] <= 1'b0;
                  dirty_w0_r[cur_idx] <= 1'b0;
                end
                beat_cnt_r     <= 2'd0;
                refill_err_r   <= 1'b0;
                arvalid_r      <= 1'b1;
                araddr_r       <= {cur_waddr_r[29:2], 4'b0000};
                arlen_r        <= 8'd3;
                arsize_r       <= 3'b010;
                state_r        <= ST_REFILL_AR;
              end
            end else begin
              beat_cnt_r   <= 2'd0;
              refill_err_r <= 1'b0;
              arvalid_r    <= 1'b1;
              araddr_r     <= {cur_waddr_r[29:2], 4'b0000};
              arlen_r      <= 8'd3;
              arsize_r     <= 3'b010;
              state_r      <= ST_REFILL_AR;
            end
          end
        end

        ST_REFILL_AR: begin
          if (arvalid_r && io_axi_arready) begin
            arvalid_r <= 1'b0;
            rready_r  <= 1'b1;
            state_r   <= ST_REFILL_R;
          end
        end

        ST_REFILL_R: begin
          if (io_axi_rvalid && rready_r) begin
            if (io_axi_rresp != 2'b00) begin
              axi_err_r    <= 1'b1;
              refill_err_r <= 1'b1;
            end
            if (!fill_way_r) begin
              data_w0_r[{cur_idx, beat_cnt_r}] <= io_axi_rdata;
            end
            if (beat_cnt_r == cur_word) begin
              refill_word_r <= io_axi_rdata;
            end
            if (io_axi_rlast) begin
              rready_r <= 1'b0;
              if (!refill_err_r && (io_axi_rresp == 2'b00)) begin
                if (!fill_way_r) begin
                  valid_w0_r[cur_idx] <= 1'b1;
                  dirty_w0_r[cur_idx] <= 1'b0;
                  tag_w0_r[cur_idx]   <= cur_tag;
                end
              end else if (!fill_way_r) begin
                valid_w0_r[cur_idx] <= 1'b0;
                dirty_w0_r[cur_idx] <= 1'b0;
              end
              state_r <= ST_FINISH;
            end else begin
              beat_cnt_r <= beat_cnt_r + 2'd1;
            end
          end
        end

        ST_FINISH: begin
          if (refill_err_r) begin
            // Abort immediately on refill error (prevents torn unaligned stores)
            resp_data_r <= 32'd0;
            state_r     <= ST_RESP;
          end else if (!unaligned_r) begin
            if (req_wen_r) begin
              if (!fill_way_r) begin
                data_w0_r[{cur_idx, cur_word}] <= ref_new_word;
                dirty_w0_r[cur_idx]            <= 1'b1;
              end
              resp_data_r <= 32'd0;
            end else begin
              resp_data_r <= refill_word_r >> {lat_boff, 3'b000};
            end
            state_r <= ST_RESP;
          end else begin
            if (req_wen_r) begin
              if (!fill_way_r) begin
                data_w0_r[{cur_idx, cur_word}] <= ref_new_word;
                dirty_w0_r[cur_idx]            <= 1'b1;
              end
              if (!sub_step_r) begin
                sub_step_r  <= 1'b1;
                cur_waddr_r <= next_hi_waddr;
                state_r     <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= 32'd0;
                state_r     <= ST_RESP;
              end
            end else begin
              if (!sub_step_r) begin
                lo_word_hi_r <= refill_word_r[31:8];
                sub_step_r   <= 1'b1;
                cur_waddr_r  <= next_hi_waddr;
                state_r      <= (SYNC_READ != 0) ? ST_UNALIGN_RD : ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= ref_unalign_combined;
                state_r     <= ST_RESP;
              end
            end
          end
        end

        ST_MMIO_AR: begin
          if (arvalid_r && io_axi_arready) begin
            arvalid_r <= 1'b0;
            rready_r  <= 1'b1;
            state_r   <= ST_MMIO_R;
          end
        end

        ST_MMIO_R: begin
          if (io_axi_rvalid && rready_r) begin
            rready_r <= 1'b0;
            if (io_axi_rresp != 2'b00) begin
              axi_err_r   <= 1'b1;
              resp_data_r <= 32'd0;
              state_r     <= ST_RESP;
            end else if (!unaligned_r) begin
              resp_data_r <= io_axi_rdata >> {lat_boff, 3'b000};
              state_r     <= ST_RESP;
            end else if (!sub_step_r) begin
              lo_word_hi_r <= io_axi_rdata[31:8];
              sub_step_r   <= 1'b1;
              arvalid_r    <= 1'b1;
              araddr_r     <= {next_hi_waddr, 2'b00};
              arlen_r      <= 8'd0;
              arsize_r     <= 3'b010;
              state_r      <= ST_MMIO_AR;
            end else begin
              resp_data_r <= mmio_unalign_combined;
              state_r     <= ST_RESP;
            end
          end
        end

        ST_MMIO_AW: begin
          // AMBA AXI4 §A3.3.1: AWVALID and WVALID asserted simultaneously;
          // latch AW and W handshakes independently (same-cycle, AW-first, or W-first).
          if (mmio_aw_fire) begin
            awvalid_r      <= 1'b0;
            mmio_aw_done_r <= 1'b1;
          end
          if (mmio_w_fire) begin
            wvalid_r      <= 1'b0;
            wlast_r       <= 1'b0;
            mmio_w_done_r <= 1'b1;
          end
          if (mmio_aw_done_next && mmio_w_done_next) begin
            bready_r <= 1'b1;
            state_r  <= ST_MMIO_B;
          end
        end

        ST_MMIO_B: begin
          if (io_axi_bvalid && bready_r) begin
            bready_r <= 1'b0;
            if (io_axi_bresp != 2'b00) begin
              axi_err_r   <= 1'b1;
              resp_data_r <= 32'd0;
              state_r     <= ST_RESP;
            end else if (unaligned_r && !sub_step_r) begin
              sub_step_r     <= 1'b1;
              awvalid_r      <= 1'b1;
              awaddr_r       <= {next_hi_waddr, 2'b00};
              awlen_r        <= 8'd0;
              awsize_r       <= 3'b010;
              wvalid_r       <= 1'b1;
              wdata_r        <= w64_shifted[63:32];
              wstrb_r        <= m8_shifted[7:4];
              wlast_r        <= 1'b1;
              mmio_aw_done_r <= 1'b0;
              mmio_w_done_r  <= 1'b0;
              state_r        <= ST_MMIO_AW;
            end else begin
              resp_data_r <= 32'd0;
              state_r     <= ST_RESP;
            end
          end
        end

        ST_RESP: begin
          state_r <= ST_IDLE;
        end

        ST_FLUSH_SCAN: begin
          // Flush all dirty lines across way 0 (and way 1 when NUM_WAYS==2) via WB buffer
          // (waits for each line so bresp failure preserves dirty_w0_r / dirty_w1_r)
          if (wb_valid_r) begin
            // Wait for WB buffer to finish
          end else if (flush_last_r) begin
            flush_last_r <= 1'b0;
            flush_done_r <= 1'b1;
            state_r      <= ST_IDLE;
          end else if (SYNC_READ != 0 && !flush_rd_wait_r) begin
            rd_valid_w0_r   <= valid_w0_r[flush_idx_r];
            rd_dirty_w0_r   <= dirty_w0_r[flush_idx_r];
            rd_tag_w0_r     <= tag_w0_r[flush_idx_r];
            flush_rd_wait_r <= 1'b1;
          end else begin
            flush_rd_wait_r <= 1'b0;
            if (flush_cur_valid && flush_cur_dirty) begin
              if (SYNC_READ != 0) begin
                evict_for_flush_r <= 1'b1;
                evict_way_r       <= flush_way_r;
                evict_tag_r       <= flush_cur_tag;
                evict_idx_r       <= flush_idx_r;
                evict_beat_r      <= 2'd0;
                evict_rd_data_r   <= flush_way_r ? w1_flush_line0 : data_w0_r[{flush_idx_r, 2'd0}];
                state_r           <= ST_EVICT_RD;
              end else begin
                wb_valid_r     <= 1'b1;
                wb_is_flush_r  <= 1'b1;
                wb_flush_way_r <= flush_way_r;
                wb_flush_idx_r <= flush_idx_r;
                wb_line_addr_r <= {flush_cur_tag, flush_idx_r};
                wb_data_r[0]   <= flush_way_r ? w1_flush_line0 : data_w0_r[{flush_idx_r, 2'd0}];
                wb_data_r[1]   <= flush_way_r ? w1_flush_line1 : data_w0_r[{flush_idx_r, 2'd1}];
                wb_data_r[2]   <= flush_way_r ? w1_flush_line2 : data_w0_r[{flush_idx_r, 2'd2}];
                wb_data_r[3]   <= flush_way_r ? w1_flush_line3 : data_w0_r[{flush_idx_r, 2'd3}];
                wb_state_r     <= WBS_AW;
                wb_beat_r      <= 2'd0;
                wb_aw_done_r   <= 1'b0;
                wb_w_done_r    <= 1'b0;
                awvalid_r      <= 1'b1;
                awaddr_r       <= {flush_cur_tag, flush_idx_r, 4'b0000};
                awlen_r        <= 8'd3;
                awsize_r       <= 3'b010;
                wvalid_r       <= 1'b1;
                wdata_r        <= flush_way_r ? w1_flush_line0 : data_w0_r[{flush_idx_r, 2'd0}];
                wstrb_r        <= 4'hF;
                wlast_r        <= 1'b0;
                if (flush_at_last) begin
                  flush_last_r <= 1'b1;
                end else if (flush_idx_r == LAST_SET) begin
                  flush_idx_r <= {IDX_BITS{1'b0}};
                  flush_way_r <= 1'b1;
                end else begin
                  flush_idx_r <= flush_idx_r + IDX_ONE;
                end
              end
            end else if (flush_at_last) begin
              flush_done_r <= 1'b1;
              state_r      <= ST_IDLE;
            end else if (flush_idx_r == LAST_SET) begin
              flush_idx_r <= {IDX_BITS{1'b0}};
              flush_way_r <= 1'b1;
            end else begin
              flush_idx_r <= flush_idx_r + IDX_ONE;
            end
          end
        end

        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule
