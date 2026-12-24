`timescale 1ns/1ps
module tb_exp08_anim;
  reg pclk = 0;
  reg reset = 1;
  wire hsync, vsync, valid;
  wire [9:0] h_addr, v_addr;
  wire [7:0] vga_r, vga_g, vga_b;

  vga_anim_top dut(
    .pclk(pclk), .reset(reset),
    .hsync(hsync), .vsync(vsync), .valid(valid),
    .h_addr(h_addr), .v_addr(v_addr),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b)
  );

  always #5 pclk = ~pclk;

  integer frame, cyc, errors;
  reg f0_hit_64, f1_miss_64, f1_hit_66;

  initial begin
    errors = 0;
    f0_hit_64 = 0;
    f1_miss_64 = 0;
    f1_hit_66 = 0;
    repeat (4) @(posedge pclk);
    reset = 0;

    // Frame 0: box starts at (64, 64)
    for (cyc = 0; cyc < 420000; cyc = cyc + 1) begin
      @(posedge pclk);
      if (valid && h_addr == 10'd64 && v_addr == 10'd64) begin
        if (vga_r === 8'hF0 && vga_g === 8'hA0 && vga_b === 8'h20) f0_hit_64 = 1;
        else errors = errors + 1;
      end
    end

    // Frame 1: after vsync falling edge, box moved to (66, 66)
    for (cyc = 0; cyc < 420000; cyc = cyc + 1) begin
      @(posedge pclk);
      if (valid && h_addr == 10'd64 && v_addr == 10'd64) begin
        if (!(vga_r === 8'hF0 && vga_g === 8'hA0 && vga_b === 8'h20)) f1_miss_64 = 1;
        else errors = errors + 1;
      end
      if (valid && h_addr == 10'd66 && v_addr == 10'd66) begin
        if (vga_r === 8'hF0 && vga_g === 8'hA0 && vga_b === 8'h20) f1_hit_66 = 1;
        else errors = errors + 1;
      end
    end

    if (!f0_hit_64 || !f1_miss_64 || !f1_hit_66) errors = errors + 1;
    if (errors == 0) $display("PASS exp08_anim: bouncing 64x64 box moved (64,64)->(66,66) across frames");
    else $display("FAIL exp08_anim: errors=%0d f0=%0d f1_miss=%0d f1_hit=%0d", errors, f0_hit_64, f1_miss_64, f1_hit_66);
    $finish;
  end
endmodule
