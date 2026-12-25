// Synthesizable High-Speed RV32M Multiplier & Divider (55nm 200+ MHz)
// - Multiplier: 2-cycle pipelined 16x16 partial-product multiplier (1-cycle zero early-out)
//     * Cycle 1: 4x 16x16 unsigned partial products + parallel upper-32 2s-complement sign correction
//     * Cycle 2: 48-bit 4:2 CSA + single 48-bit CPA -> result (no 32b abs or 64b negate!)
// - Divider:    Radix-4 (2-bit/cycle) CLZ early-out binary restoring divider (1-cycle early-out, 2..17 cycles total)
//     * Cycle 1: div-by-0, INT_MIN/-1, |b|==1, |a|<|b| early-out in 1 cycle;
//                else parallel nibble-tree CLZ32 pre-aligns dividend to skip leading zero bit-pairs
//     * Loop:    ceil((lz_b - lz_a + 1)/2) radix-4 parallel {1B,2B,3B} subtract steps with merged final sign-fix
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
