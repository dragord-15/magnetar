// ============================================================================
// examples/test_pygame.mg — Self-contained verification test for lib/pygame.mg
// Build: ./magc examples/test_pygame.mg -o build/test_pygame && ./build/test_pygame
// ============================================================================

use "pygame.mg";

fn assert_ok(bool cond, string label) -> void {
    if (!cond) {
        print("FAIL: "); print(label); print("\n");
        sys_exit(1);
    }
}

fn main() -> int {
    assert_ok(pg_init() == 0, "pg_init");

    // 1. Vector2 & Math
    Vector2 v = pg_vec2(3.0, 4.0);
    assert_ok(v.length() > 4.99 && v.length() < 5.01, "Vector2.length");
    v.normalize();
    assert_ok(v.length() > 0.99 && v.length() < 1.01, "Vector2.normalize");

    // 2. Rect collision & containment
    Rect r1 = pg_rect(10, 10, 40, 40);
    Rect r2 = pg_rect(30, 30, 40, 40);
    Rect r3 = pg_rect(100, 100, 20, 20);
    assert_ok(r1.colliderect(&r2), "Rect.colliderect overlap");
    assert_ok(!r1.colliderect(&r3), "Rect.colliderect disjoint");
    assert_ok(r1.collidepoint(25, 25), "Rect.collidepoint");
    r1.translate(100, 100);
    assert_ok(r1.colliderect(&r3), "Rect.translate");

    // 3. Surface, Drawing, Colorkey & Blit
    Surface* canvas = pg_surface(128, 128);
    canvas.fill(PG_NAVY);
    assert_ok(canvas.getat(5, 5) == pg_rgba(16, 24, 46, 255), "Surface.fill");

    pg_draw_circle(canvas, 64, 64, 20, PG_RED, 0);
    assert_ok((canvas.getat(64, 64) & 0xFFFFFF) == PG_RED, "pg_draw_circle");
    pg_draw_rounded_rect(canvas, 10, 10, 50, 30, 6, PG_CYAN, 2);
    pg_draw_triangle(canvas, 90, 10, 120, 40, 70, 50, PG_GREEN, 0);

    Surface* badge = pg_surface(16, 16);
    badge.fill(PG_MAGENTA);
    badge.colorkey(PG_MAGENTA);
    badge.fillrect(4, 4, 8, 8, PG_GOLD);
    canvas.blit(badge, 2, 2);
    assert_ok((canvas.getat(2, 2) & 0xFFFFFF) != PG_MAGENTA, "colorkey skipped");
    assert_ok((canvas.getat(6, 6) & 0xFFFFFF) == PG_GOLD, "colorkey blitted fg");

    // 4. Transforms & Font
    Surface* scaled = pg_transform_scale(badge, 32, 32);
    assert_ok(scaled.w == 32 && scaled.h == 32, "pg_transform_scale");
    Surface* rot = pg_transform_rotate(badge, 45.0);
    assert_ok(rot.w >= 20 && rot.h >= 20, "pg_transform_rotate");
    Font f = pg_font(1);
    Surface* label = pg_font_render(&f, "OK", PG_WHITE, -1);
    assert_ok(label.w == 16 && label.h == 16, "pg_font_render");
    canvas.blit(label, 20, 90);

    // 5. PNG roundtrip
    assert_ok(pg_image_save(canvas, "/tmp/test_pygame_out.png"), "pg_image_save");
    Surface* loaded = pg_image_load("/tmp/test_pygame_out.png");
    assert_ok(loaded != null && loaded.w == 128 && loaded.h == 128, "pg_image_load");

    // 6. Clock, Sprites, Particles & Tilemap
    Clock clk = pg_clock();
    int dt = clk.tick(60);
    assert_ok(dt >= 1, "Clock.tick");

    SpriteGroup* grp = pg_group_new();
    Sprite* hero = pg_sprite_rect(10, 10, 20, 20, PG_GREEN);
    Sprite* coin = pg_sprite_circle(20, 20, 8, PG_GOLD);
    Rect box_hit = pg_rect(15, 15, 10, 10);
    Rect box_miss = pg_rect(200, 200, 10, 10);
    assert_ok(pg_sprite_collides_rect(hero, &box_hit), "pg_sprite_collides_rect hit");
    assert_ok(hero.collidesrect(&box_hit), "Sprite.collidesrect hit");
    assert_ok(!pg_sprite_collides_rect(hero, &box_miss), "pg_sprite_collides_rect miss");

    grp.add(hero);
    grp.add(coin);
    Sprite* hit = pg_sprite_collide_group(hero, grp, true);
    assert_ok(hit == coin && coin.alive == 0, "pg_sprite_collide_group");
    grp.prune();
    assert_ok(grp.count == 1, "SpriteGroup.prune");

    Camera2D cam = pg_camera(128, 128);
    cam.follow(100.0, 100.0, 0.5);
    cam.clamp(256, 256);
    pg_camera_shake(&cam, 4.0, 100);
    pg_camera_update(&cam, 16);
    int ox = cam.offx();
    int oy = cam.offy();

    ParticleSystem* ps = pg_particles_new(100.0);
    ps.burst(40.0, 40.0, 16, 100.0, 300, PG_ORANGE);
    ps.update(16);

    Tilemap* tm = pg_tilemap(8, 8, 16, 16);
    tm.setcolor(1, PG_GREEN);
    tm.set(2, 2, 1);
    Rect probe = pg_rect(34, 34, 10, 10);
    assert_ok(tm.collides(&probe), "Tilemap.collides");

    pg_draw_gradient_v(canvas, 0, 0, 128, 128, PG_BLACK, PG_NAVY);
    tm.draw(canvas, ox, oy);
    grp.drawcam(canvas, ox, oy);
    ps.draw(canvas, ox, oy);
    float dt_s = pg_clock_dt_sec(&clk);
    assert_ok(dt_s > 0.0, "pg_clock_dt_sec");

    Sound sfx = pg_sfx_coin();
    assert_ok(sfx.valid == 1 && sfx.duration_ms > 50, "pg_sfx_coin");
    pg_sound_free(&sfx);

    pg_tilemap_free(tm);
    pg_particles_free(ps);
    pg_group_free(grp);
    free(hero);
    free(coin);
    pg_surface_free(canvas);
    pg_surface_free(badge);
    pg_surface_free(scaled);
    pg_surface_free(rot);
    pg_surface_free(label);
    pg_surface_free(loaded);
    pg_quit();

    print("test_pygame: ALL PASSED\n");
    return 0;
}
