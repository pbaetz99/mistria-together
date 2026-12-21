#!/bin/bash
# Reads the hardening of a Linux product library from its ELF headers (README of net/, "Härtung des Produktbaus"):
# stack protector (__stack_chk_fail imported), full RELRO (GNU_RELRO + BIND_NOW), non-executable stack. Usage: check-hardening.sh <lib.so>...
# Not visible in the binary: -ftrivial-auto-var-init=zero and -D_FORTIFY_SOURCE=2 (the latter only shows as *_chk imports, and only if the
# code calls a fortifiable function); both are in the Makefile flags, the *_chk count is printed for information.
lib_ok=0
for lib in "$@"; do
  bad=
  readelf -sW --dyn-syms "$lib" | awk '$7 == "UND" && $8 ~ /^__stack_chk_fail/ {f = 1} END {exit !f}' || bad+=" no-stack-protector"
  readelf -lW "$lib" | grep -q ' GNU_RELRO ' || bad+=" no-RELRO"
  readelf -dW "$lib" | grep -Eq '\(BIND_NOW\)|\(FLAGS\) +.*BIND_NOW|\(FLAGS_1\) +.*NOW' || bad+=" no-BIND_NOW"
  readelf -lW "$lib" | awk '$1 == "GNU_STACK" {f = 1; if ($(NF-1) ~ /E/) e = 1} END {exit (f && !e) ? 0 : 1}' || bad+=" executable-or-missing-stack"   # $NF is Align, the flags are the column before
  chk=$(readelf -sW --dyn-syms "$lib" | awk '$7 == "UND" && $8 ~ /^__.*_chk@/' | wc -l)
  if [ -n "$bad" ]; then echo "$lib: NOT hardened:$bad"; lib_ok=1; else echo "$lib: stack protector, full RELRO, BIND_NOW, non-executable stack ($chk fortified imports)"; fi
done
exit $lib_ok
