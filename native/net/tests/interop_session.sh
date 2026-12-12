#!/usr/bin/env bash
# Mixed operation of the session (plan S17): the C net part (test_session --net DIR, ASan/UBSan, through mpnet_start) against the
# relay's RelayHost and RelayClient in both roles over loopback (CNetSessionTests). Needs dotnet and the relay sources.
set -euo pipefail
net="$(cd "$(dirname "$0")/.." && pwd)"
make -s -C "$net" build/asan/bin/test_session
MOMI_C_SESSION="$net/build/asan/bin/test_session" \
  dotnet test "$net/../../relay/MistriaTogether.Relay.Tests" -nologo --filter "FullyQualifiedName~CNetSessionTests" \
    --logger "console;verbosity=normal"
