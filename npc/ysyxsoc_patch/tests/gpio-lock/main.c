#include <am.h>
#include <klib.h>

#define LOCK_PASSWORD 0x00A5u
#define STUDENT_HEX   0x26070001u

int main(const char *args) {
  (void)args;
  volatile uint32_t *gpio = (volatile uint32_t *)0x20001000;
  uint32_t sw = gpio[1] & 0xFFFFu;
  if (sw == LOCK_PASSWORD) {
    gpio[0] = 0xFFFFu;
    gpio[2] = STUDENT_HEX;
    printf("gpio-lock UNLOCKED (sw=0x%04x, seg=0x%08x)\n", sw, STUDENT_HEX);
    return (gpio[0] == 0xFFFFu && gpio[2] == STUDENT_HEX) ? 0 : 1;
  } else {
    uint32_t locked_seg = 0xBAD00000u | sw;
    gpio[0] = 0x0001u;
    gpio[2] = locked_seg;
    printf("gpio-lock LOCKED (sw=0x%04x, expected=0x%04x)\n", sw, LOCK_PASSWORD);
    return (gpio[0] == 0x0001u && gpio[2] == locked_seg) ? 0 : 1;
  }
}
