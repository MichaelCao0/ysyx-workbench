#include <isa.h>
#include <cpu/difftest.h>
#include "../local-include/reg.h"

bool isa_difftest_checkregs(CPU_state *ref_r, vaddr_t pc) {
  const int nr = MUXDEF(CONFIG_RVE, 16, 32);
  if (ref_r->pc != cpu.pc) {
    Log("difftest mismatch at pc=" FMT_WORD ": ref.pc=" FMT_WORD " dut.pc=" FMT_WORD, pc, ref_r->pc, cpu.pc);
    return false;
  }
  for (int i = 0; i < nr; i++) {
    if (ref_r->gpr[i] != cpu.gpr[i]) {
      Log("difftest mismatch at pc=" FMT_WORD ": %s ref=" FMT_WORD " dut=" FMT_WORD, pc, reg_name(i), ref_r->gpr[i], cpu.gpr[i]);
      return false;
    }
  }
  return true;
}

void isa_difftest_attach() {
}
