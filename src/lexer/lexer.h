#ifndef MAGNETAR_LEXER_H
#define MAGNETAR_LEXER_H

#include "token.h"
#include <stdbool.h>
#include <stdio.h>

typedef struct {
    const char* source;
    int length;
    int position;
    int line;
    int column;
    bool keep_comments;
} Lexer;

void Lexer_init(Lexer* lexer, const char* source);
/* When enabled, comments are returned as TOK_COMMENT tokens instead of being
   discarded. Tools that parse code leave this off. */
void Lexer_set_keep_comments(Lexer* lexer, bool enabled);
Token Lexer_next_token(Lexer* lexer);
void Token_free(Token* token);

#endif // MAGNETAR_LEXER_H
