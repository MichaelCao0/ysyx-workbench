/* Stage A Linux-Capable RV32IMAC + Sv32 + CLINT/PLIC Post-DRC Gate-Level Test
 * Target: rv32imac_asic_slim (RAM 0x8000_0000..0x8000_7FFF, compact < 2,500 cyc)
 *
 * Self-checking 6-phase architectural suite:
 *   Bit 0 (0x01): RV32C 16-bit compressed instructions + fence.i sync
 *   Bit 1 (0x02): RV32M hardware MulDiv (mul/mulh/div/rem/divu/remu + signed + /0)
 *   Bit 2 (0x04): RV32A atomics (lr.w/sc.w + amoswap/amoadd/amoand/amoor/amomax)
 *   Bit 3 (0x08): Real Sv32 2-level PTW + I-TLB/D-TLB (S-mode VA 0xC000_1000 -> PA 0x8000_6000)
 *   Bit 4 (0x10): On-chip CLINT (mtime advances + mtimecmp -> MTIP mcause=0x8000_0007 -> mret)
 *   Bit 5 (0x20): On-chip PLIC + io_ext_irq[10] (priority/enable/claim=10/complete -> mret)
 *   Pass:         phase_mask 0x0000_003F -> 0x8000_7FF4, magic 0x5A1A_C0DE -> 0x8000_7FF0
 */
    .section .text
    .option norvc
    .globl _start

_start:
    /* Persistent registers across phases:
     *   s10 = accumulated phase bitmask (0x00 .. 0x3F)
     *   s11 = status base 0x8000_7FF0 (0=marker, +4=phase_mask)
     *   s5  = S-mode ECALL trap confirmed
     *   s6  = CLINT MTIP trap confirmed
     *   s7  = PLIC MEIP trap confirmed
     */
    li      s10, 0
    li      s11, 0x80007FF0
    li      s5, 0
    li      s6, 0
    li      s7, 0
    sw      zero, 4(s11)

    /* Install direct-mode M-mode trap handler (4-byte aligned) */
    lla     t0, trap_handler
    csrw    mtvec, t0
    csrw    medeleg, zero
    csrw    mideleg, zero
    csrw    mie, zero
    csrw    mstatus, zero

    /* =====================================================================
     * Phase 0 (Bit 0 = 0x01): RV32C 16-bit Compressed Instructions + fence.i
     * Exercises: c.li, c.addi, c.mv, c.add, c.sw, c.lw, c.beqz, c.j
     * ===================================================================== */
    li      a0, 0x80007000
    .option push
    .option rvc
    c.li    a1, 13              /* a1 = 13 */
    c.addi  a1, 11              /* a1 = 24 */
    c.mv    a2, a1              /* a2 = 24 */
    c.addi  a2, -7              /* a2 = 17 */
    c.add   a1, a2              /* a1 = 41 */
    c.sw    a1, 4(a0)           /* mem[0x80007004] = 41 */
    c.li    a3, 0               /* a3 = 0 */
    c.lw    a3, 4(a0)           /* a3 = 41 */
    c.addi  a3, -20             /* a3 = 21 */
    c.addi  a3, -21             /* a3 = 0 */
    c.beqz  a3, rvc_br_ok       /* taken */
    j       fail_rvc
rvc_br_ok:
    c.addi  a1, 1               /* a1 = 42 */
    c.j     rvc_done            /* jump over fail */
    j       fail_rvc
rvc_done:
    .option pop

    li      t0, 42
    bne     a1, t0, fail_rvc
    /* Re-align instruction stream to 4-byte boundary after exercising 2B straddle */
    .option push
    .option rvc
    .balign 4
    .option pop
    /* Exercise external io_fencei_req / io_fencei_done handshake */
    fence.i

    ori     s10, s10, 0x01
    sw      s10, 4(s11)

    /* =====================================================================
     * Phase 1 (Bit 1 = 0x02): RV32M Hardware MulDiv (Opt-2)
     * Exercises: mul, mulh, div, rem, divu, remu (signed neg + div-by-zero)
     * ===================================================================== */
    /* Positive * negative and positive / negative */
    li      a0, 0x76543210
    li      a1, -0x01234567     /* 0xFEDCBA99 */
    mul     a2, a0, a1
    mulh    a3, a0, a1
    div     a4, a0, a1
    rem     a5, a0, a1

    li      t0, 0xca718b90
    bne     a2, t0, fail_muldiv_1
    li      t0, 0xff795e36
    bne     a3, t0, fail_muldiv_2
    li      t0, -104
    bne     a4, t0, fail_muldiv_3
    li      t0, 56
    bne     a5, t0, fail_muldiv_4

    /* Negative dividend / positive divisor */
    li      a0, -1000
    li      a1, 37
    div     a2, a0, a1
    rem     a3, a0, a1
    li      t0, -27
    bne     a2, t0, fail_muldiv_5
    li      t0, -1
    bne     a3, t0, fail_muldiv_6

    /* Unsigned divu / remu with MSB=1 dividend */
    li      a0, 0x80000005
    li      a1, 10
    divu    a2, a0, a1
    remu    a3, a0, a1
    li      t0, 0x0ccccccd
    bne     a2, t0, fail_muldiv_7
    li      t0, 3
    bne     a3, t0, fail_muldiv_8

    /* Division-by-zero architectural edge cases */
    li      a0, 0x76543210
    div     a2, a0, zero
    rem     a3, a0, zero
    divu    a4, a0, zero
    remu    a5, a0, zero
    li      t0, -1
    bne     a2, t0, fail_muldiv_9
    bne     a3, a0, fail_muldiv_10
    bne     a4, t0, fail_muldiv_11
    bne     a5, a0, fail_muldiv_12

    ori     s10, s10, 0x02
    sw      s10, 4(s11)

    /* =====================================================================
     * Phase 2 (Bit 2 = 0x04): RV32A Atomics
     * Exercises: lr.w + sc.w (success=0), amoswap.w, amoadd.w, amoand.w,
     *            amoor.w, amomax.w (signed negative comparison)
     * ===================================================================== */
    li      a0, 0x80007010
    li      t0, 0x12345678
    sw      t0, 0(a0)

    /* lr.w + sc.w */
    lr.w    t1, (a0)
    bne     t1, t0, fail_amo_1
    li      t2, 0x10000005
    sc.w    t3, t2, (a0)
    bnez    t3, fail_amo_2
    lw      t1, 0(a0)
    bne     t1, t2, fail_amo_3

    /* amoswap.w: old=0x10000005 -> new=0x00000020 */
    li      t0, 0x00000020
    amoswap.w t1, t0, (a0)
    bne     t1, t2, fail_amo_4

    /* amoadd.w: old=0x00000020 -> new=0x00000035 */
    li      t2, 0x00000015
    amoadd.w t1, t2, (a0)
    bne     t1, t0, fail_amo_5

    /* amoand.w: old=0x00000035 -> new=0x00000005 */
    li      t0, 0x00000035
    li      t2, 0x0000000F
    amoand.w t1, t2, (a0)
    bne     t1, t0, fail_amo_6

    /* amoor.w: old=0x00000005 -> new=0x800000F5 (signed negative) */
    li      t0, 0x00000005
    li      t2, 0x800000F0
    amoor.w t1, t2, (a0)
    bne     t1, t0, fail_amo_7

    /* amomax.w: max(0x800000F5, -10=0xFFFFFFF6) = 0xFFFFFFF6 */
    li      t0, 0x800000F5
    li      t2, -10
    amomax.w t1, t2, (a0)
    bne     t1, t0, fail_amo_8
    lw      t3, 0(a0)
    bne     t3, t2, fail_amo_9

    ori     s10, s10, 0x04
    sw      s10, 4(s11)

    /* =====================================================================
     * Phase 3 (Bit 3 = 0x08): Real Sv32 2-Level Page Table Walk + I/D-TLB
     *   Root L1 PT @ PA 0x8000_4000 (PPN = 0x80004)
     *     VPN[1]=0x200 (@ 0x8000_4800): 4 MiB superpage 0x8000_0000 V|R|W|X|A|D (0x2000_00CF)
     *     VPN[1]=0x300 (@ 0x8000_4C00): non-leaf -> L0 PT @ 0x8000_5000 (0x2000_1401)
     *   L0 PT @ PA 0x8000_5000 (PPN = 0x80005)
     *     VPN[0]=0x001 (@ 0x8000_5004): 4 KiB leaf -> PA 0x8000_6000 V|R|W|A|D (0x2000_18C7)
     * ===================================================================== */
    /* Clear physical target word @ 0x8000_6000 so write is unfakeable */
    li      t0, 0x80006000
    sw      zero, 0(t0)

    /* Write L1 identity superpage PTE @ 0x8000_4800 */
    li      t0, 0x80004800
    li      t1, 0x200000CF
    sw      t1, 0(t0)

    /* Write L1 non-leaf PTE @ 0x8000_4C00 -> L0 table @ 0x8000_5000 */
    li      t0, 0x80004C00
    li      t1, 0x20001401
    sw      t1, 0(t0)

    /* Write L0 leaf PTE @ 0x8000_5004 -> PA 0x8000_6000 */
    li      t0, 0x80005004
    li      t1, 0x200018C7
    sw      t1, 0(t0)

    /* Enable Sv32 (MODE=1, ASID=1, PPN=0x80004 -> 0x8048_0004) and flush TLB */
    li      t0, 0x80480004
    csrw    satp, t0
    sfence.vma zero, zero

    /* Drop from M-mode to S-mode via mret (MPP = 01 = S-mode, MIE = 0) */
    li      t0, 0x00000800
    csrw    mstatus, t0
    lla     t0, smode_entry
    csrw    mepc, t0
    li      a7, 0
    mret

smode_entry:
    /* Running in S-mode under Sv32!
     * I-fetch triggers L1 superpage I-TLB walk; store triggers 2-level D-TLB walk. */
    li      t0, 0xC0001000
    li      t1, 0xCAFEBABE
    sw      t1, 0(t0)           /* VA 0xC000_1000 -> PA 0x8000_6000 */
    lw      t2, 0(t0)           /* D-TLB hit readback via VA 0xC000_1000 */
    bne     t2, t1, smode_mismatch
    li      a7, 0x5A32
    ecall                       /* Traps to M-mode with mcause == 9 */
smode_mismatch:
    li      a7, 0xBAD0
    ecall

sv32_return:
    /* Back in M-mode after S-mode ECALL (mcause == 9) */
    li      t0, 1
    bne     s5, t0, fail_sv32_1
    li      t0, 0x5A32
    bne     a7, t0, fail_sv32_2

    /* Disable Sv32 and verify physical address 0x8000_6000 holds 0xCAFE_BABE */
    csrw    satp, zero
    sfence.vma zero, zero
    li      t0, 0x80006000
    lw      t1, 0(t0)
    li      t2, 0xCAFEBABE
    bne     t1, t2, fail_sv32_3

    ori     s10, s10, 0x08
    sw      s10, 4(s11)

    /* =====================================================================
     * Phase 4 (Bit 4 = 0x10): On-Chip CLINT (0x0200_0000)
     *   mtime @ 0x0200_BFF8, mtimecmp @ 0x0200_4000 (+4 high)
     * ===================================================================== */
    li      a0, 0x0200BFF8
    lw      t0, 0(a0)           /* Initial mtime_lo */
    li      t2, 64
wait_mtime_tick:
    lw      t1, 0(a0)
    bne     t1, t0, mtime_advanced
    addi    t2, t2, -1
    bnez    t2, wait_mtime_tick
    j       fail_clint_1

mtime_advanced:
    /* Program mtimecmp = mtime + 4 (lo first while hi=0xFFFFFFFF, then hi=0) */
    li      a1, 0x02004000
    addi    t1, t1, 4
    sw      t1, 0(a1)
    sw      zero, 4(a1)

    /* Enable MTIE (bit 7 = 0x80) and mstatus.MIE (bit 3 = 0x8) */
    li      s6, 0
    li      t0, 0x00000080
    csrw    mie, t0
    csrsi   mstatus, 8

    /* Wait for Machine Timer Interrupt (mcause == 0x8000_0007) -> mret */
    li      t2, 200
wait_mtip:
    bnez    s6, clint_irq_ok
    addi    t2, t2, -1
    bnez    t2, wait_mtip
    j       fail_clint_2

clint_irq_ok:
    csrci   mstatus, 8
    csrw    mie, zero
    csrr    t0, mip
    andi    t0, t0, 0x80
    bnez    t0, fail_clint_3

    ori     s10, s10, 0x10
    sw      s10, 4(s11)

    /* =====================================================================
     * Phase 5 (Bit 5 = 0x20): On-Chip PLIC (0x0C00_0000) + io_ext_irq[10]
     *   prio[10] @ 0x0C00_0028, enable0 @ 0x0C00_2000,
     *   thresh0  @ 0x0C20_0000, claim/complete0 @ 0x0C20_0004,
     *   TB IRQ10 trigger sentinel @ 0x8000_7FE0
     * ===================================================================== */
    li      t0, 0x0C000028
    li      t1, 1
    sw      t1, 0(t0)           /* Priority[10] = 1 */

    li      t0, 0x0C002000
    li      t1, 0x00000400      /* Enable IRQ 10 (1 << 10) for M-mode ctx 0 */
    sw      t1, 0(t0)

    li      t0, 0x0C200000
    sw      zero, 0(t0)         /* Threshold[0] = 0 */

    /* Ask TB to assert io_ext_irq[10] = 1 */
    li      s7, 0
    li      t0, 0x80007FE0
    li      t1, 1
    sw      t1, 0(t0)

    /* Enable MEIE (bit 11 = 0x800) and mstatus.MIE (bit 3 = 0x8) */
    li      t0, 0x00000800
    csrw    mie, t0
    csrsi   mstatus, 8

    /* Wait for Machine External Interrupt (mcause == 0x8000_000B) -> mret */
    li      t2, 100
wait_meip:
    bnez    s7, plic_irq_ok
    addi    t2, t2, -1
    bnez    t2, wait_meip
    j       fail_plic_1

plic_irq_ok:
    csrci   mstatus, 8
    csrw    mie, zero
    /* Verify claim register now returns 0 (no pending IRQ) */
    li      t0, 0x0C200004
    lw      t1, 0(t0)
    bnez    t1, fail_plic_2

    ori     s10, s10, 0x20
    sw      s10, 4(s11)

    /* =====================================================================
     * Final PASS: write phase_mask (0x3F) to 0x8000_7FF4,
     *             write magic 0x5A1A_C0DE to 0x8000_7FF0, then spin
     * ===================================================================== */
    sw      s10, 4(s11)
    li      t0, 0x5A1AC0DE
    sw      t0, 0(s11)
pass_loop:
    j       pass_loop

    /* =====================================================================
     * Unified M-mode Trap Handler (scratch: t0, t1, t3, t4; preserves t2, s*)
     * ===================================================================== */
    .option push
    .option rvc
    .balign 4
    .option pop
trap_handler:
    csrr    t0, mcause

    /* 1. S-mode ECALL (mcause == 9) */
    li      t1, 9
    bne     t0, t1, chk_mtip
    li      s5, 1
    /* Return to sv32_return in M-mode (MPP = 11 -> 0x1800) */
    li      t3, 0x00001800
    csrw    mstatus, t3
    lla     t3, sv32_return
    csrw    mepc, t3
    mret

chk_mtip:
    /* 2. Machine Timer Interrupt (mcause == 0x8000_0007) */
    li      t1, 0x80000007
    bne     t0, t1, chk_meip
    li      t3, 0x02004000
    li      t4, -1
    sw      t4, 4(t3)           /* mtimecmp_hi = 0xFFFF_FFFF (clears MTIP) */
    sw      t4, 0(t3)           /* mtimecmp_lo = 0xFFFF_FFFF */
    li      s6, 1
    mret

chk_meip:
    /* 3. Machine External Interrupt (mcause == 0x8000_000B) */
    li      t1, 0x8000000B
    bne     t0, t1, fail_unexpected_trap
    li      t3, 0x0C200004
    lw      t4, 0(t3)           /* PLIC claim */
    li      t1, 10
    bne     t4, t1, fail_plic_claim
    li      t1, 0x80007FE0
    sw      zero, 0(t1)         /* Deassert TB io_ext_irq[10] */
    sw      t4, 0(t3)           /* PLIC complete (write 10) */
    li      s7, 1
    mret

    /* =====================================================================
     * Failure Markers (written to 0x8000_7FF0 for instant diagnosis)
     * ===================================================================== */
fail_rvc:             li t0, 0xDEAD0001; j report_fail
fail_muldiv_1:        li t0, 0xDEAD0011; j report_fail
fail_muldiv_2:        li t0, 0xDEAD0012; j report_fail
fail_muldiv_3:        li t0, 0xDEAD0013; j report_fail
fail_muldiv_4:        li t0, 0xDEAD0014; j report_fail
fail_muldiv_5:        li t0, 0xDEAD0015; j report_fail
fail_muldiv_6:        li t0, 0xDEAD0016; j report_fail
fail_muldiv_7:        li t0, 0xDEAD0017; j report_fail
fail_muldiv_8:        li t0, 0xDEAD0018; j report_fail
fail_muldiv_9:        li t0, 0xDEAD0019; j report_fail
fail_muldiv_10:       li t0, 0xDEAD001A; j report_fail
fail_muldiv_11:       li t0, 0xDEAD001B; j report_fail
fail_muldiv_12:       li t0, 0xDEAD001C; j report_fail
fail_amo_1:           li t0, 0xDEAD0021; j report_fail
fail_amo_2:           li t0, 0xDEAD0022; j report_fail
fail_amo_3:           li t0, 0xDEAD0023; j report_fail
fail_amo_4:           li t0, 0xDEAD0024; j report_fail
fail_amo_5:           li t0, 0xDEAD0025; j report_fail
fail_amo_6:           li t0, 0xDEAD0026; j report_fail
fail_amo_7:           li t0, 0xDEAD0027; j report_fail
fail_amo_8:           li t0, 0xDEAD0028; j report_fail
fail_amo_9:           li t0, 0xDEAD0029; j report_fail
fail_sv32_1:          li t0, 0xDEAD0031; j report_fail
fail_sv32_2:          li t0, 0xDEAD0032; j report_fail
fail_sv32_3:          li t0, 0xDEAD0033; j report_fail
fail_clint_1:         li t0, 0xDEAD0041; j report_fail
fail_clint_2:         li t0, 0xDEAD0042; j report_fail
fail_clint_3:         li t0, 0xDEAD0043; j report_fail
fail_plic_1:          li t0, 0xDEAD0051; j report_fail
fail_plic_2:          li t0, 0xDEAD0052; j report_fail
fail_plic_claim:      li t0, 0xDEAD0053; j report_fail
fail_unexpected_trap: li t0, 0xDEAD00FF; j report_fail

report_fail:
    sw      s10, 4(s11)
    sw      t0, 0(s11)
fail_loop:
    j       fail_loop
