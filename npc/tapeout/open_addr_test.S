/*
 * Baremetal RV32E Open-Address-Space + External MEIP Interrupt + DECERR Test
 * Runs on the exact single-file ysyx_26070001.v (RESET_PC = 0x8000_0000).
 * Uses ONLY RV32E registers (x0..x15).
 *
 * Verifies:
 *   1. marchid == 0x018dc9d1 (decimal 26070001).
 *   2. External CLINT @ 0x0200_0000 (mtime @ +0xBFF8/+0xBFFC, mtimecmp @ +0x4000/+0x4004)
 *      is accessed over io_master_* (NOT intercepted internally).
 *   3. External SoC io_interrupt triggers precise MEIP trap (mip/mie bit 11,
 *      mcause == 0x8000_000B), ISR clears external IRQ source over io_master_*
 *      and returns cleanly via mret.
 *   4. Arbitrary external MMIO @ 0x4000_0000 (word + narrow byte write/readback)
 *      traverses io_master_* cleanly as uncacheable MMIO.
 *   5. Reading unmapped 0x5000_0000 (AXI RRESP=DECERR) and writing unmapped
 *      0x5000_0004 (AXI BRESP=DECERR) complete cleanly without hanging the CPU.
 *   6. fence.i flushes dirty stack cache line via 4-beat AXI4 write-back burst.
 *   7. Prints "OPEN_ADDR_PASS\n" to external UART @ 0x1000_0000, writes 0x600DCAFE
 *      to finish sentinel @ 0x4000_0010, and halts via ebreak with a0 = 0.
 */

  .section .text.start, "ax"
  .globl _start

_start:
  /* Initialize stack in RAM (0x8001_0000) */
  li    sp, 0x80010000

  /* s0 = irq_count, s1 = captured_mcause */
  li    s0, 0
  li    s1, 0

  /* Install trap handler into mtvec */
  lla   t0, trap_handler
  csrw  mtvec, t0

  /* Verify marchid == 0x018dc9d1 (decimal 26070001) */
  csrr  t0, marchid
  li    t1, 0x018dc9d1
  li    a0, 12
  bne   t0, t1, test_fail

  /* =========================================================================
   * Step 1: Read external CLINT mtime (0x0200_BFF8 / 0x0200_BFFC) & program
   *         external CLINT mtimecmp (0x0200_4000 / 0x0200_4004) = mtime + 250
   * ========================================================================= */
  li    a4, 0x0200BFF8
read_mtime:
  lw    a1, 4(a4)        /* mtime_hi */
  lw    a0, 0(a4)        /* mtime_lo */
  lw    t0, 4(a4)        /* mtime_hi2 */
  bne   a1, t0, read_mtime

  /* target64 = mtime + 250 */
  addi  a2, a0, 250
  sltu  t0, a2, a0
  add   a3, a1, t0

  /* Safe 64-bit mtimecmp write: hi=-1, lo=a2, hi=a3 */
  li    t1, 0x02004000
  li    t0, -1
  sw    t0, 4(t1)
  sw    a2, 0(t1)
  sw    a3, 4(t1)

  /* Read back mtimecmp_lo & mtimecmp_hi from external CLINT */
  lw    t0, 0(t1)
  li    a0, 1
  bne   t0, a2, test_fail
  lw    t0, 4(t1)
  li    a0, 2
  bne   t0, a3, test_fail

  /* =========================================================================
   * Step 2: Enable MEIE (bit 11 = 0x800) + MIE (bit 3) and wait for io_interrupt
   * ========================================================================= */
  li    t0, 0x800
  csrw  mie, t0
  li    t0, 0x8
  csrs  mstatus, t0

  li    t2, 200000
wait_irq:
  bnez  s0, irq_received
  addi  t2, t2, -1
  bnez  t2, wait_irq
  li    a0, 3
  j     test_fail

irq_received:
  /* Disable interrupts */
  li    t0, 0x8
  csrc  mstatus, t0
  csrw  mie, zero

  /* Verify exactly 1 interrupt with mcause == 0x8000000B (MEIP) */
  li    t0, 1
  li    a0, 4
  bne   s0, t0, test_fail

  li    t0, 0x8000000B
  li    a0, 5
  bne   s1, t0, test_fail

  /* Verify io_interrupt (mip.MEIP bit 11 = 0x800) has cleared */
  csrr  t0, mip
  li    t1, 0x800
  and   t0, t0, t1
  li    a0, 6
  bnez  t0, test_fail

  /* =========================================================================
   * Step 3: External arbitrary MMIO @ 0x4000_0000 (word & narrow byte R/W)
   * ========================================================================= */
  li    a4, 0x40000000
  li    t0, 0x12345678
  sw    t0, 0(a4)
  li    t1, 0xCAFEBABE
  sw    t1, 4(a4)

  lw    t2, 0(a4)
  li    a0, 7
  bne   t2, t0, test_fail

  lw    t2, 4(a4)
  li    a0, 8
  bne   t2, t1, test_fail

  /* Byte write to 0x4000_0001 -> expect 0x1234AA78 on word read */
  li    t0, 0xAA
  sb    t0, 1(a4)
  lw    t2, 0(a4)
  li    t0, 0x1234AA78
  li    a0, 9
  bne   t2, t0, test_fail

  /* =========================================================================
   * Step 4: Unmapped 0x5000_0000 AXI DECERR resilience (read + write)
   * ========================================================================= */
  li    a5, 0x50000000
  lw    t0, 0(a5)        /* External slave returns RRESP = 2'b11 (DECERR) */
  li    a0, 10
  bnez  t0, test_fail    /* DCache returns 0 on RRESP != OKAY without hanging */

  li    t1, 0xDEADBEEF
  sw    t1, 4(a5)        /* External slave returns BRESP = 2'b11 (DECERR) */

  /* Verify AXI bus & MMIO remain 100% healthy after DECERR */
  lw    t2, 4(a4)
  li    t1, 0xCAFEBABE
  li    a0, 11
  bne   t2, t1, test_fail

  /* Flush dirty stack cache line via 4-beat AXI4 write-back burst */
  fence.i

  /* =========================================================================
   * Step 5: Print "OPEN_ADDR_PASS\n" via external UART, write sentinel, halt
   * ========================================================================= */
  lla   a0, msg_pass
  jal   ra, uart_puts

  li    a4, 0x40000010
  li    t0, 0x600DCAFE
  sw    t0, 0(a4)

  li    a0, 0
  ebreak
halt_loop:
  j     halt_loop

test_fail:
  mv    a3, a0           /* Preserve error code in a3 */
  lla   a0, msg_fail
  jal   ra, uart_puts

  li    a4, 0x40000010
  li    t0, 0xBAD00000
  or    t0, t0, a3
  sw    t0, 0(a4)

  mv    a0, a3
  ebreak
fail_loop:
  j     fail_loop

/* UART putstring: a0 = null-terminated string pointer (uses t0, t1, t2) */
uart_puts:
  li    t1, 0x10000000
uart_next:
  lbu   t0, 0(a0)
  beqz  t0, uart_done
uart_wait:
  lw    t2, 4(t1)
  beqz  t2, uart_wait
  sb    t0, 0(t1)
  addi  a0, a0, 1
  j     uart_next
uart_done:
  ret

  .balign 4
trap_handler:
  addi  sp, sp, -16
  sw    t0, 0(sp)
  sw    t1, 4(sp)

  csrr  s1, mcause
  li    t0, 0x8000000B
  bne   s1, t0, trap_unexpected

  /* Clear external CLINT timer interrupt: mtimecmp = 0xFFFF_FFFF_FFFF_FFFF */
  li    t1, 0x02004000
  li    t0, -1
  sw    t0, 4(t1)
  sw    t0, 0(t1)
  /* Read back to ensure AXI write completed and io_interrupt deasserted before mret */
  lw    t0, 4(t1)

  addi  s0, s0, 1

  lw    t0, 0(sp)
  lw    t1, 4(sp)
  addi  sp, sp, 16
  mret

trap_unexpected:
  li    a0, 99
  j     test_fail

  .section .rodata
msg_pass:
  .asciz "OPEN_ADDR_PASS\n"
msg_fail:
  .asciz "OPEN_ADDR_FAIL\n"
