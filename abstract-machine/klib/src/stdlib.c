#include <klib.h>

#if !defined(__ISA_NATIVE__) || defined(__NATIVE_USE_KLIB__)
static unsigned long int next = 1;

int rand(void) {
  // RAND_MAX assumed to be 32767
  next = next * 1103515245 + 12345;
  return (unsigned int)(next/65536) % 32768;
}

void srand(unsigned int seed) {
  next = seed;
}

int abs(int x) {
  return (x < 0 ? -x : x);
}

#define def_strtoXXX(type, name) \
  type name(const char *nptr, char **endptr, int base) { \
    const char *orig = nptr; \
    while (isspace((unsigned char)*nptr)) { nptr ++; } \
    bool neg = false; \
    if (*nptr == '-') { neg = true; nptr ++; } \
    else if (*nptr == '+') { nptr ++; } \
    if (base == 0) { \
      base = (nptr[0] != '0') ? 10 : (tolower((unsigned char)nptr[1]) == 'x' ? 16 : 8); \
    } \
    if ((base == 16) && (nptr[0] == '0' && tolower((unsigned char)nptr[1]) == 'x')) { nptr += 2; } \
    unsigned long long acc = 0; \
    bool any = false; \
    while (isalnum((unsigned char)*nptr)) { \
      int d; \
      if (isdigit((unsigned char)*nptr)) d = *nptr - '0'; \
      else if (isalpha((unsigned char)*nptr)) d = tolower((unsigned char)*nptr) - 'a' + 10; \
      else break; \
      if (d >= base) break; \
      acc = acc * (unsigned long long)base + (unsigned long long)d; \
      any = true; \
      nptr ++; \
    } \
    if (endptr) { \
      *(const char **)endptr = any ? nptr : orig; \
    } \
    return neg ? (type)(0ULL - acc) : (type)acc; \
  }

def_strtoXXX(long, strtol)
def_strtoXXX(unsigned long, strtoul)
def_strtoXXX(long long, strtoll)
def_strtoXXX(unsigned long long, strtoull)

int atoi(const char* nptr) {
  return (int)strtol(nptr, NULL, 10);
}

#define MALLOC_HDR_SIZE 8u
static uintptr_t heap_brk = 0;

void *malloc(size_t size) {
#if !(defined(__ISA_NATIVE__) && defined(__NATIVE_USE_KLIB__))
  if (heap_brk == 0) {
    heap_brk = ((uintptr_t)heap.start + 7u) & ~(uintptr_t)7u;
  }
  if (heap_brk > (uintptr_t)heap.end) return NULL;
  if (size > (size_t)-1 - 16u || size > UINTPTR_MAX - 16u) return NULL;
  size_t aligned = (size + 7u) & ~(size_t)7u;
  size_t total = MALLOC_HDR_SIZE + aligned;
  if (total > (uintptr_t)heap.end - heap_brk) return NULL;
  *(size_t *)heap_brk = size;
  void *ret = (void *)(heap_brk + MALLOC_HDR_SIZE);
  heap_brk += total;
  return ret;
#else
  return NULL;
#endif
}

void *calloc(size_t nmemb, size_t size) {
  if (nmemb != 0 && size > ((size_t)-1) / nmemb) return NULL;
  size_t total = nmemb * size;
  void *ret = malloc(total);
  if (ret == NULL) return NULL;
  memset(ret, 0, total);
  return ret;
}

void *realloc(void *ptr, size_t size) {
  if (ptr == NULL) return malloc(size);
  if (size == 0) {
    free(ptr);
    return NULL;
  }
  size_t old_size = *(const size_t *)((const uint8_t *)ptr - MALLOC_HDR_SIZE);
  void *ret = malloc(size);
  if (ret == NULL) return NULL;
  size_t copy_size = old_size < size ? old_size : size;
  memcpy(ret, ptr, copy_size);
  free(ptr);
  return ret;
}

void free(void *ptr) {
}

void exit(int status) {
  halt(status);
}

#endif
