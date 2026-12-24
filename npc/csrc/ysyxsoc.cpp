#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include <nvboard.h>
#include "verilated.h"
#include "VSimTop.h"
#include "VSimTop___024root.h"

void nvboard_bind_all_pins(VSimTop* top);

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
  bool board_mode = false;
  int max_frames = -1;
  uint16_t init_sw = 0;
  bool print_gpio = false;

  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strcmp(argv[i], "--board") == 0) {
      board_mode = true;
    } else if (std::strcmp(argv[i], "--frames") == 0 && i + 1 < argc) {
      max_frames = std::atoi(argv[++i]);
    } else if (std::strcmp(argv[i], "--sw") == 0 && i + 1 < argc) {
      init_sw = static_cast<uint16_t>(std::strtoul(argv[++i], nullptr, 0));
    } else if (std::strcmp(argv[i], "--print-gpio") == 0) {
      print_gpio = true;
    } else if (image == nullptr) {
      image = argv[i];
    }
  }
  if (image == nullptr) {
    std::fprintf(stderr, "Usage: %s <flash-image.bin> [--max-cycles N] [--board] [--frames N] [--sw HEX] [--print-gpio]\n", argv[0]);
    return 2;
  }
  if (!load_flash(image)) return 2;

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  VSimTop* const top = new VSimTop{contextp};

  if (board_mode) {
    nvboard_bind_all_pins(top);
    nvboard_init();
  }

  top->clock = 0;
  top->cpuClock = 0;
  top->reset = 1;
  top->coreSel = 0;
  if (!board_mode) {
    top->externalPins_mygpio_in = init_sw;
    top->externalPins_uart0_rx = 1;
  }
  top->eval();

  for (int i = 0; i < 200; ++i) {
    top->clock = 1; top->cpuClock = 1; top->eval();
    top->clock = 0; top->cpuClock = 0; top->eval();
  }
  top->reset = 0;

  uint64_t cycles = 0;
  bool halted = false;
  auto* const rootp = top->rootp;
  uint32_t halt_code = 0;
  uint32_t halt_pc = 0;
  int frames = 0;

  for (; cycles < max_cycles; ++cycles) {
    if (board_mode && (cycles & 0x3ffull) == 0) {
      if (!nvboard_update()) break;
      if (max_frames > 0 && ++frames >= max_frames) break;
    }
    top->clock = 1; top->cpuClock = 1; top->eval();
    top->clock = 0; top->cpuClock = 0; top->eval();
    const uint32_t state = rootp->SimTop__DOT__asic__DOT__soc__DOT__cpu__DOT__core0__DOT__cpu__DOT__state_r;
    if (state == 4u) {
      halted = true;
      halt_code = rootp->SimTop__DOT__asic__DOT__soc__DOT__cpu__DOT__core0__DOT__cpu__DOT__gpr[10];
      halt_pc = rootp->SimTop__DOT__asic__DOT__soc__DOT__cpu__DOT__core0__DOT__cpu__DOT__pc_r;
      break;
    }
    if (cycles != 0 && (cycles % 100000000ull) == 0) {
      std::fprintf(stderr, "[soc] %llu cycles pc=0x%08x state=%u\n",
                   static_cast<unsigned long long>(cycles),
                   static_cast<uint32_t>(rootp->SimTop__DOT__asic__DOT__soc__DOT__cpu__DOT__core0__DOT__cpu__DOT__pc_r),
                   static_cast<uint32_t>(state));
    }
  }

  if (print_gpio) {
    std::printf("[gpio] led=0x%04x sw=0x%04x seg=%02x:%02x:%02x:%02x:%02x:%02x:%02x:%02x\n",
                static_cast<unsigned>(top->externalPins_mygpio_out),
                static_cast<unsigned>(top->externalPins_mygpio_in),
                static_cast<unsigned>(top->externalPins_mygpio_seg_7),
                static_cast<unsigned>(top->externalPins_mygpio_seg_6),
                static_cast<unsigned>(top->externalPins_mygpio_seg_5),
                static_cast<unsigned>(top->externalPins_mygpio_seg_4),
                static_cast<unsigned>(top->externalPins_mygpio_seg_3),
                static_cast<unsigned>(top->externalPins_mygpio_seg_2),
                static_cast<unsigned>(top->externalPins_mygpio_seg_1),
                static_cast<unsigned>(top->externalPins_mygpio_seg_0));
  }

  if (halted) {
    if (halt_code == 0) {
      std::printf("HIT GOOD TRAP at pc = 0x%08x, cycles = %llu\n", halt_pc, static_cast<unsigned long long>(cycles));
    } else {
      std::printf("HIT BAD TRAP at pc = 0x%08x, a0 = %u, cycles = %llu\n", halt_pc, halt_code, static_cast<unsigned long long>(cycles));
    }
  } else if (!board_mode) {
    std::fprintf(stderr, "[soc] finished %llu cycles (limit %llu), not halted, pc=0x%08x state=%u\n",
                 static_cast<unsigned long long>(cycles), static_cast<unsigned long long>(max_cycles),
                 static_cast<uint32_t>(rootp->SimTop__DOT__asic__DOT__soc__DOT__cpu__DOT__core0__DOT__cpu__DOT__pc_r),
                 static_cast<uint32_t>(rootp->SimTop__DOT__asic__DOT__soc__DOT__cpu__DOT__core0__DOT__cpu__DOT__state_r));
  }
  if (board_mode) {
    nvboard_quit();
  }
  top->final();
  delete top;
  delete contextp;
  return (halted && halt_code != 0) ? 1 : 0;
}
