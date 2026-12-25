#include "local-include/reg.h"
#include <cpu/cpu.h>
#include <cpu/ifetch.h>
#include <cpu/decode.h>
#ifdef CONFIG_RV32_LINUX
#include <rv32_linux.h>
#endif

#define R(i) gpr(i)
#define Mr vaddr_read
#define Mw vaddr_write

enum {
  TYPE_R, TYPE_I, TYPE_S, TYPE_B, TYPE_U, TYPE_J,
  TYPE_N,
};

#define src1R() do { *src1 = R(rs1); } while (0)
#define src2R() do { *src2 = R(rs2); } while (0)
#define immI() do { *imm = SEXT(BITS(i, 31, 20), 12); } while (0)
#define immU() do { *imm = SEXT(BITS(i, 31, 12), 20) << 12; } while (0)
#define immS() do { *imm = (SEXT(BITS(i, 31, 25), 7) << 5) | BITS(i, 11, 7); } while (0)
#define immB() do { *imm = (SEXT(BITS(i, 31, 31), 1) << 12) | (BITS(i, 7, 7) << 11) | (BITS(i, 30, 25) << 5) | (BITS(i, 11, 8) << 1); } while (0)
#define immJ() do { *imm = (SEXT(BITS(i, 31, 31), 1) << 20) | (BITS(i, 19, 12) << 12) | (BITS(i, 20, 20) << 11) | (BITS(i, 30, 21) << 1); } while (0)

extern uint64_t g_nr_guest_inst;

#ifdef CONFIG_RV32_LINUX

static inline uint64_t rv32_read_time64(void) {
#ifdef CONFIG_DEVICE
  return clint_get_mtime();
#else
  return g_nr_guest_inst / 4;
#endif
}

static bool rv32_csr_read(uint32_t addr, word_t *out) {
  uint32_t c = addr & 0xfffu;
  uint32_t req_priv = (c >> 8) & 3u;
  if (cpu.priv < req_priv) return false;
  if (c == 0x180u && cpu.priv == PRIV_S && (cpu.csr.mstatus & MSTATUS_TVM)) return false;

  switch (c) {
    // U-mode read-only counters
    case 0xc00: case 0xc01: case 0xc02:
    case 0xc80: case 0xc81: case 0xc82: {
      uint32_t bit = 1u << (c & 0x1fu);
      if (cpu.priv < PRIV_M && !(cpu.csr.mcounteren & bit)) return false;
      if (cpu.priv == PRIV_U && !(cpu.csr.scounteren & bit)) return false;
      uint64_t v = ((c & 0x1fu) == 1u) ? rv32_read_time64() : g_nr_guest_inst;
      *out = (c >= 0xc80u) ? (word_t)(v >> 32) : (word_t)v;
      return true;
    }

    // S-mode CSRs
    case 0x100: *out = cpu.csr.mstatus & SSTATUS_MASK; return true;
    case 0x104: *out = cpu.csr.mie & cpu.csr.mideleg; return true;
    case 0x105: *out = cpu.csr.stvec; return true;
    case 0x106: *out = cpu.csr.scounteren; return true;
    case 0x10a: *out = 0; return true; // senvcfg (WARL 0)
    case 0x140: *out = cpu.csr.sscratch; return true;
    case 0x141: *out = cpu.csr.sepc; return true;
    case 0x142: *out = cpu.csr.scause; return true;
    case 0x143: *out = cpu.csr.stval; return true;
    case 0x144: *out = rv32_effective_mip() & cpu.csr.mideleg; return true;
    case 0x180: *out = cpu.csr.satp; return true;

    // M-mode CSRs
    case 0x300: *out = cpu.csr.mstatus; return true;
    case 0x301: *out = 0x40141105u; return true; // RV32IMAC + S + U
    case 0x302: *out = cpu.csr.medeleg; return true;
    case 0x303: *out = cpu.csr.mideleg; return true;
    case 0x304: *out = cpu.csr.mie; return true;
    case 0x305: *out = cpu.csr.mtvec; return true;
    case 0x306: *out = cpu.csr.mcounteren; return true;
    case 0x310: *out = 0; return true; // mstatush
    case 0x30a: *out = 0; return true; // menvcfg
    case 0x31a: *out = 0; return true; // menvcfgh
    case 0x320: *out = cpu.csr.mcountinhibit; return true;
    case 0x340: *out = cpu.csr.mscratch; return true;
    case 0x341: *out = cpu.csr.mepc; return true;
    case 0x342: *out = cpu.csr.mcause; return true;
    case 0x343: *out = cpu.csr.mtval; return true;
    case 0x344: *out = rv32_effective_mip(); return true;

    // PMP CSRs (16 entries: pmpcfg0..3, pmpaddr0..15)
    case 0x3a0: case 0x3a1: case 0x3a2: case 0x3a3:
      *out = cpu.csr.pmpcfg[c - 0x3a0u];
      return true;
    case 0x3b0: case 0x3b1: case 0x3b2: case 0x3b3:
    case 0x3b4: case 0x3b5: case 0x3b6: case 0x3b7:
    case 0x3b8: case 0x3b9: case 0x3ba: case 0x3bb:
    case 0x3bc: case 0x3bd: case 0x3be: case 0x3bf:
      *out = cpu.csr.pmpaddr[c - 0x3b0u];
      return true;

    // M-mode counters & HPM stubs
    case 0xb00: case 0xb02: *out = (word_t)g_nr_guest_inst; return true;
    case 0xb80: case 0xb82: *out = (word_t)(g_nr_guest_inst >> 32); return true;

    // M-mode read-only IDs
    case 0xf11: *out = 0u; return true; // mvendorid
    case 0xf12: *out = 0u; return true; // marchid
    case 0xf13: *out = 0u; return true; // mimpid
    case 0xf14: *out = 0u; return true; // mhartid
    case 0xf15: *out = 0u; return true; // mconfigptr

    default:
      if ((c >= 0xb03u && c <= 0xb1fu) || (c >= 0xb83u && c <= 0xb9fu) ||
          (c >= 0x323u && c <= 0x33fu)) {
        *out = 0u;
        return true;
      }
      return false;
  }
}

static bool rv32_csr_write(uint32_t addr, word_t val) {
  uint32_t c = addr & 0xfffu;
  uint32_t req_priv = (c >> 8) & 3u;
  if (cpu.priv < req_priv) return false;
  if (((c >> 10) & 3u) == 3u) return false; // Read-only CSR
  if (c == 0x180u && cpu.priv == PRIV_S && (cpu.csr.mstatus & MSTATUS_TVM)) return false;

  switch (c) {
    // S-mode CSRs
    case 0x100:
      cpu.csr.mstatus = (cpu.csr.mstatus & ~SSTATUS_MASK) | (val & SSTATUS_MASK);
      return true;
    case 0x104: {
      word_t mask = cpu.csr.mideleg & MIE_WRITABLE_MASK;
      cpu.csr.mie = (cpu.csr.mie & ~mask) | (val & mask);
      return true;
    }
    case 0x105:
      cpu.csr.stvec = (val & ~3u) | ((val & 3u) <= 1u ? (val & 3u) : 0u);
      return true;
    case 0x106:
      cpu.csr.scounteren = val & 0x7u;
      return true;
    case 0x10a:
      return true; // senvcfg WARL 0
    case 0x140: cpu.csr.sscratch = val; return true;
    case 0x141: cpu.csr.sepc = val & ~(word_t)1u; return true;
    case 0x142: cpu.csr.scause = val; return true;
    case 0x143: cpu.csr.stval = val; return true;
    case 0x144: {
      word_t mask = cpu.csr.mideleg & MIP_SSIP;
      cpu.csr.mip = (cpu.csr.mip & ~mask) | (val & mask);
      return true;
    }
    case 0x180:
      if (cpu.csr.satp != val) {
        cpu.csr.satp = val;
        rv32_tlb_flush();
      }
      return true;

    // M-mode CSRs
    case 0x300: {
      word_t nv = val & MSTATUS_WRITABLE_MASK;
      if (((nv >> MSTATUS_MPP_SHIFT) & 3u) == 2u) {
        // MPP=2 is reserved; keep previous MPP
        nv = (nv & ~MSTATUS_MPP_MASK) | (cpu.csr.mstatus & MSTATUS_MPP_MASK);
      }
      cpu.csr.mstatus = nv;
      return true;
    }
    case 0x301: return true; // misa WARL fixed
    case 0x302: cpu.csr.medeleg = val & 0x0000b3ffu; return true;
    case 0x303: cpu.csr.mideleg = val & 0x00000222u; return true;
    case 0x304: cpu.csr.mie = val & MIE_WRITABLE_MASK; return true;
    case 0x305:
      cpu.csr.mtvec = (val & ~3u) | ((val & 3u) <= 1u ? (val & 3u) : 0u);
      return true;
    case 0x306: cpu.csr.mcounteren = val & 0x7u; return true;
    case 0x310: return true; // mstatush WARL 0
    case 0x30a: case 0x31a: return true; // menvcfg/h WARL 0
    case 0x320: cpu.csr.mcountinhibit = val & 0x5u; return true;
    case 0x340: cpu.csr.mscratch = val; return true;
    case 0x341: cpu.csr.mepc = val & ~(word_t)1u; return true;
    case 0x342: cpu.csr.mcause = val; return true;
    case 0x343: cpu.csr.mtval = val; return true;
    case 0x344: cpu.csr.mip = val & MIP_SW_WRITABLE_MASK; return true;

    case 0x3a0: case 0x3a1: case 0x3a2: case 0x3a3:
      cpu.csr.pmpcfg[c - 0x3a0u] = val;
      return true;
    case 0x3b0: case 0x3b1: case 0x3b2: case 0x3b3:
    case 0x3b4: case 0x3b5: case 0x3b6: case 0x3b7:
    case 0x3b8: case 0x3b9: case 0x3ba: case 0x3bb:
    case 0x3bc: case 0x3bd: case 0x3be: case 0x3bf:
      cpu.csr.pmpaddr[c - 0x3b0u] = val;
      return true;

    case 0xb00: case 0xb02: case 0xb80: case 0xb82:
      return true;

    default:
      if ((c >= 0xb03u && c <= 0xb1fu) || (c >= 0xb83u && c <= 0xb9fu) ||
          (c >= 0x323u && c <= 0x33fu)) {
        return true;
      }
      return false;
  }
}

static inline word_t rv32_csr_rmw_base(uint32_t addr, word_t read_val) {
  uint32_t c = addr & 0xfffu;
  // RISC-V Priv Spec §3.1.9: mip/sip RMW uses only software-writable mip bits,
  // never latching external hardware-driven interrupt lines (e.g. PLIC SEIP) into cpu.csr.mip.
  if (c == 0x344u) return cpu.csr.mip & MIP_SW_WRITABLE_MASK;
  if (c == 0x144u) return cpu.csr.mip & MIP_SW_WRITABLE_MASK & cpu.csr.mideleg;
  return read_val;
}

// =========================================================================
// RV32C 16-bit compressed instruction expander -> canonical 32-bit RV32I
// =========================================================================
#define CB(hi, lo) (((uint32_t)(c) >> (lo)) & ((1u << ((hi) - (lo) + 1)) - 1u))
#define CRP(x)     (8u + (x))

static inline uint32_t enc_r(uint32_t f7, uint32_t rs2, uint32_t rs1, uint32_t f3, uint32_t rd, uint32_t op) {
  return (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op;
}
static inline uint32_t enc_i(uint32_t imm, uint32_t rs1, uint32_t f3, uint32_t rd, uint32_t op) {
  return ((imm & 0xfffu) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op;
}
static inline uint32_t enc_s(uint32_t imm, uint32_t rs2, uint32_t rs1, uint32_t f3, uint32_t op) {
  return (((imm >> 5) & 0x7fu) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((imm & 0x1fu) << 7) | op;
}
static inline uint32_t enc_b(uint32_t imm, uint32_t rs2, uint32_t rs1, uint32_t f3, uint32_t op) {
  uint32_t b12 = (imm >> 12) & 1u;
  uint32_t b11 = (imm >> 11) & 1u;
  uint32_t b10_5 = (imm >> 5) & 0x3fu;
  uint32_t b4_1 = (imm >> 1) & 0xfu;
  return (b12 << 31) | (b10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (b4_1 << 8) | (b11 << 7) | op;
}
static inline uint32_t enc_u(uint32_t imm20, uint32_t rd, uint32_t op) {
  return ((imm20 & 0xfffffu) << 12) | (rd << 7) | op;
}
static inline uint32_t enc_j(uint32_t imm, uint32_t rd, uint32_t op) {
  uint32_t b20 = (imm >> 20) & 1u;
  uint32_t b10_1 = (imm >> 1) & 0x3ffu;
  uint32_t b11 = (imm >> 11) & 1u;
  uint32_t b19_12 = (imm >> 12) & 0xffu;
  return (b20 << 31) | (b10_1 << 21) | (b11 << 20) | (b19_12 << 12) | (rd << 7) | op;
}

static bool rv32c_expand(uint16_t c, uint32_t *out) {
  uint32_t op = CB(1, 0);
  uint32_t f3 = CB(15, 13);

  if (op == 0u) {
    // Quadrant 0
    if (f3 == 0u) {
      // c.addi4spn
      uint32_t nzuimm = (CB(10, 7) << 6) | (CB(12, 11) << 4) | (CB(5, 5) << 3) | (CB(6, 6) << 2);
      if (nzuimm == 0u) return false;
      *out = enc_i(nzuimm, 2u, 0u, CRP(CB(4, 2)), 0x13u);
      return true;
    } else if (f3 == 2u) {
      // c.lw
      uint32_t uimm = (CB(5, 5) << 6) | (CB(12, 10) << 3) | (CB(6, 6) << 2);
      *out = enc_i(uimm, CRP(CB(9, 7)), 2u, CRP(CB(4, 2)), 0x03u);
      return true;
    } else if (f3 == 6u) {
      // c.sw
      uint32_t uimm = (CB(5, 5) << 6) | (CB(12, 10) << 3) | (CB(6, 6) << 2);
      *out = enc_s(uimm, CRP(CB(4, 2)), CRP(CB(9, 7)), 2u, 0x23u);
      return true;
    }
    return false;
  } else if (op == 1u) {
    // Quadrant 1
    if (f3 == 0u) {
      // c.nop / c.addi
      uint32_t rd = CB(11, 7);
      uint32_t imm = SEXT((CB(12, 12) << 5) | CB(6, 2), 6);
      *out = enc_i(imm, rd, 0u, rd, 0x13u);
      return true;
    } else if (f3 == 1u || f3 == 5u) {
      // c.jal (f3==1, rd=1) / c.j (f3==5, rd=0)
      uint32_t imm = SEXT((CB(12, 12) << 11) | (CB(8, 8) << 10) | (CB(10, 9) << 8) |
                          (CB(6, 6) << 7) | (CB(7, 7) << 6) | (CB(2, 2) << 5) |
                          (CB(11, 11) << 4) | (CB(5, 3) << 1), 12);
      *out = enc_j(imm, (f3 == 1u) ? 1u : 0u, 0x6fu);
      return true;
    } else if (f3 == 2u) {
      // c.li
      uint32_t rd = CB(11, 7);
      uint32_t imm = SEXT((CB(12, 12) << 5) | CB(6, 2), 6);
      *out = enc_i(imm, 0u, 0u, rd, 0x13u);
      return true;
    } else if (f3 == 3u) {
      uint32_t rd = CB(11, 7);
      if (rd == 2u) {
        // c.addi16sp
        uint32_t nzimm = SEXT((CB(12, 12) << 9) | (CB(4, 3) << 7) | (CB(5, 5) << 6) |
                              (CB(2, 2) << 5) | (CB(6, 6) << 4), 10);
        if (nzimm == 0u) return false;
        *out = enc_i(nzimm, 2u, 0u, 2u, 0x13u);
        return true;
      } else {
        // c.lui
        uint32_t nzimm = SEXT((CB(12, 12) << 5) | CB(6, 2), 6);
        if (nzimm == 0u) return false;
        *out = enc_u(nzimm, rd, 0x37u);
        return true;
      }
    } else if (f3 == 4u) {
      uint32_t f2 = CB(11, 10);
      uint32_t rd = CRP(CB(9, 7));
      if (f2 == 0u) {
        // c.srli
        if (CB(12, 12) != 0u) return false;
        *out = enc_i(CB(6, 2), rd, 5u, rd, 0x13u);
        return true;
      } else if (f2 == 1u) {
        // c.srai
        if (CB(12, 12) != 0u) return false;
        *out = enc_i(0x400u | CB(6, 2), rd, 5u, rd, 0x13u);
        return true;
      } else if (f2 == 2u) {
        // c.andi
        uint32_t imm = SEXT((CB(12, 12) << 5) | CB(6, 2), 6);
        *out = enc_i(imm, rd, 7u, rd, 0x13u);
        return true;
      } else {
        // c.sub / c.xor / c.or / c.and
        if (CB(12, 12) != 0u) return false;
        uint32_t rs2 = CRP(CB(4, 2));
        uint32_t op2 = CB(6, 5);
        if (op2 == 0u) *out = enc_r(0x20u, rs2, rd, 0u, rd, 0x33u);
        else if (op2 == 1u) *out = enc_r(0x00u, rs2, rd, 4u, rd, 0x33u);
        else if (op2 == 2u) *out = enc_r(0x00u, rs2, rd, 6u, rd, 0x33u);
        else *out = enc_r(0x00u, rs2, rd, 7u, rd, 0x33u);
        return true;
      }
    } else if (f3 == 6u || f3 == 7u) {
      // c.beqz / c.bnez
      uint32_t imm = SEXT((CB(12, 12) << 8) | (CB(6, 5) << 6) | (CB(2, 2) << 5) |
                          (CB(11, 10) << 3) | (CB(4, 3) << 1), 9);
      *out = enc_b(imm, 0u, CRP(CB(9, 7)), (f3 == 6u) ? 0u : 1u, 0x63u);
      return true;
    }
    return false;
  } else if (op == 2u) {
    // Quadrant 2
    if (f3 == 0u) {
      // c.slli
      if (CB(12, 12) != 0u) return false;
      uint32_t rd = CB(11, 7);
      *out = enc_i(CB(6, 2), rd, 1u, rd, 0x13u);
      return true;
    } else if (f3 == 2u) {
      // c.lwsp
      uint32_t rd = CB(11, 7);
      if (rd == 0u) return false;
      uint32_t uimm = (CB(3, 2) << 6) | (CB(12, 12) << 5) | (CB(6, 4) << 2);
      *out = enc_i(uimm, 2u, 2u, rd, 0x03u);
      return true;
    } else if (f3 == 4u) {
      uint32_t rd = CB(11, 7);
      uint32_t rs2 = CB(6, 2);
      if (CB(12, 12) == 0u) {
        if (rs2 == 0u) {
          // c.jr
          if (rd == 0u) return false;
          *out = enc_i(0u, rd, 0u, 0u, 0x67u);
          return true;
        } else {
          // c.mv
          *out = enc_r(0x00u, rs2, 0u, 0u, rd, 0x33u);
          return true;
        }
      } else {
        if (rs2 == 0u) {
          if (rd == 0u) {
            // c.ebreak
            *out = 0x00100073u;
            return true;
          } else {
            // c.jalr
            *out = enc_i(0u, rd, 0u, 1u, 0x67u);
            return true;
          }
        } else {
          // c.add
          *out = enc_r(0x00u, rs2, rd, 0u, rd, 0x33u);
          return true;
        }
      }
    } else if (f3 == 6u) {
      // c.swsp
      uint32_t uimm = (CB(8, 7) << 6) | (CB(12, 9) << 2);
      *out = enc_s(uimm, CB(6, 2), 2u, 2u, 0x23u);
      return true;
    }
    return false;
  }
  return false;
}

static void rv32_exec_amo(uint32_t funct5, int rd, word_t addr, word_t src2) {
  if (funct5 == 0x02u) {
    // lr.w
    if (addr & 3u) { rv32_set_trap(EXC_LOAD_MISALIGNED, addr); return; }
    paddr_t pa = 0;
    if (!rv32_mmu_translate(addr, MEM_TYPE_READ, &pa)) return;
    word_t val = 0;
    if (!rv32_paddr_read_checked(pa, 4, &val)) { rv32_set_trap(EXC_LOAD_ACCESS, addr); return; }
    cpu.lr_valid = true;
    cpu.lr_addr = pa;
    R(rd) = val;
    return;
  }
  if (funct5 == 0x03u) {
    // sc.w
    if (addr & 3u) { rv32_set_trap(EXC_STORE_MISALIGNED, addr); return; }
    paddr_t pa = 0;
    if (!rv32_mmu_translate(addr, MEM_TYPE_WRITE, &pa)) return;
    if (cpu.lr_valid && cpu.lr_addr == pa) {
      if (!rv32_paddr_write_checked(pa, 4, src2)) { rv32_set_trap(EXC_STORE_ACCESS, addr); return; }
      R(rd) = 0;
    } else {
      R(rd) = 1;
    }
    cpu.lr_valid = false;
    return;
  }
  // AMO read-modify-write
  if (addr & 3u) { rv32_set_trap(EXC_STORE_MISALIGNED, addr); return; }
  paddr_t pa = 0;
  if (!rv32_mmu_translate(addr, MEM_TYPE_WRITE, &pa)) return;
  word_t old = 0;
  if (!rv32_paddr_read_checked(pa, 4, &old)) { rv32_set_trap(EXC_STORE_ACCESS, addr); return; }
  word_t nv = old;
  switch (funct5) {
    case 0x01u: nv = src2; break;                                               // amoswap.w
    case 0x00u: nv = old + src2; break;                                         // amoadd.w
    case 0x04u: nv = old ^ src2; break;                                         // amoxor.w
    case 0x0cu: nv = old & src2; break;                                         // amoand.w
    case 0x08u: nv = old | src2; break;                                         // amoor.w
    case 0x10u: nv = ((sword_t)old < (sword_t)src2) ? old : src2; break;        // amomin.w
    case 0x14u: nv = ((sword_t)old > (sword_t)src2) ? old : src2; break;        // amomax.w
    case 0x18u: nv = (old < src2) ? old : src2; break;                          // amominu.w
    case 0x1cu: nv = (old > src2) ? old : src2; break;                          // amomaxu.w
    default: rv32_set_trap(EXC_ILLEGAL_INST, 0); return;
  }
  if (!rv32_paddr_write_checked(pa, 4, nv)) { rv32_set_trap(EXC_STORE_ACCESS, addr); return; }
  if (cpu.lr_valid && cpu.lr_addr == pa) cpu.lr_valid = false;
  R(rd) = old;
}

#else

static word_t csr_read(uint32_t addr) {
  switch (addr & 0xfff) {
    case 0x300: return cpu.csr.mstatus;
    case 0x301: return 0x40001010u; // misa: RV32EM
    case 0x304: return cpu.csr.mie;
    case 0x305: return cpu.csr.mtvec;
    case 0x340: return cpu.csr.mscratch;
    case 0x341: return cpu.csr.mepc;
    case 0x342: return cpu.csr.mcause;
    case 0x344: return cpu.csr.mip;
    case 0xb02: return (uint32_t)g_nr_guest_inst;
    case 0xb82: return (uint32_t)(g_nr_guest_inst >> 32);
    case 0xf11: return 0x79737978u; // mvendorid ("ysyx")
    case 0xf12: return 0x6d696368u; // marchid
    case 0xf14: return 0u;          // mhartid
    default:    return 0;
  }
}

static void csr_write(uint32_t addr, word_t val) {
  switch (addr & 0xfff) {
    case 0x300: cpu.csr.mstatus  = 0x1800u | (val & 0x88u); break;
    case 0x304: cpu.csr.mie      = val & 0x80u; break;
    case 0x305: cpu.csr.mtvec    = val & ~(word_t)3u; break;
    case 0x340: cpu.csr.mscratch = val; break;
    case 0x341: cpu.csr.mepc     = val & ~(word_t)3u; break;
    case 0x342: cpu.csr.mcause   = val; break;
    case 0x344: cpu.csr.mip      = val; break;
    default:    break;
  }
}

#endif // CONFIG_RV32_LINUX

static void decode_operand(Decode *s, int *rd, word_t *src1, word_t *src2, word_t *imm, int type) {
  uint32_t i = s->isa.inst;
  int rs1 = BITS(i, 19, 15);
  int rs2 = BITS(i, 24, 20);
  *rd     = BITS(i, 11, 7);
  switch (type) {
    case TYPE_R: src1R(); src2R();          break;
    case TYPE_I: src1R();          immI();  break;
    case TYPE_S: src1R(); src2R(); immS();  break;
    case TYPE_B: src1R(); src2R(); immB();  break;
    case TYPE_U:                   immU();  break;
    case TYPE_J:                   immJ();  break;
    case TYPE_N: break;
    default: panic("unsupported type = %d", type);
  }
}

static int decode_exec(Decode *s) {
  s->dnpc = s->snpc;

#define INSTPAT_INST(s) ((s)->isa.inst)
#define INSTPAT_MATCH(s, name, type, ... /* execute body */ ) { \
  int rd = 0; \
  word_t src1 = 0, src2 = 0, imm = 0; \
  decode_operand(s, &rd, &src1, &src2, &imm, concat(TYPE_, type)); \
  __VA_ARGS__ ; \
}

#ifdef CONFIG_RV32_LINUX
#define LOAD_CHECKED(rd_idx, expr) do { \
  word_t _v = (expr); \
  if (!cpu.trap_pending) R(rd_idx) = _v; \
} while (0)
#else
#define LOAD_CHECKED(rd_idx, expr) do { R(rd_idx) = (expr); } while (0)
#endif

  INSTPAT_START();
  // U-type
  INSTPAT("??????? ????? ????? ??? ????? 01101 11", lui    , U, R(rd) = imm);
  INSTPAT("??????? ????? ????? ??? ????? 00101 11", auipc  , U, R(rd) = s->pc + imm);

  // J / I jumps
  INSTPAT("??????? ????? ????? ??? ????? 11011 11", jal    , J, R(rd) = s->snpc; s->dnpc = s->pc + imm);
  INSTPAT("??????? ????? ????? 000 ????? 11001 11", jalr   , I, word_t t = s->snpc; s->dnpc = (src1 + imm) & ~(word_t)1; R(rd) = t);

  // B-type branches
  INSTPAT("??????? ????? ????? 000 ????? 11000 11", beq    , B, if (src1 == src2) s->dnpc = s->pc + imm);
  INSTPAT("??????? ????? ????? 001 ????? 11000 11", bne    , B, if (src1 != src2) s->dnpc = s->pc + imm);
  INSTPAT("??????? ????? ????? 100 ????? 11000 11", blt    , B, if ((sword_t)src1 <  (sword_t)src2) s->dnpc = s->pc + imm);
  INSTPAT("??????? ????? ????? 101 ????? 11000 11", bge    , B, if ((sword_t)src1 >= (sword_t)src2) s->dnpc = s->pc + imm);
  INSTPAT("??????? ????? ????? 110 ????? 11000 11", bltu   , B, if (src1 <  src2) s->dnpc = s->pc + imm);
  INSTPAT("??????? ????? ????? 111 ????? 11000 11", bgeu   , B, if (src1 >= src2) s->dnpc = s->pc + imm);

  // Loads
  INSTPAT("??????? ????? ????? 000 ????? 00000 11", lb     , I, LOAD_CHECKED(rd, SEXT(Mr(src1 + imm, 1), 8)));
  INSTPAT("??????? ????? ????? 001 ????? 00000 11", lh     , I, LOAD_CHECKED(rd, SEXT(Mr(src1 + imm, 2), 16)));
  INSTPAT("??????? ????? ????? 010 ????? 00000 11", lw     , I, LOAD_CHECKED(rd, Mr(src1 + imm, 4)));
  INSTPAT("??????? ????? ????? 100 ????? 00000 11", lbu    , I, LOAD_CHECKED(rd, Mr(src1 + imm, 1)));
  INSTPAT("??????? ????? ????? 101 ????? 00000 11", lhu    , I, LOAD_CHECKED(rd, Mr(src1 + imm, 2)));

  // Stores
  INSTPAT("??????? ????? ????? 000 ????? 01000 11", sb     , S, Mw(src1 + imm, 1, src2));
  INSTPAT("??????? ????? ????? 001 ????? 01000 11", sh     , S, Mw(src1 + imm, 2, src2));
  INSTPAT("??????? ????? ????? 010 ????? 01000 11", sw     , S, Mw(src1 + imm, 4, src2));

  // ALU immediate
  INSTPAT("??????? ????? ????? 000 ????? 00100 11", addi   , I, R(rd) = src1 + imm);
  INSTPAT("??????? ????? ????? 010 ????? 00100 11", slti   , I, R(rd) = ((sword_t)src1 < (sword_t)imm) ? 1 : 0);
  INSTPAT("??????? ????? ????? 011 ????? 00100 11", sltiu  , I, R(rd) = (src1 < imm) ? 1 : 0);
  INSTPAT("??????? ????? ????? 100 ????? 00100 11", xori   , I, R(rd) = src1 ^ imm);
  INSTPAT("??????? ????? ????? 110 ????? 00100 11", ori    , I, R(rd) = src1 | imm);
  INSTPAT("??????? ????? ????? 111 ????? 00100 11", andi   , I, R(rd) = src1 & imm);
  INSTPAT("0000000 ????? ????? 001 ????? 00100 11", slli   , I, R(rd) = src1 << (imm & 0x1f));
  INSTPAT("0000000 ????? ????? 101 ????? 00100 11", srli   , I, R(rd) = src1 >> (imm & 0x1f));
  INSTPAT("0100000 ????? ????? 101 ????? 00100 11", srai   , I, R(rd) = (word_t)((sword_t)src1 >> (imm & 0x1f)));

  // ALU register (RV32I)
  INSTPAT("0000000 ????? ????? 000 ????? 01100 11", add    , R, R(rd) = src1 + src2);
  INSTPAT("0100000 ????? ????? 000 ????? 01100 11", sub    , R, R(rd) = src1 - src2);
  INSTPAT("0000000 ????? ????? 001 ????? 01100 11", sll    , R, R(rd) = src1 << (src2 & 0x1f));
  INSTPAT("0000000 ????? ????? 010 ????? 01100 11", slt    , R, R(rd) = ((sword_t)src1 < (sword_t)src2) ? 1 : 0);
  INSTPAT("0000000 ????? ????? 011 ????? 01100 11", sltu   , R, R(rd) = (src1 < src2) ? 1 : 0);
  INSTPAT("0000000 ????? ????? 100 ????? 01100 11", xor    , R, R(rd) = src1 ^ src2);
  INSTPAT("0000000 ????? ????? 101 ????? 01100 11", srl    , R, R(rd) = src1 >> (src2 & 0x1f));
  INSTPAT("0100000 ????? ????? 101 ????? 01100 11", sra    , R, R(rd) = (word_t)((sword_t)src1 >> (src2 & 0x1f)));
  INSTPAT("0000000 ????? ????? 110 ????? 01100 11", or     , R, R(rd) = src1 | src2);
  INSTPAT("0000000 ????? ????? 111 ????? 01100 11", and    , R, R(rd) = src1 & src2);

  // RV32M
  INSTPAT("0000001 ????? ????? 000 ????? 01100 11", mul    , R, R(rd) = (word_t)((uint32_t)src1 * (uint32_t)src2));
  INSTPAT("0000001 ????? ????? 001 ????? 01100 11", mulh   , R, R(rd) = (word_t)(((int64_t)(int32_t)src1 * (int64_t)(int32_t)src2) >> 32));
  INSTPAT("0000001 ????? ????? 010 ????? 01100 11", mulhsu , R, R(rd) = (word_t)(((int64_t)(int32_t)src1 * (uint64_t)(uint32_t)src2) >> 32));
  INSTPAT("0000001 ????? ????? 011 ????? 01100 11", mulhu  , R, R(rd) = (word_t)(((uint64_t)(uint32_t)src1 * (uint64_t)(uint32_t)src2) >> 32));
  INSTPAT("0000001 ????? ????? 100 ????? 01100 11", div    , R,
    int32_t a = (int32_t)src1, b = (int32_t)src2;
    R(rd) = (b == 0) ? (word_t)-1 : (a == INT32_MIN && b == -1) ? (word_t)INT32_MIN : (word_t)(a / b));
  INSTPAT("0000001 ????? ????? 101 ????? 01100 11", divu   , R,
    R(rd) = (src2 == 0) ? ~(word_t)0 : (word_t)((uint32_t)src1 / (uint32_t)src2));
  INSTPAT("0000001 ????? ????? 110 ????? 01100 11", rem    , R,
    int32_t a = (int32_t)src1, b = (int32_t)src2;
    R(rd) = (b == 0) ? (word_t)a : (a == INT32_MIN && b == -1) ? 0 : (word_t)(a % b));
  INSTPAT("0000001 ????? ????? 111 ????? 01100 11", remu   , R,
    R(rd) = (src2 == 0) ? src1 : (word_t)((uint32_t)src1 % (uint32_t)src2));

#ifdef CONFIG_RV32_LINUX
  // RV32A atomics (lr.w, sc.w, amo*.w)
  INSTPAT("00010 ?? 00000 ????? 010 ????? 01011 11", lr_w   , R, rv32_exec_amo(0x02u, rd, src1, src2));
  INSTPAT("00011 ?? ????? ????? 010 ????? 01011 11", sc_w   , R, rv32_exec_amo(0x03u, rd, src1, src2));
  INSTPAT("00001 ?? ????? ????? 010 ????? 01011 11", amoswap, R, rv32_exec_amo(0x01u, rd, src1, src2));
  INSTPAT("00000 ?? ????? ????? 010 ????? 01011 11", amoadd , R, rv32_exec_amo(0x00u, rd, src1, src2));
  INSTPAT("00100 ?? ????? ????? 010 ????? 01011 11", amoxor , R, rv32_exec_amo(0x04u, rd, src1, src2));
  INSTPAT("01100 ?? ????? ????? 010 ????? 01011 11", amoand , R, rv32_exec_amo(0x0cu, rd, src1, src2));
  INSTPAT("01000 ?? ????? ????? 010 ????? 01011 11", amoor  , R, rv32_exec_amo(0x08u, rd, src1, src2));
  INSTPAT("10000 ?? ????? ????? 010 ????? 01011 11", amomin , R, rv32_exec_amo(0x10u, rd, src1, src2));
  INSTPAT("10100 ?? ????? ????? 010 ????? 01011 11", amomax , R, rv32_exec_amo(0x14u, rd, src1, src2));
  INSTPAT("11000 ?? ????? ????? 010 ????? 01011 11", amominu, R, rv32_exec_amo(0x18u, rd, src1, src2));
  INSTPAT("11100 ?? ????? ????? 010 ????? 01011 11", amomaxu, R, rv32_exec_amo(0x1cu, rd, src1, src2));
#endif

  // Fence (NOP)
  INSTPAT("??????? ????? ????? 000 ????? 00011 11", fence  , N, (void)0);
  INSTPAT("??????? ????? ????? 001 ????? 00011 11", fence_i, N, (void)0);

#ifdef CONFIG_RV32_LINUX
  // Zicsr with full privilege / RO / unimplemented CSR trap semantics
  INSTPAT("??????? ????? ????? 001 ????? 11100 11", csrrw  , I,
    uint32_t c = BITS(s->isa.inst, 31, 20);
    word_t t = 0;
    if ((rd != 0 && !rv32_csr_read(c, &t)) || !rv32_csr_write(c, src1)) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else if (rd != 0) {
      R(rd) = t;
    });
  INSTPAT("??????? ????? ????? 010 ????? 11100 11", csrrs  , I,
    uint32_t c = BITS(s->isa.inst, 31, 20);
    uint32_t rs1_idx = BITS(s->isa.inst, 19, 15);
    word_t t = 0;
    if (!rv32_csr_read(c, &t) || (rs1_idx != 0 && !rv32_csr_write(c, rv32_csr_rmw_base(c, t) | src1))) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      R(rd) = t;
    });
  INSTPAT("??????? ????? ????? 011 ????? 11100 11", csrrc  , I,
    uint32_t c = BITS(s->isa.inst, 31, 20);
    uint32_t rs1_idx = BITS(s->isa.inst, 19, 15);
    word_t t = 0;
    if (!rv32_csr_read(c, &t) || (rs1_idx != 0 && !rv32_csr_write(c, rv32_csr_rmw_base(c, t) & ~src1))) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      R(rd) = t;
    });
  INSTPAT("??????? ????? ????? 101 ????? 11100 11", csrrwi , N,
    uint32_t c = BITS(s->isa.inst, 31, 20);
    word_t z = BITS(s->isa.inst, 19, 15);
    word_t t = 0;
    if ((rd != 0 && !rv32_csr_read(c, &t)) || !rv32_csr_write(c, z)) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else if (rd != 0) {
      R(rd) = t;
    });
  INSTPAT("??????? ????? ????? 110 ????? 11100 11", csrrsi , N,
    uint32_t c = BITS(s->isa.inst, 31, 20);
    word_t z = BITS(s->isa.inst, 19, 15);
    word_t t = 0;
    if (!rv32_csr_read(c, &t) || (z != 0 && !rv32_csr_write(c, rv32_csr_rmw_base(c, t) | z))) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      R(rd) = t;
    });
  INSTPAT("??????? ????? ????? 111 ????? 11100 11", csrrci , N,
    uint32_t c = BITS(s->isa.inst, 31, 20);
    word_t z = BITS(s->isa.inst, 19, 15);
    word_t t = 0;
    if (!rv32_csr_read(c, &t) || (z != 0 && !rv32_csr_write(c, rv32_csr_rmw_base(c, t) & ~z))) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      R(rd) = t;
    });

  // Privileged / System instructions
  INSTPAT("0000000 00000 00000 000 00000 11100 11", ecall  , N,
    word_t cause = (cpu.priv == PRIV_U) ? EXC_ECALL_U :
                   (cpu.priv == PRIV_S) ? EXC_ECALL_S : EXC_ECALL_M;
    rv32_set_trap(cause, 0));
  INSTPAT("0000000 00001 00000 000 00000 11100 11", ebreak , N,
    rv32_set_trap(EXC_BREAKPOINT, s->pc));
  INSTPAT("0011000 00010 00000 000 00000 11100 11", mret   , N,
    if (cpu.priv != PRIV_M) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      cpu.lr_valid = false;
      uint8_t mpp = (uint8_t)((cpu.csr.mstatus >> MSTATUS_MPP_SHIFT) & 3u);
      word_t mpie = (cpu.csr.mstatus & MSTATUS_MPIE) ? 1u : 0u;
      cpu.csr.mstatus &= ~(MSTATUS_MIE | MSTATUS_MPIE | MSTATUS_MPP_MASK);
      if (mpie) cpu.csr.mstatus |= MSTATUS_MIE;
      cpu.csr.mstatus |= MSTATUS_MPIE; // MPIE = 1, MPP = U(0)
      if (mpp != PRIV_M) cpu.csr.mstatus &= ~MSTATUS_MPRV;
      cpu.priv = (mpp == 2u) ? PRIV_U : mpp;
      s->dnpc = cpu.csr.mepc & ~(word_t)1u;
    });
  INSTPAT("0001000 00010 00000 000 00000 11100 11", sret   , N,
    if (cpu.priv < PRIV_S || (cpu.priv == PRIV_S && (cpu.csr.mstatus & MSTATUS_TSR))) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      cpu.lr_valid = false;
      uint8_t spp = (cpu.csr.mstatus & MSTATUS_SPP) ? 1u : 0u;
      word_t spie = (cpu.csr.mstatus & MSTATUS_SPIE) ? 1u : 0u;
      cpu.csr.mstatus &= ~(MSTATUS_SIE | MSTATUS_SPIE | MSTATUS_SPP | MSTATUS_MPRV);
      if (spie) cpu.csr.mstatus |= MSTATUS_SIE;
      cpu.csr.mstatus |= MSTATUS_SPIE; // SPIE = 1, SPP = U(0)
      cpu.priv = spp ? PRIV_S : PRIV_U;
      s->dnpc = cpu.csr.sepc & ~(word_t)1u;
    });
  INSTPAT("0001000 00101 00000 000 00000 11100 11", wfi    , N,
    if (cpu.priv < PRIV_M && (cpu.csr.mstatus & MSTATUS_TW)) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      IFDEF(CONFIG_DEVICE, linux_soc_wfi());
    });
  INSTPAT("0001001 ????? ????? 000 00000 11100 11", sfence , N,
    if (cpu.priv == PRIV_U || (cpu.priv == PRIV_S && (cpu.csr.mstatus & MSTATUS_TVM))) {
      rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst);
    } else {
      rv32_tlb_flush();
    });
  INSTPAT("??????? ????? ????? ??? ????? ????? ??", inv    , N,
    rv32_set_trap(EXC_ILLEGAL_INST, s->isa.inst));
#else
  // Zicsr (Stage E/D/C/B RV32EM path - untouched)
  INSTPAT("??????? ????? ????? 001 ????? 11100 11", csrrw  , I,
    uint32_t c = BITS(s->isa.inst, 31, 20); word_t t = csr_read(c); csr_write(c, src1); R(rd) = t);
  INSTPAT("??????? ????? ????? 010 ????? 11100 11", csrrs  , I,
    uint32_t c = BITS(s->isa.inst, 31, 20); word_t t = csr_read(c); if (BITS(s->isa.inst, 19, 15)) csr_write(c, t | src1); R(rd) = t);
  INSTPAT("??????? ????? ????? 011 ????? 11100 11", csrrc  , I,
    uint32_t c = BITS(s->isa.inst, 31, 20); word_t t = csr_read(c); if (BITS(s->isa.inst, 19, 15)) csr_write(c, t & ~src1); R(rd) = t);
  INSTPAT("??????? ????? ????? 101 ????? 11100 11", csrrwi , N,
    uint32_t c = BITS(s->isa.inst, 31, 20); word_t z = BITS(s->isa.inst, 19, 15); word_t t = csr_read(c); csr_write(c, z); R(rd) = t);
  INSTPAT("??????? ????? ????? 110 ????? 11100 11", csrrsi , N,
    uint32_t c = BITS(s->isa.inst, 31, 20); word_t z = BITS(s->isa.inst, 19, 15); word_t t = csr_read(c); if (z) csr_write(c, t | z); R(rd) = t);
  INSTPAT("??????? ????? ????? 111 ????? 11100 11", csrrci , N,
    uint32_t c = BITS(s->isa.inst, 31, 20); word_t z = BITS(s->isa.inst, 19, 15); word_t t = csr_read(c); if (z) csr_write(c, t & ~z); R(rd) = t);

  // System (Stage E/D/C/B RV32EM path - untouched)
  INSTPAT("0000000 00000 00000 000 00000 11100 11", ecall  , N, s->dnpc = isa_raise_intr(11, s->pc));
  INSTPAT("0011000 00010 00000 000 00000 11100 11", mret   , N,
    word_t mpie = (cpu.csr.mstatus >> 7) & 1u;
    cpu.csr.mstatus = (cpu.csr.mstatus & ~((1u << 3) | (1u << 7) | (3u << 11))) | (mpie << 3) | (1u << 7) | (3u << 11);
    s->dnpc = cpu.csr.mepc);
  INSTPAT("0000000 00001 00000 000 00000 11100 11", ebreak , N, NEMUTRAP(s->pc, R(10)));
  INSTPAT("??????? ????? ????? ??? ????? ????? ??", inv    , N, INV(s->pc));
#endif
  INSTPAT_END();

  R(0) = 0;

  return 0;
}

int isa_exec_once(Decode *s) {
#ifdef CONFIG_RV32_LINUX
#ifndef CONFIG_TARGET_SHARE
  // 1. Check pending enabled asynchronous interrupts before instruction fetch
  //    (In DiffTest REF shared library mode, DUT injects async IRQs solely via difftest_raise_intr)
  word_t intr = isa_query_intr();
  if (unlikely(intr != INTR_EMPTY)) {
    s->dnpc = isa_raise_intr_tval(intr, s->pc, 0);
    return 0;
  }
#endif

  cpu.trap_pending = false;

  // 2. Instruction fetch alignment check (IALIGN = 16 for RVC)
  if (unlikely(s->pc & 1u)) {
    s->dnpc = isa_raise_intr_tval(EXC_INST_MISALIGNED, s->pc, s->pc);
    return 0;
  }

  // 3. Fetch lower 16 bits
  uint16_t lo16 = (uint16_t)vaddr_ifetch(s->pc, 2);
  if (unlikely(cpu.trap_pending)) {
    s->dnpc = isa_raise_intr_tval(cpu.trap_cause, s->pc, cpu.trap_tval);
    return 0;
  }

  uint32_t raw_inst = lo16;
  if ((lo16 & 3u) != 3u) {
    // 16-bit compressed RV32C instruction
    s->snpc = s->pc + 2;
    uint32_t expanded = 0;
    if (!rv32c_expand(lo16, &expanded)) {
      s->dnpc = isa_raise_intr_tval(EXC_ILLEGAL_INST, s->pc, lo16);
      return 0;
    }
    s->isa.inst = expanded;
  } else {
    // 32-bit instruction: fetch upper 16 bits separately (handles cross-page fetch!)
    uint16_t hi16 = (uint16_t)vaddr_ifetch(s->pc + 2, 2);
    if (unlikely(cpu.trap_pending)) {
      s->dnpc = isa_raise_intr_tval(cpu.trap_cause, s->pc, cpu.trap_tval);
      return 0;
    }
    raw_inst = (uint32_t)lo16 | ((uint32_t)hi16 << 16);
    s->snpc = s->pc + 4;
    s->isa.inst = raw_inst;
  }

  // 4. Decode and execute
  decode_exec(s);
  if (unlikely(cpu.trap_pending)) {
    // Preserve raw 16-bit encoding in tval if compressed instruction trapped as illegal
    word_t tval = (cpu.trap_cause == EXC_ILLEGAL_INST) ? raw_inst : cpu.trap_tval;
    s->dnpc = isa_raise_intr_tval(cpu.trap_cause, s->pc, tval);
  }
  return 0;
#else
  s->isa.inst = inst_fetch(&s->snpc, 4);
  return decode_exec(s);
#endif
}
