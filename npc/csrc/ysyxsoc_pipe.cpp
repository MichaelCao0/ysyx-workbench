#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <string>
#include <vector>

#include "verilated.h"
#include "Vysyxsoc_axi4_top.h"

static constexpr uint32_t kFlashBase = 0x30000000u;
static constexpr uint32_t kFlashSize = 16u * 1024u * 1024u;
static constexpr uint32_t kMromBase  = 0x20000000u;
static constexpr uint32_t kMromSize  = 4u * 1024u;
static constexpr uint32_t kPsramBase = 0x80000000u;
static constexpr uint32_t kPsramSize = 8u * 1024u * 1024u;
static constexpr uint32_t kVgaWidth  = 400u;
static constexpr uint32_t kVgaHeight = 300u;
static constexpr uint32_t kVgaPixels = kVgaWidth * kVgaHeight;
static constexpr uint64_t kDefaultMaxCycles = 500000000ull;
static constexpr size_t   kIRingSize = 16;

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
  bool synced = false;
};

static std::vector<uint8_t> g_flash(kFlashSize, 0u);
static std::vector<uint8_t> g_mrom(kMromSize, 0u);
static std::vector<uint8_t> g_psram_shadow(kPsramSize, 0u);
static std::vector<uint32_t> g_vga_fb(kVgaPixels, 0u);
static uint32_t g_psram_max_written = 0;
static size_t   g_flash_img_size = 0;

static uint64_t g_cycles = 0;
static uint64_t g_insts = 0;
static uint64_t g_fsbl_cycles = 0;
static uint64_t g_fsbl_insts = 0;
static uint64_t g_diff_insts = 0;
static uint64_t g_diff_skips = 0;
static uint64_t g_intr_count = 0;

static IRingEntry g_iring[kIRingSize] = {};
static size_t g_iring_idx = 0;
static DiffTestApi g_diff;

extern "C" void flash_read(int32_t addr, int32_t* data) {
  const uint32_t a = static_cast<uint32_t>(addr) & ~3u;
  uint32_t word = 0;
  for (uint32_t i = 0; i < 4u; ++i) {
    if (a + i < kFlashSize) {
      word |= static_cast<uint32_t>(g_flash[a + i]) << (8u * i);
    }
  }
  *data = static_cast<int32_t>(word);
}

extern "C" void mrom_read(int32_t raddr, int32_t* rdata) {
  const uint32_t a = static_cast<uint32_t>(raddr);
  const uint32_t off = (a >= kMromBase) ? ((a - kMromBase) & ~3u) : (a & ~3u);
  uint32_t word = 0;
  for (uint32_t i = 0; i < 4u; ++i) {
    if (off + i < kMromSize) {
      word |= static_cast<uint32_t>(g_mrom[off + i]) << (8u * i);
    }
  }
  *rdata = static_cast<int32_t>(word);
}

static bool load_flash(const char* const path) {
  std::FILE* const fp = std::fopen(path, "rb");
  if (fp == nullptr) {
    std::fprintf(stderr, "cannot open flash image: %s\n", path);
    return false;
  }
  std::fseek(fp, 0, SEEK_END);
  const long size = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (size < 0 || static_cast<unsigned long>(size) > kFlashSize) {
    std::fprintf(stderr, "bad flash image size: %ld\n", size);
    std::fclose(fp);
    return false;
  }
  const size_t n = std::fread(g_flash.data(), 1, static_cast<size_t>(size), fp);
  std::fclose(fp);
  g_flash_img_size = n;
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

struct UartTxDecoder {
  enum State { IDLE, START, DATA, STOP };
  State state = IDLE;
  uint8_t prev_tx = 1u;
  uint32_t countdown = 0;
  uint32_t bit_cycles = 16u;
  int bit_idx = 0;
  uint8_t shift = 0;

  std::vector<uint8_t> expected;
  std::string tail;
  bool prompt_ready = false;
  uint64_t decoded_count = 0;
  uint64_t framing_errors = 0;
  uint64_t mismatches = 0;
  bool failed = false;

  bool consume_prompt() {
    if (!prompt_ready) return false;
    prompt_ready = false;
    return true;
  }

  void on_tx_write(uint8_t b) {
    expected.push_back(b);
  }

  void tick(uint8_t tx_bit, uint32_t dl, uint64_t cycle) {
    if (dl == 0) {
      prev_tx = tx_bit;
      return;
    }
    const uint32_t cur_bit_cycles = 16u * dl;
    switch (state) {
      case IDLE:
        if (prev_tx == 1u && tx_bit == 0u) {
          bit_cycles = cur_bit_cycles;
          countdown = bit_cycles / 2u;
          state = START;
        }
        break;
      case START:
        if (countdown > 1u) {
          --countdown;
        } else {
          if (tx_bit != 0u) {
            ++framing_errors;
            failed = true;
            std::fprintf(stderr, "UART 8N1 TX framing error (bad start bit) at cycle %llu\n",
                         static_cast<unsigned long long>(cycle));
            state = IDLE;
          } else {
            bit_idx = 0;
            shift = 0;
            countdown = bit_cycles;
            state = DATA;
          }
        }
        break;
      case DATA:
        if (countdown > 1u) {
          --countdown;
        } else {
          shift |= static_cast<uint8_t>((tx_bit & 1u) << bit_idx);
          ++bit_idx;
          countdown = bit_cycles;
          if (bit_idx == 8) {
            state = STOP;
          }
        }
        break;
      case STOP:
        if (countdown > 1u) {
          --countdown;
        } else {
          if (tx_bit != 1u) {
            ++framing_errors;
            failed = true;
            std::fprintf(stderr, "UART 8N1 TX framing error (stop bit=0, byte=0x%02x) at cycle %llu\n",
                         static_cast<unsigned>(shift),
                         static_cast<unsigned long long>(cycle));
          } else {
            if (decoded_count >= expected.size() || expected[decoded_count] != shift) {
              ++mismatches;
              failed = true;
              const unsigned exp_b = (decoded_count < expected.size())
                                         ? static_cast<unsigned>(expected[decoded_count])
                                         : 0x100u;
              std::fprintf(stderr,
                           "UART 8N1 TX byte mismatch #%llu at cycle %llu: decoded=0x%02x expected=0x%02x\n",
                           static_cast<unsigned long long>(decoded_count),
                           static_cast<unsigned long long>(cycle),
                           static_cast<unsigned>(shift), exp_b);
            }
            ++decoded_count;
            tail.push_back(static_cast<char>(shift));
            if (tail.size() > 16u) tail.erase(0, tail.size() - 16u);
            if ((tail.size() >= 6u && tail.compare(tail.size() - 6u, 6u, "msh />") == 0) ||
                (tail.size() >= 5u && tail.compare(tail.size() - 5u, 5u, "msh >") == 0)) {
              prompt_ready = true;
            }
          }
          state = IDLE;
        }
        break;
    }
    prev_tx = tx_bit;
  }
};

struct UartRxDriver {
  std::vector<uint8_t> bytes;
  size_t byte_idx = 0;
  int bit_idx = 0; // 0=start, 1..8=data, 9=stop, 10=inter-byte idle
  uint32_t bit_rem = 0;
  uint64_t settle_cnt = 0;
  uint64_t gap_rem = 0;
  uint32_t burst_cnt = 0;
  uint64_t bytes_sent = 0;
  bool prompt_paced = false;
  bool line_active = false;
  bool started = false;
  bool done = true;

  void load(const std::string& s) {
    bytes.clear();
    for (size_t i = 0; i < s.size(); ++i) {
      if (s[i] == '\\' && i + 1 < s.size()) {
        ++i;
        if (s[i] == 'n') bytes.push_back('\n');
        else if (s[i] == 'r') bytes.push_back('\r');
        else if (s[i] == 't') bytes.push_back('\t');
        else if (s[i] == '\\') bytes.push_back('\\');
        else bytes.push_back(static_cast<uint8_t>(s[i]));
      } else {
        bytes.push_back(static_cast<uint8_t>(s[i]));
      }
    }
    byte_idx = 0;
    bit_idx = 0;
    bit_rem = 0;
    settle_cnt = 0;
    gap_rem = 0;
    burst_cnt = 0;
    bytes_sent = 0;
    prompt_paced = (std::find(bytes.begin(), bytes.end(), static_cast<uint8_t>('\n')) != bytes.end());
    line_active = false;
    started = false;
    done = bytes.empty();
  }

  void notify_prompt() {
    if (!done && prompt_paced && !line_active) {
      line_active = true;
      settle_cnt = 0;
      started = false;
      gap_rem = 0;
      burst_cnt = 0;
    }
  }

  uint8_t next_pin(bool fsbl_ready, uint32_t dl) {
    if (done || !fsbl_ready || dl == 0) return 1u;
    if (prompt_paced && !line_active) return 1u;
    if (!started) {
      const uint64_t wait_cyc = prompt_paced ? 200u : 500u;
      if (++settle_cnt < wait_cyc) return 1u;
      started = true;
      bit_idx = 0;
      bit_rem = 16u * dl;
    }
    if (gap_rem > 0u) {
      --gap_rem;
      return 1u;
    }
    uint8_t out = 1u;
    const uint8_t b = bytes[byte_idx];
    if (bit_idx == 0) out = 0u;
    else if (bit_idx >= 1 && bit_idx <= 8) out = static_cast<uint8_t>((b >> (bit_idx - 1)) & 1u);
    else out = 1u;

    if (--bit_rem == 0) {
      ++bit_idx;
      if (bit_idx >= 11) {
        ++bytes_sent;
        ++byte_idx;
        if (byte_idx >= bytes.size()) {
          done = true;
          line_active = false;
        } else if (prompt_paced && b == static_cast<uint8_t>('\n')) {
          line_active = false;
          started = false;
        } else {
          bit_idx = 0;
          bit_rem = 16u * dl;
          if (prompt_paced && ++burst_cnt >= 8u) {
            burst_cnt = 0;
            gap_rem = 2000u;
          }
        }
      } else {
        bit_rem = 16u * dl;
      }
    }
    return out;
  }
};

struct Ps2ScheduledByte {
  enum TriggerKind { IMMEDIATE, AFTER_FB_SYNC, AFTER_CYCLE };
  TriggerKind kind = IMMEDIATE;
  uint64_t threshold = 0;
  uint8_t byte = 0;
};

struct Ps2Driver {
  static constexpr uint32_t kHalfPeriod = 16u;
  static constexpr uint32_t kInterByteGap = 2000u;

  std::vector<Ps2ScheduledByte> items;
  size_t byte_idx = 0;
  int bit_idx = 0;
  uint32_t phase_cnt = 0;
  uint8_t cur_frame[11] = {};
  uint64_t start_delay = 0;
  uint64_t bytes_sent = 0;
  bool in_gap = false;
  bool transmitting = false;
  bool done = true;

  void reset_state() {
    byte_idx = 0;
    bit_idx = 0;
    phase_cnt = 0;
    start_delay = 0;
    bytes_sent = 0;
    in_gap = false;
    transmitting = false;
    done = items.empty();
  }

  void load_hex_list(const char* s) {
    items.clear();
    const char* p = s;
    while (*p != '\0') {
      while (*p == ' ' || *p == ',' || *p == ';' || *p == '\t') ++p;
      if (*p == '\0') break;
      char* endp = nullptr;
      const unsigned long val = std::strtoul(p, &endp, 16);
      if (endp == p) break;
      items.push_back({Ps2ScheduledByte::IMMEDIATE, 0u, static_cast<uint8_t>(val & 0xffu)});
      p = endp;
    }
    reset_state();
  }

  void load_schedule(const char* s) {
    items.clear();
    const char* p = s;
    while (*p != '\0') {
      while (*p == ' ' || *p == ',' || *p == ';' || *p == '\t') ++p;
      if (*p == '\0') break;
      Ps2ScheduledByte entry{};
      const char* tok_end = p;
      bool has_colon = false;
      while (*tok_end != '\0' && *tok_end != ',' && *tok_end != ';' && *tok_end != ' ' && *tok_end != '\t') {
        if (*tok_end == ':') has_colon = true;
        ++tok_end;
      }
      if (has_colon && (*p == 'f' || *p == 'F' || *p == 'c' || *p == 'C')) {
        const bool is_fb = (*p == 'f' || *p == 'F');
        ++p;
        char* endp = nullptr;
        const uint64_t thr = std::strtoull(p, &endp, 10);
        if (endp == p || *endp != ':') {
          std::fprintf(stderr, "ERROR: malformed --ps2-schedule token near '%s'\n", p);
          std::exit(2);
        }
        p = endp + 1;
        char* endh = nullptr;
        const unsigned long val = std::strtoul(p, &endh, 16);
        if (endh == p || endh != tok_end) {
          std::fprintf(stderr, "ERROR: malformed --ps2-schedule hex byte near '%s'\n", p);
          std::exit(2);
        }
        entry.kind = is_fb ? Ps2ScheduledByte::AFTER_FB_SYNC : Ps2ScheduledByte::AFTER_CYCLE;
        entry.threshold = thr;
        entry.byte = static_cast<uint8_t>(val & 0xffu);
        p = endh;
      } else {
        char* endh = nullptr;
        const unsigned long val = std::strtoul(p, &endh, 16);
        if (endh == p || endh != tok_end) {
          std::fprintf(stderr, "ERROR: malformed --ps2-schedule immediate byte near '%s'\n", p);
          std::exit(2);
        }
        entry.kind = Ps2ScheduledByte::IMMEDIATE;
        entry.threshold = 0u;
        entry.byte = static_cast<uint8_t>(val & 0xffu);
        p = endh;
      }
      items.push_back(entry);
    }
    reset_state();
  }

  void prepare_frame(uint8_t b) {
    cur_frame[0] = 0u; // start bit
    unsigned ones = 0;
    for (int i = 0; i < 8; ++i) {
      cur_frame[1 + i] = static_cast<uint8_t>((b >> i) & 1u);
      ones += cur_frame[1 + i];
    }
    cur_frame[9] = static_cast<uint8_t>((ones & 1u) ^ 1u); // odd parity
    cur_frame[10] = 1u; // stop bit
  }

  bool item_ready(const Ps2ScheduledByte& it, uint64_t fb_syncs, uint64_t cycle) {
    switch (it.kind) {
      case Ps2ScheduledByte::IMMEDIATE:
        if (start_delay < 2000u) {
          ++start_delay;
          return false;
        }
        return true;
      case Ps2ScheduledByte::AFTER_FB_SYNC:
        return fb_syncs >= it.threshold;
      case Ps2ScheduledByte::AFTER_CYCLE:
        return cycle >= it.threshold;
    }
    return false;
  }

  void next_pins(bool fsbl_ready, uint64_t fb_syncs, uint64_t cycle, uint8_t& clk_out, uint8_t& data_out) {
    if (done || !fsbl_ready) {
      clk_out = 1u;
      data_out = 1u;
      return;
    }
    if (in_gap) {
      clk_out = 1u;
      data_out = 1u;
      if (++phase_cnt >= kInterByteGap) {
        in_gap = false;
        phase_cnt = 0;
      }
      return;
    }
    if (!transmitting) {
      if (!item_ready(items[byte_idx], fb_syncs, cycle)) {
        clk_out = 1u;
        data_out = 1u;
        return;
      }
      transmitting = true;
      bit_idx = 0;
      phase_cnt = 0;
      prepare_frame(items[byte_idx].byte);
    }
    data_out = cur_frame[bit_idx];
    clk_out = (phase_cnt < kHalfPeriod) ? 1u : 0u;
    if (++phase_cnt >= 2u * kHalfPeriod) {
      phase_cnt = 0;
      ++bit_idx;
      if (bit_idx >= 11) {
        ++bytes_sent;
        ++byte_idx;
        transmitting = false;
        if (byte_idx >= items.size()) {
          done = true;
        } else {
          in_gap = true;
          phase_cnt = 0;
        }
      }
    }
  }
};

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
  g_diff.enabled = true;
  g_diff.synced = false;
  return true;
}

static Riscv32eState capture_dut_state(const Vysyxsoc_axi4_top* const top) {
  Riscv32eState s{};
  for (int r = 0; r < 16; ++r) {
    s.gpr[r] = static_cast<uint32_t>(top->dbg_gprs[r]);
  }
  s.pc = static_cast<uint32_t>(top->dbg_next_pc);
  return s;
}

static void snoop_psram_write(const Vysyxsoc_axi4_top* const top) {
  if (!top->dbg_psram_wr_valid) return;
  const uint32_t addr = static_cast<uint32_t>(top->dbg_psram_wr_addr) & ~3u;
  if (addr < kPsramBase || addr - kPsramBase + 4u > kPsramSize) return;
  const uint32_t off = addr - kPsramBase;
  const uint32_t data = static_cast<uint32_t>(top->dbg_psram_wr_data);
  const uint8_t  strb = static_cast<uint8_t>(top->dbg_psram_wr_strb);
  for (uint32_t i = 0; i < 4u; ++i) {
    if ((strb >> i) & 1u) {
      g_psram_shadow[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
    }
  }
  if (off + 4u > g_psram_max_written) {
    g_psram_max_written = off + 4u;
  }
}

static void snoop_vga_write(const Vysyxsoc_axi4_top* const top) {
  if (!top->dbg_vga_wr_valid) return;
  const uint32_t idx = static_cast<uint32_t>(top->dbg_vga_wr_idx);
  if (idx >= kVgaPixels) return;
  const uint32_t data = static_cast<uint32_t>(top->dbg_vga_wr_data);
  const uint8_t  strb = static_cast<uint8_t>(top->dbg_vga_wr_strb);
  uint32_t px = g_vga_fb[idx];
  for (uint32_t i = 0; i < 4u; ++i) {
    if ((strb >> i) & 1u) {
      px = (px & ~(0xffu << (8u * i))) | (data & (0xffu << (8u * i)));
    }
  }
  g_vga_fb[idx] = px;
}

static uint64_t compute_fb_hash(uint32_t* const nonzero_out) {
  uint64_t h = 14695981039346656037ull;
  uint32_t nz = 0;
  for (uint32_t i = 0; i < kVgaPixels; ++i) {
    const uint32_t px = g_vga_fb[i] & 0x00ffffffu;
    if (px != 0u) ++nz;
    h ^= static_cast<uint64_t>(px);
    h *= 1099511628211ull;
  }
  if (nonzero_out != nullptr) *nonzero_out = nz;
  return h;
}

static void dump_fb_ppm(const std::string& path) {
  std::FILE* const fp = std::fopen(path.c_str(), "wb");
  if (fp == nullptr) {
    std::fprintf(stderr, "cannot open dump-fb output: %s\n", path.c_str());
    return;
  }
  std::fprintf(fp, "P6\n%u %u\n255\n", kVgaWidth, kVgaHeight);
  for (uint32_t i = 0; i < kVgaPixels; ++i) {
    const uint32_t px = g_vga_fb[i];
    const uint8_t rgb[3] = {
      static_cast<uint8_t>((px >> 16) & 0xffu),
      static_cast<uint8_t>((px >> 8) & 0xffu),
      static_cast<uint8_t>(px & 0xffu),
    };
    std::fwrite(rgb, 1, 3, fp);
  }
  std::fclose(fp);
}

int main(int argc, char** argv) {
  const char* img_path = nullptr;
  const char* diff_so = nullptr;
  const char* uart_rx_arg = nullptr;
  bool uart_rx_paced = false;
  const char* ps2_bytes_arg = nullptr;
  const char* ps2_sched_arg = nullptr;
  std::string dump_fb_path;
  uint64_t max_cycles = kDefaultMaxCycles;
  uint64_t max_fb_syncs = 0;
  uint64_t max_uart_tx = 0;
  uint16_t init_sw = 0;
  bool print_perf = false;
  bool print_gpu = false;
  bool print_gpio = false;

  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--diff") == 0 && i + 1 < argc) {
      diff_so = argv[++i];
    } else if (std::strncmp(argv[i], "--diff=", 7) == 0) {
      diff_so = argv[i] + 7;
    } else if (std::strcmp(argv[i], "--perf") == 0) {
      print_perf = true;
    } else if (std::strcmp(argv[i], "--gpu") == 0 || std::strcmp(argv[i], "--print-gpu") == 0) {
      print_gpu = true;
    } else if (std::strcmp(argv[i], "--print-gpio") == 0) {
      print_gpio = true;
    } else if (std::strcmp(argv[i], "--sw") == 0 && i + 1 < argc) {
      init_sw = static_cast<uint16_t>(std::strtoul(argv[++i], nullptr, 0));
    } else if (std::strcmp(argv[i], "--uart-rx") == 0 && i + 1 < argc) {
      uart_rx_arg = argv[++i];
    } else if (std::strcmp(argv[i], "--uart-rx-paced") == 0) {
      uart_rx_paced = true;
    } else if (std::strncmp(argv[i], "--uart-rx=", 10) == 0) {
      uart_rx_arg = argv[i] + 10;
    } else if (std::strcmp(argv[i], "--ps2-bytes") == 0 && i + 1 < argc) {
      ps2_bytes_arg = argv[++i];
    } else if (std::strncmp(argv[i], "--ps2-bytes=", 12) == 0) {
      ps2_bytes_arg = argv[i] + 12;
    } else if (std::strcmp(argv[i], "--ps2-schedule") == 0 && i + 1 < argc) {
      ps2_sched_arg = argv[++i];
    } else if (std::strncmp(argv[i], "--ps2-schedule=", 15) == 0) {
      ps2_sched_arg = argv[i] + 15;
    } else if (std::strcmp(argv[i], "--dump-fb") == 0 && i + 1 < argc) {
      dump_fb_path = argv[++i];
    } else if (std::strncmp(argv[i], "--dump-fb=", 10) == 0) {
      dump_fb_path = argv[i] + 10;
    } else if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-cycles=", 13) == 0) {
      max_cycles = std::strtoull(argv[i] + 13, nullptr, 0);
    } else if (std::strcmp(argv[i], "--max-fb-syncs") == 0 && i + 1 < argc) {
      max_fb_syncs = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-fb-syncs=", 15) == 0) {
      max_fb_syncs = std::strtoull(argv[i] + 15, nullptr, 0);
    } else if (std::strcmp(argv[i], "--max-uart-chars") == 0 && i + 1 < argc) {
      max_uart_tx = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-uart-chars=", 17) == 0) {
      max_uart_tx = std::strtoull(argv[i] + 17, nullptr, 0);
    } else if (argv[i][0] != '-') {
      img_path = argv[i];
    }
  }

  if (img_path == nullptr) {
    std::fprintf(stderr,
                 "Usage: %s <flash-image.bin> [--diff <nemu.so>] [--perf] [--print-gpu] "
                 "[--dump-fb <ppm>] [--max-cycles N] [--max-fb-syncs N] [--max-uart-chars N] "
                 "[--sw HEX] [--print-gpio] [--uart-rx STR] [--ps2-bytes HEX,HEX,...] "
                 "[--ps2-schedule f1:23,f2:f0,f2:23]\n",
                 argv[0]);
    return 1;
  }

  if (!load_flash(img_path)) return 1;
  if (diff_so != nullptr && !init_difftest(diff_so)) return 1;

  UartTxDecoder uart_tx_dec;
  UartRxDriver uart_rx_drv;
  Ps2Driver ps2_drv;
  if (uart_rx_arg != nullptr) uart_rx_drv.load(uart_rx_arg);
  if (ps2_sched_arg != nullptr) ps2_drv.load_schedule(ps2_sched_arg);
  else if (ps2_bytes_arg != nullptr) ps2_drv.load_hex_list(ps2_bytes_arg);

  // Populate MROM with ebreak fallback
  for (uint32_t off = 0; off < kMromSize; off += 4u) {
    g_mrom[off + 0] = 0x73;
    g_mrom[off + 1] = 0x00;
    g_mrom[off + 2] = 0x10;
    g_mrom[off + 3] = 0x00;
  }

  VerilatedContext* const contextp = new VerilatedContext;
  contextp->commandArgs(argc, argv);
  Vysyxsoc_axi4_top* const top = new Vysyxsoc_axi4_top{contextp};

  top->clock = 0;
  top->reset = 1;
  top->uart_rx = 1;
  top->gpio_in = init_sw;
  top->kbd_clk = 1;
  top->kbd_data = 1;
  top->eval();

  for (int i = 0; i < 20; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;
  top->eval();

  bool trapped = false;
  bool diff_failed = false;
  bool axi_failed = false;
  bool fsbl_failed = false;
  bool fsbl_verified = false;
  bool stopped_early = false;
  size_t fsbl_payload_bytes = 0;
  uint32_t trap_code = 0;
  uint32_t trap_pc = 0;
  uint64_t uart_tx_transitions = 0;
  uint8_t  prev_uart_tx = top->uart_tx;

  for (uint64_t cyc = 0; cyc < max_cycles; ++cyc) {
    // Drive external serial stimulus pins (real 8N1 UART RX + real 11-bit odd-parity PS/2)
    top->uart_rx = uart_rx_drv.next_pin(fsbl_verified, static_cast<uint32_t>(top->dbg_uart_dl));
    uint8_t kbd_c = 1u, kbd_d = 1u;
    ps2_drv.next_pins(fsbl_verified, static_cast<uint64_t>(top->dbg_fb_syncs), g_cycles, kbd_c, kbd_d);
    top->kbd_clk = kbd_c;
    top->kbd_data = kbd_d;

    // Sample combinational pre-edge PSRAM/VGA write & UART TX handshakes before rising clock edge
    snoop_psram_write(top);
    snoop_vga_write(top);
    if (top->dbg_uart_tx_valid) {
      uart_tx_dec.on_tx_write(static_cast<uint8_t>(top->dbg_uart_tx_data));
    }

    top->clock = 1;
    top->eval();
    ++g_cycles;

    if (top->uart_tx != prev_uart_tx) {
      ++uart_tx_transitions;
      prev_uart_tx = top->uart_tx;
    }
    uart_tx_dec.tick(static_cast<uint8_t>(top->uart_tx),
                     static_cast<uint32_t>(top->dbg_uart_dl), g_cycles);
    if (uart_tx_dec.consume_prompt()) {
      uart_rx_drv.notify_prompt();
    }
    if (uart_tx_dec.failed) {
      break;
    }

    if (top->dbg_axi_err) {
      std::fprintf(stderr, "SoC AXI4 ERROR (non-OKAY RRESP/BRESP) at cycle %llu pc=0x%08x\n",
                   static_cast<unsigned long long>(g_cycles),
                   static_cast<uint32_t>(top->dbg_pc));
      iring_dump();
      axi_failed = true;
      break;
    }

    if (top->dbg_intr_taken) {
      ++g_intr_count;
      if (g_diff.enabled && g_diff.synced) {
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
      const uint32_t next_pc = static_cast<uint32_t>(top->dbg_next_pc);
      iring_push(retired_pc, retired_inst);

      if (top->dbg_halted) {
        if (g_diff.enabled) {
          if (!g_diff.synced || g_diff_insts == 0) {
            std::fprintf(stderr,
                         "DiffTest FAIL at halt inst %llu (cycle %llu) pc=0x%08x: synced=%d checked_insts=%llu\n",
                         static_cast<unsigned long long>(g_insts),
                         static_cast<unsigned long long>(g_cycles),
                         retired_pc,
                         g_diff.synced ? 1 : 0,
                         static_cast<unsigned long long>(g_diff_insts));
            iring_dump();
            diff_failed = true;
            break;
          }
          if (retired_pc < kPsramBase || retired_pc >= kPsramBase + kPsramSize) {
            std::fprintf(stderr,
                         "DiffTest FAIL at halt inst %llu (cycle %llu): post-FSBL PC outside PSRAM pc=0x%08x inst=0x%08x\n",
                         static_cast<unsigned long long>(g_insts),
                         static_cast<unsigned long long>(g_cycles),
                         retired_pc, retired_inst);
            iring_dump();
            diff_failed = true;
            break;
          }
          const bool is_ebreak = (retired_inst == 0x00100073u);
          Riscv32eState dut_state = capture_dut_state(top);
          Riscv32eState ref_state{};
          g_diff.regcpy_fn(&ref_state, kDiffTestToDut);
          bool mismatch = (ref_state.pc != retired_pc);
          for (int r = 0; r < 16; ++r) {
            if (!is_ebreak && r == 10) continue;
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

      // Detect FSBL handoff: first transition into PSRAM (>= 0x8000_0000)
      if (!fsbl_verified && next_pc >= kPsramBase && next_pc < kPsramBase + kPsramSize) {
        if (g_flash_img_size <= 0x100u || g_flash_img_size - 0x100u > kPsramSize) {
          std::fprintf(stderr, "FSBL VERIFY FAIL: invalid flash image size %zu bytes\n", g_flash_img_size);
          fsbl_failed = true;
          break;
        }
        fsbl_payload_bytes = g_flash_img_size - 0x100u;
        size_t mismatch_cnt = 0;
        size_t first_off = 0;
        for (size_t off = 0; off < fsbl_payload_bytes; ++off) {
          if (g_psram_shadow[off] != g_flash[0x100u + off]) {
            if (mismatch_cnt == 0) first_off = off;
            ++mismatch_cnt;
          }
        }
        if (mismatch_cnt > 0) {
          std::fprintf(stderr,
                       "FSBL VERIFY FAIL at cycle %llu: %zu/%zu payload bytes mismatch between Flash[0x100..] and PSRAM shadow! "
                       "first mismatch at 0x%08x: psram=0x%02x flash=0x%02x\n",
                       static_cast<unsigned long long>(g_cycles),
                       mismatch_cnt, fsbl_payload_bytes,
                       static_cast<uint32_t>(kPsramBase + first_off),
                       static_cast<unsigned>(g_psram_shadow[first_off]),
                       static_cast<unsigned>(g_flash[0x100u + first_off]));
          iring_dump();
          fsbl_failed = true;
          break;
        }
        fsbl_verified = true;
        g_fsbl_cycles = g_cycles;
        g_fsbl_insts  = g_insts;

        if (g_diff.enabled) {
          // Seed NEMU RAM strictly from ground-truth Flash[0x100..] + zeroed .bss/heap above payload
          std::vector<uint8_t> ref_ram(kPsramSize, 0u);
          std::memcpy(ref_ram.data(), g_flash.data() + 0x100u, fsbl_payload_bytes);
          g_diff.memcpy_fn(kPsramBase, ref_ram.data(), kPsramSize, kDiffTestToRef);
          Riscv32eState dut_state = capture_dut_state(top);
          g_diff.regcpy_fn(&dut_state, kDiffTestToRef);
          g_diff.synced = true;
        }
      } else if (g_diff.enabled && g_diff.synced) {
        if (retired_pc < kPsramBase || retired_pc >= kPsramBase + kPsramSize) {
          std::fprintf(stderr,
                       "DiffTest FAIL at inst %llu (cycle %llu): post-FSBL execution outside PSRAM at pc=0x%08x inst=0x%08x\n",
                       static_cast<unsigned long long>(g_insts),
                       static_cast<unsigned long long>(g_cycles),
                       retired_pc, retired_inst);
          iring_dump();
          diff_failed = true;
          break;
        }
        Riscv32eState dut_state = capture_dut_state(top);
        if (top->dbg_retire_mmio || is_nondet_csr_inst(retired_inst)) {
          g_diff.regcpy_fn(&dut_state, kDiffTestToRef);
          ++g_diff_skips;
        } else {
          g_diff.exec_fn(1);
          ++g_diff_insts;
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
    }

    top->clock = 0;
    top->eval();

    if (max_fb_syncs > 0 && static_cast<uint64_t>(top->dbg_fb_syncs) >= max_fb_syncs) {
      stopped_early = true;
      break;
    }
    if (max_uart_tx > 0 && static_cast<uint64_t>(top->dbg_uart_tx_writes) >= max_uart_tx) {
      stopped_early = true;
      break;
    }
  }

  // On normal trap, verify all UART TX characters drained & decoded over real 8N1 serial line
  if (trapped && !uart_tx_dec.failed &&
      uart_tx_dec.decoded_count != uart_tx_dec.expected.size()) {
    std::fprintf(stderr,
                 "UART 8N1 TX drain mismatch at halt: uart_serial_decoded=%llu expected=%zu (framing_errors=%llu)\n",
                 static_cast<unsigned long long>(uart_tx_dec.decoded_count),
                 uart_tx_dec.expected.size(),
                 static_cast<unsigned long long>(uart_tx_dec.framing_errors));
    uart_tx_dec.failed = true;
  }

  std::fflush(stdout);

  if (print_gpio) {
    std::printf("[gpio] led=0x%04x sw=0x%04x seg=%02x:%02x:%02x:%02x:%02x:%02x:%02x:%02x\n",
                static_cast<unsigned>(top->gpio_out),
                static_cast<unsigned>(top->gpio_in),
                static_cast<unsigned>(top->gpio_seg_7),
                static_cast<unsigned>(top->gpio_seg_6),
                static_cast<unsigned>(top->gpio_seg_5),
                static_cast<unsigned>(top->gpio_seg_4),
                static_cast<unsigned>(top->gpio_seg_3),
                static_cast<unsigned>(top->gpio_seg_2),
                static_cast<unsigned>(top->gpio_seg_1),
                static_cast<unsigned>(top->gpio_seg_0));
  }

  if (print_gpu || top->dbg_fb_syncs > 0 || !dump_fb_path.empty()) {
    uint32_t shadow_nz = 0;
    const uint64_t fb_hash = compute_fb_hash(&shadow_nz);
    std::printf("[VGA] fb_syncs = %u, nonzero_pixels = %u / %u (shadow=%u), fb_hash = 0x%016llx\n",
                static_cast<unsigned>(top->dbg_fb_syncs),
                static_cast<unsigned>(top->dbg_nonzero_pixels),
                kVgaPixels, shadow_nz,
                static_cast<unsigned long long>(fb_hash));
    if (!dump_fb_path.empty()) {
      dump_fb_ppm(dump_fb_path);
    }
  }

  if (print_perf) {
    const uint64_t cyc  = top->perf_cycles;
    const uint64_t ins  = top->perf_insts;
    const uint64_t ic_h = top->perf_ic_hits;
    const uint64_t ic_m = top->perf_ic_misses;
    const uint64_t dc_h = top->perf_dc_hits;
    const uint64_t dc_m = top->perf_dc_misses;
    const uint64_t br_t = top->perf_br_total;
    const uint64_t br_m = top->perf_br_mispred;
    const uint64_t ld_s = top->perf_load_stalls;

    const double ipc     = cyc ? static_cast<double>(ins) / static_cast<double>(cyc) : 0.0;
    const double ic_rate = (ic_h + ic_m) ? (100.0 * static_cast<double>(ic_h) / static_cast<double>(ic_h + ic_m)) : 0.0;
    const double dc_rate = (dc_h + dc_m) ? (100.0 * static_cast<double>(dc_h) / static_cast<double>(dc_h + dc_m)) : 0.0;
    const double br_acc  = br_t ? (100.0 * static_cast<double>(br_t - br_m) / static_cast<double>(br_t)) : 100.0;

    std::printf("[PERF] cycles=%llu insts=%llu IPC=%.4f | ICache=%llu/%llu (%.2f%%) | DCache=%llu/%llu (%.2f%%) | Branch=%llu/%llu (%.2f%% acc) | LoadStall=%llu\n",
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
                static_cast<unsigned long long>(ld_s));
    std::printf("[SOC] flash_img=%zuB fsbl=(%llu cyc, %llu insts, verify=%s:%zuB) psram_loaded=%uB | flash_xip_rd=%llu psram_rd=%llu psram_wr=%llu uart_tx_wr=%llu uart_serial_decoded=%llu/%zu uart_tx_edges=%llu uart_rx_sent=%llu ps2_sent=%llu irqs=%llu | diff=(%s, checked=%llu, skips=%llu)\n",
                g_flash_img_size,
                static_cast<unsigned long long>(g_fsbl_cycles),
                static_cast<unsigned long long>(g_fsbl_insts),
                fsbl_verified ? "PASS" : (fsbl_failed ? "FAIL" : "NONE"),
                fsbl_payload_bytes,
                g_psram_max_written,
                static_cast<unsigned long long>(top->dbg_flash_xip_reads),
                static_cast<unsigned long long>(top->dbg_psram_reads),
                static_cast<unsigned long long>(top->dbg_psram_writes),
                static_cast<unsigned long long>(top->dbg_uart_tx_writes),
                static_cast<unsigned long long>(uart_tx_dec.decoded_count),
                uart_tx_dec.expected.size(),
                static_cast<unsigned long long>(uart_tx_transitions),
                static_cast<unsigned long long>(uart_rx_drv.bytes_sent),
                static_cast<unsigned long long>(ps2_drv.bytes_sent),
                static_cast<unsigned long long>(g_intr_count),
                g_diff.enabled ? (g_diff.synced ? "LIVE" : "NOT_SYNCED") : "OFF",
                static_cast<unsigned long long>(g_diff_insts),
                static_cast<unsigned long long>(g_diff_skips));
  }

  int status = 0;
  if (axi_failed || diff_failed || fsbl_failed || uart_tx_dec.failed) {
    status = 1;
  } else if (g_diff.enabled && (!g_diff.synced || g_diff_insts == 0)) {
    std::fprintf(stderr, "DiffTest FAIL: simulation ended without live checked instructions (synced=%d, checked=%llu)\n",
                 g_diff.synced ? 1 : 0,
                 static_cast<unsigned long long>(g_diff_insts));
    status = 1;
  } else if (stopped_early) {
    std::printf("STOPPED EARLY (target reached) at pc = 0x%08x, cycles = %llu, insts = %llu\n",
                static_cast<uint32_t>(top->dbg_pc),
                static_cast<unsigned long long>(g_cycles),
                static_cast<unsigned long long>(g_insts));
    status = 0;
  } else if (!trapped) {
    std::fprintf(stderr, "TIMEOUT after %llu cycles (%llu insts) at pc=0x%08x\n",
                 static_cast<unsigned long long>(g_cycles),
                 static_cast<unsigned long long>(g_insts),
                 static_cast<uint32_t>(top->dbg_pc));
    iring_dump();
    status = 1;
  } else if (trap_code == 0) {
    std::printf("HIT GOOD TRAP at pc = 0x%08x, cycles = %llu, insts = %llu\n",
                trap_pc,
                static_cast<unsigned long long>(g_cycles),
                static_cast<unsigned long long>(g_insts));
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
