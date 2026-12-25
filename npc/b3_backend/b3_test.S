/* RV32EM Post-DRC Gate-Level Netlist Verification Program
 * Exercises:
 *  1. RV32I ALU + branches/loop (ICache cold miss -> hit, Gshare/BTB)
 *  2. RV32M mul, mulh, div, rem (multi-cycle rv32e_muldiv)
 *  3. DCache store -> unaligned sh/lh (cross-word & odd-byte) ->
 *     dirty eviction -> WB-Buffer drain -> RAM writeback -> reload
 *  4. Sentinel write 0x600D_CAFE to MMIO watch address 0x1000_0000
 */
    .section .text
    .globl _start
_start:
    /* 1. RV32I ALU + branch loop (a0 = 1..10): sum=55, xor=0x40 */
    li      a0, 1
    li      a1, 0
    li      a2, 0
    li      a3, 11
loop_alu:
    add     a1, a1, a0
    slli    a4, a2, 1
    xor     a2, a4, a0
    addi    a0, a0, 1
    bne     a0, a3, loop_alu

    li      t0, 55
    bne     a1, t0, fail_1
    li      t0, 0x40
    bne     a2, t0, fail_2

    /* 2. RV32M mul + mulh + div + rem */
    /* a0 = 0x76543210, a1 = -0x01234567 (0xFEDCBA99) */
    li      a0, 0x76543210
    li      a1, -0x01234567
    mul     a2, a0, a1
    mulh    a3, a0, a1
    div     a4, a0, a1
    rem     a5, a0, a1

    li      t0, 0xca718b90      /* expected mul  */
    bne     a2, t0, fail_3
    li      t0, 0xff795e36      /* expected mulh */
    bne     a3, t0, fail_4
    li      t0, -104            /* expected div  (0xffffff98) */
    bne     a4, t0, fail_5
    li      t0, 0x00000038      /* expected rem  (488) */
    bne     a5, t0, fail_6

    /* 3. DCache store -> unaligned sh/lh -> dirty eviction -> WB -> reload */
    /* NUM_SETS=16, 16B/line => 256B (0x100) stride aliases to same DCache set 0 */
    li      t0, 0x80002000      /* Line A (set 0) */
    li      t1, 0x80002100      /* Line B (set 0, forces dirty eviction of A) */
    li      t2, 0x80002200      /* Line C (set 0, forces eviction of B & drains WB) */

    /* Fill Line A (4 words) */
    li      a0, 0x11223344
    sw      a0, 0(t0)
    li      a0, 0x55667788
    sw      a0, 4(t0)
    li      a0, 0x99aabbcc
    sw      a0, 8(t0)
    li      a0, 0xddeeff00
    sw      a0, 12(t0)

    /* Unaligned sh across word 0 / word 1 boundary (addr = 0x80002003) */
    li      a0, 0xbeef
    sh      a0, 3(t0)
    /* Odd-offset sh inside word 2 (addr = 0x80002009) */
    li      a0, 0xcafe
    sh      a0, 9(t0)

    /* Immediate unaligned lh check (cache hit path) */
    lh      a1, 3(t0)
    li      a2, 0xffffbeef
    bne     a1, a2, fail_7
    lh      a1, 9(t0)
    li      a2, 0xffffcafe
    bne     a1, a2, fail_8

    /* Force dirty eviction of Line A -> WB-Buffer -> RAM */
    li      a0, 0xa5a55a5a
    sw      a0, 0(t1)
    li      a0, 0x13572468
    sw      a0, 12(t1)

    /* Force dirty eviction of Line B (guaranteed drain of Line A to RAM) */
    lw      a0, 0(t2)

    /* Reload Line A from external RAM and verify all 4 words + unaligned lh */
    lw      a0, 0(t0)
    li      a1, 0xef223344
    bne     a0, a1, fail_9
    lw      a0, 4(t0)
    li      a1, 0x556677be
    bne     a0, a1, fail_10
    lw      a0, 8(t0)
    li      a1, 0x99cafecc
    bne     a0, a1, fail_11
    lw      a0, 12(t0)
    li      a1, 0xddeeff00
    bne     a0, a1, fail_12
    lh      a0, 3(t0)
    li      a1, 0xffffbeef
    bne     a0, a1, fail_13

    /* Reload Line B from external RAM and verify dirty writeback */
    lw      a0, 0(t1)
    li      a1, 0xa5a55a5a
    bne     a0, a1, fail_14
    lw      a0, 12(t1)
    li      a1, 0x13572468
    bne     a0, a1, fail_15

    /* 4. PASS: write sentinel 0x600D_CAFE to watch address 0x1000_0000 */
    li      s0, 0x10000000
    li      s1, 0x600dcafe
    sw      s1, 0(s0)
    ebreak
hang:
    j       hang

fail_1:  li s1, 0xdead0001; j report_fail
fail_2:  li s1, 0xdead0002; j report_fail
fail_3:  li s1, 0xdead0003; j report_fail
fail_4:  li s1, 0xdead0004; j report_fail
fail_5:  li s1, 0xdead0005; j report_fail
fail_6:  li s1, 0xdead0006; j report_fail
fail_7:  li s1, 0xdead0007; j report_fail
fail_8:  li s1, 0xdead0008; j report_fail
fail_9:  li s1, 0xdead0009; j report_fail
fail_10: li s1, 0xdead000a; j report_fail
fail_11: li s1, 0xdead000b; j report_fail
fail_12: li s1, 0xdead000c; j report_fail
fail_13: li s1, 0xdead000d; j report_fail
fail_14: li s1, 0xdead000e; j report_fail
fail_15: li s1, 0xdead000f; j report_fail
report_fail:
    li      s0, 0x10000000
    sw      s1, 0(s0)
    ebreak
    j       hang
