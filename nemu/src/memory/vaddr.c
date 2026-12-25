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
#include <memory/paddr.h>
#ifdef CONFIG_RV32_LINUX
#include <rv32_linux.h>

static word_t rv32_vaddr_read_impl(vaddr_t addr, int len, int type) {
  word_t acc_cause = (type == MEM_TYPE_IFETCH) ? EXC_INST_ACCESS : EXC_LOAD_ACCESS;
  // Fast path: access does not cross a 4 KB page boundary
  if (likely(((addr & 0xfffu) + (uint32_t)len) <= 0x1000u)) {
    paddr_t pa = 0;
    if (!rv32_mmu_translate(addr, type, &pa)) return 0;
    word_t val = 0;
    if (!rv32_paddr_read_checked(pa, len, &val)) {
      rv32_set_trap(acc_cause, addr);
      return 0;
    }
    return val;
  }
  // Slow path: cross-page read byte-by-byte
  word_t val = 0;
  for (int i = 0; i < len; i++) {
    paddr_t pa = 0;
    if (!rv32_mmu_translate(addr + (vaddr_t)i, type, &pa)) return 0;
    word_t b = 0;
    if (!rv32_paddr_read_checked(pa, 1, &b)) {
      rv32_set_trap(acc_cause, addr + (vaddr_t)i);
      return 0;
    }
    val |= (b & 0xffu) << (i * 8);
  }
  return val;
}

word_t vaddr_ifetch(vaddr_t addr, int len) {
  return rv32_vaddr_read_impl(addr, len, MEM_TYPE_IFETCH);
}

word_t vaddr_read(vaddr_t addr, int len) {
  return rv32_vaddr_read_impl(addr, len, MEM_TYPE_READ);
}

void vaddr_write(vaddr_t addr, int len, word_t data) {
  // Fast path: access does not cross a 4 KB page boundary
  if (likely(((addr & 0xfffu) + (uint32_t)len) <= 0x1000u)) {
    paddr_t pa = 0;
    if (!rv32_mmu_translate(addr, MEM_TYPE_WRITE, &pa)) return;
    if (!rv32_paddr_write_checked(pa, len, data)) {
      rv32_set_trap(EXC_STORE_ACCESS, addr);
      return;
    }
    if (cpu.lr_valid &&
        ((uint64_t)pa + (uint64_t)(uint32_t)len > (uint64_t)cpu.lr_addr) &&
        ((uint64_t)pa < (uint64_t)cpu.lr_addr + 4ULL)) {
      cpu.lr_valid = false;
    }
    return;
  }
  // Slow path: validate all bytes before committing any write (atomic on fault)
  paddr_t pas[8];
  for (int i = 0; i < len; i++) {
    if (!rv32_mmu_translate(addr + (vaddr_t)i, MEM_TYPE_WRITE, &pas[i])) return;
    if (!rv32_paddr_is_valid(pas[i], 1)) {
      rv32_set_trap(EXC_STORE_ACCESS, addr + (vaddr_t)i);
      return;
    }
  }
  for (int i = 0; i < len; i++) {
    rv32_paddr_write_checked(pas[i], 1, (data >> (i * 8)) & 0xffu);
    if (cpu.lr_valid && ((pas[i] & ~(paddr_t)3u) == (cpu.lr_addr & ~(paddr_t)3u))) {
      cpu.lr_valid = false;
    }
  }
}

#else

word_t vaddr_ifetch(vaddr_t addr, int len) {
  return paddr_read(addr, len);
}

word_t vaddr_read(vaddr_t addr, int len) {
  return paddr_read(addr, len);
}

void vaddr_write(vaddr_t addr, int len, word_t data) {
  paddr_write(addr, len, data);
}

#endif
