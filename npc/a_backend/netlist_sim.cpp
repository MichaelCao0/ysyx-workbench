#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "verilated.h"
#include "Vrv32imac_asic_slim.h"

static constexpr uint32_t kRamBase      = 0x80000000u;
static constexpr uint32_t kRamSize      = 32u * 1024u; // 0x8000_0000 .. 0x8000_7FFF
static constexpr uint32_t kSv32PaAddr   = 0x80006000u;
static constexpr uint32_t kSv32Expect   = 0xCAFEBABEu;
static constexpr uint32_t kIrqTrigAddr  = 0x80007FE0u;
static constexpr uint32_t kMarkerAddr   = 0x80007FF0u;
static constexpr uint32_t kPhaseAddr    = 0x80007FF4u;
static constexpr uint32_t kPassMagic    = 0x5A1AC0DEu;
static constexpr uint32_t kPhaseExpect  = 0x0000003Fu;

static std::vector<uint8_t> ram;

static inline bool in_ram(uint32_t addr) {
  return (addr >= kRamBase) && ((addr - kRamBase) < kRamSize);
}

static uint32_t read_word(uint32_t addr) {
  if (in_ram(addr)) {
    uint32_t off = (addr - kRamBase) & ~3u;
    return static_cast<uint32_t>(ram[off]) |
           (static_cast<uint32_t>(ram[off + 1]) << 8) |
           (static_cast<uint32_t>(ram[off + 2]) << 16) |
           (static_cast<uint32_t>(ram[off + 3]) << 24);
  }
  return 0u;
}

static void write_word(uint32_t addr, uint32_t data, uint8_t strb) {
  if (in_ram(addr)) {
    uint32_t off = (addr - kRamBase) & ~3u;
    for (uint32_t i = 0; i < 4; ++i) {
      if (strb & (1u << i)) {
        ram[off + i] = static_cast<uint8_t>(data >> (8u * i));
      }
    }
  }
}

int main(int argc, char** argv) {
  const char* img = (argc > 1) ? argv[1] : nullptr;
  uint64_t max_cycles = 10000ull;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--max-cycles") == 0 && i + 1 < argc) {
      max_cycles = std::strtoull(argv[++i], nullptr, 0);
    }
  }
  if (!img) {
    std::fprintf(stderr, "Usage: %s <program.bin> [--max-cycles N]\n", argv[0]);
    return 2;
  }

  ram.assign(kRamSize, 0);
  FILE* fp = std::fopen(img, "rb");
  if (!fp) {
    std::fprintf(stderr, "Failed to open %s\n", img);
    return 2;
  }
  std::fseek(fp, 0, SEEK_END);
  long sz = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (sz < 0 || static_cast<size_t>(sz) > kRamSize) {
    std::fprintf(stderr, "Image too large (%ld > %u)\n", sz, kRamSize);
    std::fclose(fp);
    return 2;
  }
  if (std::fread(ram.data(), 1, static_cast<size_t>(sz), fp) != static_cast<size_t>(sz)) {
    std::fclose(fp);
    return 2;
  }
  std::fclose(fp);

  auto* ctx = new VerilatedContext;
  ctx->commandArgs(argc, argv);
  auto* top = new Vrv32imac_asic_slim{ctx};

  // Initialize all DUT inputs
  top->io_ext_irq       = 0;
  top->io_ic_valid      = 0;
  top->io_ic_rdata      = 0;
  top->io_ic_next_valid = 0;
  top->io_ic_rdata_hi   = 0;
  top->io_ic_err        = 0;
  top->io_dc_valid      = 0;
  top->io_dc_rdata      = 0;
  top->io_dc_err        = 0;
  top->io_ptw_valid     = 0;
  top->io_ptw_rdata     = 0;
  top->io_ptw_err       = 0;
  top->io_fencei_done   = 0;

  // Synchronous reset for 64 cycles
  top->clock = 0;
  top->reset = 1;
  top->eval();
  for (int i = 0; i < 64; ++i) {
    top->clock = 1;
    top->eval();
    top->clock = 0;
    top->eval();
  }
  top->reset = 0;
  top->eval();

  // 1-cycle synchronous external memory/cache responder state
  bool     ic_valid_r      = false;
  uint32_t ic_addr_r       = 0;
  uint32_t ic_rdata_r      = 0;
  bool     ic_next_valid_r = false;
  uint32_t ic_rdata_hi_r   = 0;
  bool     ic_err_r        = false;

  bool     dc_valid_r      = false;
  uint32_t dc_rdata_r      = 0;
  bool     dc_err_r        = false;

  bool     ptw_valid_r     = false;
  uint32_t ptw_rdata_r     = 0;
  bool     ptw_err_r       = false;

  bool     fencei_done_r   = false;
  uint32_t ext_irq_r       = 0; // Packed [31:1] -> bit (N-1) is Verilog io_ext_irq[N]

  bool     watch_hit       = false;
  uint32_t watch_val       = 0;
  int      post_watch      = 0;

  uint64_t cycles          = 0;
  uint64_t ic_cnt          = 0;
  uint64_t dc_rd_cnt       = 0;
  uint64_t dc_wr_cnt       = 0;
  uint64_t ptw_cnt         = 0;
  uint64_t fencei_cnt      = 0;
  uint64_t ic_addr_err     = 0;

  for (uint64_t c = 0; c < max_cycles; ++c) {
    top->eval();

    // Sample DUT outputs before posedge
    bool     s_ic_req     = top->io_ic_req != 0;
    uint32_t s_ic_paddr_w = static_cast<uint32_t>(top->io_ic_paddr_w);
    bool     s_ic_cancel  = top->io_ic_cancel != 0;

    bool     s_dc_req     = top->io_dc_req != 0;
    bool     s_dc_we      = top->io_dc_we != 0;
    uint32_t s_dc_paddr   = static_cast<uint32_t>(top->io_dc_paddr);
    uint32_t s_dc_wdata   = static_cast<uint32_t>(top->io_dc_wdata);
    uint8_t  s_dc_wstrb   = static_cast<uint8_t>(top->io_dc_wstrb);

    bool     s_ptw_req    = top->io_ptw_req != 0;
    uint32_t s_ptw_addr   = static_cast<uint32_t>(top->io_ptw_addr);

    bool     s_fencei_req = top->io_fencei_req != 0;

    // Rising edge: DUT latches flops with current TB inputs
    top->clock = 1;
    top->eval();
    ++cycles;

    // --- 1-cycle synchronous ICache responder ---
    if (ic_valid_r) {
      if (s_ic_req && !s_ic_cancel && (s_ic_paddr_w != ic_addr_r)) {
        ++ic_addr_err;
      }
      ic_valid_r      = false;
      ic_next_valid_r = false;
      ic_err_r        = false;
    } else if (s_ic_req && !s_ic_cancel) {
      ++ic_cnt;
      ic_valid_r = true;
      ic_addr_r  = s_ic_paddr_w;
      uint32_t byte_addr = s_ic_paddr_w << 2;
      if (in_ram(byte_addr)) {
        ic_rdata_r = read_word(byte_addr);
        uint32_t next_addr = byte_addr + 4u;
        // Same 32B cache-line boundary check matching rv32imac_top.v
        if (((s_ic_paddr_w & 7u) != 7u) && in_ram(next_addr)) {
          ic_next_valid_r = true;
          ic_rdata_hi_r   = read_word(next_addr);
        } else {
          ic_next_valid_r = false;
          ic_rdata_hi_r   = 0u;
        }
        ic_err_r = false;
      } else {
        ic_rdata_r      = 0u;
        ic_next_valid_r = false;
        ic_rdata_hi_r   = 0u;
        ic_err_r        = true;
      }
    }

    // --- 1-cycle synchronous DCache responder ---
    if (dc_valid_r) {
      dc_valid_r = false;
      dc_err_r   = false;
    } else if (s_dc_req) {
      dc_valid_r = true;
      if (in_ram(s_dc_paddr)) {
        dc_err_r = false;
        if (s_dc_we) {
          ++dc_wr_cnt;
          write_word(s_dc_paddr, s_dc_wdata, s_dc_wstrb);
          dc_rdata_r = 0u;
          uint32_t aligned = s_dc_paddr & ~3u;
          if (aligned == kIrqTrigAddr) {
            // io_ext_irq is [31:1], so Verilog bit 10 maps to packed C++ bit 9
            if (s_dc_wdata & 1u) {
              ext_irq_r |= (1u << 9);
            } else {
              ext_irq_r &= ~(1u << 9);
            }
          } else if (aligned == kMarkerAddr) {
            watch_hit = true;
            watch_val = s_dc_wdata;
          }
        } else {
          ++dc_rd_cnt;
          dc_rdata_r = read_word(s_dc_paddr);
        }
      } else {
        dc_rdata_r = 0u;
        dc_err_r   = true;
      }
    }

    // --- 1-cycle synchronous PTW memory responder ---
    if (ptw_valid_r) {
      ptw_valid_r = false;
      ptw_err_r   = false;
    } else if (s_ptw_req) {
      ++ptw_cnt;
      ptw_valid_r = true;
      if (in_ram(s_ptw_addr)) {
        ptw_rdata_r = read_word(s_ptw_addr);
        ptw_err_r   = false;
      } else {
        ptw_rdata_r = 0u;
        ptw_err_r   = true;
      }
    }

    // --- 1-cycle synchronous fence.i responder ---
    if (fencei_done_r) {
      fencei_done_r = false;
    } else if (s_fencei_req) {
      ++fencei_cnt;
      fencei_done_r = true;
    }

    // Drive registered TB outputs to DUT
    top->io_ext_irq       = ext_irq_r;
    top->io_ic_valid      = ic_valid_r ? 1 : 0;
    top->io_ic_rdata      = ic_rdata_r;
    top->io_ic_next_valid = ic_next_valid_r ? 1 : 0;
    top->io_ic_rdata_hi   = ic_rdata_hi_r;
    top->io_ic_err        = ic_err_r ? 1 : 0;
    top->io_dc_valid      = dc_valid_r ? 1 : 0;
    top->io_dc_rdata      = dc_rdata_r;
    top->io_dc_err        = dc_err_r ? 1 : 0;
    top->io_ptw_valid     = ptw_valid_r ? 1 : 0;
    top->io_ptw_rdata     = ptw_rdata_r;
    top->io_ptw_err       = ptw_err_r ? 1 : 0;
    top->io_fencei_done   = fencei_done_r ? 1 : 0;

    // Falling edge
    top->clock = 0;
    top->eval();

    if (watch_hit) {
      if (++post_watch >= 16) {
        break;
      }
    }
  }

  uint32_t phase_mask = read_word(kPhaseAddr);
  uint32_t sv32_pa    = read_word(kSv32PaAddr);
  bool ok = watch_hit &&
            (watch_val == kPassMagic) &&
            (phase_mask == kPhaseExpect) &&
            (sv32_pa == kSv32Expect) &&
            (ptw_cnt >= 3) &&
            (ic_addr_err == 0);

  std::printf(
      "VERILATOR NETLIST %s marker=0x%08x phase_mask=0x%02x sv32_pa=0x%08x "
      "cycles=%llu ic=%llu dc_rd=%llu dc_wr=%llu ptw=%llu fencei=%llu ic_addr_err=%llu\n",
      ok ? "PASS" : "FAIL",
      watch_val, phase_mask, sv32_pa,
      static_cast<unsigned long long>(cycles),
      static_cast<unsigned long long>(ic_cnt),
      static_cast<unsigned long long>(dc_rd_cnt),
      static_cast<unsigned long long>(dc_wr_cnt),
      static_cast<unsigned long long>(ptw_cnt),
      static_cast<unsigned long long>(fencei_cnt),
      static_cast<unsigned long long>(ic_addr_err));

  top->final();
  delete top;
  delete ctx;
  return ok ? 0 : 1;
}
