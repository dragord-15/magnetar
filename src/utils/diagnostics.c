#include "diagnostics.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_ERRORS 100

#define COLOR_RESET   "\x1b[0m"
#define COLOR_RED     "\x1b[1;31m"
#define COLOR_GREEN   "\x1b[1;32m"
#define COLOR_BLUE    "\x1b[1;34m"
#define COLOR_CYAN    "\x1b[1;36m"
#define COLOR_YELLOW  "\x1b[1;33m"
#define COLOR_BOLD    "\x1b[1m"

typedef struct {
    char* filepath;
    char* source_line;
    char* message;
    char* token_text;
    char* hint;
    int line;
    int output_line;
    int col;
} DiagEntry;

#define MAX_MAP_LINES 32768

typedef struct {
    char* filepath;
    char* text;
    int output_line;
    int source_line;
} SourceLine;

static const char* current_filepath = NULL;
static const char* current_source = NULL;
static DiagEntry errors[MAX_ERRORS];
static SourceLine source_map[MAX_MAP_LINES];
static int error_count = 0;
static int dropped_count = 0;
static int map_count = 0;

static char* diag_strdup(const char* s) {
    if (!s) return NULL;
    size_t n = strlen(s) + 1;
    char* p = (char*)malloc(n);
    if (p) memcpy(p, s, n);
    return p;
}

void diag_map_reset(void) {
    for (int i = 0; i < map_count; i++) {
        free(source_map[i].filepath);
        free(source_map[i].text);
        source_map[i].filepath = NULL;
        source_map[i].text = NULL;
    }
    map_count = 0;
}

void diag_map_append(int output_start_line, int source_start_line,
                     const char* filepath, const char* text, size_t length) {
    if (!text || length == 0) return;
    int output_line = output_start_line < 1 ? 1 : output_start_line;
    int source_line = source_start_line < 1 ? 1 : source_start_line;
    size_t i = 0;
    while (i < length && map_count < MAX_MAP_LINES) {
        size_t start = i;
        while (i < length && text[i] != '\n') i++;
        size_t len = i - start;
        if (len > 0 && text[start + len - 1] == '\r') len--;
        SourceLine* entry = &source_map[map_count];
        entry->filepath = diag_strdup(filepath ? filepath : "unknown");
        entry->text = (char*)malloc(len + 1);
        if (entry->text) {
            if (len > 0) memcpy(entry->text, text + start, len);
            entry->text[len] = '\0';
        }
        entry->output_line = output_line;
        entry->source_line = source_line;
        map_count++;
        if (i < length) i++;
        output_line++;
        source_line++;
    }
}

static const SourceLine* diag_map_lookup(int output_line) {
    for (int i = 0; i < map_count; i++) {
        if (source_map[i].output_line == output_line) return &source_map[i];
    }
    return NULL;
}

int diag_map_source_line(int output_line) {
    const SourceLine* mapped = diag_map_lookup(output_line);
    return mapped ? mapped->source_line : output_line;
}

static char* source_line_at(int target_line) {
    if (!current_source || target_line < 1) return NULL;
    int line = 1;
    const char* p = current_source;
    while (*p) {
        if (line == target_line) {
            const char* start = p;
            while (*p && *p != '\n') p++;
            size_t len = (size_t)(p - start);
            while (len > 0 && start[len - 1] == '\r') len--;
            char* out = (char*)malloc(len + 1);
            if (!out) return NULL;
            memcpy(out, start, len);
            out[len] = '\0';
            return out;
        }
        if (*p == '\n') line++;
        p++;
    }
    return NULL;
}

static bool same_entry(const DiagEntry* e, int line, int col,
                       const char* message, const char* token_text,
                       const char* hint) {
    if (!e || e->output_line != line || e->col != col) return false;
    if (!e->message || !message || strcmp(e->message, message) != 0) return false;
    if ((e->token_text || token_text) &&
        (!e->token_text || !token_text || strcmp(e->token_text, token_text) != 0))
        return false;
    if ((e->hint || hint) && (!e->hint || !hint || strcmp(e->hint, hint) != 0))
        return false;
    return true;
}

void diag_init(const char* filepath, const char* source_code) {
    for (int i = 0; i < error_count; i++) {
        free(errors[i].filepath);
        free(errors[i].source_line);
        free(errors[i].message);
        free(errors[i].token_text);
        free(errors[i].hint);
        memset(&errors[i], 0, sizeof(errors[i]));
    }
    error_count = 0;
    dropped_count = 0;
    current_filepath = filepath;
    current_source = source_code;
}

void diag_report_error(int line, int col, const char* message,
                       const char* token_text, const char* hint) {
    if (line < 1) line = 1;
    if (col < 1) col = 1;
    if (!message) message = "error";

    for (int i = 0; i < error_count; i++) {
        if (same_entry(&errors[i], line, col, message, token_text, hint)) return;
    }

    if (error_count >= MAX_ERRORS) {
        dropped_count++;
        return;
    }

    DiagEntry* e = &errors[error_count];
    memset(e, 0, sizeof(*e));
    const SourceLine* mapped = diag_map_lookup(line);
    e->filepath = diag_strdup(mapped ? mapped->filepath
                                     : (current_filepath ? current_filepath : "unknown"));
    e->source_line = mapped ? diag_strdup(mapped->text) : source_line_at(line);
    e->message = diag_strdup(message);
    e->token_text = diag_strdup(token_text);
    e->hint = diag_strdup(hint);
    e->line = mapped ? mapped->source_line : line;
    e->output_line = line;
    e->col = col;
    error_count++;
}

bool diag_has_errors(void) {
    return error_count > 0;
}

int diag_error_count(void) {
    return error_count;
}

void diag_print_summary(void) {
    for (int i = 0; i < error_count; i++) {
        DiagEntry* e = &errors[i];
        fprintf(stderr, "\n" COLOR_BOLD COLOR_RED "error" COLOR_RESET COLOR_BOLD ": %s\n" COLOR_RESET,
                e->message ? e->message : "error");
        fprintf(stderr, COLOR_BLUE "  --> " COLOR_RESET "%s:%d:%d\n",
                e->filepath ? e->filepath : "unknown", e->line, e->col);

        if (e->source_line) {
            fprintf(stderr, COLOR_CYAN " %4d | " COLOR_RESET "%s\n", e->line, e->source_line);
            fprintf(stderr, "      | ");
            size_t len = strlen(e->source_line);
            for (size_t j = 0; j < (size_t)e->col - 1 && j < len; j++) {
                fputc(e->source_line[j] == '\t' ? '\t' : ' ', stderr);
            }
            fprintf(stderr, COLOR_RED "^" COLOR_RESET "\n");
        }

        if (e->hint && *e->hint) {
            fprintf(stderr, COLOR_GREEN "  = hint: " COLOR_RESET "%s\n", e->hint);
        } else if (e->token_text) {
            fprintf(stderr, COLOR_YELLOW "  = token: " COLOR_RESET "'%s'\n", e->token_text);
        }
    }

    if (error_count > 0) {
        fprintf(stderr, "\n" COLOR_BOLD COLOR_RED "✖ Compilation failed with %d error%s." COLOR_RESET "\n",
                error_count, error_count == 1 ? "" : "s");
        if (dropped_count > 0)
            fprintf(stderr, COLOR_RED "  ... and %d more error%s suppressed." COLOR_RESET "\n",
                    dropped_count, dropped_count == 1 ? "" : "s");
    } else {
        fprintf(stderr, "\n" COLOR_BOLD COLOR_GREEN "✔ Compilation succeeded without errors." COLOR_RESET "\n");
    }
}
