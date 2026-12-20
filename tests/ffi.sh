#!/usr/bin/env bash
set -u
cd "$(dirname "$0")/.."
MAGC=${MAGC:-./magc}
MAG=${MAG:-./mag}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
pass=0
fail=0

strip_ansi() { sed 's/\x1b\[[0-9;]*m//g'; }

check() {
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else
        echo "FAIL: $1 (expected '$3', got '$2')"
        fail=$((fail + 1))
    fi
}

out=$("$MAGC" tests/ffi/manifest.mg --ffi-list 2>&1 | strip_ansi)
check "ffi list header" "$(printf '%s\n' "$out" | grep -c $'name\tabi\tlibrary\tsymbol')" 1
check "ffi list c row" "$(printf '%s\n' "$out" | grep -c $'puts\tc\tlibc\t-')" 1
check "ffi list sysv alias" "$(printf '%s\n' "$out" | grep -c $'write\tc\t-\tmag_write')" 1
check "ffi list symbol alias" "$(printf '%s\n' "$out" | grep -c $'add\tmag\t-\tnative_add')" 1

"$MAGC" tests/ffi/alias.mg -o "$WORK/alias" >/dev/null 2>&1
"$WORK/alias"
check "extern symbol alias runs" "$?" 42

"$MAGC" -c tests/ffi/alias.mg -o "$WORK/alias.o" >/dev/null 2>&1
"$MAG" "$WORK/alias.o" -o "$WORK/alias_linked" >/dev/null 2>&1
"$WORK/alias_linked"
check "extern symbol alias links" "$?" 0

out=$("$MAGC" tests/ffi/unresolved.mg -o "$WORK/out" 2>&1 | strip_ansi || true)
check "unresolved c extern is hard error" "$(printf '%s\n' "$out" | grep -c "unresolved C ABI symbol 'mag_missing_symbol'")" 1
check "unresolved c extern has no stub" "$(printf '%s\n' "$out" | grep -c 'no safe stub is available')" 1

out=$("$MAGC" tests/ffi/bad_return.mg -o "$WORK/out" 2>&1 | strip_ansi || true)
check "c extern float return rejected" "$(printf '%s\n' "$out" | grep -c 'C ABI externs cannot return float')" 1

out=$("$MAGC" tests/ffi/too_many.mg -o "$WORK/out" 2>&1 | strip_ansi || true)
check "c extern argument cap" "$(printf '%s\n' "$out" | grep -c 'at most six parameters')" 1

out=$("$MAGC" tests/ffi/bad_abi.mg -o "$WORK/out" 2>&1 | strip_ansi || true)
check "unknown abi rejected" "$(printf '%s\n' "$out" | grep -c 'Unsupported FFI ABI')" 1

echo "ffi: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
