#include <am.h>
#include <klib.h>
#include <klib-macros.h>
#include <limits.h>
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

static void out_pad(OutCtx *ctx, char c, int count) {
  if (count <= 0) return;
  if (ctx->to_console) {
    for (int i = 0; i < count; i++) out_ch(ctx, c);
    return;
  }
  size_t rem = (size_t)count;
  if (ctx->buf != NULL && ctx->pos + 1 < ctx->cap) {
    size_t avail = ctx->cap - 1 - ctx->pos;
    size_t take = rem < avail ? rem : avail;
    memset(ctx->buf + ctx->pos, c, take);
    ctx->pos += take;
    rem -= take;
  }
  ctx->pos += rem;
}

static void out_str_pad(OutCtx *ctx, const char *s, size_t len, int width, char pad, bool left) {
  int pad_len = (width > (int)len) ? (width - (int)len) : 0;
  if (!left) {
    out_pad(ctx, pad, pad_len);
  }
  for (size_t i = 0; i < len; i++) out_ch(ctx, s[i]);
  if (left) {
    out_pad(ctx, ' ', pad_len);
  }
}

static void out_uint(OutCtx *ctx, unsigned long long v, unsigned base, bool upper,
                     char sign_char, const char *prefix,
                     int width, int prec, char pad, bool left) {
  char tmp[32];
  const char *digits = upper ? "0123456789ABCDEF" : "0123456789abcdef";
  int n = 0;
  if (v == 0) {
    if (prec != 0) tmp[n++] = '0';
  } else if (base == 16) {
    if (v <= 0xffffffffULL) {
      uint32_t v32 = (uint32_t)v;
      while (v32 > 0) {
        tmp[n++] = digits[v32 & 0xfu];
        v32 >>= 4;
      }
    } else {
      while (v > 0) {
        tmp[n++] = digits[v & 0xfu];
        v >>= 4;
      }
    }
  } else if (base == 8) {
    if (v <= 0xffffffffULL) {
      uint32_t v32 = (uint32_t)v;
      while (v32 > 0) {
        tmp[n++] = digits[v32 & 7u];
        v32 >>= 3;
      }
    } else {
      while (v > 0) {
        tmp[n++] = digits[v & 7u];
        v >>= 3;
      }
    }
  } else {
    while (v > 0xffffffffULL) {
      tmp[n++] = digits[v % 10ULL];
      v /= 10ULL;
    }
    uint32_t v32 = (uint32_t)v;
    while (v32 > 0) {
      tmp[n++] = digits[v32 % 10u];
      v32 /= 10u;
    }
  }
  int zero_prec = (prec > n) ? (prec - n) : 0;
  int sign_len = sign_char ? 1 : 0;
  int pref_len = prefix ? (int)strlen(prefix) : 0;
  int total = sign_len + pref_len + zero_prec + n;
  int pad_len = (width > total) ? (width - total) : 0;

  if (prec >= 0) pad = ' ';
  if (!left && pad == ' ') {
    out_pad(ctx, ' ', pad_len);
  }
  if (sign_char) out_ch(ctx, sign_char);
  for (int i = 0; i < pref_len; i++) out_ch(ctx, prefix[i]);
  if (!left && pad == '0') {
    out_pad(ctx, '0', pad_len);
  }
  out_pad(ctx, '0', zero_prec);
  for (int i = n - 1; i >= 0; i--) out_ch(ctx, tmp[i]);
  if (left) {
    out_pad(ctx, ' ', pad_len);
  }
}

enum { LEN_NONE = 0, LEN_HH, LEN_H, LEN_L, LEN_LL, LEN_Z };

static int vformat(OutCtx *ctx, const char *fmt, va_list ap) {
  while (*fmt) {
    if (*fmt != '%') {
      out_ch(ctx, *fmt++);
      continue;
    }
    fmt++;
    if (*fmt == '\0') break;

    bool left = false;
    bool alt = false;
    char pad = ' ';
    char plus_sign = 0;
    while (*fmt == '-' || *fmt == '0' || *fmt == '+' || *fmt == ' ' || *fmt == '#') {
      if (*fmt == '-') { left = true; pad = ' '; }
      else if (*fmt == '0' && !left) pad = '0';
      else if (*fmt == '+') plus_sign = '+';
      else if (*fmt == ' ' && plus_sign == 0) plus_sign = ' ';
      else if (*fmt == '#') alt = true;
      fmt++;
    }

    int width = 0;
    if (*fmt == '*') {
      int w = va_arg(ap, int);
      if (w < 0) {
        left = true;
        pad = ' ';
        width = (w == INT_MIN) ? INT_MAX : -w;
      } else {
        width = w;
      }
      fmt++;
    } else {
      while (*fmt >= '0' && *fmt <= '9') {
        width = width * 10 + (*fmt - '0');
        fmt++;
      }
    }

    int prec = -1;
    if (*fmt == '.') {
      fmt++;
      if (*fmt == '*') {
        prec = va_arg(ap, int);
        if (prec < 0) prec = -1;
        fmt++;
      } else {
        prec = 0;
        while (*fmt >= '0' && *fmt <= '9') {
          prec = prec * 10 + (*fmt - '0');
          fmt++;
        }
      }
    }

    int len_mod = LEN_NONE;
    if (*fmt == 'l') {
      fmt++;
      if (*fmt == 'l') { len_mod = LEN_LL; fmt++; }
      else { len_mod = LEN_L; }
    } else if (*fmt == 'h') {
      fmt++;
      if (*fmt == 'h') { len_mod = LEN_HH; fmt++; }
      else { len_mod = LEN_H; }
    } else if (*fmt == 'z') {
      len_mod = LEN_Z;
      fmt++;
    }

    if (*fmt == '\0') break;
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
        size_t slen = 0;
        if (prec >= 0) {
          while (slen < (size_t)prec && s[slen] != '\0') slen++;
        } else {
          slen = strlen(s);
        }
        out_str_pad(ctx, s, slen, width, ' ', left);
        break;
      }
      case 'd':
      case 'i': {
        long long sv;
        switch (len_mod) {
          case LEN_LL: sv = va_arg(ap, long long); break;
          case LEN_L:  sv = (long long)va_arg(ap, long); break;
          case LEN_Z:  sv = (long long)va_arg(ap, intptr_t); break;
          case LEN_H:  sv = (long long)(short)va_arg(ap, int); break;
          case LEN_HH: sv = (long long)(signed char)va_arg(ap, int); break;
          default:     sv = (long long)va_arg(ap, int); break;
        }
        bool neg = sv < 0;
        char sign_char = neg ? '-' : plus_sign;
        unsigned long long uv = neg ? (unsigned long long)(-(sv + 1)) + 1ULL : (unsigned long long)sv;
        out_uint(ctx, uv, 10, false, sign_char, NULL, width, prec, pad, left);
        break;
      }
      case 'u':
      case 'o':
      case 'x':
      case 'X': {
        unsigned long long uv;
        switch (len_mod) {
          case LEN_LL: uv = va_arg(ap, unsigned long long); break;
          case LEN_L:  uv = (unsigned long long)va_arg(ap, unsigned long); break;
          case LEN_Z:  uv = (unsigned long long)va_arg(ap, size_t); break;
          case LEN_H:  uv = (unsigned long long)(unsigned short)va_arg(ap, unsigned int); break;
          case LEN_HH: uv = (unsigned long long)(unsigned char)va_arg(ap, unsigned int); break;
          default:     uv = (unsigned long long)va_arg(ap, unsigned int); break;
        }
        unsigned base = (spec == 'u') ? 10 : (spec == 'o') ? 8 : 16;
        const char *prefix = NULL;
        if (alt && uv != 0) {
          if (spec == 'x') prefix = "0x";
          else if (spec == 'X') prefix = "0X";
          else if (spec == 'o') prefix = "0";
        } else if (alt && spec == 'o' && prec == 0) {
          prefix = "0";
        }
        out_uint(ctx, uv, base, spec == 'X', 0, prefix, width, prec, pad, left);
        break;
      }
      case 'p': {
        uintptr_t pv = (uintptr_t)va_arg(ap, void *);
        out_uint(ctx, (unsigned long long)pv, 16, false, 0, "0x", width, -1, ' ', left);
        break;
      }
      default:
        out_ch(ctx, '%');
        out_ch(ctx, spec);
        break;
    }
  }
  if (!ctx->to_console && ctx->buf != NULL && ctx->cap > 0) {
    size_t term = (ctx->pos < ctx->cap) ? ctx->pos : (ctx->cap - 1);
    ctx->buf[term] = '\0';
  }
  return (int)ctx->pos;
}

int vprintf(const char *fmt, va_list ap) {
  OutCtx ctx = { NULL, 0, 0, true };
  return vformat(&ctx, fmt, ap);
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
