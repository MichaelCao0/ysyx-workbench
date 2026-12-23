// 4-bit two's-complement ALU from exp3. Operation encoding matches Table 4.
// carry is the 5-bit add/sub carry (for subtraction: carry=1 means no borrow).
// overflow is two's-complement signed overflow; it is 0 for non-add/sub operations.
module alu4(
  input  [3:0] a,
  input  [3:0] b,
  input  [2:0] op,
  output reg [3:0] y,
  output reg       zero,
  output reg       overflow,
  output reg       carry
);
  reg [4:0] sum5;
  wire a_lt_b;
  assign a_lt_b = (a[3] & ~b[3]) | ((a[3] == b[3]) & (a[2:0] < b[2:0]));

  always @(*) begin
    y = 4'd0; overflow = 1'b0; carry = 1'b0; sum5 = 5'd0;
    case (op)
      3'b000: begin
        sum5 = {1'b0, a} + {1'b0, b};
        y = sum5[3:0];
        carry = sum5[4];
        overflow = (a[3] == b[3]) && (sum5[3] != a[3]);
      end
      3'b001: begin
        sum5 = {1'b0, a} + {1'b0, ~b} + 5'd1;
        y = sum5[3:0];
        carry = sum5[4];
        overflow = (a[3] != b[3]) && (sum5[3] != a[3]);
      end
      3'b010: y = ~a;
      3'b011: y = a & b;
      3'b100: y = a | b;
      3'b101: y = a ^ b;
      3'b110: y = a_lt_b ? 4'd1 : 4'd0;
      3'b111: y = (a == b) ? 4'd1 : 4'd0;
      default: y = 4'd0;
    endcase
    zero = ~|y;
  end
endmodule
