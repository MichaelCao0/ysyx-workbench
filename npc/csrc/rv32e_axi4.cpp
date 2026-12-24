#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <random>
#include <vector>

#include "verilated.h"
#include "Vrv32e_axi4_top.h"

static constexpr uint32_t kPmemBase = 0x80000000u;
static constexpr uint32_t kPmemSize = 128u * 1024u * 1024u;
static constexpr uint32_t kUartData = 0x10000000u;
static constexpr uint32_t kUartStatus = 0x10000004u;
static constexpr uint32_t kTimerLo = 0x20000000u;
static constexpr uint32_t kTimerHi = 0x20000004u;
static constexpr uint32_t kKbdAddr = 0xa0000060u;
static constexpr uint32_t kVgaCtlAddr = 0xa0000100u;
static constexpr uint32_t kVgaSyncAddr = 0xa0000104u;
static constexpr uint32_t kFbBase = 0xa1000000u;
static constexpr uint32_t kVgaWidth = 400u;
static constexpr uint32_t kVgaHeight = 300u;
static constexpr uint32_t kFbSize = kVgaWidth * kVgaHeight * 4u;
static constexpr uint64_t kDefaultMaxCycles = 500000000ull;
static constexpr size_t kIRingSize = 16;

enum { kDiffTestToDut = 0, kDiffTestToRef = 1 };

struct Riscv32eState {
  uint32_t gpr[16];
  uint32_t pc;
};

static_assert(sizeof(Riscv32eState) == 68, "Riscv32eState must match NEMU RV32E DIFFTEST_REG_SIZE");

struct IRingEntry {
  uint32_t pc;
  uint32_t inst;
  bool valid;
};

struct DiffTestApi {
  void* handle = nullptr;
  void (*memcpy_fn)(uint32_t addr, void* buf, size_t n, bool direction) = nullptr;
  void (*regcpy_fn)(void* dut, bool direction) = nullptr;
  void (*exec_fn)(uint64_t n) = nullptr;
  void (*init_fn)(int port) = nullptr;
  bool enabled = false;
};

struct Axi4Checker {
  bool prev_arvalid = false;
  bool prev_arready = false;
  uint32_t prev_araddr = 0;
  uint8_t prev_arid = 0;
  uint8_t prev_arlen = 0;
  uint8_t prev_arsize = 0;
  uint8_t prev_arburst = 0;

  bool prev_awvalid = false;
  bool prev_awready = false;
  uint32_t prev_awaddr = 0;
  uint8_t prev_awid = 0;
  uint8_t prev_awlen = 0;
  uint8_t prev_awsize = 0;
  uint8_t prev_awburst = 0;

  bool prev_wvalid = false;
  bool prev_wready = false;
  uint32_t prev_wdata = 0;
  uint8_t prev_wstrb = 0;
  bool prev_wlast = false;

  uint64_t checks = 0;
  uint64_t violations = 0;
  uint64_t ar_handshakes = 0;
  uint64_t r_handshakes = 0;
  uint64_t aw_handshakes = 0;
  uint64_t w_handshakes = 0;
  uint64_t b_handshakes = 0;
};

struct Axi4Slave {
  bool rand_delay = false;
  uint32_t lfsr = 0xACE1u;

  // Independent backpressure timers (0 = ready/valid now)
  uint32_t ar_delay = 0;
  uint32_t r_delay = 0;
  uint32_t aw_delay = 0;
  uint32_t w_delay = 0;
  uint32_t b_delay = 0;

  // Read channel state
  bool r_active = false;
  uint32_t r_data = 0;
  uint8_t r_id = 0;

  // Write channel state (independent AW & W capture)
  bool aw_captured = false;
  uint32_t aw_addr = 0;
  uint8_t aw_id = 0;
  uint8_t aw_size = 0;
  uint8_t aw_len = 0;
  bool w_captured = false;
  uint32_t w_data = 0;
  uint8_t w_strb = 0;
  bool b_active = false;
  uint8_t b_id = 0;

  uint32_t next_delay() {
    if (!rand_delay) return 0u;
    // Deterministic 32-bit xorshift LFSR -> 0..3 cycles
    uint32_t x = lfsr;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    lfsr = x;
    return x & 3u;
  }
};

static std::vector<uint8_t> pmem;
static std::vector<uint8_t> g_fb;
static size_t g_img_size = 0;
static uint64_t g_cycles = 0;
static uint64_t g_insts = 0;
static uint64_t g_fb_syncs = 0;
static bool g_print_gpu = false;
static std::mt19937 g_rng(0x12345678u);
static uint64_t g_status_cycle = ~0ull;
static uint32_t g_status_value = 0;
static bool g_mmio_pending = false;
static IRingEntry g_iring[kIRingSize] = {};
static size_t g_iring_idx = 0;
static DiffTestApi g_diff;
static Axi4Checker g_chk;
static Axi4Slave g_slave;

static bool in_pmem(const uint32_t addr, const uint32_t len) {
  return addr >= kPmemBase && static_cast<uint64_t>(addr - kPmemBase) + len <= kPmemSize;
}

static bool in_fb(const uint32_t addr, const uint32_t len) {
  return addr >= kFbBase && static_cast<uint64_t>(addr - kFbBase) + len <= kFbSize;
}

static uint32_t slave_read_word(const uint32_t addr) {
  const uint32_t aligned = addr & ~3u;
  if (aligned == kUartStatus) {
    g_mmio_pending = true;
    if (g_status_cycle != g_cycles) {
      g_status_cycle = g_cycles;
      g_status_value = (g_rng() & 7u) == 0u ? 1u : 0u;
    }
    return g_status_value;
  }
  if (aligned == kTimerLo) {
    g_mmio_pending = true;
    return static_cast<uint32_t>(g_cycles / 100u);
  }
  if (aligned == kTimerHi) {
    g_mmio_pending = true;
    return static_cast<uint32_t>((g_cycles / 100u) >> 32);
  }
  if (aligned == kKbdAddr) {
    g_mmio_pending = true;
    return 0u;
  }
  if (aligned == kVgaCtlAddr) {
    g_mmio_pending = true;
    return (kVgaWidth << 16) | kVgaHeight;
  }
  if (aligned == kVgaSyncAddr) {
    g_mmio_pending = true;
    return 0u;
  }
  if (in_fb(aligned, 4u)) {
    g_mmio_pending = true;
    const uint32_t off = aligned - kFbBase;
    uint32_t val = 0;
    for (uint32_t i = 0; i < 4u; ++i) {
      val |= static_cast<uint32_t>(g_fb[off + i]) << (8u * i);
    }
    return val;
  }
  if (in_pmem(aligned, 4u)) {
    const uint32_t off = aligned - kPmemBase;
    uint32_t val = 0;
    for (uint32_t i = 0; i < 4u; ++i) {
      val |= static_cast<uint32_t>(pmem[off + i]) << (8u * i);
    }
    return val;
  }
  g_mmio_pending = true;
  return 0u;
}

static void slave_write_word(const uint32_t addr, const uint32_t data, const uint8_t strb) {
  const uint32_t aligned = addr & ~3u;
  if (aligned == kUartData) {
    g_mmio_pending = true;
    if (strb & 1u) {
      std::fputc(static_cast<int>(data & 0xffu), stderr);
    }
    return;
  }
  if (aligned == kVgaSyncAddr) {
    g_mmio_pending = true;
    if (data != 0u) ++g_fb_syncs;
    return;
  }
  if (aligned == kVgaCtlAddr || aligned == kKbdAddr) {
    g_mmio_pending = true;
    return;
  }
  if (in_fb(aligned, 4u)) {
    g_mmio_pending = true;
    const uint32_t off = aligned - kFbBase;
    for (uint32_t i = 0; i < 4u; ++i) {
      if ((strb >> i) & 1u) {
        g_fb[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
      }
    }
    return;
  }
  if (in_pmem(aligned, 4u)) {
    const uint32_t off = aligned - kPmemBase;
    for (uint32_t i = 0; i < 4u; ++i) {
      if ((strb >> i) & 1u) {
        pmem[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
      }
    }
    return;
  }
  g_mmio_pending = true;
}

static bool load_image(const char* const path) {
  std::FILE* const fp = std::fopen(path, "rb");
  if (fp == nullptr) {
    std::fprintf(stderr, "cannot open image: %s\n", path);
    return false;
  }
  std::fseek(fp, 0, SEEK_END);
  const long size = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (size < 0 || static_cast<unsigned long>(size) > kPmemSize) {
    std::fprintf(stderr, "bad image size: %ld\n", size);
    std::fclose(fp);
    return false;
  }
  const size_t n = std::fread(pmem.data(), 1, static_cast<size_t>(size), fp);
  std::fclose(fp);
  g_img_size = n;
  return n == static_cast<size_t>(size);
}

static void iring_push(const uint32_t pc, const uint32_t inst) {
  g_iring[g_iring_idx] = {pc, inst, true};
  g_iring_idx = (g_iring_idx + 1) % kIRingSize;
}

static void iring_dump() {
  std::fprintf(stderr, "=== Last %zu retired instructions (iringbuf) ===\n", kIRingSize);
  for (size_t i = 0; i < kIRingSize; ++i) {
    const size_t idx = (g_iring_idx + i) % kIRingSize;
    if (!g_iring[idx].valid) continue;
    const bool is_last = (i + 1 == kIRingSize) || !g_iring[(idx + 1) % kIRingSize].valid;
    std::fprintf(stderr, "  %s pc=0x%08x inst=0x%08x\n",
                 is_last ? "-->" : "   ", g_iring[idx].pc, g_iring[idx].inst);
  }
}

static bool is_mcycle_csr_inst(const uint32_t inst) {
  const uint32_t opcode = inst & 0x7fu;
  const uint32_t funct3 = (inst >> 12) & 0x7u;
  const uint32_t csr = (inst >> 20) & 0xfffu;
  return opcode == 0x73u && funct3 != 0u && (csr == 0xb00u || csr == 0xb80u);
}

static bool init_difftest(const char* const so_path) {
  g_diff.handle = dlopen(so_path, RTLD_LAZY);
  if (g_diff.handle == nullptr) {
    std::fprintf(stderr, "dlopen(%s) failed: %s\n", so_path, dlerror());
    return false;
  }
  g_diff.memcpy_fn = reinterpret_cast<decltype(g_diff.memcpy_fn)>(dlsym(g_diff.handle, "difftest_memcpy"));
  g_diff.regcpy_fn = reinterpret_cast<decltype(g_diff.regcpy_fn)>(dlsym(g_diff.handle, "difftest_regcpy"));
  g_diff.exec_fn   = reinterpret_cast<decltype(g_diff.exec_fn)>(dlsym(g_diff.handle, "difftest_exec"));
  g_diff.init_fn   = reinterpret_cast<decltype(g_diff.init_fn)>(dlsym(g_diff.handle, "difftest_init"));
  if (!g_diff.memcpy_fn || !g_diff.regcpy_fn || !g_diff.exec_fn || !g_diff.init_fn) {
    std::fprintf(stderr, "missing difftest symbol in %s\n", so_path);
    return false;
  }
  g_diff.init_fn(0);
  g_diff.memcpy_fn(kPmemBase, pmem.data(), g_img_size, kDiffTestToRef);
  Riscv32eState init_state{};
  init_state.pc = kPmemBase;
  g_diff.regcpy_fn(&init_state, kDiffTestToRef);
  g_diff.enabled = true;
  return true;
}

static Riscv32eState capture_dut_state(const Vrv32e_axi4_top* const top) {
  Riscv32eState s{};
  for (int r = 0; r < 16; ++r) {
    s.gpr[r] = static_cast<uint32_t>(top->dbg_gprs[r]);
  }
  s.pc = static_cast<uint32_t>(top->dbg_pc);
  return s;
}

static void drive_slave_outputs(Vrv32e_axi4_top* const top) {
  top->io_master_arready = (!g_slave.r_active && g_slave.ar_delay == 0u) ? 1 : 0;
  top->io_master_rvalid  = (g_slave.r_active && g_slave.r_delay == 0u) ? 1 : 0;
  top->io_master_rdata   = g_slave.r_data;
  top->io_master_rresp   = 0;
  top->io_master_rlast   = 1;
  top->io_master_rid     = g_slave.r_id;

  top->io_master_awready = (!g_slave.aw_captured && !g_slave.b_active && g_slave.aw_delay == 0u) ? 1 : 0;
  top->io_master_wready  = (!g_slave.w_captured  && !g_slave.b_active && g_slave.w_delay  == 0u) ? 1 : 0;
  top->io_master_bvalid  = (g_slave.b_active && g_slave.b_delay == 0u) ? 1 : 0;
  top->io_master_bresp   = 0;
  top->io_master_bid     = g_slave.b_id;
}

static bool check_axi4_protocol(const Vrv32e_axi4_top* const top) {
  bool ok = true;
  if (g_chk.prev_arvalid && !g_chk.prev_arready) {
    ++g_chk.checks;
    if (!top->io_master_arvalid ||
        top->io_master_araddr != g_chk.prev_araddr ||
        top->io_master_arid != g_chk.prev_arid ||
        top->io_master_arlen != g_chk.prev_arlen ||
        top->io_master_arsize != g_chk.prev_arsize ||
        top->io_master_arburst != g_chk.prev_arburst) {
      std::fprintf(stderr, "AXI4 PROTOCOL VIOLATION (AR stability) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      ok = false;
    }
  }
  if (g_chk.prev_awvalid && !g_chk.prev_awready) {
    ++g_chk.checks;
    if (!top->io_master_awvalid ||
        top->io_master_awaddr != g_chk.prev_awaddr ||
        top->io_master_awid != g_chk.prev_awid ||
        top->io_master_awlen != g_chk.prev_awlen ||
        top->io_master_awsize != g_chk.prev_awsize ||
        top->io_master_awburst != g_chk.prev_awburst) {
      std::fprintf(stderr, "AXI4 PROTOCOL VIOLATION (AW stability) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      ok = false;
    }
  }
  if (g_chk.prev_wvalid && !g_chk.prev_wready) {
    ++g_chk.checks;
    if (!top->io_master_wvalid ||
        top->io_master_wdata != g_chk.prev_wdata ||
        top->io_master_wstrb != g_chk.prev_wstrb ||
        static_cast<bool>(top->io_master_wlast) != g_chk.prev_wlast) {
      std::fprintf(stderr, "AXI4 PROTOCOL VIOLATION (W stability) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      ok = false;
    }
  }
  if (top->dbg_axi_err) {
    std::fprintf(stderr, "AXI4 PROTOCOL VIOLATION (non-OKAY BRESP/RRESP sticky error) at cycle %llu\n",
                 static_cast<unsigned long long>(g_cycles));
    ++g_chk.violations;
    ok = false;
  }
  return ok;
}

static bool single_cycle(Vrv32e_axi4_top* const top) {
  drive_slave_outputs(top);
  top->clock = 0;
  top->eval();

  if (!check_axi4_protocol(top)) return false;

  if (top->dbg_clint_access) {
    g_mmio_pending = true;
  }

  // Sample master + slave signals right before posedge
  const bool arvalid = top->io_master_arvalid;
  const bool arready = top->io_master_arready;
  const uint32_t araddr = top->io_master_araddr;
  const uint8_t arid = top->io_master_arid;
  const uint8_t arlen = top->io_master_arlen;
  const uint8_t arsize = top->io_master_arsize;
  const uint8_t arburst = top->io_master_arburst;

  const bool rvalid = top->io_master_rvalid;
  const bool rready = top->io_master_rready;

  const bool awvalid = top->io_master_awvalid;
  const bool awready = top->io_master_awready;
  const uint32_t awaddr = top->io_master_awaddr;
  const uint8_t awid = top->io_master_awid;
  const uint8_t awlen = top->io_master_awlen;
  const uint8_t awsize = top->io_master_awsize;
  const uint8_t awburst = top->io_master_awburst;

  const bool wvalid = top->io_master_wvalid;
  const bool wready = top->io_master_wready;
  const uint32_t wdata = top->io_master_wdata;
  const uint8_t wstrb = top->io_master_wstrb;
  const bool wlast = top->io_master_wlast;

  const bool bvalid = top->io_master_bvalid;
  const bool bready = top->io_master_bready;

  // Save for next-cycle AXI4 stability checks
  g_chk.prev_arvalid = arvalid;
  g_chk.prev_arready = arready;
  g_chk.prev_araddr = araddr;
  g_chk.prev_arid = arid;
  g_chk.prev_arlen = arlen;
  g_chk.prev_arsize = arsize;
  g_chk.prev_arburst = arburst;

  g_chk.prev_awvalid = awvalid;
  g_chk.prev_awready = awready;
  g_chk.prev_awaddr = awaddr;
  g_chk.prev_awid = awid;
  g_chk.prev_awlen = awlen;
  g_chk.prev_awsize = awsize;
  g_chk.prev_awburst = awburst;

  g_chk.prev_wvalid = wvalid;
  g_chk.prev_wready = wready;
  g_chk.prev_wdata = wdata;
  g_chk.prev_wstrb = wstrb;
  g_chk.prev_wlast = wlast;

  // Rising edge
  top->clock = 1;
  top->eval();
  ++g_cycles;

  // Advance slave state on posedge
  // 1) Read channel
  if (g_slave.r_active) {
    if (g_slave.r_delay > 0u) {
      --g_slave.r_delay;
    } else if (rvalid && rready) {
      ++g_chk.r_handshakes;
      ++g_chk.checks;
      g_slave.r_active = false;
      g_slave.ar_delay = g_slave.next_delay();
    }
  } else {
    if (g_slave.ar_delay > 0u) {
      if (arvalid) --g_slave.ar_delay;
    } else if (arvalid && arready) {
      ++g_chk.ar_handshakes;
      ++g_chk.checks;
      if (arsize > 2u || arlen != 0u || (araddr & ((1u << arsize) - 1u)) != 0u) {
        std::fprintf(stderr,
                     "AXI4 PROTOCOL VIOLATION (AR attrs: addr=0x%08x size=%u len=%u) at cycle %llu\n",
                     araddr, static_cast<unsigned>(arsize), static_cast<unsigned>(arlen),
                     static_cast<unsigned long long>(g_cycles));
        ++g_chk.violations;
        return false;
      }
      g_slave.r_active = true;
      g_slave.r_id = arid;
      g_slave.r_data = slave_read_word(araddr);
      g_slave.r_delay = g_slave.next_delay();
    }
  }

  // 2) Write channel (independent AW & W)
  if (g_slave.b_active) {
    if (g_slave.b_delay > 0u) {
      --g_slave.b_delay;
    } else if (bvalid && bready) {
      ++g_chk.b_handshakes;
      ++g_chk.checks;
      g_slave.b_active = false;
      g_slave.aw_delay = g_slave.next_delay();
      g_slave.w_delay = g_slave.next_delay();
    }
  } else {
    if (!g_slave.aw_captured) {
      if (g_slave.aw_delay > 0u) {
        if (awvalid) --g_slave.aw_delay;
      } else if (awvalid && awready) {
        ++g_chk.aw_handshakes;
        ++g_chk.checks;
        if (awsize > 2u || awlen != 0u || (awaddr & ((1u << awsize) - 1u)) != 0u) {
          std::fprintf(stderr,
                       "AXI4 PROTOCOL VIOLATION (AW attrs: addr=0x%08x size=%u len=%u) at cycle %llu\n",
                       awaddr, static_cast<unsigned>(awsize), static_cast<unsigned>(awlen),
                       static_cast<unsigned long long>(g_cycles));
          ++g_chk.violations;
          return false;
        }
        g_slave.aw_captured = true;
        g_slave.aw_addr = awaddr;
        g_slave.aw_id = awid;
        g_slave.aw_size = awsize;
        g_slave.aw_len = awlen;
      }
    }
    if (!g_slave.w_captured) {
      if (g_slave.w_delay > 0u) {
        if (wvalid) --g_slave.w_delay;
      } else if (wvalid && wready) {
        ++g_chk.w_handshakes;
        ++g_chk.checks;
        if (wstrb == 0u || !wlast) {
          std::fprintf(stderr,
                       "AXI4 PROTOCOL VIOLATION (W attrs: wstrb=0x%x wlast=%d) at cycle %llu\n",
                       static_cast<unsigned>(wstrb), static_cast<int>(wlast),
                       static_cast<unsigned long long>(g_cycles));
          ++g_chk.violations;
          return false;
        }
        g_slave.w_captured = true;
        g_slave.w_data = wdata;
        g_slave.w_strb = wstrb;
      }
    }
    if (g_slave.aw_captured && g_slave.w_captured) {
      ++g_chk.checks;
      const uint32_t lane_base = g_slave.aw_addr & ~((1u << g_slave.aw_size) - 1u);
      const uint32_t mask = ((1u << (1u << g_slave.aw_size)) - 1u) << (lane_base & 3u);
      if (g_slave.w_strb == 0u || (g_slave.w_strb & ~mask) != 0u) {
        std::fprintf(stderr,
                     "AXI4 PROTOCOL VIOLATION (narrow WSTRB: awaddr=0x%08x awsize=%u wstrb=0x%x allowed=0x%x) at cycle %llu\n",
                     g_slave.aw_addr, static_cast<unsigned>(g_slave.aw_size),
                     static_cast<unsigned>(g_slave.w_strb), mask,
                     static_cast<unsigned long long>(g_cycles));
        ++g_chk.violations;
        return false;
      }
      slave_write_word(g_slave.aw_addr, g_slave.w_data, g_slave.w_strb);
      g_slave.aw_captured = false;
      g_slave.w_captured = false;
      g_slave.b_active = true;
      g_slave.b_id = g_slave.aw_id;
      g_slave.b_delay = g_slave.next_delay();
    }
  }

  return true;
}

int main(int argc, char** argv) {
  const char* image = nullptr;
  const char* diff_so = nullptr;
  uint64_t max_cycles = kDefaultMaxCycles;
  bool rand_delay = false;
  uint32_t seed = 0x20260417u;

  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strcmp(argv[i], "--diff") == 0 && i + 1 < argc) {
      diff_so = argv[++i];
    } else if (std::strncmp(argv[i], "--diff=", 7) == 0) {
      diff_so = argv[i] + 7;
    } else if (std::strcmp(argv[i], "--rand-delay") == 0) {
      rand_delay = true;
    } else if (std::strcmp(argv[i], "--seed") == 0 && i + 1 < argc) {
      seed = static_cast<uint32_t>(std::strtoul(argv[++i], nullptr, 0));
    } else if (std::strcmp(argv[i], "--print-gpu") == 0) {
      g_print_gpu = true;
    } else if (image == nullptr) {
      image = argv[i];
    }
  }
  if (image == nullptr) {
    std::fprintf(stderr,
                 "Usage: %s <image.bin> [--max-cycles N] [--rand-delay] [--seed S] [--diff <nemu-so>] [--print-gpu]\n",
                 argv[0]);
    return 2;
  }

  pmem.assign(kPmemSize, 0);
  g_fb.assign(kFbSize, 0);
  if (!load_image(image)) return 2;
  if (diff_so != nullptr && !init_difftest(diff_so)) return 2;

  g_slave = Axi4Slave{};
  g_slave.rand_delay = rand_delay;
  g_slave.lfsr = seed ? seed : 0xACE1u;
  g_slave.ar_delay = g_slave.next_delay();
  g_slave.aw_delay = g_slave.next_delay();
  g_slave.w_delay = g_slave.next_delay();
  g_chk = Axi4Checker{};

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vrv32e_axi4_top* const top = new Vrv32e_axi4_top{contextp};
  top->io_interrupt = 0;
  top->io_slave_awvalid = 0;
  top->io_slave_awaddr = 0;
  top->io_slave_awid = 0;
  top->io_slave_awlen = 0;
  top->io_slave_awsize = 0;
  top->io_slave_awburst = 0;
  top->io_slave_wvalid = 0;
  top->io_slave_wdata = 0;
  top->io_slave_wstrb = 0;
  top->io_slave_wlast = 0;
  top->io_slave_bready = 0;
  top->io_slave_arvalid = 0;
  top->io_slave_araddr = 0;
  top->io_slave_arid = 0;
  top->io_slave_arlen = 0;
  top->io_slave_arsize = 0;
  top->io_slave_arburst = 0;
  top->io_slave_rready = 0;
  drive_slave_outputs(top);
  top->clock = 0;
  top->reset = 1;
  top->eval();
  for (int i = 0; i < 10; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;
  g_cycles = 0;
  g_insts = 0;
  g_fb_syncs = 0;
  g_status_cycle = ~0ull;
  g_mmio_pending = false;

  bool trapped = false;
  bool diff_failed = false;
  bool axi_failed = false;
  uint32_t trap_code = 0;
  uint32_t trap_pc = 0;

  for (uint64_t i = 0; i < max_cycles; ++i) {
    if (!single_cycle(top)) {
      axi_failed = true;
      break;
    }
    if (top->dbg_retire) {
      ++g_insts;
      const uint32_t retired_pc = static_cast<uint32_t>(top->dbg_retire_pc);
      const uint32_t retired_inst = static_cast<uint32_t>(top->dbg_inst);
      iring_push(retired_pc, retired_inst);

      if (top->dbg_halted) {
        trapped = true;
        trap_code = static_cast<uint32_t>(top->dbg_gprs[10]);
        trap_pc = retired_pc;
        break;
      }

      if (g_diff.enabled) {
        Riscv32eState dut_state = capture_dut_state(top);
        if (g_mmio_pending || is_mcycle_csr_inst(retired_inst)) {
          g_diff.regcpy_fn(&dut_state, kDiffTestToRef);
        } else {
          g_diff.exec_fn(1);
          Riscv32eState ref_state{};
          g_diff.regcpy_fn(&ref_state, kDiffTestToDut);
          bool mismatch = (ref_state.pc != dut_state.pc);
          for (int r = 0; r < 16; ++r) {
            if (ref_state.gpr[r] != dut_state.gpr[r]) mismatch = true;
          }
          if (mismatch) {
            std::fprintf(stderr, "DiffTest FAIL at inst %llu (cycle %llu) after pc=0x%08x inst=0x%08x:\n",
                         static_cast<unsigned long long>(g_insts),
                         static_cast<unsigned long long>(g_cycles),
                         retired_pc, retired_inst);
            std::fprintf(stderr, "  PC: dut=0x%08x ref=0x%08x\n", dut_state.pc, ref_state.pc);
            for (int r = 0; r < 16; ++r) {
              if (dut_state.gpr[r] != ref_state.gpr[r]) {
                std::fprintf(stderr, "  x%d: dut=0x%08x ref=0x%08x\n", r, dut_state.gpr[r], ref_state.gpr[r]);
              }
            }
            iring_dump();
            diff_failed = true;
            break;
          }
        }
      }
      g_mmio_pending = false;
    }
  }

  if (g_fb_syncs > 0 || g_print_gpu) {
    uint32_t nonzero_pixels = 0;
    for (uint32_t p = 0; p < kVgaWidth * kVgaHeight; ++p) {
      uint32_t px = 0;
      std::memcpy(&px, &g_fb[p * 4u], 4u);
      if (px != 0u) ++nonzero_pixels;
    }
    std::printf("GPU summary: fb_syncs = %llu, nonzero_pixels = %u / %u\n",
                static_cast<unsigned long long>(g_fb_syncs),
                nonzero_pixels, kVgaWidth * kVgaHeight);
  }

  int status;
  if (axi_failed || diff_failed) {
    status = 1;
  } else if (!trapped) {
    std::fprintf(stderr, "TIMEOUT after %llu cycles (%llu insts) at pc=0x%08x\n",
                 static_cast<unsigned long long>(g_cycles),
                 static_cast<unsigned long long>(g_insts),
                 static_cast<uint32_t>(top->dbg_pc));
    iring_dump();
    status = 1;
  } else if (trap_code == 0) {
    std::printf("HIT GOOD TRAP at pc = 0x%08x, cycles = %llu, insts = %llu, axi_checks = %llu (violations = %llu, AR=%llu R=%llu AW=%llu W=%llu B=%llu)\n",
                trap_pc,
                static_cast<unsigned long long>(g_cycles),
                static_cast<unsigned long long>(g_insts),
                static_cast<unsigned long long>(g_chk.checks),
                static_cast<unsigned long long>(g_chk.violations),
                static_cast<unsigned long long>(g_chk.ar_handshakes),
                static_cast<unsigned long long>(g_chk.r_handshakes),
                static_cast<unsigned long long>(g_chk.aw_handshakes),
                static_cast<unsigned long long>(g_chk.w_handshakes),
                static_cast<unsigned long long>(g_chk.b_handshakes));
    status = 0;
  } else {
    std::fprintf(stderr, "HIT BAD TRAP at pc = 0x%08x, a0 = 0x%08x (%u), cycles = %llu\n",
                 trap_pc, trap_code, trap_code, static_cast<unsigned long long>(g_cycles));
    iring_dump();
    status = 1;
  }

  top->final();
  delete top;
  delete contextp;
  if (g_diff.handle != nullptr) dlclose(g_diff.handle);
  return status;
}
