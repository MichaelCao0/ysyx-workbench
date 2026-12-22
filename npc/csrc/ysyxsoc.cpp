#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "verilated.h"
#include "VSimTop.h"

static constexpr uint32_t kFlashSize = 16u * 1024u * 1024u;
static std::vector<uint8_t> g_flash(kFlashSize, 0);

extern "C" void flash_read(int32_t addr, int32_t* data) {
  const uint32_t a = static_cast<uint32_t>(addr);
  uint32_t word = 0;
  for (int i = 0; i < 4; ++i) {
    if (a + static_cast<uint32_t>(i) < kFlashSize) {
      word |= static_cast<uint32_t>(g_flash[a + static_cast<uint32_t>(i)]) << (8 * i);
    }
  }
  *data = static_cast<int32_t>(word);
}

static bool load_flash(const char* const path) {
  std::FILE* const fp = std::fopen(path, "rb");
  if (fp == nullptr) {
    std::fprintf(stderr, "cannot open flash image: %s\n", path);
    return false;
  }
  std::fseek(fp, 0, SEEK_END);
  const long size = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (size < 0 || static_cast<unsigned long>(size) > kFlashSize) {
    std::fprintf(stderr, "bad flash image size: %ld\n", size);
    std::fclose(fp);
    return false;
  }
  const size_t n = std::fread(g_flash.data(), 1, static_cast<size_t>(size), fp);
  std::fclose(fp);
  return n == static_cast<size_t>(size);
}

int main(int argc, char** argv) {
  const char* image = nullptr;
  uint64_t max_cycles = 500000000ull;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (image == nullptr) {
      image = argv[i];
    }
  }
  if (image == nullptr) {
    std::fprintf(stderr, "Usage: %s <flash-image.bin> [--max-cycles N]\n", argv[0]);
    return 2;
  }
  if (!load_flash(image)) return 2;

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  VSimTop* const top = new VSimTop{contextp};

  top->clock = 0;
  top->cpuClock = 0;
  top->reset = 1;
  top->coreSel = 0;
  top->externalPins_mygpio_in = 0;
  top->externalPins_uart0_rx = 1;
  top->eval();

  for (int i = 0; i < 200; ++i) {
    top->clock = 1; top->cpuClock = 1; top->eval();
    top->clock = 0; top->cpuClock = 0; top->eval();
  }
  top->reset = 0;

  uint64_t cycles = 0;
  for (; cycles < max_cycles; ++cycles) {
    top->clock = 1; top->cpuClock = 1; top->eval();
    top->clock = 0; top->cpuClock = 0; top->eval();
    if (cycles != 0 && (cycles % 100000000ull) == 0) {
      std::fprintf(stderr, "[soc] %llu cycles\n", static_cast<unsigned long long>(cycles));
    }
  }

  std::fprintf(stderr, "[soc] finished %llu cycles (limit %llu)\n",
               static_cast<unsigned long long>(cycles), static_cast<unsigned long long>(max_cycles));
  top->final();
  delete top;
  delete contextp;
  return 0;
}
