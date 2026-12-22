#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "verilated.h"
#include "Vminirv.h"
#include "minirv_emu.h"

static uint8_t pmem[kMiniRvMemSize];
static bool g_ebreak = false;

extern "C" int pmem_read(int raddr) {
  const uint32_t addr = static_cast<uint32_t>(raddr) & ~3u;
  if (addr + 3 >= kMiniRvMemSize) return 0;
  return static_cast<int>(static_cast<uint32_t>(pmem[addr]) |
                          (static_cast<uint32_t>(pmem[addr + 1]) << 8) |
                          (static_cast<uint32_t>(pmem[addr + 2]) << 16) |
                          (static_cast<uint32_t>(pmem[addr + 3]) << 24));
}

extern "C" void pmem_write(int waddr, int wdata, char wmask) {
  const uint32_t addr = static_cast<uint32_t>(waddr) & ~3u;
  const uint32_t data = static_cast<uint32_t>(wdata);
  const uint32_t mask = static_cast<uint8_t>(wmask);
  for (uint32_t i = 0; i < 4; ++i) {
    if ((mask & (1u << i)) != 0 && addr + i < kMiniRvMemSize) {
      pmem[addr + i] = static_cast<uint8_t>(data >> (8 * i));
    }
  }
}

extern "C" void ebreak(void) {
  g_ebreak = true;
}

static void single_cycle(Vminirv* const top) {
  top->clk = 0;
  top->eval();
  top->clk = 1;
  top->eval();
}

static void reset(Vminirv* const top) {
  top->rst = 1;
  single_cycle(top);
  single_cycle(top);
  top->rst = 0;
  g_ebreak = false;
}

static void load_program(const uint32_t* const words, const size_t n) {
  std::memset(pmem, 0, sizeof(pmem));
  for (size_t i = 0; i < n; ++i) {
    const uint32_t w = words[i];
    const uint32_t a = static_cast<uint32_t>(i) * 4;
    for (uint32_t j = 0; j < 4; ++j) pmem[a + j] = static_cast<uint8_t>(w >> (8 * j));
  }
}

static bool compare_state(Vminirv* const top, const MiniRvEmu& ref, const char* name, int step) {
  if (top->dbg_pc != ref.pc) {
    std::printf("DiffTest FAIL [%s] at step %d: PC dut=0x%08x ref=0x%08x\n", name, step,
                static_cast<uint32_t>(top->dbg_pc), ref.pc);
    return false;
  }
  bool ok = true;
  for (int i = 0; i < 16; ++i) {
    const uint32_t dut = static_cast<uint32_t>(top->dbg_gprs[i]);
    if (dut != ref.regs[i]) {
      std::printf("DiffTest FAIL [%s] at step %d: GPR[%d] dut=0x%08x ref=0x%08x\n", name, step, i, dut,
                  ref.regs[i]);
      ok = false;
    }
  }
  return ok;
}

struct RunResult {
  bool ok;
  bool halted;
  int steps;
};

static RunResult run_case(Vminirv* const top, const char* name, const uint32_t* words, size_t n,
                          int max_steps) {
  load_program(words, n);
  top->rst = 1;
  top->clk = 0;
  top->eval();
  reset(top);

  MiniRvEmu ref;
  minirv_emu_init(&ref);
  std::memcpy(ref.mem, pmem, sizeof(pmem));

  if (top->dbg_pc != ref.pc) {
    std::printf("FAIL [%s]: reset PC differs\n", name);
    return {false, false, 0};
  }

  bool halted = false;
  int executed = 0;
  while (executed < max_steps) {
    g_ebreak = false;
    single_cycle(top);
    minirv_emu_step(&ref);
    ++executed;
    if (!compare_state(top, ref, name, executed)) return {false, false, executed};
    if (g_ebreak) {
      halted = true;
      break;
    }
  }

  return {true, halted, executed};
}

static int expect_reg(const Vminirv* top, int i, uint32_t expected) {
  const uint32_t got = static_cast<uint32_t>(top->dbg_gprs[i]);
  if (got != expected) {
    std::fprintf(stderr, "FAIL: x%d=0x%08x, expected 0x%08x\n", i, got, expected);
    return 1;
  }
  return 0;
}

static int expect_mem(uint32_t addr, uint32_t expected) {
  const uint32_t got = static_cast<uint32_t>(pmem[addr]) |
                       (static_cast<uint32_t>(pmem[addr + 1]) << 8) |
                       (static_cast<uint32_t>(pmem[addr + 2]) << 16) |
                       (static_cast<uint32_t>(pmem[addr + 3]) << 24);
  if (got != expected) {
    std::fprintf(stderr, "FAIL: mem[0x%08x]=0x%08x, expected 0x%08x\n", addr, got, expected);
    return 1;
  }
  return 0;
}

// The two-instruction-pair program from E5: addi a0,zero,20; jalr ra,16(zero); ...
static const uint32_t kDocProgram[] = {
    0x01400513, 0x010000e7, 0x00c000e7, 0x00c00067, 0x00a50513, 0x00008067,
};

// Exercise every minirv instruction, including negative addi, lui, lw/lbu/sw/sb and ebreak.
static const uint32_t kOpsProgram[] = {
    0xfff00093, 0x07b00013, 0x00500113, 0x002081b3, 0x12345237, 0x10000293,
    0x0042a023, 0x0002a303, 0x0012c383, 0xabc00413, 0x008281a3,
    0x0002a483, 0x00100073,
};

// Build 0x12345678, inspect each byte with lbu, then overwrite bytes with sb to get 0x90abcdef.
static const uint32_t kBytesProgram[] = {
    0x20000113, 0x123450b7, 0x67808093, 0x00112023, 0x00014183, 0x00114203,
    0x00214283, 0x00314303, 0x09000393, 0x007101a3, 0x0ab00393, 0x00710123,
    0x0cd00393, 0x007100a3, 0x0ef00393, 0x00710023, 0x00012403, 0x00100073,
};

int main(int argc, char** argv) {
  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vminirv* const top = new Vminirv{contextp};
  int failures = 0;

  {
    const RunResult r = run_case(top, "doc_addi_jalr", kDocProgram,
                                  sizeof(kDocProgram) / sizeof(kDocProgram[0]), 12);
    failures += r.ok ? 0 : 1;
    if (r.ok) {
      std::printf("doc_addi_jalr: PASS after %d steps, pc=0x%08x a0=%u ra=%u\n", r.steps,
                  static_cast<uint32_t>(top->dbg_pc), static_cast<uint32_t>(top->dbg_gprs[10]),
                  static_cast<uint32_t>(top->dbg_gprs[1]));
      if (top->dbg_pc != 0x0c) ++failures;
      failures += expect_reg(top, 10, 30);
      failures += expect_reg(top, 1, 12);
      failures += expect_reg(top, 0, 0);
    }
  }

  {
    const RunResult r = run_case(top, "ops", kOpsProgram,
                                  sizeof(kOpsProgram) / sizeof(kOpsProgram[0]), 50);
    failures += r.ok ? 0 : 1;
    if (r.ok) {
      failures += r.halted ? 0 : 1;
      failures += expect_reg(top, 0, 0);
      failures += expect_reg(top, 1, 0xffffffffu);
      failures += expect_reg(top, 2, 5);
      failures += expect_reg(top, 3, 4);
      failures += expect_reg(top, 4, 0x12345000u);
      failures += expect_reg(top, 5, 0x100);
      failures += expect_reg(top, 6, 0x12345000u);
      failures += expect_reg(top, 7, 0x50);
      failures += expect_reg(top, 8, 0xfffffabcU);
      failures += expect_reg(top, 9, 0xbc345000u);
      failures += expect_mem(0x100, 0xbc345000u);
      std::printf("ops: %s (%d steps)\n", (r.ok && r.halted) ? "PASS" : "FAIL", r.steps);
    }
  }

  {
    const RunResult r = run_case(top, "bytes", kBytesProgram,
                                  sizeof(kBytesProgram) / sizeof(kBytesProgram[0]), 50);
    failures += r.ok ? 0 : 1;
    if (r.ok) {
      failures += r.halted ? 0 : 1;
      failures += expect_reg(top, 3, 0x78);
      failures += expect_reg(top, 4, 0x56);
      failures += expect_reg(top, 5, 0x34);
      failures += expect_reg(top, 6, 0x12);
      failures += expect_reg(top, 8, 0x90abcdefu);
      failures += expect_mem(0x200, 0x90abcdefu);
      std::printf("bytes: %s (%d steps)\n", (r.ok && r.halted) ? "PASS" : "FAIL", r.steps);
    }
  }

  if (failures == 0) {
    std::printf("minirv: PASS (3 programs; per-step PC and 16-GPR DiffTest against minirvEMU)\n");
  } else {
    std::printf("minirv: FAIL (%d checks)\n", failures);
  }

  top->final();
  delete top;
  delete contextp;
  return failures == 0 ? 0 : 1;
}
