#include <cstdio>

#include "verilated.h"
#include "verilated_fst_c.h"
#include "Vtop.h"

int main(int argc, char** argv) {
  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  contextp->traceEverOn(true);

  Vtop* const top = new Vtop{contextp};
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
  top->final();
  delete tfp;
  delete top;
  delete contextp;

  if (failures == 0) {
    std::printf("dual-switch: PASS (%d vectors)\n", kCycles);
    return 0;
  }
  std::printf("dual-switch: FAIL (%d/%d vectors)\n", failures, kCycles);
  return 1;
}
