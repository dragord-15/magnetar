#!/usr/bin/env bash
set -u
cd "$(dirname "$0")/.."
MAGC=${MAGC:-./magc}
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

"$MAGC" tests/dynamic/printf.mg --link -o "$WORK/printf" >/dev/null 2>&1
check "dynamic compile succeeds" "$?" 0

out=$(readelf -d "$WORK/printf" 2>&1)
check "DT_NEEDED libc.so.6" "$(printf '%s\n' "$out" | grep -c 'NEEDED.*libc.so.6')" 1

out=$(readelf -l "$WORK/printf" 2>&1)
check "PT_INTERP path" "$(printf '%s\n' "$out" | grep -c '/lib64/ld-linux-x86-64.so.2')" 1

out=$(readelf --dyn-syms "$WORK/printf" 2>&1)
check ".dynsym printf UND" "$(printf '%s\n' "$out" | grep -c 'UND printf')" 1

out=$(readelf -r "$WORK/printf" 2>&1)
check ".rela.dyn GLOB_DAT printf" "$(printf '%s\n' "$out" | grep -c 'R_X86_64_GLOB_DAT.*printf')" 1

out=$("$WORK/printf" 2>&1)
check "printf runs through dynamic loader" "$out" "magnetar dynamic"
check "printf exit code" "$?" 0

"$MAGC" tests/dynamic/needed.mg --link -o "$WORK/needed" >/dev/null 2>&1
check "declaration-only dynamic compile succeeds" "$?" 0
out=$(readelf -d "$WORK/needed" 2>&1)
check "from selects DT_NEEDED libX11.so.6" "$(printf '%s\n' "$out" | grep -c 'NEEDED.*libX11.so.6')" 1

"$MAGC" tests/ffi/alias.mg -o "$WORK/static" >/dev/null 2>&1
check "static compile succeeds" "$?" 0
out=$(readelf -l "$WORK/static" 2>&1)
check "static output has no PT_INTERP" "$(printf '%s\n' "$out" | grep -c 'INTERP')" 0

out=$("$MAGC" tests/dynamic/printf.mg --link --format asm -o "$WORK/x.s" 2>&1 | strip_ansi || true)
check "link rejects non-ELF format" "$(printf '%s\n' "$out" | grep -c 'requires ELF output')" 1

out=$("$MAGC" tests/dynamic/printf.mg --link --target arm64 -o "$WORK/x" 2>&1 | strip_ansi || true)
check "link rejects non-x86_64 target" "$(printf '%s\n' "$out" | grep -c 'only supported with --target x86_64')" 1

out=$("$MAGC" -c tests/dynamic/printf.mg --link -o "$WORK/x.o" 2>&1 | strip_ansi || true)
check "link rejects object mode" "$(printf '%s\n' "$out" | grep -c 'cannot be combined with -c')" 1

echo "dynamic: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
