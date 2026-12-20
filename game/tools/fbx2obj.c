// fbx2obj.c - Convert a static FBX scene into a game-ready OBJ/MTL pair.
// Usage: fbx2obj <input.fbx> <output_dir>
// Requires: lib/ufbx.c (compile together)
//
// The converter bakes node transforms into world space, triangulates faces,
// emits one material per source material and writes a texture_map.txt file
// listing every diffuse texture that must be downscaled before running the
// game. It also splits geometry into chunks small enough for raylib's 16-bit
// index buffers (< 60000 unique vertices per mesh chunk).

#include "../../lib/ufbx.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#include <ctype.h>
#include <math.h>

#define MAX_VERTICES_PER_CHUNK 60000
#define MAX_MATERIALS 512
#define MAX_TEXTURES 1024

typedef struct { float x, y, z; } V3;
typedef struct { float u, v; } V2;
typedef struct { V3 p; V2 t; V3 n; int has_normal; } Vert;
typedef struct { int v[3]; int mat; } Face;

typedef struct {
    Vert *verts;
    size_t vert_count;
    size_t vert_cap;
    Face *faces;
    size_t face_count;
    size_t face_cap;
} MeshData;

typedef struct {
    char name[256];          // sanitized, unique
    int texture;             // index into texture list, -1 if none
    V3 kd;
    V3 ks;
} MatEntry;

typedef struct {
    ufbx_texture *source;
    char safe_name[64];
    char source_path[4096];  // absolute or best-effort
    int embedded;
    ufbx_blob blob;
} TexEntry;

static MatEntry g_mats[MAX_MATERIALS];
static int g_mat_count = 0;
static ufbx_material *g_mat_ptr[MAX_MATERIALS];

static TexEntry g_textures[MAX_TEXTURES];
static int g_tex_count = 0;

static void *xrealloc(void *p, size_t n)
{
    void *q = realloc(p, n ? n : 1);
    if (!q) { fprintf(stderr, "out of memory (%zu bytes)\n", n); exit(1); }
    return q;
}

static void str_copy_ufbx(char *dst, size_t dst_size, ufbx_string s)
{
    size_t n = s.length;
    if (n >= dst_size) n = dst_size - 1;
    if (s.data && n) memcpy(dst, s.data, n);
    dst[n] = 0;
}

static void sanitize_name(char *dst, size_t dst_size, const char *src)
{
    size_t j = 0;
    if (!src || !src[0]) src = "material";
    for (size_t i = 0; src[i] && j + 1 < dst_size; i++) {
        unsigned char c = (unsigned char)src[i];
        if (isalnum(c)) dst[j++] = (char)tolower(c);
        else if (c == ' ' || c == '_' || c == '-' || c == '.') dst[j++] = '_';
        // skip other characters
    }
    if (j == 0) { snprintf(dst, dst_size, "material"); return; }
    dst[j] = 0;
}

static int file_exists(const char *path)
{
    return path && path[0] && access(path, R_OK) == 0;
}

static void normalize_slashes(char *s)
{
    for (size_t i = 0; s[i]; i++) if (s[i] == '\\') s[i] = '/';
}

static int find_mat(ufbx_material *m)
{
    for (int i = 0; i < g_mat_count; i++) if (g_mat_ptr[i] == m) return i;
    if (!m || g_mat_count >= MAX_MATERIALS) return -1;
    g_mat_ptr[g_mat_count] = m;
    MatEntry *e = &g_mats[g_mat_count];
    memset(e, 0, sizeof(*e));
    char raw[256];
    str_copy_ufbx(raw, sizeof(raw), m->name);
    sanitize_name(e->name, sizeof(e->name), raw);
    // make unique
    for (int i = 0; i < g_mat_count; i++) {
        if (strcmp(g_mats[i].name, e->name) == 0) {
            char tmp[256];
            snprintf(tmp, sizeof(tmp), "%s_%d", e->name, g_mat_count);
            snprintf(e->name, sizeof(e->name), "%s", tmp);
            break;
        }
    }
    e->texture = -1;
    e->kd = (V3){ 1.0f, 1.0f, 1.0f };
    e->ks = (V3){ 0.05f, 0.05f, 0.05f };
    if (m->pbr.base_color.has_value) {
        e->kd = (V3){ m->pbr.base_color.value_vec3.x, m->pbr.base_color.value_vec3.y, m->pbr.base_color.value_vec3.z };
    } else if (m->fbx.diffuse_color.has_value) {
        e->kd = (V3){ m->fbx.diffuse_color.value_vec3.x, m->fbx.diffuse_color.value_vec3.y, m->fbx.diffuse_color.value_vec3.z };
    }
    if (m->fbx.specular_color.has_value) {
        e->ks = (V3){ m->fbx.specular_color.value_vec3.x, m->fbx.specular_color.value_vec3.y, m->fbx.specular_color.value_vec3.z };
    }
    return g_mat_count++;
}

static int find_texture(ufbx_texture *t, const char *fbx_dir)
{
    if (!t) return -1;
    for (int i = 0; i < g_tex_count; i++) if (g_textures[i].source == t) return i;
    if (g_tex_count >= MAX_TEXTURES) return -1;
    TexEntry *e = &g_textures[g_tex_count];
    memset(e, 0, sizeof(*e));
    e->source = t;
    snprintf(e->safe_name, sizeof(e->safe_name), "tex_%03d.png", g_tex_count);
    e->embedded = 0;
    e->blob = t->content;

    char candidate[4096] = "";
    char rel[4096] = "";
    str_copy_ufbx(rel, sizeof(rel), t->relative_filename);
    normalize_slashes(rel);
    if (rel[0] && fbx_dir && fbx_dir[0]) {
        snprintf(candidate, sizeof(candidate), "%s/%s", fbx_dir, rel);
        if (file_exists(candidate)) {
            snprintf(e->source_path, sizeof(e->source_path), "%s", candidate);
            return g_tex_count++;
        }
    }
    char absf[4096] = "";
    str_copy_ufbx(absf, sizeof(absf), t->absolute_filename);
    normalize_slashes(absf);
    if (absf[0] && file_exists(absf)) {
        snprintf(e->source_path, sizeof(e->source_path), "%s", absf);
        return g_tex_count++;
    }
    char fn[4096] = "";
    str_copy_ufbx(fn, sizeof(fn), t->filename);
    normalize_slashes(fn);
    if (fn[0] && file_exists(fn)) {
        snprintf(e->source_path, sizeof(e->source_path), "%s", fn);
        return g_tex_count++;
    }
    // Try by basename inside the sibling Textures directory.
    const char *base = strrchr(rel, '/');
    base = base ? base + 1 : rel;
    if (base[0] && fbx_dir) {
        snprintf(candidate, sizeof(candidate), "%s/Textures/%s", fbx_dir, base);
        if (file_exists(candidate)) {
            snprintf(e->source_path, sizeof(e->source_path), "%s", candidate);
            return g_tex_count++;
        }
    }
    if (t->content.data && t->content.size > 0) {
        e->embedded = 1;
        return g_tex_count++;
    }
    return -1;
}

static void mesh_reserve(MeshData *md, size_t vcount, size_t fcount)
{
    if (md->vert_count + vcount > md->vert_cap) {
        size_t cap = md->vert_cap ? md->vert_cap * 2 : 4096;
        while (cap < md->vert_count + vcount) cap *= 2;
        md->verts = (Vert *)xrealloc(md->verts, cap * sizeof(Vert));
        md->vert_cap = cap;
    }
    if (md->face_count + fcount > md->face_cap) {
        size_t cap = md->face_cap ? md->face_cap * 2 : 4096;
        while (cap < md->face_count + fcount) cap *= 2;
        md->faces = (Face *)xrealloc(md->faces, cap * sizeof(Face));
        md->face_cap = cap;
    }
}

static V3 vec3_from_ufbx(ufbx_vec3 v) { return (V3){ (float)v.x, (float)v.y, (float)v.z }; }
static V2 vec2_from_ufbx(ufbx_vec2 v) { return (V2){ (float)v.x, (float)v.y }; }

static V3 mat3_mul(ufbx_matrix m, V3 v)
{
    return (V3){
        (float)(m.m00 * v.x + m.m01 * v.y + m.m02 * v.z),
        (float)(m.m10 * v.x + m.m11 * v.y + m.m12 * v.z),
        (float)(m.m20 * v.x + m.m21 * v.y + m.m22 * v.z)
    };
}

static V3 v3_norm(V3 v)
{
    float l = sqrtf(v.x*v.x + v.y*v.y + v.z*v.z);
    if (l > 1e-8f) { v.x /= l; v.y /= l; v.z /= l; }
    return v;
}

static V3 v3_sub(V3 a, V3 b) { return (V3){ a.x-b.x, a.y-b.y, a.z-b.z }; }
static V3 v3_cross(V3 a, V3 b) { return (V3){ a.y*b.z-a.z*b.y, a.z*b.x-a.x*b.z, a.x*b.y-a.y*b.x }; }

static void build_mesh(ufbx_scene *s, MeshData *md)
{
    // Pre-size roughly from scene totals.
    size_t total_indices = 0, total_faces = 0;
    for (size_t i = 0; i < s->meshes.count; i++) {
        total_indices += s->meshes.data[i]->num_indices;
        total_faces += s->meshes.data[i]->num_triangles;
    }
    mesh_reserve(md, total_indices + 16, total_faces + 16);

    uint32_t *tri = NULL;
    size_t tri_cap = 0;

    for (size_t ni = 0; ni < s->nodes.count; ni++) {
        ufbx_node *node = s->nodes.data[ni];
        ufbx_mesh *m = node->mesh;
        if (!m) continue;
        // Skip meshes with no geometry.
        if (m->num_indices == 0 || m->num_faces == 0) continue;

        size_t base = md->vert_count;
        ufbx_matrix M = node->geometry_to_world;
        ufbx_matrix N = ufbx_matrix_for_normals(&M);

        int has_normals = m->vertex_normal.exists && m->vertex_normal.values.count > 0 && m->vertex_normal.indices.count > 0;
        int has_uvs = m->vertex_uv.exists && m->vertex_uv.values.count > 0 && m->vertex_uv.indices.count > 0;

        mesh_reserve(md, m->num_indices, 0);
        for (size_t i = 0; i < m->num_indices; i++) {
            Vert vt;
            memset(&vt, 0, sizeof(vt));

            ufbx_vec3 p;
            if (m->vertex_position.exists && m->vertex_position.indices.count > i)
                p = m->vertex_position.values.data[m->vertex_position.indices.data[i]];
            else
                p = m->vertices.data[m->vertex_indices.data[i]];
            vt.p = vec3_from_ufbx(ufbx_transform_position(&M, p));

            if (has_uvs && m->vertex_uv.indices.count > i)
                vt.t = vec2_from_ufbx(m->vertex_uv.values.data[m->vertex_uv.indices.data[i]]);

            if (has_normals && m->vertex_normal.indices.count > i) {
                ufbx_vec3 n = m->vertex_normal.values.data[m->vertex_normal.indices.data[i]];
                V3 nn = mat3_mul(N, (V3){ (float)n.x, (float)n.y, (float)n.z });
                vt.n = v3_norm(nn);
                vt.has_normal = 1;
            }
            md->verts[md->vert_count++] = vt;
        }

        // Pick the per-instance material list.
        const ufbx_material_list *ml = NULL;
        if (node->materials.count > 0) ml = &node->materials;
        else if (m->materials.count > 0) ml = &m->materials;

        size_t max_tris = m->max_face_triangles ? m->max_face_triangles : 3;
        if (max_tris * 3 > tri_cap) {
            tri_cap = max_tris * 3;
            tri = (uint32_t *)xrealloc(tri, tri_cap * sizeof(uint32_t));
        }

        for (size_t fi = 0; fi < m->faces.count; fi++) {
            ufbx_face f = m->faces.data[fi];
            if (f.num_indices < 3) continue;
            uint32_t ntri = ufbx_triangulate_face(tri, tri_cap, m, f);
            if (ntri == 0) continue;

            int mi = 0;
            if (m->face_material.count > fi && ml && ml->count > 0) {
                uint32_t idx = m->face_material.data[fi];
                if (idx < ml->count) {
                    int found = find_mat(ml->data[idx]);
                    if (found >= 0) mi = found;
                }
            } else if (ml && ml->count > 0) {
                int found = find_mat(ml->data[0]);
                if (found >= 0) mi = found;
            }

            for (uint32_t t = 0; t < ntri; t++) {
                mesh_reserve(md, 0, 1);
                Face *of = &md->faces[md->face_count++];
                of->v[0] = (int)(base + tri[t*3 + 0]);
                of->v[1] = (int)(base + tri[t*3 + 1]);
                of->v[2] = (int)(base + tri[t*3 + 2]);
                of->mat = mi;
            }
        }
    }

    free(tri);

    // Accumulate normals for vertices that have none (area-weighted).
    for (size_t fi = 0; fi < md->face_count; fi++) {
        Face *f = &md->faces[fi];
        Vert *a = &md->verts[f->v[0]];
        Vert *b = &md->verts[f->v[1]];
        Vert *c = &md->verts[f->v[2]];
        V3 n = v3_cross(v3_sub(b->p, a->p), v3_sub(c->p, a->p));
        if (!a->has_normal) { a->n.x += n.x; a->n.y += n.y; a->n.z += n.z; }
        if (!b->has_normal) { b->n.x += n.x; b->n.y += n.y; b->n.z += n.z; }
        if (!c->has_normal) { c->n.x += n.x; c->n.y += n.y; c->n.z += n.z; }
    }
    for (size_t i = 0; i < md->vert_count; i++) {
        if (!md->verts[i].has_normal) {
            md->verts[i].n = v3_norm(md->verts[i].n);
            md->verts[i].has_normal = 1;
        }
    }
}

static void write_mtl(FILE *f)
{
    for (int i = 0; i < g_mat_count; i++) {
        MatEntry *e = &g_mats[i];
        fprintf(f, "newmtl %s\n", e->name);
        fprintf(f, "Ka 0.18 0.18 0.18\n");
        fprintf(f, "Kd %.5f %.5f %.5f\n", e->kd.x, e->kd.y, e->kd.z);
        fprintf(f, "Ks %.5f %.5f %.5f\n", e->ks.x, e->ks.y, e->ks.z);
        fprintf(f, "Ns 12\n");
        fprintf(f, "d 1\n");
        fprintf(f, "illum 2\n");
        if (e->texture >= 0) fprintf(f, "map_Kd map_tex/%s\n", g_textures[e->texture].safe_name);
        fprintf(f, "\n");
    }
}

// Write OBJ geometry in chunks, grouped by material, keeping each chunk under
// the 16-bit index limit used by raylib's Mesh.
static void write_obj_geometry(FILE *f, MeshData *md)
{
    int *local = (int *)malloc(md->vert_count * sizeof(int));
    if (!local) { fprintf(stderr, "out of memory for local map\n"); exit(1); }
    for (size_t i = 0; i < md->vert_count; i++) local[i] = -1;

    int *chunk_verts = (int *)malloc(MAX_VERTICES_PER_CHUNK * sizeof(int));
    int chunk_vert_count = 0;
    // We cannot store faces per chunk easily without extra memory; instead we
    // process one material at a time and collect face indices in a dynamic
    // array. This avoids O(materials * faces) writes.
    int *mat_faces = NULL;
    size_t mat_faces_cap = 0;
    size_t mat_faces_count = 0;
    size_t global_v = 0;

    for (int mi = 0; mi < g_mat_count; mi++) {
        mat_faces_count = 0;
        for (size_t fi = 0; fi < md->face_count; fi++) {
            if (md->faces[fi].mat != mi) continue;
            if (mat_faces_count + 1 > mat_faces_cap) {
                size_t cap = mat_faces_cap ? mat_faces_cap * 2 : 4096;
                while (cap < mat_faces_count + 1) cap *= 2;
                mat_faces = (int *)xrealloc(mat_faces, cap * sizeof(int));
                mat_faces_cap = cap;
            }
            mat_faces[mat_faces_count++] = (int)fi;
        }
        if (mat_faces_count == 0) continue;

        // Split material faces into chunks that fit 16-bit indices.
        size_t cursor = 0;
        int first_chunk_of_material = 1;
        while (cursor < mat_faces_count) {
            chunk_vert_count = 0;
            size_t end = cursor;
            while (end < mat_faces_count) {
                Face *face = &md->faces[mat_faces[end]];
                int new_count = 0;
                for (int k = 0; k < 3; k++) if (local[face->v[k]] < 0) new_count++;
                if (chunk_vert_count + new_count > MAX_VERTICES_PER_CHUNK && end > cursor) break;
                for (int k = 0; k < 3; k++) {
                    int gv = face->v[k];
                    if (local[gv] < 0) {
                        local[gv] = chunk_vert_count;
                        chunk_verts[chunk_vert_count++] = gv;
                    }
                }
                end++;
            }

            if (!first_chunk_of_material) {
                // Nothing special; usemtl repeated is valid.
            }
            first_chunk_of_material = 0;
            fprintf(f, "usemtl %s\n", g_mats[mi].name);

            for (int i = 0; i < chunk_vert_count; i++) {
                Vert *v = &md->verts[chunk_verts[i]];
                fprintf(f, "v %.6f %.6f %.6f\n", v->p.x, v->p.y, v->p.z);
            }
            for (int i = 0; i < chunk_vert_count; i++) {
                Vert *v = &md->verts[chunk_verts[i]];
                fprintf(f, "vt %.6f %.6f\n", v->t.u, v->t.v);
            }
            for (int i = 0; i < chunk_vert_count; i++) {
                Vert *v = &md->verts[chunk_verts[i]];
                fprintf(f, "vn %.6f %.6f %.6f\n", v->n.x, v->n.y, v->n.z);
            }
            int offset = (int)global_v;
            for (size_t fi = cursor; fi < end; fi++) {
                Face *face = &md->faces[mat_faces[fi]];
                int a = offset + local[face->v[0]] + 1;
                int b = offset + local[face->v[1]] + 1;
                int c = offset + local[face->v[2]] + 1;
                fprintf(f, "f %d/%d/%d %d/%d/%d %d/%d/%d\n", a,a,a, b,b,b, c,c,c);
            }
            global_v += (size_t)chunk_vert_count;

            // Reset only the vertices used by this chunk.
            for (int i = 0; i < chunk_vert_count; i++) local[chunk_verts[i]] = -1;
            cursor = end;
        }
    }

    free(mat_faces);
    free(chunk_verts);
    free(local);
}

static void write_texture_list(const char *out_dir)
{
    char path[4096];
    snprintf(path, sizeof(path), "%s/texture_map.txt", out_dir);
    FILE *f = fopen(path, "w");
    if (!f) { perror(path); return; }
    for (int i = 0; i < g_tex_count; i++) {
        TexEntry *e = &g_textures[i];
        if (e->embedded) {
            char raw[4096];
            snprintf(raw, sizeof(raw), "%s/map_tex/%s.src", out_dir, e->safe_name);
            FILE *rf = fopen(raw, "wb");
            if (rf) {
                fwrite(e->blob.data, 1, e->blob.size, rf);
                fclose(rf);
                fprintf(f, "%s\t%s\n", raw, e->safe_name);
            }
        } else if (e->source_path[0]) {
            fprintf(f, "%s\t%s\n", e->source_path, e->safe_name);
        }
    }
    fclose(f);
}

static void dirname_of(const char *path, char *out, size_t out_size)
{
    snprintf(out, out_size, "%s", path);
    char *slash = strrchr(out, '/');
    if (slash) *slash = 0;
    else snprintf(out, out_size, ".");
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: %s <input.fbx> <output_dir>\n", argv[0]);
        return 1;
    }
    const char *input = argv[1];
    const char *out_dir = argv[2];

    char fbx_dir[4096];
    dirname_of(input, fbx_dir, sizeof(fbx_dir));

    ufbx_load_opts opts;
    memset(&opts, 0, sizeof(opts));
    opts.load_external_files = true;
    opts.ignore_missing_external_files = true;
    ufbx_error err;
    ufbx_scene *scene = ufbx_load_file(input, &opts, &err);
    if (!scene) {
        fprintf(stderr, "failed to load %s: %s\n", input, err.description.data ? err.description.data : "unknown error");
        return 1;
    }

    fprintf(stderr, "loaded %s: %zu meshes, %zu nodes, %zu materials, %zu textures\n",
        input, scene->meshes.count, scene->nodes.count, scene->materials.count, scene->textures.count);

    // Pre-register scene materials so output order is deterministic.
    for (size_t i = 0; i < scene->materials.count; i++) find_mat(scene->materials.data[i]);

    // Associate diffuse textures with materials.
    for (int i = 0; i < g_mat_count; i++) {
        ufbx_material *m = g_mat_ptr[i];
        ufbx_texture *t = NULL;
        if (m->fbx.diffuse_color.texture && m->fbx.diffuse_color.texture_enabled) t = m->fbx.diffuse_color.texture;
        else if (m->pbr.base_color.texture && m->pbr.base_color.texture_enabled) t = m->pbr.base_color.texture;
        if (!t) continue;
        if (t->type != UFBX_TEXTURE_FILE) continue;
        int ti = find_texture(t, fbx_dir);
        if (ti >= 0) g_mats[i].texture = ti;
    }

    fprintf(stderr, "converted materials: %d, textures: %d\n", g_mat_count, g_tex_count);

    MeshData md;
    memset(&md, 0, sizeof(md));
    build_mesh(scene, &md);
    fprintf(stderr, "geometry: %zu vertices, %zu triangles\n", md.vert_count, md.face_count);
    if (md.face_count == 0) {
        fprintf(stderr, "no geometry produced\n");
        ufbx_free_scene(scene);
        return 1;
    }

    char mtl_path[4096], obj_path[4096];
    snprintf(mtl_path, sizeof(mtl_path), "%s/map.mtl", out_dir);
    snprintf(obj_path, sizeof(obj_path), "%s/map.obj", out_dir);

    FILE *mtl = fopen(mtl_path, "w");
    if (!mtl) { perror(mtl_path); return 1; }
    write_mtl(mtl);
    fclose(mtl);

    FILE *obj = fopen(obj_path, "w");
    if (!obj) { perror(obj_path); return 1; }
    fprintf(obj, "# generated by fbx2obj from %s\n", input);
    fprintf(obj, "mtllib map.mtl\n");
    write_obj_geometry(obj, &md);
    fclose(obj);

    write_texture_list(out_dir);

    // Create the map_tex directory if it does not exist.
    char tex_dir[4096];
    snprintf(tex_dir, sizeof(tex_dir), "%s/map_tex", out_dir);
    mkdir(tex_dir, 0755);

    free(md.verts);
    free(md.faces);
    ufbx_free_scene(scene);
    fprintf(stderr, "wrote %s and %s\n", obj_path, mtl_path);
    return 0;
}
