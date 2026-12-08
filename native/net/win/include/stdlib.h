/* Test runtime only (test_rt.c): the product allocates nothing in the net path (README rule 3). */
#ifndef MP_WIN_STDLIB_H
#define MP_WIN_STDLIB_H
#include <stddef.h>
void *malloc(size_t);
void *calloc(size_t, size_t);
void free(void *);
#endif
