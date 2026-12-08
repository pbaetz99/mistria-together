/* Error codes for every function of the net part (docs/PLAN-V6-INPROCESS.md section 1.4): 0 is success, a negative value is
 * an error the caller handles (drop the packet, end the session, retry). Never abort, never assert in the product. Functions that
 * return a length or count use >= 0 for the value and these codes for failure. Append new codes at the end, numbers stay fixed. */
#ifndef MP_ERR_H
#define MP_ERR_H

enum {
    MP_OK        =   0,
    MP_E_ARG     =  -1,  /* caller passed a bad argument (bug on our side) */
    MP_E_LIMIT   =  -2,  /* input larger than its fixed limit (mp_limits.h) */
    MP_E_FULL    =  -3,  /* buffer, queue, pool or table full: drop and count, never wait */
    MP_E_FORMAT  =  -4,  /* malformed input from the partner, Steam or a file */
    MP_E_IO      =  -5,  /* file or socket error */
    MP_E_AGAIN   =  -6,  /* nothing now, try again next round */
    MP_E_STATE   =  -7,  /* not allowed in the current state */
    MP_E_AUTH    =  -8,  /* code proof failed or peer not allowed */
    MP_E_RANDOM  =  -9,  /* the OS gave no random bytes: abort the session, there is no fallback (plan 4.1 c) */
    MP_E_TIMEOUT = -10,
    MP_E_STOPPED = -11,  /* the net part is stopping or Steam is dead */
    MP_E_ABI     = -12,  /* loader and net part were built for different MPNET_ABI (mpnet.h) */
};

/* Short stable name for logs and mp_status.json ("ok", "limit", ...); "unknown" for anything else. */
const char *mp_err_name(int err);

#endif
