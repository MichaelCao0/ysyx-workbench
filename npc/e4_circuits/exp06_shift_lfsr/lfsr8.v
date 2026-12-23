// 8-bit Fibonacci LFSR, right shift, x8 = x4 ^ x3 ^ x2 ^ x0 (zero state -> 8'h01).
module lfsr8(
  input        clk,
  input        rst,
  input        en,
  input        load,
  input  [7:0] seed,
  output reg [7:0] q
);
  wire feedback = q[4] ^ q[3] ^ q[2] ^ q[0];
  always @(posedge clk) begin
    if (rst) q <= 8'h01;
    else if (load) q <= (seed == 8'h00) ? 8'h01 : seed;
    else if (en) begin
      if (q == 8'h00) q <= 8'h01;
      else q <= {feedback, q[7:1]};
    end
  end
endmodule
