#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <nvboard.h>
#include "verilated.h"
#include "verilated_fst_c.h"
#include "Vtop.h"

void nvboard_bind_all_pins(Vtop* top);

static int run_self_check(Vtop* const top, VerilatedContext* const contextp) {
  contextp->traceEverOn(true);
  VerilatedFstC* const tfp = new VerilatedFstC;
  top->trace(tfp, 99);
  tfp->open("build/wave.fst");

  int failures = 0;
  constexpr int kCycles = 8;
  for (int cycle = 0; cycle < kCycles; ++cycle) {
    const int a = cycle & 1;
    const int b = (cycle >> 1) & 1;
    top->a = a;
    top->b = b;
    top->eval();
    tfp->dump(contextp->time());
    contextp->timeInc(1);

    std::printf("a=%d b=%d f=%d\n", a, b, top->f);
    if (top->f != (a ^ b)) {
      std::fprintf(stderr, "FAIL: a=%d b=%d f=%d expected=%d\n", a, b, top->f, a ^ b);
      ++failures;
    }
  }

  tfp->close();
  delete tfp;

  if (failures == 0) {
    std::printf("dual-switch: PASS (%d vectors)\n", kCycles);
    return 0;
  }
  std::printf("dual-switch: FAIL (%d/%d vectors)\n", failures, kCycles);
  return 1;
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
  Vtop* const top = new Vtop{contextp};

  int status = 0;
  if (board_mode) {
    nvboard_bind_all_pins(top);
    nvboard_init();
    int updates = 0;
    while (nvboard_update()) {
      top->eval();
      if (max_updates > 0 && ++updates >= max_updates) break;
    }
    nvboard_quit();
  } else {
    status = run_self_check(top, contextp);
  }

  top->final();
  delete top;
  delete contextp;
  return status;
}
