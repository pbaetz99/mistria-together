/* See channel.h. No libc on purpose: the Windows proxy is built freestanding. */
#include "channel.h"

typedef struct { uint32_t len; uint8_t data[MP_CHAN_MSG_MAX]; } slot_t;
typedef struct { slot_t s[MP_CHAN_SLOTS]; uint32_t head, count; } ring_t;

static struct {
    mp_mutex_t mu;
    int inited;
    uint32_t seq;                   /* accepted sends, in the slot header */
    ring_t out, in;                 /* out: game -> bridge, in: bridge -> game */
    mp_chan_stats_t st;
    char *slot;
    void (*publish)(const char *, uint32_t);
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
static uint32_t put_u32(char *p, uint32_t v) {          /* decimal, returns length */
    char t[10]; uint32_t n = 0, i = 0;
    do { t[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (n) p[i++] = t[--n];
    return i;
}

/* Caller holds the lock. Drops the oldest message when full. */
static int ring_push(ring_t *r, const uint8_t *d, uint32_t len, uint32_t *dropped) {
    if (len > MP_CHAN_MSG_MAX) { (*dropped)++; return -1; }
    if (r->count == MP_CHAN_SLOTS) { r->head = (r->head + 1) % MP_CHAN_SLOTS; r->count--; (*dropped)++; }
    slot_t *s = &r->s[(r->head + r->count) % MP_CHAN_SLOTS];
    s->len = len; copy(s->data, d, len); r->count++;
    return 0;
}
static void ring_pop(ring_t *r) { r->head = (r->head + 1) % MP_CHAN_SLOTS; r->count--; }

void mp_chan_init(char *slot, void (*publish)(const char *, uint32_t)) {
    if (C.inited) return;
    MP_MUTEX_INIT(&C.mu);
    C.slot = slot; C.publish = publish; slot[0] = 0;
    C.inited = 1;
}
void mp_chan_stats(mp_chan_stats_t *out) {
    if (!C.inited) { *out = (mp_chan_stats_t){0}; return; }
    MP_MUTEX_LOCK(&C.mu); *out = C.st; MP_MUTEX_UNLOCK(&C.mu);
}

/* Caller holds the lock. Header first, then as many queued bridge->game messages as fit. */
static void write_slot(void) {
    uint32_t count = 0, body = 0, i;
    for (i = 0; i < C.in.count; i++) {
        uint32_t need = 1 + C.in.s[(C.in.head + i) % MP_CHAN_SLOTS].len;
        if (body + need > MP_CHAN_SLOT_MAX - MP_CHAN_HDR_MAX) break;   /* stays queued for the next call */
        body += need; count++;
    }
    char *p = C.slot;
    uint32_t n = 0;
    p[n++] = MP_CHAN_SEP;
    n += put_u32(p + n, MP_CHAN_PROTO); p[n++] = '|';
    n += put_u32(p + n, C.seq); p[n++] = '|';
    n += put_u32(p + n, C.st.dropped_out + C.st.dropped_in); p[n++] = '|';
    n += put_u32(p + n, count);
    for (i = 0; i < count; i++) {
        slot_t *s = &C.in.s[C.in.head];
        p[n++] = MP_CHAN_SEP; copy(p + n, s->data, s->len); n += s->len;
        ring_pop(&C.in);
    }
    p[n] = 0;
    if (C.publish) C.publish(p, n);
}

/* Caller holds the lock. p = text after "mp|io|". */
static void do_io(const char *p, size_t n) {
    if (n > MP_CHAN_MSG_MAX) { C.st.dropped_out++; return; }
    if (starts(p, n, "!echo ")) {
        int ok = 1;
        size_t a = 6;
        for (size_t i = 6; i <= n; i++)
            if (i == n || p[i] == MP_CHAN_SEP) {
                ok &= ring_push(&C.in, (const uint8_t *)p + a, (uint32_t)(i - a), &C.st.dropped_in) == 0;
                a = i + 1;
            }
        if (ok) C.seq++;
    } else if (n && ring_push(&C.out, (const uint8_t *)p, (uint32_t)n, &C.st.dropped_out) == 0) C.seq++;
}

int mp_chan_set(const char *name) {
    if (!name || name[0] != 'm' || name[1] != 'p' || name[2] != '|') return 0;
    if (!C.inited) return 1;
    size_t n = slen(name, MP_CHAN_NAME_MAX + 1);
    MP_MUTEX_LOCK(&C.mu);
    C.st.calls++;
    if (!starts(name + 3, n - 3, "io|")) C.st.bad_name++;
    else {
        if (n > MP_CHAN_NAME_MAX) C.st.dropped_out++;
        else do_io(name + 6, n - 6);
        write_slot();
    }
    MP_MUTEX_UNLOCK(&C.mu);
    return 1;
}

int mp_chan_take_out(uint8_t *dst, uint32_t cap) {
    int r = 0;
    if (!C.inited) return 0;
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
    if (!C.inited) return -1;
    int bad = len > MP_CHAN_MSG_MAX;
    for (uint32_t i = 0; i < len && !bad; i++) bad = !src[i] || src[i] == MP_CHAN_SEP;   /* would split messages in the slot */
    MP_MUTEX_LOCK(&C.mu);
    int r = bad ? (C.st.dropped_in++, -1) : ring_push(&C.in, src, len, &C.st.dropped_in);
    MP_MUTEX_UNLOCK(&C.mu);
    return r;
}
