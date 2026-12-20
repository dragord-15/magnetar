#!/usr/bin/env bash
set -u
cd "$(dirname "$0")/.."
MGLINT=${MGLINT:-./mglint}
pass=0
fail=0
check() {
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else
        echo "FAIL: $1 (expected '$3', got '$2')"
        fail=$((fail + 1))
    fi
}

out=$($MGLINT tests/mglint/warn.mg 2>&1 || true)
check "unused variable" "$(printf '%s' "$out" | grep -c "unused variable 'dead'")" 1
check "boolean compare" "$(printf '%s' "$out" | grep -c "compare boolean directly")" 1
check "float compare" "$(printf '%s' "$out" | grep -c "floating-point comparison")" 1
check "alloc/free" "$(printf '%s' "$out" | grep -c "alloc without a matching 'free'")" 1
check "infinite loop" "$(printf '%s' "$out" | grep -c "possible infinite loop")" 1
check "unused function" "$(printf '%s' "$out" | grep -c "unused function 'unused_helper'")" 1
check "no duplicate warnings" "$(printf '%s' "$out" | grep -c "compare boolean directly")" 1

check "clean file" "$($MGLINT tests/mglint/clean.mg 2>&1 | grep -c warning || true)" 0
check "mglint:ignore" "$($MGLINT tests/mglint/ignore.mg 2>&1 | grep -c warning || true)" 0
check "exit clean" "$($MGLINT tests/mglint/clean.mg >/dev/null 2>&1; echo $?)" 0
check "exit warn" "$($MGLINT tests/mglint/warn.mg >/dev/null 2>&1; echo $?)" 1

new=$(MGLINT_QUIET=1 $MGLINT examples/*.mg 2>&1 | grep 'warning:' | grep -v -F -f tests/mglint/examples.baseline || true)
check "examples have no new warnings" "$(printf '%s' "$new" | grep -c . || true)" 0

echo "mglint: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
