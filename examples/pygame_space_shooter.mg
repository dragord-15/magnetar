// ============================================================================
// examples/pygame_space_shooter.mg — Neon Starfighter Arcade (lib/pygame.mg)
// Build: ./magc examples/pygame_space_shooter.mg -o build/space_shooter
// Run:   ./build/space_shooter
// Controls: Arrow keys / WASD to move, SPACE to shoot, P to pause, R restart, ESC quit
// ============================================================================

use "pygame.mg";

static const int W = 800;
static const int H = 600;
static const int MAX_STARS = 72;

fn draw_ship(Surface* screen, int cx, int cy, int col, int cam_x, int cam_y) -> void {
    int sx = cx - cam_x;
    int sy = cy - cam_y;
    // Outer wing body
    pg_draw_triangle(screen, sx, sy - 18, sx - 18, sy + 14, sx + 18, sy + 14, col, 0);
    // Wing accents
    pg_draw_triangle(screen, sx, sy - 12, sx - 10, sy + 10, sx + 10, sy + 10, PG_NAVY, 0);
    // Glowing cockpit
    pg_draw_circle(screen, sx, sy - 2, 4, PG_WHITE, 0);
    pg_draw_line(screen, sx - 18, sy + 14, sx - 18, sy + 4, PG_ORANGE, 2);
    pg_draw_line(screen, sx + 18, sy + 14, sx + 18, sy + 4, PG_ORANGE, 2);
}

fn draw_enemy(Surface* screen, Sprite* e, int cam_x, int cam_y) -> void {
    int cx = e.rect.x + e.rect.w / 2 - cam_x;
    int cy = e.rect.y + e.rect.h / 2 - cam_y;
    int r = e.rect.w / 2;
    if (e.tag == 2) {
        // Armored cruiser (hexagon-like diamond + core)
        pg_draw_rounded_rect(screen, cx - r, cy - r + 4, r * 2, r * 2 - 8, 6, e.color, 0);
        pg_draw_rounded_rect(screen, cx - r, cy - r + 4, r * 2, r * 2 - 8, 6, PG_WHITE, 1);
        pg_draw_circle(screen, cx, cy, 5, PG_YELLOW, 0);
    } else {
        // Scout fighter (inverted triangle)
        pg_draw_triangle(screen, cx, cy + r, cx - r, cy - r, cx + r, cy - r, e.color, 0);
        pg_draw_circle(screen, cx, cy - 2, 3, PG_WHITE, 0);
    }
}

fn main() -> int {
    pg_init();
    Surface* screen = pg_display_set_mode(W, H, "Magnetar Pygame // NEON STARFIGHTER");
    if (screen == null) {
        print("Display init failed: "); print_str(pg_get_error()); print("\n");
        return 1;
    }

    Clock clock = pg_clock();
    Font hud_font = pg_font(1);
    Font title_font = pg_font_ex(2, 2, 1);

    // Synthesize retro arcade sound effects
    Sound sfx_laser = pg_sfx_laser();
    Sound sfx_boom  = pg_sfx_explosion();
    Sound sfx_hit   = pg_sfx_hit();
    Sound sfx_wave  = pg_sfx_powerup();

    // Parallax starfield (parallel arrays for Magnetar pointer-array safety)
    float* star_x     = alloc<float>(MAX_STARS);
    float* star_y     = alloc<float>(MAX_STARS);
    float* star_speed = alloc<float>(MAX_STARS);
    int*   star_color = alloc<int>(MAX_STARS);
    int si = 0;
    while (si < MAX_STARS) {
        star_x[si] = pg_randfloat(0.0, W as float);
        star_y[si] = pg_randfloat(0.0, H as float);
        int layer = pg_randint(1, 3);
        star_speed[si] = (layer * 55) as float;
        if (layer == 1) { star_color[si] = PG_DARKGRAY; }
        else if (layer == 2) { star_color[si] = PG_LIGHTGRAY; }
        else { star_color[si] = PG_CYAN; }
        si = si + 1;
    }

    ParticleSystem* particles = pg_particles_new(0.0);
    Camera2D cam = pg_camera(W, H);
    SpriteGroup* bullets = pg_group_new();
    SpriteGroup* enemies = pg_group_new();

    float px = (W / 2) as float;
    float py = (H - 70) as float;
    int score = 0;
    int high_score = 0;
    int lives = 3;
    int wave = 1;
    static int boss_spawned = 0;
    int fire_cd = 0;
    int spawn_cd = 400;
    int invuln_ms = 0;
    int paused = 0;
    int game_over = 0;
    bool running = true;
    Event ev;

    while (running) {
        int dt_ms = clock.tick(60);
        float dt = pg_clock_dt_sec(&clock);

        pg_event_pump();
        if (pg_quit_requested()) { running = false; }

        while (pg_event_poll(&ev)) {
            if (ev.type == PG_QUIT) { running = false; }
            if (ev.type == PG_KEYDOWN) {
                if (ev.key == K_ESCAPE) { running = false; }
                if (ev.key == K_p && game_over == 0) { paused = 1 - paused; }
                if (ev.key == K_r && game_over == 1) {
                    // Reset game
                    bullets.clear();
                    enemies.clear();
                    px = (W / 2) as float;
                    py = (H - 70) as float;
                    score = 0;
                    lives = 3;
                    wave = 1;
                    game_over = 0;
                    invuln_ms = 1000;
                }
            }
        }

        if (paused == 0) {
            // Update starfield
            si = 0;
            while (si < MAX_STARS) {
                star_y[si] = star_y[si] + star_speed[si] * dt;
                if (star_y[si] >= (H as float)) {
                    star_y[si] = 0.0;
                    star_x[si] = pg_randfloat(0.0, W as float);
                }
                si = si + 1;
            }

            pg_camera_update(&cam, dt_ms);
            pg_particles_update(particles, dt_ms);

            if (game_over == 0) {
                // Player movement (continuous held keys)
                float speed = 340.0;
                float vx = 0.0;
                float vy = 0.0;
                if (pg_key_down(K_LEFT) || pg_key_down(K_a))  { vx = vx - 1.0; }
                if (pg_key_down(K_RIGHT) || pg_key_down(K_d)) { vx = vx + 1.0; }
                if (pg_key_down(K_UP) || pg_key_down(K_w))    { vy = vy - 1.0; }
                if (pg_key_down(K_DOWN) || pg_key_down(K_s))  { vy = vy + 1.0; }
                if (vx != 0.0 && vy != 0.0) {
                    vx = vx * 0.7071;
                    vy = vy * 0.7071;
                }
                px = pg_fclamp(px + vx * speed * dt, 24.0, (W - 24) as float);
                py = pg_fclamp(py + vy * speed * dt, 40.0, (H - 28) as float);

                // Engine exhaust trail
                if (pg_randint(0, 1) == 0) {
                    pg_particles_emit(particles, px + pg_randfloat(-4.0, 4.0), py + 16.0,
                                      pg_randfloat(-20.0, 20.0), pg_randfloat(90.0, 160.0),
                                      220, 3, PG_ORANGE);
                }

                // Shooting
                if (fire_cd > 0) { fire_cd = fire_cd - dt_ms; }
                if ((pg_key_down(K_SPACE) || pg_mouse_pressed(PG_BUTTON_LEFT)) && fire_cd <= 0) {
                    Sprite* b1 = pg_sprite_rect((px as int) - 10, (py as int) - 18, 4, 14, PG_CYAN);
                    Sprite* b2 = pg_sprite_rect((px as int) + 6,  (py as int) - 18, 4, 14, PG_CYAN);
                    b1.vy = -560.0;
                    b2.vy = -560.0;
                    bullets.add(b1);
                    bullets.add(b2);
                    fire_cd = 140;
                    sfx_laser.play();
                }

                // Spawn enemies
                spawn_cd = spawn_cd - dt_ms;
                if (spawn_cd <= 0) {
                    int ex = pg_randint(30, W - 60);
                    int kind = 1;
                    if (pg_randint(1, 5) == 1) { kind = 2; }
                    int sz = 26;
                    int col = PG_CRIMSON;
                    // New level logic
                if (wave % 5 == 0 && !boss_spawned) {
                    // Spawn boss
                    int boss_x = W / 2 - 50;
                    int boss_y = -80;
                    Sprite* boss = pg_sprite_rect(boss_x, boss_y, 100, 80, PG_PURPLE);
                    boss.tag = 3;
                    boss.radius = 20;
                    boss.vy = 60.0;
                    boss.vx = pg_randfloat(-40.0, 40.0);
                    enemies.add(boss);
                    boss_spawned = 1;
                }
                // Increase enemy speed each wave
                float base_spd = 110.0;
                float spd = base_spd + (wave - 1) * 15.0 as float;
                if (spawn_cd > 200) { spawn_cd = 200; }
                    if (kind == 2) {
                        sz = 36;
                        col = PG_PURPLE;
                        spd = spd * 0.72;
                    }
                    Sprite* e = pg_sprite_rect(ex, -40, sz, sz, col);
                    e.vy = spd;
                    e.vx = pg_randfloat(-45.0, 45.0);
                    e.tag = kind;
                    enemies.add(e);
                    int interval = 900 - wave * 70;
                    if (interval < 240) { interval = 240; }
                    spawn_cd = interval;
                }

                // Update bullets & enemies
                pg_group_update_dt(bullets, dt);
                pg_group_update_dt(enemies, dt);

                // Bounce enemies off side walls & kill offscreen
                int ei = 0;
                while (ei < enemies.count) {
                    Sprite* e = enemies.items[ei];
                    if (e != null && e.alive == 1) {
                        if (e.rect.x < 10 || e.rect.x + e.rect.w > W - 10) {
                            e.vx = 0.0 - e.vx;
                        }
                        if (e.rect.y > H + 40) { e.kill(); }
                    }
                    ei = ei + 1;
                }
                int bi = 0;
                while (bi < bullets.count) {
                    Sprite* b = bullets.items[bi];
                    if (b != null && b.rect.y < -20) { b.kill(); }
                    bi = bi + 1;
                }

                // Bullet vs Enemy collisions
                bi = 0;
                while (bi < bullets.count) {
                    Sprite* b = bullets.items[bi];
                    if (b != null && b.alive == 1) {
                        Sprite* hit = pg_sprite_collide_group(b, enemies, true);
                        if (hit != null) {
                            b.kill();
                            score = score + 100 * hit.tag;
                            if (score > high_score) { high_score = score; }
                            int new_wave = 1 + score / 1500;
                            if (new_wave > wave) {
                                wave = new_wave;
                                sfx_wave.play();
                            } else {
                                sfx_boom.play();
                            }
                            pg_particles_burst(particles, (hit.rect.x + hit.rect.w / 2) as float,
                                               (hit.rect.y + hit.rect.h / 2) as float,
                                               22, 220.0, 480, PG_YELLOW);
                            pg_camera_shake(&cam, 5.0, 120);
                        }
                    }
                    bi = bi + 1;
                }

                // Enemy vs Player collisions
                if (invuln_ms > 0) { invuln_ms = invuln_ms - dt_ms; }
                Rect pbox = pg_rect_from_center(px as int, py as int, 24, 24);
                ei = 0;
                while (ei < enemies.count) {
                    Sprite* e = enemies.items[ei];
                    if (e != null && e.alive == 1 && invuln_ms <= 0) {
                        if (pg_sprite_collides_rect(e, &pbox)) {
                            e.kill();
                            lives = lives - 1;
                            invuln_ms = 1400;
                            sfx_hit.play();
                            pg_particles_burst(particles, px, py, 32, 260.0, 600, PG_RED);
                            pg_camera_shake(&cam, 10.0, 260);
                            if (lives <= 0) { game_over = 1; }
                        }
                    }
                    ei = ei + 1;
                }

                bullets.prune();
                enemies.prune();
            }
        }

        // ─── Render ──────────────────────────────────────────────────────────
        int ox = cam.offx();
        int oy = cam.offy();
        pg_draw_gradient_v(screen, 0, 0, W, H, pg_rgb(4, 6, 16), pg_rgb(12, 18, 38));

        // Stars
        si = 0;
        while (si < MAX_STARS) {
            pg_draw_pixel(screen, (star_x[si] as int) - ox / 3, (star_y[si] as int) - oy / 3, star_color[si]);
            si = si + 1;
        }

        // Bullets
        pg_group_draw_cam(bullets, screen, ox, oy);

        // Enemies
        int ei2 = 0;
        while (ei2 < enemies.count) {
            Sprite* e = enemies.items[ei2];
            if (e != null && e.alive == 1) { draw_enemy(screen, e, ox, oy); }
            ei2 = ei2 + 1;
        }

        // Particles
        pg_particles_draw(particles, screen, ox, oy);

        // Player (blinks while invulnerable)
        if (game_over == 0) {
            if (invuln_ms <= 0 || (invuln_ms / 100) % 2 == 0) {
                draw_ship(screen, px as int, py as int, PG_CYAN, ox, oy);
            }
        }

        // HUD Bar
        pg_draw_rect_alpha(screen, 0, 0, W, 34, pg_rgb(6, 10, 22), 200);
        pg_draw_line(screen, 0, 34, W, 34, PG_CYAN, 1);
        pg_font_draw(&hud_font, screen, "SCORE:", 16, 9, PG_LIGHTGRAY);
        pg_font_draw(&hud_font, screen, pg_int_to_str(score), 72, 9, PG_GOLD);
        pg_font_draw(&hud_font, screen, "BEST:", 170, 9, PG_LIGHTGRAY);
        pg_font_draw(&hud_font, screen, pg_int_to_str(high_score), 218, 9, PG_CYAN);
        pg_font_draw(&hud_font, screen, "WAVE:", 330, 9, PG_LIGHTGRAY);
        pg_font_draw(&hud_font, screen, pg_int_to_str(wave), 378, 9, PG_GREEN);
        pg_font_draw(&hud_font, screen, "LIVES:", 460, 9, PG_LIGHTGRAY);
        int li = 0;
        while (li < lives) {
            pg_draw_circle(screen, 524 + li * 20, 17, 6, PG_RED, 0);
            li = li + 1;
        }
        pg_font_draw(&hud_font, screen, "FPS:", W - 86, 9, PG_LIGHTGRAY);
        pg_font_draw(&hud_font, screen, pg_int_to_str(clock.fps() as int), W - 46, 9, PG_LIME);

        if (paused == 1 && game_over == 0) {
            pg_draw_rect_alpha(screen, 220, 240, 360, 100, PG_BLACK, 190);
            pg_draw_rounded_rect(screen, 220, 240, 360, 100, 10, PG_CYAN, 2);
            pg_font_draw_centered(&title_font, screen, "PAUSED", W / 2, 265, PG_CYAN);
            pg_font_draw_centered(&hud_font, screen, "Press P to resume", W / 2, 308, PG_WHITE);
        }

        if (game_over == 1) {
            pg_draw_rect_alpha(screen, 190, 210, 420, 160, PG_BLACK, 210);
            pg_draw_rounded_rect(screen, 190, 210, 420, 160, 12, PG_RED, 2);
            pg_font_draw_centered(&title_font, screen, "GAME OVER", W / 2, 238, PG_RED);
            pg_font_draw_centered(&hud_font, screen, "Press R to Play Again or ESC to Quit", W / 2, 315, PG_WHITE);
        }

        pg_display_flip();
    }

    free(star_x);
    free(star_y);
    free(star_speed);
    free(star_color);
    pg_sound_free(&sfx_laser);
    pg_sound_free(&sfx_boom);
    pg_sound_free(&sfx_hit);
    pg_sound_free(&sfx_wave);
    pg_particles_free(particles);
    pg_group_free(bullets);
    pg_group_free(enemies);
    pg_quit();
    return 0;
}
