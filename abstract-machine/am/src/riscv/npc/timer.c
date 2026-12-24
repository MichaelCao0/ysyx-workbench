#include <am.h>

void __am_timer_init() {
}

#ifdef __PLATFORM_YSYXSOC
static inline uint32_t __read_mcycle(void) {
  uint32_t v;
  asm volatile("csrr %0, mcycle" : "=r"(v));
  return v;
}

static inline uint32_t __read_mcycleh(void) {
  uint32_t v;
  asm volatile("csrr %0, mcycleh" : "=r"(v));
  return v;
}
#endif

void __am_timer_uptime(AM_TIMER_UPTIME_T *uptime) {
#ifdef __PLATFORM_YSYXSOC
  uint32_t hi, lo, hi2;
  do {
    hi = __read_mcycleh();
    lo = __read_mcycle();
    hi2 = __read_mcycleh();
  } while (hi != hi2);
  // k=4: 100MHz CPU clock vs 25MHz SoC peripheral clock.
  uptime->us = (((uint64_t)hi << 32) | lo) / 100;
#else
  uint32_t hi, lo, hi2;
  do {
    hi = *(volatile uint32_t *)0x20000004;
    lo = *(volatile uint32_t *)0x20000000;
    hi2 = *(volatile uint32_t *)0x20000004;
  } while (hi != hi2);
  uptime->us = ((uint64_t)hi << 32) | lo;
#endif
}

void __am_timer_rtc(AM_TIMER_RTC_T *rtc) {
  rtc->second = 0;
  rtc->minute = 0;
  rtc->hour   = 0;
  rtc->day    = 0;
  rtc->month  = 0;
  rtc->year   = 1900;
}
