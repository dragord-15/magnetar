// ============================================================================
// Simple GLB map viewer test (software rasterizer).
// Build: ./magc test_glb_view.mg -o /tmp/test_glb_view
// Run:   /tmp/test_glb_view [path.glb] [--once] [--decode] [--hold] [--lazy]
//
// Usage:
//   ./magc test_glb.mg -o /tmp/magnetar_glb_debug
//   /tmp/magnetar_glb_debug [path.glb] [--lazy] [--decode] [--bounds]
//
// ============================================================================

use "glb_parser.mg";
use "lib/gui_all.mg";

extern fn sleep_ms(int ms) -> void;

const int W = 960;
const int H = 640;
const int TRI_BUDGET = 30000;
const int TRIS_PER_PRIM = 120;

fn has_flag(int argc, char** argv, string flag) -> bool {
    for (int i = 1; i < argc; i = i + 1) {
        if (str_equals(argv[i], flag)) { return true; }
    }
    return false;
}

fn pick_path(int argc, char** argv) -> string {
    for (int i = 1; i < argc; i = i + 1) {
        if (!str_equals(argv[i], "--lazy") && !str_equals(argv[i], "--decode")
            && !str_equals(argv[i], "--once") && !str_equals(argv[i], "--hold")
            && !str_equals(argv[i], "--bounds")) {
            return argv[i];
        }
    }
    return "FanghHa_Building_Blende.glb";
}

fn absf(float v) -> float { if (v < 0.0) { return 0.0 - v; } return v; }
fn minf(float a, float b) -> float { if (a < b) { return a; } return b; }
fn maxf(float a, float b) -> float { if (a > b) { return a; } return b; }
fn clampi(int v, int lo, int hi) -> int { if (v < lo) { return lo; } if (v > hi) { return hi; } return v; }
fn clampf(float v, float lo, float hi) -> float { if (v < lo) { return lo; } if (v > hi) { return v; } return v; }

fn sinf(float x) -> float {
    float pi = 3.14159265;
    float two = 6.2831853;
    while (x > pi) { x = x - two; }
    while (x < 0.0 - pi) { x = x + two; }
    float x2 = x * x;
    return x - (x2 * x) / 6.0 + (x2 * x2 * x) / 120.0 - (x2 * x2 * x2 * x) / 5040.0;
}
fn cosf(float x) -> float {
    float pi = 3.14159265;
    float two = 6.2831853;
    while (x > pi) { x = x - two; }
    while (x < 0.0 - pi) { x = x + two; }
    float x2 = x * x;
    return 1.0 - x2 / 2.0 + (x2 * x2) / 24.0 - (x2 * x2 * x2) / 720.0;
}

fn edgef(float ax, float ay, float bx, float by, float px, float py) -> float {
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax);
}

fn depth_get(int pixel) -> float {
    return DEPTH_BUF[pixel];
}
fn depth_set(int pixel, float value) -> void {
    DEPTH_BUF[pixel] = value;
}
fn clear_depth() -> void {
    int total = W * H;
    int i = 0;
    while (i < total) {
        depth_set(i, 1000000.0);
        i = i + 1;
    }
}

fn color_for(GlbDocument* doc, GlbPrimitive* prim, int seed) -> int {
    if (prim.material >= 0 && prim.material < doc.material_count && doc.materials != null) {
        GlbMaterial* mat = doc.materials + prim.material * sizeof(GlbMaterial);
        int r = clampi(cast<int>(mat.base_color_r * 255.0), 30, 255);
        int g = clampi(cast<int>(mat.base_color_g * 255.0), 30, 255);
        int b = clampi(cast<int>(mat.base_color_b * 255.0), 30, 255);
        return gui_rgb(r, g, b);
    }
    int m = seed - (seed / 5) * 5;
    if (m == 0) { return gui_rgb(90, 160, 235); }
    if (m == 1) { return gui_rgb(110, 190, 150); }
    if (m == 2) { return gui_rgb(225, 165, 95); }
    if (m == 3) { return gui_rgb(185, 130, 220); }
    return gui_rgb(220, 120, 120);
}

fn shade(int color, int num, int den) -> int {
    if (den <= 0) { den = 1; }
    if (num < 0) { num = 0; }
    if (num > den) { num = den; }
    int r = color / 65536;
    int g = (color / 256) - r * 256;
    int b = color - (color / 256) * 256;
    r = r * num / den;
    g = g * num / den;
    b = b * num / den;
    return gui_rgb(r, g, b);
}

fn transform_point(GlbNode* node, GlbVertex* v,
                   float* ox, float* oy, float* oz) -> void {
    float x = v.position_x;
    float y = v.position_y;
    float z = v.position_z;
    if (node == null) {
        *ox = x; *oy = y; *oz = z;
        return;
    }
    if (node.has_world_matrix && node.world_matrix != null) {
        float* m = node.world_matrix;
        *ox = m[0] * x + m[4] * y + m[8] * z + m[12];
        *oy = m[1] * x + m[5] * y + m[9] * z + m[13];
        *oz = m[2] * x + m[6] * y + m[10] * z + m[14];
        return;
    }
    if (node.has_matrix && node.matrix != null) {
        float* m = node.matrix;
        *ox = m[0] * x + m[4] * y + m[8] * z + m[12];
        *oy = m[1] * x + m[5] * y + m[9] * z + m[13];
        *oz = m[2] * x + m[6] * y + m[10] * z + m[14];
        return;
    }
    x = x * node.scale_x;
    y = y * node.scale_y;
    z = z * node.scale_z;
    float qx = node.rotation_x; float qy = node.rotation_y; float qz = node.rotation_z; float qw = node.rotation_w;
    float ix = qw * x + qy * z - qz * y;
    float iy = qw * y + qz * x - qx * z;
    float iz = qw * z + qx * y - qy * x;
    float iw = 0.0 - qx * x - qy * y - qz * z;
    float rx = ix * qw + iw * (0.0 - qx) + iy * (0.0 - qz) - iz * (0.0 - qy);
    float ry = iy * qw + iw * (0.0 - qy) + iz * (0.0 - qz) - ix * (0.0 - qz);
    float rz = iz * qw + iw * (0.0 - qz) + ix * (0.0 - qy) - iy * (0.0 - qx);
    *ox = rx + node.translation_x;
    *oy = ry + node.translation_y;
    *oz = rz + node.translation_z;
}

fn project_point(float wx, float wy, float wz,
                 float cx, float cy, float cz, float scale,
                 float yaw_c, float yaw_s, float pitch_c, float pitch_s,
                 float* sx, float* sy, float* sz) -> int {
    float x = (wx - cx) * scale;
    float y = (wy - cy) * scale;
    float z = (wz - cz) * scale;
    float x1 = x * yaw_c + z * yaw_s;
    float z1 = (0.0 - x) * yaw_s + z * yaw_c;
    float y2 = y * pitch_c - z1 * pitch_s;
    float z2 = y * pitch_s + z1 * pitch_c;
    float cam_z = z2 + 10.0;
    if (cam_z <= 0.2) { return 0; }
    *sz = cam_z;
    *sx = cast<float>(W / 2) + x1 * 520.0 / cam_z;
    *sy = cast<float>(H / 2) - y2 * 520.0 / cam_z;
    return 1;
}

fn draw_tri(float x0, float y0, float z0,
            float x1, float y1, float z1,
            float x2, float y2, float z2,
            int color) -> void {
    float area = edgef(x0, y0, x1, y1, x2, y2);
    if (area == 0.0) { return; }
    // Render both windings (Y-flip in projection can invert winding).

    int min_x = cast<int>(minf(x0, minf(x1, x2)));
    int max_x = cast<int>(maxf(x0, maxf(x1, x2))) + 1;
    int min_y = cast<int>(minf(y0, minf(y1, y2)));
    int max_y = cast<int>(maxf(y0, maxf(y1, y2))) + 1;
    if (max_x < 0 || max_y < 0 || min_x >= W || min_y >= H) { return; }
    min_x = clampi(min_x, 0, W - 1);
    max_x = clampi(max_x, 0, W - 1);
    min_y = clampi(min_y, 0, H - 1);
    max_y = clampi(max_y, 0, H - 1);

    float inv = 1.0 / area;
    int y = min_y;
    while (y <= max_y) {
        int x = min_x;
        while (x <= max_x) {
            float px = cast<float>(x) + 0.5;
            float py = cast<float>(y) + 0.5;
            float w0 = edgef(x1, y1, x2, y2, px, py);
            float w1 = edgef(x2, y2, x0, y0, px, py);
            float w2 = edgef(x0, y0, x1, y1, px, py);
            int inside = 0;
            if (area > 0.0) {
                if (w0 >= 0.0 && w1 >= 0.0 && w2 >= 0.0) { inside = 1; }
            } else {
                if (w0 <= 0.0 && w1 <= 0.0 && w2 <= 0.0) { inside = 1; }
            }
            if (inside == 1) {
                G_DEPTH_TESTED = G_DEPTH_TESTED + 1;
                float z = (w0 * z0 + w1 * z1 + w2 * z2) * inv;
                int pixel = y * W + x;
                float oldz = depth_get(pixel);
                if (z > 0.0 && z < oldz) {
                    depth_set(pixel, z);
                    gui_put_pixel(x, y, color);
                    G_WRITTEN_PIXELS = G_WRITTEN_PIXELS + 1;
                }
            }
            x = x + 1;
        }
        y = y + 1;
    }
}

fn render_prim(GlbDocument* doc, GlbMesh* mesh, GlbPrimitive* prim, GlbNode* node,
               int seed,
               float cx, float cy, float cz, float scale,
               float yaw_c, float yaw_s, float pitch_c, float pitch_s,
               int* budget) -> void {
    if (prim == null || !prim.decoded || prim.vertices == null || prim.indices == null) { return; }
    if (prim.index_count < 3) { return; }
    if (prim.mode != GLB_MODE_TRIANGLES && prim.mode != GLB_MODE_TRIANGLE_STRIP && prim.mode != GLB_MODE_TRIANGLE_FAN) { return; }

    int base = color_for(doc, prim, seed);
    base = shade(base, 82 + (seed - (seed / 4) * 4) * 4, 100);

    int tri_total = prim.index_count / 3;
    if (prim.mode == GLB_MODE_TRIANGLE_STRIP || prim.mode == GLB_MODE_TRIANGLE_FAN) {
        tri_total = prim.index_count - 2;
    }
    if (tri_total <= 0) { return; }
    int stride = 1;
    if (tri_total > TRIS_PER_PRIM) { stride = tri_total / TRIS_PER_PRIM + 1; }

    int t = 0;
    int tri_num = 0;
    while (t + 2 < prim.index_count && *budget > 0) {
        int i0 = 0; int i1 = 0; int i2 = 0;
        if (prim.mode == GLB_MODE_TRIANGLES) {
            i0 = prim.indices[t]; i1 = prim.indices[t + 1]; i2 = prim.indices[t + 2];
            t = t + 3;
        } else if (prim.mode == GLB_MODE_TRIANGLE_STRIP) {
            i0 = prim.indices[t]; i1 = prim.indices[t + 1]; i2 = prim.indices[t + 2];
            if ((tri_num - (tri_num / 2) * 2) == 1) { int sw = i0; i0 = i1; i1 = sw; }
            t = t + 1;
        } else {
            i0 = prim.indices[0]; i1 = prim.indices[t + 1]; i2 = prim.indices[t + 2];
            t = t + 1;
        }

        if ((tri_num - (tri_num / stride) * stride) == 0) {
            if (i0 >= 0 && i1 >= 0 && i2 >= 0 && i0 < prim.vertex_count && i1 < prim.vertex_count && i2 < prim.vertex_count) {
                GlbVertex* v0 = prim.vertices + i0 * sizeof(GlbVertex);
                GlbVertex* v1 = prim.vertices + i1 * sizeof(GlbVertex);
                GlbVertex* v2 = prim.vertices + i2 * sizeof(GlbVertex);
                float wx0 = 0.0; float wy0 = 0.0; float wz0 = 0.0;
                float wx1 = 0.0; float wy1 = 0.0; float wz1 = 0.0;
                float wx2 = 0.0; float wy2 = 0.0; float wz2 = 0.0;
                transform_point(node, v0, &wx0, &wy0, &wz0);
                transform_point(node, v1, &wx1, &wy1, &wz1);
                transform_point(node, v2, &wx2, &wy2, &wz2);
                float sx0 = 0.0; float sy0 = 0.0; float sz0 = 0.0;
                float sx1 = 0.0; float sy1 = 0.0; float sz1 = 0.0;
                float sx2 = 0.0; float sy2 = 0.0; float sz2 = 0.0;
                int ok0 = project_point(wx0, wy0, wz0, cx, cy, cz, scale, yaw_c, yaw_s, pitch_c, pitch_s, &sx0, &sy0, &sz0);
                int ok1 = project_point(wx1, wy1, wz1, cx, cy, cz, scale, yaw_c, yaw_s, pitch_c, pitch_s, &sx1, &sy1, &sz1);
                int ok2 = project_point(wx2, wy2, wz2, cx, cy, cz, scale, yaw_c, yaw_s, pitch_c, pitch_s, &sx2, &sy2, &sz2);
                *budget = *budget - 1;
                if (ok0 == 1 && ok1 == 1 && ok2 == 1) {
                    float ux = sx1 - sx0; float uy = sy1 - sy0;
                    float vx = sx2 - sx0; float vy = sy2 - sy0;
                    float nz = ux * vy - uy * vx;
                    int light = 75;
                    if (nz < 0.0) { light = 88; }
                    int c = shade(base, light, 100);
                    draw_tri(sx0, sy0, sz0, sx1, sy1, sz1, sx2, sy2, sz2, c);
                }
            } else {
                *budget = *budget - 1;
            }
        }
        tri_num = tri_num + 1;
    }
}

fn render_doc(GlbDocument* doc,
              float cx, float cy, float cz, float scale,
              float yaw, float pitch) -> int {
    float yaw_c = cosf(yaw);
    float yaw_s = sinf(yaw);
    float pitch_c = cosf(pitch);
    float pitch_s = sinf(pitch);
    int budget = TRI_BUDGET;
    int seed = 0;

    if (doc.node_count > 0 && doc.nodes != null) {
        for (int n = 0; n < doc.node_count && budget > 0; n = n + 1) {
            GlbNode* node = doc.nodes + n * sizeof(GlbNode);
            if (node.mesh < 0 || node.mesh >= doc.mesh_count) { continue; }
            GlbMesh* mesh = doc.meshes + node.mesh * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count && budget > 0; p = p + 1) {
                GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
                render_prim(doc, mesh, prim, node, seed, cx, cy, cz, scale,
                            yaw_c, yaw_s, pitch_c, pitch_s, &budget);
                seed = seed + 1;
            }
        }
    } else {
        for (int m = 0; m < doc.mesh_count && budget > 0; m = m + 1) {
            GlbMesh* mesh = doc.meshes + m * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count && budget > 0; p = p + 1) {
                GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
                render_prim(doc, mesh, prim, null, seed, cx, cy, cz, scale,
                            yaw_c, yaw_s, pitch_c, pitch_s, &budget);
                seed = seed + 1;
            }
        }
    }
    return TRI_BUDGET - budget;
}

fn dump_frame_ppm(string path) -> void {
    int fd = sys_open(path, 577, 420); // O_WRONLY|O_CREAT|O_TRUNC, 0644
    if (fd < 0) {
        print("WARN: cannot write frame dump: "); print(path); print("\n");
        return;
    }
    sys_write(fd, cast<char*>("P6\n"), 3);
    char* num = alloc<char>(16);
    int n = W;
    int pos = 0;
    if (n == 0) { *(num+pos)=cast<char>(48); pos=pos+1; }
    else {
        char* tmp = alloc<char>(16);
        int t = 0;
        while (n > 0) { *(tmp+t) = cast<char>(48 + (n - (n/10)*10)); t=t+1; n=n/10; }
        int k = t-1; while (k>=0) { *(num+pos)=*(tmp+k); pos=pos+1; k=k-1; }
        free(tmp);
    }
    sys_write(fd, num, pos);
    sys_write(fd, cast<char*>(" "), 1);
    n = H; pos = 0;
    if (n == 0) { *(num+pos)=cast<char>(48); pos=pos+1; }
    else {
        char* tmp2 = alloc<char>(16);
        int t = 0;
        while (n > 0) { *(tmp2+t) = cast<char>(48 + (n - (n/10)*10)); t=t+1; n=n/10; }
        int k = t-1; while (k>=0) { *(num+pos)=*(tmp2+k); pos=pos+1; k=k-1; }
        free(tmp2);
    }
    sys_write(fd, num, pos);
    sys_write(fd, cast<char*>("\n255\n"), 5);

    int y = 0;
    int non_bg = 0;
    char* row = alloc<char>(W * 3);
    while (y < H) {
        int x = 0;
        while (x < W) {
            int pixel_idx = y * W + x;
            char* fb = cast<char*>(G_DRAW) + pixel_idx * 4;
            int b = cast<int>(*(fb + 0)) & 255;
            int g = cast<int>(*(fb + 1)) & 255;
            int r = cast<int>(*(fb + 2)) & 255;
            *(row + x * 3 + 0) = cast<char>(r);
            *(row + x * 3 + 1) = cast<char>(g);
            *(row + x * 3 + 2) = cast<char>(b);
            if (!(r == 14 && g == 20 && b == 30)) { non_bg = non_bg + 1; }
            x = x + 1;
        }
        sys_write(fd, row, W * 3);
        y = y + 1;
    }
    free(row);
    free(num);
    sys_close(fd);
    print("Frame dumped: "); print(path);
    print("  non-bg pixels="); print(non_bg); print("\n");
}

fn main(int argc, char** argv) -> int {
    string path = pick_path(argc, argv);
    bool lazy = has_flag(argc, argv, "--lazy");
    bool do_decode = has_flag(argc, argv, "--decode");
    int once = 0;
    int hold = 0;
    for (int ai = 1; ai < argc; ai = ai + 1) {
        if (str_equals(argv[ai], "--once")) { once = 1; }
        if (str_equals(argv[ai], "--hold")) { hold = 1; }
    }

    print("Loading GLB: ");
    print(path);
    if (lazy) { print(" (lazy)"); }
    print("\n");
    GlbDocument* doc = glb_load_ex(path, lazy);
    if (doc == null || !doc.valid) {
        print("ERROR: ");
        if (doc != null) { print(doc.error); }
        print("\n");
        if (doc != null) { glb_free(doc); }
        return 1;
    }
    if (doc.node_count > 0) { glb_compute_world_matrices(doc); }
    glb_print_summary(doc);

    if (do_decode) {
        int decoded_now = glb_decode_primitives(doc);
        print("decode_primitives(): decoded_now=");
        print(decoded_now);
        print(" total_decoded=");
        print(doc.decoded_primitive_count);
        print(" undecoded=");
        print(doc.undecoded_primitive_count);
        print("\n");
    }

    bool has_bounds = glb_compute_bounds(doc);
    if (!has_bounds) {
        print("ERROR: no bounds/geometry\n");
        glb_free(doc);
        return 1;
    }
    float cx = (doc.bounds_min_x + doc.bounds_max_x) * 0.5;
    float cy = (doc.bounds_min_y + doc.bounds_max_y) * 0.5;
    float cz = (doc.bounds_min_z + doc.bounds_max_z) * 0.5;
    float sx = doc.bounds_max_x - doc.bounds_min_x;
    float sy = doc.bounds_max_y - doc.bounds_min_y;
    float sz = doc.bounds_max_z - doc.bounds_min_z;
    float span = maxf(sx, maxf(sy, sz));
    if (span < 0.001) { span = 1.0; }
    float scale = 7.5 / span;
    print("Bounds center=("); print(cx); print(","); print(cy); print(","); print(cz); print(") span="); print(span); print("\n");
    {
        int done = 0;
        for (int m = 0; m < doc.mesh_count && done == 0; m = m + 1) {
            GlbMesh* mesh = doc.meshes + m * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count && done == 0; p = p + 1) {
                GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
                if (prim.decoded && prim.vertex_count > 0 && prim.vertices != null) {
                    GlbVertex* v = prim.vertices;
                    float wx=0.0; float wy=0.0; float wz=0.0;
                    transform_point(null, v, &wx,&wy,&wz);
                    float sx0=0.0; float sy0=0.0; float sz0=0.0;
                    float yaw_c = cosf(0.6); float yaw_s = sinf(0.6);
                    float pitch_c = cosf(-0.45); float pitch_s = sinf(-0.45);
                    int okp = project_point(wx,wy,wz,cx,cy,cz,scale,yaw_c,yaw_s,pitch_c,pitch_s,&sx0,&sy0,&sz0);
                    print("Diag vertex0 world=("); print(wx); print(","); print(wy); print(","); print(wz); print(")\n");
                    print("Diag vertex0 screen=("); print(sx0); print(","); print(sy0); print(","); print(sz0); print(") ok="); print(okp); print("\n");
                    done = 1;
                }
            }
        }
    }

    if (gui_init_window(W, H, "Magnetar GLB Map Viewer") < 0) {
        print("ERROR: gui init failed\n");
        glb_free(doc);
        return 1;
    }

    DEPTH_BUF = alloc<float>(W * H);
    if (DEPTH_BUF == null) {
        print("ERROR: no depth buffer\n");
        glb_free(doc);
        return 1;
    }

    float yaw = 1.2;
    float pitch = -0.65;
    float move_speed = 0.5;
    float look_speed = 0.02;
    int frame = 0;
    print("Rendering...\n");
    while (gui_close_requested() == 0) {
        gui_read_mouse();
        while (gui_key_available() > 0) {
            int key = gui_key_poll();
            if (key == 27) {
                free(DEPTH_BUF); DEPTH_BUF = null;
                glb_free(doc);
                gui_shutdown();
                return 0;
            }
            if (key == 130 || key == 97) { yaw = yaw - look_speed; }
            if (key == 131 || key == 100) { yaw = yaw + look_speed; }
            if (key == 128 || key == 119) { pitch = clampf(pitch - look_speed, -1.2, 0.2); }
            if (key == 129 || key == 115) { pitch = clampf(pitch + look_speed, -1.2, 0.2); }
            if (key == 114) { yaw = 1.2; pitch = 0.0; } // Reset camera
            if (key == 119) { cx = cx + move_sdices[t], primitive.indices[t + 1],
                                        center_x, center_y, center_z, scale,
                                        yaw_cos, yaw_sin, pitch_cos, pitch_sin,
                                        color, texture, budget);
            }
            triangle_number = triangle_number + 1;
        }
        return;
    }

    int t = 0;
    while (t + 2 < primitive.index_count && *budget > 0) {
        int ia = primitive.indices[t];
        int ib = primitive.indices[t + 1];
        int ic = primitive.indices[t + 2];
        if (primitive.mode == GLB_MODE_TRIANGLES) {
            t = t + 2;
        } else if (triangle_number - (triangle_number / 2) * 2 == 1) {
            int swap = ia;
            ia = ib;
            ib = swap;
        }
        if (triangle_number - (triangle_number / sample_stride) * sample_stride == 0) {
            render_triangle_indices(primitive, node, ia, ib, ic,
                                    center_x, center_y, center_z, scale,
                                    yaw_cos, yaw_sin, pitch_cos, pitch_sin,
                                    color, texture, budget);
        }
        triangle_number = triangle_number + 1;
        t = t + 1;
    }
}

fn render_document(GlbDocument* document,
                   float center_x, float center_y, float center_z, float scale,
                   float yaw, float pitch) -> int {
    float yaw_cos = cosf(yaw);
    float yaw_sin = sinf(yaw);
    float pitch_cos = cosf(pitch);
    float pitch_sin = sinf(pitch);
    int budget = GLB_VIEW_TRIANGLE_BUDGET;
    int