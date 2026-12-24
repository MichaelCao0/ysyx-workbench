// 640x480 VGA with color bars + moving 64x64 bouncing box animation.
module vga_anim_top(
  input        pclk,
  input        reset,
  output       hsync,
  output       vsync,
  output       valid,
  output [9:0] h_addr,
  output [9:0] v_addr,
  output [7:0] vga_r,
  output [7:0] vga_g,
  output [7:0] vga_b
);
  vga_timing timing(.pclk(pclk), .reset(reset), .h_addr(h_addr), .v_addr(v_addr),
                    .hsync(hsync), .vsync(vsync), .valid(valid));

  reg [9:0] box_x, box_y;
  reg       dir_x, dir_y;
  reg       prev_vsync;

  always @(posedge pclk) begin
    if (reset) begin
      box_x <= 10'd64;
      box_y <= 10'd64;
      dir_x <= 1'b0;
      dir_y <= 1'b0;
      prev_vsync <= 1'b0;
    end else begin
      prev_vsync <= vsync;
      // Update sprite position once per frame on vsync falling edge
      if (prev_vsync && !vsync) begin
        if (!dir_x) begin
          if (box_x >= 10'd574) dir_x <= 1'b1;
          else box_x <= box_x + 10'd2;
        end else begin
          if (box_x <= 10'd2) dir_x <= 1'b0;
          else box_x <= box_x - 10'd2;
        end
        if (!dir_y) begin
          if (box_y >= 10'd414) dir_y <= 1'b1;
          else box_y <= box_y + 10'd2;
        end else begin
          if (box_y <= 10'd2) dir_y <= 1'b0;
          else box_y <= box_y - 10'd2;
        end
      end
    end
  end

  wire in_box = valid &&
                (h_addr >= box_x) && (h_addr < box_x + 10'd64) &&
                (v_addr >= box_y) && (v_addr < box_y + 10'd64);

  reg [11:0] color;
  always @(*) begin
    color = 12'h000;
    if (valid) begin
      if (in_box) begin
        color = 12'hFA2;
      end else if (h_addr < 10'd80)  color = 12'hF00;
      else if (h_addr < 10'd160)     color = 12'hFF0;
      else if (h_addr < 10'd240)     color = 12'h0F0;
      else if (h_addr < 10'd320)     color = 12'h0FF;
      else if (h_addr < 10'd400)     color = 12'h00F;
      else if (h_addr < 10'd480)     color = 12'hF0F;
      else if (h_addr < 10'd560)     color = 12'hFFF;
      else                           color = 12'h444;
    end
  end

  assign vga_r = {color[11:8], 4'b0000};
  assign vga_g = {color[7:4],  4'b0000};
  assign vga_b = {color[3:0],  4'b0000};
endmodule
