#include <am.h>
#include <klib.h>
#include <klib-macros.h>
#include <stdarg.h>

#if !defined(__ISA_NATIVE__) || defined(__NATIVE_USE_KLIB__)

typedef struct {
  char *buf;
  size_t cap;
  size_t pos;
  bool to_console;
} OutCtx;

static void out_ch(OutCtx *ctx, char c) {
  if (ctx->to_console) {
    putch(c);
  } else if (ctx->buf != NULL && ctx->pos + 1 < ctx->cap) {
    ctx->buf[ctx->pos] = c;
  }
  ctx->pos++;
}

static void out_str_pad(OutCtx *ctx, const char *s, size_t len, int width, char pad, bool left) {
  int pad_len = (width > (int)len) ? (width - (int)len) : 0;
  if (!left) {
    for (int i = 0; i < pad_len; i++) out_ch(ctx, pad);
  }
  for (size_t i = 0; i < len; i++) out_ch(ctx, s[i]);
  if (left) {
    for (int i = 0; i < pad_len; i++) out_ch(ctx, ' ');
  }
}

static void out_uint(OutCtx *ctx, unsigned long long v, unsigned base, bool upper,
                     bool neg, int width, char pad, bool left) {
  char tmp[32];
  const char *digits = upper ? "0123456789ABCDEF" : "0123456789abcdef";
  int n = 0;
  if (v == 0) {
    tmp[n++] = '0';
  } else {
    while (v > 0) {
      tmp[n++] = digits[v % base];
      v /= base;
    }
  }
  int total = n + (neg ? 1 : 0);
  int pad_len = (width > total) ? (width - total) : 0;
  if (!left && pad == ' ') {
    for (int i = 0; i < pad_len; i++) out_ch(ctx, ' ');
  }
  if (neg) out_ch(ctx, '-');
  if (!left && pad == '0') {
    for (int i = 0; i < pad_len; i++) out_ch(ctx, '0');
  }
  for (int i = n - 1; i >= 0; i--) out_ch(ctx, tmp[i]);
  if (left) {
    for (int i = 0; i < pad_len; i++) out_ch(ctx, ' ');
  }
}

static int vformat(OutCtx *ctx, const char *fmt, va_list ap) {
  while (*fmt) {
    if (*fmt != '%') {
      out_ch(ctx, *fmt++);
      continue;
    }
    fmt++;
    bool left = false;
    char pad = ' ';
    while (*fmt == '-' || *fmt == '0') {
      if (*fmt == '-') left = true;
      else if (*fmt == '0' && !left) pad = '0';
      fmt++;
    }
    int width = 0;
    while (*fmt >= '0' && *fmt <= '9') {
      width = width * 10 + (*fmt - '0');
      fmt++;
    }
    int is_long = 0;
    while (*fmt == 'l') { is_long++; fmt++; }

    char spec = *fmt++;
    switch (spec) {
      case '%': out_ch(ctx, '%'); break;
      case 'c': {
        char c = (char)va_arg(ap, int);
        out_str_pad(ctx, &c, 1, width, ' ', left);
        break;
      }
      case 's': {
        const char *s = va_arg(ap, const char *);
        if (s == NULL) s = "(null)";
        out_str_pad(ctx, s, strlen(s), width, ' ', left);
        break;
      }
      case 'd':
      case 'i': {
        long long sv = (is_long >= 2) ? va_arg(ap, long long)
                     : (is_long == 1) ? (long long)va_arg(ap, long)
                                      : (long long)va_arg(ap, int);
        bool neg = sv < 0;
        unsigned long long uv = neg ? (unsigned long long)(-(sv + 1)) + 1ULL : (unsigned long long)sv;
        out_uint(ctx, uv, 10, false, neg, width, pad, left);
        break;
      }
      case 'u': {
        unsigned long long uv = (is_long >= 2) ? va_arg(ap, unsigned long long)
                              : (is_long == 1) ? (unsigned long long)va_arg(ap, unsigned long)
                                               : (unsigned long long)va_arg(ap, unsigned int);
        out_uint(ctx, uv, 10, false, false, width, pad, left);
        break;
      }
      case 'x':
      case 'X': {
        unsigned long long uv = (is_long >= 2) ? va_arg(ap, unsigned long long)
                              : (is_long == 1) ? (unsigned long long)va_arg(ap, unsigned long)
                                               : (unsigned long long)va_arg(ap, unsigned int);
        out_uint(ctx, uv, 16, spec == 'X', false, width, pad, left);
        break;
      }
      case 'p': {
        uintptr_t pv = (uintptr_t)va_arg(ap, void *);
        out_ch(ctx, '0'); out_ch(ctx, 'x');
        out_uint(ctx, (unsigned long long)pv, 16, false, false, 0, '0', false);
        break;
      }
      default:
        out_ch(ctx, '%');
        if (spec) out_ch(ctx, spec);
        break;
    }
  }
  if (!ctx->to_console && ctx->buf != NULL && ctx->cap > 0) {
    size_t term = (ctx->pos < ctx->cap) ? ctx->pos : (ctx->cap - 1);
    ctx->buf[term] = '\0';
  }
  return (int)ctx->pos;
}

int printf(const char *fmt, ...) {
  OutCtx ctx = { NULL, 0, 0, true };
  va_list ap;
  va_start(ap, fmt);
  int ret = vformat(&ctx, fmt, ap);
  va_end(ap);
  return ret;
}

int vsprintf(char *out, const char *fmt, va_list ap) {
  OutCtx ctx = { out, (size_t)-1, 0, false };
  return vformat(&ctx, fmt, ap);
}

int sprintf(char *out, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  int ret = vsprintf(out, fmt, ap);
  va_end(ap);
  return ret;
}

int snprintf(char *out, size_t n, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  int ret = vsnprintf(out, n, fmt, ap);
  va_end(ap);
  return ret;
}

int vsnprintf(char *out, size_t n, const char *fmt, va_list ap) {
  OutCtx ctx = { out, n, 0, false };
  return vformat(&ctx, fmt, ap);
}

#endif
