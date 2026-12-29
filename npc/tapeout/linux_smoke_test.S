/*
 * Standalone Baremetal RV32IMAC Smoke Test for Single-File ysyx_26070001_linux.v
 * Exercises ALL three AXI4 write paths under a strict AXI4ToAPB coupled-handshake slave:
 *   1. DC_UNC_AW (single-beat MMIO): word/byte/unaligned-halfword (P2-5: addr[1:0]==01
 *      upgraded to awsize=2 with aligned awaddr[1:0]==00) on UART scratch 0x1000_0010.
 *   2. WB_AW (8-beat dirty write-back buffer): 3-way conflict on set 0 (0x8001_0000,
 *      0x8001_2000, 0x8001_4000) evicts a dirty line into WB_AW, then reads back all
 *      8 words from RAM after re-eviction to prove intact 8-beat burst write-back.
 *   3. DC_FLUSH_AW (8-beat fence.i flush): dirty writes to 0x8001_6000..0x8001_601C
 *      followed by fence.i flush, then readback verification.
 *   4. Prints "LINUX_TAPEOUT_PASS\n" to external UART @ 0x1000_0000 and writes
 *      0x5555 to external Finisher @ 0x0010_0000 to pass.
 */

  .section .text.start, "ax"
  .globl _start

_start:
  li    sp, 0x80020000

  /* =========================================================================
   * Step 1: Uncached MMIO (DC_UNC_AW + DC_UNC_AR) incl. P2-5 halfword @ +1
   * ========================================================================= */
  li    s0, 0x10000010
  li    t0, 0x11223344
  sw    t0, 0(s0)
  lw    t1, 0(s0)
  li    a0, 1
  bne   t1, t0, test_fail

  /* Unaligned halfword store/load at pa[1:0] == 2'b01 (0x1000_0011):
   * Tests P2-5 (dc_size=1, pa[1:0]=01 -> awsize=2, awaddr aligned to 0x1000_0010, wstrb=0x6) */
  li    t0, 0xBEEF
  sh    t0, 1(s0)
  lhu   t1, 1(s0)
  li    a0, 2
  bne   t1, t0, test_fail

  /* Verify full word became 0x11BEEF44 */
  lw    t1, 0(s0)
  li    t2, 0x11BEEF44
  li    a0, 3
  bne   t1, t2, test_fail

  /* =========================================================================
   * Step 2: 8-beat WB_AW dirty write-back eviction (2-way DCache, 8 KiB stride)
   *         Lines 0x8001_0000, 0x8001_2000, 0x8001_4000 all map to set 0!
   * ========================================================================= */
  li    s1, 0x80010000
  li    s2, 0x80012000
  li    s3, 0x80014000

  /* Fill all 8 words of line A (way 0) */
  li    t0, 0xA0000000
  li    t1, 0
fill_a:
  add   t2, t0, t1
  add   t3, s1, t1
  sw    t2, 0(t3)
  addi  t1, t1, 4
  li    t4, 32
  blt   t1, t4, fill_a

  /* Fill line B (way 1, same set 0) */
  li    t0, 0xB0000000
  sw    t0, 0(s2)
  addi  t0, t0, 4
  sw    t0, 4(s2)

  /* Write line C (same set 0) -> forces dirty eviction of line A into WB_AW! */
  li    t0, 0xC0000000
  sw    t0, 0(s3)
  addi  t0, t0, 4
  sw    t0, 4(s3)

  /* Read back all 8 words of evicted line A from RAM (evicts line B into WB_AW) */
  li    t0, 0xA0000000
  li    t1, 0
check_a:
  add   t2, t0, t1
  add   t3, s1, t1
  lw    t5, 0(t3)
  li    a0, 4
  bne   t5, t2, test_fail
  addi  t1, t1, 4
  li    t4, 32
  blt   t1, t4, check_a

  /* =========================================================================
   * Step 3: 8-beat DC_FLUSH_AW via fence.i
   * ========================================================================= */
  li    s4, 0x80016000
  li    t0, 0xD1234560
  li    t1, 0
fill_d:
  add   t2, t0, t1
  add   t3, s4, t1
  sw    t2, 0(t3)
  addi  t1, t1, 4
  li    t4, 32
  blt   t1, t4, fill_d

  /* Flush ALL dirty lines (line C, line D, stack) via DC_FLUSH_AW 8-beat bursts */
  fence.i

  /* Verify line D, line B, and line C survived WB_AW + DC_FLUSH_AW intact */
  li    t0, 0xD1234560
  li    t1, 0
check_d:
  add   t2, t0, t1
  add   t3, s4, t1
  lw    t5, 0(t3)
  li    a0, 5
  bne   t5, t2, test_fail
  addi  t1, t1, 4
  li    t4, 32
  blt   t1, t4, check_d

  lw    t5, 0(s2)
  li    t0, 0xB0000000
  li    a0, 6
  bne   t5, t0, test_fail

  lw    t5, 0(s3)
  li    t0, 0xC0000000
  li    a0, 7
  bne   t5, t0, test_fail

  /* =========================================================================
   * Step 4: Print "LINUX_TAPEOUT_PASS\n" to external UART & pass via Finisher
   * ========================================================================= */
  lla   a0, msg_pass
  jal   ra, uart_puts

  li    t0, 0x00100000
  li    t1, 0x5555
  sw    t1, 0(t0)
pass_loop:
  j     pass_loop

test_fail:
  mv    s5, a0
  lla   a0, msg_fail
  jal   ra, uart_puts

  li    t0, 0x00100000
  slli  t1, s5, 16
  li    t2, 0x3333
  or    t1, t1, t2
  sw    t1, 0(t0)
fail_loop:
  j     fail_loop

uart_puts:
  li    t1, 0x10000000
uart_next:
  lbu   t0, 0(a0)
  beqz  t0, uart_done
  sb    t0, 0(t1)
  addi  a0, a0, 1
  j     uart_next
uart_done:
  ret

  .section .rodata
msg_pass:
  .asciz "LINUX_TAPEOUT_PASS\n"
msg_fail:
  .asciz "LINUX_TAPEOUT_FAIL\n"
