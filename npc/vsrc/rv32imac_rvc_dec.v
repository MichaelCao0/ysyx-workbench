// Synthesizable combinational RV32C (16-bit compressed) -> canonical RV32I 32-bit decompressor
// Exact parity with RISC-V C-extension spec & NEMU rv32c_expand()
module rv32imac_rvc_dec (
  input  [15:0] c_inst,
  output reg [31:0] inst32,
  output reg        illegal
);
  wire [1:0] op       = c_inst[1:0];
  wire [2:0] f3       = c_inst[15:13];
  wire [4:0] rdp      = {2'b01, c_inst[4:2]};
  wire [4:0] rs1p     = {2'b01, c_inst[9:7]};
  wire [4:0] rd_full  = c_inst[11:7];
  wire [4:0] rs2_full = c_inst[6:2];

  // Signed/unsigned immediates used across quadrants
  wire [11:0] imm_ci      = {{6{c_inst[12]}}, c_inst[12], c_inst[6:2]};
  wire [11:0] imm_addi4sp = {2'b00, c_inst[10:7], c_inst[12:11], c_inst[5], c_inst[6], 2'b00};
  wire [11:0] imm_lw_sw   = {5'b00000, c_inst[5], c_inst[12:10], c_inst[6], 2'b00};
  wire [11:0] imm_addi16  = {{3{c_inst[12]}}, c_inst[4:3], c_inst[5], c_inst[2], c_inst[6], 4'b0000};
  wire [19:0] imm_lui     = {{15{c_inst[12]}}, c_inst[6:2]};
  wire [11:0] imm_lwsp    = {4'b0000, c_inst[3:2], c_inst[12], c_inst[6:4], 2'b00};
  wire [11:0] imm_swsp    = {4'b0000, c_inst[8:7], c_inst[12:9], 2'b00};

  // J-type immediate fields for c.jal / c.j:
  // j_imm[11:1] = {c[12], c[8], c[10:9], c[6], c[7], c[2], c[11], c[5:3]}
  wire [31:0] enc_c_jal = {
    c_inst[12],
    c_inst[8], c_inst[10:9], c_inst[6], c_inst[7], c_inst[2], c_inst[11], c_inst[5:3],
    c_inst[12],
    {8{c_inst[12]}},
    5'd1,
    7'b1101111
  };
  wire [31:0] enc_c_j = {
    c_inst[12],
    c_inst[8], c_inst[10:9], c_inst[6], c_inst[7], c_inst[2], c_inst[11], c_inst[5:3],
    c_inst[12],
    {8{c_inst[12]}},
    5'd0,
    7'b1101111
  };

  // B-type immediate fields for c.beqz / c.bnez:
  // b_imm[8:1] = {c[12], c[6:5], c[2], c[11:10], c[4:3]}
  wire [31:0] enc_c_beqz = {
    c_inst[12],
    {3{c_inst[12]}}, c_inst[6:5], c_inst[2],
    5'd0,
    rs1p,
    3'b000,
    c_inst[11:10], c_inst[4:3],
    c_inst[12],
    7'b1100011
  };
  wire [31:0] enc_c_bnez = {
    c_inst[12],
    {3{c_inst[12]}}, c_inst[6:5], c_inst[2],
    5'd0,
    rs1p,
    3'b001,
    c_inst[11:10], c_inst[4:3],
    c_inst[12],
    7'b1100011
  };

  always @(*) begin
    inst32  = 32'h0000_0013; // NOP default
    illegal = 1'b1;

    case (op)
      2'b00: begin
        // Quadrant 0
        case (f3)
          3'b000: begin
            // c.addi4spn
            if (imm_addi4sp != 12'd0) begin
              inst32  = {imm_addi4sp, 5'd2, 3'b000, rdp, 7'b0010011};
              illegal = 1'b0;
            end
          end
          3'b010: begin
            // c.lw
            inst32  = {imm_lw_sw, rs1p, 3'b010, rdp, 7'b0000011};
            illegal = 1'b0;
          end
          3'b110: begin
            // c.sw
            inst32  = {imm_lw_sw[11:5], rdp, rs1p, 3'b010, imm_lw_sw[4:0], 7'b0100011};
            illegal = 1'b0;
          end
          default: begin
            illegal = 1'b1;
          end
        endcase
      end

      2'b01: begin
        // Quadrant 1
        case (f3)
          3'b000: begin
            // c.nop / c.addi
            inst32  = {imm_ci, rd_full, 3'b000, rd_full, 7'b0010011};
            illegal = 1'b0;
          end
          3'b001: begin
            // c.jal
            inst32  = enc_c_jal;
            illegal = 1'b0;
          end
          3'b010: begin
            // c.li
            inst32  = {imm_ci, 5'd0, 3'b000, rd_full, 7'b0010011};
            illegal = 1'b0;
          end
          3'b011: begin
            if (rd_full == 5'd2) begin
              // c.addi16sp
              if ({c_inst[12], c_inst[6:2]} != 6'd0) begin
                inst32  = {imm_addi16, 5'd2, 3'b000, 5'd2, 7'b0010011};
                illegal = 1'b0;
              end
            end else begin
              // c.lui
              if ({c_inst[12], c_inst[6:2]} != 6'd0) begin
                inst32  = {imm_lui, rd_full, 7'b0110111};
                illegal = 1'b0;
              end
            end
          end
          3'b100: begin
            case (c_inst[11:10])
              2'b00: begin
                // c.srli
                if (!c_inst[12]) begin
                  inst32  = {7'b0000000, c_inst[6:2], rs1p, 3'b101, rs1p, 7'b0010011};
                  illegal = 1'b0;
                end
              end
              2'b01: begin
                // c.srai
                if (!c_inst[12]) begin
                  inst32  = {7'b0100000, c_inst[6:2], rs1p, 3'b101, rs1p, 7'b0010011};
                  illegal = 1'b0;
                end
              end
              2'b10: begin
                // c.andi
                inst32  = {imm_ci, rs1p, 3'b111, rs1p, 7'b0010011};
                illegal = 1'b0;
              end
              default: begin
                // c.sub / c.xor / c.or / c.and
                if (!c_inst[12]) begin
                  illegal = 1'b0;
                  case (c_inst[6:5])
                    2'b00: inst32 = {7'b0100000, rdp, rs1p, 3'b000, rs1p, 7'b0110011};
                    2'b01: inst32 = {7'b0000000, rdp, rs1p, 3'b100, rs1p, 7'b0110011};
                    2'b10: inst32 = {7'b0000000, rdp, rs1p, 3'b110, rs1p, 7'b0110011};
                    2'b11: inst32 = {7'b0000000, rdp, rs1p, 3'b111, rs1p, 7'b0110011};
                  endcase
                end
              end
            endcase
          end
          3'b101: begin
            // c.j
            inst32  = enc_c_j;
            illegal = 1'b0;
          end
          3'b110: begin
            // c.beqz
            inst32  = enc_c_beqz;
            illegal = 1'b0;
          end
          default: begin
            // 3'b111: c.bnez
            inst32  = enc_c_bnez;
            illegal = 1'b0;
          end
        endcase
      end

      2'b10: begin
        // Quadrant 2
        case (f3)
          3'b000: begin
            // c.slli
            if (!c_inst[12]) begin
              inst32  = {7'b0000000, c_inst[6:2], rd_full, 3'b001, rd_full, 7'b0010011};
              illegal = 1'b0;
            end
          end
          3'b010: begin
            // c.lwsp
            if (rd_full != 5'd0) begin
              inst32  = {imm_lwsp, 5'd2, 3'b010, rd_full, 7'b0000011};
              illegal = 1'b0;
            end
          end
          3'b100: begin
            if (!c_inst[12]) begin
              if (rs2_full == 5'd0) begin
                // c.jr
                if (rd_full != 5'd0) begin
                  inst32  = {12'd0, rd_full, 3'b000, 5'd0, 7'b1100111};
                  illegal = 1'b0;
                end
              end else begin
                // c.mv
                inst32  = {7'b0000000, rs2_full, 5'd0, 3'b000, rd_full, 7'b0110011};
                illegal = 1'b0;
              end
            end else begin
              if (rs2_full == 5'd0) begin
                if (rd_full == 5'd0) begin
                  // c.ebreak
                  inst32  = 32'h0010_0073;
                  illegal = 1'b0;
                end else begin
                  // c.jalr
                  inst32  = {12'd0, rd_full, 3'b000, 5'd1, 7'b1100111};
                  illegal = 1'b0;
                end
              end else begin
                // c.add
                inst32  = {7'b0000000, rs2_full, rd_full, 3'b000, rd_full, 7'b0110011};
                illegal = 1'b0;
              end
            end
          end
          3'b110: begin
            // c.swsp
            inst32  = {imm_swsp[11:5], rs2_full, 5'd2, 3'b010, imm_swsp[4:0], 7'b0100011};
            illegal = 1'b0;
          end
          default: begin
            illegal = 1'b1;
          end
        endcase
      end

      default: begin
        illegal = 1'b1;
      end
    endcase
  end
endmodule
