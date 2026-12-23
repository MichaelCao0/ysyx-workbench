// Eight hex digits -> eight 7-segment vectors (7 bits each, gfedcba order).
module seg_display8(
  input  [31:0] digits,
  input  [7:0]  blank,
  output [55:0] segs
);
  genvar gi;
  generate
    for (gi=0; gi<8; gi=gi+1) begin : g_seg
      seven_seg_hex u_seg(.digit(digits[4*gi +: 4]), .blank(blank[gi]), .seg(segs[7*gi +: 7]));
    end
  endgenerate
endmodule
