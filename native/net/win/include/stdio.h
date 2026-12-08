/* Formatting from rt_win.c; printf and fprintf only exist in the test runtime (test_rt.c), the product has no console. */
#ifndef MP_WIN_STDIO_H
#define MP_WIN_STDIO_H
#include <stdarg.h>
#include <stddef.h>
typedef struct mp_file FILE;
extern FILE mp_stdout, mp_stderr, mp_stdin;
#define stdout (&mp_stdout)
#define stderr (&mp_stderr)
#define stdin (&mp_stdin)
#define MP_PRINTF(a, b) __attribute__((format(printf, a, b)))
int vsnprintf(char *, size_t, const char *, va_list);
int snprintf(char *, size_t, const char *, ...) MP_PRINTF(3, 4);
int printf(const char *, ...) MP_PRINTF(1, 2);
int fprintf(FILE *, const char *, ...) MP_PRINTF(2, 3);
FILE *fopen(const char *, const char *);
int fclose(FILE *);
int fflush(FILE *);
char *fgets(char *, int, FILE *);
size_t fread(void *, size_t, size_t, FILE *);
int sprintf(char *, const char *, ...) MP_PRINTF(2, 3);
int sscanf(const char *, const char *, ...);   /* only "%<n>x" */
#endif
