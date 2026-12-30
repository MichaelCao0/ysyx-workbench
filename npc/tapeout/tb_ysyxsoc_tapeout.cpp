#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <set>
#include <string>
#include <vector>

#include "verilated.h"
#include "Vysyxsoc_tapeout_top.h"
#include "Vysyxsoc_tapeout_top___024root.h"

static constexpr uint32_t kFlashSize         = 16u * 1024u * 1024u;
static constexpr uint32_t kMromBase          = 0x20000000u;
static constexpr uint32_t kMromSize          = 4u * 1024u;
static constexpr uint32_t kPsramBase         = 0x80000000u;
static constexpr uint32_t kPsramSize         = 8u * 1024u * 1024u;
static constexpr uint32_t kVgaWidth          = 400u;
static constexpr uint32_t kVgaHeight         = 300u;
static constexpr uint32_t kVgaPixels         = kVgaWidth * kVgaHeight;
static constexpr uint64_t kDefaultMaxCycles  = 500000000ull;

static std::vector<uint8_t> g_flash(kFlashSize, 0u);
static std::vector<uint8_t> g_mrom(kMromSize, 0u);
static std::vector<uint8_t> g_psram_shadow(kPsramSize, 0u);
static size_t               g_flash_img_size    = 0;
static uint32_t             g_psram_max_written = 0;
static uint64_t             g_cycles            = 0;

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
    std::fprintf(stderr, "ERROR: cannot open flash image: %s\n", path);
    return false;
  }
  std::fseek(fp, 0, SEEK_END);
  const long size = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (size <= 0 || static_cast<unsigned long>(size) > kFlashSize) {
    std::fprintf(stderr, "ERROR: bad flash image size: %ld\n", size);
    std::fclose(fp);
    return false;
  }
  const size_t n = std::fread(g_flash.data(), 1, static_cast<size_t>(size), fp);
  std::fclose(fp);
  g_flash_img_size = n;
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

// =============================================================================
// Online Strict AXI4 Burst Protocol Checker on ysyx_26070001's 61 Boundary Pins
// =============================================================================
struct Axi4BoundaryChecker {
  bool     prev_arvalid = false, prev_arready = false;
  uint32_t prev_araddr  = 0;
  uint8_t  prev_arid    = 0, prev_arlen = 0, prev_arsize = 0, prev_arburst = 0;

  bool     prev_awvalid = false, prev_awready = false;
  uint32_t prev_awaddr  = 0;
  uint8_t  prev_awid    = 0, prev_awlen = 0, prev_awsize = 0, prev_awburst = 0;

  bool     prev_wvalid  = false, prev_wready  = false;
  uint32_t prev_wdata   = 0;
  uint8_t  prev_wstrb   = 0;
  bool     prev_wlast   = false;

  bool     prev_rvalid  = false, prev_rready  = false;
  uint32_t prev_rdata   = 0;
  uint8_t  prev_rresp   = 0, prev_rid = 0;
  bool     prev_rlast   = false;

  bool     prev_bvalid  = false, prev_bready  = false;
  uint8_t  prev_bresp   = 0, prev_bid = 0;

  bool     r_burst_active   = false;
  uint32_t r_beats_expected = 0;
  uint32_t r_beats_seen     = 0;
  uint8_t  r_expected_id    = 0;

  bool     w_burst_active   = false;
  uint32_t w_beats_expected = 0;
  uint32_t w_beats_seen     = 0;
  uint32_t w_cur_addr       = 0;
  uint8_t  w_len            = 0;
  uint8_t  w_size           = 0;
  uint8_t  w_burst          = 0;
  bool     b_pending        = false;
  uint8_t  b_expected_id    = 0;

  uint64_t checks        = 0;
  uint64_t violations    = 0;
  uint64_t ar_handshakes = 0;
  uint64_t r_handshakes  = 0;
  uint64_t aw_handshakes = 0;
  uint64_t w_handshakes  = 0;
  uint64_t b_handshakes  = 0;
  uint64_t ar_bursts     = 0;
  uint64_t aw_bursts     = 0;
  uint64_t coupled_aw_w  = 0;
  uint64_t apb_coupled   = 0;

  bool allow_axi_err = false;

  bool is_quiescent(const Vysyxsoc_tapeout_top* const top) const {
    return !r_burst_active && !w_burst_active && !b_pending &&
           !top->mon_m_arvalid && !top->mon_m_awvalid && !top->mon_m_wvalid &&
           !top->mon_m_rvalid && !top->mon_m_bvalid;
  }

  bool check_and_step(const Vysyxsoc_tapeout_top* const top, uint64_t cyc) {
    bool ok = true;

    const bool     arvalid = top->mon_m_arvalid != 0;
    const bool     arready = top->mon_m_arready != 0;
    const uint32_t araddr  = top->mon_m_araddr;
    const uint8_t  arid    = top->mon_m_arid;
    const uint8_t  arlen   = top->mon_m_arlen;
    const uint8_t  arsize  = top->mon_m_arsize;
    const uint8_t  arburst = top->mon_m_arburst;

    const bool     rvalid  = top->mon_m_rvalid != 0;
    const bool     rready  = top->mon_m_rready != 0;
    const uint32_t rdata   = top->mon_m_rdata;
    const uint8_t  rresp   = top->mon_m_rresp;
    const bool     rlast   = top->mon_m_rlast != 0;
    const uint8_t  rid     = top->mon_m_rid;

    const bool     awvalid = top->mon_m_awvalid != 0;
    const bool     awready = top->mon_m_awready != 0;
    const uint32_t awaddr  = top->mon_m_awaddr;
    const uint8_t  awid    = top->mon_m_awid;
    const uint8_t  awlen   = top->mon_m_awlen;
    const uint8_t  awsize  = top->mon_m_awsize;
    const uint8_t  awburst = top->mon_m_awburst;

    const bool     wvalid  = top->mon_m_wvalid != 0;
    const bool     wready  = top->mon_m_wready != 0;
    const uint32_t wdata   = top->mon_m_wdata;
    const uint8_t  wstrb   = top->mon_m_wstrb;
    const bool     wlast   = top->mon_m_wlast != 0;

    const bool     bvalid  = top->mon_m_bvalid != 0;
    const bool     bready  = top->mon_m_bready != 0;
    const uint8_t  bresp   = top->mon_m_bresp;
    const uint8_t  bid     = top->mon_m_bid;

    // 1. Channel payload stability while valid && !ready
    if (prev_arvalid && !prev_arready) {
      ++checks;
      if (!arvalid || araddr != prev_araddr || arid != prev_arid ||
          arlen != prev_arlen || arsize != prev_arsize || arburst != prev_arburst) {
        std::fprintf(stderr, "AXI4 VIOLATION (AR stability) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
    }
    if (prev_awvalid && !prev_awready) {
      ++checks;
      if (!awvalid || awaddr != prev_awaddr || awid != prev_awid ||
          awlen != prev_awlen || awsize != prev_awsize || awburst != prev_awburst) {
        std::fprintf(stderr, "AXI4 VIOLATION (AW stability) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
    }
    if (prev_wvalid && !prev_wready) {
      ++checks;
      if (!wvalid || wdata != prev_wdata || wstrb != prev_wstrb || wlast != prev_wlast) {
        std::fprintf(stderr, "AXI4 VIOLATION (W stability) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
    }
    if (prev_rvalid && !prev_rready) {
      ++checks;
      if (!rvalid || rdata != prev_rdata || rresp != prev_rresp ||
          rlast != prev_rlast || rid != prev_rid) {
        std::fprintf(stderr, "AXI4 VIOLATION (R stability) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
    }
    if (prev_bvalid && !prev_bready) {
      ++checks;
      if (!bvalid || bresp != prev_bresp || bid != prev_bid) {
        std::fprintf(stderr, "AXI4 VIOLATION (B stability) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
    }

    // 2. Tied-off io_slave_* outputs must stay 0; AXI4ToAPB must never see illegal len/size
    if (top->mon_s_awready || top->mon_s_wready || top->mon_s_bvalid ||
        top->mon_s_arready || top->mon_s_rvalid) {
      std::fprintf(stderr, "AXI4 SLAVE TIE-OFF VIOLATION at cycle %llu\n",
                   static_cast<unsigned long long>(cyc));
      ++violations;
      ok = false;
    }
    if (top->mon_apb_protocol_err) {
      std::fprintf(stderr, "AXI4ToAPB PROTOCOL VIOLATION (burst or size>4 on APB) at cycle %llu\n",
                   static_cast<unsigned long long>(cyc));
      ++violations;
      ok = false;
    }

    // Save current channel state for next cycle's stability checks
    prev_arvalid = arvalid; prev_arready = arready; prev_araddr = araddr;
    prev_arid    = arid;    prev_arlen   = arlen;   prev_arsize = arsize; prev_arburst = arburst;
    prev_awvalid = awvalid; prev_awready = awready; prev_awaddr = awaddr;
    prev_awid    = awid;    prev_awlen   = awlen;   prev_awsize = awsize; prev_awburst = awburst;
    prev_wvalid  = wvalid;  prev_wready  = wready;  prev_wdata  = wdata;
    prev_wstrb   = wstrb;   prev_wlast   = wlast;
    prev_rvalid  = rvalid;  prev_rready  = rready;  prev_rdata  = rdata;
    prev_rresp   = rresp;   prev_rlast   = rlast;   prev_rid    = rid;
    prev_bvalid  = bvalid;  prev_bready  = bready;  prev_bresp  = bresp;  prev_bid     = bid;

    if (top->mon_apb_coupled_wr) {
      ++apb_coupled;
      ++checks;
      if (!(awvalid && awready && wvalid && wready)) {
        std::fprintf(stderr, "AXI4ToAPB COUPLED HANDSHAKE VIOLATION at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
    }

    // 3. AR handshake
    if (arvalid && arready) {
      ++ar_handshakes;
      ++checks;
      if (r_burst_active) {
        std::fprintf(stderr, "AXI4 VIOLATION (overlapping AR while R burst active) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (arlen > 0u) ++ar_bursts;
      if (arburst == 3u || (arlen > 0u && arburst != 1u) || arsize > 2u) {
        std::fprintf(stderr, "AXI4 VIOLATION (AR burst=%u len=%u size=%u) at cycle %llu\n",
                     arburst, arlen, arsize, static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (arlen > 0u) {
        const uint32_t beat_bytes  = 1u << arsize;
        const uint32_t total_bytes = (static_cast<uint32_t>(arlen) + 1u) << arsize;
        if (arsize != 2u || (araddr & (beat_bytes - 1u)) != 0u ||
            (arlen == 3u && (araddr & 0xFu) != 0u)) {
          std::fprintf(stderr, "AXI4 VIOLATION (AR burst alignment addr=0x%08x len=%u size=%u) at cycle %llu\n",
                       araddr, arlen, arsize, static_cast<unsigned long long>(cyc));
          ++violations;
          ok = false;
        }
        if ((araddr & 0xFFFu) + total_bytes > 0x1000u) {
          std::fprintf(stderr, "AXI4 VIOLATION (AR 4KB boundary addr=0x%08x len=%u size=%u) at cycle %llu\n",
                       araddr, arlen, arsize, static_cast<unsigned long long>(cyc));
          ++violations;
          ok = false;
        }
      }
      r_burst_active   = true;
      r_beats_expected = static_cast<uint32_t>(arlen) + 1u;
      r_beats_seen     = 0u;
      r_expected_id    = arid;
    }

    // 4. R handshake
    if (rvalid && rready) {
      ++r_handshakes;
      ++checks;
      ++r_beats_seen;
      const bool expect_last = (r_beats_seen == r_beats_expected);
      if (!r_burst_active || (rlast != expect_last)) {
        std::fprintf(stderr, "AXI4 VIOLATION (RLAST mismatch seen=%u exp=%u rlast=%d) at cycle %llu\n",
                     r_beats_seen, r_beats_expected, rlast ? 1 : 0,
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (rid != r_expected_id) {
        std::fprintf(stderr, "AXI4 VIOLATION (RID mismatch rid=%u exp=%u) at cycle %llu\n",
                     rid, r_expected_id, static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (!allow_axi_err && rresp != 0u) {
        std::fprintf(stderr, "AXI4 VIOLATION (non-OKAY RRESP=%u) at cycle %llu\n",
                     rresp, static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (rlast) {
        r_burst_active = false;
      }
    }

    // 5. AW handshake (may fire simultaneously with W beat 0 on coupled AXI4ToAPB!)
    if (awvalid && awready && wvalid && wready) {
      ++coupled_aw_w;
    }
    if (awvalid && awready) {
      ++aw_handshakes;
      ++checks;
      if (w_burst_active || b_pending) {
        std::fprintf(stderr, "AXI4 VIOLATION (overlapping AW while W active or B pending) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (awlen > 0u) ++aw_bursts;
      if (awburst == 3u || (awlen > 0u && awburst != 1u) || awsize > 2u) {
        std::fprintf(stderr, "AXI4 VIOLATION (AW burst=%u len=%u size=%u) at cycle %llu\n",
                     awburst, awlen, awsize, static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (awlen > 0u) {
        const uint32_t beat_bytes  = 1u << awsize;
        const uint32_t total_bytes = (static_cast<uint32_t>(awlen) + 1u) << awsize;
        if (awsize != 2u || (awaddr & (beat_bytes - 1u)) != 0u ||
            (awlen == 3u && (awaddr & 0xFu) != 0u)) {
          std::fprintf(stderr, "AXI4 VIOLATION (AW burst alignment addr=0x%08x len=%u size=%u) at cycle %llu\n",
                       awaddr, awlen, awsize, static_cast<unsigned long long>(cyc));
          ++violations;
          ok = false;
        }
        if ((awaddr & 0xFFFu) + total_bytes > 0x1000u) {
          std::fprintf(stderr, "AXI4 VIOLATION (AW 4KB boundary addr=0x%08x len=%u size=%u) at cycle %llu\n",
                       awaddr, awlen, awsize, static_cast<unsigned long long>(cyc));
          ++violations;
          ok = false;
        }
      }
      w_burst_active   = true;
      w_beats_expected = static_cast<uint32_t>(awlen) + 1u;
      w_beats_seen     = 0u;
      w_cur_addr       = awaddr;
      w_len            = awlen;
      w_size           = awsize;
      w_burst          = awburst;
      b_pending        = true;
      b_expected_id    = awid;
    }

    // 6. W handshake
    if (wvalid && wready) {
      ++w_handshakes;
      ++checks;
      if (!w_burst_active) {
        std::fprintf(stderr, "AXI4 VIOLATION (unexpected W handshake without active AW) at cycle %llu\n",
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      } else {
        ++w_beats_seen;
        if (!check_wstrb_legal(w_cur_addr, w_size, wstrb) ||
            (w_len > 0u && wstrb != 0xFu)) {
          std::fprintf(stderr, "AXI4 VIOLATION (illegal WSTRB=0x%x addr=0x%08x size=%u len=%u) at cycle %llu\n",
                       wstrb, w_cur_addr, w_size, w_len, static_cast<unsigned long long>(cyc));
          ++violations;
          ok = false;
        }
        const bool expect_last = (w_beats_seen == w_beats_expected);
        if (wlast != expect_last) {
          std::fprintf(stderr, "AXI4 VIOLATION (WLAST mismatch seen=%u exp=%u wlast=%d) at cycle %llu\n",
                       w_beats_seen, w_beats_expected, wlast ? 1 : 0,
                       static_cast<unsigned long long>(cyc));
          ++violations;
          ok = false;
        }
        if (wlast) {
          w_burst_active = false;
        } else if (w_burst == 1u) {
          w_cur_addr += (1u << w_size);
        }
      }
    }

    // 7. B handshake
    if (bvalid && bready) {
      ++b_handshakes;
      ++checks;
      if (!b_pending || w_burst_active || bid != b_expected_id) {
        std::fprintf(stderr, "AXI4 VIOLATION (BID/B-order mismatch bid=%u exp=%u pending=%d w_act=%d) at cycle %llu\n",
                     bid, b_expected_id, b_pending ? 1 : 0, w_burst_active ? 1 : 0,
                     static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      if (!allow_axi_err && bresp != 0u) {
        std::fprintf(stderr, "AXI4 VIOLATION (non-OKAY BRESP=%u) at cycle %llu\n",
                     bresp, static_cast<unsigned long long>(cyc));
        ++violations;
        ok = false;
      }
      b_pending = false;
    }

    return ok;
  }
};

// =============================================================================
// Real 8N1 Bit-Level UART16550 TX Decoder on top->uart_tx Pin
// =============================================================================
struct UartTxDecoder {
  enum State { IDLE, START, DATA, STOP };
  State    state          = IDLE;
  uint8_t  prev_tx        = 1u;
  uint32_t countdown      = 0;
  uint32_t bit_cycles     = 16u;
  int      bit_idx        = 0;
  uint8_t  shift          = 0;
  bool     echo_stdout    = false;

  std::vector<uint8_t> expected;
  std::string          decoded_text;
  uint64_t             decoded_count  = 0;
  uint64_t             framing_errors = 0;
  uint64_t             mismatches     = 0;
  uint64_t             tx_edges       = 0;
  bool                 failed         = false;

  void on_tx_write(uint8_t b) {
    expected.push_back(b);
  }

  void tick(uint8_t tx_bit, uint32_t dl, uint64_t cycle) {
    if (tx_bit != prev_tx) {
      ++tx_edges;
    }
    if (dl == 0u) {
      prev_tx = tx_bit;
      return;
    }
    const uint32_t cur_bit_cycles = 16u * dl;
    switch (state) {
      case IDLE:
        if (prev_tx == 1u && tx_bit == 0u) {
          bit_cycles = cur_bit_cycles;
          countdown  = bit_cycles / 2u;
          state      = START;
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
            bit_idx   = 0;
            shift     = 0;
            countdown = bit_cycles;
            state     = DATA;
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
                           "UART 8N1 TX mismatch #%llu at cycle %llu: decoded=0x%02x expected=0x%02x\n",
                           static_cast<unsigned long long>(decoded_count),
                           static_cast<unsigned long long>(cycle),
                           static_cast<unsigned>(shift), exp_b);
            }
            ++decoded_count;
            const char ch = static_cast<char>(shift);
            decoded_text.push_back(ch);
            if (echo_stdout) {
              std::fputc(ch, stdout);
              std::fflush(stdout);
            }
          }
          state = IDLE;
        }
        break;
    }
    prev_tx = tx_bit;
  }
};

// =============================================================================
// Real 11-bit Odd-Parity PS/2 Keyboard Driver on kbd_clk / kbd_data Pins
// =============================================================================
struct Ps2ScheduledByte {
  enum TriggerKind { IMMEDIATE, AFTER_FB_SYNC, AFTER_CYCLE };
  TriggerKind kind      = IMMEDIATE;
  uint64_t    threshold = 0;
  uint8_t     byte      = 0;
};

struct Ps2Driver {
  static constexpr uint32_t kHalfPeriod   = 16u;
  static constexpr uint32_t kInterByteGap = 2000u;

  std::vector<Ps2ScheduledByte> items;
  size_t   byte_idx     = 0;
  int      bit_idx      = 0;
  uint32_t phase_cnt    = 0;
  uint8_t  cur_frame[11] = {};
  uint64_t start_delay  = 0;
  uint64_t bytes_sent   = 0;
  bool     in_gap       = false;
  bool     transmitting = false;
  bool     done         = true;

  void reset_state() {
    byte_idx = 0; bit_idx = 0; phase_cnt = 0; start_delay = 0;
    bytes_sent = 0; in_gap = false; transmitting = false;
    done = items.empty();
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
      while (*tok_end != '\0' && *tok_end != ',' && *tok_end != ';' &&
             *tok_end != ' ' && *tok_end != '\t') {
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
        entry.kind      = is_fb ? Ps2ScheduledByte::AFTER_FB_SYNC : Ps2ScheduledByte::AFTER_CYCLE;
        entry.threshold = thr;
        entry.byte      = static_cast<uint8_t>(val & 0xffu);
        p = endh;
      } else {
        char* endh = nullptr;
        const unsigned long val = std::strtoul(p, &endh, 16);
        if (endh == p || endh != tok_end) {
          std::fprintf(stderr, "ERROR: malformed --ps2-schedule byte near '%s'\n", p);
          std::exit(2);
        }
        entry.kind      = Ps2ScheduledByte::IMMEDIATE;
        entry.threshold = 0u;
        entry.byte      = static_cast<uint8_t>(val & 0xffu);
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
    cur_frame[9]  = static_cast<uint8_t>((ones & 1u) ^ 1u); // odd parity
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

  void next_pins(bool ready_to_drive, uint64_t fb_syncs, uint64_t cycle,
                 uint8_t& clk_out, uint8_t& data_out) {
    if (done || !ready_to_drive) {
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
    clk_out  = (phase_cnt < kHalfPeriod) ? 1u : 0u;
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

// =============================================================================
// Pin-Level Real VGA Scanout Framebuffer Hash Monitor (vga_r/g/b/vsync/valid)
// =============================================================================
struct VgaPinMonitor {
  static constexpr uint64_t kFnvOffset = 14695981039346656037ull;
  static constexpr uint64_t kFnvPrime  = 1099511628211ull;

  uint8_t  prev_vsync = 1u;
  uint32_t cur_px     = 0;
  uint32_t cur_nz     = 0;
  uint64_t cur_hash   = kFnvOffset;

  uint64_t complete_frames     = 0;
  uint64_t last_hash           = 0;
  uint32_t last_nz             = 0;
  bool     have_first_nz       = false;
  uint64_t first_nz_hash       = 0;
  uint32_t first_nz_pixels     = 0;
  uint32_t first_nz_fb_sync    = 0;
  std::set<uint64_t> unique_nz_hashes;

  // Record clean pin-level frame hash right after each fb_sync milestone
  uint32_t last_fb_sync_seen     = 0;
  uint32_t pending_sync_scanouts = 0;
  std::vector<std::pair<uint32_t, uint64_t>> sync_hashes;

  void sample(uint8_t r, uint8_t g, uint8_t b, uint8_t valid, uint8_t vsync, uint32_t fb_syncs) {
    if (fb_syncs != last_fb_sync_seen) {
      last_fb_sync_seen     = fb_syncs;
      pending_sync_scanouts = 2u; // Wait 2 full vsync scanouts to guarantee clean post-sync capture
    }

    if (valid) {
      const uint32_t px = (static_cast<uint32_t>(r) << 16) |
                          (static_cast<uint32_t>(g) << 8)  |
                          static_cast<uint32_t>(b);
      if (px != 0u) ++cur_nz;
      cur_hash ^= static_cast<uint64_t>(px);
      cur_hash *= kFnvPrime;
      ++cur_px;
    }

    if (prev_vsync == 1u && vsync == 0u) {
      if (cur_px == kVgaPixels) {
        ++complete_frames;
        last_hash = cur_hash;
        last_nz   = cur_nz;
        if (cur_nz > 0u) {
          if (!have_first_nz) {
            have_first_nz    = true;
            first_nz_hash    = cur_hash;
            first_nz_pixels  = cur_nz;
            first_nz_fb_sync = fb_syncs;
          }
          unique_nz_hashes.insert(cur_hash);
        }
        if (pending_sync_scanouts > 0u) {
          --pending_sync_scanouts;
          if (pending_sync_scanouts == 0u) {
            sync_hashes.push_back({fb_syncs, cur_hash});
          }
        }
      }
      cur_px   = 0;
      cur_nz   = 0;
      cur_hash = kFnvOffset;
    }
    prev_vsync = vsync;
  }
};

static void snoop_psram_write(const Vysyxsoc_tapeout_top* const top) {
  if (!top->mon_psram_wr_valid) return;
  const uint32_t addr = static_cast<uint32_t>(top->mon_psram_wr_addr) & ~3u;
  if (addr < kPsramBase || addr - kPsramBase + 4u > kPsramSize) return;
  const uint32_t off  = addr - kPsramBase;
  const uint32_t data = static_cast<uint32_t>(top->mon_psram_wr_data);
  const uint8_t  strb = static_cast<uint8_t>(top->mon_psram_wr_strb);
  for (uint32_t i = 0; i < 4u; ++i) {
    if ((strb >> i) & 1u) {
      g_psram_shadow[off + i] = static_cast<uint8_t>((data >> (8u * i)) & 0xffu);
    }
  }
  if (off + 4u > g_psram_max_written) {
    g_psram_max_written = off + 4u;
  }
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
    std::fprintf(stderr, "MICROBENCH CHECK FAIL: failure marker found in 8N1 UART output\n");
    ok = false;
  }
  return ok;
}

int main(int argc, char** argv) {
  const char* img_path       = nullptr;
  const char* ps2_sched_arg  = nullptr;
  uint64_t    max_cycles     = kDefaultMaxCycles;
  uint64_t    max_fb_syncs   = 0;
  uint16_t    init_sw        = 0;
  bool        echo_uart      = false;
  bool        verify_fsbl    = false;
  bool        meip_check     = false;
  bool        microbench_chk = false;
  bool        vga_change_chk = false;

  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--echo-uart") == 0) {
      echo_uart = true;
    } else if (std::strcmp(argv[i], "--verify-fsbl") == 0) {
      verify_fsbl = true;
    } else if (std::strcmp(argv[i], "--meip-check") == 0) {
      meip_check = true;
    } else if (std::strcmp(argv[i], "--microbench-check") == 0) {
      microbench_chk = true;
    } else if (std::strcmp(argv[i], "--vga-hash-change-check") == 0) {
      vga_change_chk = true;
    } else if (std::strcmp(argv[i], "--sw") == 0 && i + 1 < argc) {
      init_sw = static_cast<uint16_t>(std::strtoul(argv[++i], nullptr, 0));
    } else if (std::strcmp(argv[i], "--ps2-schedule") == 0 && i + 1 < argc) {
      ps2_sched_arg = argv[++i];
    } else if (std::strncmp(argv[i], "--ps2-schedule=", 15) == 0) {
      ps2_sched_arg = argv[i] + 15;
    } else if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-cycles=", 13) == 0) {
      max_cycles = std::strtoull(argv[i] + 13, nullptr, 0);
    } else if (std::strcmp(argv[i], "--max-fb-syncs") == 0 && i + 1 < argc) {
      max_fb_syncs = std::strtoull(argv[++i], nullptr, 0);
    } else if (std::strncmp(argv[i], "--max-fb-syncs=", 15) == 0) {
      max_fb_syncs = std::strtoull(argv[i] + 15, nullptr, 0);
    } else if (argv[i][0] != '-') {
      img_path = argv[i];
    }
  }

  if (img_path == nullptr) {
    std::fprintf(stderr,
                 "Usage: %s <flash-image.bin> [--verify-fsbl] [--meip-check] [--microbench-check] "
                 "[--vga-hash-change-check] [--echo-uart] [--sw HEX] [--ps2-schedule SPEC] "
                 "[--max-cycles N] [--max-fb-syncs N]\n",
                 argv[0]);
    return 2;
  }

  if (!load_flash(img_path)) return 2;

  // Populate MROM with ebreak fallback
  for (uint32_t off = 0; off < kMromSize; off += 4u) {
    g_mrom[off + 0] = 0x73;
    g_mrom[off + 1] = 0x00;
    g_mrom[off + 2] = 0x10;
    g_mrom[off + 3] = 0x00;
  }

  Axi4BoundaryChecker chk;
  UartTxDecoder       uart_dec;
  Ps2Driver           ps2_drv;
  VgaPinMonitor       vga_mon;

  uart_dec.echo_stdout = echo_uart;
  if (ps2_sched_arg != nullptr) ps2_drv.load_schedule(ps2_sched_arg);

  VerilatedContext* const ctx = new VerilatedContext;
  ctx->commandArgs(argc, argv);
  Vysyxsoc_tapeout_top* const top = new Vysyxsoc_tapeout_top{ctx};

  top->clock    = 0;
  top->reset    = 1;
  top->uart_rx  = 1;
  top->gpio_in  = init_sw;
  top->kbd_clk  = 1;
  top->kbd_data = 1;
  top->eval();

  for (int i = 0; i < 20; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;
  top->eval();

  bool     halted           = false;
  bool     stopped_early    = false;
  bool     axi_failed       = false;
  bool     fsbl_verified    = false;
  bool     fsbl_failed      = false;
  uint64_t fsbl_cycles      = 0;
  size_t   fsbl_payload     = 0;
  uint32_t exit_a0          = 0;
  uint32_t halt_pc          = 0;
  uint64_t irq_cycles       = 0;
  uint64_t irq_rises        = 0;
  bool     prev_irq         = false;
  bool     draining_vga     = false;
  uint64_t vga_drain_target = 0;

  auto run_one_cycle = [&](bool allow_ps2) -> bool {
    uint8_t kbd_c = 1u, kbd_d = 1u;
    if (allow_ps2) {
      ps2_drv.next_pins(!verify_fsbl || fsbl_verified,
                        static_cast<uint64_t>(top->mon_fb_syncs),
                        g_cycles, kbd_c, kbd_d);
    }
    top->kbd_clk  = kbd_c;
    top->kbd_data = kbd_d;
    top->clock    = 0;
    top->eval();

    if (!chk.check_and_step(top, g_cycles)) {
      return false;
    }

    const bool irq_now = (top->mon_io_interrupt != 0);
    if (irq_now) {
      ++irq_cycles;
      if (!prev_irq) ++irq_rises;
    }
    prev_irq = irq_now;

    snoop_psram_write(top);
    if (top->mon_uart_tx_valid) {
      uart_dec.on_tx_write(static_cast<uint8_t>(top->mon_uart_tx_data));
    }
    vga_mon.sample(static_cast<uint8_t>(top->vga_r),
                   static_cast<uint8_t>(top->vga_g),
                   static_cast<uint8_t>(top->vga_b),
                   static_cast<uint8_t>(top->vga_valid),
                   static_cast<uint8_t>(top->vga_vsync),
                   static_cast<uint32_t>(top->mon_fb_syncs));

    top->clock = 1;
    top->eval();
    ++g_cycles;

    uart_dec.tick(static_cast<uint8_t>(top->uart_tx),
                  static_cast<uint32_t>(top->mon_uart_dl),
                  g_cycles);

    top->clock = 0;
    top->eval();
    return !uart_dec.failed;
  };

  for (uint64_t cyc = 0; cyc < max_cycles; ++cyc) {
    if (!run_one_cycle(true)) {
      if (chk.violations > 0u) axi_failed = true;
      break;
    }

    // Read-only probes via tb_probe.vlt on unmodified ysyx_26070001.v
    const uint32_t cur_pc = static_cast<uint32_t>(
        top->rootp->ysyxsoc_tapeout_top__DOT__u_cpu__DOT__u_pipe_top__DOT__u_core__DOT__pc_r);
    const bool is_halted = (
        top->rootp->ysyxsoc_tapeout_top__DOT__u_cpu__DOT__u_pipe_top__DOT__u_core__DOT__halted_r != 0);

    if (verify_fsbl && !fsbl_verified &&
        cur_pc >= kPsramBase && cur_pc < kPsramBase + kPsramSize) {
      if (g_flash_img_size <= 0x100u || g_flash_img_size - 0x100u > kPsramSize) {
        std::fprintf(stderr, "FSBL VERIFY FAIL: bad flash image size %zu bytes\n", g_flash_img_size);
        fsbl_failed = true;
        break;
      }
      fsbl_payload = g_flash_img_size - 0x100u;
      size_t mismatch_cnt = 0;
      size_t first_off = 0;
      for (size_t off = 0; off < fsbl_payload; ++off) {
        if (g_psram_shadow[off] != g_flash[0x100u + off]) {
          if (mismatch_cnt == 0) first_off = off;
          ++mismatch_cnt;
        }
      }
      if (mismatch_cnt > 0) {
        std::fprintf(stderr,
                     "FSBL VERIFY FAIL at cycle %llu: %zu/%zu bytes mismatch (first @ 0x%08x: psram=0x%02x flash=0x%02x)\n",
                     static_cast<unsigned long long>(g_cycles),
                     mismatch_cnt, fsbl_payload,
                     static_cast<uint32_t>(kPsramBase + first_off),
                     static_cast<unsigned>(g_psram_shadow[first_off]),
                     static_cast<unsigned>(g_flash[0x100u + first_off]));
        fsbl_failed = true;
        break;
      }
      fsbl_verified = true;
      fsbl_cycles   = g_cycles;
    }

    if (is_halted) {
      halted  = true;
      // Verilog reg [31:0] gpr [1:15] maps x10 (a0) to C++ index 9
      exit_a0 = static_cast<uint32_t>(
          top->rootp->ysyxsoc_tapeout_top__DOT__u_cpu__DOT__u_pipe_top__DOT__u_core__DOT__gpr[9]);
      halt_pc = cur_pc;
      break;
    }

    if (max_fb_syncs > 0u) {
      if (!draining_vga && static_cast<uint64_t>(top->mon_fb_syncs) >= max_fb_syncs) {
        // Wait 2 complete pin-level VGA vsync scanouts so final synced pixels finish scanning out
        draining_vga     = true;
        vga_drain_target = vga_mon.complete_frames + 2ull;
      }
      if (draining_vga && vga_mon.complete_frames >= vga_drain_target) {
        stopped_early = true;
        halt_pc       = cur_pc;
        break;
      }
    }
  }

  // On halt, drain bus quiescence + any final UART 8N1 stop bit
  if (halted && !axi_failed && !uart_dec.failed) {
    const uint32_t dl = std::max<uint32_t>(1u, static_cast<uint32_t>(top->mon_uart_dl));
    const uint64_t drain_limit = std::max<uint64_t>(256ull, 32ull * 16ull * dl);
    for (uint64_t d = 0; d < drain_limit; ++d) {
      const bool uart_done = (uart_dec.state == UartTxDecoder::IDLE) &&
                             (uart_dec.decoded_count == uart_dec.expected.size());
      if (chk.is_quiescent(top) && uart_done) break;
      if (!run_one_cycle(false)) {
        if (chk.violations > 0u) axi_failed = true;
        break;
      }
    }
    ++chk.checks;
    if (!axi_failed && !chk.is_quiescent(top)) {
      std::fprintf(stderr, "AXI4 VIOLATION (bus not quiescent after halt) at cycle %llu\n",
                   static_cast<unsigned long long>(g_cycles));
      ++chk.violations;
      axi_failed = true;
    }
    if (!uart_dec.failed && uart_dec.decoded_count != uart_dec.expected.size()) {
      std::fprintf(stderr,
                   "UART 8N1 TX drain mismatch at halt: decoded=%llu expected=%zu framing_errors=%llu\n",
                   static_cast<unsigned long long>(uart_dec.decoded_count),
                   uart_dec.expected.size(),
                   static_cast<unsigned long long>(uart_dec.framing_errors));
      uart_dec.failed = true;
    }
  }

  bool ok = !axi_failed && !fsbl_failed && !uart_dec.failed && (chk.violations == 0u);
  if (verify_fsbl && !fsbl_verified) {
    std::fprintf(stderr, "FSBL VERIFY FAIL: CPU never reached PSRAM (0x80000000)\n");
    ok = false;
  }
  if (!stopped_early) {
    if (!halted || exit_a0 != 0u) ok = false;
  }

  // Verify EVERY APB write traversed the official coupled AWVALID && WVALID handshake!
  if (top->mon_apb_writes > 0u && chk.apb_coupled != static_cast<uint64_t>(top->mon_apb_writes)) {
    std::fprintf(stderr, "AXI4ToAPB COUPLED CHECK FAIL: apb_coupled=%llu mon_apb_writes=%llu\n",
                 static_cast<unsigned long long>(chk.apb_coupled),
                 static_cast<unsigned long long>(top->mon_apb_writes));
    ok = false;
  }

  if (meip_check) {
    const bool uart_ok  = (uart_dec.decoded_text.find("YSYXSOC_TAPEOUT_MEIP_PASS") != std::string::npos);
    const bool led_ok   = (static_cast<uint16_t>(top->gpio_out) == 0xA55Au);
    const bool seg_ok   = (top->gpio_seg_7 == 0x25u && top->gpio_seg_6 == 0x41u &&
                           top->gpio_seg_5 == 0x03u && top->gpio_seg_4 == 0x1Fu &&
                           top->gpio_seg_3 == 0x03u && top->gpio_seg_2 == 0x03u &&
                           top->gpio_seg_1 == 0x03u && top->gpio_seg_0 == 0x9Fu);
    const bool clint_ok = (top->mon_clint_reads > 0u && top->mon_clint_writes > 0u);
    const bool plic_ok  = (top->mon_plic_reads > 0u && top->mon_plic_writes > 0u);
    const bool irq_ok   = (irq_rises >= 2u && irq_cycles > 0u && top->mon_io_interrupt == 0);
    const bool apb_ok   = (chk.apb_coupled > 0u && chk.apb_coupled == static_cast<uint64_t>(top->mon_apb_writes));

    if (!uart_ok || !led_ok || !seg_ok || !clint_ok || !plic_ok || !irq_ok || !apb_ok) {
      std::fprintf(stderr,
                   "MEIP_CHECK FAIL: uart_ok=%d led_ok=%d(0x%04x) seg_ok=%d clint_ok=%d(R=%llu W=%llu) "
                   "plic_ok=%d(R=%llu W=%llu) irq_ok=%d(rises=%llu cyc=%llu end=%d) apb_ok=%d(coupled=%llu/%llu)\n",
                   uart_ok, led_ok, static_cast<unsigned>(top->gpio_out), seg_ok,
                   clint_ok, (unsigned long long)top->mon_clint_reads, (unsigned long long)top->mon_clint_writes,
                   plic_ok, (unsigned long long)top->mon_plic_reads, (unsigned long long)top->mon_plic_writes,
                   irq_ok, (unsigned long long)irq_rises, (unsigned long long)irq_cycles, (int)top->mon_io_interrupt,
                   apb_ok, (unsigned long long)chk.apb_coupled, (unsigned long long)top->mon_apb_writes);
      ok = false;
    } else {
      std::printf("[MEIP_SOC] PASS: uart_8n1='YSYXSOC_TAPEOUT_MEIP_PASS' (%lluB, 0 framing err) "
                  "gpio=(led=0x%04x sw=0x%04x seg=26070001) ext_clint=(R=%llu W=%llu) "
                  "ext_plic=(R=%llu W=%llu) io_interrupt=(rises=%llu cyc=%llu cleared=1) "
                  "apb_coupled=%llu/%llu\n",
                  static_cast<unsigned long long>(uart_dec.decoded_count),
                  static_cast<unsigned>(top->gpio_out),
                  static_cast<unsigned>(top->gpio_in),
                  static_cast<unsigned long long>(top->mon_clint_reads),
                  static_cast<unsigned long long>(top->mon_clint_writes),
                  static_cast<unsigned long long>(top->mon_plic_reads),
                  static_cast<unsigned long long>(top->mon_plic_writes),
                  static_cast<unsigned long long>(irq_rises),
                  static_cast<unsigned long long>(irq_cycles),
                  static_cast<unsigned long long>(chk.apb_coupled),
                  static_cast<unsigned long long>(top->mon_apb_writes));
    }
  }

  if (microbench_chk) {
    if (!verify_microbench_uart(uart_dec.decoded_text)) {
      ok = false;
    } else {
      std::printf("[MICROBENCH_SOC] PASS: 10/10 sub-benchmarks Passed + 'MicroBench PASS' decoded from real 8N1 uart_tx (%llu/%zu bytes, 0 framing err)\n",
                  static_cast<unsigned long long>(uart_dec.decoded_count),
                  uart_dec.expected.size());
    }
  }

  if (vga_change_chk) {
    const bool ps2_ok  = (ps2_drv.bytes_sent > 0u);
    const bool sync_ok = (top->mon_fb_syncs >= 2u);
    const bool nz_ok   = (vga_mon.have_first_nz && vga_mon.last_nz > 0u);
    const bool chg_ok  = (vga_mon.first_nz_hash != vga_mon.last_hash) &&
                         (vga_mon.unique_nz_hashes.size() >= 2u);
    if (!ps2_ok || !sync_ok || !nz_ok || !chg_ok) {
      std::fprintf(stderr,
                   "VGA_HASH_CHANGE FAIL: ps2_sent=%llu fb_syncs=%u pin_frames=%llu "
                   "first_nz=(%u px @ fb_sync=%u, hash=0x%016llx) last=(%u px, hash=0x%016llx) unique=%zu\n",
                   static_cast<unsigned long long>(ps2_drv.bytes_sent),
                   static_cast<unsigned>(top->mon_fb_syncs),
                   static_cast<unsigned long long>(vga_mon.complete_frames),
                   vga_mon.first_nz_pixels, vga_mon.first_nz_fb_sync,
                   static_cast<unsigned long long>(vga_mon.first_nz_hash),
                   vga_mon.last_nz,
                   static_cast<unsigned long long>(vga_mon.last_hash),
                   vga_mon.unique_nz_hashes.size());
      ok = false;
    } else {
      std::printf("[VGA_PIN_HASH] PASS: ps2_11bit_sent=%llu fb_syncs=%u vga_pin_frames=%llu "
                  "first_nz=(%u/%u px @ fb_sync=%u, hash=0x%016llx) -> last=(%u/%u px, hash=0x%016llx) "
                  "unique_nonzero_hashes=%zu\n",
                  static_cast<unsigned long long>(ps2_drv.bytes_sent),
                  static_cast<unsigned>(top->mon_fb_syncs),
                  static_cast<unsigned long long>(vga_mon.complete_frames),
                  vga_mon.first_nz_pixels, kVgaPixels, vga_mon.first_nz_fb_sync,
                  static_cast<unsigned long long>(vga_mon.first_nz_hash),
                  vga_mon.last_nz, kVgaPixels,
                  static_cast<unsigned long long>(vga_mon.last_hash),
                  vga_mon.unique_nz_hashes.size());
      if (!vga_mon.sync_hashes.empty()) {
        std::printf("[VGA_PIN_TIMELINE]");
        for (const auto& kv : vga_mon.sync_hashes) {
          std::printf(" f%u=0x%016llx", kv.first, static_cast<unsigned long long>(kv.second));
        }
        std::printf("\n");
      }
    }
  }

  if (ok) {
    std::printf("YSYXSOC TAPEOUT PASS: pc=0x%08x a0=%u cycles=%llu fsbl=(%s:%zuB@%llu) "
                "uart8n1=(%llu/%zuB,edges=%llu,ferr=%llu) ps2=%llu "
                "flash_rd=%llu psram=(R=%llu W=%llu) apb=(R=%llu W=%llu coupled=%llu) "
                "axi=(checks=%llu violations=%llu AR=%llu R=%llu AW=%llu W=%llu B=%llu ar_bursts=%llu aw_bursts=%llu coupled_aw_w=%llu)\n",
                halt_pc, exit_a0,
                static_cast<unsigned long long>(g_cycles),
                verify_fsbl ? (fsbl_verified ? "PASS" : "FAIL") : "SKIP",
                fsbl_payload,
                static_cast<unsigned long long>(fsbl_cycles),
                static_cast<unsigned long long>(uart_dec.decoded_count),
                uart_dec.expected.size(),
                static_cast<unsigned long long>(uart_dec.tx_edges),
                static_cast<unsigned long long>(uart_dec.framing_errors),
                static_cast<unsigned long long>(ps2_drv.bytes_sent),
                static_cast<unsigned long long>(top->mon_flash_xip_reads),
                static_cast<unsigned long long>(top->mon_psram_reads),
                static_cast<unsigned long long>(top->mon_psram_writes),
                static_cast<unsigned long long>(top->mon_apb_reads),
                static_cast<unsigned long long>(top->mon_apb_writes),
                static_cast<unsigned long long>(chk.apb_coupled),
                static_cast<unsigned long long>(chk.checks),
                static_cast<unsigned long long>(chk.violations),
                static_cast<unsigned long long>(chk.ar_handshakes),
                static_cast<unsigned long long>(chk.r_handshakes),
                static_cast<unsigned long long>(chk.aw_handshakes),
                static_cast<unsigned long long>(chk.w_handshakes),
                static_cast<unsigned long long>(chk.b_handshakes),
                static_cast<unsigned long long>(chk.ar_bursts),
                static_cast<unsigned long long>(chk.aw_bursts),
                static_cast<unsigned long long>(chk.coupled_aw_w));
  } else {
    std::fprintf(stderr,
                 "YSYXSOC TAPEOUT FAIL: halted=%d early=%d pc=0x%08x a0=0x%08x cycles=%llu "
                 "axi_failed=%d violations=%llu fsbl_failed=%d uart_failed=%d\n",
                 halted ? 1 : 0, stopped_early ? 1 : 0, halt_pc, exit_a0,
                 static_cast<unsigned long long>(g_cycles),
                 axi_failed ? 1 : 0,
                 static_cast<unsigned long long>(chk.violations),
                 fsbl_failed ? 1 : 0,
                 uart_dec.failed ? 1 : 0);
  }

  top->final();
  delete top;
  delete ctx;
  return ok ? 0 : 1;
}
