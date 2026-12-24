#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <random>
#include <vector>

#include "verilated.h"
#include "Vrv32e_npc.h"

static constexpr uint32_t kPmemBase = 0x80000000u;
static constexpr uint32_t kPmemSize = 128u * 1024u * 1024u;
static constexpr uint32_t kUartData = 0x10000000u;
static constexpr uint32_t kUartStatus = 0x10000004u;
static constexpr uint32_t kTimerLo = 0x20000000u;
static constexpr uint32_t kTimerHi = 0x20000004u;
static constexpr uint32_t kKbdAddr = 0xa0000060u;
static constexpr uint32_t kVgaCtlAddr = 0xa0000100u;
static constexpr uint32_t kVgaSyncAddr = 0xa0000104u;
static constexpr uint32_t kFbBase = 0xa1000000u;
static constexpr uint32_t kVgaWidth = 400u;
static constexpr uint32_t kVgaHeight = 300u;
static constexpr uint32_t kFbSize = kVgaWidth * kVgaHeight * 4u;
static constexpr uint64_t kDefaultMaxCycles = 500000000ull;
static constexpr size_t kIRingSize = 16;

enum { kDiffTestToDut = 0, kDiffTestToRef = 1 };

struct Riscv32eState {
  uint32_t gpr[16];
  uint32_t pc;
};

static_assert(sizeof(Riscv32eState) == 68, "Riscv32eState must match NEMU RV32E DIFFTEST_REG_SIZE");

struct IRingEntry {
  uint32_t pc;
  uint32_t inst;
  bool valid;
};

struct DiffTestApi {
  void* handle = nullptr;
  void (*memcpy_fn)(uint32_t addr, void* buf, size_t n, bool direction) = nullptr;
  void (*regcpy_fn)(void* dut, bool direction) = nullptr;
  void (*exec_fn)(uint64_t n) = nullptr;
  void (*init_fn)(int port) = nullptr;
  bool enabled = false;
};

static std::vector<uint8_t> pmem;
static std::vector<uint8_t> g_fb;
static size_t g_img_size = 0;
static uint64_t g_cycles = 0;
static uint64_t g_insts = 0;
static uint64_t g_fb_syncs = 0;
static bool g_print_gpu = false;
static std::mt19937 g_rng(0x12345678u);
static uint64_t g_status_cycle = ~0ull;
static uint32_t g_status_value = 0;
static bool g_mmio_pending = false;
static IRingEntry g_iring[kIRingSize] = {};
static size_t g_iring_idx = 0;
static DiffTestApi g_diff;

static bool in_pmem(const uint32_t addr, const uint32_t len) {
  return addr >= kPmemBase && static_cast<uint64_t>(addr - kPmemBase) + len <= kPmemSize;
}

static bool in_fb(const uint32_t addr, const uint32_t len) {
  return addr >= kFbBase && static_cast<uint64_t>(addr - kFbBase) + len <= kFbSize;
}

static uint32_t mem_read(const uint32_t addr, const uint32_t len) {
  if (addr == kUartStatus) {
    if (g_status_cycle != g_cycles) {
      g_status_cycle = g_cycles;
      g_status_value = (g_rng() & 7u) == 0u ? 1u : 0u;
    }
    return g_status_value;
  }
  if (addr == kTimerLo) return static_cast<uint32_t>(g_cycles / 100u);
  if (addr == kTimerHi) return static_cast<uint32_t>((g_cycles / 100u) >> 32);
  if (addr >= kKbdAddr && addr < kKbdAddr + 4u) return 0u;
  if (addr == kVgaCtlAddr) return (kVgaWidth << 16) | kVgaHeight;
  if (addr == kVgaSyncAddr) return 0u;
  if (in_fb(addr, len)) {
    const uint32_t off = addr - kFbBase;
    uint32_t val = 0;
    for (uint32_t i = 0; i < len; ++i) {
      val |= static_cast<uint32_t>(g_fb[off + i]) << (8u * i);
    }
    return val;
  }
  if (in_pmem(addr, len)) {
    const uint32_t off = addr - kPmemBase;
    uint32_t val = 0;
    for (uint32_t i = 0; i < len; ++i) {
      val |= static_cast<uint32_t>(pmem[off + i]) << (8u * i);
    }
    return val;
  }
  return 0;
}

static void mem_write(const uint32_t addr, const uint32_t len, const uint32_t data) {
  if (addr == kUartData) {
    std::fputc(static_cast<int>(data & 0xffu), stderr);
    return;
  }
  if (addr == kVgaSyncAddr) {
    if (data != 0u) ++g_fb_syncs;
    return;
  }
  if (addr >= kVgaCtlAddr && addr < kVgaCtlAddr + 8u) return;
  if (addr >= kKbdAddr && addr < kKbdAddr + 4u) return;
  if (in_fb(addr, len)) {
    const uint32_t off = addr - kFbBase;
    for (uint32_t i = 0; i < len; ++i) {
      g_fb[off + i] = static_cast<uint8_t>(data >> (8u * i));
    }
    return;
  }
  if (in_pmem(addr, len)) {
    const uint32_t off = addr - kPmemBase;
    for (uint32_t i = 0; i < len; ++i) {
      pmem[off + i] = static_cast<uint8_t>(data >> (8u * i));
    }
  }
}

static bool load_image(const char* const path) {
  std::FILE* const fp = std::fopen(path, "rb");
  if (fp == nullptr) {
    std::fprintf(stderr, "cannot open image: %s\n", path);
    return false;
  }
  std::fseek(fp, 0, SEEK_END);
  const long size = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (size < 0 || static_cast<unsigned long>(size) > kPmemSize) {
    std::fprintf(stderr, "bad image size: %ld\n", size);
    std::fclose(fp);
    return false;
  }
  const size_t n = std::fread(pmem.data(), 1, static_cast<size_t>(size), fp);
  std::fclose(fp);
  g_img_size = n;
  return n == static_cast<size_t>(size);
}

static void iring_push(const uint32_t pc, const uint32_t inst) {
  g_iring[g_iring_idx] = {pc, inst, true};
  g_iring_idx = (g_iring_idx + 1) % kIRingSize;
}

static void iring_dump() {
  std::fprintf(stderr, "=== Last %zu retired instructions (iringbuf) ===\n", kIRingSize);
  for (size_t i = 0; i < kIRingSize; ++i) {
    const size_t idx = (g_iring_idx + i) % kIRingSize;
    if (!g_iring[idx].valid) continue;
    const bool is_last = (i + 1 == kIRingSize) || !g_iring[(idx + 1) % kIRingSize].valid;
    std::fprintf(stderr, "  %s pc=0x%08x inst=0x%08x\n",
                 is_last ? "-->" : "   ", g_iring[idx].pc, g_iring[idx].inst);
  }
}

static bool is_mcycle_csr_inst(const uint32_t inst) {
  const uint32_t opcode = inst & 0x7fu;
  const uint32_t funct3 = (inst >> 12) & 0x7u;
  const uint32_t csr = (inst >> 20) & 0xfffu;
  return opcode == 0x73u && funct3 != 0u && (csr == 0xb00u || csr == 0xb80u);
}

static bool init_difftest(const char* const so_path) {
  g_diff.handle = dlopen(so_path, RTLD_LAZY);
  if (g_diff.handle == nullptr) {
    std::fprintf(stderr, "dlopen(%s) failed: %s\n", so_path, dlerror());
    return false;
  }
  g_diff.memcpy_fn = reinterpret_cast<decltype(g_diff.memcpy_fn)>(dlsym(g_diff.handle, "difftest_memcpy"));
  g_diff.regcpy_fn = reinterpret_cast<decltype(g_diff.regcpy_fn)>(dlsym(g_diff.handle, "difftest_regcpy"));
  g_diff.exec_fn   = reinterpret_cast<decltype(g_diff.exec_fn)>(dlsym(g_diff.handle, "difftest_exec"));
  g_diff.init_fn   = reinterpret_cast<decltype(g_diff.init_fn)>(dlsym(g_diff.handle, "difftest_init"));
  if (!g_diff.memcpy_fn || !g_diff.regcpy_fn || !g_diff.exec_fn || !g_diff.init_fn) {
    std::fprintf(stderr, "missing difftest symbol in %s\n", so_path);
    return false;
  }
  g_diff.init_fn(0);
  g_diff.memcpy_fn(kPmemBase, pmem.data(), g_img_size, kDiffTestToRef);
  Riscv32eState init_state{};
  init_state.pc = kPmemBase;
  g_diff.regcpy_fn(&init_state, kDiffTestToRef);
  g_diff.enabled = true;
  return true;
}

static Riscv32eState capture_dut_state(const Vrv32e_npc* const top) {
  Riscv32eState s{};
  for (int r = 0; r < 16; ++r) {
    s.gpr[r] = static_cast<uint32_t>(top->dbg_gprs[r]);
  }
  s.pc = static_cast<uint32_t>(top->dbg_pc);
  return s;
}

static void single_cycle(Vrv32e_npc* const top) {
  top->clock = 0;
  top->eval();
  const bool ifu_req = top->io_ifu_reqValid;
  const uint32_t ifu_addr = top->io_ifu_addr;
  const bool lsu_req = top->io_lsu_reqValid;
  const uint32_t lsu_addr = top->io_lsu_addr;
  const uint32_t lsu_len = 1u << (top->io_lsu_size & 3u);
  const bool lsu_wen = top->io_lsu_wen;
  const uint32_t lsu_wdata = top->io_lsu_wdata;
  top->clock = 1;
  top->eval();
  ++g_cycles;
  top->io_ifu_respValid = 0;
  top->io_lsu_respValid = 0;
  if (ifu_req) {
    top->io_ifu_respValid = 1;
    top->io_ifu_rdata = mem_read(ifu_addr, 4u);
  }
  if (lsu_req) {
    if (!in_pmem(lsu_addr, lsu_len)) {
      g_mmio_pending = true;
    }
    if (lsu_wen) mem_write(lsu_addr, lsu_len, lsu_wdata);
    top->io_lsu_respValid = 1;
    top->io_lsu_rdata = lsu_wen ? 0u : mem_read(lsu_addr, lsu_len);
  }
}

int main(int argc, char** argv) {
  const char* image = nullptr;
  const char* diff_so = nullptr;
  uint64_t max_cycles = kDefaultMaxCycles;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strcmp(argv[i], "--diff") == 0 && i + 1 < argc) {
      diff_so = argv[++i];
    } else if (std::strncmp(argv[i], "--diff=", 7) == 0) {
      diff_so = argv[i] + 7;
    } else if (std::strcmp(argv[i], "--print-gpu") == 0) {
      g_print_gpu = true;
    } else if (image == nullptr) {
      image = argv[i];
    }
  }
  if (image == nullptr) {
    std::fprintf(stderr, "Usage: %s <image.bin> [--max-cycles N] [--diff <nemu-so>] [--print-gpu]\n", argv[0]);
    return 2;
  }

  pmem.assign(kPmemSize, 0);
  g_fb.assign(kFbSize, 0);
  if (!load_image(image)) return 2;
  if (diff_so != nullptr && !init_difftest(diff_so)) return 2;

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vrv32e_npc* const top = new Vrv32e_npc{contextp};
  top->io_ifu_respValid = 0;
  top->io_ifu_rdata = 0;
  top->io_lsu_respValid = 0;
  top->io_lsu_rdata = 0;
  top->clock = 0;
  top->reset = 1;
  top->eval();
  for (int i = 0; i < 10; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;
  g_cycles = 0;
  g_insts = 0;
  g_fb_syncs = 0;
  g_status_cycle = ~0ull;
  g_mmio_pending = false;

  bool trapped = false;
  bool diff_failed = false;
  uint32_t trap_code = 0;
  uint32_t trap_pc = 0;

  for (uint64_t i = 0; i < max_cycles; ++i) {
    single_cycle(top);
    if (top->dbg_retire) {
      ++g_insts;
      const uint32_t retired_pc = static_cast<uint32_t>(top->dbg_retire_pc);
      const uint32_t retired_inst = static_cast<uint32_t>(top->dbg_inst);
      iring_push(retired_pc, retired_inst);

      if (top->dbg_halted) {
        trapped = true;
        trap_code = static_cast<uint32_t>(top->dbg_gprs[10]);
        trap_pc = retired_pc;
        break;
      }

      if (g_diff.enabled) {
        Riscv32eState dut_state = capture_dut_state(top);
        if (g_mmio_pending || is_mcycle_csr_inst(retired_inst)) {
          g_diff.regcpy_fn(&dut_state, kDiffTestToRef);
        } else {
          g_diff.exec_fn(1);
          Riscv32eState ref_state{};
          g_diff.regcpy_fn(&ref_state, kDiffTestToDut);
          bool mismatch = (ref_state.pc != dut_state.pc);
          for (int r = 0; r < 16; ++r) {
            if (ref_state.gpr[r] != dut_state.gpr[r]) mismatch = true;
          }
          if (mismatch) {
            std::fprintf(stderr, "DiffTest FAIL at inst %llu (cycle %llu) after pc=0x%08x inst=0x%08x:\n",
                         static_cast<unsigned long long>(g_insts),
                         static_cast<unsigned long long>(g_cycles),
                         retired_pc, retired_inst);
            std::fprintf(stderr, "  PC: dut=0x%08x ref=0x%08x\n", dut_state.pc, ref_state.pc);
            for (int r = 0; r < 16; ++r) {
              if (dut_state.gpr[r] != ref_state.gpr[r]) {
                std::fprintf(stderr, "  x%d: dut=0x%08x ref=0x%08x\n", r, dut_state.gpr[r], ref_state.gpr[r]);
              }
            }
            iring_dump();
            diff_failed = true;
            break;
          }
        }
      }
      g_mmio_pending = false;
    }
  }

  if (g_fb_syncs > 0 || g_print_gpu) {
    uint32_t nonzero_pixels = 0;
    for (uint32_t p = 0; p < kVgaWidth * kVgaHeight; ++p) {
      uint32_t px = 0;
      std::memcpy(&px, &g_fb[p * 4u], 4u);
      if (px != 0u) ++nonzero_pixels;
    }
    std::printf("GPU summary: fb_syncs = %llu, nonzero_pixels = %u / %u\n",
                static_cast<unsigned long long>(g_fb_syncs),
                nonzero_pixels, kVgaWidth * kVgaHeight);
  }

  int status;
  if (diff_failed) {
    status = 1;
  } else if (!trapped) {
    std::fprintf(stderr, "TIMEOUT after %llu cycles (%llu insts) at pc=0x%08x\n",
                 static_cast<unsigned long long>(g_cycles),
                 static_cast<unsigned long long>(g_insts),
                 static_cast<uint32_t>(top->dbg_pc));
    iring_dump();
    status = 1;
  } else if (trap_code == 0) {
    std::printf("HIT GOOD TRAP at pc = 0x%08x, cycles = %llu, insts = %llu\n",
                trap_pc,
                static_cast<unsigned long long>(g_cycles),
                static_cast<unsigned long long>(g_insts));
    status = 0;
  } else {
    std::fprintf(stderr, "HIT BAD TRAP at pc = 0x%08x, a0 = 0x%08x (%u), cycles = %llu\n",
                 trap_pc, trap_code, trap_code, static_cast<unsigned long long>(g_cycles));
    iring_dump();
    status = 1;
  }

  top->final();
  delete top;
  delete contextp;
  if (g_diff.handle != nullptr) dlclose(g_diff.handle);
  return status;
}
