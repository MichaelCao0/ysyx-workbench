#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <random>
#include <deque>
#include <string>
#include <vector>

#include "verilated.h"
#include "Vrv32e_pipe_top.h"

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
  void (*raise_intr_fn)(uint32_t no) = nullptr;
  void (*init_fn)(int port) = nullptr;
  bool enabled = false;
};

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

  // Active burst trackers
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
};

struct Axi4BurstSlave {
  bool rand_delay = false;
  uint32_t lfsr = 0xACE1u;

  uint32_t ar_delay = 0;
  uint32_t r_delay = 0;
  uint32_t aw_delay = 0;
  uint32_t w_delay = 0;
  uint32_t b_delay = 0;

  // Read burst state
  bool r_active = false;
  uint32_t r_addr = 0;
  uint32_t r_data = 0;
  uint8_t r_resp = 0;
  uint8_t r_id = 0;
  uint8_t r_len = 0;
  uint8_t r_size = 0;
  uint8_t r_burst = 0;
  uint8_t r_beat = 0;

  // Write burst state
  bool aw_active = false;
  uint32_t aw_addr = 0;
  uint8_t aw_id = 0;
  uint8_t aw_len = 0;
  uint8_t aw_size = 0;
  uint8_t aw_burst = 0;
  uint8_t aw_bresp = 0;
  uint8_t w_beat = 0;

  // Single-beat W pre-buffer (in case W fires before AW)
  bool w0_buffered = false;
  uint32_t w0_data = 0;
  uint8_t w0_strb = 0;
  bool w0_last = false;

  bool b_active = false;
  uint8_t b_id = 0;
  uint8_t b_resp = 0;

  uint32_t next_delay() {
    if (!rand_delay) return 0u;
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
static bool g_print_perf = false;
static std::mt19937 g_rng(0x12345678u);
static uint64_t g_status_cycle = ~0ull;
static uint32_t g_status_value = 0;
static IRingEntry g_iring[kIRingSize] = {};
static size_t g_iring_idx = 0;
static DiffTestApi g_diff;
static Axi4BurstChecker g_chk;
static Axi4BurstSlave g_slave;

struct ScheduledKey {
  bool by_frame = false;
  uint64_t trigger = 0;
  uint32_t event = 0;
  bool fired = false;
};

static std::vector<ScheduledKey> g_sched_keys;
static std::deque<uint32_t> g_kbd_queue;
static std::deque<uint8_t> g_uart_rx_queue;
static std::string g_dump_fb_path;
static uint64_t g_max_fb_syncs = 0;

static uint32_t parse_am_keycode(const std::string& name) {
  if (name == "ESC" || name == "ESCAPE") return 1u;
  if (name == "Q") return 29u;
  if (name == "W") return 30u;
  if (name == "A") return 43u;
  if (name == "S") return 44u;
  if (name == "D") return 45u;
  if (name == "U") return 35u;
  if (name == "I") return 36u;
  if (name == "J") return 49u;
  if (name == "K") return 50u;
  if (name == "RETURN" || name == "ENTER") return 54u;
  if (name == "SPACE") return 70u;
  if (name == "UP") return 73u;
  if (name == "DOWN") return 74u;
  if (name == "LEFT") return 75u;
  if (name == "RIGHT") return 76u;
  return static_cast<uint32_t>(std::strtoul(name.c_str(), nullptr, 0));
}

static void parse_keys_arg(const char* const spec) {
  std::string s(spec);
  size_t pos = 0;
  while (pos < s.size()) {
    size_t comma = s.find(',', pos);
    std::string tok = (comma == std::string::npos) ? s.substr(pos) : s.substr(pos, comma - pos);
    pos = (comma == std::string::npos) ? s.size() : comma + 1;
    size_t colon = tok.find(':');
    if (colon == std::string::npos || colon + 1 >= tok.size()) continue;
    std::string trig = tok.substr(0, colon);
    std::string ev = tok.substr(colon + 1);
    ScheduledKey sk{};
    if (!trig.empty() && (trig[0] == 'f' || trig[0] == 'F')) {
      sk.by_frame = true;
      sk.trigger = std::strtoull(trig.c_str() + 1, nullptr, 0);
    } else {
      sk.by_frame = false;
      sk.trigger = std::strtoull(trig.c_str(), nullptr, 0);
    }
    bool keydown = true;
    size_t kstart = 0;
    if (ev[0] == '+') { keydown = true; kstart = 1; }
    else if (ev[0] == '-') { keydown = false; kstart = 1; }
    uint32_t kc = parse_am_keycode(ev.substr(kstart));
    if (kc != 0u) {
      sk.event = (keydown ? 0x8000u : 0u) | (kc & 0x7fffu);
      g_sched_keys.push_back(sk);
    }
  }
}

static void parse_uart_rx_arg(const char* const spec) {
  for (size_t i = 0; spec[i] != '\0'; ++i) {
    if (spec[i] == '\\' && spec[i + 1] != '\0') {
      ++i;
      if (spec[i] == 'n') g_uart_rx_queue.push_back('\n');
      else if (spec[i] == 'r') g_uart_rx_queue.push_back('\r');
      else if (spec[i] == 't') g_uart_rx_queue.push_back('\t');
      else if (spec[i] == '\\') g_uart_rx_queue.push_back('\\');
      else g_uart_rx_queue.push_back(static_cast<uint8_t>(spec[i]));
    } else {
      g_uart_rx_queue.push_back(static_cast<uint8_t>(spec[i]));
    }
  }
}

static void pump_scheduled_keys() {
  for (auto& sk : g_sched_keys) {
    if (sk.fired) continue;
    if ((sk.by_frame && g_fb_syncs >= sk.trigger) || (!sk.by_frame && g_cycles >= sk.trigger)) {
      g_kbd_queue.push_back(sk.event);
      sk.fired = true;
    }
  }
}

static void dump_fb_ppm(const std::string& path) {
  std::FILE* const fp = std::fopen(path.c_str(), "wb");
  if (fp == nullptr) {
    std::fprintf(stderr, "cannot open dump-fb output: %s\n", path.c_str());
    return;
  }
  std::fprintf(fp, "P6\n%u %u\n255\n", kVgaWidth, kVgaHeight);
  for (uint32_t p = 0; p < kVgaWidth * kVgaHeight; ++p) {
    const uint8_t b = g_fb[p * 4u + 0u];
    const uint8_t g = g_fb[p * 4u + 1u];
    const uint8_t r = g_fb[p * 4u + 2u];
    const uint8_t rgb[3] = {r, g, b};
    std::fwrite(rgb, 1, 3, fp);
  }
  std::fclose(fp);
}

static bool in_pmem(const uint32_t addr, const uint32_t len) {
  return addr >= kPmemBase && static_cast<uint64_t>(addr - kPmemBase) + len <= kPmemSize;
}

static bool in_fb(const uint32_t addr, const uint32_t len) {
  return addr >= kFbBase && static_cast<uint64_t>(addr - kFbBase) + len <= kFbSize;
}

static bool is_whitelisted_mmio_addr(const uint32_t addr) {
  if (addr >= 0x02000000u && addr <= 0x0200ffffu) return true; // CLINT
  if (addr >= 0x10000000u && addr <= 0x10000fffu) return true; // UART
  if (addr >= 0x20000000u && addr <= 0x20000fffu) return true; // Timer/RTC
  if (addr >= 0xa0000000u && addr <= 0xa000ffffu) return true; // AM devices
  if (addr >= 0xa1000000u && addr <= 0xa1ffffffu) return true; // VGA FB
  return false;
}

static bool decode_mem_access_addr(const uint32_t inst, const Riscv32eState& prev_state, uint32_t* addr_out) {
  const uint32_t opcode = inst & 0x7fu;
  const uint32_t rs1 = (inst >> 15) & 0x1fu;
  if (rs1 >= 16u) return false;
  if (opcode == 0x03u) { // LOAD (I-type)
    uint32_t imm = (inst >> 20) & 0xfffu;
    if (imm & 0x800u) imm |= 0xfffff000u;
    *addr_out = prev_state.gpr[rs1] + imm;
    return true;
  }
  if (opcode == 0x23u) { // STORE (S-type)
    uint32_t imm = ((inst >> 20) & 0xfe0u) | ((inst >> 7) & 0x1fu);
    if (imm & 0x800u) imm |= 0xfffff000u;
    *addr_out = prev_state.gpr[rs1] + imm;
    return true;
  }
  return false;
}

static uint32_t slave_read_word(const uint32_t addr, bool* mapped_out) {
  const uint32_t aligned = addr & ~3u;
  *mapped_out = true;
  if (aligned == kUartData) {
    if (!g_uart_rx_queue.empty()) {
      const uint32_t ch = g_uart_rx_queue.front();
      g_uart_rx_queue.pop_front();
      return ch;
    }
    return 0xffffffffu;
  }
  if (aligned == kUartStatus) {
    if (g_status_cycle != g_cycles) {
      g_status_cycle = g_cycles;
      g_status_value = (g_rng() & 7u) == 0u ? 1u : 0u;
    }
    return g_status_value;
  }
  if (aligned == kTimerLo) {
    return static_cast<uint32_t>(g_cycles / 100u);
  }
  if (aligned == kTimerHi) {
    return static_cast<uint32_t>((g_cycles / 100u) >> 32);
  }
  if (aligned == kKbdAddr) {
    pump_scheduled_keys();
    if (!g_kbd_queue.empty()) {
      const uint32_t ev = g_kbd_queue.front();
      g_kbd_queue.pop_front();
      return ev;
    }
    return 0u;
  }
  if (aligned == kVgaCtlAddr) {
    return (kVgaWidth << 16) | kVgaHeight;
  }
  if (aligned == kVgaSyncAddr) {
    return 0u;
  }
  if (in_fb(aligned, 4u)) {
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
  *mapped_out = false;
  std::fprintf(stderr, "AXI4 DECERR (unmapped read addr=0x%08x) at cycle %llu\n",
               addr, static_cast<unsigned long long>(g_cycles));
  return 0u;
}

static bool slave_write_word(const uint32_t addr, const uint32_t data, const uint8_t strb) {
  const uint32_t aligned = addr & ~3u;
  if (aligned == kUartData) {
    if (strb & 1u) {
      std::fputc(static_cast<int>(data & 0xffu), stderr);
    }
    return true;
  }
  if (aligned == kVgaSyncAddr) {
    uint32_t mask = 0u;
    for (uint32_t i = 0; i < 4u; ++i) {
      if ((strb >> i) & 1u) mask |= (0xffu << (8u * i));
    }
    if ((data & mask) != 0u) ++g_fb_syncs;
    return true;
  }
  if (aligned == kVgaCtlAddr || aligned == kKbdAddr) {
    return true;
  }
  if (in_fb(aligned, 4u)) {
    const uint32_t off = aligned - kFbBase;
    for (uint32_t i = 0; i < 4u; ++i) {
      if ((strb >> i) & 1u) {
        g_fb[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
      }
    }
    return true;
  }
  if (in_pmem(aligned, 4u)) {
    const uint32_t off = aligned - kPmemBase;
    for (uint32_t i = 0; i < 4u; ++i) {
      if ((strb >> i) & 1u) {
        pmem[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
      }
    }
    return true;
  }
  std::fprintf(stderr, "AXI4 DECERR (unmapped write addr=0x%08x) at cycle %llu\n",
               addr, static_cast<unsigned long long>(g_cycles));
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

static bool is_nondet_csr_inst(const uint32_t inst) {
  const uint32_t opcode = inst & 0x7fu;
  const uint32_t funct3 = (inst >> 12) & 0x7u;
  const uint32_t csr = (inst >> 20) & 0xfffu;
  return opcode == 0x73u && funct3 != 0u && funct3 != 4u &&
         (csr == 0xb00u || csr == 0xb80u || csr == 0xb02u || csr == 0xb82u || csr == 0x344u);
}

static bool init_difftest(const char* const so_path) {
  g_diff.handle = dlopen(so_path, RTLD_LAZY);
  if (g_diff.handle == nullptr) {
    std::fprintf(stderr, "dlopen(%s) failed: %s\n", so_path, dlerror());
    return false;
  }
  g_diff.memcpy_fn     = reinterpret_cast<decltype(g_diff.memcpy_fn)>(dlsym(g_diff.handle, "difftest_memcpy"));
  g_diff.regcpy_fn     = reinterpret_cast<decltype(g_diff.regcpy_fn)>(dlsym(g_diff.handle, "difftest_regcpy"));
  g_diff.exec_fn       = reinterpret_cast<decltype(g_diff.exec_fn)>(dlsym(g_diff.handle, "difftest_exec"));
  g_diff.raise_intr_fn = reinterpret_cast<decltype(g_diff.raise_intr_fn)>(dlsym(g_diff.handle, "difftest_raise_intr"));
  g_diff.init_fn       = reinterpret_cast<decltype(g_diff.init_fn)>(dlsym(g_diff.handle, "difftest_init"));
  if (!g_diff.memcpy_fn || !g_diff.regcpy_fn || !g_diff.exec_fn || !g_diff.raise_intr_fn || !g_diff.init_fn) {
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

static Riscv32eState capture_dut_state(const Vrv32e_pipe_top* const top) {
  Riscv32eState s{};
  for (int r = 0; r < 16; ++r) {
    s.gpr[r] = static_cast<uint32_t>(top->dbg_gprs[r]);
  }
  s.pc = static_cast<uint32_t>(top->dbg_next_pc);
  return s;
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

static void drive_slave_outputs(Vrv32e_pipe_top* const top) {
  top->io_master_arready = (!g_slave.r_active && g_slave.ar_delay == 0u) ? 1 : 0;
  top->io_master_rvalid  = (g_slave.r_active && g_slave.r_delay == 0u) ? 1 : 0;
  top->io_master_rdata   = g_slave.r_data;
  top->io_master_rresp   = g_slave.r_active ? g_slave.r_resp : 0u;
  top->io_master_rlast   = (g_slave.r_active && g_slave.r_beat == g_slave.r_len) ? 1 : 0;
  top->io_master_rid     = g_slave.r_id;

  top->io_master_awready = (!g_slave.aw_active && !g_slave.b_active && g_slave.aw_delay == 0u) ? 1 : 0;
  top->io_master_wready  = (((g_slave.aw_active) || (!g_slave.aw_active && !g_slave.w0_buffered)) &&
                            !g_slave.b_active && g_slave.w_delay == 0u) ? 1 : 0;
  top->io_master_bvalid  = (g_slave.b_active && g_slave.b_delay == 0u) ? 1 : 0;
  top->io_master_bresp   = g_slave.b_active ? g_slave.b_resp : 0u;
  top->io_master_bid     = g_slave.b_id;
}

static bool is_bus_quiescent(const Vrv32e_pipe_top* const top) {
  return !g_chk.r_burst_active && !g_chk.w_burst_active && !g_chk.b_pending &&
         !g_slave.r_active && !g_slave.aw_active && !g_slave.w0_buffered && !g_slave.b_active &&
         !top->io_master_arvalid && !top->io_master_awvalid && !top->io_master_wvalid;
}

static bool check_axi4_protocol(const Vrv32e_pipe_top* const top) {
  bool ok = true;
  if (g_chk.prev_arvalid && !g_chk.prev_arready) {
    ++g_chk.checks;
    if (!top->io_master_arvalid ||
        top->io_master_araddr != g_chk.prev_araddr ||
        top->io_master_arid != g_chk.prev_arid ||
        top->io_master_arlen != g_chk.prev_arlen ||
        top->io_master_arsize != g_chk.prev_arsize ||
        top->io_master_arburst != g_chk.prev_arburst) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (AR stability) at cycle %llu\n",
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
      std::fprintf(stderr, "AXI4 BURST VIOLATION (AW stability) at cycle %llu\n",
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
      std::fprintf(stderr, "AXI4 BURST VIOLATION (W stability) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      ok = false;
    }
  }
  if (top->dbg_axi_err) {
    std::fprintf(stderr, "AXI4 BURST VIOLATION (non-OKAY RRESP/BRESP) at cycle %llu\n",
                 static_cast<unsigned long long>(g_cycles));
    ++g_chk.violations;
    ok = false;
  }
  return ok;
}

static bool single_cycle(Vrv32e_pipe_top* const top) {
  drive_slave_outputs(top);
  top->clock = 0;
  top->eval();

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

  // Save previous valid/ready for next cycle stability check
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

  // Decrement delay timers when idle/waiting
  if (!g_slave.r_active && g_slave.ar_delay > 0u) --g_slave.ar_delay;
  if (g_slave.r_active && g_slave.r_delay > 0u) --g_slave.r_delay;
  if (!g_slave.aw_active && !g_slave.b_active && g_slave.aw_delay > 0u) --g_slave.aw_delay;
  if (!g_slave.b_active && g_slave.w_delay > 0u) --g_slave.w_delay;
  if (g_slave.b_active && g_slave.b_delay > 0u) --g_slave.b_delay;

  // Process AR handshake
  if (arvalid && arready) {
    ++g_chk.ar_handshakes;
    ++g_chk.checks;
    if (g_chk.r_burst_active) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (overlapping AR while R burst active) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
    if (arlen > 0u) ++g_chk.ar_bursts;
    if (arburst == 3u || (arlen > 0u && arburst != 1u) || arsize > 2u) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (AR burst=%u len=%u size=%u) at cycle %llu\n",
                   arburst, arlen, arsize, static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
    if (arlen > 0u) {
      const uint32_t beat_bytes = 1u << arsize;
      const uint32_t total_bytes = (static_cast<uint32_t>(arlen) + 1u) << arsize;
      if (arsize != 2u || (araddr & (beat_bytes - 1u)) != 0u ||
          (arlen == 3u && (araddr & 0xFu) != 0u)) {
        std::fprintf(stderr, "AXI4 BURST VIOLATION (AR burst alignment/size: addr=0x%08x len=%u size=%u) at cycle %llu\n",
                     araddr, arlen, arsize, static_cast<unsigned long long>(g_cycles));
        ++g_chk.violations;
        return false;
      }
      if ((araddr & 0xFFFu) + total_bytes > 0x1000u) {
        std::fprintf(stderr, "AXI4 BURST VIOLATION (AR 4KB boundary crossing: addr=0x%08x len=%u size=%u) at cycle %llu\n",
                     araddr, arlen, arsize, static_cast<unsigned long long>(g_cycles));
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

  // Process R handshake
  if (rvalid && rready) {
    ++g_chk.r_handshakes;
    ++g_chk.checks;
    ++g_chk.r_beats_seen;
    const bool expect_last = (g_chk.r_beats_seen == g_chk.r_beats_expected);
    if (!g_chk.r_burst_active || (rlast != expect_last)) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (RLAST mismatch: seen=%u exp=%u rlast=%d) at cycle %llu\n",
                   g_chk.r_beats_seen, g_chk.r_beats_expected, rlast ? 1 : 0,
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
    if (rid != g_chk.r_expected_id) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (RID mismatch: rid=%u exp=%u) at cycle %llu\n",
                   rid, g_chk.r_expected_id, static_cast<unsigned long long>(g_cycles));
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

  // Process AW handshake
  if (awvalid && awready) {
    ++g_chk.aw_handshakes;
    ++g_chk.checks;
    if (g_chk.w_burst_active || g_chk.b_pending) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (overlapping AW while W burst active or B pending) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
    if (awlen > 0u) ++g_chk.aw_bursts;
    if (awburst == 3u || (awlen > 0u && awburst != 1u) || awsize > 2u) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (AW burst=%u len=%u size=%u) at cycle %llu\n",
                   awburst, awlen, awsize, static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      return false;
    }
    if (awlen > 0u) {
      const uint32_t beat_bytes = 1u << awsize;
      const uint32_t total_bytes = (static_cast<uint32_t>(awlen) + 1u) << awsize;
      if (awsize != 2u || (awaddr & (beat_bytes - 1u)) != 0u ||
          (awlen == 3u && (awaddr & 0xFu) != 0u)) {
        std::fprintf(stderr, "AXI4 BURST VIOLATION (AW burst alignment/size: addr=0x%08x len=%u size=%u) at cycle %llu\n",
                     awaddr, awlen, awsize, static_cast<unsigned long long>(g_cycles));
        ++g_chk.violations;
        return false;
      }
      if ((awaddr & 0xFFFu) + total_bytes > 0x1000u) {
        std::fprintf(stderr, "AXI4 BURST VIOLATION (AW 4KB boundary crossing: addr=0x%08x len=%u size=%u) at cycle %llu\n",
                     awaddr, awlen, awsize, static_cast<unsigned long long>(g_cycles));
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
        std::fprintf(stderr, "AXI4 BURST VIOLATION (illegal WSTRB=0x%x for addr=0x%08x size=%u len=%u)\n",
                     g_slave.w0_strb, g_chk.w_cur_addr, g_chk.w_size, g_chk.w_len);
        ++g_chk.violations;
        return false;
      }
      const bool expect_last = (g_chk.w_beats_seen == g_chk.w_beats_expected);
      if (g_slave.w0_last != expect_last) {
        std::fprintf(stderr, "AXI4 BURST VIOLATION (WLAST mismatch on buffered beat)\n");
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

  // Process W handshake
  if (wvalid && wready) {
    ++g_chk.w_handshakes;
    if (g_slave.aw_active) {
      ++g_chk.w_beats_seen;
      ++g_chk.checks;
      if (!check_wstrb_legal(g_chk.w_cur_addr, g_chk.w_size, wstrb) ||
          (g_chk.w_len > 0u && wstrb != 0xFu)) {
        std::fprintf(stderr, "AXI4 BURST VIOLATION (illegal WSTRB=0x%x for addr=0x%08x size=%u len=%u) at cycle %llu\n",
                     wstrb, g_chk.w_cur_addr, g_chk.w_size, g_chk.w_len, static_cast<unsigned long long>(g_cycles));
        ++g_chk.violations;
        return false;
      }
      const bool expect_last = (g_chk.w_beats_seen == g_chk.w_beats_expected);
      if (!g_chk.w_burst_active || (wlast != expect_last)) {
        std::fprintf(stderr, "AXI4 BURST VIOLATION (WLAST mismatch: seen=%u exp=%u wlast=%d) at cycle %llu\n",
                     g_chk.w_beats_seen, g_chk.w_beats_expected, wlast ? 1 : 0,
                     static_cast<unsigned long long>(g_cycles));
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

  // Process B handshake
  if (bvalid && bready) {
    ++g_chk.b_handshakes;
    ++g_chk.checks;
    if (!g_chk.b_pending || bid != g_chk.b_expected_id) {
      std::fprintf(stderr, "AXI4 BURST VIOLATION (BID mismatch: bid=%u exp=%u pending=%d) at cycle %llu\n",
                   bid, g_chk.b_expected_id, g_chk.b_pending ? 1 : 0,
                   static_cast<unsigned long long>(g_cycles));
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
  const char* diff_so = nullptr;
  uint64_t max_cycles = kDefaultMaxCycles;

  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--diff") == 0 && i + 1 < argc) {
      diff_so = argv[++i];
    } else if (std::strncmp(argv[i], "--diff=", 7) == 0) {
      diff_so = argv[i] + 7;
    } else if (std::strcmp(argv[i], "--rand-delay") == 0) {
      g_slave.rand_delay = true;
    } else if (std::strcmp(argv[i], "--perf") == 0) {
      g_print_perf = true;
    } else if (std::strcmp(argv[i], "--gpu") == 0 || std::strcmp(argv[i], "--print-gpu") == 0) {
      g_print_gpu = true;
    } else if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-cycles=", 13) == 0) {
      max_cycles = std::strtoull(argv[i] + 13, nullptr, 0);
    } else if (std::strcmp(argv[i], "--keys") == 0 && i + 1 < argc) {
      parse_keys_arg(argv[++i]);
    } else if (std::strncmp(argv[i], "--keys=", 7) == 0) {
      parse_keys_arg(argv[i] + 7);
    } else if (std::strcmp(argv[i], "--uart-rx") == 0 && i + 1 < argc) {
      parse_uart_rx_arg(argv[++i]);
    } else if (std::strncmp(argv[i], "--uart-rx=", 10) == 0) {
      parse_uart_rx_arg(argv[i] + 10);
    } else if (std::strcmp(argv[i], "--dump-fb") == 0 && i + 1 < argc) {
      g_dump_fb_path = argv[++i];
    } else if (std::strncmp(argv[i], "--dump-fb=", 10) == 0) {
      g_dump_fb_path = argv[i] + 10;
    } else if (std::strcmp(argv[i], "--max-fb-syncs") == 0 && i + 1 < argc) {
      g_max_fb_syncs = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-fb-syncs=", 15) == 0) {
      g_max_fb_syncs = std::strtoull(argv[i] + 15, nullptr, 0);
    } else if (argv[i][0] != '-') {
      img_path = argv[i];
    }
  }

  if (img_path == nullptr) {
    std::fprintf(stderr, "Usage: %s <image.bin> [--diff <nemu.so>] [--rand-delay] [--perf] [--print-gpu] [--keys <spec>] [--uart-rx <str>] [--dump-fb <ppm>] [--max-fb-syncs N] [--max-cycles N]\n", argv[0]);
    return 1;
  }

  pmem.assign(kPmemSize, 0u);
  g_fb.assign(kFbSize, 0u);
  if (!load_image(img_path)) return 1;
  if (diff_so != nullptr && !init_difftest(diff_so)) return 1;

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vrv32e_pipe_top* const top = new Vrv32e_pipe_top{contextp};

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

  bool trapped = false;
  bool fb_limit_hit = false;
  bool diff_failed = false;
  bool axi_failed = false;
  uint32_t trap_code = 0;
  uint32_t trap_pc = 0;
  Riscv32eState prev_dut_state{};
  prev_dut_state.pc = kPmemBase;

  for (uint64_t i = 0; i < max_cycles; ++i) {
    if (!single_cycle(top)) {
      axi_failed = true;
      break;
    }
    if (top->dbg_intr_taken) {
      prev_dut_state.pc = static_cast<uint32_t>(top->dbg_next_pc);
      if (g_diff.enabled) {
        const uint32_t cause = static_cast<uint32_t>(top->dbg_intr_cause);
        g_diff.raise_intr_fn(cause);
        Riscv32eState ref_state{};
        g_diff.regcpy_fn(&ref_state, kDiffTestToDut);
        const uint32_t dut_pc = static_cast<uint32_t>(top->dbg_next_pc);
        if (ref_state.pc != dut_pc) {
          std::fprintf(stderr, "DiffTest FAIL on intr entry (cause=0x%08x, cycle %llu): dut_pc=0x%08x ref_pc=0x%08x\n",
                       cause, static_cast<unsigned long long>(g_cycles), dut_pc, ref_state.pc);
          iring_dump();
          diff_failed = true;
          break;
        }
      }
    }
    if (top->dbg_retire) {
      ++g_insts;
      const uint32_t retired_pc = static_cast<uint32_t>(top->dbg_retire_pc);
      const uint32_t retired_inst = static_cast<uint32_t>(top->dbg_inst);
      iring_push(retired_pc, retired_inst);

      if (top->dbg_halted) {
        if (g_diff.enabled) {
          const bool is_ebreak = (retired_inst == 0x00100073u);
          Riscv32eState dut_state = capture_dut_state(top);
          Riscv32eState ref_state{};
          g_diff.regcpy_fn(&ref_state, kDiffTestToDut);
          bool mismatch = (ref_state.pc != retired_pc);
          for (int r = 0; r < 16; ++r) {
            if (!is_ebreak && r == 10) continue; // fatal illegal-inst halt sets a0=0xdead0bad
            if (ref_state.gpr[r] != dut_state.gpr[r]) mismatch = true;
          }
          if (mismatch) {
            std::fprintf(stderr, "DiffTest FAIL at %s halt inst %llu (cycle %llu) pc=0x%08x inst=0x%08x:\n",
                         is_ebreak ? "ebreak" : "fault",
                         static_cast<unsigned long long>(g_insts),
                         static_cast<unsigned long long>(g_cycles),
                         retired_pc, retired_inst);
            std::fprintf(stderr, "  PC: dut=0x%08x ref=0x%08x\n", retired_pc, ref_state.pc);
            for (int r = 0; r < 16; ++r) {
              if (!is_ebreak && r == 10) continue;
              if (dut_state.gpr[r] != ref_state.gpr[r]) {
                std::fprintf(stderr, "  x%d: dut=0x%08x ref=0x%08x\n", r, dut_state.gpr[r], ref_state.gpr[r]);
              }
            }
            iring_dump();
            diff_failed = true;
            break;
          }
        }
        trapped = true;
        trap_code = static_cast<uint32_t>(top->dbg_gprs[10]);
        trap_pc = retired_pc;
        break;
      }

      const Riscv32eState dut_state = capture_dut_state(top);
      if (g_diff.enabled) {
        bool skip_mmio = false;
        if (top->dbg_retire_mmio) {
          uint32_t mem_addr = 0u;
          if (decode_mem_access_addr(retired_inst, prev_dut_state, &mem_addr) &&
              is_whitelisted_mmio_addr(mem_addr)) {
            skip_mmio = true;
          }
        }
        if (skip_mmio || is_nondet_csr_inst(retired_inst)) {
          g_diff.regcpy_fn(const_cast<Riscv32eState*>(&dut_state), kDiffTestToRef);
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
      prev_dut_state = dut_state;
    }
    if (g_max_fb_syncs > 0 && g_fb_syncs >= g_max_fb_syncs) {
      fb_limit_hit = true;
      break;
    }
  }

  if (trapped && !axi_failed && !diff_failed) {
    // Allow any in-flight non-blocking Write Buffer or fetch burst to finish, then verify bus quiescence
    for (uint32_t drain = 0; drain < 256u && !is_bus_quiescent(top); ++drain) {
      if (!single_cycle(top)) {
        axi_failed = true;
        break;
      }
    }
    ++g_chk.checks;
    if (!axi_failed && !is_bus_quiescent(top)) {
      std::fprintf(stderr,
                   "AXI4 BURST VIOLATION (bus not quiescent on trap exit: r_act=%d w_act=%d b_pend=%d ar=%d aw=%d w=%d) at cycle %llu\n",
                   g_chk.r_burst_active ? 1 : 0, g_chk.w_burst_active ? 1 : 0,
                   g_chk.b_pending ? 1 : 0, top->io_master_arvalid ? 1 : 0,
                   top->io_master_awvalid ? 1 : 0, top->io_master_wvalid ? 1 : 0,
                   static_cast<unsigned long long>(g_cycles));
      ++g_chk.violations;
      axi_failed = true;
    }
  }

  if (g_fb_syncs > 0 || g_print_gpu || !g_dump_fb_path.empty()) {
    uint32_t nonzero_pixels = 0;
    uint64_t fb_hash = 14695981039346656037ull;
    for (uint32_t p = 0; p < kVgaWidth * kVgaHeight; ++p) {
      uint32_t px = 0;
      std::memcpy(&px, &g_fb[p * 4u], 4u);
      if (px != 0u) ++nonzero_pixels;
      fb_hash ^= static_cast<uint64_t>(px);
      fb_hash *= 1099511628211ull;
    }
    std::printf("GPU summary: fb_syncs = %llu, nonzero_pixels = %u / %u, fb_hash = 0x%016llx\n",
                static_cast<unsigned long long>(g_fb_syncs),
                nonzero_pixels, kVgaWidth * kVgaHeight,
                static_cast<unsigned long long>(fb_hash));
    if (!g_dump_fb_path.empty()) {
      dump_fb_ppm(g_dump_fb_path);
    }
  }

  if (g_print_perf) {
    const uint64_t cyc = top->perf_cycles;
    const uint64_t ins = top->perf_insts;
    const uint64_t ic_h = top->perf_ic_hits;
    const uint64_t ic_m = top->perf_ic_misses;
    const uint64_t dc_h = top->perf_dc_hits;
    const uint64_t dc_m = top->perf_dc_misses;
    const uint64_t br_t = top->perf_br_total;
    const uint64_t br_m = top->perf_br_mispred;
    const uint64_t ld_s = top->perf_load_stalls;

    const double ipc = cyc ? static_cast<double>(ins) / static_cast<double>(cyc) : 0.0;
    const double ic_rate = (ic_h + ic_m) ? (100.0 * static_cast<double>(ic_h) / static_cast<double>(ic_h + ic_m)) : 0.0;
    const double dc_rate = (dc_h + dc_m) ? (100.0 * static_cast<double>(dc_h) / static_cast<double>(dc_h + dc_m)) : 0.0;
    const double br_acc  = br_t ? (100.0 * static_cast<double>(br_t - br_m) / static_cast<double>(br_t)) : 100.0;
    const double ld_pct  = cyc ? (100.0 * static_cast<double>(ld_s) / static_cast<double>(cyc)) : 0.0;

    std::printf("[PERF] cycles=%llu insts=%llu IPC=%.4f | ICache=%llu/%llu (%.2f%%) | DCache=%llu/%llu (%.2f%%) | Branch=%llu/%llu (%.2f%% acc) | LoadStall=%llu (%.2f%%) | AXI4_Bursts(AR=%llu AW=%llu)\n",
                static_cast<unsigned long long>(cyc),
                static_cast<unsigned long long>(ins),
                ipc,
                static_cast<unsigned long long>(ic_h),
                static_cast<unsigned long long>(ic_h + ic_m),
                ic_rate,
                static_cast<unsigned long long>(dc_h),
                static_cast<unsigned long long>(dc_h + dc_m),
                dc_rate,
                static_cast<unsigned long long>(br_t - br_m),
                static_cast<unsigned long long>(br_t),
                br_acc,
                static_cast<unsigned long long>(ld_s),
                ld_pct,
                static_cast<unsigned long long>(g_chk.ar_bursts),
                static_cast<unsigned long long>(g_chk.aw_bursts));
  }

  int status;
  if (axi_failed || diff_failed) {
    status = 1;
  } else if (fb_limit_hit && !trapped) {
    std::printf("STOPPED at max_fb_syncs = %llu, cycles = %llu, insts = %llu, axi_checks = %llu (violations = %llu, AR=%llu R=%llu AW=%llu W=%llu B=%llu)\n",
                static_cast<unsigned long long>(g_fb_syncs),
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
