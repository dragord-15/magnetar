// Small runnable smoke example for the Magnetar Raylib-style core layer.
use "lib/raylib.mg";

fn main() -> int {
    InitWindow(800, 600, "Raylib-style Magnetar core");
    if (GetScreenWidth() <= 0) { return 1; }

    RaylibColor navy = raylib_color(15, 24, 42, 255);
    RaylibColor cyan = raylib_color(56, 210, 220, 255);
    RaylibColor white = raylib_color(240, 245, 250, 255);
    int frame = 0;
    while (!WindowShouldClose()) {
        BeginDrawing();
        ClearBackground(navy);
        DrawRectangle(300, 210, 200, 130, cyan);
        DrawRectangleLines(300, 210, 200, 130, white);
        DrawCircle(400, 275, 34, white);
        DrawText("Magnetar Raylib core", 16, 16, 20, white);
        DrawText("ESC closes the window", 16, 42, 14, cyan);
        EndDrawing();
        frame = frame + 1;
        if (frame >= 1) { break; }
    }

    CloseWindow();
    return 0;
}
