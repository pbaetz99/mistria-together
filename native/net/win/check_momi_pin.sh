#!/bin/sh
# make check-momi-pin: the MOMI the install step starts (install_win.c) is the one the setup scripts check (tools/windows/Common.ps1).
# Run in native/net.
ps=$(grep -o "^.MomiSha256 = '[0-9a-f]*'" ../../tools/windows/Common.ps1 | grep -o "[0-9a-f]\{64\}")
c=$(sed -n '/^const uint8_t mp_install_momi_sha256/,/^};/p' install_win.c | grep -o '0x[0-9a-f][0-9a-f]' | cut -c3- | tr -d '\n')
if [ -n "$ps" ] && [ "$ps" = "$c" ]; then
    echo "check-momi-pin: ok"
else
    echo "check-momi-pin: install_win.c ($c) and tools/windows/Common.ps1 ($ps) differ"
    exit 1
fi
