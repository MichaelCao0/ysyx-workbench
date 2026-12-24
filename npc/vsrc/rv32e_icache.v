// Parameterized Direct-Mapped ICache (NUM_SETS x 4 words = 16 B/line) with AXI4 INCR4 refill
// Supports SYNC_READ=0 (1-cycle combinational hit) and SYNC_READ=1 (registered SRAM-style read),
// optional Flash XIP caching (CACHE_FLASH_EN=1), tight 128MB PMEM window, and RRESP error propagation.
module rv32e_icache #(
  parameter integer NUM_SETS       = 128,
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
  wire [3:0] unused_rid      = io_axi_rid;
  wire [1:0] unused_addr_lo  = req_addr[1:0];
  /* verilator lint_on UNUSEDSIGNAL */

  localparam [2:0] ST_IDLE    = 3'd0;
  localparam [2:0] ST_TAG_CMP = 3'd1;
  localparam [2:0] ST_AR      = 3'd2;
  localparam [2:0] ST_R       = 3'd3;
  localparam [2:0] ST_RESP    = 3'd4;

  // Cache arrays
  reg                valid_r [0:NUM_SETS-1];
  reg [TAG_BITS-1:0] tag_r   [0:NUM_SETS-1];
  reg [31:0]         data_r  [0:TOTAL_WORDS-1];

  // Registered read buffers (used when SYNC_READ != 0)
  reg                rd_valid_r;
  reg [TAG_BITS-1:0] rd_tag_r;
  reg [31:0]         rd_data_r;

  reg [2:0]  state_r;
  reg [31:0] miss_addr_r;
  reg        miss_cacheable_r;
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
  wire comb_hit = (SYNC_READ == 0) && (state_r == ST_IDLE) && req_valid && !fence_i &&
                  req_cacheable && valid_r[req_idx] && (tag_r[req_idx] == req_tag);

  // Registered tag-compare hit (SYNC_READ != 0)
  wire sync_match = (SYNC_READ != 0) && (state_r == ST_TAG_CMP) && req_valid &&
                    !fence_i && !fence_seen_r && (req_addr == miss_addr_r);
  wire sync_hit   = sync_match && rd_valid_r && (rd_tag_r == miss_tag);

  wire resp_match = (state_r == ST_RESP) && req_valid && !fence_i && !fence_seen_r &&
                    (req_addr == miss_addr_r);

  assign resp_valid = comb_hit || sync_hit || resp_match;
  assign resp_rdata = comb_hit ? data_r[{req_idx, req_word}] :
                      sync_hit ? rd_data_r : resp_data_r;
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

  always @(posedge clock) begin
    if (reset) begin
      for (i = 0; i < NUM_SETS; i = i + 1) begin
        valid_r[i] <= 1'b0;
        tag_r[i]   <= {TAG_BITS{1'b0}};
      end
      rd_valid_r       <= 1'b0;
      rd_tag_r         <= {TAG_BITS{1'b0}};
      rd_data_r        <= 32'd0;
      state_r          <= ST_IDLE;
      miss_addr_r      <= 32'd0;
      miss_cacheable_r <= 1'b0;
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
          valid_r[i] <= 1'b0;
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
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                beat_cnt_r       <= 2'd0;
                arvalid_r        <= 1'b1;
                araddr_r         <= req_cacheable ? {req_addr[31:4], 4'b0000} : {req_addr[31:2], 2'b00};
                arlen_r          <= req_cacheable ? 8'd3 : 8'd0;
                state_r          <= ST_AR;
              end
            end else begin
              if (req_cacheable) begin
                rd_valid_r       <= valid_r[req_idx];
                rd_tag_r         <= tag_r[req_idx];
                rd_data_r        <= data_r[{req_idx, req_word}];
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= 1'b1;
                fence_seen_r     <= 1'b0;
                refill_err_r     <= 1'b0;
                state_r          <= ST_TAG_CMP;
              end else begin
                misses_r         <= misses_r + 64'd1;
                miss_addr_r      <= req_addr;
                miss_cacheable_r <= 1'b0;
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
            refill_err_r <= 1'b0;
            beat_cnt_r   <= 2'd0;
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
              data_r[{miss_idx, beat_cnt_r}] <= io_axi_rdata;
              if (beat_cnt_r == miss_word) begin
                resp_data_r <= io_axi_rdata;
              end
            end else begin
              resp_data_r <= io_axi_rdata;
            end

            if (io_axi_rlast) begin
              rready_r <= 1'b0;
              if (miss_cacheable_r && !fence_seen_r && !fence_i && !refill_err_r && (io_axi_rresp == 2'b00)) begin
                valid_r[miss_idx] <= 1'b1;
                tag_r[miss_idx]   <= miss_tag;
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
