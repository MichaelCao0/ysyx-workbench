#include <am.h>
#include <klib.h>

static inline uint32_t csr_mvendorid(void) { uint32_t v; asm volatile("csrr %0, mvendorid" : "=r"(v)); return v; }
static inline uint32_t csr_marchid(void)   { uint32_t v; asm volatile("csrr %0, marchid"   : "=r"(v)); return v; }
static inline uint32_t csr_mcycle(void)    { uint32_t v; asm volatile("csrr %0, mcycle"    : "=r"(v)); return v; }

int main(const char *args) {
  (void)args;
  uint32_t vendor = csr_mvendorid();
  uint32_t march = csr_marchid();
  uint32_t c0 = csr_mcycle();
  for (volatile int i = 0; i < 1000; ++i) {}
  uint32_t c1 = csr_mcycle();
  AM_TIMER_UPTIME_T up = {0};
  ioe_read(AM_TIMER_UPTIME, &up);
  printf("mvendorid=0x%08x marchid=0x%08x (%u)\n", vendor, march, march);
  printf("mcycle: %u -> %u (delta=%u)\n", c0, c1, c1 - c0);
  printf("uptime_us=%llu\n", (unsigned long long)up.us);
  if (vendor != 0x79737978u || march == 0u || c1 <= c0) return 1;
  return 0;
}
