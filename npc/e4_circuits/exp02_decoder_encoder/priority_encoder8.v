// High-bit-priority 8-to-3 encoder. valid is the input indicator required by exp2.
module priority_encoder8(
  input        en,
  input  [7:0] in,
  output reg [2:0] code,
  output reg       valid
);
  always @(*) begin
    code  = 3'd0;
    valid = 1'b0;
    if (en) begin
      valid = 1'b1;
      casex (in)
        8'b1xxxxxxx: code = 3'd7;
        8'b01xxxxxx: code = 3'd6;
        8'b001xxxxx: code = 3'd5;
        8'b0001xxxx: code = 3'd4;
        8'b00001xxx: code = 3'd3;
        8'b000001xx: code = 3'd2;
        8'b0000001x: code = 3'd1;
        8'b00000001: code = 3'd0;
        default: begin code = 3'd0; valid = 1'b0; end
      endcase
    end
  end
endmodule
