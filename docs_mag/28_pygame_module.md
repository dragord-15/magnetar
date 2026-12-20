# 28 — مكتبة تطوير الألعاب `lib/pygame.mg` (Pygame لـ Magnetar)

مكتبة شاملة ومتكاملة لصنع الألعاب ثنائية الأبعاد بلغة **Magnetar** بأسلوب **Pygame** في بايثون، مبنية بالكامل فوق استدعاءات النظام المباشرة (Linux syscalls + X11/DRM/FB) **بدون `libc`** وبدون أي مكتبات خارجية.

---

## 1. المكونات الرئيسية

| القسم | أبرز الدوال والبنى | الوظيفة |
|------|---------------------|---------|
| **النواة والعرض** | `pg_init`, `pg_quit`, `pg_display_set_mode`, `pg_display_flip` | فتح نافذة اللعبة وعرض الإطارات بسلاسة 60 FPS |
| **الأسطح (`Surface`)** | `pg_surface`, `pg_surface_alpha`, `.fill()`, `.blit()`, `.colorkey()`, `.alpha()` | الرسم في الذاكرة (Offscreen) ونسخ الرسوميات والشفافية |
| **الأشكال الهندسية** | `pg_draw_rect`, `pg_draw_circle`, `pg_draw_rounded_rect`, `pg_draw_line`, `pg_draw_aaline`, `pg_draw_polygon`, `pg_draw_triangle`, `pg_draw_arc`, `pg_draw_gradient_v` | رسم جميع الأشكال مع دعم السماكة والشفافية والـ Clipping |
| **الأحداث والإدخال** | `pg_event_pump`, `pg_event_poll`, `pg_key_down`, `pg_key_just_pressed`, `pg_mouse_x/y`, `pg_mouse_pressed` | قراءة الأحداث (`PG_QUIT`, `PG_KEYDOWN`, `PG_KEYUP`, الماوس والعجلة) ومعرفة المفاتيح المضغوطة باستمرار (`K_UP`, `K_w`, `K_SPACE`...) |
| **الزمن ومعدل الإطارات** | `Clock` (`tick`, `dt`, `fps`), `pg_time_get_ticks` | توقيت دقيق بالنانو ثانية عبر `sys_clock_gettime` وحساب `dt` |
| **الرياضيات والهندسة** | `Vector2`, `Rect`, `pg_randint`, `pg_randfloat`, `pg_sin_deg`, `pg_cos_deg`, `pg_atan2` | حسابات المتجهات والمستطيلات والتصادمات (`colliderect`, `collidepoint`) |
| **الصور والتحويلات** | `pg_image_load`, `pg_image_save`, `pg_transform_scale`, `pg_transform_flip`, `pg_transform_rotate` | تحميل وحفظ صور PNG/BMP/TGA مع التكبير والقلب والتدوير |
| **النصوص والخطوط** | `Font`, `pg_font`, `pg_font_render`, `pg_font_draw`, `pg_draw_text` | رسم النصوص على الشاشة أو تحويلها لـ `Surface*` |
| **الصوت والمؤثرات** | `Sound`, `pg_sfx_jump`, `pg_sfx_coin`, `pg_sfx_laser`, `pg_sfx_explosion`, `pg_sound_sweep` | مؤثرات صوتية فورية غير حاجبة (Non-blocking) للألعاب |
| **محرك الألعاب** | `Sprite`, `SpriteGroup`, `Camera2D`, `ParticleSystem`, `Tilemap` | إدارة الكائنات، المجموعات، الكاميرا مع الاهتزاز، الجزيئات، وخرائط البلاط |

---

## 2. هيكل حلقة اللعبة القياسي (Game Loop)

```magnetar
use "pygame.mg";

fn main() -> int {
    pg_init();
    Surface* screen = pg_display_set_mode(800, 600, "My Game");
    Clock clock = pg_clock();
    Event ev;
    bool running = true;

    while (running) {
        clock.tick(60);
        float dt = pg_clock_dt_sec(&clock);

        pg_event_pump();
        if (pg_quit_requested()) { running = false; }
        while (pg_event_poll(&ev)) {
            if (ev.type == PG_QUIT) { running = false; }
            if (ev.type == PG_KEYDOWN && ev.key == K_ESCAPE) { running = false; }
        }

        // تحديث منطق اللعبة باستخدام dt و pg_key_down(...)
        // ...

        // الرسم
        screen.fill(PG_NAVY);
        pg_draw_text(screen, 20, 20, "FPS:", PG_WHITE, 1);
        pg_draw_text(screen, 60, 20, pg_int_to_str(clock.fps() as int), PG_LIME, 1);
        pg_display_flip();
    }

    pg_quit();
    return 0;
}
```

---

## 3. أمثلة جاهزة للتشغيل

1. **لعبة الفضاء (`examples/pygame_space_shooter.mg`)**:
   ```bash
   ./magc examples/pygame_space_shooter.mg -o build/space_shooter && ./build/space_shooter
   ```
2. **لعبة المنصات (`examples/pygame_platformer.mg`)**:
   ```bash
   ./magc examples/pygame_platformer.mg -o build/platformer && ./build/platformer
   ```
3. **الاختبار الشامل (`examples/test_pygame.mg`)**:
   ```bash
   ./magc examples/test_pygame.mg -o build/test_pygame && ./build/test_pygame
   ```
