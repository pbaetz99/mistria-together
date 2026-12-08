/* The memory channel behind chan.h: pieces in and out of the loader's channel core (format and rules in chan.h). */
#include "chan.h"
#include "mp_err.h"
#include <string.h>

#define MP_CH_TAKES 16u   /* messages taken per tick: twice what the core's ring holds */

static uint32_t put_u32(uint8_t *p, uint32_t v)   /* decimal, returns the length */
{
    uint8_t t[10];
    uint32_t n = 0, i = 0;
    do {
        t[n++] = (uint8_t)('0' + v % 10);
        v /= 10;
    } while (v);
    while (n)
        p[i++] = t[--n];
    return i;
}

/* "<kind><seq>.<i>" and, for a piece (n > 0), "/<n>|". At most MP_CH_HDR_MAX bytes. */
static uint32_t head(uint8_t *p, char kind, uint32_t seq, uint32_t i, uint32_t n)
{
    uint32_t k = 0;
    p[k++] = (uint8_t)kind;
    k += put_u32(p + k, seq);
    p[k++] = '.';
    k += put_u32(p + k, i);
    if (n) {
        p[k++] = '/';
        k += put_u32(p + k, n);
        p[k++] = '|';
    }
    return k;
}

/* One to ten digits at p[*k] that fit a uint32, then the byte after: 1 and *k behind that byte, else 0. after 0 = the end. */
static int get_u32(const uint8_t *p, uint32_t len, uint32_t *k, char after, uint32_t *out)
{
    uint64_t v = 0;
    uint32_t i = *k;
    for (; i < len && i - *k < 10 && p[i] >= '0' && p[i] <= '9'; i++)
        v = v * 10 + (uint64_t)(p[i] - '0');
    if (i == *k || v > UINT32_MAX || (after ? i >= len || p[i] != (uint8_t)after : i != len))
        return 0;
    *out = (uint32_t)v;
    *k = after ? i + 1 : i;
    return 1;
}

/* End of the piece that starts at off: at most room bytes on, and not inside a UTF-8 character (the loader turns the slot
 * into UTF-16 for the environment variable; half a character would come out as U+FFFD). */
static uint32_t cut(const uint8_t *b, uint32_t off, uint32_t len, uint32_t room)
{
    uint32_t end = len - off > room ? off + room : len;
    for (int k = 0; k < 3 && end < len && (b[end] & 0xC0) == 0x80; k++)
        end--;
    return end;
}

/* Puts waiting pieces of the long message into the channel, never more than MP_CH_WINDOW ahead of the acks. */
static void feed(mp_mem_ch *s)
{
    while (s->out_flight && s->out_i < s->out_n && s->out_i - s->out_acked < MP_CH_WINDOW) {
        uint32_t end = cut(s->out, s->out_off, s->out_len, s->msg_max - MP_CH_HDR_MAX);
        uint32_t h = head(s->piece, 'r', s->out_seq, s->out_i, s->out_n);
        memcpy(s->piece + h, s->out + s->out_off, end - s->out_off);
        if (s->put(s->ctx, s->piece, h + end - s->out_off) != 0) {   /* the core is not up */
            s->out_flight = 0;
            s->stalled++;
            return;
        }
        s->out_off = end;
        s->out_i++;
    }
}

/* One channel message of len bytes in s->piece. */
static void frame(mp_mem_ch *s, uint32_t len)
{
    const uint8_t *p = s->piece;
    uint32_t k = 1, seq, i, n;
    uint8_t ack[MP_CH_HDR_MAX];
    if (p[0] == 'a') {
        if (!get_u32(p, len, &k, '.', &seq) || !get_u32(p, len, &k, 0, &i))
            goto bad;
        if (s->out_flight && seq == s->out_seq && i < s->out_i && i >= s->out_acked) {   /* any other ack is a late one */
            s->out_acked = i + 1;
            s->out_progress_ms = s->now_ms;
            if (s->out_acked == s->out_n)
                s->out_flight = 0;
        }
        return;
    }
    if ((p[0] != 's' && p[0] != 'c') || !get_u32(p, len, &k, '.', &seq) || !get_u32(p, len, &k, '/', &i) ||
        !get_u32(p, len, &k, '|', &n) || i >= n)
        goto bad;
    len -= k;
    if (p[0] == 'c') {
        if (n != 1 || len > MP_CH_CONTROL_MAX)
            goto bad;
        memcpy(s->ctl, p + k, len);
        s->ctl_len = len;
        s->ctl_ready = 1;
        return;
    }
    if (i == 0) {   /* a piece 0 always starts over; an unfinished message before it is lost */
        s->bad += s->in_open;
        s->in_open = 1;
        s->in_ready = 0;
        s->in_seq = seq;
        s->in_n = n;
        s->in_next = 0;
        s->in_len = 0;
    } else if (!s->in_open || seq != s->in_seq || n != s->in_n || i != s->in_next) {
        goto bad_state;
    }
    if (len > MP_MAX_JSON_BYTES - s->in_len)
        goto bad_state;
    memcpy(s->in + s->in_len, p + k, len);
    s->in_len += len;
    s->in_next = i + 1;
    if (n > 1)
        (void)s->put(s->ctx, ack, head(ack, 'a', seq, i, 0));   /* a lost ack only makes the mod send the message again */
    if (s->in_next == n) {
        s->in_open = 0;
        s->in_ready = 1;
    }
    return;
bad_state:
    s->in_open = 0;   /* what was put together so far goes; a whole message not fetched yet stays */
bad:
    s->bad++;
}

static void mem_tick(mp_ch *c, uint64_t now_ms)
{
    mp_mem_ch *s = c->state;
    s->now_ms = now_ms;
    for (uint32_t k = 0; k < MP_CH_TAKES; k++) {
        int n = s->take(s->ctx, s->piece, s->msg_max);
        if (n == 0)
            break;
        if (n < 0 || (uint32_t)n > s->msg_max)
            s->bad++;
        else
            frame(s, (uint32_t)n);
    }
    if (s->out_fresh) {   /* sent since the last tick: its time starts now, whatever the clock said back then */
        s->out_fresh = 0;
        s->out_progress_ms = now_ms;
    }
    if (s->out_flight && now_ms - s->out_progress_ms >= MP_CH_STALL_MS) {
        s->out_flight = 0;
        s->stalled++;
    }
    feed(s);
}

static long mem_recv(mp_ch *c, int kind, const uint8_t **msg)
{
    mp_mem_ch *s = c->state;
    if (!msg || (kind != MP_CH_STATE && kind != MP_CH_CONTROL))
        return MP_E_ARG;
    uint8_t *ready = kind == MP_CH_STATE ? &s->in_ready : &s->ctl_ready;
    if (!*ready)
        return 0;
    *ready = 0;
    *msg = kind == MP_CH_STATE ? s->in : s->ctl;
    return kind == MP_CH_STATE ? (long)s->in_len : (long)s->ctl_len;
}

static int mem_send(mp_ch *c, const uint8_t *json, uint32_t len)
{
    mp_mem_ch *s = c->state;
    uint32_t room = s->msg_max - MP_CH_HDR_MAX;
    if (!json)
        return MP_E_ARG;
    if (len > MP_MAX_JSON_BYTES)
        return MP_E_LIMIT;
    if (s->out_flight)
        return MP_E_AGAIN;
    for (uint32_t i = 0; i < len; i++)   /* the core refuses these two bytes: they would split the slot */
        if (json[i] == 0 || json[i] == 0x1e)
            return MP_E_FORMAT;
    s->out_seq++;
    if (len <= room) {
        uint32_t h = head(s->piece, 'r', s->out_seq, 0, 1);
        memcpy(s->piece + h, json, len);
        return s->put(s->ctx, s->piece, h + len) == 0 ? MP_OK : MP_E_IO;
    }
    memcpy(s->out, json, len);
    s->out_len = len;
    s->out_off = s->out_i = s->out_acked = s->out_n = 0;
    for (uint32_t off = 0; off < len; s->out_n++)   /* bound: every round moves at least room - 3 bytes on */
        off = cut(s->out, off, len, room);
    s->out_flight = s->out_fresh = 1;
    feed(s);
    return s->out_flight ? MP_OK : MP_E_IO;
}

static void mem_clear(mp_ch *c)
{
    mp_mem_ch *s = c->state;
    s->out_flight = 0;
    (void)s->put(s->ctx, s->piece, head(s->piece, 'r', ++s->out_seq, 0, 1));
}

static const mp_ch_ops mem_ops = { mem_tick, mem_recv, mem_send, mem_clear };

int mp_mem_ch_init(mp_mem_ch *s, mp_ch *out, void *ctx, int (*take)(void *, uint8_t *, uint32_t),
                   int (*put)(void *, const uint8_t *, uint32_t), uint32_t msg_max)
{
    if (!s || !out || !take || !put || msg_max < MP_CH_MSG_MIN || msg_max > MP_CH_PIECE_BUF)
        return MP_E_ARG;
    memset(s, 0, sizeof *s);
    s->ctx = ctx;
    s->take = take;
    s->put = put;
    s->msg_max = msg_max;
    out->ops = &mem_ops;
    out->state = s;
    out->name = "mem";
    return MP_OK;
}
