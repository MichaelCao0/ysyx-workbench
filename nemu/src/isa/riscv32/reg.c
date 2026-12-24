#include <isa.h>
#include "local-include/reg.h"

const char *regs[] = {
  "$0", "ra", "sp", "gp", "tp", "t0", "t1", "t2",
  "s0", "s1", "a0", "a1", "a2", "a3", "a4", "a5",
  "a6", "a7", "s2", "s3", "s4", "s5", "s6", "s7",
  "s8", "s9", "s10", "s11", "t3", "t4", "t5", "t6"
};

#define NR_REGS MUXDEF(CONFIG_RVE, 16, 32)

void isa_reg_display() {
  printf("pc   " FMT_WORD " (%u)\n", cpu.pc, (uint32_t)cpu.pc);
  for (int i = 0; i < NR_REGS; i++) {
    printf("%-4s " FMT_WORD " (%u)\n", regs[i], gpr(i), (uint32_t)gpr(i));
  }
}

word_t isa_reg_str2val(const char *s, bool *success) {
  if (s == NULL) {
    *success = false;
    return 0;
  }
  const char *name = (s[0] == '$') ? (s + 1) : s;
  *success = true;
  if (strcmp(name, "pc") == 0) return cpu.pc;
  if (strcmp(name, "0") == 0 || strcmp(name, "zero") == 0 || strcmp(s, "$0") == 0) return gpr(0);
  if (name[0] == 'x' && name[1] >= '0' && name[1] <= '9') {
    char *end = NULL;
    long idx = strtol(name + 1, &end, 10);
    if (end && *end == '\0' && idx >= 0 && idx < NR_REGS) {
      return gpr((int)idx);
    }
  }
  for (int i = 0; i < NR_REGS; i++) {
    if (strcmp(s, regs[i]) == 0 || strcmp(name, regs[i]) == 0) {
      return gpr(i);
    }
  }
  *success = false;
  return 0;
}
