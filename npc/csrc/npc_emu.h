#ifndef NPC_EMU_H
#define NPC_EMU_H

#include <cstdint>

static constexpr uint32_t kEmuPmemBase = 0x80000000u;
static constexpr uint32_t kEmuPmemSize = 128u * 1024u * 1024u;

struct NpcEmu {
  uint32_t pc;
  uint32_t regs[16];
  uint8_t mem[kEmuPmemSize];
  bool halted;
  bool last_was_load;
  uint32_t last_load_addr;
  uint32_t last_load_rd;
};

void npc_emu_init(NpcEmu* emu);
void npc_emu_step(NpcEmu* emu);

uint32_t npc_emu_read_u32(const NpcEmu* emu, uint32_t addr);

#endif  // NPC_EMU_H
