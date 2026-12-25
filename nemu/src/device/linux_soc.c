#include <common.h>
#ifdef CONFIG_RV32_LINUX
#include <device/map.h>
#include <cpu/cpu.h>
#include <isa.h>
#include <rv32_linux.h>
#include <utils.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/select.h>

// =========================================================================
// 1. SiFive Test Finisher (0x0010_0000, size 0x1000)
// =========================================================================
#define SIFIVE_TEST_BASE   0x00100000u
#define SIFIVE_TEST_SIZE   0x1000u
#define FINISHER_FAIL      0x3333u
#define FINISHER_PASS      0x5555u
#define FINISHER_RESET     0x7777u

static uint32_t *sifive_test_base = NULL;

static void sifive_test_io_handler(uint32_t offset, int len, bool is_write) {
  if (!is_write || offset != 0 || (len != 2 && len != 4)) return;
  uint32_t val = (len == 2) ? (uint32_t)*(uint16_t *)sifive_test_base : sifive_test_base[0];
  uint32_t cmd = val & 0xffffu;
  if (cmd == FINISHER_PASS) {
    set_nemu_state(NEMU_END, cpu.pc, 0);
  } else if (cmd == FINISHER_RESET) {
    set_nemu_state(NEMU_END, cpu.pc, 0);
  } else if (cmd == FINISHER_FAIL) {
    int code = (int)(val >> 16);
    set_nemu_state(NEMU_END, cpu.pc, code ? code : 1);
  }
}

// =========================================================================
// 2. CLINT (0x0200_0000, size 0x10000)
// =========================================================================
#define CLINT_BASE         0x02000000u
#define CLINT_SIZE         0x10000u
#define CLINT_MSIP_OFF     0x0000u
#define CLINT_MTIMECMP_LO  0x4000u
#define CLINT_MTIMECMP_HI  0x4004u
#define CLINT_MTIME_LO     0xbff8u
#define CLINT_MTIME_HI     0xbffcu

// 1 CLINT mtime tick per CLINT_DIV instructions (10 MHz timebase -> 100k ticks = 10ms)
#define CLINT_DIV          4u

static uint8_t *clint_base = NULL;
static uint32_t clint_msip = 0;
static uint64_t clint_mtimecmp = UINT64_MAX;
static uint64_t clint_mtime = 0;
static uint32_t clint_subtick = 0;

uint64_t clint_get_mtime(void) {
  return clint_mtime;
}

static void clint_update_irq(void) {
  rv32_set_hw_mip(MIP_MSIP, (clint_msip & 1u) != 0);
  rv32_set_hw_mip(MIP_MTIP, clint_mtime >= clint_mtimecmp);
}

static uint32_t clint_read_word(uint32_t off) {
  if (off == CLINT_MSIP_OFF)    return clint_msip & 1u;
  if (off == CLINT_MTIMECMP_LO) return (uint32_t)clint_mtimecmp;
  if (off == CLINT_MTIMECMP_HI) return (uint32_t)(clint_mtimecmp >> 32);
  if (off == CLINT_MTIME_LO)    return (uint32_t)clint_mtime;
  if (off == CLINT_MTIME_HI)    return (uint32_t)(clint_mtime >> 32);
  return 0u;
}

static void clint_write_word(uint32_t off, uint32_t val) {
  if (off == CLINT_MSIP_OFF) {
    clint_msip = val & 1u;
  } else if (off == CLINT_MTIMECMP_LO) {
    clint_mtimecmp = (clint_mtimecmp & 0xffffffff00000000ULL) | (uint64_t)val;
  } else if (off == CLINT_MTIMECMP_HI) {
    clint_mtimecmp = (clint_mtimecmp & 0x00000000ffffffffULL) | ((uint64_t)val << 32);
  } else if (off == CLINT_MTIME_LO) {
    clint_mtime = (clint_mtime & 0xffffffff00000000ULL) | (uint64_t)val;
  } else if (off == CLINT_MTIME_HI) {
    clint_mtime = (clint_mtime & 0x00000000ffffffffULL) | ((uint64_t)val << 32);
  }
}

static void clint_io_handler(uint32_t offset, int len, bool is_write) {
  if (len <= 0) return;
  uint32_t start_w = offset & ~3u;
  uint32_t end_w = (offset + (uint32_t)len - 1u) & ~3u;
  if (is_write) {
    for (uint32_t w_off = start_w; w_off <= end_w; w_off += 4u) {
      if (w_off + 4u > CLINT_SIZE) continue;
      uint32_t mask = 0;
      for (int i = 0; i < len; i++) {
        uint32_t b_off = offset + (uint32_t)i;
        if ((b_off & ~3u) == w_off) {
          mask |= 0xffu << ((b_off & 3u) * 8u);
        }
      }
      uint32_t old_val = clint_read_word(w_off);
      uint32_t raw_val = *(uint32_t *)(clint_base + w_off);
      uint32_t merged = (old_val & ~mask) | (raw_val & mask);
      clint_write_word(w_off, merged);
      *(uint32_t *)(clint_base + w_off) = clint_read_word(w_off);
    }
    clint_update_irq();
  } else {
    for (uint32_t w_off = start_w; w_off <= end_w; w_off += 4u) {
      if (w_off + 4u <= CLINT_SIZE) {
        *(uint32_t *)(clint_base + w_off) = clint_read_word(w_off);
      }
    }
  }
}

// =========================================================================
// 3. PLIC (0x0C00_0000, size 0x400000) - 32 sources, 2 contexts (M=0, S=1)
// =========================================================================
#define PLIC_BASE          0x0c000000u
#define PLIC_SIZE          0x00400000u
#define PLIC_NDEV          32
#define PLIC_UART_IRQ      10

static uint8_t *plic_base = NULL;
static uint32_t plic_priority[PLIC_NDEV];
static uint32_t plic_enable[2];
static uint32_t plic_threshold[2];
static uint32_t plic_level = 0;
static uint32_t plic_pending = 0;
static uint32_t plic_claimed = 0;

static uint32_t plic_best_irq(int ctx) {
  uint32_t active = plic_pending & ~plic_claimed & plic_enable[ctx];
  if (!active) return 0;
  uint32_t best_id = 0;
  uint32_t best_prio = plic_threshold[ctx];
  for (uint32_t id = 1; id < PLIC_NDEV; id++) {
    if (active & (1u << id)) {
      uint32_t p = plic_priority[id];
      if (p > best_prio) {
        best_prio = p;
        best_id = id;
      }
    }
  }
  return best_id;
}

static void plic_update_irq(void) {
  rv32_set_hw_mip(MIP_MEIP, plic_best_irq(0) != 0);
  rv32_set_hw_mip(MIP_SEIP, plic_best_irq(1) != 0);
}

static void plic_set_irq(uint32_t id, bool level) {
  if (id == 0 || id >= PLIC_NDEV) return;
  uint32_t bit = 1u << id;
  if (level) {
    plic_level |= bit;
    if (!(plic_claimed & bit)) {
      plic_pending |= bit;
    }
  } else {
    plic_level &= ~bit;
    plic_pending &= ~bit;
  }
  plic_update_irq();
}

static uint32_t plic_read_word(uint32_t off, bool do_claim) {
  if (off < 0x1000u) {
    uint32_t id = off >> 2;
    if (id >= 1 && id < PLIC_NDEV) return plic_priority[id];
    return 0u;
  } else if (off == 0x1000u) {
    return plic_pending;
  } else if (off == 0x2000u) {
    return plic_enable[0];
  } else if (off == 0x2080u) {
    return plic_enable[1];
  } else if (off == 0x200000u) {
    return plic_threshold[0];
  } else if (off == 0x201000u) {
    return plic_threshold[1];
  } else if ((off == 0x200004u || off == 0x201004u) && do_claim) {
    int ctx = (off == 0x201004u) ? 1 : 0;
    uint32_t id = plic_best_irq(ctx);
    if (id != 0) {
      uint32_t bit = 1u << id;
      plic_pending &= ~bit;
      plic_claimed |= bit;
      plic_update_irq();
    }
    return id;
  }
  return 0u;
}

static void plic_write_word(uint32_t off, uint32_t val) {
  if (off < 0x1000u) {
    uint32_t id = off >> 2;
    if (id >= 1 && id < PLIC_NDEV) plic_priority[id] = val & 7u;
  } else if (off == 0x2000u) {
    plic_enable[0] = val & ~1u;
  } else if (off == 0x2080u) {
    plic_enable[1] = val & ~1u;
  } else if (off == 0x200000u) {
    plic_threshold[0] = val & 7u;
  } else if (off == 0x201000u) {
    plic_threshold[1] = val & 7u;
  } else if (off == 0x200004u || off == 0x201004u) {
    int ctx = (off == 0x201004u) ? 1 : 0;
    uint32_t id = val;
    if (id >= 1 && id < PLIC_NDEV) {
      uint32_t bit = 1u << id;
      // PLIC Spec §8: ignore complete if source ID is not enabled for this context
      if (plic_enable[ctx] & bit) {
        plic_claimed &= ~bit;
        if (plic_level & bit) {
          plic_pending |= bit;
        }
      }
    }
  }
}

static void plic_io_handler(uint32_t offset, int len, bool is_write) {
  if (len <= 0) return;
  uint32_t start_w = offset & ~3u;
  uint32_t end_w = (offset + (uint32_t)len - 1u) & ~3u;
  if (is_write) {
    for (uint32_t w_off = start_w; w_off <= end_w; w_off += 4u) {
      if (w_off + 4u > PLIC_SIZE) continue;
      uint32_t mask = 0;
      for (int i = 0; i < len; i++) {
        uint32_t b_off = offset + (uint32_t)i;
        if ((b_off & ~3u) == w_off) {
          mask |= 0xffu << ((b_off & 3u) * 8u);
        }
      }
      uint32_t old_val = plic_read_word(w_off, false);
      uint32_t raw_val = *(uint32_t *)(plic_base + w_off);
      uint32_t merged = (old_val & ~mask) | (raw_val & mask);
      plic_write_word(w_off, merged);
      *(uint32_t *)(plic_base + w_off) = plic_read_word(w_off, false);
    }
    plic_update_irq();
  } else {
    for (uint32_t w_off = start_w; w_off <= end_w; w_off += 4u) {
      if (w_off + 4u <= PLIC_SIZE) {
        *(uint32_t *)(plic_base + w_off) = plic_read_word(w_off, true);
      }
    }
  }
}

// =========================================================================
// 4. NS16550A UART (0x1000_0000, size 0x100, PLIC IRQ 10)
// =========================================================================
#define UART_BASE          0x10000000u
#define UART_SIZE          0x100u

#define UART_RX_BUF_CAP    1024

static uint8_t *uart_base = NULL;
static uint8_t uart_ier = 0;
static uint8_t uart_fcr = 0;
static uint8_t uart_lcr = 0;
static uint8_t uart_mcr = 0;
static uint8_t uart_scr = 0;
static uint8_t uart_dll = 1;
static uint8_t uart_dlm = 0;
static bool uart_thre_ip = false;

static uint8_t uart_rx_buf[UART_RX_BUF_CAP];
static int uart_rx_head = 0;
static int uart_rx_tail = 0;
static int uart_rx_count = 0;

// Scripted --uart-rx support (prompt-synchronized or raw)
static char *rx_script = NULL;
static size_t rx_script_len = 0;
static size_t rx_script_pos = 0;
static bool rx_script_raw = false;
static bool rx_line_armed = false;
static bool rx_line_partial = false;
static uint32_t rx_arm_delay = 0;
static char tx_tail[16] = {};
static int tx_tail_len = 0;
static bool rx_stdin_enabled = true;

static void uart_rx_push(uint8_t ch) {
  if (uart_rx_count >= UART_RX_BUF_CAP) return;
  uart_rx_buf[uart_rx_tail] = ch;
  uart_rx_tail = (uart_rx_tail + 1) % UART_RX_BUF_CAP;
  uart_rx_count++;
}

static uint8_t uart_rx_pop(void) {
  if (uart_rx_count == 0) return 0;
  uint8_t ch = uart_rx_buf[uart_rx_head];
  uart_rx_head = (uart_rx_head + 1) % UART_RX_BUF_CAP;
  uart_rx_count--;
  return ch;
}

static void uart_update_irq(void) {
  bool rx_irq = ((uart_ier & 0x01u) != 0) && (uart_rx_count > 0);
  bool tx_irq = ((uart_ier & 0x02u) != 0) && uart_thre_ip;
  plic_set_irq(PLIC_UART_IRQ, rx_irq || tx_irq);
}

void uart16550_set_rx_script(const char *script, bool raw_mode) {
  if (!script) return;
  free(rx_script);
  rx_script = NULL;
  rx_stdin_enabled = false;
  rx_script_raw = raw_mode;
  size_t n = strlen(script);
  rx_script = malloc(n + 2);
  assert(rx_script);
  size_t out = 0;
  for (size_t i = 0; i < n; i++) {
    if (script[i] == '\\' && i + 1 < n) {
      if (script[i + 1] == 'n') { rx_script[out++] = '\n'; i++; continue; }
      if (script[i + 1] == 'r') { rx_script[out++] = '\r'; i++; continue; }
      if (script[i + 1] == 't') { rx_script[out++] = '\t'; i++; continue; }
      if (script[i + 1] == '\\') { rx_script[out++] = '\\'; i++; continue; }
    }
    rx_script[out++] = script[i];
  }
  rx_script[out] = '\0';
  rx_script_len = out;
  rx_script_pos = 0;
  rx_line_armed = false;
  rx_line_partial = false;
  rx_arm_delay = 0;
}

static void uart_feed_next_line(void) {
  if (!rx_script || rx_script_pos >= rx_script_len) {
    rx_line_partial = false;
    return;
  }
  rx_line_partial = false;
  while (rx_script_pos < rx_script_len && uart_rx_count < UART_RX_BUF_CAP) {
    uint8_t c = (uint8_t)rx_script[rx_script_pos++];
    uart_rx_push(c);
    if (!rx_script_raw && c == '\n') {
      uart_update_irq();
      return;
    }
  }
  if (!rx_script_raw && rx_script_pos < rx_script_len) {
    rx_line_partial = true;
  }
  uart_update_irq();
}

static void uart_on_tx_char(uint8_t ch) {
  extern uint64_t g_nr_guest_inst;
  static bool first_prompt_logged = false;
  putchar(ch);
  fflush(stdout);
  if (tx_tail_len < (int)sizeof(tx_tail) - 1) {
    tx_tail[tx_tail_len++] = (char)ch;
  } else {
    memmove(tx_tail, tx_tail + 1, sizeof(tx_tail) - 2);
    tx_tail[sizeof(tx_tail) - 2] = (char)ch;
  }
  tx_tail[tx_tail_len] = '\0';
  if (tx_tail_len >= 3 && memcmp(tx_tail + tx_tail_len - 3, " # ", 3) == 0) {
    if (!first_prompt_logged) {
      first_prompt_logged = true;
      Log("Linux shell prompt ' # ' reached at %" PRIu64 " guest instructions", g_nr_guest_inst);
    }
    if (rx_script && !rx_script_raw && rx_script_pos < rx_script_len) {
      rx_line_armed = true;
      rx_arm_delay = 4096;
    }
  }
}

static void uart_write_byte(uint32_t offset, uint8_t val) {
  uint32_t reg = offset & 7u;
  bool dlab = (uart_lcr & 0x80u) != 0;
  switch (reg) {
    case 0:
      if (dlab) {
        uart_dll = val;
      } else {
        if (uart_mcr & 0x10u) {
          // Loopback mode
          uart_rx_push(val);
        } else {
          uart_on_tx_char(val);
        }
        uart_thre_ip = true;
        uart_update_irq();
      }
      break;
    case 1:
      if (dlab) {
        uart_dlm = val;
      } else {
        uint8_t old_ier = uart_ier;
        uart_ier = val & 0x0fu;
        if (!(old_ier & 0x02u) && (uart_ier & 0x02u)) {
          uart_thre_ip = true;
        }
        uart_update_irq();
      }
      break;
    case 2:
      uart_fcr = val;
      if (val & 0x02u) {
        uart_rx_head = uart_rx_tail = uart_rx_count = 0;
      }
      uart_update_irq();
      break;
    case 3:
      uart_lcr = val;
      break;
    case 4:
      uart_mcr = val & 0x1fu;
      break;
    case 7:
      uart_scr = val;
      break;
    default:
      break;
  }
}

static uint8_t uart_read_byte(uint32_t offset) {
  uint32_t reg = offset & 7u;
  bool dlab = (uart_lcr & 0x80u) != 0;
  uint8_t out = 0;
  switch (reg) {
    case 0:
      if (dlab) {
        out = uart_dll;
      } else {
        out = uart_rx_pop();
        uart_update_irq();
      }
      break;
    case 1:
      out = dlab ? uart_dlm : uart_ier;
      break;
    case 2: {
      uint8_t fifo_bits = (uart_fcr & 0x01u) ? 0xc0u : 0x00u;
      if ((uart_ier & 0x01u) && uart_rx_count > 0) {
        out = fifo_bits | 0x04u;
      } else if ((uart_ier & 0x02u) && uart_thre_ip) {
        out = fifo_bits | 0x02u;
        uart_thre_ip = false;
        uart_update_irq();
      } else {
        out = fifo_bits | 0x01u;
      }
      break;
    }
    case 3:
      out = uart_lcr;
      break;
    case 4:
      out = uart_mcr;
      break;
    case 5:
      // LSR: TEMT (0x40) | THRE (0x20) | DR (0x01 if RX non-empty)
      out = 0x60u | (uart_rx_count > 0 ? 0x01u : 0x00u);
      break;
    case 6:
      if (uart_mcr & 0x10u) {
        // Loopback MSR reflects MCR[3:0]
        out = ((uart_mcr & 0x02u) ? 0x10u : 0u) |
              ((uart_mcr & 0x01u) ? 0x20u : 0u) |
              ((uart_mcr & 0x04u) ? 0x40u : 0u) |
              ((uart_mcr & 0x08u) ? 0x80u : 0u);
      } else {
        out = 0xb0u;
      }
      break;
    case 7:
      out = uart_scr;
      break;
    default:
      break;
  }
  return out;
}

static void uart_io_handler(uint32_t offset, int len, bool is_write) {
  if (len <= 0) return;
  for (int i = 0; i < len; i++) {
    uint32_t boff = offset + (uint32_t)i;
    if (boff >= UART_SIZE) break;
    if (is_write) {
      uart_write_byte(boff, uart_base[boff]);
    } else {
      uart_base[boff] = uart_read_byte(boff);
    }
  }
}

// Periodic tick called from cpu-exec.c
void linux_soc_tick(void) {
  clint_subtick++;
  if (clint_subtick >= CLINT_DIV) {
    clint_subtick = 0;
    clint_mtime++;
    if (clint_mtime >= clint_mtimecmp) {
      rv32_set_hw_mip(MIP_MTIP, true);
    }
  }
  if (rx_script && rx_script_raw && rx_script_pos < rx_script_len) {
    // Allow polled-RX feeding in raw mode (independent of IER.ERBFI)
    if (uart_rx_count < UART_RX_BUF_CAP) {
      uart_feed_next_line();
    }
  } else if (rx_line_partial) {
    if (uart_rx_count < UART_RX_BUF_CAP) {
      uart_feed_next_line();
    }
  } else if (rx_line_armed) {
    if (rx_arm_delay > 0) {
      rx_arm_delay--;
    } else {
      rx_line_armed = false;
      uart_feed_next_line();
    }
  }
}

void linux_soc_wfi(void) {
  // If a scripted command is armed or partially buffered, deliver promptly during idle WFI
  if (rx_line_armed) {
    rx_line_armed = false;
    rx_arm_delay = 0;
    uart_feed_next_line();
    return;
  }
  if ((rx_line_partial || (rx_script && rx_script_raw && rx_script_pos < rx_script_len)) &&
      uart_rx_count < UART_RX_BUF_CAP) {
    uart_feed_next_line();
    return;
  }
  // If interactive stdin is available, check once non-blocking
  if (rx_stdin_enabled && (uart_ier & 0x01u) && uart_rx_count == 0) {
    fd_set rfds;
    struct timeval tv = {0, 0};
    FD_ZERO(&rfds);
    FD_SET(STDIN_FILENO, &rfds);
    if (select(STDIN_FILENO + 1, &rfds, NULL, NULL, &tv) > 0) {
      uint8_t ch = 0;
      ssize_t n = read(STDIN_FILENO, &ch, 1);
      if (n == 1) {
        uart_rx_push(ch);
        uart_update_irq();
        return;
      } else if (n == 0) {
        rx_stdin_enabled = false;
      }
    }
  }
  // Fast-forward CLINT timer when idle and no interrupt is pending
  if ((rv32_effective_mip() & cpu.csr.mie) == 0 && clint_mtime < clint_mtimecmp) {
    uint64_t delta = clint_mtimecmp - clint_mtime;
    if (delta > 200000ULL) delta = 200000ULL;
    clint_mtime += delta;
    clint_update_irq();
  }
}

void init_linux_soc(void) {
  sifive_test_base = (uint32_t *)new_space(SIFIVE_TEST_SIZE);
  add_mmio_map("sifive-test", SIFIVE_TEST_BASE, sifive_test_base, SIFIVE_TEST_SIZE, sifive_test_io_handler);

  clint_base = new_space(CLINT_SIZE);
  clint_msip = 0;
  clint_mtimecmp = UINT64_MAX;
  clint_mtime = 0;
  clint_subtick = 0;
  add_mmio_map("clint", CLINT_BASE, clint_base, CLINT_SIZE, clint_io_handler);

  plic_base = new_space(PLIC_SIZE);
  memset(plic_priority, 0, sizeof(plic_priority));
  plic_enable[0] = plic_enable[1] = 0;
  plic_threshold[0] = plic_threshold[1] = 0;
  plic_level = plic_pending = plic_claimed = 0;
  add_mmio_map("plic", PLIC_BASE, plic_base, PLIC_SIZE, plic_io_handler);

  uart_base = new_space(UART_SIZE);
  uart_ier = uart_fcr = uart_lcr = uart_mcr = uart_scr = 0;
  uart_dll = 1;
  uart_dlm = 0;
  uart_thre_ip = false;
  uart_rx_head = uart_rx_tail = uart_rx_count = 0;
  add_mmio_map("uart16550", UART_BASE, uart_base, UART_SIZE, uart_io_handler);
}

#endif // CONFIG_RV32_LINUX
