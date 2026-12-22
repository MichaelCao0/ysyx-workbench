// E4: tiny sISA CPU (add, io, li, bner0), computing 1+2+...+10 and writing 0x37 to LED
module scpu (
  input  clk,
  input  rst,
  input  [7:0] sw,
  output reg [7:0] led,
  output [7:0] dbg_pc,
  output [7:0] dbg_r0,
  output [7:0] dbg_r1,
  output [7:0] dbg_r2,
  output [7:0] dbg_r3
);
  reg [7:0] pc;
  reg [7:0] gpr [0:3];

  function [7:0] program_rom(input [7:0] addr);
    case (addr)
      8'd0:  program_rom = 8'h86;  // li   r0, 8   (s=1, imm=2)
      8'd1:  program_rom = 8'hb3;  // li   r3, 3
      8'd2:  program_rom = 8'h03;  // add  r0, r0, r3  -> r0 = 11
      8'd3:  program_rom = 8'hb1;  // li   r3, 1
      8'd4:  program_rom = 8'h90;  // li   r1, 0  (sum)
      8'd5:  program_rom = 8'ha1;  // li   r2, 1  (i)
      8'd6:  program_rom = 8'h16;  // add  r1, r1, r2
      8'd7:  program_rom = 8'h2b;  // add  r2, r2, r3
      8'd8:  program_rom = 8'hfa;  // bner0 -2, r2  -> loop to 6 while r0 != r2
      8'd9:  program_rom = 8'h58;  // io   out, dev 0, r1  -> LED = sum
      8'd10: program_rom = 8'hc1;  // bner0 0, r1 -> halt here while r0 != r1
      default: program_rom = 8'hc1;
    endcase
  endfunction

  wire [7:0] inst = program_rom(pc);
  wire [1:0] opcode = inst[7:6];
  wire [1:0] rd = inst[5:4];
  wire [1:0] rs1 = inst[3:2];
  wire [1:0] rs2 = inst[1:0];
  wire [3:0] branch_offset = inst[5:2];
  wire [1:0] li_s = inst[3:2];
  wire [1:0] li_imm = inst[1:0];

  wire [7:0] rs1_val = gpr[rs1];
  wire [7:0] rs2_val = gpr[rs2];
  wire [7:0] li_value = {6'd0, li_imm} << {li_s, 1'b0};
  wire [7:0] branch_disp = {{4{branch_offset[3]}}, branch_offset};
  wire [7:0] branch_target = pc + branch_disp;
  wire branch_taken = (gpr[0] != rs2_val);
  wire [7:0] next_pc = (opcode == 2'b11 && branch_taken) ? branch_target : (pc + 8'd1);
  wire io_write = (opcode == 2'b01) && inst[3];
  wire led_we = io_write && (inst[2:0] == 3'b000);

  assign dbg_pc = pc;
  assign dbg_r0 = gpr[0];
  assign dbg_r1 = gpr[1];
  assign dbg_r2 = gpr[2];
  assign dbg_r3 = gpr[3];

  always @(posedge clk) begin
    if (rst) begin
      pc <= 8'd0;
      gpr[0] <= 8'd0;
      gpr[1] <= 8'd0;
      gpr[2] <= 8'd0;
      gpr[3] <= 8'd0;
      led <= 8'd0;
    end else begin
      pc <= next_pc;
      if (led_we) led <= gpr[rd];
      case (opcode)
        2'b00: gpr[rd] <= rs1_val + rs2_val;
        2'b01: if (!inst[3]) gpr[rd] <= sw;
        2'b10: gpr[rd] <= li_value;
        default: ;
      endcase
    end
  end
endmodule
