#ifndef __ISA_RISCV_H__
#define __ISA_RISCV_H__

#include <common.h>

typedef struct {
  word_t gpr[MUXDEF(CONFIG_RVE, 16, 32)];
  vaddr_t pc;
  struct {
    word_t mstatus;
    word_t mtvec;
    word_t mepc;
    word_t mcause;
    word_t mscratch;
    word_t mie;
    word_t mip;
#ifdef CONFIG_RV32_LINUX
    word_t medeleg;
    word_t mideleg;
    word_t mtval;
    word_t mcounteren;
    word_t mcountinhibit;
    word_t stvec;
    word_t scounteren;
    word_t sscratch;
    word_t sepc;
    word_t scause;
    word_t stval;
    word_t satp;
    word_t pmpcfg[4];
    word_t pmpaddr[16];
#endif
  } csr;
#ifdef CONFIG_RV32_LINUX
  uint8_t priv;
  bool lr_valid;
  paddr_t lr_addr;
  bool trap_pending;
  word_t trap_cause;
  word_t trap_tval;
  word_t hw_mip;
#endif
} MUXDEF(CONFIG_RV64, riscv64_CPU_state, riscv32_CPU_state);

// decode
typedef struct {
  uint32_t inst;
} MUXDEF(CONFIG_RV64, riscv64_ISADecodeInfo, riscv32_ISADecodeInfo);

#ifdef CONFIG_RV32_LINUX
int rv32_isa_mmu_check(vaddr_t vaddr, int len, int type);
#define isa_mmu_check(vaddr, len, type) rv32_isa_mmu_check(vaddr, len, type)
#else
#define isa_mmu_check(vaddr, len, type) (MMU_DIRECT)
#endif

#endif
