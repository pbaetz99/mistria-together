/* The few libc string functions the freestanding Windows build supplies (rt_win.c). A call to anything else fails to compile. */
#ifndef MP_WIN_STRING_H
#define MP_WIN_STRING_H
#include <stddef.h>
void *memcpy(void *, const void *, size_t);
void *memmove(void *, const void *, size_t);
void *memset(void *, int, size_t);
int memcmp(const void *, const void *, size_t);
size_t strlen(const char *);
size_t strnlen(const char *, size_t);
int strcmp(const char *, const char *);
int strncmp(const char *, const char *, size_t);
char *strchr(const char *, int);
char *strrchr(const char *, int);
char *strncpy(char *, const char *, size_t);
char *strcpy(char *, const char *);
size_t strcspn(const char *, const char *);   /* strcspn and strtok: test runtime only */
char *strtok(char *, const char *);
#endif
