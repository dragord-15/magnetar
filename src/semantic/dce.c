#include "dce.h"

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DCE_BUCKETS 4096

typedef struct NameNode {
    char* name;
    struct NameNode* next;
} NameNode;

typedef struct {
    NameNode* heads[DCE_BUCKETS];
    size_t count;
} NameSet;

typedef struct {
    char* name;
    bool kept;
    bool scanned;
    bool is_method;
} FuncGroup;

static unsigned name_hash(const char* name) {
    unsigned h = 2166136261u;
    for (const unsigned char* p = (const unsigned char*)name; *p; p++) {
        h ^= *p;
        h *= 16777619u;
    }
    return h & (DCE_BUCKETS - 1);
}

static bool name_set_add(NameSet* set, const char* name) {
    if (!name || !*name) return false;
    unsigned bucket = name_hash(name);
    for (NameNode* n = set->heads[bucket]; n; n = n->next) {
        if (strcmp(n->name, name) == 0) return false;
    }
    NameNode* node = (NameNode*)malloc(sizeof(*node));
    if (!node) return false;
    node->name = strdup(name);
    node->next = set->heads[bucket];
    set->heads[bucket] = node;
    set->count++;
    return true;
}

static bool name_set_has(const NameSet* set, const char* name) {
    if (!name || !*name) return false;
    unsigned bucket = name_hash(name);
    for (const NameNode* n = set->heads[bucket]; n; n = n->next) {
        if (strcmp(n->name, name) == 0) return true;
    }
    return false;
}

static void name_set_free(NameSet* set) {
    for (size_t i = 0; i < DCE_BUCKETS; i++) {
        NameNode* n = set->heads[i];
        while (n) {
            NameNode* next = n->next;
            free(n->name);
            free(n);
            n = next;
        }
    }
}

typedef struct {
    char* var;
    char* type;
} VarType;

typedef struct {
    VarType* items;
    size_t count;
    size_t capacity;
} VarMap;

static VarMap* g_var_types = NULL;

static const char* varmap_get(const char* var) {
    if (!g_var_types || !var) return NULL;
    for (size_t i = 0; i < g_var_types->count; i++)
        if (strcmp(g_var_types->items[i].var, var) == 0)
            return g_var_types->items[i].type;
    return NULL;
}

static void varmap_add(VarMap* map, const char* var, const char* type) {
    if (!var || !type || !*var || !*type) return;
    for (size_t i = 0; i < map->count; i++)
        if (strcmp(map->items[i].var, var) == 0) return;
    if (map->count == map->capacity) {
        size_t next = map->capacity ? map->capacity * 2 : 16;
        VarType* p = (VarType*)realloc(map->items, next * sizeof(*p));
        if (!p) return;
        map->items = p;
        map->capacity = next;
    }
    map->items[map->count].var = strdup(var);
    map->items[map->count].type = strdup(type);
    map->count++;
}

static void collect_var_types(ASTNode* node, VarMap* map) {
    if (!node) return;
    if (node->type == AST_VAR_DECL && node->string_value)
        varmap_add(map, node->token.text, node->string_value);
    for (int i = 0; i < node->child_count; i++)
        collect_var_types(node->children[i], map);
}

static const char* receiver_type(ASTNode* base) {
    if (!base) return NULL;
    if (base->type == AST_IDENTIFIER_EXPR || base->type == AST_MEMBER_ACCESS)
        return varmap_get(base->token.text);
    return NULL;
}

static void scan_references(ASTNode* node, NameSet* refs, NameSet* method_refs) {
    if (!node) return;
    if (node->type == AST_IDENTIFIER_EXPR || node->type == AST_CALL_EXPR ||
        node->type == AST_MEMBER_ACCESS) {
        name_set_add(refs, node->token.text);
    }
    if (node->type == AST_CALL_EXPR && node->child_count > 0 &&
        node->children[0] && node->children[0]->type == AST_MEMBER_ACCESS) {
        ASTNode* access = node->children[0];
        const char* method = access->token.text;
        const char* cls = access->child_count > 0
                              ? receiver_type(access->children[0])
                              : NULL;
        name_set_add(method_refs, method);
        if (cls) {
            char full[256];
            snprintf(full, sizeof(full), "%s_%s", cls, method);
            name_set_add(refs, full);
        }
    }
    /* String literals cover indirect calls such as fn_addr("name"). */
    if (node->string_value) name_set_add(refs, node->string_value);
    for (int i = 0; i < node->child_count; i++)
        scan_references(node->children[i], refs, method_refs);
}

static void scan_root(ASTNode* node, NameSet* refs, NameSet* method_refs) {
    if (!node) return;
    /* A function declaration's own name lives in token.text, not in a child. */
    if (node->type == AST_FUNC_DECL) {
        for (int i = 0; i < node->child_count; i++)
            scan_references(node->children[i], refs, method_refs);
    } else {
        scan_references(node, refs, method_refs);
    }
}

static void add_group(FuncGroup** groups, size_t* count, size_t* capacity,
                      const char* name, bool is_method) {
    if (!name || !*name) return;
    for (size_t i = 0; i < *count; i++) {
        if (strcmp((*groups)[i].name, name) == 0) return;
    }
    if (*count == *capacity) {
        size_t next = *capacity ? *capacity * 2 : 16;
        FuncGroup* p = (FuncGroup*)realloc(*groups, next * sizeof(*p));
        if (!p) return;
        *groups = p;
        *capacity = next;
    }
    (*groups)[*count].name = strdup(name);
    (*groups)[*count].kept = false;
    (*groups)[*count].scanned = false;
    (*groups)[*count].is_method = is_method;
    (*count)++;
}

static size_t find_group(const FuncGroup* groups, size_t count, const char* name) {
    for (size_t i = 0; i < count; i++) {
        if (strcmp(groups[i].name, name) == 0) return i;
    }
    return (size_t)-1;
}

static void keep_group(FuncGroup* groups, size_t count, const char* name) {
    size_t i = find_group(groups, count, name);
    if (i != (size_t)-1) groups[i].kept = true;
}

static bool is_exported_function(ASTNode* node) {
    if (!node || node->type != AST_EXPORT_DECL || node->child_count == 0)
        return false;
    ASTNode* decl = node->children[0];
    return decl && decl->type == AST_FUNC_DECL;
}

static bool is_class_container(const ASTNode* node) {
    return node && (node->type == NODE_CLASS_DECL ||
                    node->type == AST_STRUCT_DECL);
}

static void collect_groups(ASTNode* program, FuncGroup** groups,
                           size_t* count, size_t* capacity) {
    for (int i = 0; i < program->child_count; i++) {
        ASTNode* node = program->children[i];
        if (!node) continue;
        if (node->type == AST_FUNC_DECL) {
            add_group(groups, count, capacity, node->token.text, false);
        } else if (is_class_container(node)) {
            /* Class methods are AST_FUNC_DECL nodes nested in class/struct
               declarations. They used to escape DCE entirely and dominated
               large ELF files. */
            for (int j = 0; j < node->child_count; j++) {
                ASTNode* method = node->children[j];
                if (method && method->type == AST_FUNC_DECL)
                    add_group(groups, count, capacity, method->token.text, true);
            }
        }
    }
}

static void scan_named_definitions(ASTNode* program, const char* name,
                                   NameSet* refs, NameSet* method_refs) {
    for (int i = 0; i < program->child_count; i++) {
        ASTNode* node = program->children[i];
        if (!node) continue;
        if (node->type == AST_FUNC_DECL && node->token.text &&
            strcmp(node->token.text, name) == 0) {
            scan_root(node, refs, method_refs);
        } else if (is_class_container(node)) {
            for (int j = 0; j < node->child_count; j++) {
                ASTNode* method = node->children[j];
                if (method && method->type == AST_FUNC_DECL &&
                    method->token.text && strcmp(method->token.text, name) == 0)
                    scan_root(method, refs, method_refs);
            }
        }
    }
}

static bool method_name_referenced(const NameSet* method_refs,
                                   const char* group) {
    const char* last = strrchr(group, '_');
    return last && last[1] && name_set_has(method_refs, last + 1);
}

static int drop_dead_methods(ASTNode* class_node, FuncGroup* groups,
                             size_t group_count) {
    int removed = 0, write = 0;
    for (int i = 0; i < class_node->child_count; i++) {
        ASTNode* child = class_node->children[i];
        if (child && child->type == AST_FUNC_DECL) {
            size_t g = find_group(groups, group_count, child->token.text);
            if (g != (size_t)-1 && !groups[g].kept) {
                ASTNode_free(child);
                removed++;
                continue;
            }
        }
        class_node->children[write++] = child;
    }
    class_node->child_count = write;
    return removed;
}

int semantic_drop_unused_functions(ASTNode* program, const char* entry_name) {
    if (!program || program->type != AST_PROGRAM || program->child_count == 0)
        return 0;

    FuncGroup* groups = NULL;
    size_t group_count = 0, group_capacity = 0;
    collect_groups(program, &groups, &group_count, &group_capacity);
    if (group_count == 0) return 0;

    VarMap varmap = {0};
    g_var_types = &varmap;
    collect_var_types(program, &varmap);

    NameSet refs = {0}, method_refs = {0};
    if (!entry_name || !*entry_name) entry_name = "main";
    keep_group(groups, group_count, entry_name);

    for (int i = 0; i < program->child_count; i++) {
        ASTNode* node = program->children[i];
        if (!node) continue;
        if (node->type == AST_FUNC_DECL) {
            if ((node->int_value & 0xFF) == 1) {
                keep_group(groups, group_count, node->token.text); /* extern */
                if (node->ffi_symbol)
                    keep_group(groups, group_count, node->ffi_symbol);
            }
        } else if (is_exported_function(node)) {
            keep_group(groups, group_count, node->children[0]->token.text);
            scan_root(node->children[0], &refs, &method_refs);
        } else if (!is_class_container(node)) {
            /* Class methods are scanned only when they become reachable. */
            scan_root(node, &refs, &method_refs);
        }
    }

    /* Reachability fixpoint: every kept function can make another function
       reachable; dead functions' references are deliberately ignored. */
    bool progress = true;
    while (progress) {
        progress = false;
        for (size_t g = 0; g < group_count; g++) {
            if (!groups[g].kept || groups[g].scanned) continue;
            groups[g].scanned = true;
            progress = true;
            scan_named_definitions(program, groups[g].name, &refs, &method_refs);
        }
        for (size_t g = 0; g < group_count; g++) {
            if (!groups[g].kept &&
                (name_set_has(&refs, groups[g].name) ||
                 (groups[g].is_method &&
                  method_name_referenced(&method_refs, groups[g].name)))) {
                groups[g].kept = true;
                progress = true;
            }
        }
    }

    int removed = 0;
    int write = 0;
    for (int i = 0; i < program->child_count; i++) {
        ASTNode* node = program->children[i];
        if (node && node->type == AST_FUNC_DECL) {
            size_t g = find_group(groups, group_count, node->token.text);
            if (g != (size_t)-1 && !groups[g].kept) {
                ASTNode_free(node);
                removed++;
                continue;
            }
        } else if (is_class_container(node)) {
            removed += drop_dead_methods(node, groups, group_count);
        }
        program->children[write++] = node;
    }
    program->child_count = write;

    for (size_t i = 0; i < group_count; i++) free(groups[i].name);
    free(groups);
    name_set_free(&refs);
    name_set_free(&method_refs);
    for (size_t i = 0; i < varmap.count; i++) {
        free(varmap.items[i].var);
        free(varmap.items[i].type);
    }
    free(varmap.items);
    g_var_types = NULL;
    return removed;
}
