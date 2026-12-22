#include "semu.h"

#include <cstring>

// Same sISA program as scpu.v:
// li r0,8; li r3,3; add r0,r0,r3; li r3,1; li r1,0; li r2,1;
// add r1,r1,r2; add r2,r2,r3; bner0 -2,r2; io out,dev0,r1; bner0 0,r1
static const uint8_t kProgram[] = {
    0x86, 0xb3, 0x03, 0xb1, 0x90, 0xa1,
    0x16, 0x2b, 0xfa, 0x58, 0xc1,
};

void semu_init(SEmu* const emu) {
  std::memset(emu, 0, sizeof(*emu));
  std::memcpy(emu->mem, kProgram, sizeof(kProgram));
}

void semu_step(SEmu* const emu) {
  const uint8_t inst = emu->mem[emu->pc];
  const uint8_t opcode = static_cast<uint8_t>(inst >> 6);
  const uint8_t rd = static_cast<uint8_t>((inst >> 4) & 0x3);

  switch (opcode) {
    case 0: {  // add: R[rd] = R[rs1] + R[rs2]
      const uint8_t rs1 = static_cast<uint8_t>((inst >> 2) & 0x3);
      const uint8_t rs2 = static_cast<uint8_t>(inst & 0x3);
      emu->regs[rd] = static_cast<uint8_t>(emu->regs[rs1] + emu->regs[rs2]);
      emu->pc = static_cast<uint8_t>(emu->pc + 1);
      break;
    }
    case 1: {  // io: no device state in sEMU; only advance PC
      if ((inst & 0x8) == 0) emu->regs[rd] = 0;
      emu->pc = static_cast<uint8_t>(emu->pc + 1);
      break;
    }
    case 2: {  // li: R[rd] = imm << (s << 1)
      const uint8_t s = static_cast<uint8_t>((inst >> 2) & 0x3);
      const uint8_t imm = static_cast<uint8_t>(inst & 0x3);
      emu->regs[rd] = static_cast<uint8_t>(imm << (s << 1));
      emu->pc = static_cast<uint8_t>(emu->pc + 1);
      break;
    }
    case 3: {  // bner0: if (R[0] != R[rs2]) PC = PC + sign_ext(offset)
      const uint8_t rs2 = static_cast<uint8_t>(inst & 0x3);
      int offset = static_cast<int>((inst >> 2) & 0xf);
      if (offset & 0x8) offset -= 16;
      if (emu->regs[0] != emu->regs[rs2]) {
        emu->pc = static_cast<uint8_t>(emu->pc + offset);
      } else {
        emu->pc = static_cast<uint8_t>(emu->pc + 1);
      }
      break;
    }
  }
}
