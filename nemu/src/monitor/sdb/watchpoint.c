#include "sdb.h"

#define NR_WP 32

typedef struct watchpoint {
  int NO;
  struct watchpoint *next;
  char expr[256];
  word_t val;
} WP;

static WP wp_pool[NR_WP] = {};
static WP *head = NULL, *free_ = NULL;

void init_wp_pool() {
  int i;
  for (i = 0; i < NR_WP; i++) {
    wp_pool[i].NO = i;
    wp_pool[i].next = (i == NR_WP - 1 ? NULL : &wp_pool[i + 1]);
    wp_pool[i].expr[0] = '\0';
    wp_pool[i].val = 0;
  }
  head = NULL;
  free_ = wp_pool;
}

int wp_add(const char *e) {
  if (e == NULL || free_ == NULL) return -1;
  bool ok = false;
  char buf[256];
  snprintf(buf, sizeof(buf), "%s", e);
  word_t v = expr(buf, &ok);
  if (!ok) return -2;

  WP *wp = free_;
  free_ = free_->next;
  wp->next = head;
  head = wp;
  snprintf(wp->expr, sizeof(wp->expr), "%s", e);
  wp->val = v;
  return wp->NO;
}

bool wp_del(int no) {
  WP *prev = NULL;
  for (WP *p = head; p != NULL; prev = p, p = p->next) {
    if (p->NO == no) {
      if (prev) prev->next = p->next;
      else head = p->next;
      p->next = free_;
      free_ = p;
      return true;
    }
  }
  return false;
}

void wp_display(void) {
  if (head == NULL) {
    printf("No watchpoints.\n");
    return;
  }
  printf("Num  Value       Expr\n");
  for (WP *p = head; p != NULL; p = p->next) {
    printf("%-4d " FMT_WORD "  %s\n", p->NO, p->val, p->expr);
  }
}

bool wp_check(void) {
  bool triggered = false;
  for (WP *p = head; p != NULL; p = p->next) {
    bool ok = false;
    char buf[256];
    snprintf(buf, sizeof(buf), "%s", p->expr);
    word_t cur = expr(buf, &ok);
    if (ok && cur != p->val) {
      printf("Watchpoint %d (%s): " FMT_WORD " -> " FMT_WORD "\n", p->NO, p->expr, p->val, cur);
      p->val = cur;
      triggered = true;
    }
  }
  return triggered;
}
