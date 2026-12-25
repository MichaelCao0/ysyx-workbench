// Synthesizable on-chip RISC-V CLINT (0x0200_0000) & PLIC (0x0C00_0000)
// - CLINT: msip (+0x0000), mtimecmp (+0x4000/+0x4004), mtime (+0xBFF8/+0xBFFC)
// - PLIC:  32 IRQ sources (1..31), 3-bit priority (0..7), 2 contexts (M=0, S=1),
//          level-triggered gateway with claim/complete matching QEMU virt & NEMU linux_soc.c
module rv32imac_plic_clint #(
  parameter integer CLINT_DIV = 8
) (
  input         clock,
  input         reset,

  // Single-cycle synchronous MMIO request interface (combinational rdata, side effects on posedge)
  input         clint_req,
  input         plic_req,
  input         we,
  input  [21:2] addr_w,
  input  [31:0] wdata,
  output reg [31:0] rdata,

  // External level-triggered IRQ inputs (bit 10 = NS16550A UART; bit 0 unused)
  input  [31:1] ext_irq,

  // Hardware interrupt & time outputs to core
  output        msip_o,
  output        mtip_o,
  output        meip_o,
  output        seip_o,
  output [63:0] mtime_o
);
  // =========================================================================
  // 1. CLINT State
  // =========================================================================
  reg        msip_r;
  reg [63:0] mtimecmp_r;
  reg [63:0] mtime_r;
  reg [7:0]  subtick_r;

  wire [15:0] clint_off = {addr_w[15:2], 2'b00};

  assign msip_o  = msip_r;
  assign mtip_o  = (mtime_r >= mtimecmp_r);
  assign mtime_o = mtime_r;

  // =========================================================================
  // 2. PLIC State (32 sources, 2 contexts: ctx0=M, ctx1=S)
  // =========================================================================
  reg [2:0]  prio_r [1:31];
  reg [31:0] enable0_r;
  reg [31:0] enable1_r;
  reg [2:0]  thresh0_r;
  reg [2:0]  thresh1_r;
  reg [31:0] pending_r;
  reg [31:0] claimed_r;

  wire [21:0] plic_off = {addr_w[21:2], 2'b00};

  // Combinational highest-priority active IRQ selector for ctx0 (M) and ctx1 (S)
  reg [4:0] best_id0;
  reg [2:0] best_prio0;
  reg [4:0] best_id1;
  reg [2:0] best_prio1;

  integer pi;
  always @(*) begin
    best_id0   = 5'd0;
    best_prio0 = thresh0_r;
    best_id1   = 5'd0;
    best_prio1 = thresh1_r;

    for (pi = 1; pi < 32; pi = pi + 1) begin
      if (pending_r[pi] && !claimed_r[pi] && enable0_r[pi]) begin
        if (prio_r[pi] > best_prio0) begin
          best_prio0 = prio_r[pi];
          best_id0   = pi[4:0];
        end
      end
      if (pending_r[pi] && !claimed_r[pi] && enable1_r[pi]) begin
        if (prio_r[pi] > best_prio1) begin
          best_prio1 = prio_r[pi];
          best_id1   = pi[4:0];
        end
      end
    end
  end

  assign meip_o = (best_id0 != 5'd0);
  assign seip_o = (best_id1 != 5'd0);

  // =========================================================================
  // 3. Combinational Read Mux
  // =========================================================================
  wire [4:0] prio_idx = plic_off[6:2];

  always @(*) begin
    rdata = 32'd0;
    if (clint_req) begin
      case (clint_off)
        16'h0000: rdata = {31'd0, msip_r};
        16'h4000: rdata = mtimecmp_r[31:0];
        16'h4004: rdata = mtimecmp_r[63:32];
        16'hBFF8: rdata = mtime_r[31:0];
        16'hBFFC: rdata = mtime_r[63:32];
        default:  rdata = 32'd0;
      endcase
    end else if (plic_req) begin
      if (plic_off < 22'h00_1000) begin
        if (plic_off[21:7] == 15'd0 && prio_idx != 5'd0) begin
          rdata = {29'd0, prio_r[prio_idx]};
        end else begin
          rdata = 32'd0;
        end
      end else if (plic_off == 22'h00_1000) begin
        rdata = pending_r;
      end else if (plic_off == 22'h00_2000) begin
        rdata = enable0_r;
      end else if (plic_off == 22'h00_2080) begin
        rdata = enable1_r;
      end else if (plic_off == 22'h20_0000) begin
        rdata = {29'd0, thresh0_r};
      end else if (plic_off == 22'h20_0004) begin
        rdata = {27'd0, best_id0};
      end else if (plic_off == 22'h20_1000) begin
        rdata = {29'd0, thresh1_r};
      end else if (plic_off == 22'h20_1004) begin
        rdata = {27'd0, best_id1};
      end else begin
        rdata = 32'd0;
      end
    end
  end

  // =========================================================================
  // 4. Sequential Register Updates & Level-Triggered Gateway
  // =========================================================================
  wire [7:0] clint_div_m1 = CLINT_DIV[7:0] - 8'd1;
  wire       do_claim0    = plic_req && !we && (plic_off == 22'h20_0004) && (best_id0 != 5'd0);
  wire       do_claim1    = plic_req && !we && (plic_off == 22'h20_1004) && (best_id1 != 5'd0);
  wire [4:0] comp_id      = wdata[4:0];
  wire       comp_id_ok   = (wdata[31:5] == 27'd0) && (comp_id != 5'd0);
  // PLIC Spec §8: ignore complete if source ID is not enabled for that context
  wire       do_complete0 = plic_req && we && (plic_off == 22'h20_0004) && comp_id_ok && enable0_r[comp_id];
  wire       do_complete1 = plic_req && we && (plic_off == 22'h20_1004) && comp_id_ok && enable1_r[comp_id];
  wire       do_complete  = do_complete0 || do_complete1;

  reg [31:0] next_claimed;
  reg [31:0] next_pending;
  integer si;

  always @(*) begin
    next_claimed = claimed_r;
    if (do_claim0) begin
      next_claimed[best_id0] = 1'b1;
    end
    if (do_claim1) begin
      next_claimed[best_id1] = 1'b1;
    end
    if (do_complete) begin
      next_claimed[comp_id] = 1'b0;
    end

    // Level-triggered pending update: pending[i] = ext_irq[i] && !next_claimed[i]
    next_pending = 32'd0;
    for (si = 1; si < 32; si = si + 1) begin
      next_pending[si] = ext_irq[si] && !next_claimed[si];
    end
  end

  integer ri;
  always @(posedge clock) begin
    if (reset) begin
      msip_r     <= 1'b0;
      mtimecmp_r <= 64'hFFFF_FFFF_FFFF_FFFF;
      mtime_r    <= 64'd0;
      subtick_r  <= 8'd0;
      enable0_r  <= 32'd0;
      enable1_r  <= 32'd0;
      thresh0_r  <= 3'd0;
      thresh1_r  <= 3'd0;
      pending_r  <= 32'd0;
      claimed_r  <= 32'd0;
      for (ri = 1; ri < 32; ri = ri + 1) begin
        prio_r[ri] <= 3'd0;
      end
    end else begin
      // CLINT subtick divider
      if (subtick_r >= clint_div_m1) begin
        subtick_r <= 8'd0;
      end else begin
        subtick_r <= subtick_r + 8'd1;
      end

      // CLINT mtime MMIO write vs auto-increment (mutually exclusive to avoid 0xFFFF_FFFF carry race)
      if (clint_req && we && (clint_off == 16'hBFF8)) begin
        mtime_r <= {mtime_r[63:32], wdata};
      end else if (clint_req && we && (clint_off == 16'hBFFC)) begin
        mtime_r <= {wdata, mtime_r[31:0]};
      end else if (subtick_r >= clint_div_m1) begin
        mtime_r <= mtime_r + 64'd1;
      end

      // Other CLINT MMIO writes
      if (clint_req && we) begin
        case (clint_off)
          16'h0000: msip_r            <= wdata[0];
          16'h4000: mtimecmp_r[31:0]  <= wdata;
          16'h4004: mtimecmp_r[63:32] <= wdata;
          default: ;
        endcase
      end

      // PLIC MMIO writes
      if (plic_req && we) begin
        if (plic_off < 22'h00_1000) begin
          if (plic_off[21:7] == 15'd0 && prio_idx != 5'd0) begin
            prio_r[prio_idx] <= wdata[2:0];
          end
        end else if (plic_off == 22'h00_2000) begin
          enable0_r <= {wdata[31:1], 1'b0};
        end else if (plic_off == 22'h00_2080) begin
          enable1_r <= {wdata[31:1], 1'b0};
        end else if (plic_off == 22'h20_0000) begin
          thresh0_r <= wdata[2:0];
        end else if (plic_off == 22'h20_1000) begin
          thresh1_r <= wdata[2:0];
        end
      end

      claimed_r <= next_claimed;
      pending_r <= next_pending;
    end
  end
endmodule
