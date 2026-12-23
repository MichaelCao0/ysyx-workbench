// 640x480 @ ~60Hz VGA timing (800x525 total), using the exp8 reference counters.
// hsync/vsync are active low. valid is high only for the 640x480 active region.
module vga_timing(
  input        pclk,
  input        reset,
  output [9:0] h_addr,
  output [9:0] v_addr,
  output       hsync,
  output       vsync,
  output       valid
);
  localparam [9:0] H_FRONT = 10'd96;
  localparam [9:0] H_ACT0  = 10'd144;
  localparam [9:0] H_ACT1  = 10'd784;
  localparam [9:0] H_TOTAL = 10'd800;
  localparam [9:0] V_FRONT = 10'd2;
  localparam [9:0] V_ACT0  = 10'd35;
  localparam [9:0] V_ACT1  = 10'd515;
  localparam [9:0] V_TOTAL = 10'd525;
  reg [9:0] x_cnt, y_cnt;
  wire h_valid, v_valid;

  always @(posedge pclk) begin
    if (reset) x_cnt <= 10'd1;
    else if (x_cnt == H_TOTAL) x_cnt <= 10'd1;
    else x_cnt <= x_cnt + 10'd1;
  end
  always @(posedge pclk) begin
    if (reset) y_cnt <= 10'd1;
    else if (x_cnt == H_TOTAL) begin
      if (y_cnt == V_TOTAL) y_cnt <= 10'd1;
      else y_cnt <= y_cnt + 10'd1;
    end
  end

  assign h_valid = (x_cnt > H_ACT0) && (x_cnt <= H_ACT1);
  assign v_valid = (y_cnt > V_ACT0) && (y_cnt <= V_ACT1);
  assign valid = h_valid && v_valid;
  assign hsync = (x_cnt > H_FRONT);
  assign vsync = (y_cnt > V_FRONT);
  assign h_addr = h_valid ? (x_cnt - 10'd145) : 10'd0;
  assign v_addr = v_valid ? (y_cnt - 10'd36) : 10'd0;
endmodule
