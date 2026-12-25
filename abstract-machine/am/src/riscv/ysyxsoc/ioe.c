#include <am.h>
#include <klib-macros.h>
#include <riscv/riscv.h>

#define UART_BASE    0x10000000u
#define GPIO_BASE    0x20001000u
#define FB_ADDR      0x21000000u
#define VGACTL_ADDR  0x211F0000u
#define VGASYNC_ADDR 0x211F0004u

void __am_timer_init(void);
void __am_timer_rtc(AM_TIMER_RTC_T *);
void __am_timer_uptime(AM_TIMER_UPTIME_T *);
void __am_input_keybrd(AM_INPUT_KEYBRD_T *);

static int screen_w = 0;
static int screen_h = 0;

static void __am_timer_config(AM_TIMER_CONFIG_T *cfg) { cfg->present = true; cfg->has_rtc = true; }
static void __am_input_config(AM_INPUT_CONFIG_T *cfg) { cfg->present = true; }
static void __am_uart_config(AM_UART_CONFIG_T *cfg)   { cfg->present = true; }
static void __am_audio_config(AM_AUDIO_CONFIG_T *cfg) { cfg->present = false; }
static void __am_disk_config(AM_DISK_CONFIG_T *cfg)   { cfg->present = false; cfg->blksz = 0; cfg->blkcnt = 0; }

static void __am_uart_tx(AM_UART_TX_T *tx) {
  putch(tx->data);
}

static void __am_uart_rx(AM_UART_RX_T *rx) {
  volatile unsigned char *uart = (volatile unsigned char *)UART_BASE;
  if ((uart[5] & 0x01u) != 0u) {
    rx->data = (char)uart[0];
  } else {
    rx->data = (char)-1;
  }
}

static void __am_gpu_init(void) {
  uint32_t wh = inl(VGACTL_ADDR);
  screen_w = (int)(wh >> 16);
  screen_h = (int)(wh & 0xffffu);
}

static void __am_gpu_config(AM_GPU_CONFIG_T *cfg) {
  if (screen_w == 0 || screen_h == 0) {
    __am_gpu_init();
  }
  *cfg = (AM_GPU_CONFIG_T) {
    .present = true, .has_accel = false,
    .width = screen_w, .height = screen_h,
    .vmemsz = screen_w * screen_h * (int)sizeof(uint32_t)
  };
}

static void __am_gpu_fbdraw(AM_GPU_FBDRAW_T *ctl) {
  if (screen_w == 0 || screen_h == 0) {
    __am_gpu_init();
  }
  volatile uint32_t *fb = (volatile uint32_t *)(uintptr_t)FB_ADDR;
  const uint32_t *pixels = (const uint32_t *)ctl->pixels;
  if (pixels != NULL && ctl->w > 0 && ctl->h > 0 && screen_w > 0 && screen_h > 0) {
    int x0 = ctl->x;
    int y0 = ctl->y;
    int src_x = 0;
    int src_y = 0;
    int draw_w = ctl->w;
    int draw_h = ctl->h;

    if (x0 < 0) {
      if (x0 <= -draw_w) draw_w = 0;
      else { src_x = -x0; draw_w += x0; x0 = 0; }
    }
    if (y0 < 0) {
      if (y0 <= -draw_h) draw_h = 0;
      else { src_y = -y0; draw_h += y0; y0 = 0; }
    }
    if (x0 < screen_w && y0 < screen_h) {
      if (draw_w > screen_w - x0) draw_w = screen_w - x0;
      if (draw_h > screen_h - y0) draw_h = screen_h - y0;
      if (draw_w > 0 && draw_h > 0) {
        for (int j = 0; j < draw_h; j++) {
          volatile uint32_t *dst_row = fb + (y0 + j) * screen_w + x0;
          const uint32_t *src_row = pixels + (src_y + j) * ctl->w + src_x;
          for (int i = 0; i < draw_w; i++) {
            dst_row[i] = src_row[i];
          }
        }
      }
    }
  }
  if (ctl->sync) {
    outl(VGASYNC_ADDR, 1);
  }
}

static void __am_gpu_status(AM_GPU_STATUS_T *status) {
  status->ready = true;
}

typedef void (*handler_t)(void *buf);
static void *lut[128] = {
  [AM_TIMER_CONFIG] = __am_timer_config,
  [AM_TIMER_RTC   ] = __am_timer_rtc,
  [AM_TIMER_UPTIME] = __am_timer_uptime,
  [AM_INPUT_CONFIG] = __am_input_config,
  [AM_INPUT_KEYBRD] = __am_input_keybrd,
  [AM_GPU_CONFIG  ] = __am_gpu_config,
  [AM_GPU_FBDRAW  ] = __am_gpu_fbdraw,
  [AM_GPU_STATUS  ] = __am_gpu_status,
  [AM_UART_CONFIG ] = __am_uart_config,
  [AM_UART_TX     ] = __am_uart_tx,
  [AM_UART_RX     ] = __am_uart_rx,
  [AM_AUDIO_CONFIG] = __am_audio_config,
  [AM_DISK_CONFIG ] = __am_disk_config,
};

static void fail(void *buf) { (void)buf; panic("access nonexist register"); }

bool ioe_init() {
  for (int i = 0; i < LENGTH(lut); i++)
    if (!lut[i]) lut[i] = fail;
  __am_timer_init();
  __am_gpu_init();
  // Touch GPIO LED register to zero on init
  outl(GPIO_BASE, 0);
  return true;
}

void ioe_read (int reg, void *buf) {
  if (reg < 0 || reg >= (int)LENGTH(lut)) fail(buf);
  ((handler_t)lut[reg])(buf);
}

void ioe_write(int reg, void *buf) {
  if (reg < 0 || reg >= (int)LENGTH(lut)) fail(buf);
  ((handler_t)lut[reg])(buf);
}
