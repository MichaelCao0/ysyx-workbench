#include <cstdlib>
#include <cstring>
#include <nvboard.h>
#include "verilated.h"
#include "Ve4_nvboard_top.h"

void nvboard_bind_all_pins(Ve4_nvboard_top* top);

static void tick(Ve4_nvboard_top* top) {
  top->clk = 0; top->eval();
  top->clk = 1; top->eval();
}

int main(int argc, char** argv) {
  int max_frames = -1;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--frames") == 0 && i + 1 < argc) {
      max_frames = std::atoi(argv[++i]);
    }
  }
  VerilatedContext* ctx = new VerilatedContext;
  ctx->commandArgs(argc, argv);
  Ve4_nvboard_top* top = new Ve4_nvboard_top{ctx};
  nvboard_bind_all_pins(top);
  nvboard_init();

  top->rst = 1;
  for (int i = 0; i < 10; ++i) tick(top);
  top->rst = 0;

  int frames = 0;
  while (nvboard_update()) {
    for (int i = 0; i < 1024; ++i) tick(top);
    if (max_frames > 0 && ++frames >= max_frames) break;
  }
  nvboard_quit();
  top->final();
  delete top;
  delete ctx;
  return 0;
}
