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

#include <memory/host.h>
#include <memory/paddr.h>
#include <device/mmio.h>
#include <isa.h>
#ifdef CONFIG_RV32_LINUX
#include <cpu/cpu.h>
#include <rv32_linux.h>
#include <utils.h>
#ifdef CONFIG_DEVICE
bool mmio_has_addr(paddr_t addr, int len);
#endif
static paddr_t rv32_tohost_addr = 0;
void rv32_set_tohost(paddr_t addr) { rv32_tohost_addr = addr; }
#endif

#if   defined(CONFIG_PMEM_MALLOC)
static uint8_t *pmem = NULL;
#else // CONFIG_PMEM_GARRAY
static uint8_t pmem[CONFIG_MSIZE] PG_ALIGN = {};
#endif

uint8_t* guest_to_host(paddr_t paddr) { return pmem + paddr - CONFIG_MBASE; }
paddr_t host_to_guest(uint8_t *haddr) { return haddr - pmem + CONFIG_MBASE; }

static word_t pmem_read(paddr_t addr, int len) {
  word_t ret = host_read(guest_to_host(addr), len);
  return ret;
}

static void pmem_write(paddr_t addr, int len, word_t data) {
  host_write(guest_to_host(addr), len, data);
}

static void out_of_bound(paddr_t addr) {
  panic("address = " FMT_PADDR " is out of bound of pmem [" FMT_PADDR ", " FMT_PADDR "] at pc = " FMT_WORD,
      addr, PMEM_LEFT, PMEM_RIGHT, cpu.pc);
}

void init_mem() {
#if   defined(CONFIG_PMEM_MALLOC)
  pmem = malloc(CONFIG_MSIZE);
  assert(pmem);
#endif
  IFDEF(CONFIG_MEM_RANDOM, memset(pmem, rand(), CONFIG_MSIZE));
  Log("physical memory area [" FMT_PADDR ", " FMT_PADDR "]", PMEM_LEFT, PMEM_RIGHT);
}

static inline bool in_pmem_range(paddr_t addr, int len) {
  if (len <= 0 || (uint32_t)len > CONFIG_MSIZE) return false;
  paddr_t off = addr - CONFIG_MBASE;
  return off < CONFIG_MSIZE && (paddr_t)len <= (paddr_t)CONFIG_MSIZE - off;
}

#ifdef CONFIG_RV32_LINUX
bool rv32_paddr_is_valid(paddr_t addr, int len) {
  if (likely(in_pmem_range(addr, len))) return true;
#ifdef CONFIG_DEVICE
  if (mmio_has_addr(addr, len)) return true;
#endif
  return false;
}

bool rv32_paddr_read_checked(paddr_t addr, int len, word_t *out) {
  if (likely(in_pmem_range(addr, len))) {
    *out = pmem_read(addr, len);
    return true;
  }
#ifdef CONFIG_DEVICE
  if (mmio_has_addr(addr, len)) {
    *out = mmio_read(addr, len);
    return true;
  }
#endif
  return false;
}

bool rv32_paddr_write_checked(paddr_t addr, int len, word_t data) {
  if (unlikely(rv32_tohost_addr != 0 && addr == rv32_tohost_addr && data != 0)) {
    if (likely(in_pmem_range(addr, len))) pmem_write(addr, len, data);
    if (data == 1) {
      set_nemu_state(NEMU_END, cpu.pc, 0);
    } else {
      set_nemu_state(NEMU_END, cpu.pc, (int)(data >> 1));
    }
    return true;
  }
  if (likely(in_pmem_range(addr, len))) {
    pmem_write(addr, len, data);
    return true;
  }
#ifdef CONFIG_DEVICE
  if (mmio_has_addr(addr, len)) {
    mmio_write(addr, len, data);
    return true;
  }
#endif
  return false;
}
#endif

word_t paddr_read(paddr_t addr, int len) {
  if (likely(in_pmem_range(addr, len))) return pmem_read(addr, len);
  IFDEF(CONFIG_DEVICE, return mmio_read(addr, len));
  out_of_bound(addr);
  return 0;
}

void paddr_write(paddr_t addr, int len, word_t data) {
  if (likely(in_pmem_range(addr, len))) { pmem_write(addr, len, data); return; }
  IFDEF(CONFIG_DEVICE, mmio_write(addr, len, data); return);
  out_of_bound(addr);
}
