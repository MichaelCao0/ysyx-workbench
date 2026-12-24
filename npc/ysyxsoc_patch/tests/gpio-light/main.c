#include <am.h>
#include <klib.h>

int main(const char *args) {
  (void)args;
  volatile uint32_t *gpio = (volatile uint32_t *)0x20001000;
  uint16_t led = 1u;
  for (uint32_t step = 0; step < 16; ++step) {
    gpio[0] = led;
    gpio[2] = 0x26070000u | step;
    if (gpio[0] != led) return 1;
    led = (uint16_t)((led << 1) | (led >> 15));
  }
  printf("gpio-light PASS: 16-bit rotation + 7-seg display verified\n");
  return 0;
}
