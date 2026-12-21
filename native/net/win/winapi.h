/* Hand-written Win32 and Winsock declarations for the freestanding Windows build (no windows.h, no CRT; same style as
 * ../../shim-windows/steam_api64_proxy.c). Only what plat_win.c, plat_fs_win.c, rt_win.c and the tests call. Imports come from
 * KERNEL32, WS2_32, bcrypt and WINHTTP only (allowed-imports.txt); the Makefile makes the import libraries from allowed-imports.txt.
 * The numbers pinned by _Static_assert below are checked against the real headers by check_winapi.c (make check-winapi). */
#ifndef MP_WINAPI_H
#define MP_WINAPI_H
#include <stddef.h>
#include <stdint.h>

#define WINAPI __stdcall
#define IMP __declspec(dllimport)

typedef void *HANDLE;
typedef int BOOL;
typedef unsigned long DWORD;                /* 32 bit on Windows (LLP64) */
typedef unsigned short WCHAR;               /* UTF-16 code unit; u"" literals need no CRT */
typedef uintptr_t SOCKET;

#define INVALID_HANDLE_VALUE ((HANDLE)(intptr_t)-1)
#define INVALID_SOCKET (~(SOCKET)0)
#define SOCKET_ERROR (-1)
#define INFINITE 0xFFFFFFFFul

/* ---------- kernel32 ---------- */
typedef struct { DWORD lo, hi; } FILETIME;
typedef struct { unsigned short year, month, dow, day, hour, minute, second, ms; } SYSTEMTIME;
typedef struct {
    DWORD attrs; FILETIME created, accessed, written;
    DWORD volume_serial, size_hi, size_lo, links, index_hi, index_lo;
} BY_HANDLE_FILE_INFORMATION;
typedef struct {
    DWORD attrs; FILETIME created, accessed, written;
    DWORD size_hi, size_lo, reserved0, reserved1;
    WCHAR name[260], alt_name[14];
} WIN32_FIND_DATAW;
typedef struct { DWORD flags; HANDLE root; DWORD name_len; WCHAR name[1]; } FILE_RENAME_INFO;   /* name_len in bytes, no NUL */
typedef struct { uintptr_t internal, internal_high; DWORD offset, offset_hi; HANDLE event; } OVERLAPPED;   /* ReadFile/WriteFile at an offset */
typedef struct { void *p; } SRWLOCK, CONDITION_VARIABLE;
/* CreateProcessW (plat_process_start, S20) */
typedef struct { DWORD len; void *descriptor; BOOL inherit; } SECURITY_ATTRIBUTES;
typedef struct {
    DWORD cb; WCHAR *reserved, *desktop, *title; DWORD x, y, x_size, y_size, x_chars, y_chars, fill, flags;
    unsigned short show, cb_reserved2; unsigned char *reserved2; HANDLE std_in, std_out, std_err;
} STARTUPINFOW;
typedef struct { STARTUPINFOW si; void *attrs; } STARTUPINFOEXW;
typedef struct { HANDLE process, thread; DWORD pid, tid; } PROCESS_INFORMATION;
typedef DWORD(WINAPI *LPTHREAD_START_ROUTINE)(void *);

_Static_assert(sizeof(DWORD) == 4 && sizeof(BOOL) == 4 && sizeof(WCHAR) == 2 && sizeof(void *) == 8, "LLP64");
_Static_assert(sizeof(FILETIME) == 8 && sizeof(SYSTEMTIME) == 16, "time structs");
_Static_assert(sizeof(BY_HANDLE_FILE_INFORMATION) == 52 && offsetof(BY_HANDLE_FILE_INFORMATION, written) == 20
               && offsetof(BY_HANDLE_FILE_INFORMATION, index_hi) == 44, "BY_HANDLE_FILE_INFORMATION");
_Static_assert(sizeof(WIN32_FIND_DATAW) == 592 && offsetof(WIN32_FIND_DATAW, name) == 44, "WIN32_FIND_DATAW");
_Static_assert(sizeof(FILE_RENAME_INFO) == 24 && offsetof(FILE_RENAME_INFO, name) == 20, "FILE_RENAME_INFO");
_Static_assert(sizeof(OVERLAPPED) == 32 && offsetof(OVERLAPPED, offset) == 16 && offsetof(OVERLAPPED, event) == 24, "OVERLAPPED");
_Static_assert(sizeof(SRWLOCK) == 8 && sizeof(CONDITION_VARIABLE) == 8, "SRWLOCK, CONDITION_VARIABLE");
_Static_assert(sizeof(SECURITY_ATTRIBUTES) == 24 && offsetof(SECURITY_ATTRIBUTES, inherit) == 16, "SECURITY_ATTRIBUTES");
_Static_assert(sizeof(STARTUPINFOW) == 104 && offsetof(STARTUPINFOW, flags) == 60 && offsetof(STARTUPINFOW, std_in) == 80
               && sizeof(STARTUPINFOEXW) == 112 && offsetof(STARTUPINFOEXW, attrs) == 104, "STARTUPINFOEXW");
_Static_assert(sizeof(PROCESS_INFORMATION) == 24 && offsetof(PROCESS_INFORMATION, pid) == 16, "PROCESS_INFORMATION");

#define GENERIC_READ 0x80000000ul
#define GENERIC_WRITE 0x40000000ul
#define FILE_APPEND_DATA 0x00000004ul
#define FILE_READ_ATTRIBUTES 0x00000080ul
#define FILE_SHARE_ALL 0x7ul                          /* READ | WRITE | DELETE */
#define FILE_SHARE_READ 0x1ul
#define FILE_SHARE_WRITE 0x2ul
#define CREATE_NEW 1ul
#define CREATE_ALWAYS 2ul
#define OPEN_EXISTING 3ul
#define OPEN_ALWAYS 4ul
#define FILE_ATTRIBUTE_NORMAL 0x80ul
#define FILE_ATTRIBUTE_DIRECTORY 0x10ul
#define FILE_ATTRIBUTE_REPARSE_POINT 0x400ul          /* a symbolic link or a junction */
#define FILE_FLAG_BACKUP_SEMANTICS 0x02000000ul       /* lets CreateFileW open a folder (stamp) */
#define FILE_FLAG_OPEN_REPARSE_POINT 0x00200000ul     /* open the link itself, do not follow it */
#define DELETE 0x00010000ul
#define FileEndOfFileInfo 6                           /* FILE_INFO_BY_HANDLE_CLASS: the info is an int64 */
#define FileRenameInfoEx 22                           /* FILE_INFO_BY_HANDLE_CLASS */
#define FILE_RENAME_FLAG_REPLACE_IF_EXISTS 0x1ul      /* not in Wine's headers: values of the SDK's winbase.h, see check_winapi.sh */
#define FILE_RENAME_FLAG_POSIX_SEMANTICS 0x2ul
#define MOVEFILE_REPLACE_EXISTING 0x1ul
#define MOVEFILE_WRITE_THROUGH 0x8ul
#define MB_ERR_INVALID_CHARS 0x8ul
#define WC_ERR_INVALID_CHARS 0x80ul
#define CP_UTF8 65001u
#define LCMAP_UPPERCASE 0x00000200ul
#define INVALID_FILE_ATTRIBUTES 0xFFFFFFFFul
#define ERROR_FILE_NOT_FOUND 2ul
#define ERROR_PATH_NOT_FOUND 3ul
#define ERROR_ACCESS_DENIED 5ul
#define ERROR_HANDLE_EOF 38ul
#define ERROR_FILE_EXISTS 80ul
#define ERROR_ALREADY_EXISTS 183ul
#define ERROR_DIRECTORY 267ul
#define ERROR_SHARING_VIOLATION 32ul
#define ERROR_NO_MORE_FILES 18ul
#define ERROR_INSUFFICIENT_BUFFER 122ul
#define ERROR_TIMEOUT 1460ul
#define DLL_PROCESS_ATTACH 1
#define CREATE_NO_WINDOW 0x08000000ul
#define EXTENDED_STARTUPINFO_PRESENT 0x00080000ul
#define STARTF_USESTDHANDLES 0x100ul
#define PROC_THREAD_ATTRIBUTE_HANDLE_LIST 0x00020002ul   /* the child inherits the listed handles and no others */
#define STILL_ACTIVE 259ul

#define HEAP_ZERO_MEMORY 0x00000008ul
#define WAIT_OBJECT_0 0x00000000ul
#define WAIT_ABANDONED 0x00000080ul
#define WAIT_TIMEOUT 0x00000102ul
IMP HANDLE WINAPI CreateMutexW(void *attrs, BOOL initial_owner, const WCHAR *name);
IMP DWORD WINAPI WaitForSingleObject(HANDLE h, DWORD ms);
IMP BOOL WINAPI ReleaseMutex(HANDLE h);
IMP HANDLE WINAPI CreateThread(void *attrs, size_t stack, LPTHREAD_START_ROUTINE fn, void *arg, DWORD flags, DWORD *id);
IMP BOOL WINAPI CloseHandle(HANDLE);
IMP HANDLE WINAPI GetProcessHeap(void);
IMP void *WINAPI HeapAlloc(HANDLE heap, DWORD flags, size_t bytes);
IMP BOOL WINAPI HeapFree(HANDLE heap, DWORD flags, void *mem);
IMP void WINAPI InitializeSRWLock(SRWLOCK *);
IMP void WINAPI AcquireSRWLockExclusive(SRWLOCK *);
IMP void WINAPI ReleaseSRWLockExclusive(SRWLOCK *);
IMP unsigned char WINAPI TryAcquireSRWLockExclusive(SRWLOCK *);   /* BOOLEAN: one byte */
IMP void WINAPI InitializeConditionVariable(CONDITION_VARIABLE *);
IMP void WINAPI WakeConditionVariable(CONDITION_VARIABLE *);
IMP void WINAPI WakeAllConditionVariable(CONDITION_VARIABLE *);
IMP BOOL WINAPI SleepConditionVariableSRW(CONDITION_VARIABLE *, SRWLOCK *, DWORD ms, DWORD flags);
IMP void WINAPI Sleep(DWORD ms);
IMP DWORD WINAPI GetLastError(void);
IMP BOOL WINAPI QueryPerformanceCounter(int64_t *);
IMP BOOL WINAPI QueryPerformanceFrequency(int64_t *);
IMP void WINAPI GetSystemTimeAsFileTime(FILETIME *);
IMP BOOL WINAPI FileTimeToSystemTime(const FILETIME *, SYSTEMTIME *);
IMP BOOL WINAPI SystemTimeToTzSpecificLocalTime(const void *tz, const SYSTEMTIME *utc, SYSTEMTIME *local);
IMP DWORD WINAPI GetCurrentProcessId(void);
IMP DWORD WINAPI GetCurrentThreadId(void);
IMP int WINAPI MultiByteToWideChar(unsigned cp, DWORD flags, const char *s, int n, WCHAR *w, int wn);
IMP HANDLE WINAPI CreateFileW(const WCHAR *path, DWORD access, DWORD share, void *sec, DWORD disp, DWORD attrs, HANDLE tmpl);
IMP BOOL WINAPI ReadFile(HANDLE, void *buf, DWORD n, DWORD *got, OVERLAPPED *ov);
IMP BOOL WINAPI WriteFile(HANDLE, const void *buf, DWORD n, DWORD *put, OVERLAPPED *ov);
IMP BOOL WINAPI FlushFileBuffers(HANDLE);
IMP BOOL WINAPI GetFileInformationByHandle(HANDLE, BY_HANDLE_FILE_INFORMATION *);
IMP BOOL WINAPI SetFileInformationByHandle(HANDLE, int cls, void *info, DWORD size);
IMP BOOL WINAPI MoveFileExW(const WCHAR *from, const WCHAR *to, DWORD flags);
IMP BOOL WINAPI DeleteFileW(const WCHAR *);
IMP HANDLE WINAPI FindFirstFileW(const WCHAR *pattern, WIN32_FIND_DATAW *);
IMP BOOL WINAPI FindNextFileW(HANDLE, WIN32_FIND_DATAW *);
IMP BOOL WINAPI FindClose(HANDLE);
IMP BOOL WINAPI CreateDirectoryW(const WCHAR *, void *);
IMP BOOL WINAPI RemoveDirectoryW(const WCHAR *);
IMP DWORD WINAPI GetFileAttributesW(const WCHAR *);
IMP int WINAPI WideCharToMultiByte(unsigned cp, DWORD flags, const WCHAR *w, int wn, char *s, int n, const char *def, int *used);
/* the relay's lock name (ToUpperInvariant): locale L"" is LOCALE_NAME_INVARIANT; version is an NLSVERSIONINFO pointer, unused */
IMP int WINAPI LCMapStringEx(const WCHAR *locale, DWORD flags, const WCHAR *src, int n, WCHAR *dst, int dn, void *version, void *reserved, intptr_t param);
IMP BOOL WINAPI GetDiskFreeSpaceExW(const WCHAR *dir, uint64_t *avail, uint64_t *total, uint64_t *total_free);
IMP BOOL WINAPI CreateProcessW(const WCHAR *app, WCHAR *cmd, SECURITY_ATTRIBUTES *psa, SECURITY_ATTRIBUTES *tsa, BOOL inherit, DWORD flags,
                               void *env, const WCHAR *cwd, STARTUPINFOW *si, PROCESS_INFORMATION *pi);
IMP BOOL WINAPI InitializeProcThreadAttributeList(void *list, DWORD count, DWORD flags, size_t *size);
IMP BOOL WINAPI UpdateProcThreadAttribute(void *list, DWORD flags, uintptr_t attr, void *value, size_t size, void *prev, size_t *ret);
IMP void WINAPI DeleteProcThreadAttributeList(void *list);
IMP BOOL WINAPI GetExitCodeProcess(HANDLE, DWORD *code);
IMP BOOL WINAPI TerminateProcess(HANDLE, unsigned code);
IMP WCHAR *WINAPI GetCommandLineW(void);                    /* plat_cmdline: Steam's invitation on a cold start */
IMP DWORD WINAPI GetTempPathW(DWORD n, WCHAR *);           /* tests only */
IMP unsigned char WINAPI CreateSymbolicLinkW(const WCHAR *link, const WCHAR *target, DWORD flags);   /* tests only; BOOLEAN: one byte */
IMP HANDLE WINAPI GetStdHandle(DWORD);                     /* tests only */
IMP __attribute__((noreturn)) void WINAPI ExitProcess(DWORD);   /* tests only */
IMP HANDLE WINAPI LoadLibraryW(const WCHAR *);              /* tests only (loadtest.c) */
IMP BOOL WINAPI FreeLibrary(HANDLE);                        /* tests only */
IMP DWORD WINAPI GetModuleFileNameW(HANDLE, WCHAR *, DWORD);   /* the install helper (its rundll32, AP-56) and tests */

/* ---------- bcrypt ---------- */
#define BCRYPT_USE_SYSTEM_PREFERRED_RNG 0x2ul
IMP long WINAPI BCryptGenRandom(void *alg, unsigned char *buf, DWORD n, DWORD flags);   /* NTSTATUS: 0 is success */

/* ---------- ws2_32 ---------- */
#define AF_INET 2
#define AF_INET6 23
#define SOCK_DGRAM 2
#define IPPROTO_IP 0
#define IPPROTO_UDP 17
#define IPPROTO_IPV6 41
#define SOL_SOCKET 0xffff
#define SO_SNDBUF 0x1001
#define SO_RCVBUF 0x1002
#define IP_TTL 4
#define IP_DONTFRAGMENT 14
#define IPV6_V6ONLY 27
#define FIONBIO ((long)0x8004667E)
#define SIO_UDP_CONNRESET ((DWORD)0x9800000C)
#define POLLERR 0x1
#define POLLHUP 0x2
#define POLLNVAL 0x4
#define POLLRDNORM 0x100
#define WSAEINTR 10004
#define WSAEWOULDBLOCK 10035
#define WSAEMSGSIZE 10040
#define WSAENOBUFS 10055
#define WSAECONNRESET 10054
#define WSAECONNREFUSED 10061

typedef struct { uint16_t family, port; uint8_t addr[4]; uint8_t zero[8]; } sockaddr_in_w;
typedef struct { uint16_t family, port; uint32_t flow; uint8_t addr[16]; uint32_t scope; } sockaddr_in6_w;
typedef struct { uint16_t family; uint8_t pad[6]; uint64_t align; uint8_t rest[112]; } sockaddr_storage_w;
typedef struct { SOCKET fd; short events, revents; } WSAPOLLFD;
typedef struct { unsigned char b[512]; } WSADATA_W;   /* 408 bytes on x64; only the return value matters */

_Static_assert(sizeof(sockaddr_in_w) == 16 && sizeof(sockaddr_in6_w) == 28 && sizeof(sockaddr_storage_w) == 128, "sockaddr");
_Static_assert(offsetof(sockaddr_in6_w, addr) == 8 && offsetof(sockaddr_in6_w, scope) == 24, "sockaddr_in6");
_Static_assert(sizeof(WSAPOLLFD) == 16 && offsetof(WSAPOLLFD, events) == 8, "WSAPOLLFD");

IMP int WINAPI WSAStartup(unsigned short version, WSADATA_W *);
IMP int WINAPI WSAGetLastError(void);
IMP SOCKET WINAPI socket(int af, int type, int proto);
IMP int WINAPI closesocket(SOCKET);
IMP int WINAPI bind(SOCKET, const void *addr, int len);
IMP int WINAPI getsockname(SOCKET, void *addr, int *len);
IMP int WINAPI setsockopt(SOCKET, int level, int opt, const char *val, int len);
IMP int WINAPI ioctlsocket(SOCKET, long cmd, unsigned long *arg);
IMP int WINAPI WSAIoctl(SOCKET, DWORD code, void *in, DWORD inlen, void *out, DWORD outlen, DWORD *ret, void *ov, void *cr);
IMP int WINAPI sendto(SOCKET, const char *buf, int len, int flags, const void *to, int tolen);
IMP int WINAPI recvfrom(SOCKET, char *buf, int len, int flags, void *from, int *fromlen);
IMP int WINAPI WSAPoll(WSAPOLLFD *, unsigned long n, int timeout_ms);

/* ---------- winhttp (https_win.c: the update download from GitHub, plan AP-23 U-3) ---------- */
typedef void *HINTERNET;
#define WINHTTP_ACCESS_TYPE_DEFAULT_PROXY 0ul
#define WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY 4ul   /* Windows 8.1 and later; older ones fall back to the default proxy */
#define WINHTTP_FLAG_SECURE 0x00800000ul
#define WINHTTP_OPTION_DISABLE_FEATURE 63ul
#define WINHTTP_DISABLE_REDIRECTS 0x00000002ul
#define WINHTTP_QUERY_STATUS_CODE 19ul
#define WINHTTP_QUERY_LOCATION 33ul
#define WINHTTP_QUERY_FLAG_NUMBER 0x20000000ul
#define INTERNET_DEFAULT_HTTPS_PORT 443

IMP HINTERNET WINAPI WinHttpOpen(const WCHAR *agent, DWORD access, const WCHAR *proxy, const WCHAR *bypass, DWORD flags);
IMP HINTERNET WINAPI WinHttpConnect(HINTERNET session, const WCHAR *server, unsigned short port, DWORD reserved);
IMP HINTERNET WINAPI WinHttpOpenRequest(HINTERNET connect, const WCHAR *verb, const WCHAR *object, const WCHAR *version, const WCHAR *referrer,
                                        const WCHAR **accept, DWORD flags);
IMP BOOL WINAPI WinHttpSetOption(HINTERNET h, DWORD option, void *buffer, DWORD len);
IMP BOOL WINAPI WinHttpSetTimeouts(HINTERNET h, int resolve_ms, int connect_ms, int send_ms, int receive_ms);
IMP BOOL WINAPI WinHttpSendRequest(HINTERNET req, const WCHAR *headers, DWORD headers_len, void *optional, DWORD optional_len, DWORD total_len,
                                   uintptr_t context);
IMP BOOL WINAPI WinHttpReceiveResponse(HINTERNET req, void *reserved);
IMP BOOL WINAPI WinHttpQueryHeaders(HINTERNET req, DWORD level, const WCHAR *name, void *buffer, DWORD *len, DWORD *index);
IMP BOOL WINAPI WinHttpReadData(HINTERNET req, void *buffer, DWORD to_read, DWORD *read);
IMP BOOL WINAPI WinHttpCloseHandle(HINTERNET h);

#endif
