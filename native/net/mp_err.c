#include "mp_err.h"

const char *mp_err_name(int err)
{
    static const char *const names[] = { "ok", "arg", "limit", "full", "format", "io", "again", "state", "auth",
                                         "random", "timeout", "stopped", "abi" };
    unsigned i = 0u - (unsigned)err;   /* no int negation: INT_MIN must not overflow */
    return err <= 0 && i < sizeof names / sizeof names[0] ? names[i] : "unknown";
}
