`ifdef YSYXSOC_DPI_TRAP
import "DPI-C" function void ysyx_trap(input int code, input int pc);
`endif
// E7: minirv multi-cycle core with SimpleBus (valid/ready) instruction and data interfaces
module minirv_bus #(
  parameter [31:0] RESET_PC = 32'h00000000,
  parameter [31:0] MARCHID = 32'h6d696368
) (
  input clock,
  input reset,
  output io_ifu_reqValid,
  output [31:0] io_ifu_addr,
  input io_ifu_respValid,
  input [31:0] io_ifu_rdata,
  output io_lsu_reqValid,
  output [31:0] io_lsu_addr,
  output [1:0] io_lsu_size,
  output io_lsu_wen,
  output [31:0] io_lsu_wdata,
  output [3:0] io_lsu_wmask,
  input io_lsu_respValid,
  input [31:0] io_lsu_rdata,
  output [31:0] dbg_pc,
  output [511:0] dbg_gprs,
  output dbg_retire,
  output dbg_halted,
  output [31:0] dbg_inst
);
  localparam [2:0] ST_IDLE = 3'd0;
  localparam [2:0] ST_WAIT_IFU = 3'd1;
  localparam [2:0] ST_EXEC = 3'd2;
  localparam [2:0] ST_WAIT_LSU = 3'd3;
  localparam [2:0] ST_HALTED = 3'd4;

  reg [31:0] pc_r;
  reg [31:0] gpr [1:15];
  reg [31:0] inst_r;
  reg [2:0] state_r;
  reg retire_r;
  reg halted_r;
  reg [63:0] mcycle_r;
  integer i;

  wire [6:0] opcode = inst_r[6:0];
  wire [2:0] funct3 = inst_r[14:12];
  wire [6:0] funct7 = inst_r[31:25];
  wire [4:0] rd = inst_r[11:7];
  wire [4:0] rs1 = inst_r[19:15];
  wire [4:0] rs2 = inst_r[24:20];
  wire [31:0] rs1_val = (rs1 == 5'd0 || rs1[4]) ? 32'd0 : gpr[rs1[3:0]];
  wire [31:0] rs2_val = (rs2 == 5'd0 || rs2[4]) ? 32'd0 : gpr[rs2[3:0]];
  wire [31:0] imm_i = {{20{inst_r[31]}}, inst_r[31:20]};
  wire [31:0] imm_s = {{20{inst_r[31]}}, inst_r[31:25], inst_r[11:7]};
  wire [31:0] imm_u = {inst_r[31:12], 12'd0};

  wire is_add = (opcode == 7'b0110011) && (funct3 == 3'b000) && (funct7 == 7'b0000000);
  wire is_addi = (opcode == 7'b0010011) && (funct3 == 3'b000);
  wire is_lui = (opcode == 7'b0110111);
  wire is_lw = (opcode == 7'b0000011) && (funct3 == 3'b010);
  wire is_lbu = (opcode == 7'b0000011) && (funct3 == 3'b100);
  wire is_sw = (opcode == 7'b0100011) && (funct3 == 3'b010);
  wire is_sb = (opcode == 7'b0100011) && (funct3 == 3'b000);
  wire is_jalr = (opcode == 7'b1100111) && (funct3 == 3'b000);
  wire is_ebreak = (inst_r == 32'h00100073);
  wire is_csrrs = (opcode == 7'b1110011) && (funct3 == 3'b010);
  wire [11:0] csr_addr = inst_r[31:20];
  reg [31:0] csr_rdata;

  always @(*) begin
    case (csr_addr)
      12'hF11: csr_rdata = 32'h79737978;  // mvendorid = ASCII "ysyx"
      12'hF12: csr_rdata = MARCHID;       // marchid derived from user name
      12'hB00: csr_rdata = mcycle_r[31:0];
      12'hB80: csr_rdata = mcycle_r[63:32];
      default: csr_rdata = 32'd0;
    endcase
  end
  wire is_load = is_lw || is_lbu;
  wire is_store = is_sw || is_sb;
  wire is_mem = is_load || is_store;
  wire is_valid_inst = is_add || is_addi || is_lui || is_mem || is_jalr || is_ebreak || is_csrrs;

  wire [31:0] mem_addr = is_store ? (rs1_val + imm_s) : (rs1_val + imm_i);
  wire [1:0] byte_off = mem_addr[1:0];
  wire [4:0] byte_shift = {byte_off, 3'b000};

  assign io_ifu_reqValid = (state_r == ST_IDLE) && !reset;
  assign io_ifu_addr = pc_r;
  assign io_lsu_reqValid = (state_r == ST_EXEC) && is_mem && !reset;
  assign io_lsu_addr = mem_addr;
  assign io_lsu_size = (is_lw || is_sw) ? 2'b10 : 2'b00;
  assign io_lsu_wen = is_store;
  assign io_lsu_wdata = is_sw ? rs2_val : (is_sb ? (rs2_val << byte_shift) : 32'd0);
  assign io_lsu_wmask = is_sw ? 4'hf : (is_sb ? (4'b0001 << byte_off) : 4'b0000);

  assign dbg_pc = pc_r;
  assign dbg_gprs = {gpr[15], gpr[14], gpr[13], gpr[12], gpr[11], gpr[10], gpr[9], gpr[8],
                     gpr[7], gpr[6], gpr[5], gpr[4], gpr[3], gpr[2], gpr[1], 32'd0};
  assign dbg_retire = retire_r;
  assign dbg_halted = halted_r;
  assign dbg_inst = inst_r;

  reg [31:0] wb_data;
  reg [31:0] next_pc;
  reg regwrite;

  always @(*) begin
    wb_data = 32'd0;
    next_pc = pc_r + 32'd4;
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
    end else if (is_jalr) begin
      wb_data = pc_r + 32'd4;
      next_pc = (rs1_val + imm_i) & 32'hfffffffe;
      regwrite = 1'b1;
    end else if (is_csrrs) begin
      wb_data = csr_rdata;
      regwrite = 1'b1;
    end
  end

  always @(posedge clock) begin
    if (reset) begin
      pc_r <= RESET_PC;
      for (i = 1; i < 16; i = i + 1) gpr[i] <= 32'd0;
      inst_r <= 32'd0;
      state_r <= ST_IDLE;
      retire_r <= 1'b0;
      halted_r <= 1'b0;
      mcycle_r <= 64'd0;
    end else begin
      retire_r <= 1'b0;
      mcycle_r <= mcycle_r + 64'd1;
      case (state_r)
        ST_IDLE: state_r <= ST_WAIT_IFU;
        ST_WAIT_IFU: begin
          if (io_ifu_respValid) begin
            inst_r <= io_ifu_rdata;
            state_r <= ST_EXEC;
          end
        end
        ST_EXEC: begin
          if (!is_valid_inst) begin
            halted_r <= 1'b1;
            gpr[10] <= 32'hdead0bad;
`ifdef YSYXSOC_DPI_TRAP
            ysyx_trap(32'hdead0bad, pc_r);
`endif
            retire_r <= 1'b1;
            state_r <= ST_HALTED;
          end else if (is_mem) begin
            state_r <= ST_WAIT_LSU;
          end else if (is_ebreak) begin
            halted_r <= 1'b1;
`ifdef YSYXSOC_DPI_TRAP
            ysyx_trap(gpr[10], pc_r);
`endif
            retire_r <= 1'b1;
            state_r <= ST_HALTED;
          end else begin
            if (regwrite && (rd != 5'd0) && !rd[4]) gpr[rd[3:0]] <= wb_data;
            pc_r <= next_pc;
            retire_r <= 1'b1;
            state_r <= ST_IDLE;
          end
        end
        ST_WAIT_LSU: begin
          if (io_lsu_respValid) begin
            if (is_lw) begin
              if ((rd != 5'd0) && !rd[4]) gpr[rd[3:0]] <= io_lsu_rdata;
            end else if (is_lbu) begin
              if ((rd != 5'd0) && !rd[4]) gpr[rd[3:0]] <= (io_lsu_rdata >> byte_shift) & 32'h000000ff;
            end
            pc_r <= pc_r + 32'd4;
            retire_r <= 1'b1;
            state_r <= ST_IDLE;
          end
        end
        ST_HALTED: ;
        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule
