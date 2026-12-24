#include <klib.h>
#include <klib-macros.h>
#include <stdint.h>

#if !defined(__ISA_NATIVE__) || defined(__NATIVE_USE_KLIB__)

size_t strlen(const char *s) {
  size_t n = 0;
  while (s[n] != '\0') n++;
  return n;
}

char *strcpy(char *dst, const char *src) {
  char *d = dst;
  while ((*d++ = *src++) != '\0') {}
  return dst;
}

char *strncpy(char *dst, const char *src, size_t n) {
  size_t i = 0;
  for (; i < n && src[i] != '\0'; i++) dst[i] = src[i];
  for (; i < n; i++) dst[i] = '\0';
  return dst;
}

char *strcat(char *dst, const char *src) {
  char *d = dst;
  while (*d != '\0') d++;
  while ((*d++ = *src++) != '\0') {}
  return dst;
}

int strcmp(const char *s1, const char *s2) {
  while (*s1 && (*s1 == *s2)) { s1++; s2++; }
  return (int)(unsigned char)*s1 - (int)(unsigned char)*s2;
}

int strncmp(const char *s1, const char *s2, size_t n) {
  for (size_t i = 0; i < n; i++) {
    if (s1[i] != s2[i] || s1[i] == '\0') {
      return (int)(unsigned char)s1[i] - (int)(unsigned char)s2[i];
    }
  }
  return 0;
}

typedef uint32_t __attribute__((may_alias)) u32_alias_t;

void *memset(void *s, int c, size_t n) {
  unsigned char *p = (unsigned char *)s;
  unsigned char byte = (unsigned char)c;
  if (n >= 4) {
    while (((uintptr_t)p & 3u) != 0 && n > 0) {
      *p++ = byte;
      n--;
    }
    uint32_t w = (uint32_t)byte;
    w |= w << 8;
    w |= w << 16;
    u32_alias_t *wp = (u32_alias_t *)p;
    while (n >= 16) {
      wp[0] = w;
      wp[1] = w;
      wp[2] = w;
      wp[3] = w;
      wp += 4;
      n -= 16;
    }
    while (n >= 4) {
      *wp++ = w;
      n -= 4;
    }
    p = (unsigned char *)wp;
  }
  while (n > 0) {
    *p++ = byte;
    n--;
  }
  return s;
}

void *memmove(void *dst, const void *src, size_t n) {
  unsigned char *d = (unsigned char *)dst;
  const unsigned char *s = (const unsigned char *)src;
  if (d == s || n == 0) return dst;
  if (d < s) {
    if (n >= 4 && (((uintptr_t)d ^ (uintptr_t)s) & 3u) == 0) {
      while (((uintptr_t)d & 3u) != 0 && n > 0) {
        *d++ = *s++;
        n--;
      }
      u32_alias_t *dw = (u32_alias_t *)d;
      const u32_alias_t *sw = (const u32_alias_t *)s;
      while (n >= 16) {
        dw[0] = sw[0];
        dw[1] = sw[1];
        dw[2] = sw[2];
        dw[3] = sw[3];
        dw += 4;
        sw += 4;
        n -= 16;
      }
      while (n >= 4) {
        *dw++ = *sw++;
        n -= 4;
      }
      d = (unsigned char *)dw;
      s = (const unsigned char *)sw;
    }
    while (n > 0) {
      *d++ = *s++;
      n--;
    }
  } else {
    d += n;
    s += n;
    if (n >= 4 && (((uintptr_t)d ^ (uintptr_t)s) & 3u) == 0) {
      while (((uintptr_t)d & 3u) != 0 && n > 0) {
        *--d = *--s;
        n--;
      }
      u32_alias_t *dw = (u32_alias_t *)d;
      const u32_alias_t *sw = (const u32_alias_t *)s;
      while (n >= 4) {
        *--dw = *--sw;
        n -= 4;
      }
      d = (unsigned char *)dw;
      s = (const unsigned char *)sw;
    }
    while (n > 0) {
      *--d = *--s;
      n--;
    }
  }
  return dst;
}

void *memcpy(void *out, const void *in, size_t n) {
  unsigned char *d = (unsigned char *)out;
  const unsigned char *s = (const unsigned char *)in;
  if (n >= 4 && (((uintptr_t)d ^ (uintptr_t)s) & 3u) == 0) {
    while (((uintptr_t)d & 3u) != 0 && n > 0) {
      *d++ = *s++;
      n--;
    }
    u32_alias_t *dw = (u32_alias_t *)d;
    const u32_alias_t *sw = (const u32_alias_t *)s;
    while (n >= 16) {
      dw[0] = sw[0];
      dw[1] = sw[1];
      dw[2] = sw[2];
      dw[3] = sw[3];
      dw += 4;
      sw += 4;
      n -= 16;
    }
    while (n >= 4) {
      *dw++ = *sw++;
      n -= 4;
    }
    d = (unsigned char *)dw;
    s = (const unsigned char *)sw;
  }
  while (n > 0) {
    *d++ = *s++;
    n--;
  }
  return out;
}

int memcmp(const void *s1, const void *s2, size_t n) {
  const unsigned char *a = (const unsigned char *)s1;
  const unsigned char *b = (const unsigned char *)s2;
  for (size_t i = 0; i < n; i++) {
    if (a[i] != b[i]) return (int)a[i] - (int)b[i];
  }
  return 0;
}

#endif
