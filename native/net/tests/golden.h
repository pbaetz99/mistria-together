/* Reading the golden files in tests/golden/ (made by gen/ from the C# relay and by json_diff.py from Python). Lines are space
 * separated words; byte strings are lower-case hex, "-" for empty. Paths are relative to native/net, where make runs the tests. */
#ifndef MP_GOLDEN_H
#define MP_GOLDEN_H
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define GOLDEN_LINE 65536u

/* hex word to bytes; returns the length or -1 */
static inline int golden_hex(const char *w, uint8_t *out, size_t cap)
{
    if (strcmp(w, "-") == 0)
        return 0;
    size_t n = strlen(w);
    if (n % 2 || n / 2 > cap)
        return -1;
    for (size_t k = 0; k < n / 2; k++) {
        unsigned v;
        if (sscanf(w + 2 * k, "%2x", &v) != 1)
            return -1;
        out[k] = (uint8_t)v;
    }
    return (int)(n / 2);
}

/* splits line in place into at most max words */
static inline int golden_words(char *line, char **w, int max)
{
    int n = 0;
    for (char *t = strtok(line, " \n"); t && n < max; t = strtok(NULL, " \n"))
        w[n++] = t;
    return n;
}

#endif
