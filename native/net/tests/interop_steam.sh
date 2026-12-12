#!/usr/bin/env bash
# Steam interop over the lab double (plan AP2/S12a): the C test binary (ASan/UBSan) plays host and joiner (--peer) against the
# relay's real SteamHostListener and SteamClientTransport (CNetSteamTests, BridgeSteamApi speaks labfake_msgs.c's datagrams):
# connect, 150-200 KB each way, wrong code both ways, leaving. No Steam. Needs dotnet and the relay sources.
set -euo pipefail
net="$(cd "$(dirname "$0")/.." && pwd)"
make -s -C "$net" build/asan/bin/test_steam
MOMI_C_STEAM_PEER="$net/build/asan/bin/test_steam" \
  dotnet test "$net/../../relay/MistriaTogether.Relay.Tests" -nologo --filter "FullyQualifiedName~CNetSteamTests" \
    --logger "console;verbosity=normal"
