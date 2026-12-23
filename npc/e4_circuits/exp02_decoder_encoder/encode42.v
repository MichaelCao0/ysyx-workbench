module encode42(
  input  [3:0] x,
  input        en,
  output reg [1:0] y
);
  always @(*) begin
    if (!en) y = 2'd0;
    else case (x)
      4'b0001: y = 2'd0;
      4'b0010: y = 2'd1;
      4'b0100: y = 2'd2;
      4'b1000: y = 2'd3;
      default: y = 2'd0;
    endcase
  end
endmodule
