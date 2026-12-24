module mygpio_top_apb(
  input         clock,
  input         reset,
  input  [31:0] in_paddr,
  input         in_psel,
  input         in_penable,
  input  [2:0]  in_pprot,
  input         in_pwrite,
  input  [31:0] in_pwdata,
  input  [3:0]  in_pstrb,
  output        in_pready,
  output [31:0] in_prdata,
  output        in_pslverr,

  output [15:0] gpio_out,
  input  [15:0] gpio_in,
  output [7:0]  gpio_seg_0,
  output [7:0]  gpio_seg_1,
  output [7:0]  gpio_seg_2,
  output [7:0]  gpio_seg_3,
  output [7:0]  gpio_seg_4,
  output [7:0]  gpio_seg_5,
  output [7:0]  gpio_seg_6,
  output [7:0]  gpio_seg_7
);
  // ysyxSoC GPIO: 0x0 LED, 0x4 switches, 0x8 eight hex 7-seg digits.
  reg [15:0] led_r;
  reg [31:0] seg_r;

  assign in_pready = 1'b1;
  assign in_pslverr = 1'b0;
  assign gpio_out = led_r;

  always @(posedge clock) begin
    if (reset) begin
      led_r <= 16'd0;
      seg_r <= 32'd0;
    end else if (in_psel && in_penable && in_pwrite) begin
      case (in_paddr[3:2])
        2'b00: if (in_pstrb[0] || in_pstrb[1]) led_r <= in_pwdata[15:0];
        2'b10: seg_r <= in_pwdata;
        default: ;
      endcase
    end
  end

  wire [31:0] read_data;
  assign read_data = (in_paddr[3:2] == 2'b01) ? {16'd0, gpio_in} :
                     (in_paddr[3:2] == 2'b10) ? seg_r : {16'd0, led_r};
  assign in_prdata = (in_psel) ? read_data : 32'd0;

  // NVBoard 7-seg: active-low {SEG_A, SEG_B, SEG_C, SEG_D, SEG_E, SEG_F, SEG_G, DEC_P}
  function [7:0] hex7;
    input [3:0] d;
    begin
      case (d)
        4'h0: hex7 = ~8'b11111100;
        4'h1: hex7 = ~8'b01100000;
        4'h2: hex7 = ~8'b11011010;
        4'h3: hex7 = ~8'b11110010;
        4'h4: hex7 = ~8'b01100110;
        4'h5: hex7 = ~8'b10110110;
        4'h6: hex7 = ~8'b10111110;
        4'h7: hex7 = ~8'b11100000;
        4'h8: hex7 = ~8'b11111110;
        4'h9: hex7 = ~8'b11110110;
        4'ha: hex7 = ~8'b11101110;
        4'hb: hex7 = ~8'b00111110;
        4'hc: hex7 = ~8'b10011100;
        4'hd: hex7 = ~8'b01111010;
        4'he: hex7 = ~8'b10011110;
        4'hf: hex7 = ~8'b10001110;
      endcase
    end
  endfunction

  assign gpio_seg_0 = hex7(seg_r[3:0]);
  assign gpio_seg_1 = hex7(seg_r[7:4]);
  assign gpio_seg_2 = hex7(seg_r[11:8]);
  assign gpio_seg_3 = hex7(seg_r[15:12]);
  assign gpio_seg_4 = hex7(seg_r[19:16]);
  assign gpio_seg_5 = hex7(seg_r[23:20]);
  assign gpio_seg_6 = hex7(seg_r[27:24]);
  assign gpio_seg_7 = hex7(seg_r[31:28]);
endmodule
