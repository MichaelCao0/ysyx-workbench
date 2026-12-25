/***************************************************************************************
* Copyright (c) 2014-2024 Zihao Yu, Nanjing University
*
* NEMU is licensed under Mulan PSL v2.
* You can use this software according to the terms and conditions of the Mulan PSL v2.
* You may obtain a copy of Mulan PSL v2 at:
*          http://license.coscl.org.cn/MulanPSL2
*
* THIS SOFTWARE IS PROVIDED ON AN "AS IS" BASIS, WITHOUT WARRANTIES OF ANY KIND,
* EITHER EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO NON-INFRINGEMENT,
* MERCHANTABILITY OR FIT FOR A PARTICULAR PURPOSE.
*
* See the Mulan PSL v2 for more details.
***************************************************************************************/

#include <isa.h>
#include <memory/vaddr.h>
#include <memory/paddr.h>
#ifdef CONFIG_RV32_LINUX
#include <rv32_linux.h>

#define TLB_BITS  10
#define TLB_SIZE  (1u << TLB_BITS)
#define TLB_MASK  (TLB_SIZE - 1u)

typedef struct {
  uint32_t gen;
  uint32_t vpn;
  uint32_t satp;
  uint32_t ppn;
  uint8_t  priv_flags; // bits [1:0]=eff_priv, bit2=sum, bit3=mxr, bits[5:4]=type
  uint8_t  global;     // Sv32 G bit (propagated from non-leaf L1 PTE | leaf PTE)
} Sv32TlbEntry;

static Sv32TlbEntry tlb[3][TLB_SIZE];
static uint32_t tlb_gen = 1;

void rv32_tlb_flush(void) {
  tlb_gen++;
  if (tlb_gen == 0) {
    memset(tlb, 0, sizeof(tlb));
    tlb_gen = 1;
  }
}

static inline uint8_t effective_priv(int type) {
  if (type == MEM_TYPE_IFETCH) return cpu.priv;
  if (cpu.priv == PRIV_M && (cpu.csr.mstatus & MSTATUS_MPRV)) {
    uint8_t mpp = (uint8_t)((cpu.csr.mstatus >> MSTATUS_MPP_SHIFT) & 3u);
    return (mpp == 2u) ? PRIV_U : mpp;
  }
  return cpu.priv;
}

int rv32_isa_mmu_check(vaddr_t vaddr, int len, int type) {
  (void)vaddr; (void)len;
  uint8_t priv = effective_priv(type);
  if ((cpu.csr.satp >> 31) && priv <= PRIV_S) {
    return MMU_TRANSLATE;
  }
  return MMU_DIRECT;
}

static inline word_t page_fault_cause(int type) {
  if (type == MEM_TYPE_IFETCH) return EXC_INST_PAGE_FAULT;
  if (type == MEM_TYPE_WRITE)  return EXC_STORE_PAGE_FAULT;
  return EXC_LOAD_PAGE_FAULT;
}

static inline word_t access_fault_cause(int type) {
  if (type == MEM_TYPE_IFETCH) return EXC_INST_ACCESS;
  if (type == MEM_TYPE_WRITE)  return EXC_STORE_ACCESS;
  return EXC_LOAD_ACCESS;
}

bool rv32_mmu_translate(vaddr_t vaddr, int type, paddr_t *paddr_out) {
  uint8_t priv = effective_priv(type);
  if (!((cpu.csr.satp >> 31) && priv <= PRIV_S)) {
    *paddr_out = vaddr;
    return true;
  }

  uint32_t vpn = vaddr >> 12;
  uint32_t satp = cpu.csr.satp;
  uint8_t sum = (cpu.csr.mstatus & MSTATUS_SUM) ? 1u : 0u;
  uint8_t mxr = (cpu.csr.mstatus & MSTATUS_MXR) ? 1u : 0u;
  uint8_t pflags = (uint8_t)((priv & 3u) | (sum << 2) | (mxr << 3));

  int t_idx = (type == MEM_TYPE_IFETCH) ? 0 : (type == MEM_TYPE_READ ? 1 : 2);
  Sv32TlbEntry *e = &tlb[t_idx][vpn & TLB_MASK];
  if (likely(e->gen == tlb_gen && e->vpn == vpn && (e->global || e->satp == satp) && e->priv_flags == pflags)) {
    *paddr_out = (e->ppn << 12) | (vaddr & 0xfffu);
    return true;
  }

  // Sv32 2-level page table walk
  uint64_t a = ((uint64_t)(satp & 0x3fffffu)) << 12;
  uint32_t vpn_parts[2] = { (vaddr >> 12) & 0x3ffu, (vaddr >> 22) & 0x3ffu };
  uint8_t l1_g = 0;

  for (int level = 1; level >= 0; level--) {
    uint64_t pte_pa = a + ((uint64_t)vpn_parts[level] << 2);
    if (pte_pa >= 0x100000000ULL) {
      rv32_set_trap(access_fault_cause(type), vaddr);
      return false;
    }
    word_t pte = 0;
    if (!rv32_paddr_read_checked((paddr_t)pte_pa, 4, &pte)) {
      rv32_set_trap(access_fault_cause(type), vaddr);
      return false;
    }

    uint32_t v = pte & 1u;
    uint32_t r = (pte >> 1) & 1u;
    uint32_t w = (pte >> 2) & 1u;
    uint32_t x = (pte >> 3) & 1u;
    uint32_t u = (pte >> 4) & 1u;
    uint32_t g = (pte >> 5) & 1u;
    uint32_t acc = (pte >> 6) & 1u;
    uint32_t d = (pte >> 7) & 1u;

    if (!v || (!r && w)) {
      rv32_set_trap(page_fault_cause(type), vaddr);
      return false;
    }

    if (r || x) {
      // Leaf PTE
      uint64_t ppn = (pte >> 10) & 0x3fffffu;
      if (level == 1 && (ppn & 0x3ffu) != 0) {
        // Misaligned superpage
        rv32_set_trap(page_fault_cause(type), vaddr);
        return false;
      }

      // Privilege check
      if (priv == PRIV_U && !u) {
        rv32_set_trap(page_fault_cause(type), vaddr);
        return false;
      }
      if (priv == PRIV_S && u) {
        if (type == MEM_TYPE_IFETCH || !sum) {
          rv32_set_trap(page_fault_cause(type), vaddr);
          return false;
        }
      }

      // Access permission check
      if (type == MEM_TYPE_IFETCH && !x) {
        rv32_set_trap(page_fault_cause(type), vaddr);
        return false;
      }
      if (type == MEM_TYPE_READ && !(r || (mxr && x))) {
        rv32_set_trap(page_fault_cause(type), vaddr);
        return false;
      }
      if (type == MEM_TYPE_WRITE && !w) {
        rv32_set_trap(page_fault_cause(type), vaddr);
        return false;
      }

      // A/D bit check (trap to OS to update A/D, per Priv Spec 4.3.2)
      if (!acc || (type == MEM_TYPE_WRITE && !d)) {
        rv32_set_trap(page_fault_cause(type), vaddr);
        return false;
      }

      uint64_t pa;
      if (level == 1) {
        pa = ((ppn & ~0x3ffULL) << 12) | (vaddr & 0x3fffffu);
      } else {
        pa = (ppn << 12) | (vaddr & 0xfffu);
      }
      if (pa >= 0x100000000ULL) {
        rv32_set_trap(access_fault_cause(type), vaddr);
        return false;
      }

      e->gen = tlb_gen;
      e->vpn = vpn;
      e->satp = satp;
      e->ppn = (uint32_t)(pa >> 12);
      e->priv_flags = pflags;
      e->global = (uint8_t)(l1_g | g);
      *paddr_out = (paddr_t)pa;
      return true;
    }

    // Non-leaf PTE (Sv32 §4.3.1: D, A, U bits are reserved on non-leaf PTEs -> page fault)
    if (level == 0 || u || acc || d) {
      rv32_set_trap(page_fault_cause(type), vaddr);
      return false;
    }
    l1_g |= (uint8_t)g;
    a = ((uint64_t)((pte >> 10) & 0x3fffffu)) << 12;
  }

  rv32_set_trap(page_fault_cause(type), vaddr);
  return false;
}

paddr_t isa_mmu_translate(vaddr_t vaddr, int len, int type) {
  (void)len;
  paddr_t pa = 0;
  if (rv32_mmu_translate(vaddr, type, &pa)) return pa;
  return MEM_RET_FAIL;
}

#else

paddr_t isa_mmu_translate(vaddr_t vaddr, int len, int type) {
  return MEM_RET_FAIL;
}

#endif
