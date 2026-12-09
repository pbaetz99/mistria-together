/* plat.h, the child process part (S20): the install step starts MOMI. A file of its own, because it is not part of mpnet.dll
 * until S17 hooks the install step in: the product imports no CreateProcessW before gate A0.5 has said what Defender makes of a
 * game that starts a child (Makefile WINSTALL, win/allowed-imports.txt "install"). Never run on a real Windows yet. */
#include "plat.h"
#include "mp_err.h"
#include "win/winapi.h"
#include <string.h>

#define WPATH_MAX 260   /* as plat_win.c: no \\?\ prefix */
#define CMD_MAX 1024    /* UTF-16 units of the command line: the quoted exe path and the arguments */

static int to_wide(const char *s, WCHAR *w) { return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, WPATH_MAX) > 0 ? MP_OK : MP_E_LIMIT; }

static HANDLE open_inheritable(const WCHAR *path, DWORD access, DWORD share, DWORD disp)
{
    SECURITY_ATTRIBUTES sa = { sizeof sa, NULL, 1 };
    return CreateFileW(path, access, share, &sa, disp, FILE_ATTRIBUTE_NORMAL, NULL);
}

int plat_process_start(plat_proc *p, const char *exe, const char *args, const char *cwd, const char *log_path)
{
    WCHAR wexe[WPATH_MAX], wcwd[WPATH_MAX], wlog[WPATH_MAX], cmd[CMD_MAX];
    union { void *align; unsigned char b[128]; } list;   /* one attribute needs 48 bytes; more than 128 fails below, nothing is cut */
    if (!p)
        return MP_E_ARG;
    p->h = 0;
    if (!exe || !cwd || !log_path)
        return MP_E_ARG;
    if (to_wide(exe, wexe) != MP_OK || to_wide(cwd, wcwd) != MP_OK || to_wide(log_path, wlog) != MP_OK)
        return MP_E_LIMIT;
    size_t n = 0;
    cmd[n++] = '"';   /* quoted: a path with blanks is one argument, and no other program can be meant */
    for (size_t i = 0; wexe[i]; i++) {
        if (wexe[i] == '/')
            wexe[i] = '\\';
        cmd[n++] = wexe[i];
    }
    cmd[n++] = '"';
    cmd[n] = 0;
    if (args && *args) {
        cmd[n++] = ' ';
        if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, args, -1, cmd + n, (int)(CMD_MAX - n)) <= 0)
            return MP_E_LIMIT;
    }
    for (WCHAR *c = wcwd; *c; c++)
        if (*c == '/')
            *c = '\\';
    DWORD a = GetFileAttributesW(wexe);
    if (a == INVALID_FILE_ATTRIBUTES || (a & FILE_ATTRIBUTE_DIRECTORY))
        return MP_E_AGAIN;
    HANDLE in = open_inheritable(u"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, OPEN_EXISTING);
    /* no delete sharing: as long as the child (or this process) holds the log, nobody can remove or rename it (plat.h) */
    HANDLE out = open_inheritable(wlog, GENERIC_WRITE, FILE_SHARE_READ, CREATE_ALWAYS);
    int rc = MP_E_IO;
    if (in != INVALID_HANDLE_VALUE && out != INVALID_HANDLE_VALUE) {
        HANDLE both[2] = { in, out };
        size_t size = sizeof list;
        STARTUPINFOEXW six;
        PROCESS_INFORMATION pi;
        memset(&six, 0, sizeof six);
        six.si.cb = sizeof six;
        six.si.flags = STARTF_USESTDHANDLES;
        six.si.std_in = in;
        six.si.std_out = six.si.std_err = out;
        six.attrs = &list;
        /* the handle list: without it the child would get every inheritable handle of the game, not only these two */
        if (InitializeProcThreadAttributeList(&list, 1, 0, &size)) {
            if (UpdateProcThreadAttribute(&list, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, both, sizeof both, NULL, NULL)
                && CreateProcessW(wexe, cmd, NULL, NULL, 1, CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT, NULL, wcwd, &six.si, &pi)) {
                CloseHandle(pi.thread);
                p->h = (intptr_t)pi.process;
                rc = MP_OK;
            }
            DeleteProcThreadAttributeList(&list);
        }
    }
    if (in != INVALID_HANDLE_VALUE)
        CloseHandle(in);
    if (out != INVALID_HANDLE_VALUE)
        CloseHandle(out);
    return rc;
}

int plat_process_poll(plat_proc *p, uint32_t *code)
{
    DWORD c = 0;
    if (!p || !p->h)
        return MP_E_ARG;
    if (!GetExitCodeProcess((HANDLE)p->h, &c))
        return MP_E_IO;
    if (c == STILL_ACTIVE)   /* shortcut: a child that ends with exit code 259 looks alive until the caller's time limit; upgrade to a wait on the handle if one does */
        return 0;
    CloseHandle((HANDLE)p->h);
    p->h = 0;
    if (code)
        *code = c;
    return 1;
}

void plat_process_kill(plat_proc *p)
{
    if (p && p->h)
        TerminateProcess((HANDLE)p->h, 1);
}
