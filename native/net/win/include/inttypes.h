/* printf format macros of the types in <stdint.h>; LLP64: int64_t is long long, so "ll" */
#ifndef MP_WIN_INTTYPES_H
#define MP_WIN_INTTYPES_H
#include <stdint.h>
#define PRId32 "d"
#define PRIu32 "u"
#define PRIx32 "x"
#define PRId64 "lld"
#define PRIu64 "llu"
#define PRIx64 "llx"
#endif
