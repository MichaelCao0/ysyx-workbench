#include <isa.h>
#ifdef CONFIG_RV32_LINUX
#include <rv32_linux.h>

void rv32_set_trap(word_t cause, word_t tval) {
  if (!cpu.trap_pending) {
    cpu.trap_pending = true;
    cpu.trap_cause = cause;
    cpu.trap_tval = tval;
  }
}

word_t rv32_effective_mip(void) {
  return (cpu.csr.mip & MIP_SW_WRITABLE_MASK) | cpu.hw_mip;
}

void rv32_set_hw_mip(word_t mask, bool high) {
  if (high) cpu.hw_mip |= mask;
  else      cpu.hw_mip &= ~mask;
}

vaddr_t isa_raise_intr_tval(word_t NO, vaddr_t epc, word_t tval) {
  cpu.lr_valid = false;
  bool is_intr = (NO & IRQ_BIT) != 0;
  word_t code = NO & ~IRQ_BIT;
  bool deleg = false;
  if (cpu.priv <= PRIV_S && code < 32u) {
    word_t mask = is_intr ? cpu.csr.mideleg : cpu.csr.medeleg;
    deleg = ((mask >> code) & 1u) != 0;
  }

  if (deleg) {
    cpu.csr.sepc = epc & ~(word_t)1u;
    cpu.csr.scause = NO;
    cpu.csr.stval = tval;
    word_t sie = (cpu.csr.mstatus & MSTATUS_SIE) ? 1u : 0u;
    cpu.csr.mstatus &= ~(MSTATUS_SIE | MSTATUS_SPIE | MSTATUS_SPP);
    if (sie) cpu.csr.mstatus |= MSTATUS_SPIE;
    if (cpu.priv == PRIV_S) cpu.csr.mstatus |= MSTATUS_SPP;
    cpu.priv = PRIV_S;
    word_t base = cpu.csr.stvec & ~(word_t)3u;
    word_t mode = cpu.csr.stvec & 3u;
    return (is_intr && mode == 1u) ? (base + (code << 2)) : base;
  } else {
    cpu.csr.mepc = epc & ~(word_t)1u;
    cpu.csr.mcause = NO;
    cpu.csr.mtval = tval;
    word_t mie = (cpu.csr.mstatus & MSTATUS_MIE) ? 1u : 0u;
    cpu.csr.mstatus &= ~(MSTATUS_MIE | MSTATUS_MPIE | MSTATUS_MPP_MASK);
    if (mie) cpu.csr.mstatus |= MSTATUS_MPIE;
    cpu.csr.mstatus |= ((word_t)(cpu.priv & 3u) << MSTATUS_MPP_SHIFT);
    cpu.priv = PRIV_M;
    word_t base = cpu.csr.mtvec & ~(word_t)3u;
    word_t mode = cpu.csr.mtvec & 3u;
    return (is_intr && mode == 1u) ? (base + (code << 2)) : base;
  }
}

word_t isa_raise_intr(word_t NO, vaddr_t epc) {
  return isa_raise_intr_tval(NO, epc, 0);
}

word_t isa_query_intr(void) {
  word_t pending = rv32_effective_mip() & cpu.csr.mie;
  if (!pending) return INTR_EMPTY;

  word_t m_pending = pending & ~cpu.csr.mideleg;
  bool m_enabled = (cpu.priv < PRIV_M) || ((cpu.csr.mstatus & MSTATUS_MIE) != 0);
  if (m_enabled && m_pending) {
    if (m_pending & MIP_MEIP) return IRQ_M_EXT;
    if (m_pending & MIP_MSIP) return IRQ_M_SOFT;
    if (m_pending & MIP_MTIP) return IRQ_M_TIMER;
    if (m_pending & MIP_SEIP) return IRQ_S_EXT;
    if (m_pending & MIP_SSIP) return IRQ_S_SOFT;
    if (m_pending & MIP_STIP) return IRQ_S_TIMER;
  }

  word_t s_pending = pending & cpu.csr.mideleg;
  bool s_enabled = (cpu.priv < PRIV_S) ||
                   (cpu.priv == PRIV_S && ((cpu.csr.mstatus & MSTATUS_SIE) != 0));
  if (s_enabled && s_pending) {
    if (s_pending & MIP_SEIP) return IRQ_S_EXT;
    if (s_pending & MIP_SSIP) return IRQ_S_SOFT;
    if (s_pending & MIP_STIP) return IRQ_S_TIMER;
  }

  return INTR_EMPTY;
}

#else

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

#endif
