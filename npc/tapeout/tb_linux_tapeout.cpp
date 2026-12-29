#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "verilated.h"
#include "Vysyx_26070001_linux.h"

static constexpr uint32_t kPmemBase      = 0x80000000u;
static constexpr uint32_t kPmemSize      = 128u * 1024u * 1024u;
static constexpr uint32_t kFinisherBase  = 0x00100000u;
static constexpr uint32_t kUartBase      = 0x10000000u;
static constexpr uint32_t kUartSize      = 0x00000100u;
static constexpr uint64_t kDefaultMaxCyc = 2000000ull;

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

  bool r_burst_active = false;
  uint32_t r_beats_expected = 0;
  uint32_t r_beats_seen = 0;
  uint8_t r_expected_id = 0;

  bool w_burst_active = false;
  uint32_t w_beats_expected = 0;
  uint32_t w_beats_seen = 0;
  uint32_t w_cur_addr = 0;
  uint8_t w_len = 0;
  uint8_t w_size = 0;
  bool b_pending = false;
  uint8_t b_expected_id = 0;

  uint64_t checks = 0;
  uint64_t violations = 0;
  uint64_t ar_handshakes = 0;
  uint64_t r_handshakes = 0;
  uint64_t aw_handshakes = 0;
  uint64_t w_handshakes = 0;
  uint64_t b_handshakes = 0;
  uint64_t coupled_aw_w = 0;
  uint64_t unc_writes = 0;
  uint64_t burst8_writes = 0;
  uint64_t p2_5_aligned_hw_writes = 0;
};

struct StrictApbAxi4Slave {
  bool rand_delay = false;
  bool strict_apb_write = true;
  uint32_t lfsr = 0xBEEFu;

  uint32_t ar_delay = 0;
  uint32_t r_delay = 0;
  uint32_t aw_delay = 0;
  uint32_t w_delay = 0;
  uint32_t b_delay = 0;

  bool r_active = false;
  uint32_t r_addr = 0;
  uint32_t r_data = 0;
  uint8_t r_resp = 0;
  uint8_t r_id = 0;
  uint8_t r_len = 0;
  uint8_t r_size = 0;
  uint8_t r_burst = 0;
  uint8_t r_beat = 0;

  bool aw_active = false;
  uint32_t aw_addr = 0;
  uint8_t aw_id = 0;
  uint8_t aw_len = 0;
  uint8_t aw_size = 0;
  uint8_t aw_burst = 0;
  uint8_t aw_bresp = 0;
  uint8_t w_beat = 0;

  bool b_active = false;
  uint8_t b_id = 0;
  uint8_t b_resp = 0;

  uint32_t next_rand() {
    uint32_t x = lfsr;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    lfsr = x;
    return x;
  }

  uint32_t next_delay() {
    if (!rand_delay) return 0u;
    return next_rand() & 3u;
  }
};

static std::vector<uint8_t> g_pmem;
static uint32_t g_uart_regs[kUartSize / 4u] = {};
static std::string g_uart_buf;
static Axi4Checker g_chk;
static StrictApbAxi4Slave g_slave;
static uint64_t g_cycles = 0;
static bool g_finished = false;
static uint32_t g_finish_val = 0;

static bool in_pmem(const uint32_t addr, const uint32_t len) {
  return addr >= kPmemBase && static_cast<uint64_t>(addr - kPmemBase) + len <= kPmemSize;
}

static uint32_t merge_word(const uint32_t old_w, const uint32_t new_w, const uint8_t strb) {
  uint32_t res = old_w;
  for (uint32_t i = 0; i < 4u; ++i) {
    if ((strb >> i) & 1u) {
      const uint32_t mask = 0xffu << (8u * i);
      res = (res & ~mask) | (new_w & mask);
    }
  }
  return res;
}

static bool check_wstrb_legal(const uint32_t addr, const uint8_t size, const uint8_t strb) {
  const uint32_t lane = addr & 3u;
  uint8_t allowed = 0xfu;
  if (size == 0u) {
    allowed = static_cast<uint8_t>(1u << lane);
  } else if (size == 1u) {
    allowed = (lane < 2u) ? 0x3u : 0xcu;
  } else if (size == 2u) {
    allowed = 0xfu;
  } else {
    return false;
  }
  return (strb & ~allowed) == 0u;
}

static uint32_t slave_read_word(const uint32_t addr, bool* mapped_out) {
  const uint32_t aligned = addr & ~3u;
  *mapped_out = true;

  if (aligned >= kUartBase && aligned < kUartBase + kUartSize) {
    return g_uart_regs[(aligned - kUartBase) >> 2];
  }
  if (aligned == kFinisherBase) {
    return g_finish_val;
  }
  if (in_pmem(aligned, 4u)) {
    const uint32_t off = aligned - kPmemBase;
    uint32_t val = 0;
    for (uint32_t i = 0; i < 4u; ++i) {
      val |= static_cast<uint32_t>(g_pmem[off + i]) << (8u * i);
    }
    return val;
  }
  *mapped_out = false;
  return 0u;
}

static bool slave_write_word(const uint32_t addr, const uint32_t data, const uint8_t strb) {
  const uint32_t aligned = addr & ~3u;

  if (aligned == kUartBase) {
    if (strb & 1u) {
      const char ch = static_cast<char>(data & 0xffu);
      g_uart_buf.push_back(ch);
      std::fputc(ch, stdout);
      std::fflush(stdout);
    }
    return true;
  }
  if (aligned >= kUartBase && aligned < kUartBase + kUartSize) {
    const uint32_t idx = (aligned - kUartBase) >> 2;
    g_uart_regs[idx] = merge_word(g_uart_regs[idx], data, strb);
    return true;
  }
  if (aligned == kFinisherBase) {
    g_finish_val = merge_word(g_finish_val, data, strb);
    g_finished = true;
    return true;
  }
  if (in_pmem(aligned, 4u)) {
    const uint32_t off = aligned - kPmemBase;
    for (uint32_t i = 0; i < 4u; ++i) {
      if ((strb >> i) & 1u) {
        g_pmem[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
      }
    }
    return true;
  }
  return false;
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
  if (size <= 0 || static_cast<unsigned long>(size) > kPmemSize) {
    std::fprintf(stderr, "bad image size: %ld\n", size);
    std::fclose(fp);
    return false;
  }
  const size_t n = std::fread(g_pmem.data(), 1, static_cast<size_t>(size), fp);
  std::fclose(fp);
  return n == static_cast<size_t>(size);
}

static bool is_bus_quiescent(const Vysyx_26070001_linux* const top) {
  return !g_chk.r_burst_active && !g_chk.w_burst_active && !g_chk.b_pending &&
         !g_slave.r_active && !g_slave.aw_active && !g_slave.b_active &&
         !top->io_master_arvalid && !top->io_master_awvalid && !top->io_master_wvalid;
}

static bool check_axi4_protocol(const Vysyx_26070001_linux* const top) {
  bool ok = true;
  if (g_chk.prev_arvalid && !g_chk.prev_arready) {
    ++g_chk.checks;
    if (!top->io_master_arvalid ||
        top->io_master_araddr != g_chk.prev_araddr ||
        top->io_master_arid != g_chk.prev_arid ||
        top->io_master_arlen != g_chk.prev_arlen ||
        top->io_master_arsize != g_chk.prev_arsize ||
        top->io_master_arburst != g_chk.prev_arburst) {
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (AR stability) at cycle %llu\n",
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
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (AW stability) at cycle %llu\n",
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
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (W stability) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      ok = false;
    }
  }
  if (top->io_slave_awready || top->io_slave_wready || top->io_slave_bvalid ||
      top->io_slave_arready || top->io_slave_rvalid) {
    std::fprintf(stderr, "LINUX AXI4 SLAVE TIE-OFF VIOLATION at cycle %llu\n",
                 static_cast<unsigned long long>(g_cycles));
    ++g_chk.violations;
    ok = false;
  }
  return ok;
}

static bool single_cycle(Vysyx_26070001_linux* const top) {
  top->io_interrupt = 0;
  top->io_ext_irq = 0;

  top->io_master_arready = (!g_slave.r_active && g_slave.ar_delay == 0u) ? 1 : 0;
  top->io_master_rvalid  = (g_slave.r_active && g_slave.r_delay == 0u) ? 1 : 0;
  top->io_master_rdata   = g_slave.r_data;
  top->io_master_rresp   = g_slave.r_active ? g_slave.r_resp : 0u;
  top->io_master_rlast   = (g_slave.r_active && g_slave.r_beat == g_slave.r_len) ? 1 : 0;
  top->io_master_rid     = g_slave.r_id;

  top->io_master_awready = 0;
  top->io_master_wready  = 0;
  top->io_master_bvalid  = (g_slave.b_active && g_slave.b_delay == 0u) ? 1 : 0;
  top->io_master_bresp   = g_slave.b_active ? g_slave.b_resp : 0u;
  top->io_master_bid     = g_slave.b_id;

  top->clock = 0;
  top->eval();

  const bool awv0 = (top->io_master_awvalid != 0);
  const bool wv0  = (top->io_master_wvalid != 0);

  if (g_slave.strict_apb_write) {
    if (!g_slave.aw_active && !g_slave.b_active) {
      const bool coupled = awv0 && wv0 && (g_slave.aw_delay == 0u);
      top->io_master_awready = coupled ? 1 : 0;
      top->io_master_wready  = coupled ? 1 : 0;
    } else {
      top->io_master_awready = 0;
      top->io_master_wready  = (g_slave.aw_active && !g_slave.b_active && g_slave.w_delay == 0u) ? 1 : 0;
    }
  } else {
    top->io_master_awready = (!g_slave.aw_active && !g_slave.b_active && g_slave.aw_delay == 0u) ? 1 : 0;
    top->io_master_wready  = (g_slave.aw_active && !g_slave.b_active && g_slave.w_delay == 0u) ? 1 : 0;
  }
  top->eval();

  ++g_chk.checks;
  if ((top->io_master_awvalid != 0) != awv0 || (top->io_master_wvalid != 0) != wv0) {
    std::fprintf(stderr, "LINUX AXI4 VIOLATION (ready->valid combinational dependency) at cycle %llu\n",
                 static_cast<unsigned long long>(g_cycles));
    ++g_chk.violations;
    return false;
  }

  if (!check_axi4_protocol(top)) return false;

  const bool arvalid = top->io_master_arvalid;
  const bool arready = top->io_master_arready;
  const uint32_t araddr = top->io_master_araddr;
  const uint8_t arid = top->io_master_arid;
  const uint8_t arlen = top->io_master_arlen;
  const uint8_t arsize = top->io_master_arsize;
  const uint8_t arburst = top->io_master_arburst;

  const bool rvalid = top->io_master_rvalid;
  const bool rready = top->io_master_rready;
  const bool rlast  = top->io_master_rlast;
  const uint8_t rid = top->io_master_rid;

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
  const uint8_t bid = top->io_master_bid;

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

  top->clock = 1;
  top->eval();
  ++g_cycles;

  if (!g_slave.r_active && g_slave.ar_delay > 0u) --g_slave.ar_delay;
  if (g_slave.r_active && g_slave.r_delay > 0u) --g_slave.r_delay;
  if (!g_slave.aw_active && !g_slave.b_active && g_slave.aw_delay > 0u) --g_slave.aw_delay;
  if (g_slave.aw_active && !g_slave.b_active && g_slave.w_delay > 0u) --g_slave.w_delay;
  if (g_slave.b_active && g_slave.b_delay > 0u) --g_slave.b_delay;

  if (arvalid && arready) {
    ++g_chk.ar_handshakes;
    ++g_chk.checks;
    if (arsize > 2u || (arsize == 2u && (araddr & 3u) != 0u)) {
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (AR size/align: addr=0x%08x size=%u len=%u)\n",
                   araddr, arsize, arlen);
      ++g_chk.violations;
      return false;
    }
    g_chk.r_burst_active = true;
    g_chk.r_beats_expected = static_cast<uint32_t>(arlen) + 1u;
    g_chk.r_beats_seen = 0u;
    g_chk.r_expected_id = arid;

    g_slave.r_active = true;
    g_slave.r_addr = araddr;
    g_slave.r_id = arid;
    g_slave.r_len = arlen;
    g_slave.r_size = arsize;
    g_slave.r_burst = arburst;
    g_slave.r_beat = 0u;
    bool mapped = false;
    g_slave.r_data = slave_read_word(araddr, &mapped);
    g_slave.r_resp = mapped ? 0u : 2u;
    g_slave.r_delay = g_slave.next_delay();
  }

  if (rvalid && rready) {
    ++g_chk.r_handshakes;
    ++g_chk.checks;
    ++g_chk.r_beats_seen;
    const bool expect_last = (g_chk.r_beats_seen == g_chk.r_beats_expected);
    if (!g_chk.r_burst_active || (rlast != expect_last) || (rid != g_chk.r_expected_id)) {
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (R beat/RLAST/RID mismatch)\n");
      ++g_chk.violations;
      return false;
    }
    if (rlast) {
      g_chk.r_burst_active = false;
      g_slave.r_active = false;
      g_slave.ar_delay = g_slave.next_delay();
    } else {
      ++g_slave.r_beat;
      if (g_slave.r_burst == 1u) g_slave.r_addr += (1u << g_slave.r_size);
      bool mapped = false;
      g_slave.r_data = slave_read_word(g_slave.r_addr, &mapped);
      g_slave.r_resp = mapped ? 0u : 2u;
      g_slave.r_delay = g_slave.next_delay();
    }
  }

  if (awvalid && awready && wvalid && wready) {
    ++g_chk.coupled_aw_w;
  }

  if (awvalid && awready) {
    ++g_chk.aw_handshakes;
    ++g_chk.checks;
    if (awsize > 2u || (awsize == 2u && (awaddr & 3u) != 0u)) {
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (AW size/align: addr=0x%08x size=%u len=%u)\n",
                   awaddr, awsize, awlen);
      ++g_chk.violations;
      return false;
    }
    if (awlen == 0u) ++g_chk.unc_writes;
    else if (awlen == 7u) ++g_chk.burst8_writes;

    g_chk.w_burst_active = true;
    g_chk.w_beats_expected = static_cast<uint32_t>(awlen) + 1u;
    g_chk.w_beats_seen = 0u;
    g_chk.w_cur_addr = awaddr;
    g_chk.w_len = awlen;
    g_chk.w_size = awsize;
    g_chk.b_pending = true;
    g_chk.b_expected_id = awid;

    g_slave.aw_active = true;
    g_slave.aw_addr = awaddr;
    g_slave.aw_id = awid;
    g_slave.aw_len = awlen;
    g_slave.aw_size = awsize;
    g_slave.aw_burst = awburst;
    g_slave.aw_bresp = 0u;
    g_slave.w_beat = 0u;
  }

  if (wvalid && wready) {
    ++g_chk.w_handshakes;
    ++g_chk.w_beats_seen;
    ++g_chk.checks;
    if (!g_slave.aw_active || !check_wstrb_legal(g_chk.w_cur_addr, g_chk.w_size, wstrb) ||
        (g_chk.w_len > 0u && wstrb != 0xFu)) {
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (W beat/WSTRB=0x%x addr=0x%08x size=%u len=%u)\n",
                   wstrb, g_chk.w_cur_addr, g_chk.w_size, g_chk.w_len);
      ++g_chk.violations;
      return false;
    }
    if (g_chk.w_len == 0u && g_chk.w_size == 2u && wstrb == 0x6u && (g_chk.w_cur_addr & 3u) == 0u) {
      ++g_chk.p2_5_aligned_hw_writes;
    }
    const bool expect_last = (g_chk.w_beats_seen == g_chk.w_beats_expected);
    if (!g_chk.w_burst_active || (wlast != expect_last)) {
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (WLAST mismatch: seen=%u exp=%u wlast=%d)\n",
                   g_chk.w_beats_seen, g_chk.w_beats_expected, wlast ? 1 : 0);
      ++g_chk.violations;
      return false;
    }
    if (!slave_write_word(g_slave.aw_addr, wdata, wstrb)) {
      g_slave.aw_bresp = 2u;
    }
    if (wlast) {
      g_chk.w_burst_active = false;
      g_slave.aw_active = false;
      g_slave.b_active = true;
      g_slave.b_id = g_slave.aw_id;
      g_slave.b_resp = g_slave.aw_bresp;
      g_slave.b_delay = g_slave.next_delay();
    } else {
      ++g_slave.w_beat;
      g_chk.w_cur_addr += (1u << g_chk.w_size);
      if (g_slave.aw_burst == 1u) g_slave.aw_addr += (1u << g_slave.aw_size);
      g_slave.w_delay = g_slave.next_delay();
    }
  }

  if (bvalid && bready) {
    ++g_chk.b_handshakes;
    ++g_chk.checks;
    if (!g_chk.b_pending || bid != g_chk.b_expected_id) {
      std::fprintf(stderr, "LINUX AXI4 VIOLATION (BID mismatch)\n");
      ++g_chk.violations;
      return false;
    }
    g_chk.b_pending = false;
    g_slave.b_active = false;
    g_slave.aw_delay = g_slave.next_delay();
    g_slave.w_delay = g_slave.next_delay();
  }

  return true;
}

int main(int argc, char** argv) {
  const char* img_path = nullptr;
  uint64_t max_cycles = kDefaultMaxCyc;

  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--rand-delay") == 0) {
      g_slave.rand_delay = true;
    } else if (std::strcmp(argv[i], "--strict-apb-write") == 0) {
      g_slave.strict_apb_write = true;
    } else if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (argv[i][0] != '-') {
      img_path = argv[i];
    }
  }

  if (img_path == nullptr) {
    std::fprintf(stderr, "Usage: %s <image.bin> [--strict-apb-write] [--rand-delay] [--max-cycles N]\n", argv[0]);
    return 2;
  }

  g_pmem.assign(kPmemSize, 0u);
  if (!load_image(img_path)) return 2;

  VerilatedContext* const ctx = new VerilatedContext;
  ctx->commandArgs(argc, argv);
  Vysyx_26070001_linux* const top = new Vysyx_26070001_linux{ctx};

  // Tie off unused AXI4 Slave inputs
  top->io_slave_awvalid = 0; top->io_slave_awaddr = 0; top->io_slave_awid = 0;
  top->io_slave_awlen = 0; top->io_slave_awsize = 0; top->io_slave_awburst = 0;
  top->io_slave_wvalid = 0; top->io_slave_wdata = 0; top->io_slave_wstrb = 0; top->io_slave_wlast = 0;
  top->io_slave_bready = 0;
  top->io_slave_arvalid = 0; top->io_slave_araddr = 0; top->io_slave_arid = 0;
  top->io_slave_arlen = 0; top->io_slave_arsize = 0; top->io_slave_arburst = 0;
  top->io_slave_rready = 0;
  top->io_interrupt = 0;
  top->io_ext_irq = 0;

  top->clock = 0;
  top->reset = 1;
  top->eval();
  for (int i = 0; i < 16; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;

  bool axi_failed = false;
  for (uint64_t i = 0; i < max_cycles; ++i) {
    if (!single_cycle(top)) {
      axi_failed = true;
      break;
    }
    if (g_finished) {
      // Drain final B response
      for (uint32_t d = 0; d < 64u && !is_bus_quiescent(top); ++d) {
        if (!single_cycle(top)) {
          axi_failed = true;
          break;
        }
      }
      break;
    }
  }

  const bool uart_ok    = (g_uart_buf.find("LINUX_TAPEOUT_PASS") != std::string::npos);
  const bool coupled_ok = !g_slave.strict_apb_write || (g_chk.aw_handshakes > 0u && g_chk.coupled_aw_w == g_chk.aw_handshakes);
  const bool paths_ok   = (g_chk.unc_writes > 0u) && (g_chk.burst8_writes >= 2u) && (g_chk.p2_5_aligned_hw_writes >= 1u);
  const bool ok = g_finished && (g_finish_val == 0x5555u) && !axi_failed &&
                  (g_chk.violations == 0u) && uart_ok && coupled_ok && paths_ok;

  if (ok) {
    std::printf("LINUX TAPEOUT SIM PASS: finisher=0x%04x cycles=%llu axi_checks=%llu violations=0 "
                "(AR=%llu R=%llu AW=%llu W=%llu B=%llu coupled_aw_w=%llu unc_wr=%llu burst8_wr=%llu p2_5_hw=%llu)\n",
                g_finish_val,
                (unsigned long long)g_cycles,
                (unsigned long long)g_chk.checks,
                (unsigned long long)g_chk.ar_handshakes,
                (unsigned long long)g_chk.r_handshakes,
                (unsigned long long)g_chk.aw_handshakes,
                (unsigned long long)g_chk.w_handshakes,
                (unsigned long long)g_chk.b_handshakes,
                (unsigned long long)g_chk.coupled_aw_w,
                (unsigned long long)g_chk.unc_writes,
                (unsigned long long)g_chk.burst8_writes,
                (unsigned long long)g_chk.p2_5_aligned_hw_writes);
  } else {
    std::fprintf(stderr, "LINUX TAPEOUT SIM FAIL: finished=%d val=0x%08x cycles=%llu axi_failed=%d "
                 "violations=%llu uart_ok=%d coupled_ok=%d(%llu/%llu) paths_ok=%d(unc=%llu b8=%llu p25=%llu)\n",
                 g_finished ? 1 : 0, g_finish_val, (unsigned long long)g_cycles,
                 axi_failed ? 1 : 0, (unsigned long long)g_chk.violations,
                 uart_ok ? 1 : 0, coupled_ok ? 1 : 0,
                 (unsigned long long)g_chk.coupled_aw_w, (unsigned long long)g_chk.aw_handshakes,
                 paths_ok ? 1 : 0, (unsigned long long)g_chk.unc_writes,
                 (unsigned long long)g_chk.burst8_writes, (unsigned long long)g_chk.p2_5_aligned_hw_writes);
  }

  top->final();
  delete top;
  delete ctx;
  return ok ? 0 : 1;
}
