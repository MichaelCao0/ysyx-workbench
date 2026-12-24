// Parameterized Direct-Mapped Write-Back DCache (NUM_SETS x 4 words = 16 B/line)
// Features:
// - Parameterized NUM_SETS (default 128 = 2KB; 16 = 256B / 32 = 512B for 55nm P&R)
// - SYNC_READ=0 (1-cycle combinational hit) or SYNC_READ=1 (registered SRAM-style read)
// - 1-line Non-Blocking Write Buffer: evicts dirty victim into WB buffer and immediately issues
//   AR/R refill concurrently with background AW/W/B drain; drains on WB-full, addr-match, MMIO, fence.i
// - Tight 128MB PMEM cacheability checked on BOTH low and high words for unaligned accesses
// - Aborts high-word sub-step on low-word refill/bus error; preserves dirty bit on failed writeback
module rv32e_dcache #(
  parameter integer NUM_SETS  = 128,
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
  localparam [3:0] ST_MMIO_W        = 4'd12;
  localparam [3:0] ST_MMIO_B        = 4'd13;
  localparam [3:0] ST_RESP          = 4'd14;
  localparam [3:0] ST_FLUSH_SCAN    = 4'd15;

  // Background Write-Buffer FSM states
  localparam [1:0] WBS_IDLE = 2'd0;
  localparam [1:0] WBS_AW   = 2'd1;
  localparam [1:0] WBS_W    = 2'd2;
  localparam [1:0] WBS_B    = 2'd3;

  // Cache arrays
  reg                valid_r [0:NUM_SETS-1];
  reg                dirty_r [0:NUM_SETS-1];
  reg [TAG_BITS-1:0] tag_r   [0:NUM_SETS-1];
  reg [31:0]         data_r  [0:TOTAL_WORDS-1];

  // Registered read buffers (used when SYNC_READ != 0)
  reg                rd_valid_r;
  reg                rd_dirty_r;
  reg [TAG_BITS-1:0] rd_tag_r;
  reg [31:0]         rd_data_r;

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

  // Unaligned 2-word split state
  reg        unaligned_r;
  reg        sub_step_r;     // 0 = low word, 1 = high word
  reg [29:0] cur_waddr_r;
  reg [23:0] lo_word_hi_r;

  // Flush & evict-read state
  reg [IDX_BITS-1:0] flush_idx_r;
  reg                flush_rd_wait_r;
  reg                flush_last_r;
  reg [1:0]          evict_beat_r;
  reg                evict_for_flush_r;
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
  reg                wb_is_flush_r;
  reg [IDX_BITS-1:0] wb_flush_idx_r;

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
  wire fast_hit = (SYNC_READ == 0) && (state_r == ST_IDLE) && req_valid && !flush_req &&
                  req_cacheable && !req_unaligned &&
                  valid_r[req_idx] && (tag_r[req_idx] == req_tag);

  wire [31:0] fast_wdata_sh = req_wdata << {req_boff, 3'b000};
  wire [3:0]  fast_wmask_sh = req_wmask << req_boff;
  wire [31:0] fast_old_word = data_r[{req_idx, req_word}];
  wire [31:0] fast_new_word = {
    fast_wmask_sh[3] ? fast_wdata_sh[31:24] : fast_old_word[31:24],
    fast_wmask_sh[2] ? fast_wdata_sh[23:16] : fast_old_word[23:16],
    fast_wmask_sh[1] ? fast_wdata_sh[15:8]  : fast_old_word[15:8],
    fast_wmask_sh[0] ? fast_wdata_sh[7:0]   : fast_old_word[7:0]
  };
  wire [31:0] fast_rdata = fast_old_word >> {req_boff, 3'b000};

  // Latched-request helpers
  wire [IDX_BITS-1:0] cur_idx   = cur_waddr_r[1+IDX_BITS:2];
  wire [TAG_BITS-1:0] cur_tag   = cur_waddr_r[29:2+IDX_BITS];
  wire [1:0]          cur_word  = cur_waddr_r[1:0];
  wire [1:0]          lat_boff  = req_addr_r[1:0];

  wire cur_valid_v = (SYNC_READ != 0) ? rd_valid_r : valid_r[cur_idx];
  wire cur_dirty_v = (SYNC_READ != 0) ? rd_dirty_r : dirty_r[cur_idx];
  wire [TAG_BITS-1:0] cur_tag_v = (SYNC_READ != 0) ? rd_tag_r : tag_r[cur_idx];
  wire cur_hit     = cur_valid_v && (cur_tag_v == cur_tag);

  // Sync-mode aligned hit response in ST_TAG_CMP
  wire sync_hit_resp = (SYNC_READ != 0) && (state_r == ST_TAG_CMP) && cur_hit;

  wire [63:0] w64_shifted = {32'd0, req_wdata_r} << {lat_boff, 3'b000};
  wire [7:0]  m8_shifted  = {4'd0,  req_wmask_r} << lat_boff;
  wire [31:0] sub_wdata   = (!unaligned_r || !sub_step_r) ? w64_shifted[31:0] : w64_shifted[63:32];
  wire [3:0]  sub_wmask   = (!unaligned_r || !sub_step_r) ? m8_shifted[3:0]   : m8_shifted[7:4];

  wire [31:0] cur_old_word = (SYNC_READ != 0) ? rd_data_r : data_r[{cur_idx, cur_word}];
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

  wire [31:0] sync_hit_rdata = rd_data_r >> {lat_boff, 3'b000};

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

  // WB hazard checks for current miss
  wire wb_addr_match_req = wb_valid_r && (wb_line_addr_r == req_addr[31:4]);
  wire wb_addr_match_cur = wb_valid_r && (wb_line_addr_r == cur_waddr_r[29:2]);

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

  always @(posedge clock) begin
    if (reset) begin
      for (i = 0; i < NUM_SETS; i = i + 1) begin
        valid_r[i] <= 1'b0;
        dirty_r[i] <= 1'b0;
        tag_r[i]   <= {TAG_BITS{1'b0}};
      end
      rd_valid_r       <= 1'b0;
      rd_dirty_r       <= 1'b0;
      rd_tag_r         <= {TAG_BITS{1'b0}};
      rd_data_r        <= 32'd0;
      state_r          <= ST_IDLE;
      flush_done_r     <= 1'b0;
      req_addr_r       <= 32'd0;
      req_size_r       <= 2'd0;
      req_wen_r        <= 1'b0;
      req_wdata_r      <= 32'd0;
      req_wmask_r      <= 4'd0;
      req_mmio_word_r  <= 1'b0;
      wait_for_mmio_r  <= 1'b0;
      wait_for_flush_r <= 1'b0;
      unaligned_r      <= 1'b0;
      sub_step_r       <= 1'b0;
      cur_waddr_r      <= 30'd0;
      lo_word_hi_r     <= 24'd0;
      flush_idx_r      <= {IDX_BITS{1'b0}};
      flush_rd_wait_r  <= 1'b0;
      flush_last_r     <= 1'b0;
      evict_beat_r     <= 2'd0;
      evict_for_flush_r<= 1'b0;
      evict_tag_r      <= {TAG_BITS{1'b0}};
      evict_idx_r      <= {IDX_BITS{1'b0}};
      beat_cnt_r       <= 2'd0;
      refill_err_r     <= 1'b0;
      refill_word_r    <= 32'd0;
      resp_data_r      <= 32'd0;
      mmio_pulse_r     <= 1'b0;
      wb_valid_r       <= 1'b0;
      wb_state_r       <= WBS_IDLE;
      wb_line_addr_r   <= 28'd0;
      wb_data_r[0]     <= 32'd0;
      wb_data_r[1]     <= 32'd0;
      wb_data_r[2]     <= 32'd0;
      wb_data_r[3]     <= 32'd0;
      wb_beat_r        <= 2'd0;
      wb_is_flush_r    <= 1'b0;
      wb_flush_idx_r   <= {IDX_BITS{1'b0}};
      awvalid_r        <= 1'b0;
      awaddr_r         <= 32'd0;
      awlen_r          <= 8'd0;
      awsize_r         <= 3'b010;
      wvalid_r         <= 1'b0;
      wdata_r          <= 32'd0;
      wstrb_r          <= 4'd0;
      wlast_r          <= 1'b0;
      bready_r         <= 1'b0;
      arvalid_r        <= 1'b0;
      araddr_r         <= 32'd0;
      arlen_r          <= 8'd0;
      arsize_r         <= 3'b010;
      rready_r         <= 1'b0;
      hits_r           <= 64'd0;
      misses_r         <= 64'd0;
      axi_err_r        <= 1'b0;
    end else begin
      mmio_pulse_r <= 1'b0;
      flush_done_r <= 1'b0;

      // =====================================================================
      // Independent Background Write-Buffer FSM (drives AXI4 AW/W/B)
      // =====================================================================
      case (wb_state_r)
        WBS_IDLE: ;

        WBS_AW: begin
          if (awvalid_r && io_axi_awready) begin
            awvalid_r  <= 1'b0;
            wvalid_r   <= 1'b1;
            wdata_r    <= wb_data_r[0];
            wstrb_r    <= 4'hF;
            wlast_r    <= 1'b0;
            wb_beat_r  <= 2'd0;
            wb_state_r <= WBS_W;
          end
        end

        WBS_W: begin
          if (wvalid_r && io_axi_wready) begin
            if (wb_beat_r == 2'd3) begin
              wvalid_r   <= 1'b0;
              wlast_r    <= 1'b0;
              bready_r   <= 1'b1;
              wb_state_r <= WBS_B;
            end else begin
              wb_beat_r <= wb_beat_r + 2'd1;
              wdata_r   <= wb_data_r[wb_beat_r + 2'd1];
              wstrb_r   <= 4'hF;
              wlast_r   <= (wb_beat_r == 2'd2);
            end
          end
        end

        WBS_B: begin
          if (io_axi_bvalid && bready_r) begin
            bready_r <= 1'b0;
            if (io_axi_bresp != 2'b00) begin
              axi_err_r <= 1'b1;
              // Do NOT clear dirty bit on failed writeback!
            end else if (wb_is_flush_r) begin
              dirty_r[wb_flush_idx_r] <= 1'b0;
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
              if (req_wen) begin
                data_r[{req_idx, req_word}] <= fast_new_word;
                dirty_r[req_idx]            <= 1'b1;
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
                rd_valid_r <= valid_r[req_idx];
                rd_dirty_r <= dirty_r[req_idx];
                rd_tag_r   <= tag_r[req_idx];
                rd_data_r  <= data_r[{req_idx, req_word}];
                state_r    <= ST_UNALIGN_CHECK;
              end else begin
                state_r    <= ST_UNALIGN_CHECK;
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
                rd_valid_r <= valid_r[req_idx];
                rd_dirty_r <= dirty_r[req_idx];
                rd_tag_r   <= tag_r[req_idx];
                rd_data_r  <= data_r[{req_idx, req_word}];
                state_r    <= ST_TAG_CMP;
              end else begin
                // SYNC_READ == 0 aligned miss
                misses_r <= misses_r + 64'd1;
                if (wb_addr_match_req || (valid_r[req_idx] && dirty_r[req_idx] && wb_valid_r)) begin
                  state_r <= ST_WAIT_WB;
                end else begin
                  if (valid_r[req_idx] && dirty_r[req_idx]) begin
                    // Move dirty victim to WB buffer & start background AW/W/B drain
                    wb_valid_r     <= 1'b1;
                    wb_is_flush_r  <= 1'b0;
                    wb_line_addr_r <= {tag_r[req_idx], req_idx};
                    wb_data_r[0]   <= data_r[{req_idx, 2'd0}];
                    wb_data_r[1]   <= data_r[{req_idx, 2'd1}];
                    wb_data_r[2]   <= data_r[{req_idx, 2'd2}];
                    wb_data_r[3]   <= data_r[{req_idx, 2'd3}];
                    wb_state_r     <= WBS_AW;
                    awvalid_r      <= 1'b1;
                    awaddr_r       <= {tag_r[req_idx], req_idx, 4'b0000};
                    awlen_r        <= 8'd3;
                    awsize_r       <= 3'b010;
                    valid_r[req_idx] <= 1'b0;
                    dirty_r[req_idx] <= 1'b0;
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
                  awvalid_r <= 1'b1;
                  awaddr_r  <= req_mmio_word ? {req_addr[31:2], 2'b00} : req_addr;
                  awlen_r   <= 8'd0;
                  awsize_r  <= req_mmio_word ? 3'b010 : {1'b0, req_size};
                  state_r   <= ST_MMIO_AW;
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
            if (req_wen_r) begin
              data_r[{cur_idx, cur_word}] <= cur_new_word;
              dirty_r[cur_idx]            <= 1'b1;
            end
            state_r <= ST_IDLE;
          end else begin
            misses_r <= misses_r + 64'd1;
            if (wb_addr_match_cur || (cur_valid_v && cur_dirty_v && wb_valid_r)) begin
              state_r <= ST_WAIT_WB;
            end else if (cur_valid_v && cur_dirty_v) begin
              evict_for_flush_r <= 1'b0;
              evict_tag_r       <= cur_tag_v;
              evict_idx_r       <= cur_idx;
              evict_beat_r      <= 2'd0;
              rd_data_r         <= data_r[{cur_idx, 2'd0}];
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
              state_r         <= ST_MMIO_AW;
            end else begin
              // Cache miss waited for WB buffer to become free / drain matching line
              if (cur_valid_v && cur_dirty_v) begin
                if (SYNC_READ != 0) begin
                  evict_for_flush_r <= 1'b0;
                  evict_tag_r       <= cur_tag_v;
                  evict_idx_r       <= cur_idx;
                  evict_beat_r      <= 2'd0;
                  rd_data_r         <= data_r[{cur_idx, 2'd0}];
                  state_r           <= ST_EVICT_RD;
                end else begin
                  wb_valid_r       <= 1'b1;
                  wb_is_flush_r    <= 1'b0;
                  wb_line_addr_r   <= {tag_r[cur_idx], cur_idx};
                  wb_data_r[0]     <= data_r[{cur_idx, 2'd0}];
                  wb_data_r[1]     <= data_r[{cur_idx, 2'd1}];
                  wb_data_r[2]     <= data_r[{cur_idx, 2'd2}];
                  wb_data_r[3]     <= data_r[{cur_idx, 2'd3}];
                  wb_state_r       <= WBS_AW;
                  awvalid_r        <= 1'b1;
                  awaddr_r         <= {tag_r[cur_idx], cur_idx, 4'b0000};
                  awlen_r          <= 8'd3;
                  awsize_r         <= 3'b010;
                  valid_r[cur_idx] <= 1'b0;
                  dirty_r[cur_idx] <= 1'b0;
                  beat_cnt_r       <= 2'd0;
                  refill_err_r     <= 1'b0;
                  arvalid_r        <= 1'b1;
                  araddr_r         <= {cur_waddr_r[29:2], 4'b0000};
                  arlen_r          <= 8'd3;
                  arsize_r         <= 3'b010;
                  state_r          <= ST_REFILL_AR;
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
          wb_data_r[evict_beat_r] <= rd_data_r;
          if (evict_beat_r == 2'd3) begin
            wb_valid_r     <= 1'b1;
            wb_is_flush_r  <= evict_for_flush_r;
            wb_flush_idx_r <= evict_idx_r;
            wb_line_addr_r <= {evict_tag_r, evict_idx_r};
            wb_state_r     <= WBS_AW;
            awvalid_r      <= 1'b1;
            awaddr_r       <= {evict_tag_r, evict_idx_r, 4'b0000};
            awlen_r        <= 8'd3;
            awsize_r       <= 3'b010;
            if (evict_for_flush_r) begin
              wait_for_flush_r <= 1'b1;
              state_r          <= ST_WAIT_WB;
              if (flush_idx_r == LAST_SET) begin
                flush_last_r <= 1'b1;
              end else begin
                flush_idx_r <= flush_idx_r + IDX_ONE;
              end
            end else begin
              valid_r[evict_idx_r] <= 1'b0;
              dirty_r[evict_idx_r] <= 1'b0;
              beat_cnt_r           <= 2'd0;
              refill_err_r         <= 1'b0;
              arvalid_r            <= 1'b1;
              araddr_r             <= {cur_waddr_r[29:2], 4'b0000};
              arlen_r              <= 8'd3;
              arsize_r             <= 3'b010;
              state_r              <= ST_REFILL_AR;
            end
          end else begin
            evict_beat_r <= evict_beat_r + 2'd1;
            rd_data_r    <= data_r[{evict_idx_r, evict_beat_r + 2'd1}];
          end
        end

        ST_UNALIGN_RD: begin
          // Registered read for high-word check in SYNC_READ != 0
          rd_valid_r <= valid_r[cur_idx];
          rd_dirty_r <= dirty_r[cur_idx];
          rd_tag_r   <= tag_r[cur_idx];
          rd_data_r  <= data_r[{cur_idx, cur_word}];
          state_r    <= ST_UNALIGN_CHECK;
        end

        ST_UNALIGN_CHECK: begin
          if (cur_hit) begin
            hits_r <= hits_r + 64'd1;
            if (req_wen_r) begin
              data_r[{cur_idx, cur_word}] <= cur_new_word;
              dirty_r[cur_idx]            <= 1'b1;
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
            misses_r <= misses_r + 64'd1;
            if (wb_addr_match_cur || (cur_valid_v && cur_dirty_v && wb_valid_r)) begin
              state_r <= ST_WAIT_WB;
            end else if (cur_valid_v && cur_dirty_v) begin
              if (SYNC_READ != 0) begin
                evict_for_flush_r <= 1'b0;
                evict_tag_r       <= cur_tag_v;
                evict_idx_r       <= cur_idx;
                evict_beat_r      <= 2'd0;
                rd_data_r         <= data_r[{cur_idx, 2'd0}];
                state_r           <= ST_EVICT_RD;
              end else begin
                wb_valid_r       <= 1'b1;
                wb_is_flush_r    <= 1'b0;
                wb_line_addr_r   <= {tag_r[cur_idx], cur_idx};
                wb_data_r[0]     <= data_r[{cur_idx, 2'd0}];
                wb_data_r[1]     <= data_r[{cur_idx, 2'd1}];
                wb_data_r[2]     <= data_r[{cur_idx, 2'd2}];
                wb_data_r[3]     <= data_r[{cur_idx, 2'd3}];
                wb_state_r       <= WBS_AW;
                awvalid_r        <= 1'b1;
                awaddr_r         <= {tag_r[cur_idx], cur_idx, 4'b0000};
                awlen_r          <= 8'd3;
                awsize_r         <= 3'b010;
                valid_r[cur_idx] <= 1'b0;
                dirty_r[cur_idx] <= 1'b0;
                beat_cnt_r       <= 2'd0;
                refill_err_r     <= 1'b0;
                arvalid_r        <= 1'b1;
                araddr_r         <= {cur_waddr_r[29:2], 4'b0000};
                arlen_r          <= 8'd3;
                arsize_r         <= 3'b010;
                state_r          <= ST_REFILL_AR;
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
            data_r[{cur_idx, beat_cnt_r}] <= io_axi_rdata;
            if (beat_cnt_r == cur_word) begin
              refill_word_r <= io_axi_rdata;
            end
            if (io_axi_rlast) begin
              rready_r <= 1'b0;
              if (!refill_err_r && (io_axi_rresp == 2'b00)) begin
                valid_r[cur_idx] <= 1'b1;
                dirty_r[cur_idx] <= 1'b0;
                tag_r[cur_idx]   <= cur_tag;
              end else begin
                valid_r[cur_idx] <= 1'b0;
                dirty_r[cur_idx] <= 1'b0;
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
              data_r[{cur_idx, cur_word}] <= ref_new_word;
              dirty_r[cur_idx]            <= 1'b1;
              resp_data_r                 <= 32'd0;
            end else begin
              resp_data_r <= refill_word_r >> {lat_boff, 3'b000};
            end
            state_r <= ST_RESP;
          end else begin
            if (req_wen_r) begin
              data_r[{cur_idx, cur_word}] <= ref_new_word;
              dirty_r[cur_idx]            <= 1'b1;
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
          if (awvalid_r && io_axi_awready) begin
            awvalid_r <= 1'b0;
            wvalid_r  <= 1'b1;
            wdata_r   <= sub_wdata;
            wstrb_r   <= sub_wmask;
            wlast_r   <= 1'b1;
            state_r   <= ST_MMIO_W;
          end
        end

        ST_MMIO_W: begin
          if (wvalid_r && io_axi_wready) begin
            wvalid_r <= 1'b0;
            wlast_r  <= 1'b0;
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
              sub_step_r <= 1'b1;
              awvalid_r  <= 1'b1;
              awaddr_r   <= {next_hi_waddr, 2'b00};
              awlen_r    <= 8'd0;
              awsize_r   <= 3'b010;
              state_r    <= ST_MMIO_AW;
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
          // Flush all dirty lines via WB buffer (waits for each line so bresp failure preserves dirty_r)
          if (wb_valid_r) begin
            // Wait for WB buffer to finish
          end else if (flush_last_r) begin
            flush_last_r <= 1'b0;
            flush_done_r <= 1'b1;
            state_r      <= ST_IDLE;
          end else if (SYNC_READ != 0 && !flush_rd_wait_r) begin
            rd_valid_r      <= valid_r[flush_idx_r];
            rd_dirty_r      <= dirty_r[flush_idx_r];
            rd_tag_r        <= tag_r[flush_idx_r];
            flush_rd_wait_r <= 1'b1;
          end else begin
            flush_rd_wait_r <= 1'b0;
            if (((SYNC_READ != 0) ? (rd_valid_r && rd_dirty_r) : (valid_r[flush_idx_r] && dirty_r[flush_idx_r]))) begin
              if (SYNC_READ != 0) begin
                evict_for_flush_r <= 1'b1;
                evict_tag_r       <= rd_tag_r;
                evict_idx_r       <= flush_idx_r;
                evict_beat_r      <= 2'd0;
                rd_data_r         <= data_r[{flush_idx_r, 2'd0}];
                state_r           <= ST_EVICT_RD;
              end else begin
                wb_valid_r     <= 1'b1;
                wb_is_flush_r  <= 1'b1;
                wb_flush_idx_r <= flush_idx_r;
                wb_line_addr_r <= {tag_r[flush_idx_r], flush_idx_r};
                wb_data_r[0]   <= data_r[{flush_idx_r, 2'd0}];
                wb_data_r[1]   <= data_r[{flush_idx_r, 2'd1}];
                wb_data_r[2]   <= data_r[{flush_idx_r, 2'd2}];
                wb_data_r[3]   <= data_r[{flush_idx_r, 2'd3}];
                wb_state_r     <= WBS_AW;
                awvalid_r      <= 1'b1;
                awaddr_r       <= {tag_r[flush_idx_r], flush_idx_r, 4'b0000};
                awlen_r        <= 8'd3;
                awsize_r       <= 3'b010;
                if (flush_idx_r == LAST_SET) begin
                  flush_last_r <= 1'b1;
                end else begin
                  flush_idx_r <= flush_idx_r + IDX_ONE;
                end
              end
            end else if (flush_idx_r == LAST_SET) begin
              flush_done_r <= 1'b1;
              state_r      <= ST_IDLE;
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
