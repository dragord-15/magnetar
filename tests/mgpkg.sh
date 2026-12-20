#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
MAGPKG=${MAGPKG:-./mgpkg}
MAGC=${MAGC:-./magc}
ROOT=$(pwd)
MAGPKG="$ROOT/$MAGPKG"
MAGC="$ROOT/$MAGC"
TMP=$(mktemp -d /tmp/opencode/mgpkg-test.XXXXXX)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/deps"
printf 'fn helper() -> int { return 42; }\n' > "$TMP/deps/helper.mg"
printf 'fn main() -> int { print("answer=%%d\\n", helper()); return 0; }\n' > "$TMP/main.mg"
cd "$TMP"
pass=0
fail=0
check() {
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else
        echo "FAIL: $1 (expected '$3', got '$2')"
        fail=$((fail + 1))
    fi
}

out=$("$MAGPKG" init demo 2>&1)
check "init message" "$out" "magpkg: initialized package 'demo'"
check "manifest created" "$([ -f magpkg.toml ] && echo yes)" yes
check "manifest name" "$(grep -c 'name = "demo"' magpkg.toml)" 1

out=$("$MAGPKG" add deps/helper.mg 2>&1)
check "add message" "$out" "magpkg: added dependency 'helper' -> deps/helper.mg"
check "dependency recorded" "$(grep -c 'helper = "deps/helper.mg"' magpkg.toml)" 1

out=$(MAGC="$ROOT/magc" "$MAGPKG" build 2>&1)
check "build message" "$(printf '%s' "$out" | grep -c "magpkg: built 'demo'")" 1
check "binary exists" "$([ -x demo ] && echo yes)" yes
check "build temp removed" "$([ ! -e magpkg.build.mg ] && echo yes)" yes
check "program output" "$(./demo 2>&1 | tr -d '\n')" "answer=%d42"

out=$(MAGC="$ROOT/magc" "$MAGPKG" run 2>&1)
check "run output" "$(printf '%s' "$out" | grep -c 'answer=')" 1

check "help" "$("$MAGPKG" --help >/dev/null 2>&1; echo $?)" 0
check "bad command" "$("$MAGPKG" nope >/dev/null 2>&1; echo $?)" 2

echo "mgpkg: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
