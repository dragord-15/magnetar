#ifndef MAGNETAR_DIAGNOSTICS_H
#define MAGNETAR_DIAGNOSTICS_H

#include <stdbool.h>
#include <stddef.h>

void diag_map_reset(void);
void diag_map_append(int output_start_line, int source_start_line,
                     const char* filepath, const char* text, size_t length);
int diag_map_source_line(int output_line);
void diag_init(const char* filepath, const char* source_code);
void diag_report_error(int line, int col, const char* message, const char* token_text, const char* hint);
bool diag_has_errors(void);
int diag_error_count(void);
void diag_print_summary(void);

#endif
