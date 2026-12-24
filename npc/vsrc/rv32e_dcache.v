// Stage C: Direct-mapped 2 KB Write-Back DCache (128 lines x 4 words = 16 B/line)
// Supports aligned 1-cycle hit, write-back + refill via AXI4 INCR4 bursts,
// unaligned cacheable 2-word split, uncached single-beat MMIO bypass, and fence.i flush.
module rv32e_dcache (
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
  /* verilator lint_off UNUSEDSIGNAL */
  wire [3:0] unused_ids = io_axi_bid | io_axi_rid;
  /* verilator lint_on UNUSEDSIGNAL */

  localparam [3:0] ST_IDLE          = 4'd0;
  localparam [3:0] ST_WB_AW         = 4'd1;
  localparam [3:0] ST_WB_W          = 4'd2;
  localparam [3:0] ST_WB_B          = 4'd3;
  localparam [3:0] ST_REFILL_AR     = 4'd4;
  localparam [3:0] ST_REFILL_R      = 4'd5;
  localparam [3:0] ST_FINISH        = 4'd6;
  localparam [3:0] ST_UNALIGN_CHECK = 4'd7;
  localparam [3:0] ST_MMIO_AR       = 4'd8;
  localparam [3:0] ST_MMIO_R        = 4'd9;
  localparam [3:0] ST_MMIO_AW       = 4'd10;
  localparam [3:0] ST_MMIO_W        = 4'd11;
  localparam [3:0] ST_MMIO_B        = 4'd12;
  localparam [3:0] ST_RESP          = 4'd13;
  localparam [3:0] ST_FLUSH_SCAN    = 4'd14;
  localparam [3:0] ST_FLUSH_DONE    = 4'd15;

  // 128 lines x 4 words = 512 words (2 KB)
  reg        valid_r [0:127];
  reg        dirty_r [0:127];
  reg [20:0] tag_r   [0:127];
  reg [31:0] data_r  [0:511];

  reg [3:0]  state_r;
  reg [31:0] req_addr_r;
  reg        req_wen_r;
  reg [31:0] req_wdata_r;
  reg [3:0]  req_wmask_r;

  // Unaligned 2-word split state
  reg        unaligned_r;
  reg        sub_step_r;     // 0 = low word, 1 = high word
  reg [29:0] cur_waddr_r;
  reg [23:0] lo_word_hi_r;

  // Flush state
  reg        flush_active_r;
  reg [6:0]  flush_idx_r;

  // Burst & response state
  reg [1:0]  beat_cnt_r;
  reg [6:0]  wb_idx_r;
  reg        refill_err_r;
  reg [31:0] resp_data_r;
  reg        mmio_pulse_r;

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
  wire [6:0]  req_idx       = req_addr[10:4];
  wire [20:0] req_tag       = req_addr[31:11];
  wire [1:0]  req_word      = req_addr[3:2];
  wire [1:0]  req_boff      = req_addr[1:0];
  wire        req_cacheable = (req_addr[31:28] == 4'h8);
  wire        req_unaligned = (req_size == 2'b10 && req_boff != 2'b00) ||
                              (req_size == 2'b01 && req_boff == 2'b11);
  wire        req_mmio_word = req_unaligned || (req_size == 2'b01 && req_boff == 2'b01);

  wire        fast_hit = (state_r == ST_IDLE) && req_valid && !flush_req &&
                         req_cacheable && !req_unaligned &&
                         valid_r[req_idx] && (tag_r[req_idx] == req_tag);

  // Shifted write data & mask for aligned access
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

  // Latched-request helpers (for ST_UNALIGN_CHECK and ST_FINISH)
  wire [6:0]  cur_idx  = cur_waddr_r[8:2];
  wire [20:0] cur_tag  = cur_waddr_r[29:9];
  wire [1:0]  cur_word = cur_waddr_r[1:0];
  wire [1:0]  lat_boff = req_addr_r[1:0];
  wire        cur_hit  = valid_r[cur_idx] && (tag_r[cur_idx] == cur_tag);

  wire [63:0] w64_shifted = {32'd0, req_wdata_r} << {lat_boff, 3'b000};
  wire [7:0]  m8_shifted  = {4'd0,  req_wmask_r} << lat_boff;
  wire [31:0] sub_wdata   = (!unaligned_r || !sub_step_r) ? w64_shifted[31:0] : w64_shifted[63:32];
  wire [3:0]  sub_wmask   = (!unaligned_r || !sub_step_r) ? m8_shifted[3:0]   : m8_shifted[7:4];

  wire [31:0] cur_old_word = data_r[{cur_idx, cur_word}];
  wire [31:0] cur_new_word = {
    sub_wmask[3] ? sub_wdata[31:24] : cur_old_word[31:24],
    sub_wmask[2] ? sub_wdata[23:16] : cur_old_word[23:16],
    sub_wmask[1] ? sub_wdata[15:8]  : cur_old_word[15:8],
    sub_wmask[0] ? sub_wdata[7:0]   : cur_old_word[7:0]
  };

  reg [31:0] unalign_combined;
  always @(*) begin
    case (lat_boff)
      2'd1:    unalign_combined = {cur_old_word[7:0],  lo_word_hi_r};
      2'd2:    unalign_combined = {cur_old_word[15:0], lo_word_hi_r[23:8]};
      default: unalign_combined = {cur_old_word[23:0], lo_word_hi_r[23:16]};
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

  assign resp_valid = fast_hit || (state_r == ST_RESP);
  assign resp_rdata = fast_hit ? fast_rdata : resp_data_r;
  assign flush_done = (state_r == ST_FLUSH_DONE);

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
      for (i = 0; i < 128; i = i + 1) begin
        valid_r[i] <= 1'b0;
        dirty_r[i] <= 1'b0;
        tag_r[i]   <= 21'd0;
      end
      state_r        <= ST_IDLE;
      req_addr_r     <= 32'd0;
      req_wen_r      <= 1'b0;
      req_wdata_r    <= 32'd0;
      req_wmask_r    <= 4'd0;
      unaligned_r    <= 1'b0;
      sub_step_r     <= 1'b0;
      cur_waddr_r    <= 30'd0;
      lo_word_hi_r   <= 24'd0;
      flush_active_r <= 1'b0;
      flush_idx_r    <= 7'd0;
      beat_cnt_r     <= 2'd0;
      wb_idx_r       <= 7'd0;
      refill_err_r   <= 1'b0;
      resp_data_r    <= 32'd0;
      mmio_pulse_r   <= 1'b0;
      awvalid_r      <= 1'b0;
      awaddr_r       <= 32'd0;
      awlen_r        <= 8'd0;
      awsize_r       <= 3'b010;
      wvalid_r       <= 1'b0;
      wdata_r        <= 32'd0;
      wstrb_r        <= 4'd0;
      wlast_r        <= 1'b0;
      bready_r       <= 1'b0;
      arvalid_r      <= 1'b0;
      araddr_r       <= 32'd0;
      arlen_r        <= 8'd0;
      arsize_r       <= 3'b010;
      rready_r       <= 1'b0;
      hits_r         <= 64'd0;
      misses_r       <= 64'd0;
      axi_err_r      <= 1'b0;
    end else begin
      mmio_pulse_r <= 1'b0;

      case (state_r)
        ST_IDLE: begin
          awvalid_r      <= 1'b0;
          wvalid_r       <= 1'b0;
          bready_r       <= 1'b0;
          arvalid_r      <= 1'b0;
          rready_r       <= 1'b0;
          flush_active_r <= 1'b0;

          if (flush_req) begin
            flush_active_r <= 1'b1;
            flush_idx_r    <= 7'd0;
            state_r        <= ST_FLUSH_SCAN;
          end else if (req_valid) begin
            if (fast_hit) begin
              hits_r <= hits_r + 64'd1;
              if (req_wen) begin
                data_r[{req_idx, req_word}] <= fast_new_word;
                dirty_r[req_idx]            <= 1'b1;
              end
            end else if (req_cacheable && req_unaligned) begin
              req_addr_r  <= req_addr;
              req_wen_r   <= req_wen;
              req_wdata_r <= req_wdata;
              req_wmask_r <= req_wmask;
              unaligned_r <= 1'b1;
              sub_step_r  <= 1'b0;
              cur_waddr_r <= req_addr[31:2];
              state_r     <= ST_UNALIGN_CHECK;
            end else if (req_cacheable) begin
              misses_r    <= misses_r + 64'd1;
              req_addr_r  <= req_addr;
              req_wen_r   <= req_wen;
              req_wdata_r <= req_wdata;
              req_wmask_r <= req_wmask;
              unaligned_r <= 1'b0;
              sub_step_r  <= 1'b0;
              cur_waddr_r <= req_addr[31:2];
              if (valid_r[req_idx] && dirty_r[req_idx]) begin
                wb_idx_r   <= req_idx;
                beat_cnt_r <= 2'd0;
                awvalid_r  <= 1'b1;
                awaddr_r   <= {tag_r[req_idx], req_idx, 4'b0000};
                awlen_r    <= 8'd3;
                awsize_r   <= 3'b010;
                state_r    <= ST_WB_AW;
              end else begin
                beat_cnt_r   <= 2'd0;
                refill_err_r <= 1'b0;
                arvalid_r    <= 1'b1;
                araddr_r     <= {req_addr[31:4], 4'b0000};
                arlen_r      <= 8'd3;
                arsize_r     <= 3'b010;
                state_r      <= ST_REFILL_AR;
              end
            end else begin
              mmio_pulse_r <= 1'b1;
              req_addr_r   <= req_addr;
              req_wen_r    <= req_wen;
              req_wdata_r  <= req_wdata;
              req_wmask_r  <= req_wmask;
              unaligned_r  <= req_unaligned;
              sub_step_r   <= 1'b0;
              if (req_wen) begin
                awvalid_r <= 1'b1;
                awaddr_r  <= req_mmio_word ? {req_addr[31:2], 2'b00} : req_addr;
                awlen_r   <= 8'd0;
                awsize_r  <= req_mmio_word ? 3'b010 : {1'b0, req_size};
                state_r   <= ST_MMIO_AW;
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

        ST_UNALIGN_CHECK: begin
          if (cur_hit) begin
            hits_r <= hits_r + 64'd1;
            if (req_wen_r) begin
              data_r[{cur_idx, cur_word}] <= cur_new_word;
              dirty_r[cur_idx]            <= 1'b1;
              if (!sub_step_r) begin
                sub_step_r <= 1'b1;
                cur_waddr_r <= next_hi_waddr;
              end else begin
                resp_data_r <= 32'd0;
                state_r     <= ST_RESP;
              end
            end else begin
              if (!sub_step_r) begin
                lo_word_hi_r <= cur_old_word[31:8];
                sub_step_r <= 1'b1;
                cur_waddr_r <= next_hi_waddr;
              end else begin
                resp_data_r <= unalign_combined;
                state_r     <= ST_RESP;
              end
            end
          end else begin
            misses_r <= misses_r + 64'd1;
            if (valid_r[cur_idx] && dirty_r[cur_idx]) begin
              wb_idx_r   <= cur_idx;
              beat_cnt_r <= 2'd0;
              awvalid_r  <= 1'b1;
              awaddr_r   <= {tag_r[cur_idx], cur_idx, 4'b0000};
              awlen_r    <= 8'd3;
              awsize_r   <= 3'b010;
              state_r    <= ST_WB_AW;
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

        ST_WB_AW: begin
          if (awvalid_r && io_axi_awready) begin
            awvalid_r  <= 1'b0;
            wvalid_r   <= 1'b1;
            wdata_r    <= data_r[{wb_idx_r, 2'd0}];
            wstrb_r    <= 4'hF;
            wlast_r    <= 1'b0;
            beat_cnt_r <= 2'd0;
            state_r    <= ST_WB_W;
          end
        end

        ST_WB_W: begin
          if (wvalid_r && io_axi_wready) begin
            if (beat_cnt_r == 2'd3) begin
              wvalid_r <= 1'b0;
              wlast_r  <= 1'b0;
              bready_r <= 1'b1;
              state_r  <= ST_WB_B;
            end else begin
              beat_cnt_r <= beat_cnt_r + 2'd1;
              wdata_r    <= data_r[{wb_idx_r, beat_cnt_r + 2'd1}];
              wstrb_r    <= 4'hF;
              wlast_r    <= (beat_cnt_r == 2'd2);
            end
          end
        end

        ST_WB_B: begin
          if (io_axi_bvalid && bready_r) begin
            bready_r <= 1'b0;
            if (io_axi_bresp != 2'b00) begin
              axi_err_r <= 1'b1;
            end
            dirty_r[wb_idx_r] <= 1'b0;
            if (flush_active_r) begin
              if (flush_idx_r == 7'd127) begin
                state_r <= ST_FLUSH_DONE;
              end else begin
                flush_idx_r <= flush_idx_r + 7'd1;
                state_r     <= ST_FLUSH_SCAN;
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
          if (!unaligned_r) begin
            if (req_wen_r) begin
              if (!refill_err_r) begin
                data_r[{cur_idx, cur_word}] <= cur_new_word;
                dirty_r[cur_idx]            <= 1'b1;
              end
              resp_data_r <= 32'd0;
            end else begin
              resp_data_r <= cur_old_word >> {lat_boff, 3'b000};
            end
            state_r <= ST_RESP;
          end else begin
            if (req_wen_r) begin
              if (!refill_err_r) begin
                data_r[{cur_idx, cur_word}] <= cur_new_word;
                dirty_r[cur_idx]            <= 1'b1;
              end
              if (!sub_step_r) begin
                sub_step_r  <= 1'b1;
                cur_waddr_r <= next_hi_waddr;
                state_r     <= ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= 32'd0;
                state_r     <= ST_RESP;
              end
            end else begin
              if (!sub_step_r) begin
                lo_word_hi_r <= cur_old_word[31:8];
                sub_step_r   <= 1'b1;
                cur_waddr_r  <= next_hi_waddr;
                state_r      <= ST_UNALIGN_CHECK;
              end else begin
                resp_data_r <= unalign_combined;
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
              axi_err_r <= 1'b1;
            end
            if (!unaligned_r) begin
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
              axi_err_r <= 1'b1;
            end
            if (unaligned_r && !sub_step_r) begin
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
          if (valid_r[flush_idx_r] && dirty_r[flush_idx_r]) begin
            wb_idx_r   <= flush_idx_r;
            beat_cnt_r <= 2'd0;
            awvalid_r  <= 1'b1;
            awaddr_r   <= {tag_r[flush_idx_r], flush_idx_r, 4'b0000};
            awlen_r    <= 8'd3;
            awsize_r   <= 3'b010;
            state_r    <= ST_WB_AW;
          end else if (flush_idx_r == 7'd127) begin
            state_r <= ST_FLUSH_DONE;
          end else begin
            flush_idx_r <= flush_idx_r + 7'd1;
          end
        end

        ST_FLUSH_DONE: begin
          flush_active_r <= 1'b0;
          state_r        <= ST_IDLE;
        end

        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule
