#include <isa.h>

word_t isa_raise_intr(word_t NO, vaddr_t epc) {
  cpu.csr.mepc = epc;
  cpu.csr.mcause = NO;
  word_t mie = (cpu.csr.mstatus >> 3) & 1u;
  cpu.csr.mstatus = (cpu.csr.mstatus & ~((1u << 3) | (1u << 7) | (3u << 11))) | (mie << 7) | (3u << 11);
  return cpu.csr.mtvec;
}

word_t isa_query_intr() {
  return INTR_EMPTY;
}
