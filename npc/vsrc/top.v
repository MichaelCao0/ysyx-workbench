// E4: dual-switch combinational logic (a ^ b)
module top (
  input  a,
  input  b,
  output f
);
  assign f = a ^ b;
endmodule
