#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <vector>

#include "verilated.h"
#include "Vnpc_bus.h"
#include "npc_emu.h"

static constexpr uint32_t kPmemBase = 0x80000000u;
static constexpr uint32_t kPmemSize = 128u * 1024u * 1024u;
static constexpr uint32_t kUartData = 0x10000000u;
static constexpr uint32_t kUartStatus = 0x10000004u;
static constexpr uint32_t kTimerLo = 0x20000000u;
static constexpr uint32_t kTimerHi = 0x20000004u;
static constexpr uint64_t kDefaultMaxCycles = 500000000ull;

static std::vector<uint8_t> pmem;
static uint64_t g_cycles = 0;
static std::mt19937 g_rng(0x12345678u);
static uint64_t g_status_cycle = ~0ull;
static uint32_t g_status_value = 0;
static NpcEmu g_ref;

static uint32_t read_word(const uint32_t off) {
  return static_cast<uint32_t>(pmem[off]) |
         (static_cast<uint32_t>(pmem[off + 1]) << 8) |
         (static_cast<uint32_t>(pmem[off + 2]) << 16) |
         (static_cast<uint32_t>(pmem[off + 3]) << 24);
}

static uint32_t mem_read_word(const uint32_t addr) {
  if (addr == kUartStatus) {
    if (g_status_cycle != g_cycles) {
      g_status_cycle = g_cycles;
      g_status_value = (g_rng() & 7u) == 0u ? 1u : 0u;
    }
    return g_status_value;
  }
  if (addr == kTimerLo) return static_cast<uint32_t>(g_cycles / 100u);
  if (addr == kTimerHi) return static_cast<uint32_t>((g_cycles / 100u) >> 32);
  if (addr >= kPmemBase && addr - kPmemBase + 4u <= kPmemSize) {
    return read_word((addr - kPmemBase) & ~3u);
  }
  return 0;
}

static void mem_write_word(const uint32_t addr, const uint32_t data, const uint32_t mask) {
  if (addr == kUartData) {
    std::fputc(static_cast<int>(data & 0xffu), stderr);
    return;
  }
  if (addr >= kPmemBase && addr - kPmemBase + 4u <= kPmemSize) {
    const uint32_t off = (addr - kPmemBase) & ~3u;
    for (uint32_t i = 0; i < 4; ++i) {
      if ((mask & (1u << i)) != 0) pmem[off + i] = static_cast<uint8_t>(data >> (8 * i));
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
  return n == static_cast<size_t>(size);
}

// Advance one clock with a 1-cycle-latency SimpleBus memory.
static void single_cycle(Vnpc_bus* const top) {
  top->clock = 0;
  top->eval();
  const bool ifu_req = top->io_ifu_reqValid;
  const uint32_t ifu_addr = top->io_ifu_addr;
  const bool lsu_req = top->io_lsu_reqValid;
  const uint32_t lsu_addr = top->io_lsu_addr;
  const bool lsu_wen = top->io_lsu_wen;
  const uint32_t lsu_wdata = top->io_lsu_wdata;
  const uint32_t lsu_wmask = top->io_lsu_wmask;
  top->clock = 1;
  top->eval();
  ++g_cycles;
  top->io_ifu_respValid = 0;
  top->io_lsu_respValid = 0;
  if (ifu_req) {
    top->io_ifu_respValid = 1;
    top->io_ifu_rdata = mem_read_word(ifu_addr);
  }
  if (lsu_req) {
    if (lsu_wen) mem_write_word(lsu_addr, lsu_wdata, lsu_wmask);
    top->io_lsu_respValid = 1;
    top->io_lsu_rdata = lsu_wen ? 0 : mem_read_word(lsu_addr);
  }
}

int main(int argc, char** argv) {
  const char* image = nullptr;
  uint64_t max_cycles = kDefaultMaxCycles;
  bool difftest = false;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strcmp(argv[i], "--difftest") == 0) {
      difftest = true;
    } else if (image == nullptr) {
      image = argv[i];
    }
  }
  if (image == nullptr) {
    std::fprintf(stderr, "Usage: %s <image.bin> [--max-cycles N] [--difftest]\n", argv[0]);
    return 2;
  }
  pmem.assign(kPmemSize, 0);
  if (!load_image(image)) return 2;

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vnpc_bus* const top = new Vnpc_bus{contextp};
  top->io_ifu_respValid = 0;
  top->io_ifu_rdata = 0;
  top->io_lsu_respValid = 0;
  top->io_lsu_rdata = 0;
  top->clock = 0;
  top->reset = 1;
  top->eval();
  for (int i = 0; i < 100; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;
  g_cycles = 0;
  g_status_cycle = ~0ull;

  if (difftest) {
    npc_emu_init(&g_ref);
    std::memcpy(g_ref.mem, pmem.data(), kPmemSize);
  }

  bool trapped = false;
  bool diff_failed = false;
  uint32_t trap_code = 0;
  uint32_t trap_pc = 0;
  for (uint64_t i = 0; i < max_cycles; ++i) {
    single_cycle(top);
    if (top->dbg_retire) {
      if (difftest) {
        npc_emu_step(&g_ref);
        if (g_ref.last_was_load && (g_ref.last_load_addr - kPmemBase) >= kPmemSize) {
          const uint32_t r = g_ref.last_load_rd;
          g_ref.regs[r] = static_cast<uint32_t>(top->dbg_gprs[r]);
        }
        bool mismatch = (static_cast<uint32_t>(top->dbg_pc) != g_ref.pc);
        for (int r = 0; r < 16; ++r) {
          if (static_cast<uint32_t>(top->dbg_gprs[r]) != g_ref.regs[r]) mismatch = true;
        }
        if (mismatch) {
          std::printf("DiffTest FAIL at cycle %llu: PC dut=0x%08x ref=0x%08x\n",
                      static_cast<unsigned long long>(i + 1),
                      static_cast<uint32_t>(top->dbg_pc), g_ref.pc);
          for (int r = 0; r < 16; ++r) {
            const uint32_t d = static_cast<uint32_t>(top->dbg_gprs[r]);
            if (d != g_ref.regs[r]) std::printf("  x%d: dut=0x%08x ref=0x%08x\n", r, d, g_ref.regs[r]);
          }
          diff_failed = true;
          break;
        }
      }
      if (top->dbg_halted) {
        trapped = true;
        trap_code = static_cast<uint32_t>(top->dbg_gprs[10]);
        trap_pc = static_cast<uint32_t>(top->dbg_pc);
        break;
      }
    }
  }

  int status;
  if (diff_failed) {
    status = 1;
  } else if (!trapped) {
    std::printf("TIMEOUT after %llu cycles at pc=0x%08x\n",
                static_cast<unsigned long long>(g_cycles), static_cast<uint32_t>(top->dbg_pc));
    status = 2;
  } else if (trap_code == 0) {
    std::printf("HIT GOOD TRAP at pc = 0x%08x, cycles = %llu\n", trap_pc,
                static_cast<unsigned long long>(g_cycles));
    status = 0;
  } else {
    std::printf("HIT BAD TRAP at pc = 0x%08x, a0 = %u, cycles = %llu\n", trap_pc, trap_code,
                static_cast<unsigned long long>(g_cycles));
    status = 1;
  }

  top->final();
  delete top;
  delete contextp;
  return status;
}
