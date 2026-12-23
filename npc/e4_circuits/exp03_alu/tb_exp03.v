`timescale 1ns/1ps
module tb_exp03;
  reg [3:0] a, b;
  reg [2:0] op;
  wire [3:0] y;
  wire zero, overflow, carry;
  integer i, j, k, errors;
  reg [3:0] e_y;
  reg e_zero, e_over, e_carry;
  reg [4:0] t5;

  alu4 dut(.a(a), .b(b), .op(op), .y(y), .zero(zero), .overflow(overflow), .carry(carry));

  initial begin
    errors = 0;
    for (i=0; i<16; i=i+1) begin
      for (j=0; j<16; j=j+1) begin
        for (k=0; k<8; k=k+1) begin
          a = i; b = j; op = k; #1;
          e_y = 4'd0; e_over = 1'b0; e_carry = 1'b0; t5 = 5'd0;
          case (op)
            3'b000: begin
              t5 = {1'b0,a} + {1'b0,b};
              e_y = t5[3:0]; e_carry = t5[4];
              e_over = (a[3] == b[3]) && (t5[3] != a[3]);
            end
            3'b001: begin
              t5 = {1'b0,a} + {1'b0,~b} + 5'd1;
              e_y = t5[3:0]; e_carry = t5[4];
              e_over = (a[3] != b[3]) && (t5[3] != a[3]);
            end
            3'b010: e_y = ~a;
            3'b011: e_y = a & b;
            3'b100: e_y = a | b;
            3'b101: e_y = a ^ b;
            3'b110: e_y = ($signed(a) < $signed(b)) ? 4'd1 : 4'd0;
            3'b111: e_y = (a == b) ? 4'd1 : 4'd0;
          endcase
          e_zero = (e_y == 4'd0);
          if (y !== e_y || zero !== e_zero || overflow !== e_over || carry !== e_carry) begin
            errors = errors + 1;
            if (errors <= 10) $display("FAIL a=%h b=%h op=%b: got y=%h z=%b v=%b c=%b expected %h %b %b %b", a,b,op,y,zero,overflow,carry,e_y,e_zero,e_over,e_carry);
          end
        end
      end
    end
    // A few named corner cases: 7+1 overflows, -8-1 overflows, -1+1 is zero.
    a=4'd7; b=4'd1; op=3'b000; #1;
    if (y!==4'h8 || overflow!==1'b1 || zero!==1'b0) errors=errors+1;
    a=4'h8; b=4'd1; op=3'b001; #1;
    if (y!==4'h7 || overflow!==1'b1) errors=errors+1;
    a=4'hF; b=4'd1; op=3'b000; #1;
    if (y!==4'h0 || zero!==1'b1 || carry!==1'b1) errors=errors+1;

    if (errors == 0) $display("PASS exp03: exhaustive 16*16*8 ALU vectors plus corner cases");
    else $display("FAIL exp03: %0d errors", errors);
    $finish;
  end
endmodule
