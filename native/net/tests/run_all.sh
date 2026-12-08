#!/usr/bin/env bash
# Every stub test of the net part in one go: ASan/UBSan and release flavours (make test), ThreadSanitizer (make tsan), and a
# short smoke of the UDP fuzz target. With --interop it adds the live round against the relay's LiteNetLib (needs dotnet).
set -euo pipefail
net="$(cd "$(dirname "$0")/.." && pwd)"
make -s -C "$net" test
make -s -C "$net" tsan
make -s -C "$net" "build/fuzz/fz/fuzz_udp"
mkdir -p "$net/build/fuzz/corpus/run_all"
"$net/build/fuzz/fz/fuzz_udp" -max_total_time="${FUZZ_SECONDS:-20}" -max_len=4096 -len_control=0 -artifact_prefix="$net/build/fuzz/run_all-" \
  "$net/build/fuzz/corpus/run_all" "$net/fuzz/corpus/fuzz_udp" > "$net/build/fuzz/run_all.log" 2>&1 \
  || { tail -n 30 "$net/build/fuzz/run_all.log"; echo "fuzz_udp: FINDING"; exit 1; }
echo "fuzz_udp smoke: no finding"
[ "${1:-}" = "--interop" ] && "$net/tests/interop_udp.sh"
echo "all stub tests green"
