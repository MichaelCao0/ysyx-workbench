// Stage D3: Synthesizable SimpleBus (IFU+LSU) -> 32-bit AXI4 Master bridge
// Strictly follows AXI4 handshake rules:
// - All valid/ready outputs are registered (zero combinational ready->valid paths).
// - AW and W channels handshake independently.
// - Word-crossing unaligned LSU loads/stores are split into two aligned 32-bit beats.
module rv32e_axi4_master (
  input         clock,
  input         reset,

  // SimpleBus IFU (read-only 32-bit word)
  input         io_ifu_reqValid,
  input  [31:0] io_ifu_addr,
  output        io_ifu_respValid,
  output [31:0] io_ifu_rdata,

  // SimpleBus LSU (read/write, size: 0=1B, 1=2B, 2=4B)
  input         io_lsu_reqValid,
  input  [31:0] io_lsu_addr,
  input  [1:0]  io_lsu_size,
  input         io_lsu_wen,
  input  [31:0] io_lsu_wdata,
  input  [3:0]  io_lsu_wmask,
  output        io_lsu_respValid,
  output [31:0] io_lsu_rdata,

  // AXI4 Master Interface (ysyxSoC CPU.scala compatible)
  input         io_master_awready,
  output        io_master_awvalid,
  output [31:0] io_master_awaddr,
  output [3:0]  io_master_awid,
  output [7:0]  io_master_awlen,
  output [2:0]  io_master_awsize,
  output [1:0]  io_master_awburst,

  input         io_master_wready,
  output        io_master_wvalid,
  output [31:0] io_master_wdata,
  output [3:0]  io_master_wstrb,
  output        io_master_wlast,

  output        io_master_bready,
  input         io_master_bvalid,
  input  [1:0]  io_master_bresp,
  input  [3:0]  io_master_bid,

  input         io_master_arready,
  output        io_master_arvalid,
  output [31:0] io_master_araddr,
  output [3:0]  io_master_arid,
  output [7:0]  io_master_arlen,
  output [2:0]  io_master_arsize,
  output [1:0]  io_master_arburst,

  output        io_master_rready,
  input         io_master_rvalid,
  input  [1:0]  io_master_rresp,
  input  [31:0] io_master_rdata,
  input         io_master_rlast,
  input  [3:0]  io_master_rid,

  output        dbg_axi_err
);
  localparam [2:0] S_IDLE   = 3'd0;
  localparam [2:0] S_RD_AR  = 3'd1;
  localparam [2:0] S_RD_R   = 3'd2;
  localparam [2:0] S_WR_REQ = 3'd3;
  localparam [2:0] S_WR_B   = 3'd4;

  reg [2:0]  state_r;
  reg        is_ifu_r;
  reg [31:0] req_addr_r;
  reg [23:0] req_wdata_hi_r;
  reg [2:0]  req_wmask_hi_r;
  reg        cross_word_r;
  reg        beat_r;
  reg [23:0] rdata0_hi_r;

  // Registered AXI4 outputs
  reg        awvalid_r;
  reg [31:0] awaddr_r;
  reg [2:0]  awsize_r;
  reg        wvalid_r;
  reg [31:0] wdata_r;
  reg [3:0]  wstrb_r;
  reg        bready_r;

  reg        arvalid_r;
  reg [31:0] araddr_r;
  reg [2:0]  arsize_r;
  reg        rready_r;

  // Registered SimpleBus responses
  reg        ifu_resp_valid_r;
  reg [31:0] ifu_rdata_r;
  reg        lsu_resp_valid_r;
  reg [31:0] lsu_rdata_r;
  reg        axi_err_r;

  /* verilator lint_off UNUSEDSIGNAL */
  wire [7:0] unused_axi_meta = {io_master_bid, io_master_rid};
  /* verilator lint_on UNUSEDSIGNAL */

  wire lsu_cross_word     = ((io_lsu_size == 2'b10) && (io_lsu_addr[1:0] != 2'b00)) ||
                            ((io_lsu_size == 2'b01) && (io_lsu_addr[1:0] == 2'b11));
  wire lsu_unaligned_half = (io_lsu_size == 2'b01) && (io_lsu_addr[1:0] == 2'b01);
  wire lsu_use_word_bus   = lsu_cross_word || lsu_unaligned_half;

  wire [31:0] next_word_addr = {req_addr_r[31:2] + 30'd1, 2'b00};

  // Beat-0 aligned write data/strobe
  reg [31:0] beat0_wdata;
  reg [3:0]  beat0_wstrb;
  always @(*) begin
    case (io_lsu_addr[1:0])
      2'b00: begin
        beat0_wdata = io_lsu_wdata;
        beat0_wstrb = io_lsu_wmask;
      end
      2'b01: begin
        beat0_wdata = {io_lsu_wdata[23:0], 8'd0};
        beat0_wstrb = {io_lsu_wmask[2:0], 1'b0};
      end
      2'b10: begin
        beat0_wdata = {io_lsu_wdata[15:0], 16'd0};
        beat0_wstrb = {io_lsu_wmask[1:0], 2'b00};
      end
      default: begin
        beat0_wdata = {io_lsu_wdata[7:0], 24'd0};
        beat0_wstrb = {io_lsu_wmask[0], 3'b000};
      end
    endcase
  end

  // Beat-1 aligned write data/strobe (only when cross_word_r == 1)
  // req_wdata_hi_r holds original wdata[31:8]; req_wmask_hi_r holds wmask[3:1].
  reg [31:0] beat1_wdata;
  reg [3:0]  beat1_wstrb;
  always @(*) begin
    case (req_addr_r[1:0])
      2'b01: begin
        beat1_wdata = {24'd0, req_wdata_hi_r[23:16]};
        beat1_wstrb = {3'b000, req_wmask_hi_r[2]};
      end
      2'b10: begin
        beat1_wdata = {16'd0, req_wdata_hi_r[23:8]};
        beat1_wstrb = {2'b00, req_wmask_hi_r[2:1]};
      end
      2'b11: begin
        beat1_wdata = {8'd0, req_wdata_hi_r[23:0]};
        beat1_wstrb = {1'b0, req_wmask_hi_r[2:0]};
      end
      default: begin
        beat1_wdata = 32'd0;
        beat1_wstrb = 4'b0000;
      end
    endcase
  end

  // Final LSU read data assembly (rdata0_hi_r holds beat-0 rdata[31:8])
  reg [31:0] lsu_read_assembled;
  always @(*) begin
    if (cross_word_r) begin
      case (req_addr_r[1:0])
        2'b01:   lsu_read_assembled = {io_master_rdata[7:0],  rdata0_hi_r[23:0]};
        2'b10:   lsu_read_assembled = {io_master_rdata[15:0], rdata0_hi_r[23:8]};
        2'b11:   lsu_read_assembled = {io_master_rdata[23:0], rdata0_hi_r[23:16]};
        default: lsu_read_assembled = io_master_rdata;
      endcase
    end else begin
      case (req_addr_r[1:0])
        2'b00:   lsu_read_assembled = io_master_rdata;
        2'b01:   lsu_read_assembled = {8'd0,  io_master_rdata[31:8]};
        2'b10:   lsu_read_assembled = {16'd0, io_master_rdata[31:16]};
        default: lsu_read_assembled = {24'd0, io_master_rdata[31:24]};
      endcase
    end
  end

  wire aw_done_next = (!awvalid_r) || io_master_awready;
  wire w_done_next  = (!wvalid_r)  || io_master_wready;

  // Output assignments
  assign io_ifu_respValid  = ifu_resp_valid_r;
  assign io_ifu_rdata      = ifu_rdata_r;
  assign io_lsu_respValid  = lsu_resp_valid_r;
  assign io_lsu_rdata      = lsu_rdata_r;

  assign io_master_awvalid = awvalid_r;
  assign io_master_awaddr  = awaddr_r;
  assign io_master_awid    = 4'd0;
  assign io_master_awlen   = 8'd0;
  assign io_master_awsize  = awsize_r;
  assign io_master_awburst = 2'b01;

  assign io_master_wvalid  = wvalid_r;
  assign io_master_wdata   = wdata_r;
  assign io_master_wstrb   = wstrb_r;
  assign io_master_wlast   = 1'b1;

  assign io_master_bready  = bready_r;

  assign io_master_arvalid = arvalid_r;
  assign io_master_araddr  = araddr_r;
  assign io_master_arid    = 4'd0;
  assign io_master_arlen   = 8'd0;
  assign io_master_arsize  = arsize_r;
  assign io_master_arburst = 2'b01;

  assign io_master_rready  = rready_r;
  assign dbg_axi_err       = axi_err_r;

  always @(posedge clock) begin
    if (reset) begin
      state_r          <= S_IDLE;
      is_ifu_r         <= 1'b0;
      req_addr_r       <= 32'd0;
      req_wdata_hi_r   <= 24'd0;
      req_wmask_hi_r   <= 3'd0;
      cross_word_r     <= 1'b0;
      beat_r           <= 1'b0;
      rdata0_hi_r      <= 24'd0;
      awvalid_r        <= 1'b0;
      awaddr_r         <= 32'd0;
      awsize_r         <= 3'd0;
      wvalid_r         <= 1'b0;
      wdata_r          <= 32'd0;
      wstrb_r          <= 4'd0;
      bready_r         <= 1'b0;
      arvalid_r        <= 1'b0;
      araddr_r         <= 32'd0;
      arsize_r         <= 3'd0;
      rready_r         <= 1'b0;
      ifu_resp_valid_r <= 1'b0;
      ifu_rdata_r      <= 32'd0;
      lsu_resp_valid_r <= 1'b0;
      lsu_rdata_r      <= 32'd0;
      axi_err_r        <= 1'b0;
    end else begin
      ifu_resp_valid_r <= 1'b0;
      lsu_resp_valid_r <= 1'b0;

      case (state_r)
        S_IDLE: begin
          if (io_ifu_reqValid) begin
            is_ifu_r     <= 1'b1;
            req_addr_r   <= io_ifu_addr;
            cross_word_r <= 1'b0;
            beat_r       <= 1'b0;
            arvalid_r    <= 1'b1;
            araddr_r     <= io_ifu_addr;
            arsize_r     <= 3'b010;
            state_r      <= S_RD_AR;
          end else if (io_lsu_reqValid) begin
            is_ifu_r       <= 1'b0;
            req_addr_r     <= io_lsu_addr;
            req_wdata_hi_r <= io_lsu_wdata[31:8];
            req_wmask_hi_r <= io_lsu_wmask[3:1];
            cross_word_r   <= lsu_cross_word;
            beat_r         <= 1'b0;
            if (!io_lsu_wen) begin
              arvalid_r <= 1'b1;
              araddr_r  <= lsu_use_word_bus ? {io_lsu_addr[31:2], 2'b00} : io_lsu_addr;
              arsize_r  <= lsu_use_word_bus ? 3'b010 : {1'b0, io_lsu_size};
              state_r   <= S_RD_AR;
            end else begin
              awvalid_r <= 1'b1;
              awaddr_r  <= lsu_use_word_bus ? {io_lsu_addr[31:2], 2'b00} : io_lsu_addr;
              awsize_r  <= lsu_use_word_bus ? 3'b010 : {1'b0, io_lsu_size};
              wvalid_r  <= 1'b1;
              wdata_r   <= beat0_wdata;
              wstrb_r   <= beat0_wstrb;
              state_r   <= S_WR_REQ;
            end
          end
        end

        S_RD_AR: begin
          if (arvalid_r && io_master_arready) begin
            arvalid_r <= 1'b0;
            rready_r  <= 1'b1;
            state_r   <= S_RD_R;
          end
        end

        S_RD_R: begin
          if (rready_r && io_master_rvalid && io_master_rlast) begin
            rready_r <= 1'b0;
            if (io_master_rresp != 2'b00) begin
              axi_err_r <= 1'b1;
            end
            if (cross_word_r && !beat_r) begin
              rdata0_hi_r <= io_master_rdata[31:8];
              beat_r      <= 1'b1;
              arvalid_r   <= 1'b1;
              araddr_r    <= next_word_addr;
              arsize_r    <= 3'b010;
              state_r     <= S_RD_AR;
            end else begin
              if (is_ifu_r) begin
                ifu_resp_valid_r <= 1'b1;
                ifu_rdata_r      <= io_master_rdata;
              end else begin
                lsu_resp_valid_r <= 1'b1;
                lsu_rdata_r      <= lsu_read_assembled;
              end
              state_r <= S_IDLE;
            end
          end
        end

        S_WR_REQ: begin
          if (awvalid_r && io_master_awready) begin
            awvalid_r <= 1'b0;
          end
          if (wvalid_r && io_master_wready) begin
            wvalid_r <= 1'b0;
          end
          if (aw_done_next && w_done_next) begin
            bready_r <= 1'b1;
            state_r  <= S_WR_B;
          end
        end

        S_WR_B: begin
          if (bready_r && io_master_bvalid) begin
            bready_r <= 1'b0;
            if (io_master_bresp != 2'b00) begin
              axi_err_r <= 1'b1;
            end
            if (cross_word_r && !beat_r) begin
              beat_r    <= 1'b1;
              awvalid_r <= 1'b1;
              awaddr_r  <= next_word_addr;
              awsize_r  <= 3'b010;
              wvalid_r  <= 1'b1;
              wdata_r   <= beat1_wdata;
              wstrb_r   <= beat1_wstrb;
              state_r   <= S_WR_REQ;
            end else begin
              lsu_resp_valid_r <= 1'b1;
              lsu_rdata_r      <= 32'd0;
              state_r          <= S_IDLE;
            end
          end
        end

        default: state_r <= S_IDLE;
      endcase
    end
  end
endmodule
