#!/bin/bash
# Checks a Windows net-part DLL (make win): hardening bits, import list, stack protector, CFG tables. Exit 1 on the first gap.
# usage: check_hardening.sh <dll> <allowed-imports.txt> <obj dir> [<expected DLL set>]   (the set: lower case, sorted, each followed by a
# blank; default the net part's four, the loader in ../shim-windows passes "kernel32.dll ")
set -u
dll=$1; allowed=$2; objs=$3; want_dlls=${4:-bcrypt.dll kernel32.dll winhttp.dll ws2_32.dll }
fail() { echo "check-hardening-win: $*"; exit 1; }

hdr=$(llvm-readobj --file-headers "$dll") || fail "cannot read $dll"
for f in IMAGE_DLL_CHARACTERISTICS_DYNAMIC_BASE IMAGE_DLL_CHARACTERISTICS_HIGH_ENTROPY_VA IMAGE_DLL_CHARACTERISTICS_NX_COMPAT \
         IMAGE_DLL_CHARACTERISTICS_GUARD_CF IMAGE_FILE_LARGE_ADDRESS_AWARE; do
    grep -q "$f" <<<"$hdr" || fail "$f is not set"
done
grep -Eq 'BaseRelocationTableRVA: 0x[0-9A-F]*[1-9A-F]' <<<"$hdr" || fail "no base relocations (DYNAMICBASE would be empty)"

# only listed functions of the allowed DLLs; allowed-imports.txt lines with a third word ("test", "install") are not the product's
imps=$(llvm-readobj --coff-imports "$dll" | awk '/^ *Name: / {dll=$2} /^ *Symbol: / {print dll " " $2}')
[ -n "$imps" ] || fail "no imports found"
allow=$(grep -v '^#' "$allowed" | awk 'NF == 2 {print tolower($1) " " $2}')
bad=$(while read -r d fn; do d=${d%.dll}; grep -qxF "$(tr 'A-Z' 'a-z' <<<"$d") $fn" <<<"$allow" || echo "$d $fn"; done <<<"$imps")
[ -z "$bad" ] || fail "imports not on the allowed list:"$'\n'"$bad"
dlls=$(awk '{print tolower($1)}' <<<"$imps" | sort -u | tr '\n' ' ')
[ "$dlls" = "$want_dlls" ] || fail "unexpected DLL set: $dlls"

# /GS: the compiled code calls the cookie check; the load config names the cookie. CFG: function table, check and dispatch pointers
llvm-nm -u "$objs"/*.obj | grep -q '__security_check_cookie' || fail "no stack protector in the objects"
lc=$(llvm-readobj --coff-load-config "$dll")
grep -Eq 'SecurityCookie: 0x[0-9A-F]*[1-9A-F]' <<<"$lc" || fail "no security cookie in the load config"
grep -Eq 'GuardCFFunctionCount: [1-9]' <<<"$lc" || fail "empty CFG function table"
grep -q 'CF_FUNCTION_TABLE_PRESENT' <<<"$lc" || fail "CF_FUNCTION_TABLE_PRESENT not set"
grep -Eq 'GuardCFCheckFunction: 0x[0-9A-F]*[1-9A-F]' <<<"$lc" || fail "no CFG check function pointer"
grep -Eq 'GuardCFCheckDispatch: 0x[0-9A-F]*[1-9A-F]' <<<"$lc" || fail "no CFG dispatch pointer"
# the two CFG pointers the loader fills must not lie in a writable section: one stray store there would switch CFG off (MSVC: .00cfg)
base=$(sed -n 's/^ *ImageBase: 0x\([0-9A-Fa-f]*\).*/\1/p' <<<"$hdr" | head -n 1)
secs=$(llvm-readobj --sections "$dll" | awk '/^ *Name: / {name=$2} /^ *VirtualSize: / {vs=$2} /^ *VirtualAddress: / {va=$2} \
    /IMAGE_SCN_MEM_WRITE/ {w=1} /^ *Characteristics \[/ {w=0} /^ *Section \{/ {if (name) print name, va, vs, w; name=""; w=0} END {if (name) print name, va, vs, w}')
for field in GuardCFCheckFunction GuardCFCheckDispatch; do
    va=$(sed -n "s/^ *$field: 0x\([0-9A-Fa-f]*\).*/\1/p" <<<"$lc" | head -n 1)
    rva=$((0x$va - 0x$base))
    hit=$(while read -r n sva svs w; do [ $rva -ge $((sva)) ] && [ $rva -lt $((sva + svs)) ] && echo "$n $w"; done <<<"$secs")
    [ -n "$hit" ] || fail "$field (rva $rva) is in no section"
    [ "${hit#* }" = 0 ] || fail "$field lies in the writable section ${hit% *}: CFG could be switched off by one store"
done
echo "check-hardening-win: ok (DYNAMIC_BASE HIGH_ENTROPY_VA NX_COMPAT GUARD_CF, $(wc -l <<<"$imps") imports from $dlls)"
