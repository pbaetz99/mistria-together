/* Test runtime only (test_rt.c): the product allocates nothing in the net path (README rule 3). */
#ifndef MP_WIN_STDLIB_H
#define MP_WIN_STDLIB_H
#include <stddef.h>
void *malloc(size_t);
void *calloc(size_t, size_t);
void free(void *);
void *aligned_alloc(size_t, size_t);
int atoi(const char *);
long atol(const char *);
long strtol(const char *, char **, int);
long long strtoll(const char *, char **, int);
unsigned long long strtoull(const char *, char **, int);   /* decimal only */
#endif
