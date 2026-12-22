#ifndef YSYX_SEMU_H
#define YSYX_SEMU_H

#include <cstdint>

struct SEmu {
  uint8_t pc;
  uint8_t regs[4];
  uint8_t mem[256];
};

void semu_init(SEmu* emu);
void semu_step(SEmu* emu);

#endif  // YSYX_SEMU_H
