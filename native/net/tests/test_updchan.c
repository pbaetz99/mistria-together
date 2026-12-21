/* net_main.c update_channel (U-2): the channel the net part checks for updates. The menu's wish (channel_want) wins over the
 * installation's marker (channel), except that a stable installation never follows a wish for the beta. */
#define _GNU_SOURCE
#include "../net_main.c"
#include "mp_test.h"
#include "t_os.h"

static mp_net N;   /* too big for the stack */
static char root[256], P[PLAT_PATH_MAX];

static void put(const char *name, const char *text)
{
    snprintf(P, sizeof P, "%s/%s", root, name);
    if (text)
        MP_CHECK(plat_file_write_atomic(P, text, strlen(text), 0) == MP_OK);
    else
        (void)plat_file_remove(P);
}
static int is(const char *marker, const char *want, const char *expect)
{
    put("channel", marker);
    put("channel_want", want);
    return strcmp(update_channel(&N), expect) == 0;
}

int main(void)
{
    MP_CHECK(t_tmpdir(root, sizeof root) == 0);
    MP_CHECK(mp_files_init(&N.files, root, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(is(NULL, NULL, "stable"));                        /* no marker: stable */
    MP_CHECK(is("beta 1.0.0-beta5\n", NULL, "beta"));          /* a beta installation keeps its channel */
    MP_CHECK(is("beta 1.0.0-beta5\n", "stable\n", "stable"));  /* ... and may move to stable by the menu */
    MP_CHECK(is("stable 1.0.0\n", NULL, "stable"));
    MP_CHECK(is("stable 1.0.0\n", "beta\n", "stable"));        /* a stable installation does not follow a wish for the beta */
    MP_CHECK(is("stable 1.0.0\n", "stable\n", "stable"));
    MP_CHECK(is(NULL, "beta\n", "beta"));                      /* no marker, the wish decides */
    (void)plat_fs_remove_tree(root);
    return mp_test_done("test_updchan");
}
