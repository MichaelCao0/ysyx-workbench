// Verilator Simulation Harness for RV32IMAC + Sv32 + PLIC Linux Processor (Vrv32imac_linux)
// Features:
// - 128 MiB DRAM (0x8000_0000 .. 0x87FF_FFFF, DTB exposes 64 MiB), 0-wait-state AXI4 slave
// - SiFive Test Finisher (0x0010_0000: 0x5555=PASS, 0x7777=RESET, 0x3333=FAIL)
// - NS16550A UART (0x1000_0000, PLIC IRQ 10 wired into RTL PLIC, prompt-synced --uart-rx)
// - Live instruction-by-instruction DiffTest (--diff=riscv32-linux-nemu-so) incl. async IRQs
// - --tohost=<hex>, --max-inst=<N>, --max-cycles=<N>, --perf
#include "Vrv32imac_top.h"
#include "verilated.h"

#include <cassert>
#include <chrono>
#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <string>
#include <vector>

// =========================================================================
// Memory & Platform Constants
// =========================================================================
static constexpr uint32_t RAM_BASE      = 0x80000000u;
static constexpr uint32_t RAM_SIZE      = 0x08000000u; // 128 MiB (matches NEMU CONFIG_MSIZE)
static constexpr uint32_t FINISHER_BASE = 0x00100000u;
static constexpr uint32_t FINISHER_SIZE = 0x00001000u;
static constexpr uint32_t UART_BASE     = 0x10000000u;
static constexpr uint32_t UART_SIZE     = 0x00000100u;

static constexpr uint16_t FINISHER_FAIL  = 0x3333u;
static constexpr uint16_t FINISHER_PASS  = 0x5555u;
static constexpr uint16_t FINISHER_RESET = 0x7777u;

static std::vector<uint8_t> g_ram;

static bool g_halted = false;
static int  g_exit_code = 0;
static uint32_t g_halt_pc = 0;
static uint64_t g_total_insts = 0;
static uint64_t g_total_cycles = 0;
static uint64_t g_prompt_inst = 0;

// =========================================================================
// NS16550A UART Model (wired to RTL PLIC IRQ 10)
// =========================================================================
struct Uart16550 {
  uint8_t ier = 0;
  uint8_t fcr = 0;
  uint8_t lcr = 0;
  uint8_t mcr = 0;
  uint8_t scr = 0;
  uint8_t dll = 1;
  uint8_t dlm = 0;
  bool thre_ip = false;

  static constexpr int RX_CAP = 1024;
  uint8_t rx_buf[RX_CAP] = {};
  int rx_head = 0, rx_tail = 0, rx_count = 0;

  std::string rx_script;
  std::string rx_prompt = " # ";
  size_t rx_pos = 0;
  bool rx_raw = false;
  bool rx_armed = false;
  bool rx_line_cont = false;
  uint32_t rx_delay = 0;
  std::string tx_tail;
  bool prompt_logged = false;

  void set_script(const std::string &raw, bool raw_mode) {
    rx_raw = raw_mode;
    rx_script.clear();
    for (size_t i = 0; i < raw.size(); i++) {
      if (raw[i] == '\\' && i + 1 < raw.size()) {
        char nx = raw[i + 1];
        if (nx == 'n')      { rx_script.push_back('\n'); i++; continue; }
        if (nx == 'r')      { rx_script.push_back('\r'); i++; continue; }
        if (nx == 't')      { rx_script.push_back('\t'); i++; continue; }
        if (nx == '\\')     { rx_script.push_back('\\'); i++; continue; }
      }
      rx_script.push_back(raw[i]);
    }
    rx_pos = 0;
    rx_armed = false;
    rx_line_cont = false;
    rx_delay = 0;
  }

  void rx_push(uint8_t ch) {
    if (rx_count >= RX_CAP) return;
    rx_buf[rx_tail] = ch;
    rx_tail = (rx_tail + 1) % RX_CAP;
    rx_count++;
  }

  uint8_t rx_pop() {
    if (rx_count == 0) return 0;
    uint8_t ch = rx_buf[rx_head];
    rx_head = (rx_head + 1) % RX_CAP;
    rx_count--;
    return ch;
  }

  bool irq_level() const {
    bool rx_irq = ((ier & 0x01u) != 0) && (rx_count > 0);
    bool tx_irq = ((ier & 0x02u) != 0) && thre_ip;
    return rx_irq || tx_irq;
  }

  void feed_next_line() {
    while (rx_pos < rx_script.size() && rx_count < RX_CAP) {
      uint8_t c = static_cast<uint8_t>(rx_script[rx_pos++]);
      rx_push(c);
      if (!rx_raw && c == '\n') {
        rx_line_cont = false;
        return;
      }
    }
    if (!rx_raw && rx_pos < rx_script.size()) {
      rx_line_cont = true;
    } else {
      rx_line_cont = false;
    }
  }

  void on_tx(uint8_t ch) {
    std::putchar(ch);
    std::fflush(stdout);
    if (!rx_prompt.empty()) {
      tx_tail.push_back(static_cast<char>(ch));
      if (tx_tail.size() > rx_prompt.size()) {
        tx_tail.erase(0, tx_tail.size() - rx_prompt.size());
      }
      if (tx_tail == rx_prompt) {
        if (!prompt_logged) {
          prompt_logged = true;
          g_prompt_inst = g_total_insts;
          std::fprintf(stderr,
                       "\n[Vrv32imac_linux] Shell prompt '%s' reached at %" PRIu64 " insts (%" PRIu64 " cycles)\n",
                       rx_prompt.c_str(), g_total_insts, g_total_cycles);
        }
        if (!rx_script.empty() && !rx_raw && rx_pos < rx_script.size()) {
          rx_armed = true;
          rx_delay = 4096;
        }
      }
    }
  }

  void tick() {
    if (rx_raw) {
      // Feed incrementally respecting RX_CAP, independent of IER.ERBFI (supports polled RX)
      if (!rx_script.empty() && rx_pos < rx_script.size() && rx_count < RX_CAP) {
        feed_next_line();
      }
    } else if (rx_line_cont) {
      if (rx_count < RX_CAP) {
        feed_next_line();
      }
    } else if (rx_armed) {
      if (rx_delay > 0) {
        rx_delay--;
      } else {
        rx_armed = false;
        feed_next_line();
      }
    }
  }

  void write_reg(uint32_t offset, uint8_t val) {
    uint32_t reg = offset & 7u;
    bool dlab = (lcr & 0x80u) != 0;
    switch (reg) {
      case 0:
        if (dlab) {
          dll = val;
        } else {
          if (mcr & 0x10u) rx_push(val);
          else             on_tx(val);
          thre_ip = true;
        }
        break;
      case 1:
        if (dlab) {
          dlm = val;
        } else {
          uint8_t old_ier = ier;
          ier = val & 0x0fu;
          if (!(old_ier & 0x02u) && (ier & 0x02u)) thre_ip = true;
        }
        break;
      case 2:
        fcr = val;
        if (val & 0x02u) rx_head = rx_tail = rx_count = 0;
        break;
      case 3: lcr = val; break;
      case 4: mcr = val & 0x1fu; break;
      case 7: scr = val; break;
      default: break;
    }
  }

  uint8_t read_reg(uint32_t offset) {
    uint32_t reg = offset & 7u;
    bool dlab = (lcr & 0x80u) != 0;
    switch (reg) {
      case 0: return dlab ? dll : rx_pop();
      case 1: return dlab ? dlm : ier;
      case 2: {
        uint8_t fifo_bits = (fcr & 0x01u) ? 0xc0u : 0x00u;
        if ((ier & 0x01u) && rx_count > 0) return fifo_bits | 0x04u;
        if ((ier & 0x02u) && thre_ip) {
          thre_ip = false;
          return fifo_bits | 0x02u;
        }
        return fifo_bits | 0x01u;
      }
      case 3: return lcr;
      case 4: return mcr;
      case 5: return 0x60u | (rx_count > 0 ? 0x01u : 0x00u);
      case 6:
        if (mcr & 0x10u) {
          return ((mcr & 0x02u) ? 0x10u : 0u) |
                 ((mcr & 0x01u) ? 0x20u : 0u) |
                 ((mcr & 0x04u) ? 0x40u : 0u) |
                 ((mcr & 0x08u) ? 0x80u : 0u);
        }
        return 0xb0u;
      case 7: return scr;
      default: return 0;
    }
  }
};

static Uart16550 g_uart;

// =========================================================================
// AXI4 Slave (RAM + Finisher + UART) with Strict AXI4 Protocol Checker
// and Optional --rand-delay Backpressure Stress Mode
// =========================================================================
struct Axi4Slave {
  bool     rand_delay = false;
  uint32_t rng_state  = 0x6d2b79f5u;
  uint64_t violations = 0;

  bool     r_active = false;
  uint32_t r_addr   = 0;
  uint8_t  r_len    = 0;
  uint8_t  r_beat   = 0;
  uint8_t  r_size   = 2;
  uint8_t  r_burst  = 1;
  uint8_t  r_id     = 0;
  uint8_t  r_wait   = 0;

  bool     w_active = false;
  uint32_t w_addr   = 0;
  uint8_t  w_len    = 0;
  uint8_t  w_beat   = 0;
  uint8_t  w_size   = 2;
  uint8_t  w_burst  = 1;
  uint8_t  w_id     = 0;
  uint8_t  w_resp   = 0;

  bool     b_active = false;
  uint8_t  b_id     = 0;
  uint8_t  b_resp   = 0;
  uint8_t  b_wait   = 0;

  uint32_t cur_rdata = 0;
  uint8_t  cur_rresp = 0;

  // Registered random ready signals + starvation guard counters
  bool     ar_ready_now = true;
  bool     aw_ready_now = true;
  bool     w_ready_now  = true;
  uint8_t  ar_stall_cnt = 0;
  uint8_t  aw_stall_cnt = 0;
  uint8_t  w_stall_cnt  = 0;

  // Protocol checker: VALID/payload stability trackers while !READY
  bool     ar_hold       = false;
  uint32_t ar_prev_addr  = 0;
  uint8_t  ar_prev_len   = 0;
  uint8_t  ar_prev_size  = 0;
  uint8_t  ar_prev_burst = 0;
  uint8_t  ar_prev_id    = 0;

  bool     aw_hold       = false;
  uint32_t aw_prev_addr  = 0;
  uint8_t  aw_prev_len   = 0;
  uint8_t  aw_prev_size  = 0;
  uint8_t  aw_prev_burst = 0;
  uint8_t  aw_prev_id    = 0;

  bool     w_hold        = false;
  uint32_t w_prev_data   = 0;
  uint8_t  w_prev_strb   = 0;
  uint8_t  w_prev_last   = 0;

  uint32_t next_rand() {
    uint32_t x = rng_state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    rng_state = x ? x : 0x6d2b79f5u;
    return rng_state;
  }

  uint8_t next_wait() {
    return rand_delay ? static_cast<uint8_t>(next_rand() & 3u) : 0u;
  }

  void report_violation(const char *msg, uint32_t a, uint32_t b = 0) {
    violations++;
    std::fprintf(stderr,
                 "[AXI4 PROTOCOL VIOLATION #%" PRIu64 "] cycle=%" PRIu64 " %s (a=0x%08x b=0x%08x)\n",
                 violations, g_total_cycles, msg, a, b);
  }

  void check_addr_channel(const char *ch, uint32_t addr, uint8_t len, uint8_t size, uint8_t burst) {
    if (burst == 3u) {
      report_violation(ch[0] == 'A' && ch[1] == 'R' ? "ARBURST reserved (2'b11)" : "AWBURST reserved (2'b11)",
                       addr, burst);
      return;
    }
    if (size > 2u) {
      report_violation(ch[0] == 'A' && ch[1] == 'R' ? "ARSIZE exceeds 4-byte bus width" : "AWSIZE exceeds 4-byte bus width",
                       addr, size);
      return;
    }
    if (burst == 0u && len > 15u) {
      report_violation("FIXED burst length > 16 beats", addr, len);
    }
    if (burst == 2u) {
      uint32_t beat_bytes = 1u << size;
      if ((addr & (beat_bytes - 1u)) != 0u ||
          !(len == 1u || len == 3u || len == 7u || len == 15u)) {
        report_violation("WRAP burst unaligned or illegal length", addr, (static_cast<uint32_t>(len) << 8) | size);
      }
    }
    if (burst == 1u) {
      uint32_t beat_bytes    = 1u << size;
      uint64_t start_4k      = static_cast<uint64_t>(addr) >> 12;
      uint64_t aligned_start = static_cast<uint64_t>(addr & ~(beat_bytes - 1u));
      uint64_t last_byte     = aligned_start + (static_cast<uint64_t>(len) + 1u) * beat_bytes - 1u;
      if ((last_byte >> 12) != start_4k) {
        report_violation(ch[0] == 'A' && ch[1] == 'R' ? "AR INCR burst crosses 4KB boundary" : "AW INCR burst crosses 4KB boundary",
                         addr, (static_cast<uint32_t>(len) << 8) | size);
      }
    }
  }

  void do_read(uint32_t addr, uint8_t size, uint32_t &out_data, uint8_t &out_resp) {
    (void)size;
    if (addr >= RAM_BASE && (addr - RAM_BASE) <= (RAM_SIZE - 4u)) {
      uint32_t off = (addr - RAM_BASE) & ~3u;
      uint32_t w = 0;
      std::memcpy(&w, &g_ram[off], 4);
      out_data = w;
      out_resp = 0; // OKAY
      return;
    }
    if (addr >= UART_BASE && addr < UART_BASE + UART_SIZE) {
      uint8_t b = g_uart.read_reg(addr - UART_BASE);
      out_data = static_cast<uint32_t>(b) << ((addr & 3u) * 8u);
      out_resp = 0;
      return;
    }
    if (addr >= FINISHER_BASE && addr < FINISHER_BASE + FINISHER_SIZE) {
      out_data = 0;
      out_resp = 0;
      return;
    }
    out_data = 0;
    out_resp = 2; // SLVERR (unmapped)
  }

  uint8_t do_write(uint32_t addr, uint32_t data, uint8_t wstrb) {
    if (addr >= RAM_BASE && (addr - RAM_BASE) <= (RAM_SIZE - 4u)) {
      uint32_t off = (addr - RAM_BASE) & ~3u;
      for (int i = 0; i < 4; i++) {
        if (wstrb & (1u << i)) {
          g_ram[off + i] = static_cast<uint8_t>((data >> (i * 8)) & 0xffu);
        }
      }
      return 0; // OKAY
    }
    if (addr >= UART_BASE && addr < UART_BASE + UART_SIZE) {
      uint32_t base_off = (addr - UART_BASE) & ~3u;
      for (int i = 0; i < 4; i++) {
        if ((wstrb & (1u << i)) && (base_off + static_cast<uint32_t>(i) < UART_SIZE)) {
          uint8_t b = static_cast<uint8_t>((data >> (i * 8)) & 0xffu);
          g_uart.write_reg(base_off + static_cast<uint32_t>(i), b);
        }
      }
      return 0;
    }
    if (addr >= FINISHER_BASE && addr < FINISHER_BASE + FINISHER_SIZE) {
      uint32_t off = addr - FINISHER_BASE;
      if (off == 0 && (wstrb & 0x03u) == 0x03u) {
        uint16_t cmd = static_cast<uint16_t>(data & 0xffffu);
        if (cmd == FINISHER_PASS || cmd == FINISHER_RESET) {
          g_halted = true;
          g_exit_code = 0;
        } else if (cmd == FINISHER_FAIL) {
          g_halted = true;
          int code = static_cast<int>(data >> 16);
          g_exit_code = code ? code : 1;
        }
      }
      return 0;
    }
    return 2; // SLVERR
  }

  bool cur_arready() const { return !r_active && (!rand_delay || ar_ready_now); }
  bool cur_rvalid()  const { return  r_active && (r_wait == 0); }
  bool cur_awready() const { return (!w_active && !b_active) && (!rand_delay || aw_ready_now); }
  bool cur_wready()  const { return  w_active && (!rand_delay || w_ready_now); }
  bool cur_bvalid()  const { return  b_active && (b_wait == 0); }

  // Drive combinational AXI slave outputs from current state before clock edge
  void drive_outputs(Vrv32imac_top *top) {
    top->io_master_arready = cur_arready() ? 1 : 0;
    top->io_master_rvalid  = cur_rvalid()  ? 1 : 0;
    top->io_master_rdata   = cur_rdata;
    top->io_master_rresp   = cur_rresp;
    top->io_master_rlast   = (r_active && (r_beat == r_len)) ? 1 : 0;
    top->io_master_rid     = r_id;

    top->io_master_awready = cur_awready() ? 1 : 0;
    top->io_master_wready  = cur_wready()  ? 1 : 0;
    top->io_master_bvalid  = cur_bvalid()  ? 1 : 0;
    top->io_master_bresp   = b_resp;
    top->io_master_bid     = b_id;
  }

  // Sample master inputs on rising clock edge, check AXI4 rules, and advance slave state
  void on_posedge(Vrv32imac_top *top) {
    const bool arready = cur_arready();
    const bool rvalid  = cur_rvalid();
    const bool awready = cur_awready();
    const bool wready  = cur_wready();
    const bool bvalid  = cur_bvalid();

    // -----------------------------------------------------------------------
    // 1. AXI4 Protocol Checks: VALID/payload stability while !READY
    // -----------------------------------------------------------------------
    if (ar_hold) {
      if (!top->io_master_arvalid) {
        report_violation("ARVALID deasserted before ARREADY", ar_prev_addr, 0);
      } else if (top->io_master_araddr  != ar_prev_addr ||
                 top->io_master_arlen   != ar_prev_len  ||
                 top->io_master_arsize  != ar_prev_size ||
                 top->io_master_arburst != ar_prev_burst||
                 top->io_master_arid    != ar_prev_id) {
        report_violation("AR payload mutated while !ARREADY", top->io_master_araddr, ar_prev_addr);
      }
    }
    if (aw_hold) {
      if (!top->io_master_awvalid) {
        report_violation("AWVALID deasserted before AWREADY", aw_prev_addr, 0);
      } else if (top->io_master_awaddr  != aw_prev_addr ||
                 top->io_master_awlen   != aw_prev_len  ||
                 top->io_master_awsize  != aw_prev_size ||
                 top->io_master_awburst != aw_prev_burst||
                 top->io_master_awid    != aw_prev_id) {
        report_violation("AW payload mutated while !AWREADY", top->io_master_awaddr, aw_prev_addr);
      }
    }
    if (w_hold) {
      if (!top->io_master_wvalid) {
        report_violation("WVALID deasserted before WREADY", w_prev_data, w_prev_strb);
      } else if (top->io_master_wdata != w_prev_data ||
                 top->io_master_wstrb != w_prev_strb ||
                 top->io_master_wlast != w_prev_last) {
        report_violation("W payload mutated while !WREADY", top->io_master_wdata, w_prev_data);
      }
    }

    // Check channel legality whenever VALID is asserted
    if (top->io_master_arvalid && !ar_hold) {
      check_addr_channel("AR", top->io_master_araddr, top->io_master_arlen,
                         top->io_master_arsize, top->io_master_arburst);
    }
    if (top->io_master_awvalid && !aw_hold) {
      check_addr_channel("AW", top->io_master_awaddr, top->io_master_awlen,
                         top->io_master_awsize, top->io_master_awburst);
    }

    // Capture handshakes before state mutation
    const bool ar_fire = arready && top->io_master_arvalid;
    const bool r_fire  = rvalid  && top->io_master_rready;
    const bool aw_fire = awready && top->io_master_awvalid;
    const bool w_fire  = wready  && top->io_master_wvalid;
    const bool b_fire  = bvalid  && top->io_master_bready;

    // Update hold trackers
    if (top->io_master_arvalid && !arready) {
      ar_hold       = true;
      ar_prev_addr  = top->io_master_araddr;
      ar_prev_len   = top->io_master_arlen;
      ar_prev_size  = top->io_master_arsize;
      ar_prev_burst = top->io_master_arburst;
      ar_prev_id    = top->io_master_arid;
    } else if (ar_fire || !top->io_master_arvalid) {
      ar_hold = false;
    }

    if (top->io_master_awvalid && !awready) {
      aw_hold       = true;
      aw_prev_addr  = top->io_master_awaddr;
      aw_prev_len   = top->io_master_awlen;
      aw_prev_size  = top->io_master_awsize;
      aw_prev_burst = top->io_master_awburst;
      aw_prev_id    = top->io_master_awid;
    } else if (aw_fire || !top->io_master_awvalid) {
      aw_hold = false;
    }

    if (top->io_master_wvalid && !wready) {
      w_hold      = true;
      w_prev_data = top->io_master_wdata;
      w_prev_strb = top->io_master_wstrb;
      w_prev_last = top->io_master_wlast;
    } else if (w_fire || !top->io_master_wvalid) {
      w_hold = false;
    }

    // -----------------------------------------------------------------------
    // 2. Advance AXI4 Channels
    // -----------------------------------------------------------------------
    // Read channel
    if (r_active && r_wait > 0) {
      r_wait--;
    } else if (r_fire) {
      if (r_beat == r_len) {
        r_active = false;
      } else {
        r_beat++;
        if (r_burst == 1u) {
          uint32_t beat_bytes = 1u << r_size;
          r_addr = (r_addr & ~(beat_bytes - 1u)) + beat_bytes;
        }
        do_read(r_addr, r_size, cur_rdata, cur_rresp);
        r_wait = next_wait();
      }
    }
    if (ar_fire) {
      r_active = true;
      r_addr   = top->io_master_araddr;
      r_len    = top->io_master_arlen;
      r_size   = top->io_master_arsize;
      r_burst  = top->io_master_arburst;
      r_id     = top->io_master_arid;
      r_beat   = 0;
      do_read(r_addr, r_size, cur_rdata, cur_rresp);
      r_wait   = next_wait();
    }

    // Write response channel
    if (b_active && b_wait > 0) {
      b_wait--;
    } else if (b_fire) {
      b_active = false;
    }

    // Write data channel
    if (w_fire) {
      // Strict WLAST check
      const bool expect_wlast = (w_beat == w_len);
      if ((top->io_master_wlast != 0) != expect_wlast) {
        report_violation("WLAST mismatch against AWLEN beat count",
                         (static_cast<uint32_t>(w_beat) << 8) | w_len,
                         top->io_master_wlast);
      }

      // Strict WSTRB lane legality check against AWSIZE/AWADDR (AXI4 §A3.4.3)
      if (w_size <= 2u) {
        const uint32_t beat_bytes    = 1u << w_size;
        const uint32_t bus_base      = w_addr & ~3u;
        const uint32_t lower_lane    = w_addr - bus_base;
        const uint32_t container_end = (w_addr & ~(beat_bytes - 1u)) + beat_bytes - 1u;
        const uint32_t upper_lane    = container_end - bus_base;
        uint8_t valid_lane_mask = 0;
        for (uint32_t lane = lower_lane; lane <= upper_lane && lane < 4u; lane++) {
          valid_lane_mask |= static_cast<uint8_t>(1u << lane);
        }
        if ((top->io_master_wstrb & ~valid_lane_mask) != 0u) {
          report_violation("WSTRB asserts byte lane outside AWSIZE/AWADDR container",
                           w_addr, (static_cast<uint32_t>(top->io_master_wstrb) << 8) |
                                   (static_cast<uint32_t>(valid_lane_mask) << 4) | w_size);
        }
      }

      uint8_t resp = do_write(w_addr, top->io_master_wdata, top->io_master_wstrb);
      if (resp != 0) w_resp = resp;
      if (expect_wlast) {
        w_active = false;
        b_active = true;
        b_id     = w_id;
        b_resp   = w_resp;
        b_wait   = next_wait();
      } else {
        w_beat++;
        if (w_burst == 1u) {
          uint32_t beat_bytes = 1u << w_size;
          w_addr = (w_addr & ~(beat_bytes - 1u)) + beat_bytes;
        }
      }
    }

    // Write address channel
    if (aw_fire) {
      w_active = true;
      w_addr   = top->io_master_awaddr;
      w_len    = top->io_master_awlen;
      w_size   = top->io_master_awsize;
      w_burst  = top->io_master_awburst;
      w_id     = top->io_master_awid;
      w_beat   = 0;
      w_resp   = 0;
    }

    // -----------------------------------------------------------------------
    // 3. Random Backpressure Generation for Next Cycle (bounded stall <= 3)
    // -----------------------------------------------------------------------
    if (rand_delay) {
      if (ar_hold && ar_stall_cnt >= 3u) {
        ar_ready_now = true;
        ar_stall_cnt = 0;
      } else {
        ar_ready_now = (next_rand() & 1u) != 0u;
        ar_stall_cnt = (ar_hold && !ar_ready_now) ? static_cast<uint8_t>(ar_stall_cnt + 1u) : 0u;
      }

      if (aw_hold && aw_stall_cnt >= 3u) {
        aw_ready_now = true;
        aw_stall_cnt = 0;
      } else {
        aw_ready_now = (next_rand() & 1u) != 0u;
        aw_stall_cnt = (aw_hold && !aw_ready_now) ? static_cast<uint8_t>(aw_stall_cnt + 1u) : 0u;
      }

      if (w_hold && w_stall_cnt >= 3u) {
        w_ready_now = true;
        w_stall_cnt = 0;
      } else {
        w_ready_now = (next_rand() & 1u) != 0u;
        w_stall_cnt = (w_hold && !w_ready_now) ? static_cast<uint8_t>(w_stall_cnt + 1u) : 0u;
      }
    }
  }
};

// =========================================================================
// Live DiffTest Interface (riscv32-linux-nemu-so)
// =========================================================================
enum { DIFFTEST_TO_DUT = 0, DIFFTEST_TO_REF = 1 };

struct DiffCPUState {
  uint32_t gpr[32];
  uint32_t pc;
};

using fn_init_t       = void (*)(int);
using fn_memcpy_t     = void (*)(uint32_t, void *, size_t, bool);
using fn_regcpy_t     = void (*)(void *, bool);
using fn_exec_t       = void (*)(uint64_t);
using fn_raise_intr_t = void (*)(uint32_t);

struct DiffTest {
  bool enabled = false;
  void *handle = nullptr;
  fn_init_t       init       = nullptr;
  fn_memcpy_t     memcpy_fn  = nullptr;
  fn_regcpy_t     regcpy     = nullptr;
  fn_exec_t       exec       = nullptr;
  fn_raise_intr_t raise_intr = nullptr;
  uint64_t checked_insts     = 0;
  uint64_t skipped_insts     = 0;
  uint64_t synced_irqs       = 0;

  void open(const char *so_path, const std::vector<uint8_t> &img) {
    handle = dlopen(so_path, RTLD_LAZY);
    if (!handle) {
      std::fprintf(stderr, "ERROR: dlopen(%s) failed: %s\n", so_path, dlerror());
      std::exit(1);
    }
    init       = reinterpret_cast<fn_init_t>(dlsym(handle, "difftest_init"));
    memcpy_fn  = reinterpret_cast<fn_memcpy_t>(dlsym(handle, "difftest_memcpy"));
    regcpy     = reinterpret_cast<fn_regcpy_t>(dlsym(handle, "difftest_regcpy"));
    exec       = reinterpret_cast<fn_exec_t>(dlsym(handle, "difftest_exec"));
    raise_intr = reinterpret_cast<fn_raise_intr_t>(dlsym(handle, "difftest_raise_intr"));
    if (!init || !memcpy_fn || !regcpy || !exec || !raise_intr) {
      std::fprintf(stderr,
                   "ERROR: missing difftest symbols in %s (init=%p memcpy=%p regcpy=%p exec=%p raise_intr=%p)\n",
                   so_path, reinterpret_cast<void *>(init), reinterpret_cast<void *>(memcpy_fn),
                   reinterpret_cast<void *>(regcpy), reinterpret_cast<void *>(exec),
                   reinterpret_cast<void *>(raise_intr));
      std::exit(1);
    }

    init(0);
    memcpy_fn(RAM_BASE, const_cast<uint8_t *>(img.data()), img.size(), DIFFTEST_TO_REF);
    enabled = true;
  }

  static void extract_dut(Vrv32imac_top *top, uint32_t next_pc, DiffCPUState &dut) {
    for (int i = 0; i < 32; i++) {
      dut.gpr[i] = top->dbg_gpr_flat[i];
    }
    dut.gpr[0] = 0;
    dut.pc = next_pc;
  }

  bool step_commit(Vrv32imac_top *top) {
    DiffCPUState dut{};
    extract_dut(top, top->dbg_commit_next_pc, dut);

    if (top->dbg_commit_skip_diff) {
      regcpy(&dut, DIFFTEST_TO_REF);
      skipped_insts++;
      return true;
    }

    exec(1);

    if (top->dbg_commit_sync_rd_diff) {
      // NEMU updated its internal CSR state; verify PC and all 31 non-rd GPRs
      // BEFORE syncing ONLY rd into REF.
      DiffCPUState ref{};
      regcpy(&ref, DIFFTEST_TO_DUT);
      const uint32_t inst = top->dbg_commit_inst;
      const uint32_t rd   = (inst >> 7) & 0x1fu;
      if (ref.pc != dut.pc) {
        std::fprintf(stderr,
          "[DIFFTEST MISMATCH on sync_rd PC] inst=%" PRIu64 " pc=0x%08x raw=0x%08x priv=%u satp=0x%08x\n"
          "  DUT next_pc=0x%08x  REF next_pc=0x%08x\n",
          g_total_insts, top->dbg_commit_pc, inst,
          (unsigned)top->dbg_priv, top->dbg_satp, dut.pc, ref.pc);
        return false;
      }
      for (int i = 1; i < 32; i++) {
        if (static_cast<uint32_t>(i) == rd) continue;
        if (ref.gpr[i] != dut.gpr[i]) {
          std::fprintf(stderr,
            "[DIFFTEST MISMATCH on sync_rd GPR] inst=%" PRIu64 " pc=0x%08x raw=0x%08x rd=x%u priv=%u satp=0x%08x\n"
            "  x%02d: DUT=0x%08x  REF=0x%08x\n",
            g_total_insts, top->dbg_commit_pc, inst, rd,
            (unsigned)top->dbg_priv, top->dbg_satp, i, dut.gpr[i], ref.gpr[i]);
          return false;
        }
      }
      if (rd != 0) {
        ref.gpr[rd] = dut.gpr[rd];
        regcpy(&ref, DIFFTEST_TO_REF);
      }
      checked_insts++;
      return true;
    }

    DiffCPUState ref{};
    regcpy(&ref, DIFFTEST_TO_DUT);
    checked_insts++;

    if (ref.pc != dut.pc) {
      std::fprintf(stderr,
        "[DIFFTEST MISMATCH PC] inst=%" PRIu64 " pc=0x%08x raw=0x%08x trapped=%u cause=0x%08x priv=%u satp=0x%08x\n"
        "  DUT next_pc=0x%08x  REF next_pc=0x%08x\n",
        g_total_insts, top->dbg_commit_pc, top->dbg_commit_inst,
        (unsigned)top->dbg_commit_trapped, top->dbg_commit_trap_cause,
        (unsigned)top->dbg_priv, top->dbg_satp, dut.pc, ref.pc);
      for (int i = 0; i < 32; i++) {
        if (ref.gpr[i] != dut.gpr[i]) {
          std::fprintf(stderr, "  x%02d: DUT=0x%08x REF=0x%08x\n", i, dut.gpr[i], ref.gpr[i]);
        }
      }
      return false;
    }

    for (int i = 1; i < 32; i++) {
      if (ref.gpr[i] != dut.gpr[i]) {
        std::fprintf(stderr,
          "[DIFFTEST MISMATCH GPR] inst=%" PRIu64 " pc=0x%08x raw=0x%08x next_pc=0x%08x priv=%u satp=0x%08x\n"
          "  x%02d: DUT=0x%08x  REF=0x%08x\n",
          g_total_insts, top->dbg_commit_pc, top->dbg_commit_inst, dut.pc,
          (unsigned)top->dbg_priv, top->dbg_satp, i, dut.gpr[i], ref.gpr[i]);
        return false;
      }
    }
    return true;
  }

  bool step_intr(Vrv32imac_top *top) {
    DiffCPUState ref_before{};
    regcpy(&ref_before, DIFFTEST_TO_DUT);
    if (ref_before.pc != top->dbg_commit_intr_pc) {
      std::fprintf(stderr,
        "[DIFFTEST MISMATCH INTR EPC] inst=%" PRIu64 " cause=0x%08x DUT epc=0x%08x REF pc=0x%08x\n",
        g_total_insts, top->dbg_commit_intr_cause, top->dbg_commit_intr_pc, ref_before.pc);
      return false;
    }
    raise_intr(top->dbg_commit_intr_cause);
    DiffCPUState ref_after{};
    regcpy(&ref_after, DIFFTEST_TO_DUT);
    synced_irqs++;
    if (ref_after.pc != top->dbg_commit_intr_target) {
      std::fprintf(stderr,
        "[DIFFTEST MISMATCH INTR TARGET] inst=%" PRIu64 " cause=0x%08x DUT target=0x%08x REF target=0x%08x\n",
        g_total_insts, top->dbg_commit_intr_cause, top->dbg_commit_intr_target, ref_after.pc);
      return false;
    }
    return true;
  }
};

// =========================================================================
// Main Simulation Loop
// =========================================================================
int main(int argc, char **argv) {
  std::string img_path;
  std::string diff_path;
  std::string uart_rx_script;
  std::string uart_prompt = " # ";
  bool uart_rx_raw = false;
  bool rand_delay = false;
  uint32_t rand_seed = 0x6d2b79f5u;
  uint32_t tohost_addr = 0;
  uint64_t max_inst = 0;
  uint64_t max_cycles = 0;
  bool show_perf = false;

  for (int i = 1; i < argc; i++) {
    std::string arg = argv[i];
    if (arg.rfind("--diff=", 0) == 0) {
      diff_path = arg.substr(7);
    } else if (arg == "--diff" && i + 1 < argc) {
      diff_path = argv[++i];
    } else if (arg.rfind("--uart-rx=", 0) == 0) {
      uart_rx_script = arg.substr(10);
    } else if (arg == "--uart-rx" && i + 1 < argc) {
      uart_rx_script = argv[++i];
    } else if (arg.rfind("--uart-prompt=", 0) == 0) {
      uart_prompt = arg.substr(14);
    } else if (arg == "--uart-prompt" && i + 1 < argc) {
      uart_prompt = argv[++i];
    } else if (arg == "--uart-rx-raw") {
      uart_rx_raw = true;
    } else if (arg == "--rand-delay") {
      rand_delay = true;
    } else if (arg.rfind("--rand-seed=", 0) == 0) {
      rand_seed = static_cast<uint32_t>(std::strtoul(arg.substr(12).c_str(), nullptr, 0));
    } else if (arg.rfind("--tohost=", 0) == 0) {
      tohost_addr = static_cast<uint32_t>(std::strtoul(arg.substr(9).c_str(), nullptr, 0));
    } else if (arg.rfind("--max-inst=", 0) == 0) {
      max_inst = std::strtoull(arg.substr(11).c_str(), nullptr, 0);
    } else if (arg.rfind("--max-cycles=", 0) == 0) {
      max_cycles = std::strtoull(arg.substr(13).c_str(), nullptr, 0);
    } else if (arg == "--perf") {
      show_perf = true;
    } else if (arg == "-b" || arg.rfind("--log=", 0) == 0) {
      // Ignore NEMU-compatible batch/log flags
    } else if (!arg.empty() && arg[0] != '-') {
      img_path = arg;
    }
  }

  if (img_path.empty()) {
    std::fprintf(stderr, "Usage: %s [options] <image.bin>\n"
                         "  --diff=<nemu.so>      Enable live DiffTest\n"
                         "  --uart-rx=<script>    Prompt-synced UART RX script\n"
                         "  --uart-prompt=<str>   Prompt suffix for UART RX sync (default: \" # \")\n"
                         "  --uart-rx-raw         Raw UART RX mode (incremental, works without IER.ERBFI)\n"
                         "  --rand-delay          Enable random AXI4 backpressure stress testing\n"
                         "  --rand-seed=<N>       PRNG seed for --rand-delay\n"
                         "  --tohost=<addr>       Halt on non-zero store to physical tohost\n"
                         "  --max-inst=<N>        Stop after N retired instructions\n"
                         "  --max-cycles=<N>      Stop after N clock cycles\n"
                         "  --perf                Print performance statistics\n",
                 argv[0]);
    return 1;
  }

  // Load binary image into RAM
  g_ram.assign(RAM_SIZE, 0);
  FILE *fp = std::fopen(img_path.c_str(), "rb");
  if (!fp) {
    std::fprintf(stderr, "ERROR: cannot open image %s\n", img_path.c_str());
    return 1;
  }
  std::fseek(fp, 0, SEEK_END);
  long fsz = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (fsz <= 0 || static_cast<uint64_t>(fsz) > RAM_SIZE) {
    std::fprintf(stderr, "ERROR: invalid image size %ld\n", fsz);
    std::fclose(fp);
    return 1;
  }
  std::vector<uint8_t> img_buf(static_cast<size_t>(fsz));
  if (std::fread(img_buf.data(), 1, img_buf.size(), fp) != img_buf.size()) {
    std::fprintf(stderr, "ERROR: short read on %s\n", img_path.c_str());
    std::fclose(fp);
    return 1;
  }
  std::fclose(fp);
  std::memcpy(g_ram.data(), img_buf.data(), img_buf.size());

  g_uart.rx_prompt = uart_prompt;
  if (!uart_rx_script.empty()) {
    g_uart.set_script(uart_rx_script, uart_rx_raw);
  }

  DiffTest diff;
  if (!diff_path.empty()) {
    diff.open(diff_path.c_str(), img_buf);
  }

  Vrv32imac_top *top = new Vrv32imac_top();
  Axi4Slave axi;
  axi.rand_delay = rand_delay;
  axi.rng_state  = rand_seed ? rand_seed : 0x6d2b79f5u;

  // Reset sequence (4 cycles)
  top->reset = 1;
  top->clock = 0;
  top->io_ext_irq = 0;
  axi.drive_outputs(top);
  for (int i = 0; i < 4; i++) {
    top->clock = 0; top->eval();
    top->clock = 1; top->eval();
  }
  top->clock = 0;
  top->reset = 0;
  top->eval();

  auto t_start = std::chrono::steady_clock::now();
  bool diff_failed = false;
  bool limit_reached = false;

  while (!g_halted && !diff_failed && axi.violations == 0) {
    // Drive external IRQ (UART -> PLIC IRQ 10 -> bit 10, note io_ext_irq is [31:1] so bit index 9 in Verilator 0-based!)
    // Verilator maps [31:1] to bits [30:0], so IRQ 10 is bit (10 - 1) = 9!
    top->io_ext_irq = g_uart.irq_level() ? (1u << 9) : 0u;
    axi.drive_outputs(top);

    // Rising edge
    top->clock = 0;
    top->eval();
    axi.on_posedge(top);
    if (axi.violations > 0) {
      break;
    }
    top->clock = 1;
    top->eval();
    g_total_cycles++;

    // Periodic UART scripted feed
    g_uart.tick();

    // Check ordered post-WB commit / interrupt tap
    if (top->dbg_commit_intr_valid) {
      if (diff.enabled) {
        if (!diff.step_intr(top)) {
          diff_failed = true;
          break;
        }
      }
    } else if (top->dbg_commit_valid) {
      g_total_insts++;
      g_halt_pc = top->dbg_commit_pc;

      if (tohost_addr != 0 && top->dbg_commit_store_valid &&
          top->dbg_commit_store_paddr == tohost_addr &&
          top->dbg_commit_store_wdata != 0) {
        uint32_t v = top->dbg_commit_store_wdata;
        g_halted = true;
        g_exit_code = (v == 1u) ? 0 : static_cast<int>(v >> 1);
      }

      if (diff.enabled && !g_halted) {
        if (!diff.step_commit(top)) {
          diff_failed = true;
          break;
        }
      }

      if (max_inst > 0 && g_total_insts >= max_inst) {
        limit_reached = true;
        break;
      }
    }

    if (max_cycles > 0 && g_total_cycles >= max_cycles) {
      limit_reached = true;
      break;
    }
  }

  auto t_end = std::chrono::steady_clock::now();
  double elapsed_s = std::chrono::duration<double>(t_end - t_start).count();

  if (axi.violations > 0) {
    std::fprintf(stderr, "[Vrv32imac_linux] AXI4 PROTOCOL CHECK FAIL (violations=%" PRIu64 ") at inst=%" PRIu64 " cycles=%" PRIu64 "\n",
                 axi.violations, g_total_insts, g_total_cycles);
    delete top;
    return 3;
  }

  if (diff_failed) {
    std::fprintf(stderr, "[Vrv32imac_linux] DIFFTEST FAIL at inst=%" PRIu64 " cycles=%" PRIu64 "\n",
                 g_total_insts, g_total_cycles);
    delete top;
    return 2;
  }

  if (limit_reached && !g_halted) {
    std::fprintf(stderr,
      "[Vrv32imac_linux] MAX LIMIT REACHED: insts=%" PRIu64 " cycles=%" PRIu64
      " diff_checked=%" PRIu64 " diff_skipped=%" PRIu64 " diff_irqs=%" PRIu64
      " priv=%u satp=0x%08x pc=0x%08x wall=%.2fs\n",
      g_total_insts, g_total_cycles, diff.checked_insts, diff.skipped_insts, diff.synced_irqs,
      (unsigned)top->dbg_priv, top->dbg_satp, g_halt_pc, elapsed_s);
  } else {
    std::fprintf(stderr, "[Vrv32imac_linux] %s (code=%d) at pc=0x%08x\n",
                 g_exit_code == 0 ? "HIT GOOD TRAP" : "HIT BAD TRAP", g_exit_code, g_halt_pc);
  }

  if (show_perf) {
    double ipc = g_total_cycles ? (double)g_total_insts / (double)g_total_cycles : 0.0;
    double khz = elapsed_s > 0.0 ? ((double)g_total_cycles / elapsed_s / 1000.0) : 0.0;
    double kips = elapsed_s > 0.0 ? ((double)g_total_insts / elapsed_s / 1000.0) : 0.0;
    uint64_t itlb_tot = top->perf_itlb_hits + top->perf_itlb_misses;
    uint64_t dtlb_tot = top->perf_dtlb_hits + top->perf_dtlb_misses;
    uint64_t ic_tot   = top->perf_icache_hits + top->perf_icache_misses;
    uint64_t dc_tot   = top->perf_dcache_hits + top->perf_dcache_misses;
    std::fprintf(stderr,
      "[PERF] cycles=%" PRIu64 " insts=%" PRIu64 " IPC=%.4f CPI=%.4f wall=%.2fs sim=%.1f kHz (%.1f kIPS)\n"
      "[PERF] I-TLB: hits=%" PRIu64 " misses=%" PRIu64 " (%.2f%%) | D-TLB: hits=%" PRIu64 " misses=%" PRIu64 " (%.2f%%)\n"
      "[PERF] ICache: hits=%" PRIu64 " misses=%" PRIu64 " (%.2f%%) | DCache: hits=%" PRIu64 " misses=%" PRIu64 " (%.2f%%)\n"
      "[PERF] Branch: total=%" PRIu64 " mispred=%" PRIu64 " (acc=%.2f%%) | IRQs=%" PRIu64 "\n",
      g_total_cycles, g_total_insts, ipc, (ipc > 0.0 ? 1.0 / ipc : 0.0), elapsed_s, khz, kips,
      top->perf_itlb_hits, top->perf_itlb_misses,
      itlb_tot ? 100.0 * (double)top->perf_itlb_hits / (double)itlb_tot : 100.0,
      top->perf_dtlb_hits, top->perf_dtlb_misses,
      dtlb_tot ? 100.0 * (double)top->perf_dtlb_hits / (double)dtlb_tot : 100.0,
      top->perf_icache_hits, top->perf_icache_misses,
      ic_tot ? 100.0 * (double)top->perf_icache_hits / (double)ic_tot : 100.0,
      top->perf_dcache_hits, top->perf_dcache_misses,
      dc_tot ? 100.0 * (double)top->perf_dcache_hits / (double)dc_tot : 100.0,
      top->perf_br_total, top->perf_br_mispred,
      top->perf_br_total ? 100.0 * (1.0 - (double)top->perf_br_mispred / (double)top->perf_br_total) : 100.0,
      top->perf_irq_count);
    if (diff.enabled) {
      std::fprintf(stderr, "[DIFF] checked=%" PRIu64 " skipped=%" PRIu64 " irqs_synced=%" PRIu64 " mismatches=0\n",
                   diff.checked_insts, diff.skipped_insts, diff.synced_irqs);
    }
  }

  delete top;
  if (limit_reached && !g_halted) return 0;
  return g_exit_code;
}
