#include "../src/lexer/lexer.h"

#include <ctype.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} Str;

static void str_init(Str *s) {
    s->cap = 256;
    s->data = (char *)malloc(s->cap);
    s->len = 0;
    if (s->data) s->data[0] = '\0';
}

static void str_free(Str *s) {
    free(s->data);
    s->data = NULL;
}

static void str_addn(Str *s, const char *text, size_t n) {
    if (!text || !n) return;
    while (s->len + n + 1 > s->cap) {
        s->cap *= 2;
        char *p = (char *)realloc(s->data, s->cap);
        if (!p) return;
        s->data = p;
    }
    memcpy(s->data + s->len, text, n);
    s->len += n;
    s->data[s->len] = '\0';
}

static void str_add(Str *s, const char *text) {
    str_addn(s, text, strlen(text));
}

static void str_add_char(Str *s, char c) {
    str_addn(s, &c, 1);
}

static void str_clear(Str *s) {
    s->len = 0;
    if (s->data) s->data[0] = '\0';
}

typedef struct {
    Token *items;
    size_t count;
    size_t cap;
} Tokens;

static bool is_comment(const Token *t) {
    return t->type == TOK_COMMENT;
}

static bool lex_source(const char *source, Tokens *out) {
    Lexer lexer;
    Lexer_init(&lexer, source);
    Lexer_set_keep_comments(&lexer, true);
    out->cap = 256;
    out->items = (Token *)malloc(out->cap * sizeof(Token));
    out->count = 0;
    if (!out->items) return false;
    for (;;) {
        Token t = Lexer_next_token(&lexer);
        if (out->count == out->cap) {
            out->cap *= 2;
            Token *p = (Token *)realloc(out->items, out->cap * sizeof(Token));
            if (!p) return false;
            out->items = p;
        }
        out->items[out->count++] = t;
        if (t.type == TOK_EOF) break;
    }
    return true;
}

static void tokens_free(Tokens *t) {
    for (size_t i = 0; i < t->count; i++) Token_free(&t->items[i]);
    free(t->items);
    t->items = NULL;
    t->count = t->cap = 0;
}

static bool word_like(TokenType t) {
    switch (t) {
        case TOK_IDENTIFIER: case TOK_INT_LITERAL: case TOK_FLOAT_LITERAL:
        case TOK_STRING_LITERAL: case TOK_CHAR_LITERAL:
        case TOK_KW_LET: case TOK_KW_INT: case TOK_KW_FLOAT: case TOK_KW_BOOL:
        case TOK_KW_CHAR: case TOK_KW_STRING: case TOK_KW_VOID: case TOK_KW_AUTO:
        case TOK_KW_ANY: case TOK_KW_BYTE: case TOK_KW_WORD: case TOK_KW_DWORD:
        case TOK_KW_QWORD: case TOK_KW_HALF: case TOK_KW_FIXED: case TOK_KW_DYN:
        case TOK_KW_SLICE: case TOK_KW_ARRAY: case TOK_KW_TUPLE: case TOK_KW_RANGE:
        case TOK_KW_PTR: case TOK_KW_REF: case TOK_KW_OWN: case TOK_KW_RAW:
        case TOK_KW_IF: case TOK_KW_ELSE: case TOK_KW_SWITCH: case TOK_KW_CASE:
        case TOK_KW_DEFAULT: case TOK_KW_FOR: case TOK_KW_WHILE: case TOK_KW_DO:
        case TOK_KW_BREAK: case TOK_KW_CONTINUE: case TOK_KW_GOTO: case TOK_KW_DEFER:
        case TOK_KW_AWAIT: case TOK_KW_ASYNC: case TOK_KW_SPAWN: case TOK_KW_MATCH:
        case TOK_KW_NEW: case TOK_KW_DELETE: case TOK_KW_THROW: case TOK_KW_TRY:
        case TOK_KW_CATCH: case TOK_KW_FINALLY: case TOK_KW_ASSERT:
        case TOK_KW_THIS: case TOK_KW_SELF: case TOK_KW_SUPER: case TOK_KW_BASE:
        case TOK_KW_EXTENDS: case TOK_KW_IMPL: case TOK_KW_UNSAFE:
        case TOK_KW_PARALLEL: case TOK_KW_ASM: case TOK_PRINT: case TOK_KW_SIZEOF:
        case TOK_KW_TYPEOF: case TOK_KW_ALLOC: case TOK_KW_FREE: case TOK_KW_CAST:
        case TOK_KW_MOVE: case TOK_KW_COPY: case TOK_KW_BORROW: case TOK_KW_CLONE:
        case TOK_KW_FN: case TOK_KW_STRUCT: case TOK_KW_CLASS: case TOK_KW_ENUM:
        case TOK_KW_UNION: case TOK_KW_RETURN: case TOK_KW_EXTERN: case TOK_KW_STATIC:
        case TOK_KW_CONST: case TOK_KW_INLINE: case TOK_KW_VOLATILE:
        case TOK_KW_REGISTER: case TOK_KW_USE: case TOK_KW_EXPORT: case TOK_KW_AS:
        case TOK_KW_TRUE: case TOK_KW_FALSE: case TOK_KW_NULL:
            return true;
        default:
            return false;
    }
}

static bool operator_token(TokenType t) {
    switch (t) {
        case TOK_PLUS: case TOK_MINUS: case TOK_STAR: case TOK_SLASH: case TOK_MOD:
        case TOK_ASSIGN: case TOK_EQ: case TOK_NEQ: case TOK_LT: case TOK_LE:
        case TOK_GT: case TOK_GE: case TOK_AND: case TOK_OR: case TOK_BIT_AND:
        case TOK_BIT_OR: case TOK_BIT_XOR: case TOK_SHL: case TOK_SHR:
        case TOK_PLUS_ASSIGN: case TOK_MINUS_ASSIGN: case TOK_STAR_ASSIGN:
        case TOK_SLASH_ASSIGN: case TOK_MOD_ASSIGN: case TOK_SHL_ASSIGN:
        case TOK_SHR_ASSIGN: case TOK_AND_ASSIGN: case TOK_OR_ASSIGN:
        case TOK_XOR_ASSIGN: case TOK_ARROW: case TOK_FAT_ARROW:
            return true;
        default:
            return false;
    }
}

static bool opens_body(TokenType t) {
    return t == TOK_LBRACE;
}

typedef struct {
    Str out;
    Str line;
    int indent;
    int line_start;
    bool pending_else;
    bool blank_last;
    bool any_content;
} Formatter;

static void put_indent(Formatter *f) {
    if (!f->line_start) return;
    for (int i = 0; i < f->indent; i++) str_add(&f->line, "    ");
    f->line_start = 0;
}

static void ensure_space(Formatter *f) {
    put_indent(f);
    if (f->line.len > 0) {
        char last = f->line.data[f->line.len - 1];
        if (last != ' ' && last != '(' && last != '[' && last != '.') {
            str_add_char(&f->line, ' ');
        }
    }
}

static void wrap_and_flush(Formatter *f) {
    if (f->line.len == 0) return;
    size_t len = f->line.len;
    size_t first_char = 0;
    while (first_char < len && f->line.data[first_char] == ' ') first_char++;
    bool comment_line = first_char + 1 < len &&
                        f->line.data[first_char] == '/' &&
                        f->line.data[first_char + 1] == '/';
    while (len > 100) {
        size_t cut = 0;
        size_t last_space = 0;
        bool in_string = false, escaped = false;
        for (size_t i = 0; i < len && i <= 100; i++) {
            char c = f->line.data[i];
            if (escaped) { escaped = false; continue; }
            if (c == '\\') { escaped = true; continue; }
            if (c == '"') { in_string = !in_string; continue; }
            if (!in_string && c == ',' && i + 1 < len && f->line.data[i + 1] == ' ')
                cut = i;
            if (!in_string && c == ' ') last_space = i;
        }
        if (cut == 0) cut = last_space;
        size_t lead = 0;
        while (lead < len && f->line.data[lead] == ' ') lead++;
        if (cut == 0 || cut <= lead) break;
        char first[256];
        size_t n = cut + 1;
        if (n > sizeof(first) - 1) n = sizeof(first) - 1;
        memcpy(first, f->line.data, n);
        first[n] = '\0';
        str_addn(&f->out, first, n);
        str_add_char(&f->out, '\n');

        Str rest;
        str_init(&rest);
        str_add(&rest, f->line.data + cut + 1);
        while ((rest.len > 0) && rest.data[0] == ' ') {
            memmove(rest.data, rest.data + 1, rest.len);
            rest.len--;
            rest.data[rest.len] = '\0';
        }
        str_clear(&f->line);
        f->line_start = 1;
        put_indent(f);
        if (!comment_line) {
            for (int i = 0; i < 4; i++) str_add_char(&f->line, ' ');
        }
        f->line_start = 0;
        if (comment_line) str_add(&f->line, "// ");
        str_add(&f->line, rest.data);
        str_free(&rest);
        len = f->line.len;
    }
    str_add(&f->out, f->line.data);
    str_add_char(&f->out, '\n');
    str_clear(&f->line);
    f->line_start = 1;
    f->blank_last = false;
}

static void flush_line(Formatter *f) {
    if (f->line.len == 0) {
        f->line_start = 1;
        return;
    }
    wrap_and_flush(f);
}

static void add_blank_line(Formatter *f) {
    if (f->line.len > 0) flush_line(f);
    if (f->out.len == 0 || f->blank_last) return;
    str_add_char(&f->out, '\n');
    f->blank_last = true;
}

static void emit_comment(Formatter *f, const char *text) {
    const char *p = text;
    bool first = true;
    while (*p) {
        const char *nl = strchr(p, '\n');
        size_t n = nl ? (size_t)(nl - p) : strlen(p);
        if (first) {
            ensure_space(f);
            first = false;
        } else {
            flush_line(f);
            put_indent(f);
        }
        str_addn(&f->line, p, n);
        p = nl ? nl + 1 : p + n;
    }
    flush_line(f);
}

static bool format_tokens(const Tokens *tokens, Str *result) {
    Formatter f;
    memset(&f, 0, sizeof(f));
    f.line_start = 1;
    str_init(&f.out);
    str_init(&f.line);
    f.indent = 0;

    TokenType prev = TOK_EOF;
    size_t n = tokens->count;
    for (size_t i = 0; i < n; i++) {
        Token *t = &tokens->items[i];
        if (t->type == TOK_EOF) break;

        if (is_comment(t)) {
            emit_comment(&f, t->text);
            prev = t->type;
            continue;
        }

        TokenType next = TOK_EOF;
        for (size_t j = i + 1; j < n; j++) {
            if (!is_comment(&tokens->items[j])) {
                next = tokens->items[j].type;
                break;
            }
        }

        if (f.pending_else) {
            if (t->type == TOK_KW_ELSE) {
                prev = t->type;
                continue;
            }
            if (opens_body(t->type)) {
                ensure_space(&f);
                str_add_char(&f.line, '{');
                flush_line(&f);
                f.indent++;
                f.pending_else = false;
                prev = t->type;
                continue;
            }
            f.pending_else = false;
        }

        if (t->type == TOK_KW_FN && f.indent == 0 && f.line_start) {
            add_blank_line(&f);
        }

        switch (t->type) {
            case TOK_LBRACE:
                ensure_space(&f);
                str_add_char(&f.line, '{');
                flush_line(&f);
                f.indent++;
                break;
            case TOK_RBRACE:
                if (f.indent > 0) f.indent--;
                if (f.line.len > 0) flush_line(&f);
                put_indent(&f);
                str_add_char(&f.line, '}');
                if (next == TOK_KW_ELSE) {
                    str_add(&f.line, " else");
                    f.pending_else = true;
                } else {
                    flush_line(&f);
                }
                break;
            case TOK_SEMICOLON:
                str_add_char(&f.line, ';');
                flush_line(&f);
                break;
            case TOK_COMMA:
                str_add_char(&f.line, ',');
                str_add_char(&f.line, ' ');
                break;
            case TOK_LPAREN: {
                bool spaced = prev == TOK_KW_IF || prev == TOK_KW_WHILE ||
                              prev == TOK_KW_FOR || prev == TOK_KW_SWITCH ||
                              prev == TOK_KW_CATCH || prev == TOK_KW_MATCH ||
                              prev == TOK_KW_DO || prev == TOK_KW_SIZEOF ||
                              prev == TOK_KW_ALLOC || prev == TOK_KW_FREE ||
                              prev == TOK_KW_ASSERT || prev == TOK_KW_THROW;
                if (spaced) ensure_space(&f);
                put_indent(&f);
                str_add_char(&f.line, '(');
                break;
            }
            case TOK_RPAREN:
                str_add_char(&f.line, ')');
                break;
            case TOK_LBRACKET:
                str_add_char(&f.line, '[');
                break;
            case TOK_RBRACKET:
                str_add_char(&f.line, ']');
                break;
            case TOK_DOT:
            case TOK_INC:
            case TOK_DEC:
            case TOK_BIT_NOT:
                str_add(&f.line, t->text);
                break;
            case TOK_COLON:
                str_add_char(&f.line, ':');
                if (next != TOK_SEMICOLON && next != TOK_RPAREN)
                    str_add_char(&f.line, ' ');
                break;
            case TOK_QUESTION:
                str_add_char(&f.line, ' ');
                str_add_char(&f.line, '?');
                str_add_char(&f.line, ' ');
                break;
            default:
                if (operator_token(t->type)) {
                    bool unary = false;
                    if ((t->type == TOK_MINUS || t->type == TOK_STAR ||
                         t->type == TOK_PLUS || t->type == TOK_BIT_AND) &&
                        (prev == TOK_EOF || prev == TOK_LPAREN || prev == TOK_LBRACKET ||
                         prev == TOK_COMMA || prev == TOK_SEMICOLON ||
                         prev == TOK_KW_RETURN || prev == TOK_ASSIGN ||
                         operator_token(prev))) {
                        unary = true;
                    }
                    if (unary) {
                        ensure_space(&f);
                        str_add(&f.line, t->text);
                    } else {
                        ensure_space(&f);
                        str_add(&f.line, t->text);
                        str_add_char(&f.line, ' ');
                    }
                } else if (word_like(t->type)) {
                    if (f.line.len > 0 || !f.line_start) {
                        char last = f.line.data[f.line.len ? f.line.len - 1 : 0];
                        if (f.line.len > 0 && (isalnum((unsigned char)last) || last == '_'))
                            str_add_char(&f.line, ' ');
                    }
                    put_indent(&f);
                    str_add(&f.line, t->text);
                    if (t->type == TOK_KW_RETURN || t->type == TOK_KW_FN ||
                        t->type == TOK_KW_EXTERN || t->type == TOK_KW_STATIC ||
                        t->type == TOK_KW_CONST || t->type == TOK_KW_INLINE ||
                        t->type == TOK_KW_USE || t->type == TOK_KW_EXPORT ||
                        t->type == TOK_KW_NEW || t->type == TOK_KW_DELETE)
                        str_add_char(&f.line, ' ');
                } else {
                    put_indent(&f);
                    str_add(&f.line, t->text);
                }
                break;
        }
        prev = t->type;
    }
    if (f.line.len > 0) flush_line(&f);
    while (f.out.len > 1 && f.out.data[f.out.len - 1] == '\n' &&
           f.out.data[f.out.len - 2] == '\n') {
        f.out.data[--f.out.len] = '\0';
    }
    *result = f.out;
    str_free(&f.line);
    return true;
}

static char *format_source(const char *source, size_t *out_len) {
    Tokens tokens;
    if (!lex_source(source, &tokens)) return NULL;
    Str out;
    format_tokens(&tokens, &out);
    tokens_free(&tokens);
    *out_len = out.len;
    return out.data;
}

static char *read_file(const char *path, size_t *len) {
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
    if (len) *len = (size_t)size;
    return buf;
}

static int usage(void) {
    fprintf(stderr, "Usage: mgfmt [-w|--check] <file.mg> [file.mg ...]\n");
    return 2;
}

int main(int argc, char **argv) {
    bool in_place = false, check = false;
    int first = 1;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-w") == 0) { in_place = true; first = i + 1; }
        else if (strcmp(argv[i], "--check") == 0) { check = true; first = i + 1; }
        else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) return usage();
        else break;
    }
    if (first >= argc) return usage();
    if (in_place && check) return usage();

    int bad = 0;
    for (int i = first; i < argc; i++) {
        size_t len = 0;
        char *src = read_file(argv[i], &len);
        if (!src) {
            fprintf(stderr, "mgfmt: cannot read %s\n", argv[i]);
            bad = 1;
            continue;
        }
        size_t formatted_len = 0;
        char *formatted = format_source(src, &formatted_len);
        if (!formatted) {
            free(src);
            fprintf(stderr, "mgfmt: could not tokenize %s\n", argv[i]);
            bad = 1;
            continue;
        }
        bool same = formatted_len == len && memcmp(formatted, src, len) == 0;
        free(src);
        if (check) {
            if (!same) {
                fprintf(stderr, "%s: not formatted\n", argv[i]);
                bad = 1;
            }
        } else if (in_place) {
            if (!same) {
                FILE *fp = fopen(argv[i], "wb");
                if (!fp || fwrite(formatted, 1, formatted_len, fp) != formatted_len) {
                    fprintf(stderr, "mgfmt: cannot write %s\n", argv[i]);
                    bad = 1;
                }
                if (fp) fclose(fp);
            }
        } else {
            fwrite(formatted, 1, formatted_len, stdout);
        }
        free(formatted);
    }
    return bad;
}
