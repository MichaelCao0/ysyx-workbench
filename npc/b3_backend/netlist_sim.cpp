#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "verilated.h"
#include "Vrv32e_pipe_asic_top.h"

static constexpr uint32_t kRamBase   = 0x80000000u;
static constexpr uint32_t kRamSize   = 64u * 1024u;
static constexpr uint32_t kWatchAddr = 0x10000000u;
static constexpr uint32_t kPassMagic = 0x600DCAFEu;

static std::vector<uint8_t> ram;

static uint32_t read_word(uint32_t addr) {
  if (addr >= kRamBase && (addr - kRamBase) + 4u <= kRamSize) {
    uint32_t off = (addr - kRamBase) & ~3u;
    return static_cast<uint32_t>(ram[off]) |
           (static_cast<uint32_t>(ram[off + 1]) << 8) |
           (static_cast<uint32_t>(ram[off + 2]) << 16) |
           (static_cast<uint32_t>(ram[off + 3]) << 24);
  }
  return 0u;
}

static void write_word(uint32_t addr, uint32_t data, uint8_t strb, bool& watch_hit, uint32_t& watch_val) {
  if (addr == kWatchAddr) {
    watch_hit = true;
    watch_val = data;
    return;
  }
  if (addr >= kRamBase && (addr - kRamBase) + 4u <= kRamSize) {
    uint32_t off = (addr - kRamBase) & ~3u;
    for (uint32_t i = 0; i < 4; ++i) {
      if (strb & (1u << i)) ram[off + i] = static_cast<uint8_t>(data >> (8u * i));
    }
  }
}

int main(int argc, char** argv) {
  const char* img = (argc > 1) ? argv[1] : nullptr;
  uint64_t max_cycles = 50000ull;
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
  if (!fp) { std::fprintf(stderr, "Failed to open %s\n", img); return 2; }
  std::fseek(fp, 0, SEEK_END);
  long sz = std::ftell(fp);
  std::fseek(fp, 0, SEEK_SET);
  if (sz < 0 || static_cast<size_t>(sz) > kRamSize) { std::fclose(fp); return 2; }
  if (std::fread(ram.data(), 1, static_cast<size_t>(sz), fp) != static_cast<size_t>(sz)) {
    std::fclose(fp); return 2;
  }
  std::fclose(fp);

  auto* ctx = new VerilatedContext;
  ctx->commandArgs(argc, argv);
  auto* top = new Vrv32e_pipe_asic_top{ctx};

  // Tie off unused slave and interrupt inputs
  top->io_interrupt = 0;
  top->io_slave_awvalid = 0; top->io_slave_awaddr = 0; top->io_slave_awid = 0;
  top->io_slave_awlen = 0; top->io_slave_awsize = 0; top->io_slave_awburst = 0;
  top->io_slave_wvalid = 0; top->io_slave_wdata = 0; top->io_slave_wstrb = 0; top->io_slave_wlast = 0;
  top->io_slave_bready = 0;
  top->io_slave_arvalid = 0; top->io_slave_araddr = 0; top->io_slave_arid = 0;
  top->io_slave_arlen = 0; top->io_slave_arsize = 0; top->io_slave_arburst = 0;
  top->io_slave_rready = 0;

  top->io_master_awready = 0; top->io_master_wready = 0;
  top->io_master_bvalid = 0; top->io_master_bresp = 0; top->io_master_bid = 0;
  top->io_master_arready = 0;
  top->io_master_rvalid = 0; top->io_master_rresp = 0; top->io_master_rdata = 0;
  top->io_master_rlast = 0; top->io_master_rid = 0;

  // Reset
  top->clock = 0;
  top->reset = 1;
  top->eval();
  for (int i = 0; i < 64; ++i) {
    top->clock = 1; top->eval();
    top->clock = 0; top->eval();
  }
  top->reset = 0;

  // AXI4 Slave state
  bool r_active = false, w_active = false, b_valid = false;
  uint32_t r_addr = 0, w_addr = 0;
  uint8_t r_rem = 0, r_size = 2, r_id = 0;
  uint8_t w_rem = 0, w_size = 2, w_id = 0;

  bool watch_hit = false;
  uint32_t watch_val = 0;
  uint64_t cycles = 0, ar_cnt = 0, aw_cnt = 0, r_beats = 0, w_beats = 0;
  int post_watch = 0;

  top->io_master_arready = 1;
  top->io_master_awready = 1;

  for (uint64_t c = 0; c < max_cycles; ++c) {
    top->eval();

    // Sample master outputs before posedge
    bool ar_fire = !r_active && top->io_master_arvalid && top->io_master_arready;
    bool r_fire  = r_active && top->io_master_rvalid && top->io_master_rready;
    bool aw_fire = !w_active && !b_valid && top->io_master_awvalid && top->io_master_awready;
    bool w_fire  = w_active && top->io_master_wvalid && top->io_master_wready;
    bool b_fire  = b_valid && top->io_master_bready;

    uint32_t s_araddr = top->io_master_araddr;
    uint8_t  s_arlen  = top->io_master_arlen;
    uint8_t  s_arsize = top->io_master_arsize;
    uint8_t  s_arid   = top->io_master_arid;

    uint32_t s_awaddr = top->io_master_awaddr;
    uint8_t  s_awlen  = top->io_master_awlen;
    uint8_t  s_awsize = top->io_master_awsize;
    uint8_t  s_awid   = top->io_master_awid;

    uint32_t s_wdata  = top->io_master_wdata;
    uint8_t  s_wstrb  = top->io_master_wstrb;
    bool     s_wlast  = top->io_master_wlast;

    // Rising edge
    top->clock = 1;
    top->eval();
    ++cycles;

    // Update AXI4 slave registered outputs after posedge
    if (ar_fire) {
      ++ar_cnt;
      r_active = true;
      r_addr   = s_araddr;
      r_rem    = s_arlen;
      r_size   = s_arsize;
      r_id     = s_arid;
      top->io_master_arready = 0;
      top->io_master_rvalid  = 1;
      top->io_master_rresp   = 0;
      top->io_master_rid     = r_id;
      top->io_master_rdata   = read_word(r_addr);
      top->io_master_rlast   = (r_rem == 0) ? 1 : 0;
    } else if (r_fire) {
      ++r_beats;
      if (r_rem == 0) {
        r_active = false;
        top->io_master_rvalid  = 0;
        top->io_master_rlast   = 0;
        top->io_master_arready = 1;
      } else {
        r_addr += (1u << r_size);
        --r_rem;
        top->io_master_rdata = read_word(r_addr);
        top->io_master_rlast = (r_rem == 0) ? 1 : 0;
      }
    }

    if (aw_fire) {
      ++aw_cnt;
      w_active = true;
      w_addr   = s_awaddr;
      w_rem    = s_awlen;
      w_size   = s_awsize;
      w_id     = s_awid;
      top->io_master_awready = 0;
      top->io_master_wready  = 1;
    } else if (w_fire) {
      ++w_beats;
      write_word(w_addr, s_wdata, s_wstrb, watch_hit, watch_val);
      if (s_wlast || w_rem == 0) {
        w_active = false;
        b_valid  = true;
        top->io_master_wready = 0;
        top->io_master_bvalid = 1;
        top->io_master_bresp  = 0;
        top->io_master_bid    = w_id;
      } else {
        w_addr += (1u << w_size);
        --w_rem;
      }
    } else if (b_fire) {
      b_valid = false;
      top->io_master_bvalid  = 0;
      top->io_master_awready = 1;
    }

    // Falling edge
    top->clock = 0;
    top->eval();

    if (watch_hit) {
      if (++post_watch >= 20) break;
    }
  }

  uint32_t m2000 = read_word(0x80002000u);
  uint32_t m2004 = read_word(0x80002004u);
  uint32_t m2008 = read_word(0x80002008u);
  uint32_t m200c = read_word(0x8000200cu);
  uint32_t m2100 = read_word(0x80002100u);

  bool ok = watch_hit && (watch_val == kPassMagic) &&
            (m2000 == 0xef223344u) && (m2004 == 0x556677beu) &&
            (m2008 == 0x99cafeccu) && (m200c == 0xddeeff00u) &&
            (m2100 == 0xa5a55a5au);

  std::printf("VERILATOR NETLIST %s sentinel=0x%08x cycles=%llu ar=%llu aw=%llu r_beats=%llu w_beats=%llu m2000=0x%08x m2004=0x%08x m2008=0x%08x m200c=0x%08x m2100=0x%08x\n",
              ok ? "PASS" : "FAIL", watch_val,
              static_cast<unsigned long long>(cycles),
              static_cast<unsigned long long>(ar_cnt),
              static_cast<unsigned long long>(aw_cnt),
              static_cast<unsigned long long>(r_beats),
              static_cast<unsigned long long>(w_beats),
              m2000, m2004, m2008, m200c, m2100);

  top->final();
  delete top;
  delete ctx;
  return ok ? 0 : 1;
}
