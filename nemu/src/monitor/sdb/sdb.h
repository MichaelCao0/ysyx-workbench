#ifndef __SDB_H__
#define __SDB_H__

#include <common.h>

word_t expr(char *e, bool *success);
int wp_add(const char *e);
bool wp_del(int no);
void wp_display(void);
bool wp_check(void);

#endif
