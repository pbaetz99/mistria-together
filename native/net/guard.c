/* The relay's guards in fixed-size C; see guard.h. Decisions match HandshakeGuard.cs, WrongCodeTally.cs and PeerGuards.cs. */
#include "guard.h"
#include <string.h>

/* ---- sender key */
void mp_sender_key_of(mp_sender_key *k, const plat_addr *a)
{
    static const uint8_t mapped[12] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff };
    memset(k, 0, sizeof *k);
    if (a->family == 4) {
        k->b[0] = 4;
        memcpy(k->b + 1, a->ip, 4);
    } else if (memcmp(a->ip, mapped, sizeof mapped) == 0) {
        k->b[0] = 4;
        memcpy(k->b + 1, a->ip + 12, 4);
    } else {
        k->b[0] = 6;
        memcpy(k->b + 1, a->ip, 8);   /* the /64: one subscriber can send from any address in it */
    }
}

/* ---- HandshakeGuard */
#define SENDER_BURST_MILLI   2000u
#define HOST_BURST_MILLI    10000u
#define HOST_MILLI_PER_MS       5u      /* one host token per 200 ms */
#define MAX_MISSES              5u
#define HOST_MISS_LIMIT        20u
#define HOST_SLOW_MISS_LIMIT   60u
#define MISS_WINDOW_MS      600000u
#define HOST_WINDOW_MS       60000u
#define HOST_SLOW_WINDOW_MS 3600000u
#define FORGET_AFTER_MS     3600000u
#define IDLE_FRESH_MS         5000u
#define INDEX_SIZE          (2u * MP_GUARD_MAX_SENDERS)
#define INDEX_MASK          (INDEX_SIZE - 1u)
static const uint32_t LOCK_MS[4] = { 30000u, 120000u, 600000u, 3600000u };

static uint32_t home_of(const mp_guard *g, const mp_sender_key *k)
{
    uint64_t x = g->seed;
    for (size_t i = 0; i < sizeof k->b; i++)
        x = (x ^ k->b[i]) * 0x100000001b3ULL;
    x ^= x >> 32;
    x *= 0x9E3779B97F4A7C15ULL;
    x ^= x >> 29;
    return (uint32_t)x & INDEX_MASK;
}

static int key_eq(const mp_sender_key *a, const mp_sender_key *b) { return memcmp(a->b, b->b, sizeof a->b) == 0; }

void mp_guard_init(mp_guard *g, const mp_log *log, uint64_t seed, uint32_t max_senders)
{
    memset(g, 0, sizeof *g);
    g->log = log;
    g->seed = seed;
    g->cap = (max_senders == 0 || max_senders > MP_GUARD_MAX_SENDERS) ? MP_GUARD_MAX_SENDERS : max_senders;
    g->host_tokens = HOST_BURST_MILLI;
    g->free_top = (uint16_t)g->cap;
    for (uint32_t i = 0; i < g->cap; i++)
        g->free_slot[i] = (uint16_t)(g->cap - 1u - i);
}

/* slot of key, or -1 */
static int lookup(const mp_guard *g, const mp_sender_key *k)
{
    uint32_t p = home_of(g, k);
    for (uint32_t n = 0; n < INDEX_SIZE; n++, p = (p + 1u) & INDEX_MASK) {
        uint16_t e = g->index[p];
        if (e == 0)
            return -1;
        if (key_eq(&g->slot[e - 1u].key, k))
            return (int)(e - 1u);
    }
    return -1;
}

static void remove_slot(mp_guard *g, uint32_t s)
{
    uint32_t i = home_of(g, &g->slot[s].key);
    for (uint32_t n = 0; n < INDEX_SIZE && g->index[i] != s + 1u; n++)
        i = (i + 1u) & INDEX_MASK;
    if (g->index[i] != s + 1u)
        return;   /* cannot happen: every held slot is indexed */
    uint32_t j = i;
    for (uint32_t n = 0; n < INDEX_SIZE; n++) {   /* backward-shift deletion keeps probe chains unbroken */
        j = (j + 1u) & INDEX_MASK;
        if (g->index[j] == 0)
            break;
        uint32_t k = home_of(g, &g->slot[g->index[j] - 1u].key);
        int stays = (i <= j) ? (i < k && k <= j) : (i < k || k <= j);
        if (stays)
            continue;
        g->index[i] = g->index[j];
        i = j;
    }
    g->index[i] = 0;
    memset(&g->slot[s], 0, sizeof g->slot[s]);
    g->free_slot[g->free_top++] = (uint16_t)s;
    g->used--;
}

static int forgettable(const mp_guard_sender *s, uint64_t now)
{
    return now - s->last_seen > FORGET_AFTER_MS ||
           (s->misses == 0 && s->rounds == 0 && now - s->last_seen > IDLE_FRESH_MS);
}

static mp_guard_sender *find_or_add(mp_guard *g, const mp_sender_key *k, uint64_t now)
{
    int s = lookup(g, k);
    if (s >= 0)
        return &g->slot[s];
    if (g->used >= g->cap) {
        /* one sweep per IDLE_FRESH_MS: nothing becomes forgettable sooner, and a flood must not cost a full pass each */
        if (now < g->next_sweep)
            return NULL;
        g->next_sweep = now + IDLE_FRESH_MS;
        for (uint32_t i = 0; i < g->cap; i++)
            if (g->slot[i].key.b[0] != 0 && now >= g->slot[i].locked_until && forgettable(&g->slot[i], now))
                remove_slot(g, i);
        if (g->used >= g->cap)
            return NULL;
    }
    uint32_t id = g->free_slot[--g->free_top];
    mp_guard_sender *n = &g->slot[id];
    memset(n, 0, sizeof *n);
    n->key = *k;
    n->tokens = SENDER_BURST_MILLI;
    n->refilled = n->last_seen = now;
    uint32_t p = home_of(g, k);
    for (uint32_t c = 0; c < INDEX_SIZE && g->index[p] != 0; c++)
        p = (p + 1u) & INDEX_MASK;
    g->index[p] = (uint16_t)(id + 1u);
    g->used++;
    return n;
}

static uint32_t min_u32(uint64_t a, uint32_t b) { return a < b ? (uint32_t)a : b; }

int mp_guard_begin(mp_guard *g, const mp_sender_key *who, uint64_t now)
{
    if (!g->started) {
        g->started = 1;
        g->host_refilled = now;
    }
    if (now < g->host_locked_until)
        return MP_GUARD_DROP;
    mp_guard_sender *s = find_or_add(g, who, now);
    if (s == NULL)
        return MP_GUARD_DROP;
    s->last_seen = now;
    s->tokens = min_u32((uint64_t)s->tokens + (now - s->refilled), SENDER_BURST_MILLI);   /* 1 milli-token per ms */
    s->refilled = now;
    g->host_tokens = min_u32((uint64_t)g->host_tokens + (now - g->host_refilled) * HOST_MILLI_PER_MS, HOST_BURST_MILLI);
    g->host_refilled = now;
    if (s->tokens < 1000u || g->host_tokens < 1000u)
        return MP_GUARD_DROP;
    s->tokens -= 1000u;
    g->host_tokens -= 1000u;
    return now < s->locked_until ? MP_GUARD_REFUSE : MP_GUARD_ALLOW;
}

void mp_guard_failed(mp_guard *g, const mp_sender_key *who, uint64_t now)
{
    mp_guard_sender *s = find_or_add(g, who, now);
    if (s != NULL) {
        if (now - s->last_miss > MISS_WINDOW_MS)
            s->misses = 0;
        s->last_miss = now;
        if (++s->misses >= MAX_MISSES) {
            s->misses = 0;
            uint32_t ms = LOCK_MS[s->rounds < 3u ? s->rounds : 3u];
            if (s->rounds < 255u)
                s->rounds++;
            s->locked_until = now + ms;
            if (g->log != NULL)   /* once per lockout, never the address or the attempts */
                mp_logf(g->log, MP_LOG_ERROR, "[NET] a sender is locked out for %u s after %u wrong join codes.", ms / 1000u, MAX_MISSES);
        }
    }
    if (now - g->host_window_start > HOST_WINDOW_MS) {
        g->host_window_start = now;
        g->host_misses = 0;
    }
    if (now - g->host_slow_start > HOST_SLOW_WINDOW_MS) {
        g->host_slow_start = now;
        g->host_slow_misses = 0;
    }
    g->host_slow_misses++;
    if (++g->host_misses >= HOST_MISS_LIMIT || g->host_slow_misses >= HOST_SLOW_MISS_LIMIT) {
        g->host_misses = g->host_slow_misses = 0;
        uint32_t ms = LOCK_MS[g->host_rounds < 3u ? g->host_rounds : 3u];
        if (g->host_rounds < 255u)
            g->host_rounds++;
        g->host_locked_until = now + ms;
        if (g->log != NULL)
            mp_logf(g->log, MP_LOG_ERROR, "[NET] Too many wrong join codes; nobody can join for %u s.", ms / 1000u);
    }
}

void mp_guard_succeeded(mp_guard *g, const mp_sender_key *who)
{
    int s = lookup(g, who);
    if (s >= 0)
        remove_slot(g, (uint32_t)s);
    g->host_misses = g->host_slow_misses = 0;
    g->host_rounds = 0;
    g->host_locked_until = 0;
}

uint32_t mp_guard_senders(const mp_guard *g) { return g->used; }

/* ---- WrongCodeTally */
void mp_tally_init(mp_tally *t) { memset(t, 0, sizeof *t); }

static int tally_find(const mp_tally *t, uint64_t host)
{
    for (uint32_t i = 0; i < MP_TALLY_SLOTS; i++)
        if (t->count[i] != 0 && t->host[i] == host)
            return (int)i;
    return -1;
}

int mp_tally_record(mp_tally *t, uint64_t host)
{
    int i = tally_find(t, host);
    if (i < 0) {   /* a free slot, else the one with the fewest refusals goes (a blocked host is the last to be forgotten) */
        uint32_t best = 0;
        for (uint32_t k = 0; k < MP_TALLY_SLOTS; k++) {
            if (t->count[k] == 0) { best = k; break; }
            if (t->count[k] < t->count[best]) best = k;
        }
        t->host[best] = host;
        t->count[best] = 0;
        i = (int)best;
    }
    if (t->count[i] < 255u)
        t->count[i]++;
    return t->count[i] >= MP_TALLY_MAX;
}

int mp_tally_blocked(const mp_tally *t, uint64_t host)
{
    int i = tally_find(t, host);
    return i >= 0 && t->count[i] >= MP_TALLY_MAX;
}

void mp_tally_clear(mp_tally *t, uint64_t host)
{
    int i = tally_find(t, host);
    if (i >= 0)
        t->count[i] = 0;
}

/* ---- PlayerBindings */
void mp_bindings_init(mp_bindings *b) { memset(b, 0, sizeof *b); }

static int id_valid(const char *id, size_t len)
{
    if (id == NULL || len == 0 || len > MP_PB_ID_MAX)
        return 0;
    size_t units = 0;
    int visible = 0;
    for (size_t i = 0; i < len; i++) {
        uint8_t c = (uint8_t)id[i];
        if (c == 0 || c >= 0xf8)
            return 0;
        if (c >= 0xf0)
            units += 2;                /* a 4-byte sequence is a surrogate pair in UTF-16 */
        else if (c < 0x80 || c >= 0xc0)
            units += 1;                /* continuation bytes add nothing */
        if (!(c == ' ' || (c >= 9 && c <= 13)))
            visible = 1;
    }
    return visible && units <= 64u;   /* IsNullOrWhiteSpace and MaxPlayerIdChars */
}

static int pb_find_id(const mp_pb_entry *t, const char *id, size_t len)
{
    for (uint32_t i = 0; i < MP_PB_SLOTS; i++)
        if (t[i].used && t[i].len == len && memcmp(t[i].id, id, len) == 0)
            return (int)i;
    return -1;
}

static int pb_find_owner(const mp_pb_entry *t, uint32_t owner)
{
    for (uint32_t i = 0; i < MP_PB_SLOTS; i++)
        if (t[i].used && t[i].owner == owner)
            return (int)i;
    return -1;
}

static int pb_free(const mp_pb_entry *t)
{
    for (uint32_t i = 0; i < MP_PB_SLOTS; i++)
        if (!t[i].used)
            return (int)i;
    return -1;
}

static void pb_put(mp_pb_entry *e, uint32_t owner, const char *id, size_t len)
{
    e->used = 1;
    e->len = (uint8_t)len;
    e->owner = owner;
    memcpy(e->id, id, len);
}

/* ReleaseLocked: the id, when the owner held it and still owns it; the owner's own entry goes either way */
static int release_locked(mp_bindings *b, uint32_t owner, char *out, size_t cap)
{
    int o = pb_find_owner(b->by_owner, owner);
    if (o < 0)
        return -1;
    mp_pb_entry mine = b->by_owner[o];
    b->by_owner[o].used = 0;
    int h = pb_find_id(b->by_id, mine.id, mine.len);
    if (h < 0 || b->by_id[h].owner != owner)
        return -1;
    b->by_id[h].used = 0;
    if (out != NULL)
        memcpy(out, mine.id, mine.len < cap ? mine.len : cap);
    return (int)mine.len;
}

int mp_bindings_bind(mp_bindings *b, uint32_t owner, const char *id, size_t len)
{
    if (!id_valid(id, len))
        return MP_BIND_INVALID;
    int h = pb_find_id(b->by_id, id, len);
    int o = pb_find_owner(b->by_owner, owner);
    if (o >= 0 && b->by_owner[o].len == len && memcmp(b->by_owner[o].id, id, len) == 0)
        return (h >= 0 && b->by_id[h].owner == owner) ? MP_BIND_OK : MP_BIND_DUPLICATE;
    if (h >= 0)   /* someone else's id: a new connection is turned away, a bound one only loses this packet */
        return o >= 0 ? MP_BIND_MISMATCH : MP_BIND_DUPLICATE;
    int rebound = o >= 0 && release_locked(b, owner, NULL, 0) >= 0;
    int fi = pb_free(b->by_id), fo = pb_free(b->by_owner);
    if (fi < 0 || fo < 0)
        return MP_BIND_FULL;
    pb_put(&b->by_id[fi], owner, id, len);
    pb_put(&b->by_owner[fo], owner, id, len);
    return rebound ? MP_BIND_REBOUND : MP_BIND_OK;
}

int mp_bindings_bind_local(mp_bindings *b, uint32_t owner, const char *id, size_t len)
{
    if (!id_valid(id, len))
        return MP_BIND_INVALID;
    release_locked(b, owner, NULL, 0);
    int h = pb_find_id(b->by_id, id, len);   /* the local id always wins: a remote claim on it is overwritten */
    int fo = pb_free(b->by_owner);
    if (fo < 0 || (h < 0 && pb_free(b->by_id) < 0))
        return MP_BIND_FULL;
    pb_put(&b->by_id[h >= 0 ? h : pb_free(b->by_id)], owner, id, len);
    pb_put(&b->by_owner[fo], owner, id, len);
    return MP_BIND_OK;
}

int mp_bindings_release(mp_bindings *b, uint32_t owner, char *out, size_t cap)
{
    return release_locked(b, owner, out, cap);
}

/* ---- SnapshotRequestGate */
void mp_snap_gate_init(mp_snap_gate *g, uint32_t min_ms)
{
    memset(g, 0, sizeof *g);
    g->min_ms = min_ms;
}

int mp_snap_gate_begin(mp_snap_gate *g, uint64_t now)
{
    if (g->busy || (g->has_last && now - g->last < g->min_ms))
        return 0;
    g->busy = 1;
    return 1;
}

void mp_snap_gate_end(mp_snap_gate *g, uint64_t now)
{
    g->busy = 0;
    g->has_last = 1;
    g->last = now;
}
