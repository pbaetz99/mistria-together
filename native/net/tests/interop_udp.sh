#!/usr/bin/env bash
# Live UDP interop (plan AP9): the C test binary (ASan/UBSan) plays host and joiner (--peer) and a lossy forwarder (--proxy) on
# loopback against the relay's real LiteNetLib host and client (CNetUdpTests): connect, wrong version, session full, wrong code,
# the 30 s lock, 1 MiB each way, 10 % loss, disconnect both ways, timeout. Needs dotnet and the relay sources.
set -euo pipefail
net="$(cd "$(dirname "$0")/.." && pwd)"
make -s -C "$net" build/asan/bin/test_udp
MOMI_C_UDP_PEER="$net/build/asan/bin/test_udp" \
  dotnet test "$net/../../relay/MistriaTogether.Relay.Tests" -nologo --filter "FullyQualifiedName~CNetUdpTests" \
    --logger "console;verbosity=normal"
