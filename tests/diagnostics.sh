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

compile_out() {
    "$MAGC" "$1" -o "$WORK/out" 2>&1 | strip_ansi
}

out=$(compile_out tests/diagnostics/lex.mg || true)
check "lexical errors counted" "$(printf '%s\n' "$out" | grep -c '^error: Unknown character')" 3
check "no parser cascade after lexical errors" "$(printf '%s\n' "$out" | grep -c 'Unexpected token')" 0
check "lexical summary" "$(printf '%s\n' "$out" | grep -c 'Compilation failed with 3 errors.')" 1

out=$(compile_out tests/diagnostics/syntax.mg || true)
check "syntax errors counted" "$(printf '%s\n' "$out" | grep -c '^error: Unexpected token in expression')" 3
check "no duplicate let error" "$(printf '%s\n' "$out" | grep -c "Expected ';' after 'let' declaration")" 0
check "no duplicate print error" "$(printf '%s\n' "$out" | grep -c "Expected ')' after print arguments")" 0

out=$(compile_out tests/diagnostics/unterminated.mg || true)
check "unterminated string reported" "$(printf '%s\n' "$out" | grep -c '^error: Unterminated string literal')" 1
check "no EOF cascade after lexical error" "$(printf '%s\n' "$out" | grep -c '^error: Expected')" 0

out=$(compile_out tests/diagnostics/multi.mg || true)
check "semantic errors counted" "$(printf '%s\n' "$out" | grep -c "undefined variable")" 3
check "semantic summary" "$(printf '%s\n' "$out" | grep -c 'Compilation failed with 3 errors.')" 1

out=$(compile_out tests/diagnostics/use_main.mg || true)
check "use file path" "$(printf '%s\n' "$out" | grep -c 'use_mod.mg:2:12')" 1
check "use source line" "$(printf '%s\n' "$out" | grep -c 'return missing;')" 1
check "main file path" "$(printf '%s\n' "$out" | grep -c 'use_main.mg:3:12')" 1
check "main source line" "$(printf '%s\n' "$out" | grep -c 'return other_missing + helper();')" 1

{
    printf 'fn main() -> int {\n    int bad = missing_at_top;\n'
    for i in $(seq 0 999); do printf '    int v%d = %d;\n' "$i" "$i"; done
    printf '    return v999;\n}\n'
} > "$WORK/large_semantic.mg"
out=$(compile_out "$WORK/large_semantic.mg" || true)
check "large semantic file has one error" "$(printf '%s\n' "$out" | grep -c '^error:')" 1
check "large semantic error stays at top" "$(printf '%s\n' "$out" | grep -c ':2:15')" 1

{
    printf 'fn main() -> int {\n    int = ;\n'
    for i in $(seq 0 999); do printf '    int v%d = %d;\n' "$i" "$i"; done
    printf '    return v999;\n}\n'
} > "$WORK/large_syntax.mg"
out=$(compile_out "$WORK/large_syntax.mg" || true)
check "large syntax file has one error" "$(printf '%s\n' "$out" | grep -c '^error:')" 1
check "large syntax error stays at top" "$(printf '%s\n' "$out" | grep -c ':2:9')" 1

{
    printf 'fn main() -> int {\n'
    for i in $(seq 0 139); do printf '    u%d;\n' "$i"; done
    printf '    return 0;\n}\n'
} > "$WORK/many.mg"
out=$(compile_out "$WORK/many.mg" || true)
check "error cap summary" "$(printf '%s\n' "$out" | grep -c 'Compilation failed with 100 errors.')" 1
check "error cap suppressed note" "$(printf '%s\n' "$out" | grep -c '40 more errors suppressed.')" 1

stdout=$("$MAGC" tests/diagnostics/multi.mg -o "$WORK/out" 2>/dev/null || true)
check "diagnostics are on stderr" "$(printf '%s\n' "$stdout" | grep -c 'undefined variable')" 0

echo "diagnostics: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
