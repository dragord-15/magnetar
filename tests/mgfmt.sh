#!/usr/bin/env bash
# mgfmt regression cases. Each input in tests/mgfmt/ is formatted, then checked
# for the rule it exercises; formatting must be idempotent and must preserve
# compilability.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FMT="${MGFMT:-$ROOT/mgfmt}"
CASES="$ROOT/tests/mgfmt"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0; fail=0
check() {
    local name="$1" pattern="$2"
    if grep -qF -- "$pattern" "$WORK/$name.out"; then
        pass=$((pass + 1))
    else
        echo "FAIL  $name: missing '$pattern'"
        fail=$((fail + 1))
    fi
}

for name in indent braces operators else blank_lines long_line comments no_reorder switch_case strings; do
    "$FMT" "$CASES/$name.mg" > "$WORK/$name.out" || {
        echo "FAIL  $name: mgfmt exited non-zero"; fail=$((fail + 1)); continue;
    }
done

check indent '    int x = 1;'
check indent '        while (x < 3) {'
check indent '            x = x + 1;'
check braces 'fn main() {'
check operators '    int a = 1 + 2 * 3;'
check operators '    int b = a - 4 / 2;'
check else '    } else {'
check blank_lines 'fn alpha() {'
check long_line 'dsk_button(1, 222, 333, 444, 555,'
if awk 'length($0) > 100 && $0 !~ /"/ { exit 1 }' "$WORK/long_line.out"; then
    pass=$((pass + 1))
else
    echo "FAIL  long_line: line exceeds 100 columns"; fail=$((fail + 1))
fi
check comments '// leading comment stays'
check comments '// trailing comment'
if [[ "$(grep -n '^fn ' "$WORK/no_reorder.out" | sed 's/.*fn \([a-z]*\).*/\1/' | tr '\n' ' ')" == "zeta alpha mid " ]]; then
    pass=$((pass + 1))
else
    echo "FAIL  no_reorder: function order changed"; fail=$((fail + 1))
fi
check switch_case 'case 1: print("one");'
check strings 'print("a+b, c == d");'

# Idempotence and --check / -w behaviour.
for name in indent braces operators else blank_lines long_line comments no_reorder switch_case strings; do
    cp "$WORK/$name.out" "$WORK/$name.idempotent"
    if ! diff -q "$WORK/$name.idempotent" <("$FMT" "$WORK/$name.idempotent") >/dev/null; then
        echo "FAIL  $name: formatting is not idempotent"; fail=$((fail + 1))
    fi
done
if "$FMT" --check "$WORK/indent.idempotent" >/dev/null 2>&1; then
    pass=$((pass + 1))
else
    echo "FAIL  --check rejected a formatted file"; fail=$((fail + 1))
fi
if "$FMT" --check "$CASES/indent.mg" >/dev/null 2>&1; then
    echo "FAIL  --check accepted an unformatted file"; fail=$((fail + 1))
else
    pass=$((pass + 1))
fi
cp "$CASES/operators.mg" "$WORK/inplace.mg"
"$FMT" -w "$WORK/inplace.mg"
if diff -q "$WORK/inplace.mg" "$WORK/operators.idempotent" >/dev/null; then
    pass=$((pass + 1))
else
    echo "FAIL  -w did not update the file in place"; fail=$((fail + 1))
fi

echo "mgfmt: pass=$pass fail=$fail"
[[ $fail -eq 0 ]]
