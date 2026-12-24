#include <am.h>
#include <klib-macros.h>

extern char _heap_start;
int main(const char *args);

extern char _pmem_start;
#ifdef __PLATFORM_YSYXSOC
#define PMEM_SIZE (8 * 1024 * 1024)
#else
#define PMEM_SIZE (128 * 1024 * 1024)
#endif
#define PMEM_END  ((uintptr_t)&_pmem_start + PMEM_SIZE)

Area heap = RANGE(&_heap_start, PMEM_END);
static const char mainargs[MAINARGS_MAX_LEN] = TOSTRING(MAINARGS_PLACEHOLDER); // defined in CFLAGS

void putch(char ch) {
#ifdef __PLATFORM_YSYXSOC
  volatile unsigned char *uart = (volatile unsigned char *)0x10000000;
  while ((uart[5] & 0x20) == 0) {}
  uart[0] = (unsigned char)ch;
#else
  volatile char *uart_data = (volatile char *)0x10000000;
  volatile char *uart_status = (volatile char *)0x10000004;
  while (*uart_status == 0) {}
  *uart_data = ch;
#endif
}

void halt(int code) {
  asm volatile("mv a0, %0; ebreak" : : "r"(code));
  while (1);
}

void _trm_init() {
#ifdef __PLATFORM_YSYXSOC
  {
    volatile unsigned char *uart = (volatile unsigned char *)0x10000000;
    uart[3] = 0x80;  // LCR: DLAB=1
    uart[0] = 14;    // DLL: 25MHz / (16 * 115200) ~= 13.56 -> 14
    uart[1] = 0;     // DLM
    uart[3] = 0x03;  // LCR: 8N1, clear DLAB
    uart[2] = 0x01;  // FCR: enable FIFO
  }
#endif
  int ret = main(mainargs);
  halt(ret);
}
