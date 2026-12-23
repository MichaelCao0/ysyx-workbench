// Simple PS/2 device-to-host byte receiver: start + 8 data bits (LSB first) + odd parity + stop.
// ps2_clk/ps2_data are asynchronous inputs and are synchronized to clk with two flops.
module ps2_byte_rx(
  input        clk,
  input        rst,
  input        ps2_clk,
  input        ps2_data,
  output reg [7:0] data,
  output reg       valid,
  output reg       parity_error,
  output reg       frame_error
);
  reg [1:0] c_sync, d_sync;
  reg c_prev;
  reg active;
  reg [3:0] bitcnt;
  reg [7:0] shift;
  reg parity_bit;
  wire falling = c_prev && !c_sync[1];

  always @(posedge clk) begin
    if (rst) begin
      c_sync <= 2'b00; d_sync <= 2'b00; c_prev <= 1'b0;
      active <= 1'b0; bitcnt <= 4'd0; shift <= 8'h00; parity_bit <= 1'b0;
      data <= 8'h00; valid <= 1'b0; parity_error <= 1'b0; frame_error <= 1'b0;
    end else begin
      c_sync <= {c_sync[0], ps2_clk};
      d_sync <= {d_sync[0], ps2_data};
      c_prev <= c_sync[1];
      valid <= 1'b0; parity_error <= 1'b0; frame_error <= 1'b0;
      if (falling) begin
        if (!active) begin
          if (d_sync[1] == 1'b0) begin
            active <= 1'b1; bitcnt <= 4'd1; shift <= 8'h00;
          end
        end else begin
          case (bitcnt)
            4'd1,4'd2,4'd3,4'd4,4'd5,4'd6,4'd7,4'd8: begin
              shift <= {d_sync[1], shift[7:1]};
              bitcnt <= bitcnt + 4'd1;
            end
            4'd9: begin
              parity_bit <= d_sync[1];
              bitcnt <= 4'd10;
            end
            4'd10: begin
              active <= 1'b0; bitcnt <= 4'd0;
              if (d_sync[1] != 1'b1) frame_error <= 1'b1;
              else if (((^shift) ^ parity_bit) != 1'b1) parity_error <= 1'b1;
              else begin data <= shift; valid <= 1'b1; end
            end
            default: begin active <= 1'b0; bitcnt <= 4'd0; end
          endcase
        end
      end
    end
  end
endmodule
