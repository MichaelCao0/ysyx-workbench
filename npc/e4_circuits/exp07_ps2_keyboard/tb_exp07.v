`timescale 1ns/1ps
module tb_exp07;
  reg clk = 0;
  always #5 clk = ~clk;
  reg rst = 1;
  reg ps2_clk = 1;
  reg ps2_data = 1;
  wire [7:0] scancode, ascii_code, press_count;
  wire key_down;
  wire [31:0] digit_nibbles;
  wire [7:0] blank;
  wire [55:0] segs;
  integer errors;
  integer bi;
  reg [10:0] frame;
  reg [6:0] exp_seg;

  keyboard_display dut(.clk(clk), .rst(rst), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
    .scancode(scancode), .ascii_code(ascii_code), .press_count(press_count),
    .key_down(key_down), .digit_nibbles(digit_nibbles), .blank(blank), .segs(segs));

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

  task send_byte;
    input [7:0] b;
    begin
      frame[0] = 1'b0;
      frame[8:1] = b;
      frame[9] = ~^b;
      frame[10] = 1'b1;
      for (bi=0; bi<11; bi=bi+1) begin
        ps2_data = frame[bi];
        #30; ps2_clk = 1'b0;
        #30; ps2_clk = 1'b1;
      end
      ps2_data = 1'b1;
    end
  endtask

  task wait_rx;
    begin
      repeat (8) @(posedge clk);
      #1;
    end
  endtask

  initial begin
    errors = 0;
    // Synchronous reset; PS/2 lines idle high.
    repeat (2) @(posedge clk); #1;
    if (key_down !== 1'b0 || press_count !== 8'h00 || scancode !== 8'h00)
      errors = errors + 1;
    if (blank !== 8'b00111111) errors = errors + 1;
    rst = 1'b0;
    repeat (2) @(posedge clk);

    // Press A (Set-1 make 1C): count=1, key down, ASCII 'a'.
    send_byte(8'h1C); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h01) errors = errors + 1;
    if (scancode !== 8'h1C || ascii_code !== 8'h61) errors = errors + 1;
    if (blank[3:0] !== 4'h0) errors = errors + 1;
    if (blank[7:4] !== 4'b0011) errors = errors + 1;
    if (digit_nibbles[3:0] !== 4'hC || digit_nibbles[7:4] !== 4'h1) errors = errors + 1;
    if (digit_nibbles[11:8] !== 4'h1 || digit_nibbles[15:12] !== 4'h6) errors = errors + 1;
    if (digit_nibbles[27:24] !== 4'h1 || digit_nibbles[31:28] !== 4'h0) errors = errors + 1;
    if (segs[6:0] !== 7'h39) errors = errors + 1;
    if (segs[7*2 +: 7] !== 7'h06) errors = errors + 1;

    // Typematic repeat make while held must not increase count.
    send_byte(8'h1C); wait_rx();
    if (press_count !== 8'h01 || key_down !== 1'b1) errors = errors + 1;

    // Break sequence F0 then the same make code: release, low four digits off.
    send_byte(8'hF0); wait_rx();
    if (key_down !== 1'b1) errors = errors + 1;
    send_byte(8'h1C); wait_rx();
    if (key_down !== 1'b0 || press_count !== 8'h01) errors = errors + 1;
    if (blank[3:0] !== 4'hF) errors = errors + 1;
    if (segs[6:0] !== 7'h00) errors = errors + 1;

    // Press H (Set-2 33): count=2, ASCII 'h'. Then release.
    send_byte(8'h33); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h02) errors = errors + 1;
    if (scancode !== 8'h33 || ascii_code !== 8'h68) errors = errors + 1;
    send_byte(8'hF0); wait_rx(); send_byte(8'h33); wait_rx();
    if (key_down !== 1'b0 || press_count !== 8'h02) errors = errors + 1;

    // Press number 1 (Set-2 16): count=3, ASCII '1'. Then release.
    send_byte(8'h16); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h03) errors = errors + 1;
    if (scancode !== 8'h16 || ascii_code !== 8'h31) errors = errors + 1;
    send_byte(8'hF0); wait_rx(); send_byte(8'h16); wait_rx();
    if (key_down !== 1'b0 || press_count !== 8'h03) errors = errors + 1;

    // Space (Set-2 29): count=4, ASCII 0x20.
    send_byte(8'h29); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h04 || ascii_code !== 8'h20) errors = errors + 1;
    send_byte(8'hF0); wait_rx(); send_byte(8'h29); wait_rx();
    if (key_down !== 1'b0 || press_count !== 8'h04) errors = errors + 1;

    // Left Shift (12) + A (1C) -> uppercase 'A' (0x41), count=5.
    send_byte(8'h12); wait_rx();
    send_byte(8'h1C); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h05 || ascii_code !== 8'h41) errors = errors + 1;
    send_byte(8'hF0); wait_rx(); send_byte(8'h1C); wait_rx();
    if (key_down !== 1'b0) errors = errors + 1;
    send_byte(8'hF0); wait_rx(); send_byte(8'h12); wait_rx();

    // CapsLock (58) toggle -> count=6, then H (33) -> uppercase 'H' (0x48), count=7.
    send_byte(8'h58); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h06) errors = errors + 1;
    send_byte(8'hF0); wait_rx(); send_byte(8'h58); wait_rx();
    send_byte(8'h33); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h07 || ascii_code !== 8'h48) errors = errors + 1;
    send_byte(8'hF0); wait_rx(); send_byte(8'h33); wait_rx();

    // Extended E0 prefix (E0 75 Up arrow) -> scancode=75, ascii=00, count=8.
    send_byte(8'hE0); wait_rx(); send_byte(8'h75); wait_rx();
    if (key_down !== 1'b1 || press_count !== 8'h08 || scancode !== 8'h75 || ascii_code !== 8'h00) errors = errors + 1;
    send_byte(8'hE0); wait_rx(); send_byte(8'hF0); wait_rx(); send_byte(8'h75); wait_rx();
    if (key_down !== 1'b0) errors = errors + 1;

    if (errors == 0) $display("PASS exp07: PS/2 RX, ASCII ROM, Shift/CapsLock/E0, count and blank-on-release");
    else $display("FAIL exp07: %0d errors", errors);
    $finish;
  end
endmodule
