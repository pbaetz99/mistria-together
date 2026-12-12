/* Steam invitations and partner choice, bit-equal in their decisions to the C# relay (plan AP10/S12a):
 * SteamInvite.cs (connect string "momi1 <host>" / "momi1 <host> <token>", strict parse, launch line), PendingTokens (one token
 * per invited friend, ten minutes until the first join, then for the rest of the host run), SteamWire.CleanName (persona names)
 * and SteamFriendFinder (whom the joiner asks). Everything here is pure: no I/O, no allocation, no global state, every loop
 * bounded by its input length or table size. Text from Steam is untrusted; fuzz/fuzz_invite.c drives every parser.
 * Never log a token. */
#ifndef MP_INVITE_H
#define MP_INVITE_H
#include "mp_limits.h"
#include <stddef.h>
#include <stdint.h>

#define MP_INVITE_VERSION      "momi1"
#define MP_INVITE_MAX_CHARS    255u     /* SteamInvite.MaxChars: longer is refused */
#define MP_INVITE_TOKEN_CHARS  32u      /* 128 random bits as lower-case hex */
#define MP_INVITE_TOKEN_RANDOM 16u
#define MP_INVITE_CONNECT_MAX  64u      /* "momi1 " + 20 digits + " " + 32 hex + NUL fits */
#define MP_INVITE_TOKEN_LIFE_MS 600000u /* PendingTokens.Life */
#define MP_INVITE_LAUNCH_MAX   4096u    /* bytes of a launch line looked at; the rest is ignored */
#define MP_INVITE_NAME_IN_MAX  1024u    /* bytes of a persona name looked at (Steam gives at most 128 chars) */
#define MP_INVITE_NAME_MAX     (4u * MP_STEAM_MAX_NAME_CHARS)   /* cleaned name in UTF-8, without NUL */
#define MP_INVITE_KEY_MAX      (8u + MP_INVITE_TOKEN_CHARS)     /* "momi-mp/" + token: RelayProtocol.KeyFor(token) */
#define MP_TOKENS_SLOTS        32u      /* SteamInviteHost.MaxFriends rows can be invited at once, with room to spare */

/* Connect string into out (MP_INVITE_CONNECT_MAX): token NULL or 32 lower-case hex characters. Length, or MP_E_ARG. */
int mp_invite_format(char *out, uint64_t host, const char *token);

/* SteamInvite.TryParse: exactly "momi1 <decimal id, not 0>" or "momi1 <id> <32 hex>". MP_OK with *host and, when there was
 * one, the token in lower case (token[32] = NUL, *has_token = 1); MP_E_FORMAT for anything else (nothing written but zeros). */
int mp_invite_parse(const char *text, size_t len, uint64_t *host, char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token);

/* SteamInvite.TryParseLaunchLine: words split at space, tab and '"'; the first word "momi1" with the two words after it,
 * else with the one after it. Same results as mp_invite_parse. */
int mp_invite_parse_launch(const char *line, size_t len, uint64_t *host, char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token);

/* RelayProtocol.KeyFor(token): "momi-mp/" + token into out (MP_INVITE_KEY_MAX + 1). Length. */
size_t mp_invite_key_for(char *out, const char token[MP_INVITE_TOKEN_CHARS + 1]);

/* SteamWire.CleanName on UTF-8 from Steam: decoded like .NET's UTF-8 decoder (each maximal invalid subpart becomes U+FFFD),
 * UTF-16 code units of category Control, Format, LineSeparator and ParagraphSeparator dropped (one by one, as C# does: a
 * supplementary character is two surrogates and always kept), cut at MP_STEAM_MAX_NAME_CHARS units without splitting a pair.
 * Writes UTF-8 and a NUL into out (cap >= MP_INVITE_NAME_MAX + 1); returns the length. NULL or len 0 gives "". */
size_t mp_invite_clean_name(const uint8_t *in, size_t len, char *out, size_t cap);

/* --- SteamFriendFinder: a friend as Steam lists it. app 0 = not in a game. */
typedef struct mp_steam_friend {
    uint64_t id;
    uint32_t app;
    uint8_t  online, reserved[3];
} mp_steam_friend;

/* May the joiner ask this friend at all: the explicit partner alone when set, else everyone in the game app. */
static inline int mp_invite_candidate(const mp_steam_friend *f, uint32_t app, uint64_t partner)
{
    return partner ? f->id == partner : f->app == app;
}

/* Index of the next friend to ask: candidates in list order without those in skip, the preferred (remembered) one first.
 * -1 when none is left. */
int mp_invite_pick(const mp_steam_friend *f, unsigned n, uint32_t app, uint64_t partner, uint64_t preferred,
                   const uint64_t *skip, unsigned nskip);

/* --- PendingTokens: the host's invitation tokens, bound to one friend each. friend_id 0 marks a free slot. */
typedef struct mp_tokens {
    struct { uint64_t friend_id, expires; char tok[MP_INVITE_TOKEN_CHARS + 1]; } e[MP_TOKENS_SLOTS];
} mp_tokens;

void mp_tokens_clear(mp_tokens *t);                       /* every token void (and wiped) */
/* A new token for the friend from 16 random bytes; an earlier one of theirs is void. A full table gives up the slot that
 * expires first. Writes the token into out (33 bytes). MP_OK or MP_E_ARG (friend 0). */
int  mp_tokens_issue(mp_tokens *t, uint64_t friend_id, const uint8_t rnd[MP_INVITE_TOKEN_RANDOM], uint64_t now,
                     char out[MP_INVITE_TOKEN_CHARS + 1]);
/* The friend's token while valid, else NULL (an expired one is dropped). The pointer lives until the next call. */
const char *mp_tokens_for(mp_tokens *t, uint64_t friend_id, uint64_t now);
/* The friend got in with this token: it outlives the ten minutes until clear, revoke or a new invitation. */
void mp_tokens_admit(mp_tokens *t, uint64_t friend_id, const char *tok);
void mp_tokens_revoke(mp_tokens *t, uint64_t friend_id);

#endif
