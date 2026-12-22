#include "npc_emu.h"

#include <cstring>

static int32_t sext12(uint32_t x) {
  x &= 0xfffu;
  return static_cast<int32_t>((x ^ 0x800u) - 0x800u);
}

uint32_t npc_emu_read_u32(const NpcEmu* const emu, const uint32_t addr) {
  if (addr < kEmuPmemBase) return 0;
  const uint32_t a = (addr - kEmuPmemBase) & ~3u;
  if (a + 3 >= kEmuPmemSize) return 0;
  return static_cast<uint32_t>(emu->mem[a]) |
         (static_cast<uint32_t>(emu->mem[a + 1]) << 8) |
         (static_cast<uint32_t>(emu->mem[a + 2]) << 16) |
         (static_cast<uint32_t>(emu->mem[a + 3]) << 24);
}

static void write_u32(NpcEmu* const emu, const uint32_t addr, const uint32_t value) {
  if (addr < kEmuPmemBase) return;
  const uint32_t a = (addr - kEmuPmemBase) & ~3u;
  if (a + 3 >= kEmuPmemSize) return;
  for (int i = 0; i < 4; ++i) emu->mem[a + static_cast<uint32_t>(i)] = static_cast<uint8_t>(value >> (8 * i));
}

void npc_emu_init(NpcEmu* const emu) {
  std::memset(emu, 0, sizeof(*emu));
  emu->pc = kEmuPmemBase;
}

void npc_emu_step(NpcEmu* const emu) {
  if (emu->halted) return;
  emu->last_was_load = false;
  const uint32_t inst = npc_emu_read_u32(emu, emu->pc);
  const uint32_t opcode = inst & 0x7fu;
  const uint32_t rd = (inst >> 7) & 0x1fu;
  const uint32_t rs1 = (inst >> 15) & 0x1fu;
  const uint32_t rs2 = (inst >> 20) & 0x1fu;
  const uint32_t funct3 = (inst >> 12) & 0x7u;
  const uint32_t funct7 = (inst >> 25) & 0x7fu;
  const uint32_t a = rs1 < 16 ? emu->regs[rs1] : 0;
  const uint32_t b = rs2 < 16 ? emu->regs[rs2] : 0;

  if (inst == 0x00100073u) {
    emu->halted = true;
    return;
  }

  uint32_t next_pc = emu->pc + 4;
  bool regwrite = false;
  uint32_t wb = 0;

  if (opcode == 0x13u && funct3 == 0) {  // addi
    wb = a + static_cast<uint32_t>(sext12(inst >> 20));
    regwrite = true;
  } else if (opcode == 0x33u && funct3 == 0 && funct7 == 0) {  // add
    wb = a + b;
    regwrite = true;
  } else if (opcode == 0x37u) {  // lui
    wb = inst & 0xfffff000u;
    regwrite = true;
  } else if (opcode == 0x03u && funct3 == 2) {  // lw
    const uint32_t addr = a + static_cast<uint32_t>(sext12(inst >> 20));
    wb = npc_emu_read_u32(emu, addr);
    emu->last_was_load = true; emu->last_load_addr = addr; emu->last_load_rd = rd;
    regwrite = true;
  } else if (opcode == 0x03u && funct3 == 4) {  // lbu
    const uint32_t addr = a + static_cast<uint32_t>(sext12(inst >> 20));
    wb = (addr >= kEmuPmemBase && addr - kEmuPmemBase < kEmuPmemSize) ? emu->mem[addr - kEmuPmemBase] : 0;
    emu->last_was_load = true; emu->last_load_addr = addr; emu->last_load_rd = rd;
    regwrite = true;
  } else if (opcode == 0x23u && (funct3 == 2 || funct3 == 0)) {  // sw / sb
    const uint32_t imm = ((inst >> 25) << 5) | ((inst >> 7) & 0x1fu);
    const uint32_t addr = a + static_cast<uint32_t>(sext12(imm));
    if (funct3 == 2) {
      write_u32(emu, addr, b);
    } else if (addr >= kEmuPmemBase && addr - kEmuPmemBase < kEmuPmemSize) {
      emu->mem[addr - kEmuPmemBase] = static_cast<uint8_t>(b);
    }
  } else if (opcode == 0x67u && funct3 == 0) {  // jalr
    const uint32_t target = (a + static_cast<uint32_t>(sext12(inst >> 20))) & ~1u;
    wb = emu->pc + 4;
    next_pc = target;
    regwrite = true;
  }

  if (regwrite && rd != 0 && rd < 16) emu->regs[rd] = wb;
  emu->pc = next_pc;
}
