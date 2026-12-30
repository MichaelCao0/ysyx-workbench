/*
 * Baremetal RV32E Flash-XIP Real ysyxSoC Tapeout Integration Test
 * Linked at 0x3000_0000 (boots directly from real flash.v SPI Mode-0 XIP
 * on the EXACT UNMODIFIED single-file npc/tapeout/ysyx_26070001.v!).
 * Uses ONLY RV32E registers (x0..x15).
 *
 * Exercises end-to-end through the official AXI4ToAPB coupled handshake:
 *   1. marchid == 0x018dc9d1 (decimal 26070001).
 *   2. Real uart_top_apb (UART16550 @ 0x1000_0000) 8N1 DLL=1 init + serial TX.
 *   3. Real mygpio_top_apb (@ 0x2000_1000): LED=0xA55A, switch readback==0x5AA5,
 *      7-seg=0x26070001.
 *   4. On-chip AXI4SRAM (@ 0x0202_0000) & real ESP_PSRAM64H (@ 0x8000_0100)
 *      word/byte R/W + fence.i 4-beat AXI4 write-back burst.
 *   5. External SoC CLINT (@ 0x0200_BFF8/0x0200_4000) + External SoC PLIC
 *      (@ 0x0C00_0000) -> ysyx_26070001.io_interrupt -> MEIP (mcause=0x8000_000B)
 *      for both Source 1 (CLINT timer IRQ) and Source 2 (PLIC SW external IRQ).
 *   6. Prints "YSYXSOC_TAPEOUT_MEIP_PASS\n" over real 8N1 UART16550 TX,
 *      waits for TEMT (LSR[6]) so final stop bit exits uart_tx, halts with a0=0.
 */

  .section .text.start, "ax"
  .globl _start

_start:
  /* Stack in real QSPI PSRAM (0x8001_0000) */
  li    sp, 0x80010000

  /* s0 = irq_count, s1 = last_mcause, tp = last_claimed_plic_id */
  li    s0, 0
  li    s1, 0
  li    tp, 0

  /* Install trap handler into mtvec */
  lla   t0, trap_handler
  csrw  mtvec, t0

  /* =========================================================================
   * Step 1: Initialize real UART16550 (0x1000_0000, 8N1, DLL=1, FIFO enabled)
   * ========================================================================= */
  li    t1, 0x10000000
  li    t0, 0x80
  sb    t0, 3(t1)        /* LCR: DLAB = 1 */
  li    t0, 0x01
  sb    t0, 0(t1)        /* DLL = 1 (16 cycles/bit) */
  sb    zero, 1(t1)      /* DLM = 0 */
  li    t0, 0x03
  sb    t0, 3(t1)        /* LCR: 8N1, DLAB = 0 */
  li    t0, 0x07
  sb    t0, 2(t1)        /* FCR: enable & reset TX/RX FIFOs */

  /* =========================================================================
   * Step 2: Verify marchid == 0x018dc9d1 (decimal 26070001)
   * ========================================================================= */
  csrr  t0, marchid
  li    t1, 0x018dc9d1
  li    a0, 1
  bne   t0, t1, test_fail

  /* =========================================================================
   * Step 3: Exercise real mygpio_top_apb (0x2000_1000 LED/SW/7-seg)
   * ========================================================================= */
  li    a4, 0x20001000
  li    t0, 0x0000A55A
  sw    t0, 0(a4)
  lw    t1, 0(a4)
  li    a0, 2
  bne   t1, t0, test_fail

  lw    t1, 4(a4)
  li    t0, 0x00005AA5
  li    a0, 3
  bne   t1, t0, test_fail

  li    t0, 0x26070001
  sw    t0, 8(a4)
  lw    t1, 8(a4)
  li    a0, 4
  bne   t1, t0, test_fail

  /* =========================================================================
   * Step 4: Exercise on-chip SRAM (0x0202_0000) & real QSPI PSRAM (0x8000_0100)
   * ========================================================================= */
  li    a4, 0x02020000
  li    t0, 0x12345678
  sw    t0, 0(a4)
  li    t0, 0xAA
  sb    t0, 1(a4)
  lw    t1, 0(a4)
  li    t0, 0x1234AA78
  li    a0, 5
  bne   t1, t0, test_fail

  li    a4, 0x80000100
  li    t0, 0xCAFEBABE
  sw    t0, 0(a4)
  li    t0, 0x55
  sb    t0, 2(a4)
  fence.i                /* Flush dirty DCache line to real ESP_PSRAM64H via 4-beat burst */
  lw    t1, 0(a4)
  li    t0, 0xCA55BABE
  li    a0, 6
  bne   t1, t0, test_fail

  /* =========================================================================
   * Step 5: Program external SoC CLINT (0x0200_BFF8 / 0x0200_4000) &
   *         external SoC PLIC (0x0C00_0000 -> io_interrupt -> MEIP)
   * ========================================================================= */
  li    a4, 0x0200BFF8
read_mtime:
  lw    a1, 4(a4)        /* mtime_hi */
  lw    a0, 0(a4)        /* mtime_lo */
  lw    t0, 4(a4)        /* mtime_hi2 */
  bne   a1, t0, read_mtime

  /* Ensure external CLINT mtime is ticking */
  or    t0, a0, a1
  li    a0, 7
  beqz  t0, test_fail

  /* Re-read mtime_lo cleanly into a0 before computing target64 = mtime + 2000 */
  lw    a0, 0(a4)
  li    t2, 2000
  add   a2, a0, t2
  sltu  t0, a2, a0
  add   a3, a1, t0

  /* Safe 64-bit mtimecmp write: hi=-1, lo=a2, hi=a3 */
  li    t1, 0x02004000
  li    t0, -1
  sw    t0, 4(t1)
  sw    a2, 0(t1)
  sw    a3, 4(t1)

  /* Verify CLINT mtimecmp readback */
  lw    t0, 0(t1)
  li    a0, 8
  bne   t0, a2, test_fail
  lw    t0, 4(t1)
  li    a0, 9
  bne   t0, a3, test_fail

  /* Configure External SoC PLIC (0x0C00_0000) */
  li    a5, 0x0C000000
  li    t0, 1
  sw    t0, 4(a5)        /* priority[1] = 1 (CLINT timer IRQ) */
  lw    t1, 4(a5)
  li    a0, 10
  bne   t1, t0, test_fail

  li    t0, 2
  sw    t0, 8(a5)        /* priority[2] = 2 (PLIC SW external IRQ) */
  lw    t1, 8(a5)
  li    a0, 11
  bne   t1, t0, test_fail

  li    t1, 0x0C002000
  li    t0, 0x6          /* enable bits 1 and 2 */
  sw    t0, 0(t1)
  lw    t2, 0(t1)
  li    a0, 12
  bne   t2, t0, test_fail

  li    t1, 0x0C200000
  sw    zero, 0(t1)      /* threshold = 0 */
  lw    t2, 0(t1)
  li    a0, 13
  bnez  t2, test_fail

  /* Enable MEIE (bit 11 = 0x800) + MIE (bit 3) and wait for CLINT->PLIC->io_interrupt */
  li    t0, 0x800
  csrw  mie, t0
  li    t0, 0x8
  csrs  mstatus, t0

  li    t2, 200000
wait_irq1:
  bnez  s0, irq1_received
  addi  t2, t2, -1
  bnez  t2, wait_irq1
  li    a0, 14
  j     test_fail

irq1_received:
  li    t0, 0x8
  csrc  mstatus, t0
  csrw  mie, zero

  /* Verify 1st IRQ: count=1, mcause=0x8000_000B (MEIP), claimed PLIC ID=1, mip.MEIP=0 */
  li    t0, 1
  li    a0, 15
  bne   s0, t0, test_fail
  li    t0, 0x8000000B
  li    a0, 16
  bne   s1, t0, test_fail
  li    t0, 1
  li    a0, 17
  bne   tp, t0, test_fail
  csrr  t0, mip
  li    t1, 0x800
  and   t0, t0, t1
  li    a0, 18
  bnez  t0, test_fail

  /* =========================================================================
   * Step 6: Trigger PLIC Source 2 (SW external IRQ @ 0x0C00_1000 bit 2)
   * ========================================================================= */
  li    s1, 0
  li    tp, 0
  li    t1, 0x0C001000
  li    t0, 0x4
  sw    t0, 0(t1)        /* Assert PLIC pending[2] */

  li    t0, 0x800
  csrw  mie, t0
  li    t0, 0x8
  csrs  mstatus, t0

  li    t2, 50000
wait_irq2:
  li    t0, 2
  beq   s0, t0, irq2_received
  addi  t2, t2, -1
  bnez  t2, wait_irq2
  li    a0, 19
  j     test_fail

irq2_received:
  li    t0, 0x8
  csrc  mstatus, t0
  csrw  mie, zero

  /* Verify 2nd IRQ: count=2, mcause=0x8000_000B (MEIP), claimed PLIC ID=2, mip.MEIP=0 */
  li    t0, 0x8000000B
  li    a0, 20
  bne   s1, t0, test_fail
  li    t0, 2
  li    a0, 21
  bne   tp, t0, test_fail
  csrr  t0, mip
  li    t1, 0x800
  and   t0, t0, t1
  li    a0, 22
  bnez  t0, test_fail

  /* =========================================================================
   * Step 7: Print "YSYXSOC_TAPEOUT_MEIP_PASS\n" via real 8N1 UART16550 TX
   * ========================================================================= */
  lla   a0, msg_pass
  jal   ra, uart_puts
  jal   ra, uart_drain

  li    a0, 0
  ebreak
halt_loop:
  j     halt_loop

test_fail:
  mv    a3, a0
  lla   a0, msg_fail
  jal   ra, uart_puts
  jal   ra, uart_drain
  mv    a0, a3
  ebreak
fail_loop:
  j     fail_loop

/* Real UART16550 putstring: polls LSR[5] (THRE=0x20), writes THR (+0) */
uart_puts:
  li    t1, 0x10000000
uart_next:
  lbu   t0, 0(a0)
  beqz  t0, uart_done
uart_wait_thre:
  lbu   t2, 5(t1)
  andi  t2, t2, 0x20
  beqz  t2, uart_wait_thre
  sb    t0, 0(t1)
  addi  a0, a0, 1
  j     uart_next
uart_done:
  ret

/* Wait for UART16550 TEMT (LSR[6]=0x40) so final stop bit exits uart_tx */
uart_drain:
  li    t1, 0x10000000
uart_wait_temt:
  lbu   t2, 5(t1)
  andi  t2, t2, 0x40
  beqz  t2, uart_wait_temt
  ret

  .balign 4
trap_handler:
  addi  sp, sp, -16
  sw    t0, 0(sp)
  sw    t1, 4(sp)
  sw    t2, 8(sp)

  csrr  s1, mcause
  li    t0, 0x8000000B
  bne   s1, t0, trap_unexpected

  /* Claim active external IRQ from PLIC (0x0C20_0004) */
  li    t1, 0x0C200004
  lw    tp, 0(t1)
  beqz  tp, trap_unexpected

  /* If Source 1 (CLINT timer IRQ), clear CLINT mtimecmp = 0xFFFF_FFFF_FFFF_FFFF */
  li    t0, 1
  bne   tp, t0, plic_complete
  li    t2, 0x02004000
  li    t0, -1
  sw    t0, 4(t2)
  sw    t0, 0(t2)
  lw    t0, 4(t2)        /* Fence CLINT write completion */

plic_complete:
  /* Complete IRQ in PLIC (0x0C20_0004) */
  sw    tp, 0(t1)
  /* Read back PLIC pending to fence APB completion & ensure io_interrupt cleared */
  li    t2, 0x0C001000
  lw    t0, 0(t2)

  addi  s0, s0, 1

  lw    t0, 0(sp)
  lw    t1, 4(sp)
  lw    t2, 8(sp)
  addi  sp, sp, 16
  mret

trap_unexpected:
  li    a0, 99
  j     test_fail

  .section .rodata
msg_pass:
  .asciz "YSYXSOC_TAPEOUT_MEIP_PASS\n"
msg_fail:
  .asciz "YSYXSOC_TAPEOUT_MEIP_FAIL\n"
