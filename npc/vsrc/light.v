// E4: 16-bit rotating LED (flowing-light) sequential example
module light #(
  parameter int unsigned COUNT_MAX = 5000000
) (
  input  clk,
  input  rst,
  output reg [15:0] led
);
  reg [31:0] count;
  always @(posedge clk) begin
    if (rst) begin
      led   <= 16'h0001;
      count <= 32'd0;
    end else if (count == COUNT_MAX - 1) begin
      count <= 32'd0;
      led   <= {led[14:0], led[15]};
    end else begin
      count <= count + 32'd1;
    end
  end
endmodule
