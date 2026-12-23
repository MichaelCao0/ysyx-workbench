#include <am.h>
#include <klib.h>

int main(const char *args) {
  (void)args;
  volatile uint32_t *gpio = (volatile uint32_t *)0x20001000;
  gpio[0] = 0x1234u;
  gpio[2] = 0xdeadbeefu;
  volatile uint32_t led = gpio[0];
  volatile uint32_t pins = gpio[1];
  volatile uint32_t seg = gpio[2];
  printf("gpio led=0x%04x pins=0x%04x seg=0x%08x\n", led, pins, seg);
  if (led != 0x1234u || seg != 0xdeadbeefu) return 1;
  return 0;
}
