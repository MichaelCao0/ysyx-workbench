// Combinational 8-bit barrel shifter: left, logical right, arithmetic right.
module barrel_shifter8(
  input  [7:0] din,
  input  [2:0] shamt,
  input        left,
  input        arith,
  output reg [7:0] dout
);
  always @(*) begin
    if (left) dout = din << shamt;
    else if (arith) dout = $signed(din) >>> shamt;
    else dout = din >> shamt;
  end
endmodule
