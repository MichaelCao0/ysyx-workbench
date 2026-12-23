// 8-bit universal shift register, control encoding from exp6 Table 6:
// 000 clear, 001 load din, 010 logical right, 011 logical left,
// 100 arithmetic right, 101 serial-in(MSB) + right shift, 110 rotate right, 111 rotate left.
module shift_reg8(
  input        clk,
  input        rst,
  input  [2:0] mode,
  input  [7:0] din,
  input        serial_in,
  output reg [7:0] q
);
  always @(posedge clk) begin
    if (rst) q <= 8'h00;
    else case (mode)
      3'b000: q <= 8'h00;
      3'b001: q <= din;
      3'b010: q <= q >> 1;
      3'b011: q <= q << 1;
      3'b100: q <= {q[7], q[7:1]};
      3'b101: q <= {serial_in, q[7:1]};
      3'b110: q <= {q[0], q[7:1]};
      3'b111: q <= {q[6:0], q[7]};
      default: q <= 8'h00;
    endcase
  end
endmodule
