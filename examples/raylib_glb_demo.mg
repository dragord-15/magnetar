// Raylib-style 3D model demo implemented with the Magnetar software backend.
// Build: ./magc examples/raylib_glb_demo.mg -o /tmp/raylib_glb_demo
// Run:   /tmp/raylib_glb_demo [model.glb] [--once]
use "lib/raylib.mg";

extern fn sleep_ms(int ms) -> void;

fn main(int argc, char** argv) -> int {
    string file_name = "FanghHa_Building_Blende.glb";
    int once = 0;
    if (argc > 1) { file_name = argv[1]; }
    if (argc > 2 && str_equals(argv[2], "--once")) { once = 1; }

    InitWindow(800, 600, "Magnetar Raylib-style GLB");
    if (GetScreenWidth() <= 0) {
        print("Raylib-style window initialization failed\n");
        return 1;
    }
    RaylibModel* model = LoadModel(file_name);
    if (model == null) {
        DrawText("Unable to load GLB model", 16, 16, 18,
                 raylib_color(255, 120, 120, 255));
        EndDrawing();
        CloseWindow();
        return 1;
    }

    glb_compute_bounds(model.document);
    print("bounds="); print(model.document.bounds_min_x); print(",");
    print(model.document.bounds_max_x); print(" | ");
    print(model.document.bounds_min_y); print(",");
    print(model.document.bounds_max_y); print(" | ");
    print(model.document.bounds_min_z); print(",");
    print(model.document.bounds_max_z); print("\n");
    float min_x = model.document.bounds_min_x;
    float min_y = model.document.bounds_min_y;
    float min_z = model.document.bounds_min_z;
    float max_x = model.document.bounds_max_x;
    float max_y = model.document.bounds_max_y;
    float max_z = model.document.bounds_max_z;
    float center_x = (min_x + max_x) * 0.5;
    float center_y = (min_y + max_y) * 0.5;
    float center_z = (min_z + max_z) * 0.5;
    float span_x = max_x - min_x;
    float span_y = max_y - min_y;
    float span_z = max_z - min_z;
    float span = span_x;
    if (span_y > span) { span = span_y; }
    if (span_z > span) { span = span_z; }
    if (span < 0.01) { span = 1.0; }
    float radius = span * 0.8660254;

    float camera_x = center_x + radius * 0.9;
    float camera_y = center_y + radius * 0.75;
    float camera_z = center_z + radius * 0.9;

    int frame = 0;
    while (!WindowShouldClose()) {
        BeginDrawing();
        ClearBackground(raylib_color(15, 22, 35, 255));
        BeginMode3DEx(camera_x, camera_y, camera_z,
                      center_x, center_y, center_z,
                      0.0, 1.0, 0.0, 45.0);
        DrawTriangle3D(raylib_vec3(center_x - 10.0, center_y, center_z),
                       raylib_vec3(center_x + 10.0, center_y, center_z),
                       raylib_vec3(center_x, center_y + 10.0, center_z),
                       raylib_color(255, 0, 255, 255));
        DrawModel(model, raylib_vec3(0.0, 0.0, 0.0), 1.0,
                  raylib_color(255, 255, 255, 255));
        EndMode3D();
        DrawText("Raylib-style software 3D | ESC closes",
                 14, 14, 16, raylib_color(235, 241, 248, 255));
        EndDrawing();
        if (once == 1) { gui_save_ppm("/tmp/raylib_glb_demo.ppm"); }
        frame = frame + 1;
        if (once == 1 || frame >= 1) {
            if (once == 1) { break; }
            sleep_ms(16);
        }
    }

    UnloadModel(model);
    CloseWindow();
    return 0;
}
