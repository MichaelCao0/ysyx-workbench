  .section .text
  .global _start
_start:
  lui x5, 0x80080
  lui x7, 0x12345
  addi x6, x0, 0x678
  add x8, x7, x6
  sw x8, 0(x5)
  addi x10, x0, 0
  ebreak
