`timescale 1ns/1ps
module tb_exp02;
  reg  [1:0] x24; reg en24; wire [3:0] y24;
  reg  [2:0] x38; reg en38; wire [7:0] y38;
  reg  [3:0] x42; reg en42; wire [1:0] y42;
  reg        enp;  reg  [7:0] inp; wire [2:0] codep; wire validp;
  reg  [3:0] digit; reg blank; wire [6:0] seg;
  integer i, j, errors;
  integer found;
  reg [2:0] exp_code;
  reg exp_valid;
  reg [7:0] vin;
  reg [6:0] exp_seg;

  decode24 d24(.x(x24), .en(en24), .y(y24));
  decode38 d38(.x(x38), .en(en38), .y(y38));
  encode42 e42(.x(x42), .en(en42), .y(y42));
  priority_encoder8 pe(.en(enp), .in(inp), .code(codep), .valid(validp));
  seven_seg_hex ss(.digit(digit), .blank(blank), .seg(seg));

  function [6:0] hex_seg;
    input [3:0] d;
    begin
      case (d)
        4'h0: hex_seg=7'h3F; 4'h1: hex_seg=7'h06;
        4'h2: hex_seg=7'h5B; 4'h3: hex_seg=7'h4F;
        4'h4: hex_seg=7'h66; 4'h5: hex_seg=7'h6D;
        4'h6: hex_seg=7'h7D; 4'h7: hex_seg=7'h07;
        4'h8: hex_seg=7'h7F; 4'h9: hex_seg=7'h6F;
        4'hA: hex_seg=7'h77; 4'hB: hex_seg=7'h7C;
        4'hC: hex_seg=7'h39; 4'hD: hex_seg=7'h5E;
        4'hE: hex_seg=7'h79; 4'hF: hex_seg=7'h71;
      endcase
    end
  endfunction

  initial begin
    errors = 0;
    // 2-to-4 decoder: enable low blocks every output, otherwise one-hot.
    en24 = 0; x24 = 0; #1;
    if (y24 !== 4'b0000) errors = errors + 1;
    en24 = 1;
    for (i=0; i<4; i=i+1) begin
      x24 = i; #1;
      if (y24 !== (4'b0001 << i)) errors = errors + 1;
    end
    // 3-to-8 decoder.
    en38 = 0; x38 = 7; #1;
    if (y38 !== 8'h00) errors = errors + 1;
    en38 = 1;
    for (i=0; i<8; i=i+1) begin
      x38 = i; #1;
      if (y38 !== (8'h01 << i)) errors = errors + 1;
    end
    // 4-to-2 encoder, including invalid (multi-hot) input.
    en42 = 1; x42 = 4'b0001; #1; if (y42 !== 2'd0) errors=errors+1;
    x42 = 4'b0010; #1; if (y42 !== 2'd1) errors=errors+1;
    x42 = 4'b0100; #1; if (y42 !== 2'd2) errors=errors+1;
    x42 = 4'b1000; #1; if (y42 !== 2'd3) errors=errors+1;
    x42 = 4'b0011; #1; if (y42 !== 2'd0) errors=errors+1;
    en42 = 0; x42 = 4'b1000; #1; if (y42 !== 2'd0) errors=errors+1;
    // Priority encoder: exhaustive 0..255, high bit has priority, valid = any one.
    enp = 0; inp = 8'hFF; #1;
    if (validp !== 1'b0 || codep !== 3'd0) errors = errors + 1;
    enp = 1;
    for (i=0; i<256; i=i+1) begin
      vin = i; inp = i; #1;
      found = 0; exp_code = 0;
      for (j=7; j>=0; j=j-1) begin
        if (vin[j] && !found) begin exp_code = j[2:0]; found = 1; end
      end
      exp_valid = found;
      if (validp !== exp_valid) errors = errors + 1;
      if (exp_valid && (codep !== exp_code)) errors = errors + 1;
      if (!exp_valid && (codep !== 3'd0)) errors = errors + 1;
    end
    // The example from exp2: 0000_1110 (bit 3 is highest) -> code 3, valid=1.
    inp = 8'b00001110; #1;
    if (codep !== 3'd3 || validp !== 1'b1) errors = errors + 1;
    // Decode all 16 hex digits and check blanking.
    blank = 0;
    for (i=0; i<16; i=i+1) begin
      digit = i; #1;
      exp_seg = hex_seg(i[3:0]);
      if (seg !== exp_seg) errors = errors + 1;
    end
    blank = 1; digit = 4'h3; #1; if (seg !== 7'h00) errors = errors + 1;

    if (errors == 0) $display("PASS exp02: decoder24/38, encode42, priority_encoder8 (256 inputs), seven_seg_hex");
    else $display("FAIL exp02: %0d errors", errors);
    $finish;
  end
endmodule
