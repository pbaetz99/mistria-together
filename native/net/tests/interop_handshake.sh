#!/usr/bin/env bash
# Live handshake interop (plan AP6): the C test binary (ASan/UBSan) plays host and joiner in peer mode against the relay's
# real SteamHandshake.Host and SteamHandshake.Joiner with fresh random, right and wrong codes and ids, and the C# side checks
# that tests/handshake_vectors_cs.h is current. Loopback-free: the two talk over a pipe. Needs dotnet and the relay sources.
set -euo pipefail
net="$(cd "$(dirname "$0")/.." && pwd)"
make -s -C "$net" build/asan/bin/test_handshake
MOMI_C_HANDSHAKE_PEER="$net/build/asan/bin/test_handshake" \
  dotnet test "$net/../../relay/MistriaTogether.Relay.Tests" -nologo --filter "FullyQualifiedName~CNetHandshakeTests" \
    --logger "console;verbosity=normal"
