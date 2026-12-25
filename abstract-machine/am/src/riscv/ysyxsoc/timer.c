#include <am.h>

#define CLINT_MTIME_LO 0x0200BFF8u
#define CLINT_MTIME_HI 0x0200BFFCu

void __am_timer_init() {
}

void __am_timer_uptime(AM_TIMER_UPTIME_T *uptime) {
  uint32_t hi, lo, hi2;
  do {
    hi  = *(volatile uint32_t *)CLINT_MTIME_HI;
    lo  = *(volatile uint32_t *)CLINT_MTIME_LO;
    hi2 = *(volatile uint32_t *)CLINT_MTIME_HI;
  } while (hi != hi2);
  // 100 MHz CPU / CLINT mtime clock -> microseconds
  uptime->us = (((uint64_t)hi << 32) | lo) / 100u;
}

void __am_timer_rtc(AM_TIMER_RTC_T *rtc) {
  rtc->second = 0;
  rtc->minute = 0;
  rtc->hour   = 0;
  rtc->day    = 0;
  rtc->month  = 0;
  rtc->year   = 1900;
}
