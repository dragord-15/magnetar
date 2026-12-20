#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <stdbool.h>
#include <unistd.h>
#include <libgen.h>
#include <sys/stat.h>

typedef struct {
    char *name;
    char *path;
} Dep;

typedef struct {
    char *name;
    char *version;
    char *entry;
    Dep *deps;
    size_t dep_count;
} Manifest;

static char *trim(char *s) {
    while (*s && isspace((unsigned char)*s)) s++;
    char *e = s + strlen(s);
    while (e > s && isspace((unsigned char)e[-1])) e--;
    *e = '\0';
    return s;
}

static char *unquote(char *s) {
    s = trim(s);
    size_t n = strlen(s);
    if (n >= 2 && ((s[0] == '"' && s[n - 1] == '"') || (s[0] == '\'' && s[n - 1] == '\''))) {
        s[n - 1] = '\0';
        return s + 1;
    }
    return s;
}

static char *dupstr(const char *s) {
    char *p = malloc(strlen(s) + 1);
    if (!p) { fprintf(stderr, "magpkg: out of memory\n"); exit(1); }
    strcpy(p, s);
    return p;
}

static bool read_file(const char *path, char **out) {
    FILE *fp = fopen(path, "rb");
    if (!fp) return false;
    fseek(fp, 0, SEEK_END);
    long n = ftell(fp);
    rewind(fp);
    char *buf = malloc((size_t)n + 1);
    if (!buf) { fclose(fp); return false; }
    size_t got = fread(buf, 1, (size_t)n, fp);
    buf[got] = '\0';
    fclose(fp);
    *out = buf;
    return true;
}

static bool load_manifest(Manifest *m, const char *path) {
    memset(m, 0, sizeof(*m));
    char *text;
    if (!read_file(path, &text)) return false;
    char section[64] = "";
    char *save = NULL;
    for (char *line = strtok_r(text, "\n", &save); line; line = strtok_r(NULL, "\n", &save)) {
        char *p = trim(line);
        if (!*p || *p == '#') continue;
        if (*p == '[') {
            char *end = strchr(p, ']');
            if (end) {
                size_t n = (size_t)(end - p - 1);
                if (n >= sizeof(section)) n = sizeof(section) - 1;
                memcpy(section, p + 1, n);
                section[n] = '\0';
            }
            continue;
        }
        char *eq = strchr(p, '=');
        if (!eq) continue;
        *eq = '\0';
        char *key = trim(p);
        char *val = unquote(eq + 1);
        if (strcmp(section, "package") == 0) {
            if (strcmp(key, "name") == 0) m->name = dupstr(val);
            else if (strcmp(key, "version") == 0) m->version = dupstr(val);
            else if (strcmp(key, "entry") == 0) m->entry = dupstr(val);
        } else if (strcmp(section, "dependencies") == 0 && *key && *val) {
            m->deps = realloc(m->deps, (m->dep_count + 1) * sizeof(*m->deps));
            m->deps[m->dep_count].name = dupstr(key);
            m->deps[m->dep_count].path = dupstr(val);
            m->dep_count++;
        }
    }
    free(text);
    if (!m->name) m->name = dupstr("app");
    if (!m->version) m->version = dupstr("0.1.0");
    if (!m->entry) m->entry = dupstr("main.mg");
    return true;
}

static int cmd_init(const char *name) {
    char cwd[4096];
    if (!getcwd(cwd, sizeof(cwd))) return 1;
    if (!name) name = basename(cwd);
    FILE *fp = fopen("magpkg.toml", "w");
    if (!fp) { perror("magpkg: magpkg.toml"); return 1; }
    fprintf(fp, "[package]\nname = \"%s\"\nversion = \"0.1.0\"\nentry = \"main.mg\"\n\n[dependencies]\n", name);
    fclose(fp);
    printf("magpkg: initialized package '%s'\n", name);
    return 0;
}

static char *dep_name_from_path(const char *path) {
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    size_t n = strlen(base);
    if (n >= 3 && strcmp(base + n - 3, ".mg") == 0) n -= 3;
    char *name = malloc(n + 1);
    memcpy(name, base, n);
    name[n] = '\0';
    return name;
}

static int cmd_add(const char *path) {
    Manifest m;
    if (!load_manifest(&m, "magpkg.toml")) {
        fprintf(stderr, "magpkg: no magpkg.toml here (run 'magpkg init' first)\n");
        return 1;
    }
    FILE *fp = fopen("magpkg.toml", "a");
    if (!fp) { perror("magpkg: magpkg.toml"); return 1; }
    char *name = dep_name_from_path(path);
    fprintf(fp, "%s = \"%s\"\n", name, path);
    fclose(fp);
    printf("magpkg: added dependency '%s' -> %s\n", name, path);
    return 0;
}

static const char *find_compiler(void) {
    const char *candidates[] = { getenv("MAGC"), "magc", "./magc", NULL };
    for (int i = 0; i < 3; i++) {
        if (!candidates[i] || !*candidates[i]) continue;
        if (access(candidates[i], X_OK) == 0) return candidates[i];
    }
    return NULL;
}

static int run_command(const char *cmd) {
    int rc = system(cmd);
    return rc == 0 ? 0 : 1;
}

static int cmd_build(void) {
    Manifest m;
    if (!load_manifest(&m, "magpkg.toml")) {
        fprintf(stderr, "magpkg: no magpkg.toml here (run 'magpkg init' first)\n");
        return 1;
    }
    const char *magc = find_compiler();
    if (!magc) {
        fprintf(stderr, "magpkg: magc not found; set MAGC=/path/to/magc\n");
        return 1;
    }
    FILE *fp = fopen("magpkg.build.mg", "w");
    if (!fp) { perror("magpkg: magpkg.build.mg"); return 1; }
    for (size_t i = 0; i < m.dep_count; i++) {
        char *text;
        if (!read_file(m.deps[i].path, &text)) {
            fprintf(stderr, "magpkg: dependency '%s' not found: %s\n", m.deps[i].name, m.deps[i].path);
            fclose(fp);
            return 1;
        }
        fprintf(fp, "%s\n", text);
        free(text);
    }
    char *entry;
    if (!read_file(m.entry, &entry)) {
        fprintf(stderr, "magpkg: entry source not found: %s\n", m.entry);
        fclose(fp);
        return 1;
    }
    fprintf(fp, "%s\n", entry);
    free(entry);
    fclose(fp);
    char cmd[4096];
    snprintf(cmd, sizeof(cmd), "\"%s\" magpkg.build.mg -o \"%s\"", magc, m.name);
    int rc = run_command(cmd);
    remove("magpkg.build.mg");
    if (rc == 0) printf("magpkg: built '%s'\n", m.name);
    return rc;
}

static int cmd_run(void) {
    Manifest m;
    if (!load_manifest(&m, "magpkg.toml")) {
        fprintf(stderr, "magpkg: no magpkg.toml here (run 'magpkg init' first)\n");
        return 1;
    }
    if (cmd_build() != 0) return 1;
    char cmd[4096];
    snprintf(cmd, sizeof(cmd), "\"./%s\"", m.name);
    return run_command(cmd);
}

static void usage(void) {
    fprintf(stderr,
        "Magnetar Package Manager v1.0\n"
        "Usage: magpkg <command> [args]\n"
        "  init [name]     Create magpkg.toml\n"
        "  add <path.mg>   Add a local dependency\n"
        "  build           Compile package into ./<name>\n"
        "  run             Build then run ./<name>\n");
}

int main(int argc, char **argv) {
    if (argc < 2) { usage(); return 2; }
    if (strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "-h") == 0) { usage(); return 0; }
    if (strcmp(argv[1], "init") == 0) return cmd_init(argc > 2 ? argv[2] : NULL);
    if (strcmp(argv[1], "add") == 0) {
        if (argc < 3) { usage(); return 2; }
        return cmd_add(argv[2]);
    }
    if (strcmp(argv[1], "build") == 0) return cmd_build();
    if (strcmp(argv[1], "run") == 0) return cmd_run();
    fprintf(stderr, "magpkg: unknown command '%s'\n", argv[1]);
    usage();
    return 2;
}
