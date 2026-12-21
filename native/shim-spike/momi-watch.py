#!/usr/bin/env python3
"""LAB ONLY, gate A0.8 (docs/v6-gates-2026-12-06.md): second witness next to momi-trace.c, from the kernel side (inotify), so it
sees mmap writes and direct syscalls that an LD_PRELOAD library misses. Usage: momi-watch.py <dir> [seconds=120]
Prints wall-clock s, event names and file name for every create/open/modify/close-write/move/delete/attrib in <dir> (not recursive)."""
import ctypes, os, struct, sys, time

FLAGS = {0x1: "ACCESS", 0x2: "MODIFY", 0x4: "ATTRIB", 0x8: "CLOSE_WRITE", 0x10: "CLOSE_NOWRITE", 0x20: "OPEN", 0x40: "MOVED_FROM",
         0x80: "MOVED_TO", 0x100: "CREATE", 0x200: "DELETE", 0x400: "DELETE_SELF", 0x800: "MOVE_SELF"}
IGNORE = 0x1 | 0x10  # ACCESS and CLOSE_NOWRITE only repeat what OPEN says


def main():
    libc = ctypes.CDLL("libc.so.6", use_errno=True)
    fd = libc.inotify_init1(os.O_NONBLOCK)
    if fd < 0 or libc.inotify_add_watch(fd, sys.argv[1].encode(), 0xFFF & ~IGNORE) < 0:
        sys.exit("inotify failed: errno %d" % ctypes.get_errno())
    end = time.time() + (float(sys.argv[2]) if len(sys.argv) > 2 else 120)
    print("%.6f watching" % time.time(), flush=True)
    while time.time() < end:
        try:
            buf = os.read(fd, 65536)
        except BlockingIOError:
            time.sleep(0.002)
            continue
        now, i = time.time(), 0
        while i < len(buf):
            _, mask, _, ln = struct.unpack_from("iIII", buf, i)
            name = buf[i + 16:i + 16 + ln].split(b"\0")[0].decode(errors="replace")
            print("%.6f %s %s" % (now, "|".join(n for b, n in FLAGS.items() if mask & b), name), flush=True)
            i += 16 + ln


if __name__ == "__main__":
    main()
