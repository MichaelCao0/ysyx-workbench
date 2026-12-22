#ifndef MINIRV_EMU_H
#define MINIRV_EMU_H

#include <cstdint>

static constexpr uint32_t kMiniRvMemSize = 1u << 16;

struct MiniRvEmu {
  uint32_t pc;
  uint32_t regs[16];
  uint8_t mem[kMiniRvMemSize];
  bool halted;
};

void minirv_emu_init(MiniRvEmu* emu);
void minirv_emu_step(MiniRvEmu* emu);

uint32_t minirv_read_u32(const MiniRvEmu* emu, uint32_t addr);

#endif  // MINIRV_EMU_H
