#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <nvboard.h>
#include "verilated.h"
#include "Vlight.h"

void nvboard_bind_all_pins(Vlight* top);

static constexpr unsigned kCountMax = 5000000;

static void single_cycle(Vlight* const top) {
  top->clk = 0;
  top->eval();
  top->clk = 1;
  top->eval();
}

static void reset(Vlight* const top, int cycles) {
  top->rst = 1;
  while (cycles-- > 0) single_cycle(top);
  top->rst = 0;
}

int main(int argc, char** argv) {
  bool board_mode = false;
  int max_updates = -1;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--board") == 0) {
      board_mode = true;
    } else if (std::strcmp(argv[i], "--frames") == 0 && i + 1 < argc) {
      max_updates = std::atoi(argv[++i]);
    }
  }

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vlight* const top = new Vlight{contextp};

  int status = 0;
  if (board_mode) {
    nvboard_bind_all_pins(top);
    nvboard_init();
    reset(top, 10);
    int updates = 0;
    while (nvboard_update()) {
      single_cycle(top);
      if (max_updates > 0 && ++updates >= max_updates) break;
    }
    nvboard_quit();
  } else {
    reset(top, 10);
    int failures = 0;
    if (top->led != 0x0001u) {
      std::printf("FAIL: reset led=0x%04x, expected 0x0001\n", top->led);
      ++failures;
    }

    const unsigned expected[] = {0x0002u, 0x0004u, 0x0008u};
    for (int i = 0; i < 3; ++i) {
      const unsigned before = top->led;
      unsigned cycles = 0;
      do {
        single_cycle(top);
        ++cycles;
      } while (top->led == before && cycles <= kCountMax + 10);
      std::printf("rotation %d: led=0x%04x after %u cycles\n", i + 1, top->led, cycles);
      if (cycles != kCountMax || top->led != expected[i]) {
        std::fprintf(stderr, "FAIL: rotation %d got led=0x%04x after %u cycles\n", i + 1, top->led, cycles);
        ++failures;
      }
    }

    if (failures == 0) {
      std::printf("light: PASS (3 rotations, period %u cycles)\n", kCountMax);
      status = 0;
    } else {
      std::printf("light: FAIL (%d checks)\n", failures);
      status = 1;
    }
  }

  top->final();
  delete top;
  delete contextp;
  return status;
}
