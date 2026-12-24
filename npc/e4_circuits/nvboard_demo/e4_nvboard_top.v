// Unified NVBoard top for E4 digital circuits: ALU (SW->LD) + PS/2 (7-seg) + VGA animation.
module e4_nvboard_top(
  input        clk,
  input        rst,
  input  [15:0] sw,
  input        ps2_clk,
  input        ps2_data,
  output [15:0] ledr,
  output [7:0]  seg0,
  output [7:0]  seg1,
  output [7:0]  seg2,
  output [7:0]  seg3,
  output [7:0]  seg4,
  output [7:0]  seg5,
  output [7:0]  seg6,
  output [7:0]  seg7,
  output        vga_hsync,
  output        vga_vsync,
  output        vga_valid,
  output [7:0]  vga_r,
  output [7:0]  vga_g,
  output [7:0]  vga_b
);
  // exp03 ALU on SW[10:0]: op=sw[10:8], b=sw[7:4], a=sw[3:0]
  wire [3:0] alu_res;
  wire alu_zero, alu_ovf, alu_carry;
  alu4 u_alu(.a(sw[3:0]), .b(sw[7:4]), .op(sw[10:8]),
             .y(alu_res), .zero(alu_zero), .overflow(alu_ovf), .carry(alu_carry));

  // exp02 priority encoder on sw[7:0]
  wire [2:0] enc_y;
  wire enc_valid;
  priority_encoder8 u_enc(.en(1'b1), .in(sw[7:0]), .code(enc_y), .valid(enc_valid));

  assign ledr = {enc_valid, enc_y, 5'b0, alu_carry, alu_ovf, alu_zero, alu_res};

  // exp07 PS/2 keyboard -> 8x 7-seg (convert active-high gfedcba to NVBoard active-low abcdefg+dp)
  wire [7:0] kbd_scan, kbd_ascii, kbd_cnt;
  wire kbd_down;
  wire [31:0] nibbles;
  wire [7:0]  blank;
  wire [55:0] raw_segs;
  keyboard_display u_kbd(
    .clk(clk), .rst(rst), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
    .scancode(kbd_scan), .ascii_code(kbd_ascii), .press_count(kbd_cnt),
    .key_down(kbd_down), .digit_nibbles(nibbles), .blank(blank), .segs(raw_segs)
  );

  function [7:0] to_nv_seg;
    input [6:0] gfedcba;
    begin
      to_nv_seg = ~{gfedcba[0], gfedcba[1], gfedcba[2], gfedcba[3], gfedcba[4], gfedcba[5], gfedcba[6], 1'b0};
    end
  endfunction

  assign seg0 = to_nv_seg(raw_segs[6:0]);
  assign seg1 = to_nv_seg(raw_segs[13:7]);
  assign seg2 = to_nv_seg(raw_segs[20:14]);
  assign seg3 = to_nv_seg(raw_segs[27:21]);
  assign seg4 = to_nv_seg(raw_segs[34:28]);
  assign seg5 = to_nv_seg(raw_segs[41:35]);
  assign seg6 = to_nv_seg(raw_segs[48:42]);
  assign seg7 = to_nv_seg(raw_segs[55:49]);

  // exp08 VGA animated top
  wire [9:0] h_addr, v_addr;
  vga_anim_top u_vga(
    .pclk(clk), .reset(rst),
    .hsync(vga_hsync), .vsync(vga_vsync), .valid(vga_valid),
    .h_addr(h_addr), .v_addr(v_addr),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b)
  );
endmodule
