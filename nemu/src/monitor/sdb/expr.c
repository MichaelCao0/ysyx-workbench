#include <isa.h>
#include <memory/vaddr.h>
#include <regex.h>

enum {
  TK_NOTYPE = 256,
  TK_EQ,
  TK_NEQ,
  TK_LE,
  TK_GE,
  TK_AND,
  TK_OR,
  TK_HEX,
  TK_DEC,
  TK_REG,
  TK_NEG,
  TK_DEREF,
};

static struct rule {
  const char *regex;
  int token_type;
} rules[] = {
  {" +", TK_NOTYPE},
  {"0[xX][0-9a-fA-F]+", TK_HEX},
  {"[0-9]+", TK_DEC},
  {"\\$[a-zA-Z0-9]+", TK_REG},
  {"==", TK_EQ},
  {"!=", TK_NEQ},
  {"<=", TK_LE},
  {">=", TK_GE},
  {"&&", TK_AND},
  {"\\|\\|", TK_OR},
  {"\\+", '+'},
  {"-", '-'},
  {"\\*", '*'},
  {"/", '/'},
  {"%", '%'},
  {"\\(", '('},
  {"\\)", ')'},
  {"<", '<'},
  {">", '>'},
  {"!", '!'},
};

#define NR_REGEX ARRLEN(rules)

static regex_t re[NR_REGEX] = {};

void init_regex() {
  int i;
  char error_msg[128];
  int ret;
  for (i = 0; i < NR_REGEX; i++) {
    ret = regcomp(&re[i], rules[i].regex, REG_EXTENDED);
    if (ret != 0) {
      regerror(ret, &re[i], error_msg, 128);
      panic("regex compilation failed: %s\n%s", error_msg, rules[i].regex);
    }
  }
}

typedef struct token {
  int type;
  char str[64];
} Token;

#define MAX_TOKENS 1024
static Token tokens[MAX_TOKENS] = {};
static int nr_token = 0;

static bool is_unary_prev(int t) {
  return t == '(' || t == '+' || t == '-' || t == '*' || t == '/' || t == '%' ||
         t == TK_EQ || t == TK_NEQ || t == TK_LE || t == TK_GE ||
         t == '<' || t == '>' || t == TK_AND || t == TK_OR ||
         t == '!' || t == TK_NEG || t == TK_DEREF;
}

static bool make_token(char *e) {
  int position = 0;
  int i;
  regmatch_t pmatch;
  nr_token = 0;

  while (e[position] != '\0') {
    for (i = 0; i < NR_REGEX; i++) {
      if (regexec(&re[i], e + position, 1, &pmatch, 0) == 0 && pmatch.rm_so == 0) {
        char *substr_start = e + position;
        int substr_len = pmatch.rm_eo;
        position += substr_len;

        if (rules[i].token_type == TK_NOTYPE) break;
        if (nr_token >= MAX_TOKENS) {
          printf("expr: too many tokens\n");
          return false;
        }

        int type = rules[i].token_type;
        if (type == '-' && (nr_token == 0 || is_unary_prev(tokens[nr_token - 1].type))) {
          type = TK_NEG;
        } else if (type == '*' && (nr_token == 0 || is_unary_prev(tokens[nr_token - 1].type))) {
          type = TK_DEREF;
        }

        tokens[nr_token].type = type;
        int copy_len = substr_len < (int)sizeof(tokens[nr_token].str) - 1
                     ? substr_len : (int)sizeof(tokens[nr_token].str) - 1;
        memcpy(tokens[nr_token].str, substr_start, copy_len);
        tokens[nr_token].str[copy_len] = '\0';
        nr_token++;
        break;
      }
    }

    if (i == NR_REGEX) {
      printf("no match at position %d\n%s\n%*.s^\n", position, e, position, "");
      return false;
    }
  }

  return true;
}

static bool check_parentheses(int p, int q, bool *ok) {
  if (tokens[p].type != '(' || tokens[q].type != ')') return false;
  int depth = 0;
  for (int i = p; i <= q; i++) {
    if (tokens[i].type == '(') depth++;
    else if (tokens[i].type == ')') depth--;
    if (depth < 0) { *ok = false; return false; }
    if (depth == 0 && i < q) return false;
  }
  if (depth != 0) { *ok = false; return false; }
  return true;
}

static int op_prec(int t) {
  switch (t) {
    case TK_OR:  return 1;
    case TK_AND: return 2;
    case TK_EQ:
    case TK_NEQ: return 3;
    case '<':
    case '>':
    case TK_LE:
    case TK_GE:  return 4;
    case '+':
    case '-':    return 5;
    case '*':
    case '/':
    case '%':    return 6;
    case TK_NEG:
    case TK_DEREF:
    case '!':    return 7;
    default:     return 100;
  }
}

static word_t eval(int p, int q, bool *ok) {
  if (!*ok) return 0;
  if (p > q) {
    *ok = false;
    return 0;
  }
  if (p == q) {
    if (tokens[p].type == TK_DEC) {
      return (word_t)strtoull(tokens[p].str, NULL, 10);
    } else if (tokens[p].type == TK_HEX) {
      return (word_t)strtoull(tokens[p].str, NULL, 16);
    } else if (tokens[p].type == TK_REG) {
      return isa_reg_str2val(tokens[p].str, ok);
    }
    *ok = false;
    return 0;
  }
  if (check_parentheses(p, q, ok)) {
    if (!*ok) return 0;
    return eval(p + 1, q - 1, ok);
  }
  if (!*ok) return 0;

  int op = -1;
  int min_prec = 100;
  int depth = 0;
  for (int i = p; i <= q; i++) {
    if (tokens[i].type == '(') { depth++; continue; }
    if (tokens[i].type == ')') { depth--; if (depth < 0) { *ok = false; return 0; } continue; }
    if (depth != 0) continue;
    int prec = op_prec(tokens[i].type);
    if (prec == 100) continue;
    // Right-associative for unary operators (prec == 7), left-associative for binary (<=)
    if (prec == 7) {
      if (prec < min_prec) { min_prec = prec; op = i; }
    } else {
      if (prec <= min_prec) { min_prec = prec; op = i; }
    }
  }
  if (depth != 0 || op < 0) {
    *ok = false;
    return 0;
  }

  int op_type = tokens[op].type;
  if (op_type == TK_NEG || op_type == TK_DEREF || op_type == '!') {
    if (op != p) { *ok = false; return 0; }
    word_t val = eval(p + 1, q, ok);
    if (!*ok) return 0;
    if (op_type == TK_NEG) return (word_t)(-(sword_t)val);
    if (op_type == '!') return !val;
    return vaddr_read((vaddr_t)val, 4);
  }

  word_t val1 = eval(p, op - 1, ok);
  word_t val2 = eval(op + 1, q, ok);
  if (!*ok) return 0;

  switch (op_type) {
    case '+':    return val1 + val2;
    case '-':    return val1 - val2;
    case '*':    return val1 * val2;
    case '/':    if (val2 == 0) { *ok = false; return 0; } return val1 / val2;
    case '%':    if (val2 == 0) { *ok = false; return 0; } return val1 % val2;
    case TK_EQ:  return val1 == val2;
    case TK_NEQ: return val1 != val2;
    case '<':    return val1 < val2;
    case '>':    return val1 > val2;
    case TK_LE:  return val1 <= val2;
    case TK_GE:  return val1 >= val2;
    case TK_AND: return val1 && val2;
    case TK_OR:  return val1 || val2;
    default:     *ok = false; return 0;
  }
}

word_t expr(char *e, bool *success) {
  *success = true;
  if (e == NULL || !make_token(e) || nr_token == 0) {
    *success = false;
    return 0;
  }
  return eval(0, nr_token - 1, success);
}
