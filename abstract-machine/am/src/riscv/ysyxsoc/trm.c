#include <am.h>
#include <klib-macros.h>

extern char _heap_start;
extern char _pmem_start;
int main(const char *args);

#define UART_BASE 0x10000000u
#define PMEM_SIZE (8u * 1024u * 1024u)
#define PMEM_END  ((uintptr_t)&_pmem_start + PMEM_SIZE)

Area heap = RANGE(&_heap_start, PMEM_END);
static const char mainargs[MAINARGS_MAX_LEN] = TOSTRING(MAINARGS_PLACEHOLDER);

void putch(char ch) {
  volatile unsigned char *uart = (volatile unsigned char *)UART_BASE;
  while ((uart[5] & 0x20u) == 0u) {}
  uart[0] = (unsigned char)ch;
}

void halt(int code) {
  volatile unsigned char *uart = (volatile unsigned char *)UART_BASE;
  while ((uart[5] & 0x40u) == 0u) {}
  asm volatile("mv a0, %0; ebreak" : : "r"(code));
  while (1) {}
}

static void uart16550_init(void) {
  volatile unsigned char *uart = (volatile unsigned char *)UART_BASE;
  uart[3] = 0x80u; // LCR: DLAB=1
  uart[0] = 0x01u; // DLL: divisor = 1 (fast real UART16550 TX/RX in sim)
  uart[1] = 0x00u; // DLM
  uart[3] = 0x03u; // LCR: 8N1, DLAB=0
  uart[2] = 0x07u; // FCR: enable & reset TX/RX FIFOs
}

void _trm_init() {
  uart16550_init();
  int ret = main(mainargs);
  halt(ret);
}
