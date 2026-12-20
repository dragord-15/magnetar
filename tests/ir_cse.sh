#!/usr/bin/env bash
# Common-subexpression elimination must collapse repeated pure expressions into
# a single copy while respecting redefinitions and control-flow barriers.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/check.c" <<'EOF'
#include "ir.h"
#include <stdio.h>

#define CHECK(expr) do { \
    if (!(expr)) { printf("FAIL  %s\n", #expr); return 1; } \
} while (0)

int main(void) {
    IR_Program *p = ir_program_new();
    CHECK(p != NULL);

    /* v1/v2 are opaque; v3 = v1+v2, v4 = v1+v2 (CSE -> MOV v4,v3).
       v5 redefines v2; v6 = v1+v2 must NOT reuse v3.
       After a label, v7 = v1+v2 must NOT reuse v3 either. */
    ir_emit(p, IR_LOAD,    1, 0, 0, NULL);
    ir_emit(p, IR_LOAD,    2, 0, 0, NULL);
    ir_emit(p, IR_ADD,     3, 1, 2, NULL);
    ir_emit(p, IR_ADD,     4, 1, 2, NULL);
    ir_emit(p, IR_LOAD,    2, 0, 0, NULL);
    ir_emit(p, IR_ADD,     6, 1, 2, NULL);
    ir_emit(p, IR_LABEL,   0, 0, 0, "L");
    ir_emit(p, IR_ADD,     7, 1, 2, NULL);
    ir_emit(p, IR_RET,     0, 0, 0, NULL);

    IRProgram_optimize(p);
    CHECK(p->count == 9);
    CHECK(p->instructions[2].op == IR_ADD);
    CHECK(p->instructions[3].op == IR_MOV && p->instructions[3].src1 == 3);
    CHECK(p->instructions[5].op == IR_ADD);
    CHECK(p->instructions[7].op == IR_ADD);

    IRProgram_free(p);

    /* Constant folding followed by CSE: 7+3 is folded once and the repeated
       expression becomes a copy of the folded constant. */
    IR_Program *q = ir_program_new();
    ir_emit(q, IR_CONST, 10, 7, 0, NULL);
    ir_emit(q, IR_CONST, 11, 3, 0, NULL);
    ir_emit(q, IR_ADD,   12, 10, 11, NULL);
    ir_emit(q, IR_ADD,   13, 10, 11, NULL);
    ir_emit(q, IR_RET,    0,  0,  0, NULL);
    IRProgram_optimize(q);
    CHECK(q->count == 5);
    CHECK(q->instructions[2].op == IR_CONST && q->instructions[2].src1 == 10);
    CHECK(q->instructions[3].op == IR_CONST && q->instructions[3].src1 == 10);
    IRProgram_free(q);

    puts("ir cse: pass=9 fail=0");
    return 0;
}
EOF

gcc -std=gnu11 -Wall -Wextra -I"$ROOT/src/ir" \
    "$WORK/check.c" "$ROOT/src/ir/ir.c" "$ROOT/src/ir/ir_optimizer.c" \
    -o "$WORK/check" || { echo "FAIL  harness did not compile"; exit 1; }
"$WORK/check"
