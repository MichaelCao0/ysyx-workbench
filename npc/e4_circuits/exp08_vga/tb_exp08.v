`timescale 1ns/1ps
module tb_exp08;
  reg pclk = 0;
  always #5 pclk = ~pclk;
  reg reset = 1;
  wire hsync, vsync, valid;
  wire [9:0] h_addr, v_addr;
  wire [11:0] rgb12;
  wire [7:0] vga_r, vga_g, vga_b;
  integer i, errors;
  integer valid_count, hsync_low, vsync_low;

  vga_test_top dut(.pclk(pclk), .reset(reset), .hsync(hsync), .vsync(vsync),
    .valid(valid), .h_addr(h_addr), .v_addr(v_addr), .rgb12(rgb12),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b));

  initial begin
    errors = 0;
    valid_count = 0; hsync_low = 0; vsync_low = 0;
    @(posedge pclk); #1; @(posedge pclk); #1;
    reset = 0;
    // One full frame is 800 x 525 = 420000 pixel clocks. Sampling after each
    // posedge covers every (x_cnt,y_cnt) pair exactly once.
    for (i=0; i<420000; i=i+1) begin
      @(posedge pclk); #1;
      if (!hsync) hsync_low = hsync_low + 1;
      if (!vsync) vsync_low = vsync_low + 1;
      if (valid) begin
        valid_count = valid_count + 1;
        if (h_addr > 10'd639 || v_addr > 10'd479) errors = errors + 1;
        if (v_addr == 10'd0) begin
          case (h_addr)
            10'd0:   if (rgb12 !== 12'hF00 || vga_r !== 8'hF0) errors = errors + 1;
            10'd80:  if (rgb12 !== 12'hFF0) errors = errors + 1;
            10'd160: if (rgb12 !== 12'h0F0) errors = errors + 1;
            10'd240: if (rgb12 !== 12'h0FF) errors = errors + 1;
            10'd320: if (rgb12 !== 12'h00F) errors = errors + 1;
            10'd400: if (rgb12 !== 12'hF0F) errors = errors + 1;
            10'd480: if (rgb12 !== 12'hFFF) errors = errors + 1;
            10'd560: if (rgb12 !== 12'h888) errors = errors + 1;
          endcase
        end
      end else if (rgb12 !== 12'h000 || vga_r !== 8'h00 || vga_g !== 8'h00 || vga_b !== 8'h00) begin
        errors = errors + 1;
      end
    end
    if (valid_count !== 307200) begin
      errors = errors + 1;
      $display("valid_count=%0d (expected 307200)", valid_count);
    end
    if (hsync_low !== 50400) begin
      errors = errors + 1;
      $display("hsync_low=%0d (expected 50400)", hsync_low);
    end
    if (vsync_low !== 1600) begin
      errors = errors + 1;
      $display("vsync_low=%0d (expected 1600)", vsync_low);
    end
    if (errors == 0) $display("PASS exp08: 640x480 VGA frame (307200 valid), hsync=50400 low, vsync=1600 low, color bars");
    else $display("FAIL exp08: %0d errors", errors);
    $finish;
  end
endmodule
