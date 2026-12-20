#include "game.h"

#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_MATERIALS 512
#define MAT_MAP_COUNT 12

typedef struct Vec3f { float x, y, z; } Vec3f;
typedef struct Vec2f { float u, v; } Vec2f;

typedef struct Face {
    int p[3];
    int t[3];
    int n[3];
    int mat;
} Face;

typedef struct MatDef {
    char name[128];
    Color kd;
    char tex[320];
} MatDef;

typedef struct F3Vec { Vec3f *d; int n, cap; } F3Vec;
typedef struct F2Vec { Vec2f *d; int n, cap; } F2Vec;
typedef struct FaceVec { Face *d; int n, cap; } FaceVec;

static Material g_baseMaterial;
static bool g_baseMaterialLoaded = false;

static char *read_whole(const char *path, long *outSize) {
    FILE *f = fopen(path, "rb");
    if (!f) { return NULL; }
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long size = ftell(f);
    if (size < 0) { fclose(f); return NULL; }
    rewind(f);
    char *buf = (char *)malloc((size_t)size + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t got = fread(buf, 1, (size_t)size, f);
    fclose(f);
    buf[got] = '\0';
    if (outSize) { *outSize = (long)got; }
    return buf;
}

static char *skip_ws(char *p) {
    while (*p == ' ' || *p == '\t' || *p == '\r') { p++; }
    return p;
}

static char *next_line(char **cursor) {
    char *p = *cursor;
    if (!p || *p == '\0') { return NULL; }
    char *line = p;
    while (*p && *p != '\n') { p++; }
    if (*p == '\n') { *p = '\0'; p++; }
    *cursor = p;
    return line;
}

static bool f3_push(F3Vec *v, Vec3f value) {
    if (v->n == v->cap) {
        int ncap = v->cap ? v->cap * 2 : 4096;
        Vec3f *nd = (Vec3f *)realloc(v->d, (size_t)ncap * sizeof(Vec3f));
        if (!nd) { return false; }
        v->d = nd;
        v->cap = ncap;
    }
    v->d[v->n++] = value;
    return true;
}

static bool f2_push(F2Vec *v, Vec2f value) {
    if (v->n == v->cap) {
        int ncap = v->cap ? v->cap * 2 : 4096;
        Vec2f *nd = (Vec2f *)realloc(v->d, (size_t)ncap * sizeof(Vec2f));
        if (!nd) { return false; }
        v->d = nd;
        v->cap = ncap;
    }
    v->d[v->n++] = value;
    return true;
}

static bool face_push(FaceVec *v, Face value) {
    if (v->n == v->cap) {
        int ncap = v->cap ? v->cap * 2 : 8192;
        Face *nd = (Face *)realloc(v->d, (size_t)ncap * sizeof(Face));
        if (!nd) { return false; }
        v->d = nd;
        v->cap = ncap;
    }
    v->d[v->n++] = value;
    return true;
}

static int find_material(MatDef *mats, int matCount, const char *name) {
    for (int i = 0; i < matCount; i++) {
        if (strcmp(mats[i].name, name) == 0) { return i; }
    }
    return -1;
}

static int ensure_material(MatDef *mats, int *matCount, const char *name) {
    int found = find_material(mats, *matCount, name);
    if (found >= 0) { return found; }
    if (*matCount >= MAX_MATERIALS) { return 0; }
    MatDef *m = &mats[*matCount];
    memset(m, 0, sizeof(*m));
    snprintf(m->name, sizeof(m->name), "%s", name && *name ? name : "default");
    m->kd = (Color){ 220, 220, 220, 255 };
    return (*matCount)++;
}

static void parse_mtl(const char *path, MatDef *mats, int *matCount) {
    long size = 0;
    char *buf = read_whole(path, &size);
    if (!buf) {
        ensure_material(mats, matCount, "default");
        return;
    }
    int current = -1;
    char *cursor = buf;
    char *line = NULL;
    while ((line = next_line(&cursor)) != NULL) {
        char *p = skip_ws(line);
        if (*p == '\0' || *p == '#') { continue; }
        if (strncmp(p, "newmtl ", 7) == 0) {
            current = ensure_material(mats, matCount, skip_ws(p + 7));
            continue;
        }
        if (current < 0) { continue; }
        MatDef *m = &mats[current];
        if (strncmp(p, "Kd ", 3) == 0) {
            char *end = NULL;
            float r = strtof(p + 3, &end);
            float g = end ? strtof(end, &end) : 1.0f;
            float b = end ? strtof(end, &end) : 1.0f;
            if (r < 0.0f) { r = 0.0f; }
            if (g < 0.0f) { g = 0.0f; }
            if (b < 0.0f) { b = 0.0f; }
            if (r > 1.0f) { r = 1.0f; }
            if (g > 1.0f) { g = 1.0f; }
            if (b > 1.0f) { b = 1.0f; }
            m->kd = (Color){ (unsigned char)(r * 255.0f),
                             (unsigned char)(g * 255.0f),
                             (unsigned char)(b * 255.0f), 255 };
        } else if (strncmp(p, "map_Kd ", 7) == 0) {
            snprintf(m->tex, sizeof(m->tex), "%s", skip_ws(p + 7));
            char *endp = m->tex + strlen(m->tex);
            while (endp > m->tex && (endp[-1] == '\r' || endp[-1] == ' '
                                     || endp[-1] == '\t')) {
                *(--endp) = '\0';
            }
        }
    }
    free(buf);
    if (*matCount == 0) { ensure_material(mats, matCount, "default"); }
}

static void path_dirname(const char *path, char *out, size_t outSize) {
    snprintf(out, outSize, "%s", path);
    char *slash = strrchr(out, '/');
    if (slash) {
        *slash = '\0';
    } else {
        snprintf(out, outSize, ".");
    }
}

static int parse_vertex_index(char **cursor, int count) {
    char *p = *cursor;
    long value = strtol(p, &p, 10);
    *cursor = p;
    if (value > 0) { return (int)value - 1; }
    if (value < 0) { return count + (int)value; }
    return -1;
}

static void parse_face_corner(char **cursor, int posCount, int uvCount,
                              int normCount, int *pi, int *ti, int *ni) {
    *pi = parse_vertex_index(cursor, posCount);
    *ti = -1;
    *ni = -1;
    char *p = *cursor;
    if (*p == '/') {
        p++;
        if (*p != '/') {
            long value = strtol(p, &p, 10);
            if (value > 0) { *ti = (int)value - 1; }
            else if (value < 0) { *ti = uvCount + (int)value; }
        }
        if (*p == '/') {
            p++;
            long value = strtol(p, &p, 10);
            if (value > 0) { *ni = (int)value - 1; }
            else if (value < 0) { *ni = normCount + (int)value; }
        }
    }
    *cursor = p;
}

static void bake_color(Color base, Vector3 normal, unsigned char *out) {
    const Vector3 sun = { 0.42f, 0.82f, 0.38f };
    float nd = normal.x * sun.x + normal.y * sun.y + normal.z * sun.z;
    if (nd < 0.0f) { nd = -nd; }
    float lum = 0.36f + nd * 0.74f;
    if (normal.y > 0.55f) { lum += 0.06f; }
    if (lum < 0.20f) { lum = 0.20f; }
    if (lum > 1.0f) { lum = 1.0f; }
    out[0] = (unsigned char)(base.r * lum);
    out[1] = (unsigned char)(base.g * lum);
    out[2] = (unsigned char)(base.b * lum);
    out[3] = 255;
}

static BoundingBox box_from_points(const float *verts, int vertexCount) {
    BoundingBox box;
    box.min = (Vector3){ 1e30f, 1e30f, 1e30f };
    box.max = (Vector3){ -1e30f, -1e30f, -1e30f };
    for (int i = 0; i < vertexCount; i++) {
        float x = verts[i * 3 + 0];
        float y = verts[i * 3 + 1];
        float z = verts[i * 3 + 2];
        if (x < box.min.x) { box.min.x = x; }
        if (y < box.min.y) { box.min.y = y; }
        if (z < box.min.z) { box.min.z = z; }
        if (x > box.max.x) { box.max.x = x; }
        if (y > box.max.y) { box.max.y = y; }
        if (z > box.max.z) { box.max.z = z; }
    }
    return box;
}

static float centroid_axis(Vector3 c, int axis) {
    if (axis == 0) { return c.x; }
    if (axis == 1) { return c.y; }
    return c.z;
}

static int bvh_build(Level *level, Vector3 *centroids, int start, int count) {
    int index = level->nodeCount++;
    BvhNode *node = &level->nodes[index];
    node->start = start;
    node->count = count;
    node->left = -1;
    node->right = -1;

    Vector3 bmin = { 1e30f, 1e30f, 1e30f };
    Vector3 bmax = { -1e30f, -1e30f, -1e30f };
    for (int i = start; i < start + count; i++) {
        int tri = level->triOrder[i];
        Vector3 *v = &level->triVerts[tri * 3];
        for (int k = 0; k < 3; k++) {
            if (v[k].x < bmin.x) { bmin.x = v[k].x; }
            if (v[k].y < bmin.y) { bmin.y = v[k].y; }
            if (v[k].z < bmin.z) { bmin.z = v[k].z; }
            if (v[k].x > bmax.x) { bmax.x = v[k].x; }
            if (v[k].y > bmax.y) { bmax.y = v[k].y; }
            if (v[k].z > bmax.z) { bmax.z = v[k].z; }
        }
    }
    node->box.min = bmin;
    node->box.max = bmax;

    if (count <= 8) { return index; }

    float ex = bmax.x - bmin.x;
    float ey = bmax.y - bmin.y;
    float ez = bmax.z - bmin.z;
    int axis = 0;
    if (ey > ex && ey >= ez) { axis = 1; }
    else if (ez > ex && ez > ey) { axis = 2; }

    int mid = count / 2;
    int lo = start;
    int hi = start + count - 1;
    while (lo < hi) {
        int i = lo;
        int j = hi;
        float pivot = centroid_axis(centroids[level->triOrder[(lo + hi) / 2]], axis);
        while (i <= j) {
            while (centroid_axis(centroids[level->triOrder[i]], axis) < pivot) { i++; }
            while (centroid_axis(centroids[level->triOrder[j]], axis) > pivot) { j--; }
            if (i <= j) {
                int tmp = level->triOrder[i];
                level->triOrder[i] = level->triOrder[j];
                level->triOrder[j] = tmp;
                i++;
                j--;
            }
        }
        int midIndex = start + mid;
        if (midIndex <= j) { hi = j; }
        else if (midIndex >= i) { lo = i; }
        else { break; }
    }

    int leftCount = mid;
    if (leftCount < 1) { leftCount = 1; }
    if (leftCount >= count) { leftCount = count - 1; }
    node->left = bvh_build(level, centroids, start, leftCount);
    node->right = bvh_build(level, centroids, start + leftCount, count - leftCount);
    return index;
}

static bool ray_box(Ray ray, BoundingBox box, float maxDist, float *nearOut) {
    float tmin = 0.0f;
    float tmax = maxDist;
    float origins[3] = { ray.position.x, ray.position.y, ray.position.z };
    float dirs[3] = { ray.direction.x, ray.direction.y, ray.direction.z };
    float mins[3] = { box.min.x, box.min.y, box.min.z };
    float maxs[3] = { box.max.x, box.max.y, box.max.z };
    for (int a = 0; a < 3; a++) {
        if (fabsf(dirs[a]) < 1e-8f) {
            if (origins[a] < mins[a] || origins[a] > maxs[a]) { return false; }
            continue;
        }
        float inv = 1.0f / dirs[a];
        float t1 = (mins[a] - origins[a]) * inv;
        float t2 = (maxs[a] - origins[a]) * inv;
        if (t1 > t2) { float tmp = t1; t1 = t2; t2 = tmp; }
        if (t1 > tmin) { tmin = t1; }
        if (t2 < tmax) { tmax = t2; }
        if (tmin > tmax) { return false; }
    }
    *nearOut = tmin;
    return true;
}

static bool ray_triangle(Ray ray, Vector3 a, Vector3 b, Vector3 c,
                         float maxDist, float *tOut, Vector3 *normalOut) {
    Vector3 e1 = { b.x - a.x, b.y - a.y, b.z - a.z };
    Vector3 e2 = { c.x - a.x, c.y - a.y, c.z - a.z };
    Vector3 p = { ray.direction.y * e2.z - ray.direction.z * e2.y,
                  ray.direction.z * e2.x - ray.direction.x * e2.z,
                  ray.direction.x * e2.y - ray.direction.y * e2.x };
    float det = e1.x * p.x + e1.y * p.y + e1.z * p.z;
    if (fabsf(det) < 1e-9f) { return false; }
    float inv = 1.0f / det;
    Vector3 tv = { ray.position.x - a.x, ray.position.y - a.y, ray.position.z - a.z };
    float u = (tv.x * p.x + tv.y * p.y + tv.z * p.z) * inv;
    if (u < 0.0f || u > 1.0f) { return false; }
    Vector3 q = { tv.y * e1.z - tv.z * e1.y,
                  tv.z * e1.x - tv.x * e1.z,
                  tv.x * e1.y - tv.y * e1.x };
    float v = (ray.direction.x * q.x + ray.direction.y * q.y
               + ray.direction.z * q.z) * inv;
    if (v < 0.0f || u + v > 1.0f) { return false; }
    float dist = (e2.x * q.x + e2.y * q.y + e2.z * q.z) * inv;
    if (dist <= 0.0005f || dist > maxDist) { return false; }

    Vector3 n = { e1.y * e2.z - e1.z * e2.y,
                  e1.z * e2.x - e1.x * e2.z,
                  e1.x * e2.y - e1.y * e2.x };
    float len = sqrtf(n.x * n.x + n.y * n.y + n.z * n.z);
    if (len > 1e-8f) {
        n.x /= len;
        n.y /= len;
        n.z /= len;
    }
    *tOut = dist;
    *normalOut = n;
    return true;
}

static void bvh_ray(Level *level, int nodeIndex, Ray ray, float maxDist,
                    RayCollision *best) {
    BvhNode *node = &level->nodes[nodeIndex];
    float nearDist = 0.0f;
    if (!ray_box(ray, node->box, maxDist, &nearDist)) { return; }
    if (best->hit && nearDist > best->distance) { return; }

    if (node->left < 0) {
        for (int i = node->start; i < node->start + node->count; i++) {
            int tri = level->triOrder[i];
            Vector3 *v = &level->triVerts[tri * 3];
            float t = 0.0f;
            Vector3 normal = { 0.0f, 0.0f, 0.0f };
            if (ray_triangle(ray, v[0], v[1], v[2], best->distance, &t, &normal)) {
                best->hit = true;
                best->distance = t;
                best->point = (Vector3){ ray.position.x + ray.direction.x * t,
                                         ray.position.y + ray.direction.y * t,
                                         ray.position.z + ray.direction.z * t };
                best->normal = normal;
            }
        }
        return;
    }

    float leftNear = 0.0f;
    float rightNear = 0.0f;
    bool hitLeft = ray_box(ray, level->nodes[node->left].box, maxDist, &leftNear);
    bool hitRight = ray_box(ray, level->nodes[node->right].box, maxDist, &rightNear);
    if (hitLeft && hitRight && rightNear < leftNear) {
        bvh_ray(level, node->right, ray, maxDist, best);
        bvh_ray(level, node->left, ray, maxDist, best);
    } else {
        if (hitLeft) { bvh_ray(level, node->left, ray, maxDist, best); }
        if (hitRight) { bvh_ray(level, node->right, ray, maxDist, best); }
    }
}

bool level_raycast(Level *level, Vector3 origin, Vector3 dir,
                   float maxDist, RayCollision *out) {
    if (!level || !level->nodes || level->nodeCount == 0) { return false; }
    float len = sqrtf(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z);
    if (len < 1e-8f) { return false; }
    Ray ray;
    ray.position = origin;
    ray.direction = (Vector3){ dir.x / len, dir.y / len, dir.z / len };

    RayCollision best;
    memset(&best, 0, sizeof(best));
    best.distance = maxDist;
    bvh_ray(level, 0, ray, maxDist, &best);
    if (!best.hit) { return false; }
    if (out) { *out = best; }
    return true;
}

bool level_ground_at(Level *level, float x, float z, float fromY,
                     float maxDrop, Vector3 *point, Vector3 *normal) {
    RayCollision hit;
    if (!level_raycast(level, (Vector3){ x, fromY, z },
                       (Vector3){ 0.0f, -1.0f, 0.0f }, maxDrop, &hit)) {
        return false;
    }
    if (point) { *point = hit.point; }
    if (normal) { *normal = hit.normal; }
    return true;
}

static bool open_from(Vector3 point, Level *level, int maxWalls) {
    int walls = 0;
    const float distances[8] = { 2.6f, 2.6f, 2.6f, 2.6f, 3.6f, 3.6f, 3.6f, 3.6f };
    for (int i = 0; i < 8; i++) {
        float angle = (float)i * 0.78539816f;
        Vector3 dir = { sinf(angle), 0.0f, cosf(angle) };
        RayCollision hit;
        if (level_raycast(level, (Vector3){ point.x, point.y + 1.15f, point.z },
                          dir, distances[i], &hit)) {
            walls++;
            if (walls > maxWalls) { return false; }
        }
    }
    return walls <= maxWalls;
}

static float compute_base_height(Level *level) {
    BoundingBox b = level->bounds;
    enum { HBINS = 64 };
    int count[HBINS];
    float sum[HBINS];
    for (int i = 0; i < HBINS; i++) { count[i] = 0; sum[i] = 0.0f; }
    float span = b.max.y - b.min.y;
    if (span < 0.1f) { return b.min.y; }
    for (float z = b.min.z + 6.0f; z <= b.max.z - 6.0f; z += 6.0f) {
        for (float x = b.min.x + 6.0f; x <= b.max.x - 6.0f; x += 6.0f) {
            Vector3 point;
            Vector3 normal;
            if (!level_ground_at(level, x, z, b.max.y + 3.0f,
                                 (b.max.y - b.min.y) + 20.0f, &point, &normal)) {
                continue;
            }
            if (normal.y < 0.70f) { continue; }
            int bin = (int)((point.y - b.min.y) / span * (float)(HBINS - 1));
            if (bin < 0) { bin = 0; }
            if (bin >= HBINS) { bin = HBINS - 1; }
            count[bin]++;
            sum[bin] += point.y;
        }
    }
    int best = 0;
    for (int i = 1; i < HBINS; i++) {
        if (count[i] > count[best]) { best = i; }
    }
    if (count[best] == 0) { return b.min.y; }
    return sum[best] / (float)count[best];
}

Vector3 level_find_spawn(Level *level) {
    BoundingBox b = level->bounds;
    Vector3 center = { (b.min.x + b.max.x) * 0.5f, 0.0f,
                       (b.min.z + b.max.z) * 0.5f };
    Vector3 best = { center.x, b.min.y + 2.0f, center.z };
    float bestScore = -1e30f;
    bool found = false;
    float spanX = b.max.x - b.min.x;
    float spanZ = b.max.z - b.min.z;

    for (float z = b.min.z + 5.0f; z <= b.max.z - 5.0f; z += 5.0f) {
        for (float x = b.min.x + 5.0f; x <= b.max.x - 5.0f; x += 5.0f) {
            Vector3 point;
            Vector3 normal;
            if (!level_ground_at(level, x, z, b.max.y + 3.0f,
                                 (b.max.y - b.min.y) + 20.0f, &point, &normal)) {
                continue;
            }
            if (normal.y < 0.72f) { continue; }
            if (fabsf(point.y - level->baseHeight) > 1.6f) { continue; }

            RayCollision up;
            if (level_raycast(level,
                              (Vector3){ point.x, point.y + 0.20f, point.z },
                              (Vector3){ 0.0f, 1.0f, 0.0f }, 2.8f, &up)) {
                continue;
            }
            if (!open_from(point, level, 0)) { continue; }

            float dx = (point.x - center.x) / (spanX > 0.01f ? spanX : 1.0f);
            float dz = (point.z - center.z) / (spanZ > 0.01f ? spanZ : 1.0f);
            float score = -(dx * dx + dz * dz)
                          - fabsf(point.y - level->baseHeight) * 6.0f;
            if (!found || score > bestScore) {
                found = true;
                bestScore = score;
                best = point;
            }
        }
    }

    if (!found) {
        Vector3 point;
        Vector3 normal;
        if (level_ground_at(level, center.x, center.z, b.max.y + 3.0f,
                            (b.max.y - b.min.y) + 20.0f, &point, &normal)) {
            best = point;
        }
    }
    best.y += 0.05f;
    return best;
}

bool level_find_open_point(Level *level, Vector3 *out, float minY, float maxY) {
    if (!level || !out) { return false; }
    BoundingBox b = level->bounds;
    for (int attempt = 0; attempt < 4000; attempt++) {
        float rx = (float)GetRandomValue(0, 1000000) / 1000000.0f;
        float rz = (float)GetRandomValue(0, 1000000) / 1000000.0f;
        float x = b.min.x + 4.0f + rx * (b.max.x - b.min.x - 8.0f);
        float z = b.min.z + 4.0f + rz * (b.max.z - b.min.z - 8.0f);
        Vector3 point;
        Vector3 normal;
        if (!level_ground_at(level, x, z, b.max.y + 3.0f,
                             (b.max.y - b.min.y) + 20.0f, &point, &normal)) {
            continue;
        }
        if (normal.y < 0.74f) { continue; }
        if (point.y < minY || point.y > maxY) { continue; }
        RayCollision up;
        if (level_raycast(level,
                          (Vector3){ point.x, point.y + 0.20f, point.z },
                          (Vector3){ 0.0f, 1.0f, 0.0f }, 2.6f, &up)) {
            continue;
        }
        if (!open_from(point, level, 2)) { continue; }
        point.y += 0.05f;
        *out = point;
        return true;
    }
    return false;
}

static void free_level_arrays(Level *level) {
    if (level->nodes) { free(level->nodes); level->nodes = NULL; }
    if (level->triOrder) { free(level->triOrder); level->triOrder = NULL; }
    if (level->triVerts) { free(level->triVerts); level->triVerts = NULL; }
    level->nodeCount = 0;
    level->triCount = 0;
}

bool level_load(Level *level, const char *objPath) {
    memset(level, 0, sizeof(*level));
    path_dirname(objPath, level->assetRoot, sizeof(level->assetRoot));

    long objSize = 0;
    char *objBuf = read_whole(objPath, &objSize);
    if (!objBuf) {
        TraceLog(LOG_ERROR, "LEVEL: cannot open %s", objPath);
        return false;
    }
    TraceLog(LOG_INFO, "LEVEL: parsing %s (%.1f MB)", objPath,
             (double)objSize / (1024.0 * 1024.0));

    /* Locate the material library referenced by the OBJ (non-destructive). */
    char mtlName[256] = { 0 };
    {
        char *scan = objBuf;
        char *found = NULL;
        while ((scan = strstr(scan, "mtllib ")) != NULL) {
            if (scan == objBuf || scan[-1] == '\n') {
                found = scan + 7;
                break;
            }
            scan += 7;
        }
        if (found) {
            char *end = found;
            while (*end && *end != '\r' && *end != '\n' && *end != ' '
                   && *end != '\t') {
                end++;
            }
            size_t n = (size_t)(end - found);
            if (n >= sizeof(mtlName)) { n = sizeof(mtlName) - 1; }
            memcpy(mtlName, found, n);
            mtlName[n] = '\0';
        }
    }
    MatDef mats[MAX_MATERIALS];
    int matCount = 0;
    memset(mats, 0, sizeof(mats));
    {
        char mtlPath[768];
        if (mtlName[0] != '\0') {
            snprintf(mtlPath, sizeof(mtlPath), "%s/%s", level->assetRoot, mtlName);
        } else {
            snprintf(mtlPath, sizeof(mtlPath), "%s/map.mtl", level->assetRoot);
        }
        parse_mtl(mtlPath, mats, &matCount);
    }

    F3Vec positions = { 0 };
    F2Vec uvs = { 0 };
    F3Vec normals = { 0 };
    FaceVec faces = { 0 };
    int currentMat = ensure_material(mats, &matCount, "default");
    bool ok = true;

    char *cursor = objBuf;
    char *line = NULL;
    while ((line = next_line(&cursor)) != NULL) {
        char *p = line;
        if (p[0] == '\0') { continue; }
        if (p[0] == 'v' && p[1] == ' ') {
            char *q = p + 2;
            char *end = NULL;
            float x = strtof(q, &end);
            float y = end ? strtof(end, &end) : 0.0f;
            float z = end ? strtof(end, &end) : 0.0f;
            if (!f3_push(&positions, (Vec3f){ x, y, z })) { ok = false; break; }
        } else if (p[0] == 'v' && p[1] == 't' && p[2] == ' ') {
            char *q = p + 3;
            char *end = NULL;
            float u = strtof(q, &end);
            float v = end ? strtof(end, &end) : 0.0f;
            if (!f2_push(&uvs, (Vec2f){ u, v })) { ok = false; break; }
        } else if (p[0] == 'v' && p[1] == 'n' && p[2] == ' ') {
            char *q = p + 3;
            char *end = NULL;
            float x = strtof(q, &end);
            float y = end ? strtof(end, &end) : 0.0f;
            float z = end ? strtof(end, &end) : 1.0f;
            if (!f3_push(&normals, (Vec3f){ x, y, z })) { ok = false; break; }
        } else if (strncmp(p, "usemtl ", 7) == 0) {
            currentMat = ensure_material(mats, &matCount, skip_ws(p + 7));
        } else if (p[0] == 'f' && p[1] == ' ') {
            char *q = skip_ws(p + 2);
            int cornerPos[64];
            int cornerUv[64];
            int cornerNorm[64];
            int corners = 0;
            while (*q != '\0' && *q != '#' && corners < 64) {
                int pi = -1, ti = -1, ni = -1;
                parse_face_corner(&q, positions.n, uvs.n, normals.n, &pi, &ti, &ni);
                cornerPos[corners] = pi;
                cornerUv[corners] = ti;
                cornerNorm[corners] = ni;
                corners++;
                while (*q == ' ' || *q == '\t') { q++; }
            }
            for (int i = 1; i + 1 < corners; i++) {
                Face f;
                f.p[0] = cornerPos[0];
                f.p[1] = cornerPos[i];
                f.p[2] = cornerPos[i + 1];
                f.t[0] = cornerUv[0];
                f.t[1] = cornerUv[i];
                f.t[2] = cornerUv[i + 1];
                f.n[0] = cornerNorm[0];
                f.n[1] = cornerNorm[i];
                f.n[2] = cornerNorm[i + 1];
                f.mat = currentMat;
                if (!face_push(&faces, f)) { ok = false; break; }
            }
            if (!ok) { break; }
        }
    }

    free(objBuf);
    if (!ok || faces.n == 0 || positions.n == 0) {
        TraceLog(LOG_ERROR, "LEVEL: could not parse geometry");
        free(positions.d);
        free(uvs.d);
        free(normals.d);
        free(faces.d);
        return false;
    }

    TraceLog(LOG_INFO, "LEVEL: %d verts, %d uvs, %d normals, %d triangles, %d materials",
             positions.n, uvs.n, normals.n, faces.n, matCount);

    if (!g_baseMaterialLoaded) {
        g_baseMaterial = LoadMaterialDefault();
        g_baseMaterialLoaded = true;
    }

    int *faceCountByMat = (int *)calloc((size_t)matCount, sizeof(int));
    for (int i = 0; i < faces.n; i++) {
        int m = faces.d[i].mat;
        if (m >= 0 && m < matCount) { faceCountByMat[m]++; }
    }

    BoundingBox worldBounds;
    worldBounds.min = (Vector3){ 1e30f, 1e30f, 1e30f };
    worldBounds.max = (Vector3){ -1e30f, -1e30f, -1e30f };

    for (int m = 0; m < matCount; m++) {
        int count = faceCountByMat[m];
        if (count == 0) { continue; }
        if (level->meshCount >= MAX_LEVEL_MESHES) {
            TraceLog(LOG_WARNING, "LEVEL: too many materials, skipping %s", mats[m].name);
            continue;
        }

        LevelMesh *lm = &level->meshes[level->meshCount];
        memset(lm, 0, sizeof(*lm));
        snprintf(lm->name, sizeof(lm->name), "%.95s", mats[m].name);

        int vertexCount = count * 3;
        float *verts = (float *)malloc((size_t)vertexCount * 3 * sizeof(float));
        float *norms = (float *)malloc((size_t)vertexCount * 3 * sizeof(float));
        float *texcs = (float *)malloc((size_t)vertexCount * 2 * sizeof(float));
        unsigned char *cols = (unsigned char *)malloc((size_t)vertexCount * 4);
        if (!verts || !norms || !texcs || !cols) {
            free(verts); free(norms); free(texcs); free(cols);
            TraceLog(LOG_ERROR, "LEVEL: out of memory for mesh %s", mats[m].name);
            break;
        }

        int v = 0;
        for (int i = 0; i < faces.n; i++) {
            Face *f = &faces.d[i];
            if (f->mat != m) { continue; }

            Vector3 p0 = { 0, 0, 0 }, p1 = { 0, 0, 0 }, p2 = { 0, 0, 0 };
            if (f->p[0] >= 0 && f->p[0] < positions.n) {
                Vec3f q = positions.d[f->p[0]];
                p0 = (Vector3){ q.x, q.y, q.z };
            }
            if (f->p[1] >= 0 && f->p[1] < positions.n) {
                Vec3f q = positions.d[f->p[1]];
                p1 = (Vector3){ q.x, q.y, q.z };
            }
            if (f->p[2] >= 0 && f->p[2] < positions.n) {
                Vec3f q = positions.d[f->p[2]];
                p2 = (Vector3){ q.x, q.y, q.z };
            }
            Vector3 e1 = { p1.x - p0.x, p1.y - p0.y, p1.z - p0.z };
            Vector3 e2 = { p2.x - p0.x, p2.y - p0.y, p2.z - p0.z };
            Vector3 faceNormal = { e1.y * e2.z - e1.z * e2.y,
                                   e1.z * e2.x - e1.x * e2.z,
                                   e1.x * e2.y - e1.y * e2.x };
            float flen = sqrtf(faceNormal.x * faceNormal.x
                               + faceNormal.y * faceNormal.y
                               + faceNormal.z * faceNormal.z);
            if (flen > 1e-8f) {
                faceNormal.x /= flen;
                faceNormal.y /= flen;
                faceNormal.z /= flen;
            } else {
                faceNormal = (Vector3){ 0.0f, 1.0f, 0.0f };
            }

            Vector3 corners[3] = { p0, p1, p2 };
            for (int k = 0; k < 3; k++) {
                Vector3 pnt = corners[k];
                Vector3 nrm = faceNormal;
                int ni = f->n[k];
                if (ni >= 0 && ni < normals.n) {
                    Vec3f q = normals.d[ni];
                    Vector3 candidate = { q.x, q.y, q.z };
                    float nl = sqrtf(candidate.x * candidate.x
                                     + candidate.y * candidate.y
                                     + candidate.z * candidate.z);
                    if (nl > 1e-6f) {
                        nrm = (Vector3){ candidate.x / nl, candidate.y / nl,
                                         candidate.z / nl };
                    }
                }
                float u = 0.0f;
                float tv = 0.0f;
                int ti = f->t[k];
                if (ti >= 0 && ti < uvs.n) {
                    u = uvs.d[ti].u;
                    tv = uvs.d[ti].v;
                }

                verts[v * 3 + 0] = pnt.x;
                verts[v * 3 + 1] = pnt.y;
                verts[v * 3 + 2] = pnt.z;
                norms[v * 3 + 0] = nrm.x;
                norms[v * 3 + 1] = nrm.y;
                norms[v * 3 + 2] = nrm.z;
                texcs[v * 2 + 0] = u;
                texcs[v * 2 + 1] = tv;
                bake_color(mats[m].kd, nrm, &cols[v * 4]);

                if (pnt.x < worldBounds.min.x) { worldBounds.min.x = pnt.x; }
                if (pnt.y < worldBounds.min.y) { worldBounds.min.y = pnt.y; }
                if (pnt.z < worldBounds.min.z) { worldBounds.min.z = pnt.z; }
                if (pnt.x > worldBounds.max.x) { worldBounds.max.x = pnt.x; }
                if (pnt.y > worldBounds.max.y) { worldBounds.max.y = pnt.y; }
                if (pnt.z > worldBounds.max.z) { worldBounds.max.z = pnt.z; }
                v++;
            }
        }

        lm->mesh.vertexCount = vertexCount;
        lm->mesh.triangleCount = count;
        lm->mesh.vertices = verts;
        lm->mesh.normals = norms;
        lm->mesh.texcoords = texcs;
        lm->mesh.colors = cols;
        lm->mesh.indices = NULL;
        UploadMesh(&lm->mesh, false);
        lm->bounds = box_from_points(verts, vertexCount);

        lm->material.shader = g_baseMaterial.shader;
        lm->material.maps = (MaterialMap *)malloc(MAT_MAP_COUNT * sizeof(MaterialMap));
        if (lm->material.maps) {
            memcpy(lm->material.maps, g_baseMaterial.maps,
                   MAT_MAP_COUNT * sizeof(MaterialMap));
        }
        for (int k = 0; k < 4; k++) { lm->material.params[k] = 0.0f; }

        if (mats[m].tex[0] != '\0') {
            char texPath[1024];
            snprintf(texPath, sizeof(texPath), "%s/%s", level->assetRoot, mats[m].tex);
            Texture2D tex = LoadTexture(texPath);
            if (IsTextureValid(tex)) {
                SetTextureFilter(tex, TEXTURE_FILTER_BILINEAR);
                SetTextureWrap(tex, TEXTURE_WRAP_REPEAT);
                lm->texture = tex;
                lm->hasTexture = true;
                if (lm->material.maps) {
                    lm->material.maps[MATERIAL_MAP_DIFFUSE].texture = tex;
                    lm->material.maps[MATERIAL_MAP_DIFFUSE].color = WHITE;
                }
            } else {
                TraceLog(LOG_WARNING, "LEVEL: missing texture %s", texPath);
            }
        }
        level->meshCount++;
    }
    free(faceCountByMat);

    if (level->meshCount == 0) {
        TraceLog(LOG_ERROR, "LEVEL: no drawable meshes generated");
        free(positions.d);
        free(uvs.d);
        free(normals.d);
        free(faces.d);
        return false;
    }

    level->bounds = worldBounds;
    level->triCount = faces.n;
    level->triVerts = (Vector3 *)malloc((size_t)faces.n * 3 * sizeof(Vector3));
    level->triOrder = (int *)malloc((size_t)faces.n * sizeof(int));
    Vector3 *centroids = (Vector3 *)malloc((size_t)faces.n * sizeof(Vector3));
    level->nodes = (BvhNode *)malloc((size_t)faces.n * 2 * sizeof(BvhNode));
    if (!level->triVerts || !level->triOrder || !centroids || !level->nodes) {
        TraceLog(LOG_ERROR, "LEVEL: out of memory while building collision tree");
        free(centroids);
        free_level_arrays(level);
        free(positions.d);
        free(uvs.d);
        free(normals.d);
        free(faces.d);
        return false;
    }

    for (int i = 0; i < faces.n; i++) {
        Face *f = &faces.d[i];
        for (int k = 0; k < 3; k++) {
            int idx = f->p[k];
            Vector3 p = { 0, 0, 0 };
            if (idx >= 0 && idx < positions.n) {
                Vec3f q = positions.d[idx];
                p = (Vector3){ q.x, q.y, q.z };
            }
            level->triVerts[i * 3 + k] = p;
        }
        Vector3 a = level->triVerts[i * 3 + 0];
        Vector3 b = level->triVerts[i * 3 + 1];
        Vector3 c = level->triVerts[i * 3 + 2];
        centroids[i] = (Vector3){ (a.x + b.x + c.x) / 3.0f,
                                  (a.y + b.y + c.y) / 3.0f,
                                  (a.z + b.z + c.z) / 3.0f };
        level->triOrder[i] = i;
    }

    level->nodeCount = 0;
    bvh_build(level, centroids, 0, faces.n);
    free(centroids);

    free(positions.d);
    free(uvs.d);
    free(normals.d);
    free(faces.d);

    TraceLog(LOG_INFO, "LEVEL: %d meshes, %d triangles, BVH nodes=%d, bounds=(%.1f, %.1f, %.1f)-(%.1f, %.1f, %.1f)",
             level->meshCount, level->triCount, level->nodeCount,
             level->bounds.min.x, level->bounds.min.y, level->bounds.min.z,
             level->bounds.max.x, level->bounds.max.y, level->bounds.max.z);

    level->baseHeight = compute_base_height(level);
    TraceLog(LOG_INFO, "LEVEL: base ground height=%.2f", level->baseHeight);
    level->spawn = level_find_spawn(level);
    TraceLog(LOG_INFO, "LEVEL: spawn=(%.1f, %.1f, %.1f)",
             level->spawn.x, level->spawn.y, level->spawn.z);
    return true;
}

void level_unload(Level *level) {
    if (!level) { return; }
    for (int i = 0; i < level->meshCount; i++) {
        LevelMesh *lm = &level->meshes[i];
        if (lm->hasTexture && IsTextureValid(lm->texture)) {
            UnloadTexture(lm->texture);
        }
        UnloadMesh(lm->mesh);
        if (lm->material.maps) { free(lm->material.maps); }
    }
    if (g_baseMaterialLoaded) {
        UnloadMaterial(g_baseMaterial);
        memset(&g_baseMaterial, 0, sizeof(g_baseMaterial));
        g_baseMaterialLoaded = false;
    }
    level->meshCount = 0;
    free_level_arrays(level);
}
