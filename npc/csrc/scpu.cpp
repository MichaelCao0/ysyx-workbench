#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <nvboard.h>
#include "verilated.h"
#include "Vscpu.h"
#include "semu.h"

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

static int run_self_check(Vscpu* const top) {
  reset(top, 10);
  SEmu ref;
  semu_init(&ref);
  int failures = 0;

  for (int cycle = 0; cycle < 200; ++cycle) {
    single_cycle(top);
    semu_step(&ref);
    const uint8_t dut_regs[4] = {top->dbg_r0, top->dbg_r1, top->dbg_r2, top->dbg_r3};
    bool mismatch = (top->dbg_pc != ref.pc);
    for (int i = 0; i < 4; ++i) mismatch |= (dut_regs[i] != ref.regs[i]);
    if (mismatch) {
      std::printf("DiffTest FAIL at cycle %d\n", cycle + 1);
      std::printf("  PC: dut=%u ref=%u\n", top->dbg_pc, ref.pc);
      for (int i = 0; i < 4; ++i) {
        if (dut_regs[i] != ref.regs[i]) {
          std::printf("  GPR[%d]: dut=%u ref=%u\n", i, dut_regs[i], ref.regs[i]);
        }
      }
      ++failures;
      break;
    }
  }

  if (failures == 0) std::printf("DiffTest: PASS (200 steps; PC and 4 GPRs matched)\n");

  if (failures == 0 &&
      (top->led != 0x37 || top->dbg_pc != 0x0a || top->dbg_r0 != 11 || top->dbg_r1 != 55 ||
       top->dbg_r2 != 11 || top->dbg_r3 != 1)) {
    std::fprintf(stderr, "FAIL: final sCPU state does not match 1+2+...+10=55\n");
    ++failures;
  }

  if (failures == 0) {
    std::printf("after 200 cycles: pc=%u led=0x%02x r0=%u r1=%u r2=%u r3=%u\n",
                top->dbg_pc, top->led, top->dbg_r0, top->dbg_r1, top->dbg_r2, top->dbg_r3);
    std::printf("scpu: PASS (sISA sum 1+2+...+10 = 0x37, halt at pc=10)\n");
  }
  return failures == 0 ? 0 : 1;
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
    status = run_self_check(top);
  }

  top->final();
  delete top;
  delete contextp;
  return status;
}
