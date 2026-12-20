#define _GNU_SOURCE
#include "../src/parser/parser.h"
#include "../src/utils/diagnostics.h"
#include <unistd.h>
#include <fcntl.h>

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char *name;
    int line, col;
    int uses;
    bool param;
    bool is_float;
} VarRec;

typedef struct {
    VarRec *items;
    size_t count, cap;
} VarList;

typedef struct {
    char *name;
    bool referenced;
    bool entry;
    bool external;
} FuncRec;

typedef struct {
    FuncRec *items;
    size_t count, cap;
} FuncList;

typedef struct {
    const char *filename;
    const char *source;
    const FuncList *funcs;
    VarList vars;
    bool has_alloc, has_free;
    int warnings;
} LintCtx;

static void *grow(void *p, size_t *cap, size_t count, size_t elem) {
    if (count < *cap) return p;
    size_t next = *cap ? *cap * 2 : 16;
    void *q = realloc(p, next * elem);
    if (q) *cap = next;
    return q;
}

static void var_add(VarList *list, const char *name, int line, int col,
                    bool param, bool is_float) {
    if (!name || !*name || strcmp(name, "this") == 0 || name[0] == '_') return;
    for (size_t i = 0; i < list->count; i++)
        if (strcmp(list->items[i].name, name) == 0) return;
    VarRec *p = grow(list->items, &list->cap, list->count, sizeof(*p));
    if (!p) return;
    list->items = p;
    p[list->count].name = strdup(name);
    p[list->count].line = line;
    p[list->count].col = col;
    p[list->count].uses = 0;
    p[list->count].param = param;
    p[list->count].is_float = is_float;
    list->count++;
}

static void var_use(VarList *list, const char *name) {
    if (!name) return;
    for (size_t i = 0; i < list->count; i++)
        if (strcmp(list->items[i].name, name) == 0) list->items[i].uses++;
}

static void func_add(FuncList *list, const char *name, bool entry, bool external) {
    if (!name || !*name) return;
    for (size_t i = 0; i < list->count; i++)
        if (strcmp(list->items[i].name, name) == 0) return;
    FuncRec *p = grow(list->items, &list->cap, list->count, sizeof(*p));
    if (!p) return;
    list->items = p;
    p[list->count].name = strdup(name);
    p[list->count].referenced = false;
    p[list->count].entry = entry;
    p[list->count].external = external;
    list->count++;
}

static void func_reference(FuncList *list, const char *name) {
    if (!name) return;
    for (size_t i = 0; i < list->count; i++)
        if (strcmp(list->items[i].name, name) == 0) list->items[i].referenced = true;
}

static bool ignored_line(LintCtx *ctx, int line) {
    if (!ctx->source || line < 1) return false;
    const char *p = ctx->source;
    for (int n = 1; p && *p && n < line; n++) {
        p = strchr(p, '\n');
        if (p) p++;
    }
    if (!p) return false;
    const char *end = strchr(p, '\n');
    size_t len = end ? (size_t)(end - p) : strlen(p);
    return len >= 13 && memmem(p, len, "mglint:ignore", 13) != NULL;
}

static char **baseline_lines;
static size_t baseline_count;
static bool quiet_parse_errors;

static bool baseline_has(const char *line) {
    for (size_t i = 0; i < baseline_count; i++)
        if (strcmp(baseline_lines[i], line) == 0) return true;
    return false;
}

static void load_baseline(const char *path) {
    FILE *fp = fopen(path, "r");
    if (!fp) return;
    char buf[1024];
    while (fgets(buf, sizeof(buf), fp)) {
        size_t n = strlen(buf);
        while (n && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) buf[--n] = '\0';
        if (!n) continue;
        char **p = realloc(baseline_lines, (baseline_count + 1) * sizeof(*p));
        if (!p) break;
        baseline_lines = p;
        baseline_lines[baseline_count++] = strdup(buf);
    }
    fclose(fp);
}

static void warn(LintCtx *ctx, ASTNode *node, const char *message) {
    if (!node || ignored_line(ctx, node->token.line)) return;
    char line[2048];
    snprintf(line, sizeof(line), "%s:%d:%d: warning: %s", ctx->filename,
             node->token.line, node->token.column, message);
    if (baseline_has(line)) return;
    fprintf(stderr, "%s\n", line);
    ctx->warnings++;
}

static bool bool_true_node(ASTNode *n) {
    return n && n->type == NODE_BOOL_LIT && n->bool_value;
}

static bool operand_is_float(LintCtx *ctx, ASTNode *n) {
    if (!n) return false;
    if (n->type == NODE_FLOAT_LIT) return true;
    if (n->type == AST_IDENTIFIER_EXPR && n->token.text) {
        for (size_t i = 0; i < ctx->vars.count; i++)
            if (strcmp(ctx->vars.items[i].name, n->token.text) == 0)
                return ctx->vars.items[i].is_float;
    }
    return false;
}

static void warn_binary(LintCtx *ctx, ASTNode *node) {
    if (!node || node->type != AST_BINARY_EXPR) return;
    if (node->token.type == TOK_EQ && node->child_count >= 2) {
        ASTNode *a = node->children[0], *b = node->children[1];
        if (bool_true_node(a) || bool_true_node(b)) {
            warn(ctx, node, "compare boolean directly: use 'if (x)' instead of 'if (x == true)'");
            return;
        }
        if (operand_is_float(ctx, a) || operand_is_float(ctx, b)) {
            warn(ctx, node, "floating-point comparison with '=='; compare against a tolerance");
        }
    }
}

static void collect_vars(ASTNode *node, VarList *vars) {
    if (!node) return;
    if (node->type == AST_VAR_DECL) {
        var_add(vars, node->token.text, node->token.line, node->token.column,
                false, node->int_value == TOK_KW_FLOAT);
    } else if (node->type == AST_IDENTIFIER_EXPR) {
        var_use(vars, node->token.text);
    }
    for (int i = 0; i < node->child_count; i++)
        collect_vars(node->children[i], vars);
}

static bool has_break(ASTNode *node) {
    if (!node) return false;
    if (node->type == AST_BREAK_STMT) return true;
    for (int i = 0; i < node->child_count; i++)
        if (has_break(node->children[i])) return true;
    return false;
}

static bool constant_one(ASTNode *node) {
    if (!node) return false;
    if (node->type == NODE_NUMBER) return node->int_value == 1;
    if (node->type == NODE_BOOL_LIT) return node->bool_value;
    if (node->type == AST_LITERAL_EXPR && node->token.type == TOK_INT_LITERAL &&
        node->token.text)
        return strcmp(node->token.text, "1") == 0;
    if (node->type == AST_UNARY_EXPR && node->child_count == 1)
        return constant_one(node->children[0]);
    return false;
}

static void check_node(LintCtx *ctx, ASTNode *node) {
    if (!node) return;

    switch (node->type) {
        case AST_WHILE_STMT:
            if (node->child_count >= 2 && constant_one(node->children[0]) &&
                !has_break(node->children[1])) {
                warn(ctx, node, "possible infinite loop: 'while (1)' has no 'break'");
            }
            break;
        case AST_ALLOC_EXPR:
            ctx->has_alloc = true;
            break;
        case AST_FREE_STMT:
            ctx->has_free = true;
            break;
        default:
            break;
    }
    warn_binary(ctx, node);
    for (int i = 0; i < node->child_count; i++)
        check_node(ctx, node->children[i]);
}

static void lint_function(LintCtx *ctx, ASTNode *fn) {
    memset(&ctx->vars, 0, sizeof(ctx->vars));
    ctx->has_alloc = false;
    ctx->has_free = false;

    int body_start = 0;
    for (int i = 0; i < fn->child_count; i++) {
        ASTNode *child = fn->children[i];
        if (child && child->type == AST_VAR_DECL) {
            var_add(&ctx->vars, child->token.text, child->token.line,
                    child->token.column, true, child->int_value == TOK_KW_FLOAT);
            body_start = i + 1;
        } else {
            break;
        }
    }

    for (int i = body_start; i < fn->child_count; i++) {
        ASTNode *child = fn->children[i];
        collect_vars(child, &ctx->vars);
        check_node(ctx, child);
    }

    for (size_t i = 0; i < ctx->vars.count; i++) {
        VarRec *v = &ctx->vars.items[i];
        if (v->uses == 0 && !v->param) {
            ASTNode fake = {0};
            fake.token.line = v->line;
            fake.token.column = v->col;
            char msg[256];
            snprintf(msg, sizeof(msg), "unused %s '%s'",
                     v->param ? "parameter" : "variable", v->name);
            warn(ctx, &fake, msg);
        }
    }
    if (ctx->has_alloc && !ctx->has_free)
        warn(ctx, fn, "alloc without a matching 'free' in this function");

    for (size_t i = 0; i < ctx->vars.count; i++) free(ctx->vars.items[i].name);
    free(ctx->vars.items);
    memset(&ctx->vars, 0, sizeof(ctx->vars));
}

static void collect_global_refs(ASTNode *node, FuncList *funcs) {
    if (!node) return;
    if (node->type == AST_IDENTIFIER_EXPR || node->type == AST_CALL_EXPR)
        func_reference(funcs, node->token.text);
    if (node->type == NODE_CLASS_DECL && node->string_value)
        func_reference(funcs, node->string_value);
    for (int i = 0; i < node->child_count; i++)
        collect_global_refs(node->children[i], funcs);
}

static char *read_file(const char *path) {
    FILE *fp = fopen(path, "rb");
    if (!fp) return NULL;
    fseek(fp, 0, SEEK_END);
    long size = ftell(fp);
    fseek(fp, 0, SEEK_SET);
    if (size < 0) { fclose(fp); return NULL; }
    char *buf = (char *)malloc((size_t)size + 1);
    if (!buf) { fclose(fp); return NULL; }
    if (fread(buf, 1, (size_t)size, fp) != (size_t)size) {
        free(buf); fclose(fp); return NULL;
    }
    buf[size] = '\0';
    fclose(fp);
    return buf;
}

static int lint_file(const char *path) {
    char *source = read_file(path);
    if (!source) {
        fprintf(stderr, "mglint: cannot read %s\n", path);
        return 1;
    }
    diag_init(path, source);

    Lexer lexer;
    Lexer_init(&lexer, source);
    Parser parser;
    Parser_init(&parser, &lexer);
    int saved_stdout = -1;
    if (getenv("MGLINT_QUIET")) {
        fflush(stdout);
        saved_stdout = dup(1);
        int devnull = open("/dev/null", O_WRONLY);
        if (saved_stdout >= 0 && devnull >= 0) dup2(devnull, 1);
        if (devnull >= 0) close(devnull);
    }
    ASTNode *ast = Parser_parse(&parser);
    if (saved_stdout >= 0) {
        fflush(stdout);
        dup2(saved_stdout, 1);
        close(saved_stdout);
    }
    if (parser.has_error || !ast) {
        if (!quiet_parse_errors)
            fprintf(stderr, "%s: parse error, skipping lint\n", path);
        ASTNode_free(ast);
        free(source);
        return 1;
    }

    FuncList funcs = {0};
    for (int i = 0; i < ast->child_count; i++) {
        ASTNode *child = ast->children[i];
        if (child && child->type == AST_FUNC_DECL) {
            func_add(&funcs, child->token.text,
                     strcmp(child->token.text, "main") == 0,
                     child->int_value == 1);
        }
    }
    collect_global_refs(ast, &funcs);

    LintCtx ctx;
    memset(&ctx, 0, sizeof(ctx));
    ctx.filename = path;
    ctx.source = source;
    ctx.funcs = &funcs;

    /* Only top-level functions are linted; methods are intentionally skipped
       because their implicit `this` parameter skews unused-variable checks. */
    for (int i = 0; i < ast->child_count; i++) {
        ASTNode *child = ast->children[i];
        if (child && child->type == AST_FUNC_DECL && child->int_value != 1)
            lint_function(&ctx, child);
    }

    for (size_t i = 0; i < funcs.count; i++) {
        FuncRec *f = &funcs.items[i];
        if (!f->referenced && !f->entry && !f->external && f->name[0] != '_') {
            ASTNode fake = {0};
            fake.token.line = 1;
            fake.token.column = 1;
            char msg[256];
            snprintf(msg, sizeof(msg), "unused function '%s'", f->name);
            warn(&ctx, &fake, msg);
        }
    }

    int warnings = ctx.warnings;
    for (size_t i = 0; i < funcs.count; i++) free(funcs.items[i].name);
    free(funcs.items);
    ASTNode_free(ast);
    free(source);
    return warnings ? 1 : 0;
}

int main(int argc, char **argv) {
    if (argc < 2 || strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "-h") == 0) {
        fprintf(stderr, "Usage: mglint [--baseline <file>] <file.mg> [file.mg ...]\n");
        return argc < 2 ? 2 : 0;
    }
    int first = 1;
    if (strcmp(argv[1], "--baseline") == 0 && argc > 2) {
        quiet_parse_errors = true;
        load_baseline(argv[2]);
        first = 3;
    }
    int bad = 0;
    for (int i = first; i < argc; i++) bad |= lint_file(argv[i]);
    return bad;
}
