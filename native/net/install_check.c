/* install.h, the two checks that hold no state: the export check of a new loader (PE32+ read by hand, every place checked
 * against the size of the file) and the reading of MOMI's output. Split from install_win.c; nothing here is Windows only. */
#define _GNU_SOURCE   /* strnlen */
#include "install.h"
#include "mp_err.h"
#include <stdio.h>
#include <string.h>

/* ---------- export check: what the game imports from the loader must be in the new loader (plan 5.4, 4) ---------- */

#define PE_SECTIONS 96u
#define PE_MAX_EXPORTS 65536u
#define PE_MAX_IMPORT_DLLS 512u
#define PE_MAX_IMPORTS 8192u

typedef struct pe_sec { uint32_t va, raw, rawsize; } pe_sec;
typedef struct pe {
    const uint8_t *mem;       /* the image in memory, or */
    const plat_fh *f;         /* the file it is read from */
    uint64_t size;
    uint32_t nsec, imp_rva, exp_rva;
    pe_sec sec[PE_SECTIONS];
} pe;

static uint32_t le16(const uint8_t *b) { return (uint32_t)b[0] | ((uint32_t)b[1] << 8); }
static uint32_t le32(const uint8_t *b) { return le16(b) | (le16(b + 2) << 16); }

static int pe_get(const pe *p, uint64_t off, void *buf, size_t len)
{
    if (off > p->size || len > p->size - off)
        return MP_E_FORMAT;
    if (!p->mem)
        return plat_fs_pread(p->f, off, buf, len);
    memcpy(buf, p->mem + off, len);
    return MP_OK;
}

/* headers of a PE32+ file: the section table and where the export and import directories lie */
static int pe_open(pe *p)
{
    uint8_t h[24 + 240], s[40];
    if (pe_get(p, 0, h, 64) != MP_OK || h[0] != 'M' || h[1] != 'Z')
        return MP_E_FORMAT;
    uint64_t e = le32(h + 0x3c);
    if (pe_get(p, e, h, sizeof h) != MP_OK || memcmp(h, "PE\0\0", 4) != 0)
        return MP_E_FORMAT;
    uint32_t opt = le16(h + 20);
    p->nsec = le16(h + 6);
    if (le16(h + 24) != 0x20b || opt < 240 || p->nsec == 0 || p->nsec > PE_SECTIONS || le32(h + 24 + 108) < 2)   /* PE32+, export and import entries there */
        return MP_E_FORMAT;
    p->exp_rva = le32(h + 24 + 112);
    p->imp_rva = le32(h + 24 + 120);
    for (uint32_t i = 0; i < p->nsec; i++) {
        if (pe_get(p, e + 24 + opt + (uint64_t)i * 40, s, sizeof s) != MP_OK)
            return MP_E_FORMAT;
        p->sec[i] = (pe_sec){ le32(s + 12), le32(s + 20), le32(s + 16) };
    }
    return MP_OK;
}

/* up to len bytes at rva, as far as the raw data of its section goes: the count read (at least min), or MP_E_FORMAT */
static int pe_read(const pe *p, uint64_t rva, void *buf, uint32_t len, uint32_t min)
{
    for (uint32_t i = 0; i < p->nsec; i++) {
        const pe_sec *s = &p->sec[i];
        if (rva < s->va || rva - s->va >= s->rawsize)
            continue;
        uint32_t in_sec = (uint32_t)(rva - s->va), have = s->rawsize - in_sec;
        if (have > len)
            have = len;
        return have >= min && pe_get(p, (uint64_t)s->raw + in_sec, buf, have) == MP_OK ? (int)have : MP_E_FORMAT;
    }
    return MP_E_FORMAT;
}

static int pe_name(const pe *p, uint64_t rva, char out[MP_INSTALL_NAME_MAX])
{
    int n = pe_read(p, rva, out, MP_INSTALL_NAME_MAX, 1);
    return n > 0 && strnlen(out, (size_t)n) < (size_t)n ? MP_OK : MP_E_FORMAT;
}

/* the name table of a PE is sorted (the linker's duty); one that is not only makes this say "missing", which keeps the old loader */
static int has_export(const pe *d, const char *name)
{
    uint8_t dir[40], r[4];
    char got[MP_INSTALL_NAME_MAX];
    if (!d->exp_rva || pe_read(d, d->exp_rva, dir, sizeof dir, sizeof dir) < 0)
        return 0;
    uint32_t lo = 0, hi = le32(dir + 24), names = le32(dir + 32);
    if (hi > PE_MAX_EXPORTS)
        return 0;
    while (lo < hi) {
        uint32_t mid = lo + (hi - lo) / 2;
        if (pe_read(d, (uint64_t)names + (uint64_t)mid * 4, r, 4, 4) < 0 || pe_name(d, le32(r), got) != MP_OK)
            return 0;
        int c = strcmp(name, got);
        if (c == 0)
            return 1;
        if (c < 0)
            hi = mid;
        else
            lo = mid + 1;
    }
    return 0;
}

static int is_loader_name(const char *s)
{
    static const char want[] = MP_INSTALL_LOADER;
    size_t i = 0;
    for (; want[i]; i++)
        if ((s[i] >= 'A' && s[i] <= 'Z' ? s[i] + 32 : s[i]) != want[i])
            return 0;
    return s[i] == 0;
}

static int imports_met(const pe *g, const pe *d, char *missing, size_t cap)
{
    int found = 0;
    for (uint32_t i = 0; i < PE_MAX_IMPORT_DLLS; i++) {
        uint8_t desc[20], t[8];
        char name[MP_INSTALL_NAME_MAX];
        if (pe_read(g, (uint64_t)g->imp_rva + (uint64_t)i * 20, desc, sizeof desc, sizeof desc) < 0)
            return 0;
        uint32_t ilt = le32(desc), dll = le32(desc + 12), iat = le32(desc + 16), k = 0;
        if (!dll && !iat)
            return found;   /* end of the table */
        if (pe_name(g, dll, name) != MP_OK)
            return 0;
        if (!is_loader_name(name))
            continue;
        for (; k < PE_MAX_IMPORTS; k++) {
            if (pe_read(g, (uint64_t)(ilt ? ilt : iat) + (uint64_t)k * 8, t, 8, 8) < 0)
                return 0;
            if (!le32(t) && !le32(t + 4))
                break;
            if (le32(t + 4) || pe_name(g, (uint64_t)le32(t) + 2, name) != MP_OK)   /* by ordinal, or no name: cannot be checked */
                return 0;
            if (!has_export(d, name)) {
                if (missing && cap)
                    snprintf(missing, cap, "%s", name);
                return 0;
            }
        }
        if (k == 0 || k == PE_MAX_IMPORTS)
            return 0;
        found = 1;
    }
    return 0;
}

int mp_install_exports_ok(const char *exe_path, const uint8_t *dll, size_t n, char *missing, size_t cap)
{
    pe d, g;
    plat_fh f;
    int ok = 0;
    if (missing && cap)
        missing[0] = 0;
    memset(&d, 0, sizeof d);
    memset(&g, 0, sizeof g);
    d.mem = dll;
    d.size = n;
    if (!exe_path || !dll || pe_open(&d) != MP_OK || plat_fs_open(&f, exe_path, PLAT_FS_READ) != MP_OK)
        return 0;
    g.f = &f;
    if (plat_fs_size(&f, &g.size) == MP_OK && pe_open(&g) == MP_OK && g.imp_rva)
        ok = imports_met(&g, &d, missing, cap);
    plat_fs_close(&f);
    return ok;
}

/* ---------- MOMI's output, judged like Test-MomiLog (tools/windows/Common.ps1) ---------- */

static const char *find(const char *h, size_t n, const char *needle)
{
    size_t k = strlen(needle);
    for (size_t i = 0; i + k <= n; i++)
        if (memcmp(h + i, needle, k) == 0)
            return h + i;
    return NULL;
}

static size_t dir_len(const char *s, size_t n)   /* without closing blanks and separators */
{
    while (n > 0 && (s[n - 1] == ' ' || s[n - 1] == '\t' || s[n - 1] == '\\' || s[n - 1] == '/'))
        n--;
    return n;
}

/* shortcut: a folder name with a character outside ASCII is not compared (MOMI prints in the console code page, the game folder
 * is UTF-8 here); compare decoded text once the VM shows what the Windows MOMI prints. */
static int same_dir(const char *a, size_t an, const char *b)
{
    size_t bn = dir_len(b, strlen(b));
    an = dir_len(a, an);
    for (size_t i = 0; i < an; i++)
        if ((unsigned char)a[i] >= 0x80)
            return 1;
    if (an != bn)
        return 0;
    for (size_t i = 0; i < an; i++) {
        char x = a[i] == '/' ? '\\' : a[i], y = b[i] == '/' ? '\\' : b[i];
        if ((unsigned char)y >= 0x80)
            return 1;
        if ((x >= 'A' && x <= 'Z' ? x + 32 : x) != (y >= 'A' && y <= 'Z' ? y + 32 : y))
            return 0;
    }
    return 1;
}

const char *mp_install_momi_log_problem(const char *text, size_t n, const char *game_dir)
{
    static const char installed[] = " mod(s) installed", skipped[] = " skipped";
    const char *end = text + n, *p = find(text, n, "Guessed Location:");
    if (p) {   /* MOMI picks the game folder itself: it has to be this one */
        const char *e;
        for (p += 17; p < end && (*p == ' ' || *p == '\t'); p++)
            ;
        for (e = p; e < end && *e != '\n' && *e != '\r'; e++)
            ;
        if (!same_dir(p, (size_t)(e - p), game_dir))
            return "MOMI chose another game folder";
    }
    if (!find(text, n, "compile gate: OK"))
        return "MOMI reports no successful check run (compile gate)";
    /* MOMI leaves out a mod that does not compile and still says "compile gate: OK", then "0 mod(s) installed, 1 skipped" */
    if (!(p = find(text, n, installed)))
        return "MOMI reports no installed mods";
    int any = 0, left_out = 0;
    for (const char *d = p; d > text && d[-1] >= '0' && d[-1] <= '9'; d--)
        any |= d[-1] != '0';
    const char *q = p + sizeof installed - 1;
    if (end - q > 2 && q[0] == ',' && q[1] == ' ') {
        for (q += 2; q < end && *q >= '0' && *q <= '9'; q++)
            left_out |= *q != '0';
        if (left_out && (size_t)(end - q) >= sizeof skipped - 1 && memcmp(q, skipped, sizeof skipped - 1) == 0)
            return "MOMI left the mod out (it does not fit this game version)";
    }
    return any ? NULL : "MOMI reports no installed mods";
}

