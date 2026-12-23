#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "verilated.h"
#include "Vysyx_michaelcao.h"

static constexpr uint32_t kPmemBase = 0x80000000u;
static constexpr uint32_t kPmemSize = 128u * 1024u * 1024u;
static std::vector<uint8_t> pmem;
static uint64_t g_cycles = 0;
static uint64_t g_ifu_reqs = 0, g_lsu_reqs = 0, g_lsu_writes = 0;
static uint32_t g_last_ifu = 0, g_last_lsu = 0, g_last_w = 0, g_last_wdata = 0, g_last_wmask = 0;

static uint32_t read_word(const uint32_t off) {
  return static_cast<uint32_t>(pmem[off]) | (static_cast<uint32_t>(pmem[off + 1]) << 8) |
         (static_cast<uint32_t>(pmem[off + 2]) << 16) | (static_cast<uint32_t>(pmem[off + 3]) << 24);
}
static uint32_t mem_read_word(const uint32_t addr) {
  if (addr == 0x30000000u) return 0x800002b7u;  // lui x5, 0x80000
  if (addr == 0x30000004u) return 0x00028067u;  // jalr x0, 0(x5)
  if (addr >= kPmemBase && addr - kPmemBase + 4u <= kPmemSize) return read_word((addr - kPmemBase) & ~3u);
  return 0;
}
static void mem_write_word(const uint32_t addr, const uint32_t data, const uint32_t mask) {
  if (addr >= kPmemBase && addr - kPmemBase + 4u <= kPmemSize) {
    const uint32_t off = (addr - kPmemBase) & ~3u;
    for (uint32_t i = 0; i < 4; ++i) if (mask & (1u << i)) pmem[off + i] = static_cast<uint8_t>(data >> (8 * i));
  }
}
static bool load_image(const char* const path) {
  std::FILE* const fp = std::fopen(path, "rb");
  if (fp == nullptr) { std::fprintf(stderr, "cannot open image: %s\n", path); return false; }
  std::fseek(fp, 0, SEEK_END); const long size = std::ftell(fp); std::fseek(fp, 0, SEEK_SET);
  if (size < 0 || static_cast<unsigned long>(size) > kPmemSize) { std::fclose(fp); return false; }
  const size_t n = std::fread(pmem.data(), 1, static_cast<size_t>(size), fp);
  std::fclose(fp); return n == static_cast<size_t>(size);
}
static bool single_cycle(Vysyx_michaelcao* const top) {
  top->clock = 0; top->eval();
  const bool ifu_req = top->io_ifu_reqValid;
  const uint32_t ifu_addr = top->io_ifu_addr;
  const bool lsu_req = top->io_lsu_reqValid;
  const uint32_t lsu_addr = top->io_lsu_addr;
  const bool lsu_wen = top->io_lsu_wen;
  const uint32_t lsu_wdata = top->io_lsu_wdata;
  const uint32_t lsu_wmask = top->io_lsu_wmask;
  top->clock = 1; top->eval();
  ++g_cycles;
  top->io_ifu_respValid = 0; top->io_lsu_respValid = 0;
  if (ifu_req) { ++g_ifu_reqs; g_last_ifu = ifu_addr; top->io_ifu_respValid = 1; top->io_ifu_rdata = mem_read_word(ifu_addr); }
  if (lsu_req) {
    ++g_lsu_reqs; g_last_lsu = lsu_addr;
    if (lsu_wen) { ++g_lsu_writes; g_last_w = lsu_addr; g_last_wdata = lsu_wdata; g_last_wmask = lsu_wmask; mem_write_word(lsu_addr, lsu_wdata, lsu_wmask); }
    top->io_lsu_respValid = 1; top->io_lsu_rdata = lsu_wen ? 0 : mem_read_word(lsu_addr);
  }
  return ifu_req || lsu_req;
}

int main(int argc, char** argv) {
  const char* image = nullptr;
  uint64_t max_cycles = 20000000ull;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) max_cycles = std::strtoull(argv[++i], nullptr, 0);
    else if (image == nullptr) image = argv[i];
  }
  if (image == nullptr) { std::fprintf(stderr, "Usage: %s <image.bin> [--max-cycles N]\n", argv[0]); return 2; }
  pmem.assign(kPmemSize, 0);
  if (!load_image(image)) return 2;

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vysyx_michaelcao* const top = new Vysyx_michaelcao{contextp};
  top->io_ifu_respValid = 0; top->io_ifu_rdata = 0;
  top->io_lsu_respValid = 0; top->io_lsu_rdata = 0;
  top->clock = 0; top->reset = 1; top->eval();
  for (int i = 0; i < 100; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;

  bool saw_req = false;
  int idle_cycles = 0;
  bool quiescent = false;
  for (uint64_t i = 0; i < max_cycles; ++i) {
    const bool req = single_cycle(top);
    if (req) { saw_req = true; idle_cycles = 0; }
    else if (saw_req) { ++idle_cycles; }
    if (saw_req && idle_cycles > 200) { quiescent = true; break; }
  }
  const uint32_t marker = read_word(0x80000u);
  std::printf("NETLIST %s marker=0x%08x cycles=%llu quiescent=%d ifu=%llu lsu=%llu writes=%llu last_ifu=0x%08x last_lsu=0x%08x last_w=0x%08x wdata=0x%08x wmask=0x%x\n",
              (saw_req && quiescent && marker == 0x12345678u) ? "PASS" : "FAIL",
              marker, static_cast<unsigned long long>(g_cycles), quiescent ? 1 : 0,
              static_cast<unsigned long long>(g_ifu_reqs), static_cast<unsigned long long>(g_lsu_reqs), static_cast<unsigned long long>(g_lsu_writes),
              g_last_ifu, g_last_lsu, g_last_w, g_last_wdata, g_last_wmask);
  top->final(); delete top; delete contextp;
  return (saw_req && quiescent && marker == 0x12345678u) ? 0 : 1;
}
