// Simplified VGA demo top: 8 vertical color bars, 12-bit RGB -> 8-bit RGB by
// placing each nibble in the high four bits and zeroing the low four bits.
module vga_test_top(
  input        pclk,
  input        reset,
  output       hsync,
  output       vsync,
  output       valid,
  output [9:0] h_addr,
  output [9:0] v_addr,
  output [11:0] rgb12,
  output [7:0] vga_r,
  output [7:0] vga_g,
  output [7:0] vga_b
);
  reg [11:0] color;
  vga_timing timing(.pclk(pclk), .reset(reset), .h_addr(h_addr), .v_addr(v_addr),
                    .hsync(hsync), .vsync(vsync), .valid(valid));
  always @(*) begin
    color = 12'h000;
    if (valid) begin
      if      (h_addr < 10'd80) color = 12'hF00;
      else if (h_addr < 10'd160) color = 12'hFF0;
      else if (h_addr < 10'd240) color = 12'h0F0;
      else if (h_addr < 10'd320) color = 12'h0FF;
      else if (h_addr < 10'd400) color = 12'h00F;
      else if (h_addr < 10'd480) color = 12'hF0F;
      else if (h_addr < 10'd560) color = 12'hFFF;
      else                       color = 12'h888;
    end
  end
  assign rgb12 = color;
  assign vga_r = {color[11:8], 4'b0000};
  assign vga_g = {color[7:4], 4'b0000};
  assign vga_b = {color[3:0], 4'b0000};
endmodule
