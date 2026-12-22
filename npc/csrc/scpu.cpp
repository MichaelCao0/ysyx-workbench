#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <nvboard.h>
#include "verilated.h"
#include "Vscpu.h"

void nvboard_bind_all_pins(Vscpu* top);

static void single_cycle(Vscpu* const top) {
  top->clk = 0;
  top->eval();
  top->clk = 1;
  top->eval();
}

static void reset(Vscpu* const top, int cycles) {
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
  Vscpu* const top = new Vscpu{contextp};
  top->sw = 0;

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
    for (int i = 0; i < 36; ++i) single_cycle(top);
    if (top->led != 0x00 || top->dbg_pc != 0x09) {
      std::fprintf(stderr, "FAIL before io: pc=%u led=0x%02x\n", top->dbg_pc, top->led);
      ++status;
    }
    single_cycle(top);
    std::printf("after 37 cycles: pc=%u led=0x%02x r0=%u r1=%u r2=%u r3=%u\n",
                top->dbg_pc, top->led, top->dbg_r0, top->dbg_r1, top->dbg_r2, top->dbg_r3);
    if (top->led != 0x37 || top->dbg_pc != 0x0a || top->dbg_r0 != 11 || top->dbg_r1 != 55 ||
        top->dbg_r2 != 11 || top->dbg_r3 != 1) {
      std::fprintf(stderr, "FAIL: sCPU state does not match 1+2+...+10=55\n");
      ++status;
    }
    for (int i = 0; i < 10; ++i) single_cycle(top);
    if (top->led != 0x37 || top->dbg_pc != 0x0a) {
      std::fprintf(stderr, "FAIL: LED or PC not held after halt: pc=%u led=0x%02x\n", top->dbg_pc, top->led);
      ++status;
    }
    if (status == 0) std::printf("scpu: PASS (sISA sum 1+2+...+10 = 0x37, halt at pc=10)\n");
  }

  top->final();
  delete top;
  delete contextp;
  return status == 0 ? 0 : 1;
}
