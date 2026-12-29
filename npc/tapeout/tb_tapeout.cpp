#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "verilated.h"
#include "Vysyx_26070001.h"
#include "Vysyx_26070001___024root.h"

static constexpr uint32_t kPmemBase       = 0x80000000u;
static constexpr uint32_t kPmemSize       = 128u * 1024u * 1024u;
static constexpr uint32_t kClintBase      = 0x02000000u;
static constexpr uint32_t kClintSize      = 0x00010000u;
static constexpr uint32_t kUartData       = 0x10000000u;
static constexpr uint32_t kUartStatus     = 0x10000004u;
static constexpr uint32_t kTimerLo        = 0x20000000u;
static constexpr uint32_t kTimerHi        = 0x20000004u;
static constexpr uint32_t kKbdAddr        = 0xa0000060u;
static constexpr uint32_t kVgaCtlAddr     = 0xa0000100u;
static constexpr uint32_t kVgaSyncAddr    = 0xa0000104u;
static constexpr uint32_t kFbBase         = 0xa1000000u;
static constexpr uint32_t kVgaWidth       = 400u;
static constexpr uint32_t kVgaHeight      = 300u;
static constexpr uint32_t kFbSize         = kVgaWidth * kVgaHeight * 4u;
static constexpr uint32_t kTestMmioBase   = 0x40000000u;
static constexpr uint32_t kTestMmioSize   = 0x00000100u;
static constexpr uint32_t kSentinelAddr   = 0x40000010u;
static constexpr uint32_t kPassMagic      = 0x600DCAFEu;
static constexpr uint64_t kDefaultMaxCyc  = 200000000ull;

struct Axi4BurstChecker {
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
  uint64_t ar_bursts = 0;
  uint64_t aw_bursts = 0;
  uint64_t ar_handshakes = 0;
  uint64_t r_handshakes = 0;
  uint64_t aw_handshakes = 0;
  uint64_t w_handshakes = 0;
  uint64_t b_handshakes = 0;
  uint64_t coupled_aw_w = 0;
};

struct Axi4BurstSlave {
  bool rand_delay = false;
  bool strict_apb_write = false;
  uint32_t lfsr = 0xACE1u;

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

  bool w0_buffered = false;
  uint32_t w0_data = 0;
  uint8_t w0_strb = 0;
  bool w0_last = false;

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

struct ExternalClint {
  uint64_t mtime = 0;
  uint64_t mtimecmp = 0xFFFFFFFFFFFFFFFFull;
  uint64_t ar_cnt = 0;
  uint64_t aw_cnt = 0;
  uint64_t irq_cycles = 0;
  uint64_t irq_rises = 0;
  bool prev_irq = false;
};

struct ExternalTestMmio {
  uint32_t regs[kTestMmioSize / 4u] = {};
  uint64_t ar_cnt = 0;
  uint64_t aw_cnt = 0;
  bool sentinel_hit = false;
  uint32_t sentinel_val = 0;
};

static std::vector<uint8_t> g_pmem;
static Axi4BurstChecker g_chk;
static Axi4BurstSlave g_slave;
static ExternalClint g_clint;
static ExternalTestMmio g_mmio4000;
static std::string g_uart_buf;
static bool g_echo_uart = false;
static bool g_allow_decerr = false;
static bool g_unexpected_decerr = false;
static uint64_t g_cycles = 0;
static uint64_t g_decerr_r_cnt = 0;
static uint64_t g_decerr_w_cnt = 0;
static uint32_t g_uart_status_lfsr = 0x5A3Cu;

static bool in_pmem(const uint32_t addr, const uint32_t len) {
  return addr >= kPmemBase && static_cast<uint64_t>(addr - kPmemBase) + len <= kPmemSize;
}

static bool in_fb(const uint32_t addr, const uint32_t len) {
  return addr >= kFbBase && static_cast<uint64_t>(addr - kFbBase) + len <= kFbSize;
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

static uint32_t slave_read_word(const uint32_t addr, bool* mapped_out) {
  const uint32_t aligned = addr & ~3u;
  *mapped_out = true;

  // External SoC CLINT (0x0200_0000 .. 0x0200_FFFF)
  if (aligned >= kClintBase && aligned < kClintBase + kClintSize) {
    ++g_clint.ar_cnt;
    const uint32_t off = aligned - kClintBase;
    switch (off) {
      case 0x0000u:
      case 0xBFF8u:
        return static_cast<uint32_t>(g_clint.mtime & 0xFFFFFFFFull);
      case 0x0004u:
      case 0xBFFCu:
        return static_cast<uint32_t>(g_clint.mtime >> 32);
      case 0x4000u:
        return static_cast<uint32_t>(g_clint.mtimecmp & 0xFFFFFFFFull);
      case 0x4004u:
        return static_cast<uint32_t>(g_clint.mtimecmp >> 32);
      default:
        return 0u;
    }
  }

  // External UART
  if (aligned == kUartData) {
    return 0xFFFFFFFFu;
  }
  if (aligned == kUartStatus) {
    if (!g_slave.rand_delay) return 1u;
    uint32_t x = g_uart_status_lfsr;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    g_uart_status_lfsr = x;
    return (x & 3u) != 0u ? 1u : 0u;
  }

  // External AM Timer
  if (aligned == kTimerLo) {
    return static_cast<uint32_t>((g_cycles / 100u) & 0xFFFFFFFFull);
  }
  if (aligned == kTimerHi) {
    return static_cast<uint32_t>((g_cycles / 100u) >> 32);
  }

  // External AM IOE (KBD / VGA stub for ioe_init in AM benchmarks)
  if (aligned == kKbdAddr || aligned == kVgaSyncAddr) {
    return 0u;
  }
  if (aligned == kVgaCtlAddr) {
    return (kVgaWidth << 16) | kVgaHeight;
  }
  if (in_fb(aligned, 4u)) {
    return 0u;
  }

  // External arbitrary test MMIO (0x4000_0000 .. 0x4000_00FF)
  if (aligned >= kTestMmioBase && aligned < kTestMmioBase + kTestMmioSize) {
    ++g_mmio4000.ar_cnt;
    return g_mmio4000.regs[(aligned - kTestMmioBase) >> 2];
  }

  // PMEM RAM (0x8000_0000 .. 0x87FF_FFFF)
  if (in_pmem(aligned, 4u)) {
    const uint32_t off = aligned - kPmemBase;
    uint32_t val = 0;
    for (uint32_t i = 0; i < 4u; ++i) {
      val |= static_cast<uint32_t>(g_pmem[off + i]) << (8u * i);
    }
    return val;
  }

  // Unmapped address -> AXI4 DECERR (2'b11)
  *mapped_out = false;
  ++g_decerr_r_cnt;
  if (!g_allow_decerr) {
    std::fprintf(stderr, "UNEXPECTED AXI4 DECERR (read addr=0x%08x) at cycle %llu\n",
                 addr, static_cast<unsigned long long>(g_cycles));
    g_unexpected_decerr = true;
  }
  return 0xDEAD0000u;
}

static bool slave_write_word(const uint32_t addr, const uint32_t data, const uint8_t strb) {
  const uint32_t aligned = addr & ~3u;

  // External SoC CLINT
  if (aligned >= kClintBase && aligned < kClintBase + kClintSize) {
    ++g_clint.aw_cnt;
    const uint32_t off = aligned - kClintBase;
    if (off == 0x0000u || off == 0xBFF8u) {
      const uint32_t lo = merge_word(static_cast<uint32_t>(g_clint.mtime), data, strb);
      g_clint.mtime = (g_clint.mtime & 0xFFFFFFFF00000000ull) | lo;
    } else if (off == 0x0004u || off == 0xBFFCu) {
      const uint32_t hi = merge_word(static_cast<uint32_t>(g_clint.mtime >> 32), data, strb);
      g_clint.mtime = (static_cast<uint64_t>(hi) << 32) | (g_clint.mtime & 0xFFFFFFFFull);
    } else if (off == 0x4000u) {
      const uint32_t lo = merge_word(static_cast<uint32_t>(g_clint.mtimecmp), data, strb);
      g_clint.mtimecmp = (g_clint.mtimecmp & 0xFFFFFFFF00000000ull) | lo;
    } else if (off == 0x4004u) {
      const uint32_t hi = merge_word(static_cast<uint32_t>(g_clint.mtimecmp >> 32), data, strb);
      g_clint.mtimecmp = (static_cast<uint64_t>(hi) << 32) | (g_clint.mtimecmp & 0xFFFFFFFFull);
    }
    return true;
  }

  // External UART TX
  if (aligned == kUartData) {
    if (strb & 1u) {
      const char ch = static_cast<char>(data & 0xffu);
      g_uart_buf.push_back(ch);
      if (g_echo_uart) {
        std::fputc(ch, stdout);
        std::fflush(stdout);
      }
    }
    return true;
  }

  // External AM IOE (VGA/KBD sink for ioe_init in AM benchmarks)
  if (aligned == kKbdAddr || aligned == kVgaCtlAddr || aligned == kVgaSyncAddr || in_fb(aligned, 4u)) {
    return true;
  }

  // External arbitrary test MMIO
  if (aligned >= kTestMmioBase && aligned < kTestMmioBase + kTestMmioSize) {
    ++g_mmio4000.aw_cnt;
    const uint32_t idx = (aligned - kTestMmioBase) >> 2;
    g_mmio4000.regs[idx] = merge_word(g_mmio4000.regs[idx], data, strb);
    if (aligned == kSentinelAddr) {
      g_mmio4000.sentinel_hit = true;
      g_mmio4000.sentinel_val = g_mmio4000.regs[idx];
    }
    return true;
  }

  // PMEM RAM
  if (in_pmem(aligned, 4u)) {
    const uint32_t off = aligned - kPmemBase;
    for (uint32_t i = 0; i < 4u; ++i) {
      if ((strb >> i) & 1u) {
        g_pmem[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
      }
    }
    return true;
  }

  // Unmapped address -> AXI4 DECERR (2'b11)
  ++g_decerr_w_cnt;
  if (!g_allow_decerr) {
    std::fprintf(stderr, "UNEXPECTED AXI4 DECERR (write addr=0x%08x data=0x%08x) at cycle %llu\n",
                 addr, data, static_cast<unsigned long long>(g_cycles));
    g_unexpected_decerr = true;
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

static void drive_external_inputs(Vysyx_26070001* const top) {
  const bool irq_now = (g_clint.mtime >= g_clint.mtimecmp);
  top->io_interrupt = irq_now ? 1 : 0;

  top->io_master_arready = (!g_slave.r_active && g_slave.ar_delay == 0u) ? 1 : 0;
  top->io_master_rvalid  = (g_slave.r_active && g_slave.r_delay == 0u) ? 1 : 0;
  top->io_master_rdata   = g_slave.r_data;
  top->io_master_rresp   = g_slave.r_active ? g_slave.r_resp : 0u;
  top->io_master_rlast   = (g_slave.r_active && g_slave.r_beat == g_slave.r_len) ? 1 : 0;
  top->io_master_rid     = g_slave.r_id;

  if (!g_slave.strict_apb_write) {
    top->io_master_awready = (!g_slave.aw_active && !g_slave.b_active && g_slave.aw_delay == 0u) ? 1 : 0;
    top->io_master_wready  = (((g_slave.aw_active) || (!g_slave.aw_active && !g_slave.w0_buffered)) &&
                              !g_slave.b_active && g_slave.w_delay == 0u) ? 1 : 0;
  } else {
    // Coupled mode driven after initial eval() in single_cycle() (AXI4ToAPB semantics)
    top->io_master_awready = 0;
    top->io_master_wready  = 0;
  }
  top->io_master_bvalid  = (g_slave.b_active && g_slave.b_delay == 0u) ? 1 : 0;
  top->io_master_bresp   = g_slave.b_active ? g_slave.b_resp : 0u;
  top->io_master_bid     = g_slave.b_id;
}

static bool is_bus_quiescent(const Vysyx_26070001* const top) {
  return !g_chk.r_burst_active && !g_chk.w_burst_active && !g_chk.b_pending &&
         !g_slave.r_active && !g_slave.aw_active && !g_slave.w0_buffered && !g_slave.b_active &&
         !top->io_master_arvalid && !top->io_master_awvalid && !top->io_master_wvalid;
}

static bool check_axi4_protocol(const Vysyx_26070001* const top) {
  bool ok = true;
  if (g_chk.prev_arvalid && !g_chk.prev_arready) {
    ++g_chk.checks;
    if (!top->io_master_arvalid ||
        top->io_master_araddr != g_chk.prev_araddr ||
        top->io_master_arid != g_chk.prev_arid ||
        top->io_master_arlen != g_chk.prev_arlen ||
        top->io_master_arsize != g_chk.prev_arsize ||
        top->io_master_arburst != g_chk.prev_arburst) {
      std::fprintf(stderr, "AXI4 VIOLATION (AR stability) at cycle %llu\n",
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
      std::fprintf(stderr, "AXI4 VIOLATION (AW stability) at cycle %llu\n",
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
      std::fprintf(stderr, "AXI4 VIOLATION (W stability) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      ok = false;
    }
  }
  // Verify tied-off io_slave_* outputs stay cleanly 0
  if (top->io_slave_awready || top->io_slave_wready || top->io_slave_bvalid ||
      top->io_slave_arready || top->io_slave_rvalid) {
    std::fprintf(stderr, "AXI4 SLAVE TIE-OFF VIOLATION at cycle %llu\n",
                 static_cast<unsigned long long>(g_cycles));
    ++g_chk.violations;
    ok = false;
  }
  return ok;
}

static bool single_cycle(Vysyx_26070001* const top) {
  drive_external_inputs(top);
  top->clock = 0;
  top->eval();

  if (g_slave.strict_apb_write) {
    // Strict ysyxSoC/AXI4ToAPB coupled write handshake:
    // Both awready and wready require awvalid && wvalid simultaneously on beat 0!
    const bool awv0 = (top->io_master_awvalid != 0);
    const bool wv0  = (top->io_master_wvalid != 0);
    if (!g_slave.aw_active && !g_slave.b_active) {
      const bool coupled = awv0 && wv0 && (g_slave.aw_delay == 0u);
      top->io_master_awready = coupled ? 1 : 0;
      top->io_master_wready  = coupled ? 1 : 0;
    } else {
      top->io_master_awready = 0;
      top->io_master_wready  = (g_slave.aw_active && !g_slave.b_active && g_slave.w_delay == 0u) ? 1 : 0;
    }
    top->eval();
    ++g_chk.checks;
    if ((top->io_master_awvalid != 0) != awv0 || (top->io_master_wvalid != 0) != wv0) {
      std::fprintf(stderr, "AXI4 VIOLATION (ready->valid combinational dependency) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
  }

  if (!check_axi4_protocol(top)) return false;

  const bool irq_now = (top->io_interrupt != 0);
  if (irq_now) {
    ++g_clint.irq_cycles;
    if (!g_clint.prev_irq) ++g_clint.irq_rises;
  }
  g_clint.prev_irq = irq_now;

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

  // Rising edge
  top->clock = 1;
  top->eval();
  ++g_cycles;
  ++g_clint.mtime;

  if (!g_slave.r_active && g_slave.ar_delay > 0u) --g_slave.ar_delay;
  if (g_slave.r_active && g_slave.r_delay > 0u) --g_slave.r_delay;
  if (!g_slave.aw_active && !g_slave.b_active && g_slave.aw_delay > 0u) --g_slave.aw_delay;
  if (!g_slave.b_active && g_slave.w_delay > 0u) --g_slave.w_delay;
  if (g_slave.b_active && g_slave.b_delay > 0u) --g_slave.b_delay;

  // AR handshake
  if (arvalid && arready) {
    ++g_chk.ar_handshakes;
    ++g_chk.checks;
    if (g_chk.r_burst_active) {
      std::fprintf(stderr, "AXI4 VIOLATION (overlapping AR while R burst active) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
    if (arlen > 0u) ++g_chk.ar_bursts;
    if (arburst == 3u || (arlen > 0u && arburst != 1u) || arsize > 2u) {
      std::fprintf(stderr, "AXI4 VIOLATION (AR burst=%u len=%u size=%u) at cycle %llu\n",
                   arburst, arlen, arsize, static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
    if (arlen > 0u) {
      const uint32_t beat_bytes = 1u << arsize;
      const uint32_t total_bytes = (static_cast<uint32_t>(arlen) + 1u) << arsize;
      if (arsize != 2u || (araddr & (beat_bytes - 1u)) != 0u ||
          (arlen == 3u && (araddr & 0xFu) != 0u)) {
        std::fprintf(stderr, "AXI4 VIOLATION (AR burst alignment: addr=0x%08x len=%u size=%u)\n",
                     araddr, arlen, arsize);
        ++g_chk.violations;
        return false;
      }
      if ((araddr & 0xFFFu) + total_bytes > 0x1000u) {
        std::fprintf(stderr, "AXI4 VIOLATION (AR 4KB boundary: addr=0x%08x len=%u size=%u)\n",
                     araddr, arlen, arsize);
        ++g_chk.violations;
        return false;
      }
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
    bool r_mapped = false;
    g_slave.r_data = slave_read_word(araddr, &r_mapped);
    g_slave.r_resp = r_mapped ? 0u : 3u;
    g_slave.r_delay = g_slave.next_delay();
  }

  // R handshake
  if (rvalid && rready) {
    ++g_chk.r_handshakes;
    ++g_chk.checks;
    ++g_chk.r_beats_seen;
    const bool expect_last = (g_chk.r_beats_seen == g_chk.r_beats_expected);
    if (!g_chk.r_burst_active || (rlast != expect_last)) {
      std::fprintf(stderr, "AXI4 VIOLATION (RLAST mismatch: seen=%u exp=%u rlast=%d)\n",
                   g_chk.r_beats_seen, g_chk.r_beats_expected, rlast ? 1 : 0);
      ++g_chk.violations;
      return false;
    }
    if (rid != g_chk.r_expected_id) {
      std::fprintf(stderr, "AXI4 VIOLATION (RID mismatch: rid=%u exp=%u)\n",
                   rid, g_chk.r_expected_id);
      ++g_chk.violations;
      return false;
    }
    if (rlast) {
      g_chk.r_burst_active = false;
      g_slave.r_active = false;
      g_slave.ar_delay = g_slave.next_delay();
    } else {
      ++g_slave.r_beat;
      if (g_slave.r_burst == 1u) {
        g_slave.r_addr += (1u << g_slave.r_size);
      }
      bool r_mapped = false;
      g_slave.r_data = slave_read_word(g_slave.r_addr, &r_mapped);
      g_slave.r_resp = r_mapped ? 0u : 3u;
      g_slave.r_delay = g_slave.next_delay();
    }
  }

  // AW handshake
  if (awvalid && awready && wvalid && wready) {
    ++g_chk.coupled_aw_w;
  }
  if (awvalid && awready) {
    ++g_chk.aw_handshakes;
    ++g_chk.checks;
    if (g_chk.w_burst_active || g_chk.b_pending) {
      std::fprintf(stderr, "AXI4 VIOLATION (overlapping AW while W burst active or B pending)\n");
      ++g_chk.violations;
      return false;
    }
    if (awlen > 0u) ++g_chk.aw_bursts;
    if (awburst == 3u || (awlen > 0u && awburst != 1u) || awsize > 2u) {
      std::fprintf(stderr, "AXI4 VIOLATION (AW burst=%u len=%u size=%u)\n",
                   awburst, awlen, awsize);
      ++g_chk.violations;
      return false;
    }
    if (awlen > 0u) {
      const uint32_t beat_bytes = 1u << awsize;
      const uint32_t total_bytes = (static_cast<uint32_t>(awlen) + 1u) << awsize;
      if (awsize != 2u || (awaddr & (beat_bytes - 1u)) != 0u ||
          (awlen == 3u && (awaddr & 0xFu) != 0u)) {
        std::fprintf(stderr, "AXI4 VIOLATION (AW burst alignment: addr=0x%08x len=%u size=%u)\n",
                     awaddr, awlen, awsize);
        ++g_chk.violations;
        return false;
      }
      if ((awaddr & 0xFFFu) + total_bytes > 0x1000u) {
        std::fprintf(stderr, "AXI4 VIOLATION (AW 4KB boundary: addr=0x%08x len=%u size=%u)\n",
                     awaddr, awlen, awsize);
        ++g_chk.violations;
        return false;
      }
    }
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

    if (g_slave.w0_buffered) {
      g_slave.w0_buffered = false;
      ++g_chk.w_beats_seen;
      ++g_chk.checks;
      if (!check_wstrb_legal(g_chk.w_cur_addr, g_chk.w_size, g_slave.w0_strb) ||
          (g_chk.w_len > 0u && g_slave.w0_strb != 0xFu)) {
        std::fprintf(stderr, "AXI4 VIOLATION (illegal WSTRB=0x%x for addr=0x%08x size=%u len=%u)\n",
                     g_slave.w0_strb, g_chk.w_cur_addr, g_chk.w_size, g_chk.w_len);
        ++g_chk.violations;
        return false;
      }
      const bool expect_last = (g_chk.w_beats_seen == g_chk.w_beats_expected);
      if (g_slave.w0_last != expect_last) {
        std::fprintf(stderr, "AXI4 VIOLATION (WLAST mismatch on buffered beat)\n");
        ++g_chk.violations;
        return false;
      }
      if (!slave_write_word(g_slave.aw_addr, g_slave.w0_data, g_slave.w0_strb)) {
        g_slave.aw_bresp = 3u;
      }
      if (g_slave.w0_last) {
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
      }
    }
  }

  // W handshake
  if (wvalid && wready) {
    ++g_chk.w_handshakes;
    if (g_slave.aw_active) {
      ++g_chk.w_beats_seen;
      ++g_chk.checks;
      if (!check_wstrb_legal(g_chk.w_cur_addr, g_chk.w_size, wstrb) ||
          (g_chk.w_len > 0u && wstrb != 0xFu)) {
        std::fprintf(stderr, "AXI4 VIOLATION (illegal WSTRB=0x%x for addr=0x%08x size=%u len=%u)\n",
                     wstrb, g_chk.w_cur_addr, g_chk.w_size, g_chk.w_len);
        ++g_chk.violations;
        return false;
      }
      const bool expect_last = (g_chk.w_beats_seen == g_chk.w_beats_expected);
      if (!g_chk.w_burst_active || (wlast != expect_last)) {
        std::fprintf(stderr, "AXI4 VIOLATION (WLAST mismatch: seen=%u exp=%u wlast=%d)\n",
                     g_chk.w_beats_seen, g_chk.w_beats_expected, wlast ? 1 : 0);
        ++g_chk.violations;
        return false;
      }
      if (!slave_write_word(g_slave.aw_addr, wdata, wstrb)) {
        g_slave.aw_bresp = 3u;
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
    } else {
      g_slave.w0_buffered = true;
      g_slave.w0_data = wdata;
      g_slave.w0_strb = wstrb;
      g_slave.w0_last = wlast;
    }
  }

  // B handshake
  if (bvalid && bready) {
    ++g_chk.b_handshakes;
    ++g_chk.checks;
    if (!g_chk.b_pending || bid != g_chk.b_expected_id) {
      std::fprintf(stderr, "AXI4 VIOLATION (BID mismatch: bid=%u exp=%u pending=%d)\n",
                   bid, g_chk.b_expected_id, g_chk.b_pending ? 1 : 0);
      ++g_chk.violations;
      return false;
    }
    g_chk.b_pending = false;
    g_slave.b_active = false;
    g_slave.aw_delay = g_slave.next_delay();
    g_slave.w_delay = g_slave.next_delay();
  }

  return !g_unexpected_decerr;
}

static bool verify_microbench_uart(const std::string& out) {
  static const char* kSubs[10] = {
    "[qsort]", "[queen]", "[bf]", "[fib]", "[sieve]",
    "[15pz]", "[dinic]", "[lzip]", "[ssort]", "[md5]"
  };
  bool ok = true;
  for (const char* tag : kSubs) {
    const size_t pos = out.find(tag);
    if (pos == std::string::npos) {
      std::fprintf(stderr, "MICROBENCH CHECK FAIL: missing sub-benchmark %s\n", tag);
      ok = false;
      continue;
    }
    const size_t eol = out.find('\n', pos);
    const std::string line = (eol == std::string::npos) ? out.substr(pos) : out.substr(pos, eol - pos);
    if (line.find("Passed.") == std::string::npos) {
      std::fprintf(stderr, "MICROBENCH CHECK FAIL: %s did not print Passed.: '%s'\n", tag, line.c_str());
      ok = false;
    }
  }
  if (out.find("MicroBench PASS") == std::string::npos) {
    std::fprintf(stderr, "MICROBENCH CHECK FAIL: missing 'MicroBench PASS'\n");
    ok = false;
  }
  if (out.find("MicroBench FAIL") != std::string::npos || out.find("Failed.") != std::string::npos) {
    std::fprintf(stderr, "MICROBENCH CHECK FAIL: failure marker found in UART output\n");
    ok = false;
  }
  return ok;
}

int main(int argc, char** argv) {
  const char* img_path = nullptr;
  uint64_t max_cycles = kDefaultMaxCyc;
  bool open_addr_check = false;
  bool microbench_check = false;

  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--rand-delay") == 0) {
      g_slave.rand_delay = true;
    } else if (std::strcmp(argv[i], "--strict-apb-write") == 0) {
      g_slave.strict_apb_write = true;
    } else if (std::strcmp(argv[i], "--echo-uart") == 0) {
      g_echo_uart = true;
    } else if (std::strcmp(argv[i], "--open-addr-check") == 0) {
      open_addr_check = true;
      g_allow_decerr = true;
      g_echo_uart = true;
    } else if (std::strcmp(argv[i], "--microbench-check") == 0) {
      microbench_check = true;
      g_echo_uart = true;
    } else if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-cycles=", 13) == 0) {
      max_cycles = std::strtoull(argv[i] + 13, nullptr, 0);
    } else if (argv[i][0] != '-') {
      img_path = argv[i];
    }
  }

  if (img_path == nullptr) {
    std::fprintf(stderr, "Usage: %s <image.bin> [--rand-delay] [--strict-apb-write] [--echo-uart] [--open-addr-check] [--microbench-check] [--max-cycles N]\n", argv[0]);
    return 2;
  }

  g_pmem.assign(kPmemSize, 0u);
  if (!load_image(img_path)) return 2;

  VerilatedContext* const ctx = new VerilatedContext;
  ctx->commandArgs(argc, argv);
  Vysyx_26070001* const top = new Vysyx_26070001{ctx};

  // Tie off AXI4 Slave inputs (unused)
  top->io_slave_awvalid = 0; top->io_slave_awaddr = 0; top->io_slave_awid = 0;
  top->io_slave_awlen = 0; top->io_slave_awsize = 0; top->io_slave_awburst = 0;
  top->io_slave_wvalid = 0; top->io_slave_wdata = 0; top->io_slave_wstrb = 0; top->io_slave_wlast = 0;
  top->io_slave_bready = 0;
  top->io_slave_arvalid = 0; top->io_slave_araddr = 0; top->io_slave_arid = 0;
  top->io_slave_arlen = 0; top->io_slave_arsize = 0; top->io_slave_arburst = 0;
  top->io_slave_rready = 0;

  drive_external_inputs(top);
  top->clock = 0;
  top->reset = 1;
  top->eval();
  for (int i = 0; i < 16; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;

  bool halted = false;
  bool axi_failed = false;
  uint32_t exit_a0 = 0;
  uint32_t halt_pc = 0;

  for (uint64_t i = 0; i < max_cycles; ++i) {
    if (!single_cycle(top)) {
      axi_failed = true;
      break;
    }
    if (top->rootp->ysyx_26070001__DOT__u_pipe_top__DOT__u_core__DOT__halted_r) {
      halted = true;
      // Verilog gpr [1:15] maps x10 (a0) to C++ index 9
      exit_a0 = static_cast<uint32_t>(top->rootp->ysyx_26070001__DOT__u_pipe_top__DOT__u_core__DOT__gpr[9]);
      halt_pc = static_cast<uint32_t>(top->rootp->ysyx_26070001__DOT__u_pipe_top__DOT__u_core__DOT__pc_r);
      break;
    }
  }

  // Drain any in-flight non-blocking write buffer / burst and verify bus quiescence
  if (halted && !axi_failed) {
    for (uint32_t d = 0; d < 256u && !is_bus_quiescent(top); ++d) {
      if (!single_cycle(top)) {
        axi_failed = true;
        break;
      }
    }
    ++g_chk.checks;
    if (!axi_failed && !is_bus_quiescent(top)) {
      std::fprintf(stderr, "AXI4 VIOLATION (bus not quiescent after halt) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      axi_failed = true;
    }
  }

  bool ok = halted && !axi_failed && (exit_a0 == 0u) && (g_chk.violations == 0u);

  if (g_slave.strict_apb_write) {
    if (g_chk.aw_handshakes == 0u || g_chk.coupled_aw_w != g_chk.aw_handshakes) {
      std::fprintf(stderr, "STRICT_APB_WRITE FAIL: coupled_aw_w=%llu aw_handshakes=%llu\n",
                   static_cast<unsigned long long>(g_chk.coupled_aw_w),
                   static_cast<unsigned long long>(g_chk.aw_handshakes));
      ok = false;
    }
  }

  if (open_addr_check) {
    const bool clint_ok = (g_clint.ar_cnt > 0u) && (g_clint.aw_cnt > 0u);
    const bool irq_ok = (g_clint.irq_rises >= 1u) && (g_clint.irq_cycles > 0u) && (top->io_interrupt == 0);
    const bool mmio_ok = (g_mmio4000.ar_cnt > 0u) && (g_mmio4000.aw_cnt > 0u) &&
                         g_mmio4000.sentinel_hit && (g_mmio4000.sentinel_val == kPassMagic);
    const bool decerr_ok = (g_decerr_r_cnt > 0u) && (g_decerr_w_cnt > 0u);
    const bool uart_ok = (g_uart_buf.find("OPEN_ADDR_PASS") != std::string::npos);

    if (!clint_ok || !irq_ok || !mmio_ok || !decerr_ok || !uart_ok) {
      std::fprintf(stderr,
                   "OPEN_ADDR_CHECK FAIL: clint_ok=%d(ar=%llu,aw=%llu) irq_ok=%d(rises=%llu,cyc=%llu,end=%d) mmio_ok=%d(ar=%llu,aw=%llu,sent=0x%08x) decerr_ok=%d(r=%llu,w=%llu) uart_ok=%d\n",
                   clint_ok, (unsigned long long)g_clint.ar_cnt, (unsigned long long)g_clint.aw_cnt,
                   irq_ok, (unsigned long long)g_clint.irq_rises, (unsigned long long)g_clint.irq_cycles, (int)top->io_interrupt,
                   mmio_ok, (unsigned long long)g_mmio4000.ar_cnt, (unsigned long long)g_mmio4000.aw_cnt, g_mmio4000.sentinel_val,
                   decerr_ok, (unsigned long long)g_decerr_r_cnt, (unsigned long long)g_decerr_w_cnt,
                   uart_ok);
      ok = false;
    } else {
      std::printf("[OPEN_ADDR] PASS: ext_clint(AR=%llu AW=%llu) ext_irq(rises=%llu cyc=%llu cleared=1) mmio_0x40000000(AR=%llu AW=%llu sentinel=0x%08x) unmapped_0x50000000_DECERR(R=%llu W=%llu)\n",
                  (unsigned long long)g_clint.ar_cnt, (unsigned long long)g_clint.aw_cnt,
                  (unsigned long long)g_clint.irq_rises, (unsigned long long)g_clint.irq_cycles,
                  (unsigned long long)g_mmio4000.ar_cnt, (unsigned long long)g_mmio4000.aw_cnt,
                  g_mmio4000.sentinel_val,
                  (unsigned long long)g_decerr_r_cnt, (unsigned long long)g_decerr_w_cnt);
    }
  }

  if (microbench_check) {
    if (!verify_microbench_uart(g_uart_buf)) {
      ok = false;
    } else {
      std::printf("[MICROBENCH] PASS: all 10/10 sub-benchmarks Passed + 'MicroBench PASS' verified over external UART\n");
    }
  }

  if (ok) {
    std::printf("TAPEOUT SIM PASS: pc=0x%08x a0=0 cycles=%llu axi_checks=%llu violations=%llu (AR=%llu R=%llu AW=%llu W=%llu B=%llu ar_bursts=%llu aw_bursts=%llu coupled_aw_w=%llu)\n",
                halt_pc,
                (unsigned long long)g_cycles,
                (unsigned long long)g_chk.checks,
                (unsigned long long)g_chk.violations,
                (unsigned long long)g_chk.ar_handshakes,
                (unsigned long long)g_chk.r_handshakes,
                (unsigned long long)g_chk.aw_handshakes,
                (unsigned long long)g_chk.w_handshakes,
                (unsigned long long)g_chk.b_handshakes,
                (unsigned long long)g_chk.ar_bursts,
                (unsigned long long)g_chk.aw_bursts,
                (unsigned long long)g_chk.coupled_aw_w);
  } else {
    std::fprintf(stderr, "TAPEOUT SIM FAIL: halted=%d pc=0x%08x a0=0x%08x cycles=%llu axi_failed=%d violations=%llu decerr(r=%llu w=%llu)\n",
                 halted ? 1 : 0, halt_pc, exit_a0,
                 (unsigned long long)g_cycles,
                 axi_failed ? 1 : 0,
                 (unsigned long long)g_chk.violations,
                 (unsigned long long)g_decerr_r_cnt,
                 (unsigned long long)g_decerr_w_cnt);
  }

  top->final();
  delete top;
  delete ctx;
  return ok ? 0 : 1;
}
