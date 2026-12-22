// E5: minirv RV32E-subset single-cycle core
// Instructions: add, addi, lui, lw, lbu, sw, sb, jalr, ebreak
module minirv #(
  parameter [31:0] RESET_PC = 32'h00000000
) (
  input  clk,
  input  rst,
  output [31:0] dbg_pc,
  output [511:0] dbg_gprs
);
  import "DPI-C" function int pmem_read(input int raddr);
  import "DPI-C" function void pmem_write(input int waddr, input int wdata, input byte wmask);
  import "DPI-C" function void ebreak();

  reg [31:0] pc;
  reg [31:0] gpr [0:15];
  integer i;

  wire [31:0] inst = pmem_read(pc);
  wire [6:0] opcode = inst[6:0];
  wire [2:0] funct3 = inst[14:12];
  wire [6:0] funct7 = inst[31:25];
  wire [4:0] rd = inst[11:7];
  wire [4:0] rs1 = inst[19:15];
  wire [4:0] rs2 = inst[24:20];

  wire [31:0] rs1_val = rs1[4] ? 32'd0 : gpr[rs1[3:0]];
  wire [31:0] rs2_val = rs2[4] ? 32'd0 : gpr[rs2[3:0]];

  wire [31:0] imm_i = {{20{inst[31]}}, inst[31:20]};
  wire [31:0] imm_s = {{20{inst[31]}}, inst[31:25], inst[11:7]};
  wire [31:0] imm_u = {inst[31:12], 12'd0};

  wire [31:0] load_addr = rs1_val + imm_i;
  wire [31:0] store_addr = rs1_val + imm_s;
  wire [31:0] load_word = pmem_read(load_addr);
  wire [1:0] byte_off = load_addr[1:0];
  wire [4:0] byte_shift = {byte_off, 3'b000};
  wire [1:0] store_byte_off = store_addr[1:0];
  wire [4:0] store_byte_shift = {store_byte_off, 3'b000};

  wire is_add = (opcode == 7'b0110011) && (funct3 == 3'b000) && (funct7 == 7'b0000000);
  wire is_addi = (opcode == 7'b0010011) && (funct3 == 3'b000);
  wire is_lui = (opcode == 7'b0110111);
  wire is_lw = (opcode == 7'b0000011) && (funct3 == 3'b010);
  wire is_lbu = (opcode == 7'b0000011) && (funct3 == 3'b100);
  wire is_sw = (opcode == 7'b0100011) && (funct3 == 3'b010);
  wire is_sb = (opcode == 7'b0100011) && (funct3 == 3'b000);
  wire is_jalr = (opcode == 7'b1100111) && (funct3 == 3'b000);
  wire is_ebreak = (inst == 32'h00100073);

  reg [31:0] wb_data;
  reg [31:0] next_pc;
  reg regwrite;

  always @(*) begin
    wb_data = 32'd0;
    next_pc = pc + 32'd4;
    regwrite = 1'b0;
    if (is_add) begin
      wb_data = rs1_val + rs2_val;
      regwrite = 1'b1;
    end else if (is_addi) begin
      wb_data = rs1_val + imm_i;
      regwrite = 1'b1;
    end else if (is_lui) begin
      wb_data = imm_u;
      regwrite = 1'b1;
    end else if (is_lw) begin
      wb_data = load_word;
      regwrite = 1'b1;
    end else if (is_lbu) begin
      wb_data = (load_word >> byte_shift) & 32'h000000ff;
      regwrite = 1'b1;
    end else if (is_jalr) begin
      wb_data = pc + 32'd4;
      next_pc = (rs1_val + imm_i) & 32'hfffffffe;
      regwrite = 1'b1;
    end else if (is_ebreak) begin
      next_pc = pc;
    end
  end

  always @(posedge clk) begin
    if (rst) begin
      pc <= RESET_PC;
      for (i = 0; i < 16; i = i + 1) gpr[i] <= 32'd0;
    end else begin
      pc <= next_pc;
      if (regwrite && (rd != 5'd0) && !rd[4]) gpr[rd[3:0]] <= wb_data;
      if (is_sw) pmem_write(store_addr, rs2_val, 8'h0f);
      if (is_sb) pmem_write(store_addr, rs2_val << store_byte_shift, 8'h01 << store_byte_off);
      if (is_ebreak) ebreak();
    end
  end

  assign dbg_pc = pc;
  assign dbg_gprs = {gpr[15], gpr[14], gpr[13], gpr[12], gpr[11], gpr[10], gpr[9], gpr[8],
                     gpr[7], gpr[6], gpr[5], gpr[4], gpr[3], gpr[2], gpr[1], gpr[0]};
endmodule
