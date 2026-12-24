// Stage D: full RV32E + Zicsr multi-cycle core with SimpleBus IFU & LSU
module rv32e_core #(
  parameter [31:0] RESET_PC = 32'h80000000,
  parameter [31:0] MARCHID  = 32'h6d696368
) (
  input         clock,
  input         reset,
  output        io_ifu_reqValid,
  output [31:0] io_ifu_addr,
  input         io_ifu_respValid,
  input  [31:0] io_ifu_rdata,
  output        io_lsu_reqValid,
  output [31:0] io_lsu_addr,
  output [1:0]  io_lsu_size,
  output        io_lsu_wen,
  output [31:0] io_lsu_wdata,
  output [3:0]  io_lsu_wmask,
  input         io_lsu_respValid,
  input  [31:0] io_lsu_rdata,
  output [31:0] dbg_pc,
  output [31:0] dbg_retire_pc,
  output [511:0] dbg_gprs,
  output        dbg_retire,
  output        dbg_halted,
  output [31:0] dbg_inst
);
  localparam [2:0] ST_IDLE     = 3'd0;
  localparam [2:0] ST_WAIT_IFU = 3'd1;
  localparam [2:0] ST_EXEC     = 3'd2;
  localparam [2:0] ST_WAIT_LSU = 3'd3;
  localparam [2:0] ST_HALTED   = 3'd4;

  reg [31:0] pc_r;
  reg [31:0] retire_pc_r;
  reg [31:0] gpr [1:15];
  reg [31:0] inst_r;
  reg [2:0]  state_r;
  reg        retire_r;
  reg        halted_r;
  reg [63:0] mcycle_r;

  // CSR registers
  reg [31:0] csr_mstatus;
  reg [31:0] csr_mie;
  reg [31:0] csr_mtvec;
  reg [31:0] csr_mscratch;
  reg [31:0] csr_mepc;
  reg [31:0] csr_mcause;
  reg [31:0] csr_mip;

  integer i;

  // Instruction fields
  wire [6:0]  opcode = inst_r[6:0];
  wire [2:0]  funct3 = inst_r[14:12];
  wire [6:0]  funct7 = inst_r[31:25];
  wire [4:0]  rd     = inst_r[11:7];
  wire [4:0]  rs1    = inst_r[19:15];
  wire [4:0]  rs2    = inst_r[24:20];
  wire [4:0]  shamt  = inst_r[24:20];
  wire [11:0] csr_addr = inst_r[31:20];

  wire [31:0] rs1_val = (rs1 == 5'd0 || rs1[4]) ? 32'd0 : gpr[rs1[3:0]];
  wire [31:0] rs2_val = (rs2 == 5'd0 || rs2[4]) ? 32'd0 : gpr[rs2[3:0]];
  wire [31:0] zimm    = {27'd0, rs1};

  // Immediates
  wire [31:0] imm_i = {{20{inst_r[31]}}, inst_r[31:20]};
  wire [31:0] imm_s = {{20{inst_r[31]}}, inst_r[31:25], inst_r[11:7]};
  wire [31:0] imm_b = {{19{inst_r[31]}}, inst_r[31], inst_r[7], inst_r[30:25], inst_r[11:8], 1'b0};
  wire [31:0] imm_u = {inst_r[31:12], 12'd0};
  wire [31:0] imm_j = {{11{inst_r[31]}}, inst_r[31], inst_r[19:12], inst_r[20], inst_r[30:21], 1'b0};

  // Decode: U-type
  wire is_lui   = (opcode == 7'b0110111);
  wire is_auipc = (opcode == 7'b0010111);

  // Decode: J / JALR
  wire is_jal  = (opcode == 7'b1101111);
  wire is_jalr = (opcode == 7'b1100111) && (funct3 == 3'b000);

  // Decode: B-type
  wire is_beq  = (opcode == 7'b1100011) && (funct3 == 3'b000);
  wire is_bne  = (opcode == 7'b1100011) && (funct3 == 3'b001);
  wire is_blt  = (opcode == 7'b1100011) && (funct3 == 3'b100);
  wire is_bge  = (opcode == 7'b1100011) && (funct3 == 3'b101);
  wire is_bltu = (opcode == 7'b1100011) && (funct3 == 3'b110);
  wire is_bgeu = (opcode == 7'b1100011) && (funct3 == 3'b111);
  wire is_branch = is_beq || is_bne || is_blt || is_bge || is_bltu || is_bgeu;

  wire branch_taken =
    (is_beq  && (rs1_val == rs2_val)) ||
    (is_bne  && (rs1_val != rs2_val)) ||
    (is_blt  && ($signed(rs1_val) <  $signed(rs2_val))) ||
    (is_bge  && ($signed(rs1_val) >= $signed(rs2_val))) ||
    (is_bltu && (rs1_val <  rs2_val)) ||
    (is_bgeu && (rs1_val >= rs2_val));

  // Decode: Loads
  wire is_lb  = (opcode == 7'b0000011) && (funct3 == 3'b000);
  wire is_lh  = (opcode == 7'b0000011) && (funct3 == 3'b001);
  wire is_lw  = (opcode == 7'b0000011) && (funct3 == 3'b010);
  wire is_lbu = (opcode == 7'b0000011) && (funct3 == 3'b100);
  wire is_lhu = (opcode == 7'b0000011) && (funct3 == 3'b101);
  wire is_load = is_lb || is_lh || is_lw || is_lbu || is_lhu;

  // Decode: Stores
  wire is_sb = (opcode == 7'b0100011) && (funct3 == 3'b000);
  wire is_sh = (opcode == 7'b0100011) && (funct3 == 3'b001);
  wire is_sw = (opcode == 7'b0100011) && (funct3 == 3'b010);
  wire is_store = is_sb || is_sh || is_sw;
  wire is_mem   = is_load || is_store;

  // Decode: ALU-imm
  wire is_addi  = (opcode == 7'b0010011) && (funct3 == 3'b000);
  wire is_slti  = (opcode == 7'b0010011) && (funct3 == 3'b010);
  wire is_sltiu = (opcode == 7'b0010011) && (funct3 == 3'b011);
  wire is_xori  = (opcode == 7'b0010011) && (funct3 == 3'b100);
  wire is_ori   = (opcode == 7'b0010011) && (funct3 == 3'b110);
  wire is_andi  = (opcode == 7'b0010011) && (funct3 == 3'b111);
  wire is_slli  = (opcode == 7'b0010011) && (funct3 == 3'b001) && (funct7 == 7'b0000000);
  wire is_srli  = (opcode == 7'b0010011) && (funct3 == 3'b101) && (funct7 == 7'b0000000);
  wire is_srai  = (opcode == 7'b0010011) && (funct3 == 3'b101) && (funct7 == 7'b0100000);
  wire is_alu_imm = is_addi || is_slti || is_sltiu || is_xori || is_ori || is_andi ||
                    is_slli || is_srli || is_srai;

  // Decode: ALU-reg
  wire is_add  = (opcode == 7'b0110011) && (funct3 == 3'b000) && (funct7 == 7'b0000000);
  wire is_sub  = (opcode == 7'b0110011) && (funct3 == 3'b000) && (funct7 == 7'b0100000);
  wire is_sll  = (opcode == 7'b0110011) && (funct3 == 3'b001) && (funct7 == 7'b0000000);
  wire is_slt  = (opcode == 7'b0110011) && (funct3 == 3'b010) && (funct7 == 7'b0000000);
  wire is_sltu = (opcode == 7'b0110011) && (funct3 == 3'b011) && (funct7 == 7'b0000000);
  wire is_xor  = (opcode == 7'b0110011) && (funct3 == 3'b100) && (funct7 == 7'b0000000);
  wire is_srl  = (opcode == 7'b0110011) && (funct3 == 3'b101) && (funct7 == 7'b0000000);
  wire is_sra  = (opcode == 7'b0110011) && (funct3 == 3'b101) && (funct7 == 7'b0100000);
  wire is_or   = (opcode == 7'b0110011) && (funct3 == 3'b110) && (funct7 == 7'b0000000);
  wire is_and  = (opcode == 7'b0110011) && (funct3 == 3'b111) && (funct7 == 7'b0000000);
  wire is_alu_reg = is_add || is_sub || is_sll || is_slt || is_sltu ||
                    is_xor || is_srl || is_sra || is_or  || is_and;

  // Decode: Fence
  wire is_fence   = (opcode == 7'b0001111) && (funct3 == 3'b000);
  wire is_fence_i = (opcode == 7'b0001111) && (funct3 == 3'b001);

  // Decode: System & Zicsr
  wire is_ecall  = (inst_r == 32'h00000073);
  wire is_ebreak = (inst_r == 32'h00100073);
  wire is_mret   = (inst_r == 32'h30200073);
  wire is_csrrw  = (opcode == 7'b1110011) && (funct3 == 3'b001);
  wire is_csrrs  = (opcode == 7'b1110011) && (funct3 == 3'b010);
  wire is_csrrc  = (opcode == 7'b1110011) && (funct3 == 3'b011);
  wire is_csrrwi = (opcode == 7'b1110011) && (funct3 == 3'b101);
  wire is_csrrsi = (opcode == 7'b1110011) && (funct3 == 3'b110);
  wire is_csrrci = (opcode == 7'b1110011) && (funct3 == 3'b111);
  wire is_csr = is_csrrw || is_csrrs || is_csrrc || is_csrrwi || is_csrrsi || is_csrrci;

  wire is_valid_inst = is_lui || is_auipc || is_jal || is_jalr || is_branch ||
                       is_mem || is_alu_imm || is_alu_reg ||
                       is_fence || is_fence_i || is_ecall || is_ebreak || is_mret || is_csr;

  // CSR read & write value
  reg [31:0] csr_rdata;
  always @(*) begin
    case (csr_addr)
      12'h300: csr_rdata = csr_mstatus;
      12'h304: csr_rdata = csr_mie;
      12'h305: csr_rdata = csr_mtvec;
      12'h340: csr_rdata = csr_mscratch;
      12'h341: csr_rdata = csr_mepc;
      12'h342: csr_rdata = csr_mcause;
      12'h344: csr_rdata = csr_mip;
      12'hB00: csr_rdata = mcycle_r[31:0];
      12'hB80: csr_rdata = mcycle_r[63:32];
      12'hF11: csr_rdata = 32'h79737978;  // mvendorid = "ysyx"
      12'hF12: csr_rdata = MARCHID;
      default: csr_rdata = 32'd0;
    endcase
  end

  wire csr_wen = is_csrrw || is_csrrwi ||
                 ((is_csrrs || is_csrrc || is_csrrsi || is_csrrci) && (rs1 != 5'd0));
  reg [31:0] csr_wdata;
  always @(*) begin
    case (funct3)
      3'b001:  csr_wdata = rs1_val;
      3'b010:  csr_wdata = csr_rdata | rs1_val;
      3'b011:  csr_wdata = csr_rdata & ~rs1_val;
      3'b101:  csr_wdata = zimm;
      3'b110:  csr_wdata = csr_rdata | zimm;
      3'b111:  csr_wdata = csr_rdata & ~zimm;
      default: csr_wdata = csr_rdata;
    endcase
  end

  // SimpleBus IFU & LSU outputs
  wire [31:0] mem_addr = is_store ? (rs1_val + imm_s) : (rs1_val + imm_i);

  assign io_ifu_reqValid = (state_r == ST_IDLE) && !reset;
  assign io_ifu_addr     = pc_r;

  assign io_lsu_reqValid = (state_r == ST_EXEC) && is_mem && !reset;
  assign io_lsu_addr     = mem_addr;
  assign io_lsu_size     = (is_lw || is_sw) ? 2'b10 : ((is_lh || is_lhu || is_sh) ? 2'b01 : 2'b00);
  assign io_lsu_wen      = is_store;
  assign io_lsu_wdata    = is_store ? rs2_val : 32'd0;
  assign io_lsu_wmask    = is_sw ? 4'b1111 : (is_sh ? 4'b0011 : (is_sb ? 4'b0001 : 4'b0000));

  // Debug outputs
  assign dbg_pc        = pc_r;
  assign dbg_retire_pc = retire_pc_r;
  assign dbg_gprs      = {gpr[15], gpr[14], gpr[13], gpr[12], gpr[11], gpr[10], gpr[9], gpr[8],
                          gpr[7],  gpr[6],  gpr[5],  gpr[4],  gpr[3],  gpr[2],  gpr[1], 32'd0};
  assign dbg_retire    = retire_r;
  assign dbg_halted    = halted_r;
  assign dbg_inst      = inst_r;

  // Execute datapath
  reg [31:0] wb_data;
  reg [31:0] next_pc;
  reg        regwrite;

  always @(*) begin
    wb_data  = 32'd0;
    next_pc  = pc_r + 32'd4;
    regwrite = 1'b0;

    if (is_lui) begin
      wb_data  = imm_u;
      regwrite = 1'b1;
    end else if (is_auipc) begin
      wb_data  = pc_r + imm_u;
      regwrite = 1'b1;
    end else if (is_jal) begin
      wb_data  = pc_r + 32'd4;
      next_pc  = pc_r + imm_j;
      regwrite = 1'b1;
    end else if (is_jalr) begin
      wb_data  = pc_r + 32'd4;
      next_pc  = (rs1_val + imm_i) & 32'hfffffffe;
      regwrite = 1'b1;
    end else if (is_branch) begin
      next_pc  = branch_taken ? (pc_r + imm_b) : (pc_r + 32'd4);
    end else if (is_addi) begin
      wb_data  = rs1_val + imm_i;
      regwrite = 1'b1;
    end else if (is_slti) begin
      wb_data  = ($signed(rs1_val) < $signed(imm_i)) ? 32'd1 : 32'd0;
      regwrite = 1'b1;
    end else if (is_sltiu) begin
      wb_data  = (rs1_val < imm_i) ? 32'd1 : 32'd0;
      regwrite = 1'b1;
    end else if (is_xori) begin
      wb_data  = rs1_val ^ imm_i;
      regwrite = 1'b1;
    end else if (is_ori) begin
      wb_data  = rs1_val | imm_i;
      regwrite = 1'b1;
    end else if (is_andi) begin
      wb_data  = rs1_val & imm_i;
      regwrite = 1'b1;
    end else if (is_slli) begin
      wb_data  = rs1_val << shamt;
      regwrite = 1'b1;
    end else if (is_srli) begin
      wb_data  = rs1_val >> shamt;
      regwrite = 1'b1;
    end else if (is_srai) begin
      wb_data  = $unsigned($signed(rs1_val) >>> shamt);
      regwrite = 1'b1;
    end else if (is_add) begin
      wb_data  = rs1_val + rs2_val;
      regwrite = 1'b1;
    end else if (is_sub) begin
      wb_data  = rs1_val - rs2_val;
      regwrite = 1'b1;
    end else if (is_sll) begin
      wb_data  = rs1_val << rs2_val[4:0];
      regwrite = 1'b1;
    end else if (is_slt) begin
      wb_data  = ($signed(rs1_val) < $signed(rs2_val)) ? 32'd1 : 32'd0;
      regwrite = 1'b1;
    end else if (is_sltu) begin
      wb_data  = (rs1_val < rs2_val) ? 32'd1 : 32'd0;
      regwrite = 1'b1;
    end else if (is_xor) begin
      wb_data  = rs1_val ^ rs2_val;
      regwrite = 1'b1;
    end else if (is_srl) begin
      wb_data  = rs1_val >> rs2_val[4:0];
      regwrite = 1'b1;
    end else if (is_sra) begin
      wb_data  = $unsigned($signed(rs1_val) >>> rs2_val[4:0]);
      regwrite = 1'b1;
    end else if (is_or) begin
      wb_data  = rs1_val | rs2_val;
      regwrite = 1'b1;
    end else if (is_and) begin
      wb_data  = rs1_val & rs2_val;
      regwrite = 1'b1;
    end else if (is_csr) begin
      wb_data  = csr_rdata;
      regwrite = 1'b1;
    end else if (is_ecall) begin
      next_pc  = csr_mtvec;
    end else if (is_mret) begin
      next_pc  = csr_mepc;
    end
  end

  // Load sign/zero extension
  reg [31:0] load_data;
  always @(*) begin
    if (is_lb)       load_data = {{24{io_lsu_rdata[7]}},  io_lsu_rdata[7:0]};
    else if (is_lh)  load_data = {{16{io_lsu_rdata[15]}}, io_lsu_rdata[15:0]};
    else if (is_lw)  load_data = io_lsu_rdata;
    else if (is_lbu) load_data = {24'd0, io_lsu_rdata[7:0]};
    else             load_data = {16'd0, io_lsu_rdata[15:0]};
  end

  // Multi-cycle FSM
  always @(posedge clock) begin
    if (reset) begin
      pc_r         <= RESET_PC;
      retire_pc_r  <= RESET_PC;
      for (i = 1; i < 16; i = i + 1) gpr[i] <= 32'd0;
      inst_r       <= 32'd0;
      state_r      <= ST_IDLE;
      retire_r     <= 1'b0;
      halted_r     <= 1'b0;
      mcycle_r     <= 64'd0;
      csr_mstatus  <= 32'h00001800;
      csr_mie      <= 32'd0;
      csr_mtvec    <= 32'd0;
      csr_mscratch <= 32'd0;
      csr_mepc     <= 32'd0;
      csr_mcause   <= 32'd0;
      csr_mip      <= 32'd0;
    end else begin
      retire_r <= 1'b0;
      mcycle_r <= mcycle_r + 64'd1;
      case (state_r)
        ST_IDLE: begin
          state_r <= ST_WAIT_IFU;
        end
        ST_WAIT_IFU: begin
          if (io_ifu_respValid) begin
            inst_r  <= io_ifu_rdata;
            state_r <= ST_EXEC;
          end
        end
        ST_EXEC: begin
          if (!is_valid_inst) begin
            gpr[10]     <= 32'hdead0bad;
            halted_r    <= 1'b1;
            retire_pc_r <= pc_r;
            retire_r    <= 1'b1;
            state_r     <= ST_HALTED;
          end else if (is_mem) begin
            state_r <= ST_WAIT_LSU;
          end else if (is_ebreak) begin
            halted_r    <= 1'b1;
            retire_pc_r <= pc_r;
            retire_r    <= 1'b1;
            state_r     <= ST_HALTED;
          end else begin
            if (regwrite && (rd != 5'd0) && !rd[4]) gpr[rd[3:0]] <= wb_data;
            if (is_ecall) begin
              csr_mepc    <= pc_r;
              csr_mcause  <= 32'd11;
              csr_mstatus <= {csr_mstatus[31:13], 2'b11, csr_mstatus[10:8], csr_mstatus[3], csr_mstatus[6:4], 1'b0, csr_mstatus[2:0]};
            end else if (is_mret) begin
              csr_mstatus <= {csr_mstatus[31:13], 2'b11, csr_mstatus[10:8], 1'b1, csr_mstatus[6:4], csr_mstatus[7], csr_mstatus[2:0]};
            end else if (is_csr && csr_wen) begin
              case (csr_addr)
                12'h300: csr_mstatus  <= csr_wdata;
                12'h304: csr_mie      <= csr_wdata;
                12'h305: csr_mtvec    <= csr_wdata;
                12'h340: csr_mscratch <= csr_wdata;
                12'h341: csr_mepc     <= csr_wdata;
                12'h342: csr_mcause   <= csr_wdata;
                12'h344: csr_mip      <= csr_wdata;
                12'hB00: mcycle_r     <= {mcycle_r[63:32], csr_wdata};
                12'hB80: mcycle_r     <= {csr_wdata, mcycle_r[31:0]};
                default: ;
              endcase
            end
            retire_pc_r <= pc_r;
            pc_r        <= next_pc;
            retire_r    <= 1'b1;
            state_r     <= ST_IDLE;
          end
        end
        ST_WAIT_LSU: begin
          if (io_lsu_respValid) begin
            if (is_load && (rd != 5'd0) && !rd[4]) begin
              gpr[rd[3:0]] <= load_data;
            end
            retire_pc_r <= pc_r;
            pc_r        <= pc_r + 32'd4;
            retire_r    <= 1'b1;
            state_r     <= ST_IDLE;
          end
        end
        ST_HALTED: ;
        default: state_r <= ST_IDLE;
      endcase
    end
  end
endmodule
