#include <isa.h>
#include <cpu/cpu.h>
#include <memory/vaddr.h>
#include <readline/readline.h>
#include <readline/history.h>
#include "sdb.h"

static int is_batch_mode = false;

void init_regex();
void init_wp_pool();

static char* rl_gets() {
  static char *line_read = NULL;
  if (line_read) {
    free(line_read);
    line_read = NULL;
  }
  line_read = readline("(nemu) ");
  if (line_read && *line_read) {
    add_history(line_read);
  }
  return line_read;
}

static int cmd_c(char *args) {
  (void)args;
  cpu_exec(-1);
  return 0;
}

static int cmd_q(char *args) {
  (void)args;
  nemu_state.state = NEMU_QUIT;
  return -1;
}

static int cmd_si(char *args) {
  uint64_t n = 1;
  if (args != NULL) {
    char *tok = strtok(args, " ");
    if (tok != NULL) n = strtoull(tok, NULL, 10);
  }
  cpu_exec(n);
  return 0;
}

static int cmd_info(char *args) {
  char *sub = args ? strtok(args, " ") : NULL;
  if (sub == NULL) {
    printf("Usage: info r | info w\n");
    return 0;
  }
  if (strcmp(sub, "r") == 0) {
    isa_reg_display();
  } else if (strcmp(sub, "w") == 0) {
    wp_display();
  } else {
    printf("Unknown info subcommand '%s'\n", sub);
  }
  return 0;
}

static int cmd_x(char *args) {
  if (args == NULL) {
    printf("Usage: x N EXPR\n");
    return 0;
  }
  char *n_str = strtok(args, " ");
  char *expr_str = n_str ? strtok(NULL, "") : NULL;
  if (n_str == NULL || expr_str == NULL) {
    printf("Usage: x N EXPR\n");
    return 0;
  }
  int n = atoi(n_str);
  bool ok = false;
  vaddr_t addr = (vaddr_t)expr(expr_str, &ok);
  if (!ok) {
    printf("Invalid expression: %s\n", expr_str);
    return 0;
  }
  for (int i = 0; i < n; i++) {
    word_t val = vaddr_read(addr + (vaddr_t)(i * 4), 4);
    printf(FMT_WORD ": " FMT_WORD "\n", addr + (vaddr_t)(i * 4), val);
  }
  return 0;
}

static int cmd_p(char *args) {
  if (args == NULL) {
    printf("Usage: p EXPR\n");
    return 0;
  }
  bool ok = false;
  word_t val = expr(args, &ok);
  if (!ok) {
    printf("Invalid expression: %s\n", args);
    return 0;
  }
  printf("%u (" FMT_WORD ")\n", (uint32_t)val, val);
  return 0;
}

static int cmd_w(char *args) {
  if (args == NULL) {
    printf("Usage: w EXPR\n");
    return 0;
  }
  int no = wp_add(args);
  if (no == -1) printf("Watchpoint pool full\n");
  else if (no == -2) printf("Invalid expression: %s\n", args);
  else printf("Watchpoint %d set on %s\n", no, args);
  return 0;
}

static int cmd_d(char *args) {
  if (args == NULL) {
    printf("Usage: d N\n");
    return 0;
  }
  int no = atoi(args);
  if (wp_del(no)) printf("Deleted watchpoint %d\n", no);
  else printf("Watchpoint %d not found\n", no);
  return 0;
}

static int cmd_help(char *args);

static struct {
  const char *name;
  const char *description;
  int (*handler) (char *);
} cmd_table [] = {
  { "help", "Display information about all supported commands", cmd_help },
  { "c",    "Continue the execution of the program", cmd_c },
  { "q",    "Exit NEMU", cmd_q },
  { "si",   "Step N instructions (default 1)", cmd_si },
  { "info", "Print program state: info r (registers) or info w (watchpoints)", cmd_info },
  { "x",    "Examine memory: x N EXPR", cmd_x },
  { "p",    "Evaluate expression: p EXPR", cmd_p },
  { "w",    "Set watchpoint: w EXPR", cmd_w },
  { "d",    "Delete watchpoint: d N", cmd_d },
};

#define NR_CMD ARRLEN(cmd_table)

static int cmd_help(char *args) {
  char *arg = args ? strtok(args, " ") : NULL;
  if (arg == NULL) {
    for (int i = 0; i < NR_CMD; i++) {
      printf("%s - %s\n", cmd_table[i].name, cmd_table[i].description);
    }
  } else {
    for (int i = 0; i < NR_CMD; i++) {
      if (strcmp(arg, cmd_table[i].name) == 0) {
        printf("%s - %s\n", cmd_table[i].name, cmd_table[i].description);
        return 0;
      }
    }
    printf("Unknown command '%s'\n", arg);
  }
  return 0;
}

void sdb_set_batch_mode() {
  is_batch_mode = true;
}

void sdb_mainloop() {
  if (is_batch_mode) {
    cmd_c(NULL);
    return;
  }

  for (char *str; (str = rl_gets()) != NULL; ) {
    char *str_end = str + strlen(str);
    char *cmd = strtok(str, " ");
    if (cmd == NULL) { continue; }
    char *args = cmd + strlen(cmd) + 1;
    if (args >= str_end) args = NULL;

#ifdef CONFIG_DEVICE
    extern void sdl_clear_event_queue();
    sdl_clear_event_queue();
#endif

    int i;
    for (i = 0; i < NR_CMD; i++) {
      if (strcmp(cmd, cmd_table[i].name) == 0) {
        if (cmd_table[i].handler(args) < 0) { return; }
        break;
      }
    }
    if (i == NR_CMD) { printf("Unknown command '%s'\n", cmd); }
  }
}

void init_sdb() {
  init_regex();
  init_wp_pool();
}
