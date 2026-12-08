/* Windows build only (make test-win): the DLL loads. The loader resolves the three imports, runs DllMain (the /GS cookie) and
 * accepts the load configuration, then the DLL unloads again. mpnet.dll sits one folder above this program. */
#include "../winapi.h"
#include "../../tests/mp_test.h"

static int to_utf16_dir(WCHAR *w, int cap)   /* the folder of this program, with a trailing backslash */
{
    DWORD n = GetModuleFileNameW(NULL, w, (DWORD)cap);
    while (n > 0 && w[n - 1] != '\\' && w[n - 1] != '/')
        n--;
    return (int)n;
}

int main(void)
{
    WCHAR path[520];
    int n = to_utf16_dir(path, 400);
    MP_CHECK(n > 0);
    static const WCHAR rel[] = u"..\\mpnet.dll";
    for (size_t i = 0; i < sizeof rel / sizeof *rel; i++)
        path[n + (int)i] = rel[i];
    HANDLE dll = LoadLibraryW(path);
    MP_CHECK(dll != NULL);
    if (!dll)
        fprintf(stderr, "LoadLibrary failed, error %lu\n", (unsigned long)GetLastError());
    else
        MP_CHECK(FreeLibrary(dll));
    return mp_test_done("loadtest");
}
