.section entry, "ax"
.globl _start
.type _start, @function

# First-Stage Bootloader (FSBL) executing via SPI Flash XIP at 0x3000_0000.
# Copies .text/.rodata/.data payload from Flash LMA to QSPI PSRAM VMA (0x8000_0000),
# zeroes .bss, flushes DCache & invalidates ICache (fence.i), sets sp, and jumps to _trm_init.
_start:
  mv   s0, zero
  la   t0, _payload_lma
  la   t1, _payload_vma_start
  la   t2, _payload_vma_end
1:
  bgeu t1, t2, 2f
  lw   a0, 0(t0)
  sw   a0, 0(t1)
  addi t0, t0, 4
  addi t1, t1, 4
  j    1b
2:
  la   t1, _bss_start
  la   t2, _bss_end
3:
  bgeu t1, t2, 4f
  sw   zero, 0(t1)
  addi t1, t1, 4
  j    3b
4:
  fence.i
  la   sp, _stack_pointer
  la   t0, _trm_init
  jr   t0

.size _start, . - _start
