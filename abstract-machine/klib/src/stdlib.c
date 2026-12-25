#include <klib.h>
#include <limits.h>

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
  return x < 0 ? (int)(0u - (unsigned int)x) : x;
}

static unsigned long long strto_common(
    const char *nptr, char **endptr, int base,
    bool is_signed, unsigned long long max_pos, unsigned long long max_neg,
    bool *neg_out, bool *ovf_out) {
  const char *orig = nptr;
  *neg_out = false;
  *ovf_out = false;
  if (base < 0 || base == 1 || base > 36) {
    if (endptr) *(const char **)endptr = orig;
    return 0;
  }
  while (isspace((unsigned char)*nptr)) { nptr++; }
  bool neg = false;
  if (*nptr == '-') { neg = true; nptr++; }
  else if (*nptr == '+') { nptr++; }

  if ((base == 0 || base == 16) &&
      nptr[0] == '0' && (nptr[1] == 'x' || nptr[1] == 'X') &&
      isxdigit((unsigned char)nptr[2])) {
    nptr += 2;
    base = 16;
  } else if (base == 0) {
    base = (nptr[0] == '0') ? 8 : 10;
  }

  unsigned long long limit = (is_signed && neg) ? max_neg : max_pos;
  unsigned long long ubase = (unsigned long long)base;
  unsigned long long cutoff = limit / ubase;
  unsigned long long cutlim = limit % ubase;

  unsigned long long acc = 0;
  bool any = false;
  bool overflow = false;
  while (isalnum((unsigned char)*nptr)) {
    int d;
    if (isdigit((unsigned char)*nptr)) d = *nptr - '0';
    else if (isalpha((unsigned char)*nptr)) d = tolower((unsigned char)*nptr) - 'a' + 10;
    else break;
    if (d >= base) break;
    any = true;
    if (!overflow) {
      if (acc > cutoff || (acc == cutoff && (unsigned long long)d > cutlim)) {
        overflow = true;
      } else {
        acc = acc * ubase + (unsigned long long)d;
      }
    }
    nptr++;
  }

  if (endptr) {
    *(const char **)endptr = any ? nptr : orig;
  }
  *neg_out = neg;
  *ovf_out = overflow;
  return acc;
}

long strtol(const char *nptr, char **endptr, int base) {
  bool neg, ovf;
  unsigned long long acc = strto_common(
      nptr, endptr, base, true,
      (unsigned long long)LONG_MAX, (unsigned long long)LONG_MAX + 1ULL,
      &neg, &ovf);
  if (ovf) return neg ? LONG_MIN : LONG_MAX;
  return neg ? (long)(0ULL - acc) : (long)acc;
}

unsigned long strtoul(const char *nptr, char **endptr, int base) {
  bool neg, ovf;
  unsigned long long acc = strto_common(
      nptr, endptr, base, false,
      (unsigned long long)ULONG_MAX, (unsigned long long)ULONG_MAX,
      &neg, &ovf);
  if (ovf) return ULONG_MAX;
  return neg ? (unsigned long)(0ULL - acc) : (unsigned long)acc;
}

long long strtoll(const char *nptr, char **endptr, int base) {
  bool neg, ovf;
  unsigned long long acc = strto_common(
      nptr, endptr, base, true,
      (unsigned long long)LLONG_MAX, (unsigned long long)LLONG_MAX + 1ULL,
      &neg, &ovf);
  if (ovf) return neg ? LLONG_MIN : LLONG_MAX;
  return neg ? (long long)(0ULL - acc) : (long long)acc;
}

unsigned long long strtoull(const char *nptr, char **endptr, int base) {
  bool neg, ovf;
  unsigned long long acc = strto_common(
      nptr, endptr, base, false,
      (unsigned long long)ULLONG_MAX, (unsigned long long)ULLONG_MAX,
      &neg, &ovf);
  if (ovf) return ULLONG_MAX;
  return neg ? (0ULL - acc) : acc;
}

int atoi(const char* nptr) {
  return (int)strtol(nptr, NULL, 10);
}

#if !(defined(__ISA_NATIVE__) && defined(__NATIVE_USE_KLIB__))
#define MALLOC_ALIGN 8u
#define ALLOC_MAGIC  ((MallocBlock *)(uintptr_t)0xA110C47Eu)

typedef struct MallocBlock {
  size_t size;              // total block size in bytes (including header), multiple of 8
  struct MallocBlock *next; // next free block (address-ordered) when free; ALLOC_MAGIC when allocated
} MallocBlock;

static_assert((sizeof(MallocBlock) % MALLOC_ALIGN) == 0);

static bool heap_inited = false;
static uintptr_t heap_lo = 0;
static uintptr_t heap_hi = 0;
static MallocBlock *free_list = NULL;

static void heap_init_locked(void) {
  if (heap_inited) return;
  heap_inited = true;
  uintptr_t raw_start = (uintptr_t)heap.start;
  uintptr_t raw_end = (uintptr_t)heap.end;
  if (raw_end <= raw_start) return;
  uintptr_t start = (raw_start + (MALLOC_ALIGN - 1u)) & ~(uintptr_t)(MALLOC_ALIGN - 1u);
  uintptr_t end = raw_end & ~(uintptr_t)(MALLOC_ALIGN - 1u);
  if (end <= start || end - start < sizeof(MallocBlock) + MALLOC_ALIGN) return;
  heap_lo = start;
  heap_hi = end;
  free_list = (MallocBlock *)start;
  free_list->size = end - start;
  free_list->next = NULL;
}

static void *malloc_locked(size_t size) {
  heap_init_locked();
  if (free_list == NULL) return NULL;
  if (size == 0) size = MALLOC_ALIGN;
  if (size > (size_t)-1 - sizeof(MallocBlock) - MALLOC_ALIGN) return NULL;
  size_t payload = (size + (MALLOC_ALIGN - 1u)) & ~(size_t)(MALLOC_ALIGN - 1u);
  size_t req = sizeof(MallocBlock) + payload;

  MallocBlock *prev = NULL;
  MallocBlock *cur = free_list;
  while (cur != NULL) {
    if (cur->size >= req) {
      if (cur->size - req >= sizeof(MallocBlock) + MALLOC_ALIGN) {
        MallocBlock *rem = (MallocBlock *)((uint8_t *)cur + req);
        rem->size = cur->size - req;
        rem->next = cur->next;
        if (prev) prev->next = rem;
        else free_list = rem;
        cur->size = req;
      } else {
        if (prev) prev->next = cur->next;
        else free_list = cur->next;
      }
      cur->next = ALLOC_MAGIC;
      return (void *)(cur + 1);
    }
    prev = cur;
    cur = cur->next;
  }
  return NULL;
}

static void free_locked(void *ptr) {
  if (ptr == NULL || !heap_inited) return;
  uintptr_t addr = (uintptr_t)ptr;
  if (addr < heap_lo + sizeof(MallocBlock) || addr >= heap_hi) return;
  if ((addr & (MALLOC_ALIGN - 1u)) != 0) return;

  MallocBlock *blk = (MallocBlock *)ptr - 1;
  if (blk->next != ALLOC_MAGIC) return;

  MallocBlock *prev = NULL;
  MallocBlock *cur = free_list;
  while (cur != NULL && cur < blk) {
    prev = cur;
    cur = cur->next;
  }
  if (cur == blk) return;

  blk->next = cur;
  if (prev) prev->next = blk;
  else free_list = blk;

  // Coalesce with right neighbor
  if (cur != NULL && (uint8_t *)blk + blk->size == (uint8_t *)cur) {
    blk->size += cur->size;
    blk->next = cur->next;
  }
  // Coalesce with left neighbor
  if (prev != NULL && (uint8_t *)prev + prev->size == (uint8_t *)blk) {
    prev->size += blk->size;
    prev->next = blk->next;
  }
}

static void *realloc_locked(void *ptr, size_t size) {
  if (ptr == NULL) return malloc_locked(size);
  if (size == 0) {
    free_locked(ptr);
    return NULL;
  }
  uintptr_t addr = (uintptr_t)ptr;
  if (!heap_inited || addr < heap_lo + sizeof(MallocBlock) || addr >= heap_hi) return NULL;
  if ((addr & (MALLOC_ALIGN - 1u)) != 0) return NULL;
  MallocBlock *blk = (MallocBlock *)ptr - 1;
  if (blk->next != ALLOC_MAGIC) return NULL;

  size_t old_payload = blk->size - sizeof(MallocBlock);
  if (size > (size_t)-1 - sizeof(MallocBlock) - MALLOC_ALIGN) return NULL;
  size_t payload = (size + (MALLOC_ALIGN - 1u)) & ~(size_t)(MALLOC_ALIGN - 1u);
  size_t req = sizeof(MallocBlock) + payload;

  // In-place shrink (with optional split)
  if (req <= blk->size) {
    if (blk->size - req >= sizeof(MallocBlock) + MALLOC_ALIGN) {
      MallocBlock *tail = (MallocBlock *)((uint8_t *)blk + req);
      tail->size = blk->size - req;
      tail->next = ALLOC_MAGIC;
      blk->size = req;
      free_locked(tail + 1);
    }
    return ptr;
  }

  // In-place grow into adjacent free right neighbor
  MallocBlock *right = (MallocBlock *)((uint8_t *)blk + blk->size);
  MallocBlock *prev = NULL;
  MallocBlock *cur = free_list;
  while (cur != NULL && cur < right) {
    prev = cur;
    cur = cur->next;
  }
  if (cur == right && blk->size + cur->size >= req) {
    size_t comb = blk->size + cur->size;
    MallocBlock *cur_next = cur->next;
    if (comb - req >= sizeof(MallocBlock) + MALLOC_ALIGN) {
      MallocBlock *rem = (MallocBlock *)((uint8_t *)blk + req);
      rem->size = comb - req;
      rem->next = cur_next;
      if (prev) prev->next = rem;
      else free_list = rem;
      blk->size = req;
    } else {
      if (prev) prev->next = cur_next;
      else free_list = cur_next;
      blk->size = comb;
    }
    return ptr;
  }

  void *ret = malloc_locked(size);
  if (ret == NULL) return NULL;
  memcpy(ret, ptr, old_payload < size ? old_payload : size);
  free_locked(ptr);
  return ret;
}
static inline uintptr_t alloc_irq_lock(void) {
#ifdef __riscv
  uintptr_t prev;
  asm volatile("csrrci %0, mstatus, 0x8" : "=r"(prev) :: "memory");
  return prev & 0x8u;
#else
  bool ie = ienabled();
  if (ie) iset(false);
  return ie ? 1u : 0u;
#endif
}

static inline void alloc_irq_unlock(uintptr_t prev) {
#ifdef __riscv
  if (prev & 0x8u) {
    asm volatile("csrsi mstatus, 0x8" ::: "memory");
  }
#else
  if (prev) iset(true);
#endif
}
#endif

void *malloc(size_t size) {
#if !(defined(__ISA_NATIVE__) && defined(__NATIVE_USE_KLIB__))
  uintptr_t prev = alloc_irq_lock();
  void *ret = malloc_locked(size);
  alloc_irq_unlock(prev);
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
#if !(defined(__ISA_NATIVE__) && defined(__NATIVE_USE_KLIB__))
  uintptr_t prev = alloc_irq_lock();
  void *ret = realloc_locked(ptr, size);
  alloc_irq_unlock(prev);
  return ret;
#else
  return NULL;
#endif
}

void free(void *ptr) {
#if !(defined(__ISA_NATIVE__) && defined(__NATIVE_USE_KLIB__))
  uintptr_t prev = alloc_irq_lock();
  free_locked(ptr);
  alloc_irq_unlock(prev);
#else
  (void)ptr;
#endif
}

void exit(int status) {
  halt(status);
}

#endif
