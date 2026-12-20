#include "raylib.h"

int main(void)
{
    // 1. تهيئة النافذة الرسومية
    const int screenWidth = 1280;
    const int screenHeight = 720;
    InitWindow(screenWidth, screenHeight, "عرض خريطة GLB - Raylib");

    // 2. إعداد الكاميرا ثلاثية الأبعاد
    Camera3D camera = { 0 };
    camera.position = (Vector3){ 0.0f, 2.0f, 5.0f };    // موقع الكاميرا الابتدائي (x, y, z)
    camera.target = (Vector3){ 0.0f, 2.0f, 0.0f };      // النقطة التي تنظر إليها الكاميرا
    camera.up = (Vector3){ 0.0f, 1.0f, 0.0f };          // اتجاه الأعلى
    camera.fovy = 60.0f;                                // زاوية الرؤية
    camera.projection = CAMERA_PERSPECTIVE;             // نوع العرض (منظور ثلاثي الأبعاد)

    // 3. تحميل ملف الخريطة بصيغة GLB
    // تأكد من وضع ملفك في نفس مجلد المشروع وتغيير الاسم هنا
    Model mapModel = LoadModel("Overgrownmodel.fbx");

    // إخفاء مؤشر الفأرة وتثبيته داخل النافذة للتحكم في النظر بحرية
    DisableCursor();

    SetTargetFPS(60); // تحديد عدد الإطارات في الثانية

    // 4. حلقة اللعبة الرئيسية (Main Game Loop)
    while (!WindowShouldClose())
    {
        // تحديث حركة الكاميرا:
        // يدعم وضع CAMERA_FIRST_PERSON تلقائياً التنقل بمفاتيح (W, A, S, D) أو الأسهم
        // وتحريك الرأس بالفأرة
        UpdateCamera(&camera, CAMERA_FIRST_PERSON);

        // (اختياري) إضافة أزرار للصعود والهبوط عمودياً مثل الطيران
        if (IsKeyDown(KEY_SPACE)) {
            camera.position.y += 0.1f;
            camera.target.y += 0.1f;
        }
        if (IsKeyDown(KEY_LEFT_CONTROL)) {
            camera.position.y -= 0.1f;
            camera.target.y -= 0.1f;
        }

        // 5. بدء الرسم
        BeginDrawing();
            ClearBackground(RAYWHITE); // لون الخلفية

            BeginMode3D(camera);
                // رسم الخريطة في نقطة الأصل (0, 0, 0) وبحجمها الطبيعي (1.0f)
                DrawModel(mapModel, (Vector3){ 0.0f, 0.0f, 0.0f }, 1.0f, WHITE);
                
                // رسم شبكة أرضية للمساعدة في تحديد الأبعاد (يمكنك حذفها لاحقاً)
                DrawGrid(20, 1.0f);
            EndMode3D();

            // تعليمات على الشاشة للمستخدم
            DrawRectangle(10, 10, 310, 85, Fade(SKYBLUE, 0.7f));
            DrawText(" cotrole map  :", 20, 20, 18, DARKBLUE);
            DrawText("- W, A, S, D:  move  ", 20, 45, 14, BLACK);
            DrawText("Space/Ctrl: ", 20, 65, 14, BLACK);

        EndDrawing();
    }

    // 6. تنظيف الذاكرة وإغلاق البرنامج
    UnloadModel(mapModel); // تحرير المجسم من الذاكرة
    CloseWindow();         // إغلاق النافذة

    return 0;
}
