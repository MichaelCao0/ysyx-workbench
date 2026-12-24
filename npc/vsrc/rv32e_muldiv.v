// Synthesizable multi-cycle RV32M Multiplier & Divider
// - Multiplier: 8-cycle 4-bit shift-add (2-bit radix-4 partial product pairs) -> <2.5ns in 55nm
// - Divider:    32-cycle restoring binary shift-subtract with 2-cycle early-out for div-by-0 & INT_MIN/-1
// - Supports all 8 RV32M ops: mul, mulh, mulhsu, mulhu, div, divu, rem, remu
module rv32e_muldiv (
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
  localparam [2:0] ST_IDLE  = 3'd0;
  localparam [2:0] ST_PREP  = 3'd1;
  localparam [2:0] ST_MUL   = 3'd2;
  localparam [2:0] ST_DIV   = 3'd3;
  localparam [2:0] ST_FINAL = 3'd4;
  localparam [2:0] ST_DONE  = 3'd5;

  reg [2:0]  state_r;
  reg [2:0]  funct3_r;
  reg [31:0] rs1_r;
  reg [31:0] rs2_r;
  reg [4:0]  cnt_r;

  // Shared / datapath registers
  reg [31:0] acc_hi_r;     // MUL: upper accumulator; DIV: remainder
  reg [31:0] acc_lo_r;     // MUL: lower shift reg;   DIV: quotient
  reg [31:0] operand_r;    // MUL: |a|;               DIV: |b|
  reg [33:0] op_a_x3_r;    // MUL: 3 * |a|
  reg        q_neg_r;      // MUL: prod_neg;          DIV: quot_neg
  reg        r_neg_r;      //                         DIV: rem_neg
  reg [31:0] result_r;

  // Prep stage combinational logic (from registered inputs -> short critical path)
  wire is_div_op   = funct3_r[2];
  wire is_signed_a = is_div_op ? !funct3_r[0] : ((funct3_r == 3'b001) || (funct3_r == 3'b010));
  wire is_signed_b = is_div_op ? !funct3_r[0] : (funct3_r == 3'b001);

  wire a_neg = is_signed_a && rs1_r[31];
  wire b_neg = is_signed_b && rs2_r[31];

  wire [31:0] a_abs = a_neg ? (~rs1_r + 32'd1) : rs1_r;
  wire [31:0] b_abs = b_neg ? (~rs2_r + 32'd1) : rs2_r;
  wire [33:0] a_x3  = {2'd0, a_abs} + {1'd0, a_abs, 1'b0};

  wire div_by_zero = (rs2_r == 32'd0);
  wire div_ovf     = !funct3_r[0] && (rs1_r == 32'h8000_0000) && (rs2_r == 32'hFFFF_FFFF);

  // 4-bit-per-cycle MUL step (two radix-4 muxes + 36-bit sum)
  reg [33:0] mul_pp0;
  reg [33:0] mul_pp1;
  always @(*) begin
    case (acc_lo_r[1:0])
      2'd0:    mul_pp0 = 34'd0;
      2'd1:    mul_pp0 = {2'd0, operand_r};
      2'd2:    mul_pp0 = {1'd0, operand_r, 1'b0};
      default: mul_pp0 = op_a_x3_r;
    endcase
    case (acc_lo_r[3:2])
      2'd0:    mul_pp1 = 34'd0;
      2'd1:    mul_pp1 = {2'd0, operand_r};
      2'd2:    mul_pp1 = {1'd0, operand_r, 1'b0};
      default: mul_pp1 = op_a_x3_r;
    endcase
  end
  wire [35:0] mul_sum = {4'd0, acc_hi_r} + {2'd0, mul_pp0} + {mul_pp1, 2'd0};

  // 1-bit-per-cycle restoring DIV step (33-bit compare-subtract)
  wire [32:0] div_rem_shift = {acc_hi_r, acc_lo_r[31]};
  wire [32:0] div_sub       = div_rem_shift - {1'b0, operand_r};
  wire        div_ge        = !div_sub[32];

  // Final sign-fix & result select
  wire [63:0] mul_prod_u = {acc_hi_r, acc_lo_r};
  wire [63:0] mul_prod_s = q_neg_r ? (~mul_prod_u + 64'd1) : mul_prod_u;
  wire [31:0] div_q_res  = q_neg_r ? (~acc_lo_r + 32'd1) : acc_lo_r;
  wire [31:0] div_r_res  = r_neg_r ? (~acc_hi_r + 32'd1) : acc_hi_r;

  assign active = (state_r != ST_IDLE);
  assign busy   = (state_r != ST_IDLE) && (state_r != ST_DONE);
  assign done   = (state_r == ST_DONE);
  assign result = result_r;

  always @(posedge clock) begin
    if (reset) begin
      state_r   <= ST_IDLE;
      funct3_r  <= 3'd0;
      rs1_r     <= 32'd0;
      rs2_r     <= 32'd0;
      cnt_r     <= 5'd0;
      acc_hi_r  <= 32'd0;
      acc_lo_r  <= 32'd0;
      operand_r <= 32'd0;
      op_a_x3_r <= 34'd0;
      q_neg_r   <= 1'b0;
      r_neg_r   <= 1'b0;
      result_r  <= 32'd0;
    end else begin
      case (state_r)
        ST_IDLE: begin
          if (start) begin
            funct3_r <= funct3;
            rs1_r    <= op_a;
            rs2_r    <= op_b;
            state_r  <= ST_PREP;
          end
        end

        ST_PREP: begin
          if (!is_div_op) begin
            acc_hi_r  <= 32'd0;
            acc_lo_r  <= b_abs;
            operand_r <= a_abs;
            op_a_x3_r <= a_x3;
            q_neg_r   <= a_neg ^ b_neg;
            r_neg_r   <= 1'b0;
            cnt_r     <= 5'd7;
            state_r   <= ST_MUL;
          end else if (div_by_zero) begin
            result_r <= funct3_r[1] ? rs1_r : 32'hFFFF_FFFF;
            state_r  <= ST_DONE;
          end else if (div_ovf) begin
            result_r <= funct3_r[1] ? 32'd0 : 32'h8000_0000;
            state_r  <= ST_DONE;
          end else begin
            acc_hi_r  <= 32'd0;
            acc_lo_r  <= a_abs;
            operand_r <= b_abs;
            q_neg_r   <= a_neg ^ b_neg;
            r_neg_r   <= a_neg;
            cnt_r     <= 5'd31;
            state_r   <= ST_DIV;
          end
        end

        ST_MUL: begin
          acc_hi_r <= mul_sum[35:4];
          acc_lo_r <= {mul_sum[3:0], acc_lo_r[31:4]};
          if (cnt_r == 5'd0) begin
            state_r <= ST_FINAL;
          end else begin
            cnt_r <= cnt_r - 5'd1;
          end
        end

        ST_DIV: begin
          acc_hi_r <= div_ge ? div_sub[31:0] : div_rem_shift[31:0];
          acc_lo_r <= {acc_lo_r[30:0], div_ge};
          if (cnt_r == 5'd0) begin
            state_r <= ST_FINAL;
          end else begin
            cnt_r <= cnt_r - 5'd1;
          end
        end

        ST_FINAL: begin
          if (!is_div_op) begin
            result_r <= (funct3_r == 3'b000) ? mul_prod_s[31:0] : mul_prod_s[63:32];
          end else begin
            result_r <= funct3_r[1] ? div_r_res : div_q_res;
          end
          state_r <= ST_DONE;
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
