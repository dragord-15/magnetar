// Magnetar Raylib-style compatibility layer (partial rewrite).
// This is an independent Magnetar implementation inspired by the public
// Raylib API. It is not the original Raylib source and does not use its C code.
// Raylib project license notice (required attribution for this rewrite):
// Copyright (c) 2013-2026 Ramon Santamaria (@raysan5)
// Raylib is provided under its zlib/libpng license; see ../raylib/LICENSE.
// Altered/reimplemented source must be identified as such.
//
// Current scope: window lifecycle, frame loop, core 2D drawing, key presses,
// perspective camera, depth-tested software triangles, and 3D lines.
// GLB model loading/materials, audio, shaders, GPU resources, and other
// platforms remain out of scope for this first Magnetar port stage.

use "glb_parser.mg";
use "lib/gui_all.mg";

const int RAYLIB_KEY_ESCAPE = 27;
const int RAYLIB_KEY_SPACE = 32;
const int RAYLIB_KEY_ENTER = 13;
const int RAYLIB_KEY_RIGHT = 131;
const int RAYLIB_KEY_LEFT = 130;
const int RAYLIB_KEY_DOWN = 129;
const int RAYLIB_KEY_UP = 128;

struct RaylibColor {
    int r;
    int g;
    int b;
    int a;
}

struct RaylibVector2 {
    float x;
    float y;
}

struct RaylibVector3 {
    float x;
    float y;
    float z;
}

struct RaylibRectangle {
    float x;
    float y;
    float width;
    float height;
}

struct RaylibCamera3D {
    float position_x;
    float position_y;
    float position_z;
    float target_x;
    float target_y;
    float target_z;
    float up_x;
    float up_y;
    float up_z;
    float fovy;
    int projection;
}

struct RaylibModel {
    GlbDocument* document;
}

static int RAYLIB_OPEN = 0;
static int RAYLIB_SHOULD_CLOSE = 0;
static int* RAYLIB_KEY_PRESSED = null;
static float RAYLIB_CAM_FORWARD_X = 0.0;
static float RAYLIB_CAM_FORWARD_Y = 0.0;
static float RAYLIB_CAM_FORWARD_Z = 1.0;
static float RAYLIB_CAM_RIGHT_X = 1.0;
static float RAYLIB_CAM_RIGHT_Y = 0.0;
static float RAYLIB_CAM_RIGHT_Z = 0.0;
static float RAYLIB_CAM_UP_X = 0.0;
static float RAYLIB_CAM_UP_Y = 1.0;
static float RAYLIB_CAM_UP_Z = 0.0;
static float RAYLIB_CAM_POS_X = 0.0;
static float RAYLIB_CAM_POS_Y = 0.0;
static float RAYLIB_CAM_POS_Z = 0.0;
static float RAYLIB_CAM_FOCAL = 700.0;
static float* RAYLIB_ZBUFFER = null;
static int RAYLIB_ZBUFFER_W = 0;
static int RAYLIB_ZBUFFER_H = 0;
static bool RAYLIB_MODE_3D = false;

fn raylib_sqrt(float value) -> float {
    if (value <= 0.0) { return 0.0; }
    float x = value;
    if (x > 1.0) { x = x * 0.5; }
    for (int i = 0; i < 18; i = i + 1) { x = (x + value / x) * 0.5; }
    return x;
}

fn raylib_vec3(float x, float y, float z) -> RaylibVector3 {
    RaylibVector3 result;
    result.x = x; result.y = y; result.z = z;
    return result;
}

fn raylib_normalize3(float* x, float* y, float* z) -> void {
    float length = raylib_sqrt(*x * *x + *y * *y + *z * *z);
    if (length > 0.000001) {
        *x = *x / length; *y = *y / length; *z = *z / length;
    }
}

fn raylib_ensure_zbuffer() -> bool {
    int width = G_XRES;
    int height = G_YRES;
    if (width <= 0 || height <= 0) { return false; }
    if (RAYLIB_ZBUFFER != null && width == RAYLIB_ZBUFFER_W
        && height == RAYLIB_ZBUFFER_H) { return true; }
    float* replacement = alloc<float>(width * height);
    if (replacement == null) { return false; }
    if (RAYLIB_ZBUFFER != null) { free(RAYLIB_ZBUFFER); }
    RAYLIB_ZBUFFER = replacement;
    RAYLIB_ZBUFFER_W = width;
    RAYLIB_ZBUFFER_H = height;
    return true;
}

fn raylib_edge(float ax, float ay, float bx, float by, float px, float py) -> float {
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax);
}

fn raylib_sin(float angle) -> float {
    float pi = 3.14159265;
    while (angle > pi) { angle = angle - 6.2831853; }
    while (angle < 0.0 - pi) { angle = angle + 6.2831853; }
    float x2 = angle * angle;
    return angle * (1.0 - x2 / 6.0 + x2 * x2 / 120.0 - x2 * x2 * x2 / 5040.0);
}

fn raylib_cos(float angle) -> float {
    return raylib_sin(angle + 1.570796325);
}

fn raylib_project3(RaylibVector3 point, float* sx, float* sy, float* depth) -> bool {
    float dx = point.x - RAYLIB_CAM_POS_X;
    float dy = point.y - RAYLIB_CAM_POS_Y;
    float dz = point.z - RAYLIB_CAM_POS_Z;
    float cx = dx * RAYLIB_CAM_RIGHT_X + dy * RAYLIB_CAM_RIGHT_Y + dz * RAYLIB_CAM_RIGHT_Z;
    float cy = dx * RAYLIB_CAM_UP_X + dy * RAYLIB_CAM_UP_Y + dz * RAYLIB_CAM_UP_Z;
    float cz = dx * RAYLIB_CAM_FORWARD_X + dy * RAYLIB_CAM_FORWARD_Y + dz * RAYLIB_CAM_FORWARD_Z;
    if (cz <= 0.05) { return false; }
    *depth = cz;
    *sx = cast<float>(G_XRES) * 0.5 + cx * RAYLIB_CAM_FOCAL / cz;
    *sy = cast<float>(G_YRES) * 0.5 - cy * RAYLIB_CAM_FOCAL / cz;
    return true;
}

fn raylib_color(int r, int g, int b, int a) -> RaylibColor {
    RaylibColor color;
    color.r = r; color.g = g; color.b = b; color.a = a;
    return color;
}

fn raylib_color_pixel(RaylibColor color) -> int {
    int r = color.r; int g = color.g; int b = color.b;
    if (r < 0) { r = 0; } if (r > 255) { r = 255; }
    if (g < 0) { g = 0; } if (g > 255) { g = 255; }
    if (b < 0) { b = 0; } if (b > 255) { b = 255; }
    return gui_rgb(r, g, b);
}

fn InitWindow(int width, int height, string title) -> void {
    if (RAYLIB_OPEN == 1) { return; }
    RAYLIB_SHOULD_CLOSE = 0;
    RAYLIB_KEY_PRESSED = alloc<int>(256);
    if (RAYLIB_KEY_PRESSED == null) { return; }
    for (int i = 0; i < 256; i = i + 1) { RAYLIB_KEY_PRESSED[i] = 0; }
    if (gui_init_window(width, height, title) != 0) {
        free(RAYLIB_KEY_PRESSED);
        RAYLIB_KEY_PRESSED = null;
        return;
    }
    RAYLIB_OPEN = 1;
}

fn CloseWindow() -> void {
    if (RAYLIB_KEY_PRESSED != null) {
        free(RAYLIB_KEY_PRESSED);
        RAYLIB_KEY_PRESSED = null;
    }
    if (RAYLIB_OPEN == 1) { gui_shutdown(); }
    if (RAYLIB_ZBUFFER != null) {
        free(RAYLIB_ZBUFFER);
        RAYLIB_ZBUFFER = null;
        RAYLIB_ZBUFFER_W = 0;
        RAYLIB_ZBUFFER_H = 0;
    }
    RAYLIB_MODE_3D = false;
    RAYLIB_OPEN = 0;
    RAYLIB_SHOULD_CLOSE = 1;
}

fn WindowShouldClose() -> bool {
    if (RAYLIB_OPEN == 0) { return true; }
    gui_read_mouse();
    for (int i = 0; i < 256; i = i + 1) { RAYLIB_KEY_PRESSED[i] = 0; }
    while (gui_key_available() > 0) {
        int key = gui_key_poll();
        if (key >= 0 && key < 256) { RAYLIB_KEY_PRESSED[key] = 1; }
        if (key == RAYLIB_KEY_ESCAPE) { RAYLIB_SHOULD_CLOSE = 1; }
    }
    if (gui_close_requested() != 0) { RAYLIB_SHOULD_CLOSE = 1; }
    return RAYLIB_SHOULD_CLOSE != 0;
}

fn BeginDrawing() -> void {
}

fn EndDrawing() -> void {
    gui_present();
}

fn BeginMode3DEx(float position_x, float position_y, float position_z,
                 float target_x, float target_y, float target_z,
                 float up_x, float up_y, float up_z, float fovy) -> void {
    float fx = target_x - position_x;
    float fy = target_y - position_y;
    float fz = target_z - position_z;
    raylib_normalize3(&fx, &fy, &fz);
    float rx = fy * up_z - fz * up_y;
    float ry = fz * up_x - fx * up_z;
    float rz = fx * up_y - fy * up_x;
    raylib_normalize3(&rx, &ry, &rz);
    float ux = ry * fz - rz * fy;
    float uy = rz * fx - rx * fz;
    float uz = rx * fy - ry * fx;
    raylib_normalize3(&ux, &uy, &uz);

    RAYLIB_CAM_FORWARD_X = fx; RAYLIB_CAM_FORWARD_Y = fy; RAYLIB_CAM_FORWARD_Z = fz;
    RAYLIB_CAM_RIGHT_X = rx; RAYLIB_CAM_RIGHT_Y = ry; RAYLIB_CAM_RIGHT_Z = rz;
    RAYLIB_CAM_UP_X = ux; RAYLIB_CAM_UP_Y = uy; RAYLIB_CAM_UP_Z = uz;
    RAYLIB_CAM_POS_X = position_x;
    RAYLIB_CAM_POS_Y = position_y;
    RAYLIB_CAM_POS_Z = position_z;
    print("basis="); print(fx); print(","); print(fy); print(","); print(fz);
    print(" cam="); print(position_x); print(","); print(position_y);
    print(","); print(position_z); print(" target="); print(target_x);
    print(","); print(target_y); print(","); print(target_z); print("\n");

    if (fovy < 1.0) { fovy = 45.0; }
    if (fovy > 170.0) { fovy = 170.0; }
    float half_angle = fovy * 0.00872664626;
    float tangent = raylib_sin(half_angle) / raylib_cos(half_angle);
    if (tangent < 0.0001) { tangent = 0.0001; }
    RAYLIB_CAM_FOCAL = cast<float>(G_YRES) * 0.5 / tangent;

    RAYLIB_MODE_3D = raylib_ensure_zbuffer();
    if (RAYLIB_MODE_3D) {
        int total = RAYLIB_ZBUFFER_W * RAYLIB_ZBUFFER_H;
        for (int i = 0; i < total; i = i + 1) {
            RAYLIB_ZBUFFER[i] = 1000000000000000000000000000000.0;
        }
    }
}

fn BeginMode3D(RaylibCamera3D* camera) -> void {
    if (camera == null) { RAYLIB_MODE_3D = false; return; }
    BeginMode3DEx(camera.position_x, camera.position_y, camera.position_z,
                  camera.target_x, camera.target_y, camera.target_z,
                  camera.up_x, camera.up_y, camera.up_z, camera.fovy);
}

fn EndMode3D() -> void {
    RAYLIB_MODE_3D = false;
}

fn DrawLine3D(RaylibVector3 start, RaylibVector3 end, RaylibColor color) -> void {
    if (!RAYLIB_MODE_3D) { print("not 3d\n"); return; }
    float x0 = 0.0; float y0 = 0.0; float z0 = 0.0;
    float x1 = 0.0; float y1 = 0.0; float z1 = 0.0;
    if (!raylib_project3(start, &x0, &y0, &z0)
        || !raylib_project3(end, &x1, &y1, &z1)) { return; }
    DrawLine(cast<int>(x0), cast<int>(y0), cast<int>(x1), cast<int>(y1), color);
}

fn DrawGrid(int slices, float spacing) -> void {
    if (slices < 1) { slices = 1; }
    if (spacing <= 0.0) { spacing = 1.0; }
    RaylibColor grid_color = raylib_color(105, 115, 125, 255);
    int center_index = slices / 2;
    float extent = cast<float>(slices) * spacing * 0.5;
    for (int i = 0; i <= slices; i = i + 1) {
        float p = (cast<float>(i) - cast<float>(center_index)) * spacing;
        if (i == 0 || i == slices || i == center_index) {
            grid_color = raylib_color(130, 145, 160, 255);
        } else {
            grid_color = raylib_color(55, 65, 78, 255);
        }
        DrawLine3D(raylib_vec3(p, 0.0, 0.0 - extent),
                   raylib_vec3(p, 0.0, extent), grid_color);
        DrawLine3D(raylib_vec3(0.0 - extent, 0.0, p),
                   raylib_vec3(extent, 0.0, p), grid_color);
    }
}

fn DrawTriangle3D(RaylibVector3 v0, RaylibVector3 v1, RaylibVector3 v2,
                  RaylibColor color) -> void {
    if (!RAYLIB_MODE_3D) { return; }
    if (!raylib_ensure_zbuffer()) { return; }
    float x0 = 0.0; float y0 = 0.0; float z0 = 0.0;
    float x1 = 0.0; float y1 = 0.0; float z1 = 0.0;
    float x2 = 0.0; float y2 = 0.0; float z2 = 0.0;
    if (!raylib_project3(v0, &x0, &y0, &z0)
        || !raylib_project3(v1, &x1, &y1, &z1)
        || !raylib_project3(v2, &x2, &y2, &z2)) { print("clip tri\n"); return; }


    float area = raylib_edge(x0, y0, x1, y1, x2, y2);
    if (area == 0.0) { return; }
    float minxf = x0; if (x1 < minxf) { minxf = x1; } if (x2 < minxf) { minxf = x2; }
    float minyf = y0; if (y1 < minyf) { minyf = y1; } if (y2 < minyf) { minyf = y2; }
    float maxxf = x0; if (x1 > maxxf) { maxxf = x1; } if (x2 > maxxf) { maxxf = x2; }
    float maxyf = y0; if (y1 > maxyf) { maxyf = y1; } if (y2 > maxyf) { maxyf = y2; }
    int minx = cast<int>(minxf); int miny = cast<int>(minyf);
    int maxx = cast<int>(maxxf); int maxy = cast<int>(maxyf);
    if (minx < 0) { minx = 0; } if (miny < 0) { miny = 0; }
    if (maxx >= G_XRES) { maxx = G_XRES - 1; }
    if (maxy >= G_YRES) { maxy = G_YRES - 1; }
    if (minx > maxx || miny > maxy) { return; }

    float inverse_area = 1.0 / area;
    int base_color = raylib_color_pixel(color);
    float ax = v1.x - v0.x; float ay = v1.y - v0.y; float az = v1.z - v0.z;
    float bx = v2.x - v0.x; float by = v2.y - v0.y; float bz = v2.z - v0.z;
    float nx = ay * bz - az * by;
    float ny = az * bx - ax * bz;
    float nz = ax * by - ay * bx;
    raylib_normalize3(&nx, &ny, &nz);
    float diffuse = nx * 0.35 + ny * 0.82 + nz * 0.45;
    if (diffuse < 0.0) { diffuse = 0.0 - diffuse; }
    float illumination = 0.24 + diffuse * 0.76;
    if (illumination > 1.0) { illumination = 1.0; }
    int lit = raylib_color_pixel(raylib_color(
        cast<int>(color.r * illumination), cast<int>(color.g * illumination),
        cast<int>(color.b * illumination), color.a));

    for (int py = miny; py <= maxy; py = py + 1) {
        for (int px = minx; px <= maxx; px = px + 1) {
            float sx = cast<float>(px) + 0.5;
            float sy = cast<float>(py) + 0.5;
            float w0 = raylib_edge(x1, y1, x2, y2, sx, sy);
            float w1 = raylib_edge(x2, y2, x0, y0, sx, sy);
            float w2 = raylib_edge(x0, y0, x1, y1, sx, sy);
            int inside = 0;
            if (area > 0.0 && w0 >= 0.0 && w1 >= 0.0 && w2 >= 0.0) { inside = 1; }
            if (area < 0.0 && w0 <= 0.0 && w1 <= 0.0 && w2 <= 0.0) { inside = 1; }
            if (inside == 1) {
                float depth = (w0 * z0 + w1 * z1 + w2 * z2) * inverse_area;
                int index = py * RAYLIB_ZBUFFER_W + px;
                if (depth > 0.0 && depth < RAYLIB_ZBUFFER[index]) {
                    RAYLIB_ZBUFFER[index] = depth;
                    gui_put_pixel(px, py, lit);
                }
            }
        }
    }
}

fn LoadModel(string file_name) -> RaylibModel* {
    GlbDocument* document = glb_load(file_name);
    if (document == null || !document.valid) {
        print("Raylib-style LoadModel: failed to load ");
        print(file_name);
        if (document != null) { print(" : "); print(document.error); }
        print("\n");
        if (document != null) { glb_free(document); }
        return null;
    }
    glb_compute_world_matrices(document);
    RaylibModel* model = new RaylibModel;
    if (model == null) {
        glb_free(document);
        return null;
    }
    model.document = document;
    return model;
}

fn UnloadModel(RaylibModel* model) -> void {
    if (model == null) { return; }
    if (model.document != null) { glb_free(model.document); }
    free(model);
}

fn raylib_model_vertex(GlbVertex* source, GlbNode* node,
                      float scale, RaylibVector3 offset) -> RaylibVector3 {
    float x = source.position_x;
    float y = source.position_y;
    float z = source.position_z;
    float wx = x; float wy = y; float wz = z;
    if (node != null && node.has_world_matrix && node.world_matrix != null) {
        glb_mat4_transform_point(node.world_matrix, x, y, z, &wx, &wy, &wz);
    } else if (node != null) {
        glb_transform_point_by_node(node, x, y, z, &wx, &wy, &wz);
    }
    return raylib_vec3(wx * scale + offset.x,
                       wy * scale + offset.y,
                       wz * scale + offset.z);
}

fn raylib_draw_model_primitive(GlbDocument* document, GlbPrimitive* primitive,
                               GlbNode* node, float scale,
                               RaylibVector3 offset, RaylibColor tint) -> void {
    if (primitive == null) { return; }
    if (!primitive.decoded && !glb_decode_primitive(document, primitive)) { return; }
    if (primitive.vertices == null || primitive.indices == null
        || primitive.index_count < 3) { return; }
    if (primitive.mode != GLB_MODE_TRIANGLES
        && primitive.mode != GLB_MODE_TRIANGLE_STRIP
        && primitive.mode != GLB_MODE_TRIANGLE_FAN) { return; }

    RaylibColor material_color = tint;
    if (primitive.material >= 0 && primitive.material < document.material_count
        && document.materials != null) {
        GlbMaterial* material = document.materials
            + primitive.material * sizeof(GlbMaterial);
        material_color.r = cast<int>(material.base_color_r * tint.r);
        material_color.g = cast<int>(material.base_color_g * tint.g);
        material_color.b = cast<int>(material.base_color_b * tint.b);
        material_color.a = cast<int>(material.base_color_a * tint.a / 255);
    }

    int triangle_count = primitive.index_count - 2;
    for (int triangle = 0; triangle < triangle_count; triangle = triangle + 1) {
        int i0 = 0; int i1 = 0; int i2 = 0;
        if (primitive.mode == GLB_MODE_TRIANGLES) {
            int base = triangle * 3;
            if (base + 2 >= primitive.index_count) { break; }
            i0 = primitive.indices[base];
            i1 = primitive.indices[base + 1];
            i2 = primitive.indices[base + 2];
        } else if (primitive.mode == GLB_MODE_TRIANGLE_FAN) {
            i0 = primitive.indices[0];
            i1 = primitive.indices[triangle + 1];
            i2 = primitive.indices[triangle + 2];
        } else {
            i0 = primitive.indices[triangle];
            i1 = primitive.indices[triangle + 1];
            i2 = primitive.indices[triangle + 2];
            if (triangle - (triangle / 2) * 2 == 1) {
                int swap = i0; i0 = i1; i1 = swap;
            }
        }
        if (i0 < 0 || i1 < 0 || i2 < 0
            || i0 >= primitive.vertex_count
            || i1 >= primitive.vertex_count
            || i2 >= primitive.vertex_count) { continue; }
        GlbVertex* a = primitive.vertices + i0 * sizeof(GlbVertex);
        GlbVertex* b = primitive.vertices + i1 * sizeof(GlbVertex);
        GlbVertex* c = primitive.vertices + i2 * sizeof(GlbVertex);
        RaylibVector3 v0 = raylib_model_vertex(a, node, scale, offset);
        RaylibVector3 v1 = raylib_model_vertex(b, node, scale, offset);
        RaylibVector3 v2 = raylib_model_vertex(c, node, scale, offset);
        DrawTriangle3D(v0, v1, v2, material_color);
    }
}

fn DrawModel(RaylibModel* model, RaylibVector3 position, float scale,
             RaylibColor tint) -> void {
    if (!RAYLIB_MODE_3D || model == null || model.document == null) { return; }
    GlbDocument* document = model.document;
    if (document.node_count > 0 && document.nodes != null) {
        for (int n = 0; n < document.node_count; n = n + 1) {
            GlbNode* node = document.nodes + n * sizeof(GlbNode);
            if (node.mesh < 0 || node.mesh >= document.mesh_count) { continue; }
            GlbMesh* mesh = document.meshes + node.mesh * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
                raylib_draw_model_primitive(document, primitive, node,
                                            scale, position, tint);
            }
        }
        return;
    }
    for (int m = 0; m < document.mesh_count; m = m + 1) {
        GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
        for (int p = 0; p < mesh.primitive_count; p = p + 1) {
            GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
            raylib_draw_model_primitive(document, primitive, null,
                                        scale, position, tint);
        }
    }
}

fn ClearBackground(RaylibColor color) -> void {
    gui_clear(raylib_color_pixel(color));
}

fn DrawPixel(int pos_x, int pos_y, RaylibColor color) -> void {
    gui_put_pixel(pos_x, pos_y, raylib_color_pixel(color));
}

fn DrawLine(int start_x, int start_y, int end_x, int end_y,
            RaylibColor color) -> void {
    int x = start_x; int y = start_y;
    int dx = end_x - start_x; if (dx < 0) { dx = 0 - dx; }
    int sx = -1; if (start_x < end_x) { sx = 1; }
    int dy = end_y - start_y; if (dy < 0) { dy = 0 - dy; }
    int sy = -1; if (start_y < end_y) { sy = 1; }
    int error = dx - dy;
    int pixel = raylib_color_pixel(color);
    while (true) {
        gui_put_pixel(x, y, pixel);
        if (x == end_x && y == end_y) { break; }
        int twice_error = error * 2;
        if (twice_error > (0 - dy)) { error = error - dy; x = x + sx; }
        if (twice_error < dx) { error = error + dx; y = y + sy; }
    }
}

fn DrawRectangle(int pos_x, int pos_y, int width, int height,
                 RaylibColor color) -> void {
    gui_fill_rect(pos_x, pos_y, width, height, raylib_color_pixel(color));
}

fn DrawRectangleLines(int pos_x, int pos_y, int width, int height,
                      RaylibColor color) -> void {
    gui_draw_rect(pos_x, pos_y, width, height, raylib_color_pixel(color));
}

fn DrawCircle(int center_x, int center_y, int radius,
              RaylibColor color) -> void {
    gui_fill_circle(center_x, center_y, radius, raylib_color_pixel(color));
}

fn DrawText(string text, int pos_x, int pos_y, int font_size,
            RaylibColor color) -> void {
    int scale = font_size / 8;
    if (scale < 1) { scale = 1; }
    gui_draw_text(pos_x, pos_y, text, raylib_color_pixel(color),
                  gui_rgb(0, 0, 0), scale);
}

fn IsKeyPressed(int key) -> bool {
    if (RAYLIB_KEY_PRESSED == null || key < 0 || key >= 256) { return false; }
    return RAYLIB_KEY_PRESSED[key] != 0;
}

fn GetScreenWidth() -> int { return G_XRES; }
fn GetScreenHeight() -> int { return G_YRES; }

