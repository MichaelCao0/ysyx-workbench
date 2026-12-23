`timescale 1ns/1ps
module tb_exp06;
  reg clk = 0;
  always #5 clk = ~clk;
  integer i, j, k, errors, lr_i, ar_i;
  reg [7:0] exp;

  reg rst; reg [2:0] mode; reg [7:0] din; reg serial_in; wire [7:0] q;
  shift_reg8 sr(.clk(clk), .rst(rst), .mode(mode), .din(din), .serial_in(serial_in), .q(q));

  reg [7:0] dinb; reg [2:0] shamt; reg left, arith; wire [7:0] dout;
  barrel_shifter8 bs(.din(dinb), .shamt(shamt), .left(left), .arith(arith), .dout(dout));

  reg lrst, len, lload; reg [7:0] seed; wire [7:0] lq;
  lfsr8 lfsr(.clk(clk), .rst(lrst), .en(len), .load(lload), .seed(seed), .q(lq));

  task shift_cycle;
    input [2:0] m;
    input [7:0] d;
    input s;
    begin mode=m; din=d; serial_in=s; @(posedge clk); #1; end
  endtask

  initial begin
    errors = 0;
    rst = 1; mode = 3'b000; din = 0; serial_in = 0;
    lrst = 1; len = 0; lload = 0; seed = 0;
    #1; @(posedge clk); #1;
    if (q !== 8'h00) errors = errors + 1;
    rst = 0;
    // Universal shift-register modes (Table 6 of exp6).
    shift_cycle(3'b001, 8'h81, 1'b0); if (q !== 8'h81) errors = errors + 1;
    shift_cycle(3'b010, 8'h00, 1'b0); if (q !== 8'h40) errors = errors + 1;
    shift_cycle(3'b001, 8'h81, 1'b0);
    shift_cycle(3'b011, 8'h00, 1'b0); if (q !== 8'h02) errors = errors + 1;
    shift_cycle(3'b001, 8'h80, 1'b0);
    shift_cycle(3'b100, 8'h00, 1'b0); if (q !== 8'hC0) errors = errors + 1;
    shift_cycle(3'b001, 8'h81, 1'b0);
    shift_cycle(3'b101, 8'h00, 1'b1); if (q !== 8'hC0) errors = errors + 1;
    shift_cycle(3'b001, 8'h81, 1'b0);
    shift_cycle(3'b101, 8'h00, 1'b0); if (q !== 8'h40) errors = errors + 1;
    shift_cycle(3'b001, 8'h81, 1'b0);
    shift_cycle(3'b110, 8'h00, 1'b0); if (q !== 8'hC0) errors = errors + 1;
    shift_cycle(3'b001, 8'h81, 1'b0);
    shift_cycle(3'b111, 8'h00, 1'b0); if (q !== 8'h03) errors = errors + 1;
    shift_cycle(3'b001, 8'hAA, 1'b0);
    shift_cycle(3'b000, 8'h00, 1'b0); if (q !== 8'h00) errors = errors + 1;

    // Barrel shifter: exhaustive data/shamt/left/arithmetic combinations.
    for (i=0; i<256; i=i+1) begin
      for (j=0; j<8; j=j+1) begin
        dinb = i; shamt = j;
        for (k=0; k<4; k=k+1) begin
          lr_i = (k >> 1) & 1; ar_i = k & 1;
          left = lr_i; arith = ar_i; #1;
          if (lr_i == 1) exp = dinb << shamt;
          else if (ar_i == 1) exp = $signed(dinb) >>> shamt;
          else exp = dinb >> shamt;
          if (dout !== exp) begin
            errors = errors + 1;
            if (errors <= 10) $display("FAIL barrel din=%h shamt=%0d left=%0d arith=%0d got=%h exp=%h", dinb,shamt,lr_i,ar_i,dout,exp);
          end
        end
      end
    end

    // LFSR: reset to 1, check first few terms and a full period of 255.
    lrst = 1; len = 0; lload = 0; @(posedge clk); #1;
    if (lq !== 8'h01) errors = errors + 1;
    lrst = 0; len = 1;
    for (i=1; i<=254; i=i+1) begin
      @(posedge clk); #1;
      if (lq === 8'h00) errors = errors + 1;
      if (lq === 8'h01) begin errors = errors + 1; if (errors <= 10) $display("FAIL LFSR early period at %0d", i); end
      if (i==1 && lq !== 8'h80) errors = errors + 1;
      if (i==2 && lq !== 8'h40) errors = errors + 1;
      if (i==3 && lq !== 8'h20) errors = errors + 1;
      if (i==4 && lq !== 8'h10) errors = errors + 1;
      if (i==5 && lq !== 8'h88) errors = errors + 1;
    end
    @(posedge clk); #1;
    if (lq !== 8'h01) errors = errors + 1;
    // Load and zero-seed handling.
    lload = 1; seed = 8'h5A; @(posedge clk); #1; if (lq !== 8'h5A) errors = errors + 1;
    lload = 1; seed = 8'h00; @(posedge clk); #1; if (lq !== 8'h01) errors = errors + 1;
    lload = 0; len = 0;

    if (errors == 0) $display("PASS exp06: shift_reg8 modes, exhaustive barrel_shifter8, LFSR period 255");
    else $display("FAIL exp06: %0d errors", errors);
    $finish;
  end
endmodule
