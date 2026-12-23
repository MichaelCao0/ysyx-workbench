// Common 7-segment decoder for the E4 digital-circuit exercises.
// seg[6:0] = {g, f, e, d, c, b, a}; active high. blank=1 forces all off.
module seven_seg_hex(
  input  [3:0] digit,
  input        blank,
  output reg [6:0] seg
);
  always @(*) begin
    if (blank) begin
      seg = 7'h00;
    end else begin
      case (digit)
        4'h0: seg = 7'h3F;
        4'h1: seg = 7'h06;
        4'h2: seg = 7'h5B;
        4'h3: seg = 7'h4F;
        4'h4: seg = 7'h66;
        4'h5: seg = 7'h6D;
        4'h6: seg = 7'h7D;
        4'h7: seg = 7'h07;
        4'h8: seg = 7'h7F;
        4'h9: seg = 7'h6F;
        4'hA: seg = 7'h77;
        4'hB: seg = 7'h7C;
        4'hC: seg = 7'h39;
        4'hD: seg = 7'h5E;
        4'hE: seg = 7'h79;
        4'hF: seg = 7'h71;
        default: seg = 7'h00;
      endcase
    end
  end
endmodule
