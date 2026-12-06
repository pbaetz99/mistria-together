/* See channel.h. No libc on purpose: the Windows proxy is built freestanding. */
#include "channel.h"

typedef struct { uint32_t len; uint8_t data[MP_CHAN_MSG_MAX]; } slot_t;
typedef struct { slot_t s[MP_CHAN_SLOTS]; uint32_t head, count; } ring_t;

static struct {
    mp_mutex_t mu;
    int inited, up;
    uint32_t seq;                   /* accepted sends, echoed in the buffer header */
    ring_t out, in;                 /* out: game -> bridge, in: bridge -> game */
    mp_chan_stats_t st;
    mp_addr_ok_fn addr_ok;
} C;

static void copy(void *d, const void *s, size_t n) {
    uint8_t *dp = d; const uint8_t *sp = s;
    while (n--) *dp++ = *sp++;
}
static size_t slen(const char *s, size_t max) { size_t n = 0; while (n < max && s[n]) n++; return n; }
static int starts(const char *s, size_t n, const char *lit) {
    size_t i = 0;
    for (; lit[i]; i++) if (i >= n || s[i] != lit[i]) return 0;
    return 1;
}
static void put32(uint8_t *p, uint32_t v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }
static uint32_t get32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }

/* Caller holds the lock. Drops the oldest message when full. */
static int ring_push(ring_t *r, const uint8_t *d, uint32_t len, uint32_t *dropped) {
    if (len > MP_CHAN_MSG_MAX) { (*dropped)++; return -1; }
    if (r->count == MP_CHAN_SLOTS) { r->head = (r->head + 1) % MP_CHAN_SLOTS; r->count--; (*dropped)++; }
    slot_t *s = &r->s[(r->head + r->count) % MP_CHAN_SLOTS];
    s->len = len; copy(s->data, d, len); r->count++;
    return 0;
}
static void ring_pop(ring_t *r) { r->head = (r->head + 1) % MP_CHAN_SLOTS; r->count--; }

void mp_chan_init(void) {
    if (C.inited) return;
    MP_MUTEX_INIT(&C.mu);
    C.inited = 1;
}
void mp_chan_set_addr_check(mp_addr_ok_fn fn) { C.addr_ok = fn; }
void mp_chan_set_bridge(int up) { C.up = up; }
void mp_chan_stats(mp_chan_stats_t *out) {
    if (!C.inited) { *out = (mp_chan_stats_t){0}; return; }
    MP_MUTEX_LOCK(&C.mu); *out = C.st; MP_MUTEX_UNLOCK(&C.mu);
}

static int is_ours(const char *n) { return n && n[0] == 'm' && n[1] == 'p' && n[2] == '|'; }

/* Caller holds the lock. */
static int pull(uint8_t *b, uint32_t cap) {
    if (cap < MP_CHAN_HDR + 1 || cap > MP_CHAN_PULL_MAX || !C.addr_ok || !C.addr_ok(b, cap) ||
        get32(b) != MP_CHAN_MAGIC || get32(b + 4) != cap) { C.st.bad_addr++; return -1; }
    uint32_t used = 0, count = 0; int r = 0;
    while (C.in.count) {
        slot_t *s = &C.in.s[C.in.head];
        uint32_t need = s->len + 1;
        if (MP_CHAN_HDR + used + need > cap) {
            if (count || MP_CHAN_HDR + need <= cap) break;      /* wait for the next call */
            C.st.dropped_in++; ring_pop(&C.in); r = -2; continue;   /* can never fit: drop, do not clog */
        }
        copy(b + MP_CHAN_HDR + used, s->data, s->len); b[MP_CHAN_HDR + used + s->len] = 0;
        used += need; count++; ring_pop(&C.in);
    }
    put32(b + 8, count); put32(b + 12, used); put32(b + 16, C.seq);
    put32(b + 20, C.st.dropped_out + C.st.dropped_in); put32(b + 24, MP_CHAN_PROTO); put32(b + 28, (uint32_t)C.up);
    return r ? r : (int)count;
}

int mp_chan_pull(uint8_t *buf, uint32_t cap) {
    if (!C.inited) return -1;
    MP_MUTEX_LOCK(&C.mu); int r = pull(buf, cap); MP_MUTEX_UNLOCK(&C.mu);
    return r;
}

static void do_io(const char *p, size_t n) {            /* p = text after "mp|io|" */
    uintptr_t addr = 0; uint32_t cap = 0; size_t i = 0;
    for (; i < n && p[i] != '|'; i++) {
        if (p[i] < '0' || p[i] > '9' || i >= 19) { C.st.bad_name++; return; }   /* 19 digits fit uint64 */
        addr = addr * 10 + (uintptr_t)(p[i] - '0');
    }
    if (i == n) { C.st.bad_name++; return; }
    for (i++; i < n && p[i] != '|'; i++) {
        if (p[i] < '0' || p[i] > '9' || cap > 100000000u) { C.st.bad_name++; return; }
        cap = cap * 10 + (p[i] - '0');
    }
    if (i == n) { C.st.bad_name++; return; }
    const char *pl = p + i + 1; size_t pn = n - i - 1;
    if (pn && starts(pl, pn, "!echo ")) { if (ring_push(&C.in, (const uint8_t *)pl + 6, (uint32_t)pn - 6, &C.st.dropped_in) == 0) C.seq++; }
    else if (pn) { if (ring_push(&C.out, (const uint8_t *)pl, (uint32_t)pn, &C.st.dropped_out) == 0) C.seq++; }
    if (addr) pull((uint8_t *)addr, cap);
}

int mp_chan_set(const char *name) {
    if (!is_ours(name)) return 0;
    if (!C.inited) return 1;
    size_t n = slen(name, MP_CHAN_NAME_MAX + 1);
    MP_MUTEX_LOCK(&C.mu);
    C.st.calls++;
    if (n > MP_CHAN_NAME_MAX || !starts(name + 3, n - 3, "io|")) C.st.bad_name++;
    else do_io(name + 6, n - 6);
    MP_MUTEX_UNLOCK(&C.mu);
    return 1;
}

int mp_chan_get(const char *name, int *achieved) {
    if (!is_ours(name)) return 0;
    *achieved = 0;
    if (!C.inited) return 1;
    size_t n = slen(name, 64);
    MP_MUTEX_LOCK(&C.mu);
    if (starts(name + 3, n - 3, "ping|")) {
        uint32_t v = 0; size_t i = 8;
        for (; i < n && name[i] >= '0' && name[i] <= '9' && v < 1000000u; i++) v = v * 10 + (name[i] - '0');
        *achieved = (i == n && i > 8 && v == MP_CHAN_PROTO);
    } else if (starts(name + 3, n - 3, "rdy") && n == 6) *achieved = C.in.count > 0;
    else if (starts(name + 3, n - 3, "up") && n == 5) *achieved = C.up;
    else C.st.bad_name++;
    MP_MUTEX_UNLOCK(&C.mu);
    return 1;
}

int mp_chan_take_out(uint8_t *dst, uint32_t cap) {
    int r = 0;
    MP_MUTEX_LOCK(&C.mu);
    if (C.out.count) {
        slot_t *s = &C.out.s[C.out.head];
        if (s->len > cap) r = -1; else { copy(dst, s->data, s->len); r = (int)s->len; }
        ring_pop(&C.out);
    }
    MP_MUTEX_UNLOCK(&C.mu);
    return r;
}

int mp_chan_put_in(const uint8_t *src, uint32_t len) {
    for (uint32_t i = 0; i < len && len <= MP_CHAN_MSG_MAX; i++) if (!src[i]) return -1;   /* NUL would split messages in the GML buffer */
    MP_MUTEX_LOCK(&C.mu);
    int r = ring_push(&C.in, src, len, &C.st.dropped_in);
    MP_MUTEX_UNLOCK(&C.mu);
    return r;
}
