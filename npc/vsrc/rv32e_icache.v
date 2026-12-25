// Parameterized Direct-Mapped / 2-Way Set-Associative ICache (NUM_SETS x NUM_WAYS x 16 B/line)
// with AXI4 INCR4 refill, 1-bit per-set LRU (NUM_WAYS=2), SYNC_READ=0/1, optional Flash XIP
// caching (CACHE_FLASH_EN=1), tight 128MB PMEM window, and RRESP error propagation.
module rv32e_icache #(
  parameter integer NUM_SETS       = 64,
  parameter integer NUM_WAYS       = 2,
  parameter integer SYNC_READ      = 0,
  parameter integer CACHE_FLASH_EN = 0
) (
  input         clock,
  input         reset,

  // CPU IFU interface
  input         req_valid,
  input  [31:0] req_addr,
  input         fence_i,
  output        resp_valid,
  output [31:0] resp_rdata,
  output        resp_err,

  // AXI4 Read-only Master interface (all outputs registered)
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
  output [63:0] perf_ic_hits,
  output [63:0] perf_ic_misses,
  output        dbg_axi_err
);
  localparam integer IDX_BITS    = $clog2(NUM_SETS);
  localparam integer TAG_BITS    = 32 - 4 - IDX_BITS;
  localparam integer TOTAL_WORDS = NUM_SETS * 4;

  /* verilator lint_off UNUSEDSIGNAL */
  wire [3:0] unused_rid     = io_axi_rid;
  wire [1:0] unused_addr_lo = req_addr[1:0];
  /* verilator lint_on UNUSEDSIGNAL */

  localparam [2:0] ST_IDLE    = 3'd0;
  localparam [2:0] ST_TAG_CMP = 3'd1;
  localparam [2:0] ST_AR      = 3'd2;
  localparam [2:0] ST_R       = 3'd3;
  localparam [2:0] ST_RESP    = 3'd4;

  // Way 0 arrays (always instantiated)
  reg                valid_w0_r [0:NUM_SETS-1];
  reg [TAG_BITS-1:0] tag_w0_r   [0:NUM_SETS-1];
  reg [31:0]         data_w0_r  [0:TOTAL_WORDS-1];

  // Way 0 registered read buffers (used when SYNC_READ != 0)
  reg                rd_valid_w0_r;
  reg [TAG_BITS-1:0] rd_tag_w0_r;
  reg [31:0]         rd_data_w0_r;

  // Way 1 + LRU read wires (driven by generate block below)
  wire                w1_req_valid;
  wire [TAG_BITS-1:0] w1_req_tag;
  wire [31:0]         w1_req_data;
  wire                lru_req;
  wire                rd_valid_w1;
  wire [TAG_BITS-1:0] rd_tag_w1;
  wire [31:0]         rd_data_w1;
  wire                rd_lru;

  reg [2:0]  state_r;
  reg [31:0] miss_addr_r;
  reg        miss_cacheable_r;
  reg        fill_way_r;
  reg        fence_seen_r;
  reg        refill_err_r;
  reg [1:0]  beat_cnt_r;
  reg [31:0] resp_data_r;

  // Registered AXI4 outputs
  reg        arvalid_r;
  reg [31:0] araddr_r;
  reg [7:0]  arlen_r;
  reg        rready_r;

  reg [63:0] hits_r;
  reg [63:0] misses_r;
  reg        axi_err_r;

  integer i;

  wire [IDX_BITS-1:0] req_idx  = req_addr[3+IDX_BITS:4];
  wire [TAG_BITS-1:0] req_tag  = req_addr[31:4+IDX_BITS];
  wire [1:0]          req_word = req_addr[3:2];

  wire req_is_pmem   = (req_addr[31:27] == 5'b10000);
  wire req_is_flash  = (CACHE_FLASH_EN != 0) && (req_addr[31:28] == 4'h3);
  wire req_cacheable = req_is_pmem || req_is_flash;

  wire [IDX_BITS-1:0] miss_idx  = miss_addr_r[3+IDX_BITS:4];
  wire [TAG_BITS-1:0] miss_tag  = miss_addr_r[31:4+IDX_BITS];
  wire [1:0]          miss_word = miss_addr_r[3:2];

  // Combinational fast hit (SYNC_READ == 0)
  wire comb_lookup = (SYNC_READ == 0) && (state_r == ST_IDLE) && req_valid && !fence_i && req_cacheable;
  wire comb_hit_w0 = comb_lookup && valid_w0_r[req_idx] && (tag_w0_r[req_idx] == req_tag);
  wire comb_hit_w1 = (NUM_WAYS == 2) && comb_lookup && w1_req_valid && (w1_req_tag == req_tag);
  wire comb_hit    = comb_hit_w0 || comb_hit_w1;

  // Registered tag-compare hit (SYNC_READ != 0)
  wire sync_match  = (SYNC_READ != 0) && (state_r == ST_TAG_CMP) && req_valid &&
                     !fence_i && !fence_seen_r && (req_addr == miss_addr_r);
  wire sync_hit_w0 = sync_match && rd_valid_w0_r && (rd_tag_w0_r == miss_tag);
  wire sync_hit_w1 = (NUM_WAYS == 2) && sync_match && rd_valid_w1 && (rd_tag_w1 == miss_tag);
  wire sync_hit    = sync_hit_w0 || sync_hit_w1;

  // Victim / refill way selection: prefer invalid way first, else LRU
  wire comb_fill_way = (NUM_WAYS == 2) ?
                       (!valid_w0_r[req_idx] ? 1'b0 : (!w1_req_valid ? 1'b1 : lru_req)) : 1'b0;
  wire sync_fill_way = (NUM_WAYS == 2) ?
                       (!rd_valid_w0_r ? 1'b0 : (!rd_valid_w1 ? 1'b1 : rd_lru)) : 1'b0;

  wire resp_match = (state_r == ST_RESP) && req_valid && !fence_i && !fence_seen_r &&
                    (req_addr == miss_addr_r);

  assign resp_valid = comb_hit || sync_hit || resp_match;
  assign resp_rdata = comb_hit_w0 ? data_w0_r[{req_idx, req_word}] :
                      comb_hit_w1 ? w1_req_data :
                      sync_hit_w0 ? rd_data_w0_r :
                      sync_hit_w1 ? rd_data_w1 : resp_data_r;
  assign resp_err   = resp_match && refill_err_r;

  assign io_axi_arvalid = arvalid_r;
  assign io_axi_araddr  = araddr_r;
  assign io_axi_arid    = 4'd0;
  assign io_axi_arlen   = arlen_r;
  assign io_axi_arsize  = 3'b010;
  assign io_axi_arburst = 2'b01;
  assign io_axi_rready  = rready_r;

  assign perf_ic_hits   = hits_r;
  assign perf_ic_misses = misses_r;
  assign dbg_axi_err    = axi_err_r;

  // =========================================================================
  // Way 1 Storage + 1-Bit Per-Set LRU (only instantiated when NUM_WAYS == 2)
  // =========================================================================
  generate
    if (NUM_WAYS == 2) begin : gen_way1
      reg                valid_w1_r [0:NUM_SETS-1];
      reg [TAG_BITS-1:0] tag_w1_r   [0:NUM_SETS-1];
      reg [31:0]         data_w1_r  [0:TOTAL_WORDS-1];
      reg                lru_r      [0:NUM_SETS-1];

      reg                rd_valid_w1_r;
      reg [TAG_BITS-1:0] rd_tag_w1_r;
      reg [31:0]         rd_data_w1_r;
      reg                rd_lru_r;

      integer j;

      assign w1_req_valid = valid_w1_r[req_idx];
      assign w1_req_tag   = tag_w1_r[req_idx];
      assign w1_req_data  = data_w1_r[{req_idx, req_word}];
      assign lru_req      = lru_r[req_idx];

      assign rd_valid_w1  = rd_valid_w1_r;
      assign rd_tag_w1    = rd_tag_w1_r;
      assign rd_data_w1   = rd_data_w1_r;
      assign rd_lru       = rd_lru_r;

      always @(posedge clock) begin
        if (reset) begin
          for (j = 0; j < NUM_SETS; j = j + 1) begin
            valid_w1_r[j] <= 1'b0;
            tag_w1_r[j]   <= {TAG_BITS{1'b0}};
            lru_r[j]      <= 1'b0;
          end
          rd_valid_w1_r <= 1'b0;
          rd_tag_w1_r   <= {TAG_BITS{1'b0}};
          rd_data_w1_r  <= 32'd0;
          rd_lru_r      <= 1'b0;
        end else begin
          if (fence_i) begin
            for (j = 0; j < NUM_SETS; j = j + 1) begin
              valid_w1_r[j] <= 1'b0;
              lru_r[j]      <= 1'b0;
            end
          end

          case (state_r)
            ST_IDLE: begin
              if (req_valid && !fence_i) begin
                if (SYNC_READ == 0) begin
                  if (comb_hit) begin
                    lru_r[req_idx] <= comb_hit_w0 ? 1'b1 : 1'b0;
                  end else if (req_cacheable && comb_fill_way) begin
                    valid_w1_r[req_idx] <= 1'b0;
                  end
                end else if (req_cacheable) begin
                  rd_valid_w1_r <= valid_w1_r[req_idx];
                  rd_tag_w1_r   <= tag_w1_r[req_idx];
                  rd_data_w1_r  <= data_w1_r[{req_idx, req_word}];
                  rd_lru_r      <= lru_r[req_idx];
                end
              end
            end

            ST_TAG_CMP: begin
              if (sync_match) begin
                if (sync_hit) begin
                  lru_r[miss_idx] <= sync_hit_w0 ? 1'b1 : 1'b0;
                end else if (sync_fill_way) begin
                  valid_w1_r[miss_idx] <= 1'b0;
                end
              end
            end

            ST_R: begin
              if (io_axi_rvalid && rready_r) begin
                if (miss_cacheable_r && fill_way_r) begin
                  data_w1_r[{miss_idx, beat_cnt_r}] <= io_axi_rdata;
                end
                if (io_axi_rlast && miss_cacheable_r && !fence_seen_r && !fence_i &&
                    !refill_err_r && (io_axi_rresp == 2'b00)) begin
                  if (fill_way_r) begin
                    valid_w1_r[miss_idx] <= 1'b1;
                    tag_w1_r[miss_idx]   <= miss_tag;
                  end
                  lru_r[miss_idx] <= ~fill_way_r;
                end
              end
            end

            default: ;
          endcase
        end
      end
    end else begin : gen_way1_off
      assign w1_req_valid = 1'b0;
      assign w1_req_tag   = {TAG_BITS{1'b0}};
      assign w1_req_data  = 32'd0;
      assign lru_req      = 1'b0;
      assign rd_valid_w1  = 1'b0;
      assign rd_tag_w1    = {TAG_BITS{1'b0}};
      assign rd_data_w1   = 32'd0;
      assign rd_lru       = 1'b0;
    end
  endgenerate

  // =========================================================================
  // Main ICache FSM & Way 0 Storage
  // =========================================================================
  always @(posedge clock) begin
    if (reset) begin
      for (i = 0; i < NUM_SETS; i = i + 1) begin
        valid_w0_r[i] <= 1'b0;
        tag_w0_r[i]   <= {TAG_BITS{1'b0}};
      end
      rd_valid_w0_r    <= 1'b0;
      rd_tag_w0_r      <= {TAG_BITS{1'b0}};
      rd_data_w0_r     <= 32'd0;
      state_r          <= ST_IDLE;
      miss_addr_r      <= 32'd0;
      miss_cacheable_r <= 1'b0;
      fill_way_r       <= 1'b0;
      fence_seen_r     <= 1'b0;
      refill_err_r     <= 1'b0;
      beat_cnt_r       <= 2'd0;
      resp_data_r      <= 32'd0;
      arvalid_r        <= 1'b0;
      araddr_r         <= 32'd0;
      arlen_r          <= 8'd0;
      rready_r         <= 1'b0;
      hits_r           <= 64'd0;
      misses_r         <= 64'd0;
      axi_err_r        <= 1'b0;
    end else begin
      if (fence_i) begin
        for (i = 0; i < NUM_SETS; i = i + 1) begin
          valid_w0_r[i] <= 1'b0;
        end
        if (state_r != ST_IDLE) begin
          fence_seen_r <= 1'b1;
        end
      end

      case (state_r)
        ST_IDLE: begin
          arvalid_r    <= 1'b0;
          rready_r     <= 1'b0;
          fence_seen_r <= 1'b0;
          if (req_valid && !fence_i) begin
            if (SYNC_READ == 0) begin
              if (comb_hit) begin
                hits_r <= hits_r + 64'd1;
              end else begin
                misses_r         <= misses_r + 64'd1;
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= req_cacheable;
                fill_way_r       <= comb_fill_way;
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                beat_cnt_r       <= 2'd0;
                if (req_cacheable && !comb_fill_way) begin
                  valid_w0_r[req_idx] <= 1'b0;
                end
                arvalid_r        <= 1'b1;
                araddr_r         <= req_cacheable ? {req_addr[31:4], 4'b0000} : {req_addr[31:2], 2'b00};
                arlen_r          <= req_cacheable ? 8'd3 : 8'd0;
                state_r          <= ST_AR;
              end
            end else begin
              if (req_cacheable) begin
                rd_valid_w0_r    <= valid_w0_r[req_idx];
                rd_tag_w0_r      <= tag_w0_r[req_idx];
                rd_data_w0_r     <= data_w0_r[{req_idx, req_word}];
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= 1'b1;
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                state_r          <= ST_TAG_CMP;
              end else begin
                misses_r         <= misses_r + 64'd1;
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= 1'b0;
                fill_way_r       <= 1'b0;
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                beat_cnt_r       <= 2'd0;
                arvalid_r        <= 1'b1;
                araddr_r         <= {req_addr[31:2], 2'b00};
                arlen_r          <= 8'd0;
                state_r          <= ST_AR;
              end
            end
          end
        end

        ST_TAG_CMP: begin
          if (!sync_match) begin
            // Request was flushed/changed/fenced before tag compare completed
            state_r <= ST_IDLE;
          end else if (sync_hit) begin
            hits_r  <= hits_r + 64'd1;
            state_r <= ST_IDLE;
          end else begin
            misses_r     <= misses_r + 64'd1;
            fill_way_r   <= sync_fill_way;
            refill_err_r <= 1'b0;
            beat_cnt_r   <= 2'd0;
            if (!sync_fill_way) begin
              valid_w0_r[miss_idx] <= 1'b0;
            end
            arvalid_r    <= 1'b1;
            araddr_r     <= {miss_addr_r[31:4], 4'b0000};
            arlen_r      <= 8'd3;
            state_r      <= ST_AR;
          end
        end

        ST_AR: begin
          if (arvalid_r && io_axi_arready) begin
            arvalid_r <= 1'b0;
            rready_r  <= 1'b1;
            state_r   <= ST_R;
          end
        end

        ST_R: begin
          if (io_axi_rvalid && rready_r) begin
            if (io_axi_rresp != 2'b00) begin
              axi_err_r    <= 1'b1;
              refill_err_r <= 1'b1;
            end
            if (miss_cacheable_r) begin
              if (!fill_way_r) begin
                data_w0_r[{miss_idx, beat_cnt_r}] <= io_axi_rdata;
              end
              if (beat_cnt_r == miss_word) begin
                resp_data_r <= io_axi_rdata;
              end
            end else begin
              resp_data_r <= io_axi_rdata;
            end

            if (io_axi_rlast) begin
              rready_r <= 1'b0;
              if (miss_cacheable_r && !fence_seen_r && !fence_i && !refill_err_r && (io_axi_rresp == 2'b00)) begin
                if (!fill_way_r) begin
                  valid_w0_r[miss_idx] <= 1'b1;
                  tag_w0_r[miss_idx]   <= miss_tag;
                end
              end
              state_r <= ST_RESP;
            end else begin
              beat_cnt_r <= beat_cnt_r + 2'd1;
            end
          end
        end

        ST_RESP: begin
          state_r <= ST_IDLE;
        end

        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule
