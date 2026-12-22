#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <vector>

#include "verilated.h"
#include "Vnpc.h"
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
static bool g_ebreak = false;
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

extern "C" int pmem_read(int raddr) {
  const uint32_t addr = static_cast<uint32_t>(raddr);
  if (addr == kUartStatus) {
    if (g_status_cycle != g_cycles) {
      g_status_cycle = g_cycles;
      g_status_value = (g_rng() & 7u) == 0u ? 1u : 0u;
    }
    return static_cast<int>(g_status_value);
  }
  if (addr == kTimerLo) return static_cast<int>(static_cast<uint32_t>(g_cycles / 100u));
  if (addr == kTimerHi) return static_cast<int>(static_cast<uint32_t>((g_cycles / 100u) >> 32));
  if (addr >= kPmemBase && addr - kPmemBase + 4u <= kPmemSize) {
    return static_cast<int>(read_word((addr - kPmemBase) & ~3u));
  }
  return 0;
}

extern "C" void pmem_write(int waddr, int wdata, char wmask) {
  const uint32_t addr = static_cast<uint32_t>(waddr);
  const uint32_t data = static_cast<uint32_t>(wdata);
  if (addr == kUartData) {
    std::fputc(static_cast<int>(data & 0xffu), stderr);
    return;
  }
  if (addr >= kPmemBase && addr - kPmemBase + 4u <= kPmemSize) {
    const uint32_t off = (addr - kPmemBase) & ~3u;
    const uint32_t mask = static_cast<uint8_t>(wmask);
    for (uint32_t i = 0; i < 4; ++i) {
      if ((mask & (1u << i)) != 0) pmem[off + i] = static_cast<uint8_t>(data >> (8 * i));
    }
  }
}

extern "C" void ebreak(void) {
  g_ebreak = true;
}

static void single_cycle(Vnpc* const top) {
  top->clk = 0;
  top->eval();
  top->clk = 1;
  top->eval();
  ++g_cycles;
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
  if (n != static_cast<size_t>(size)) {
    std::fprintf(stderr, "short read: %zu/%ld\n", n, size);
    return false;
  }
  return true;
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
  Vnpc* const top = new Vnpc{contextp};

  top->rst = 1;
  top->clk = 0;
  top->eval();
  for (int i = 0; i < 10; ++i) single_cycle(top);
  top->rst = 0;
  g_cycles = 0;
  g_ebreak = false;
  g_status_cycle = ~0ull;

  if (difftest) {
    npc_emu_init(&g_ref);
    std::memcpy(g_ref.mem, pmem.data(), kPmemSize);
  }

  bool trapped = false;
  uint32_t trap_code = 0;
  uint32_t trap_pc = 0;
  bool diff_failed = false;
  for (uint64_t i = 0; i < max_cycles; ++i) {
    g_ebreak = false;
    single_cycle(top);
    if (difftest) {
      npc_emu_step(&g_ref);
      if (g_ref.last_was_load &&
          (g_ref.last_load_addr - kPmemBase) >= kPmemSize) {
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
          if (d != g_ref.regs[r]) {
            std::printf("  x%d: dut=0x%08x ref=0x%08x\n", r, d, g_ref.regs[r]);
          }
        }
        diff_failed = true;
        break;
      }
    }
    if (g_ebreak) {
      trapped = true;
      trap_code = static_cast<uint32_t>(top->dbg_gprs[10]);
      trap_pc = static_cast<uint32_t>(top->dbg_pc);
      break;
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
