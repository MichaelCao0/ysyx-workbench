// PS/2 keyboard display for exp7 (Set-2): supports Shift, CapsLock, Ctrl, E0 prefix.
// digit_nibbles: [3:0]=scancode low, [7:4]=scancode high, [11:8]=ASCII low,
// [15:12]=ASCII high, [19:16]=modifier flags {e0,ctrl,caps,shift}, [23:20]=0,
// [27:24]=count low, [31:28]=count high.
// blank[3:0]=1 while key is not down (low four 7-seg digits off); digits 5:4 always blank.
module keyboard_display(
  input        clk,
  input        rst,
  input        ps2_clk,
  input        ps2_data,
  output reg [7:0] scancode,
  output reg [7:0] ascii_code,
  output reg [7:0] press_count,
  output reg       key_down,
  output [31:0] digit_nibbles,
  output [7:0]  blank,
  output [55:0] segs
);
  wire [7:0] rx_data;
  wire rx_valid, rx_parity_error, rx_frame_error;
  wire [7:0] rom_ascii;
  reg break_pending;
  reg e0_pending;
  reg shift_l, shift_r, ctrl_held, caps_lock;

  ps2_byte_rx rx(.clk(clk), .rst(rst), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
                 .data(rx_data), .valid(rx_valid), .parity_error(rx_parity_error), .frame_error(rx_frame_error));
  scancode_ascii_rom rom(.code(rx_data), .ascii(rom_ascii));

  wire shift_active = shift_l | shift_r;
  wire upper_case   = shift_active ^ caps_lock;
  wire is_lower     = (rom_ascii >= 8'h61) && (rom_ascii <= 8'h7A);
  wire [7:0] eff_ascii = (is_lower && upper_case) ? (rom_ascii - 8'h20) : rom_ascii;

  always @(posedge clk) begin
    if (rst) begin
      break_pending <= 1'b0;
      e0_pending    <= 1'b0;
      shift_l       <= 1'b0;
      shift_r       <= 1'b0;
      ctrl_held     <= 1'b0;
      caps_lock     <= 1'b0;
      key_down      <= 1'b0;
      scancode      <= 8'h00;
      ascii_code    <= 8'h00;
      press_count   <= 8'h00;
    end else if (rx_valid) begin
      if (rx_data == 8'hE0) begin
        e0_pending <= 1'b1;
      end else if (rx_data == 8'hF0) begin
        break_pending <= 1'b1;
      end else if (break_pending) begin
        break_pending <= 1'b0;
        e0_pending    <= 1'b0;
        if (rx_data == 8'h12)      shift_l   <= 1'b0;
        else if (rx_data == 8'h59) shift_r   <= 1'b0;
        else if (rx_data == 8'h14) ctrl_held <= 1'b0;
        if (rx_data == scancode || (rx_data != 8'h12 && rx_data != 8'h59 && rx_data != 8'h14)) begin
          key_down <= 1'b0;
        end
      end else begin
        if (rx_data == 8'h12) begin
          shift_l <= 1'b1;
        end else if (rx_data == 8'h59) begin
          shift_r <= 1'b1;
        end else if (rx_data == 8'h14) begin
          ctrl_held <= 1'b1;
        end else if (rx_data == 8'h58 && !key_down) begin
          caps_lock <= ~caps_lock;
          key_down  <= 1'b1;
          scancode  <= rx_data;
          ascii_code <= 8'h00;
          if (press_count != 8'hFF) press_count <= press_count + 8'd1;
        end else if (!key_down) begin
          key_down <= 1'b1;
          scancode <= rx_data;
          ascii_code <= e0_pending ? 8'h00 : eff_ascii;
          if (press_count != 8'hFF) press_count <= press_count + 8'd1;
        end
        e0_pending <= 1'b0;
      end
    end
  end

  assign digit_nibbles = {press_count[7:4], press_count[3:0], 4'h0, 4'h0,
                          ascii_code[7:4], ascii_code[3:0], scancode[7:4], scancode[3:0]};
  assign blank = {2'b00, 2'b11, {4{~key_down}}};
  seg_display8 disp(.digits(digit_nibbles), .blank(blank), .segs(segs));
endmodule
