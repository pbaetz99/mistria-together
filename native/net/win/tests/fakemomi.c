/* Windows build only (make test-win): stands in for ModsOfMistriaInstaller-cli.exe in test_install. It is started without
 * arguments in its own folder and reads fakemomi.cfg there: "<mode>\n<game folder>\n<pause in ms>\n". It counts its starts in
 * the file "ran", writes assets.zip in place like the real one (gate A0.8: emptied first, so a kill leaves half a file) and
 * prints the lines Test-MomiLog looks for. Modes: ok, fail (stops with half a file), skip (says the mod was left out),
 * hang (never ends), failart (fails while <game>\mods\MistriaTogetherBilder exists, else ok: MOMI choking on the pictures mod). */
#include "../../plat_fs.h"
#include "../../mp_err.h"
#include "../../tests/t_os.h"
#include "inst_fix.h"

static uint8_t BUF[FXA_SIZE];

int main(void)
{
    char cfg[1024], ran[16], path[900];
    long n = plat_file_read("fakemomi.cfg", cfg, sizeof cfg - 1);
    if (n <= 0)
        return 2;
    cfg[n] = 0;
    char *game = strchr(cfg, '\n'), *pause = game ? strchr(game + 1, '\n') : NULL;
    if (!game || !pause)
        return 2;
    *game++ = 0;
    *pause++ = 0;
    unsigned ms = 0;
    for (; *pause >= '0' && *pause <= '9'; pause++)
        ms = ms * 10 + (unsigned)(*pause - '0');
    if (strcmp(cfg, "failart") == 0) {
        snprintf(path, sizeof path, "%s/mods/MistriaTogetherBilder", game);
        strcpy(cfg, plat_fs_is_dir(path) ? "fail" : "ok");
    }
    long k = plat_file_read("ran", ran, sizeof ran - 1);
    int count = k > 0 ? ran[0] - '0' : 0;
    ran[0] = (char)('0' + count + 1);
    if (plat_file_write_atomic("ran", ran, 1, 0) != MP_OK)
        return 2;
    printf("Guessed Location: %s\n", game);
    plat_fh f;
    snprintf(path, sizeof path, "%s/assets.zip", game);
    fxa_fill(BUF, FXA_HALF, 'H', 0);
    if (plat_fs_open(&f, path, PLAT_FS_RW) != MP_OK || plat_fs_truncate(&f, 0) != MP_OK || plat_fs_pwrite(&f, 0, BUF, FXA_HALF) != MP_OK)
        return 2;
    if (strcmp(cfg, "hang") == 0)
        t_usleep(120u * 1000u * 1000u);
    t_usleep(ms * 1000u);
    if (strcmp(cfg, "fail") == 0) {
        printf("compile gate: FAILED\n");
        return 1;
    }
    fxa_fill(BUF, FXA_SIZE, 'N', 1);
    if (plat_fs_pwrite(&f, 0, BUF, FXA_SIZE) != MP_OK)
        return 2;
    plat_fs_close(&f);
    printf("compile gate: OK\n");
    printf(strcmp(cfg, "skip") == 0 ? "0 mod(s) installed, 1 skipped\n" : "1 mod(s) installed\n");
    return 3;   /* the real one ends with a harmless error when its input is redirected: the exit code must not matter */
}
