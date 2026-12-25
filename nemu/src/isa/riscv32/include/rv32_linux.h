#ifndef __RV32_LINUX_H__
#define __RV32_LINUX_H__

#include <common.h>
#include <isa.h>

#ifdef CONFIG_RV32_LINUX

#define PRIV_U 0u
#define PRIV_S 1u
#define PRIV_M 3u

// Exception causes
#define EXC_INST_MISALIGNED   0u
#define EXC_INST_ACCESS       1u
#define EXC_ILLEGAL_INST      2u
#define EXC_BREAKPOINT        3u
#define EXC_LOAD_MISALIGNED   4u
#define EXC_LOAD_ACCESS       5u
#define EXC_STORE_MISALIGNED  6u
#define EXC_STORE_ACCESS      7u
#define EXC_ECALL_U           8u
#define EXC_ECALL_S           9u
#define EXC_ECALL_M           11u
#define EXC_INST_PAGE_FAULT   12u
#define EXC_LOAD_PAGE_FAULT   13u
#define EXC_STORE_PAGE_FAULT  15u

// Interrupt causes (with MSB set)
#define IRQ_BIT               (1u << 31)
#define IRQ_S_SOFT            (IRQ_BIT | 1u)
#define IRQ_M_SOFT            (IRQ_BIT | 3u)
#define IRQ_S_TIMER           (IRQ_BIT | 5u)
#define IRQ_M_TIMER           (IRQ_BIT | 7u)
#define IRQ_S_EXT             (IRQ_BIT | 9u)
#define IRQ_M_EXT             (IRQ_BIT | 11u)

// mstatus bits
#define MSTATUS_SIE           (1u << 1)
#define MSTATUS_MIE           (1u << 3)
#define MSTATUS_SPIE          (1u << 5)
#define MSTATUS_MPIE          (1u << 7)
#define MSTATUS_SPP           (1u << 8)
#define MSTATUS_MPP_SHIFT     11
#define MSTATUS_MPP_MASK      (3u << MSTATUS_MPP_SHIFT)
#define MSTATUS_MPRV          (1u << 17)
#define MSTATUS_SUM           (1u << 18)
#define MSTATUS_MXR           (1u << 19)
#define MSTATUS_TVM           (1u << 20)
#define MSTATUS_TW            (1u << 21)
#define MSTATUS_TSR           (1u << 22)

#define MSTATUS_WRITABLE_MASK \
  (MSTATUS_SIE | MSTATUS_MIE | MSTATUS_SPIE | MSTATUS_MPIE | MSTATUS_SPP | \
   MSTATUS_MPP_MASK | MSTATUS_MPRV | MSTATUS_SUM | MSTATUS_MXR | \
   MSTATUS_TVM | MSTATUS_TW | MSTATUS_TSR)
#define SSTATUS_MASK \
  (MSTATUS_SIE | MSTATUS_SPIE | MSTATUS_SPP | MSTATUS_SUM | MSTATUS_MXR)

// mip / mie masks
#define MIP_SSIP              (1u << 1)
#define MIP_MSIP              (1u << 3)
#define MIP_STIP              (1u << 5)
#define MIP_MTIP              (1u << 7)
#define MIP_SEIP              (1u << 9)
#define MIP_MEIP              (1u << 11)
#define MIP_SW_WRITABLE_MASK  (MIP_SSIP | MIP_STIP | MIP_SEIP)
#define MIE_WRITABLE_MASK     (MIP_SSIP | MIP_MSIP | MIP_STIP | MIP_MTIP | MIP_SEIP | MIP_MEIP)

// Trap helpers
void rv32_set_trap(word_t cause, word_t tval);
vaddr_t isa_raise_intr_tval(word_t NO, vaddr_t epc, word_t tval);
word_t rv32_effective_mip(void);
void rv32_set_hw_mip(word_t mask, bool high);

// Sv32 MMU / TLB helpers
void rv32_tlb_flush(void);
bool rv32_mmu_translate(vaddr_t vaddr, int type, paddr_t *paddr_out);

// Safe physical memory check (no panic on unmapped)
bool rv32_paddr_is_valid(paddr_t addr, int len);
bool rv32_paddr_read_checked(paddr_t addr, int len, word_t *out);
bool rv32_paddr_write_checked(paddr_t addr, int len, word_t data);

// Tohost & max-inst options
void rv32_set_tohost(paddr_t addr);
void rv32_set_max_inst(uint64_t limit);
uint64_t rv32_get_max_inst(void);

// Linux SoC platform devices (CLINT, PLIC, NS16550A UART, SiFive Test)
void init_linux_soc(void);
void linux_soc_tick(void);
void linux_soc_wfi(void);
uint64_t clint_get_mtime(void);
void uart16550_set_rx_script(const char *script, bool raw_mode);

#endif // CONFIG_RV32_LINUX
#endif // __RV32_LINUX_H__
