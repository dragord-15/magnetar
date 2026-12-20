// ============================================================================
// examples/pygame_platformer.mg — 2D Scrolling Platformer (lib/pygame.mg)
// Build: ./magc examples/pygame_platformer.mg -o build/platformer
// Run:   ./build/platformer
// Controls: A/D or Left/Right to run, SPACE/W/Up to jump, R reset, ESC quit
// ============================================================================

use "pygame.mg";

static const int SCR_W = 800;
static const int SCR_H = 480;
static const int TILE  = 32;
static const int MAP_W = 48;
static const int MAP_H = 15;

fn build_level(Tilemap* tm, SpriteGroup* coins, int* start_x, int* start_y) -> void {
    coins.clear();
    int y = 0;
    while (y < MAP_H) {
        int x = 0;
        while (x < MAP_W) { tm.set(x, y, 0); x = x + 1; }
        y = y + 1;
    }

    // Ground with gaps
    int x = 0;
    while (x < MAP_W) {
        if ((x >= 12 && x <= 14) || (x >= 26 && x <= 28)) {
            // Pit gap
        } else {
            tm.set(x, 13, 1);
            tm.set(x, 14, 2);
        }
        x = x + 1;
    }
    // Boundary walls
    y = 0;
    while (y < MAP_H) {
        tm.set(0, y, 2);
        tm.set(MAP_W - 1, y, 2);
        y = y + 1;
    }

    // Platforms
    int p1 = 6; while (p1 <= 9) { tm.set(p1, 10, 3); p1 = p1 + 1; }
    int p2 = 11; while (p2 <= 15) { tm.set(p2, 8, 3); p2 = p2 + 1; }
    int p3 = 18; while (p3 <= 22) { tm.set(p3, 10, 3); p3 = p3 + 1; }
    int p4 = 25; while (p4 <= 29) { tm.set(p4, 9, 3); p4 = p4 + 1; }
    int p5 = 32; while (p5 <= 37) { tm.set(p5, 7, 3); p5 = p5 + 1; }
    int p6 = 40; while (p6 <= 44) { tm.set(p6, 10, 3); p6 = p6 + 1; }

    // Spawn collectible coins
    int cx[10] = {7, 8, 12, 13, 19, 20, 27, 34, 35, 42};
    int cy[10] = {9, 9, 7, 7, 9, 9, 8, 6, 6, 9};
    int i = 0;
    while (i < 10) {
        Sprite* c = pg_sprite_circle(cx[i] * TILE + 16, cy[i] * TILE + 16, 9, PG_GOLD);
        coins.add(c);
        i = i + 1;
    }

    *start_x = 3 * TILE;
    *start_y = 11 * TILE;
}

fn main() -> int {
    pg_init();
    Surface* screen = pg_display_set_mode(SCR_W, SCR_H, "Magnetar Pygame // PIXEL RUNNER");
    if (screen == null) { return 1; }

    Clock clock = pg_clock();
    Font font = pg_font(1);
    Font big_font = pg_font_ex(2, 2, 1);

    Sound sfx_jump = pg_sfx_jump();
    Sound sfx_coin = pg_sfx_coin();
    Sound sfx_win  = pg_sfx_powerup();

    Tilemap* tm = pg_tilemap(MAP_W, MAP_H, TILE, TILE);
    tm.setcolor(1, pg_rgb(56, 168, 92));   // Grass top
    tm.setcolor(2, pg_rgb(92, 68, 52));    // Earth / wall
    tm.setcolor(3, pg_rgb(200, 140, 64));  // Floating platform

    SpriteGroup* coins = pg_group_new();
    ParticleSystem* ps = pg_particles_new(420.0);
    Camera2D cam = pg_camera(SCR_W, SCR_H);

    int sx = 0; int sy = 0;
    build_level(tm, coins, &sx, &sy);

    float px = sx as float;
    float py = sy as float;
    float vx = 0.0;
    float vy = 0.0;
    int pw = 24;
    int ph = 30;
    bool on_ground = false;
    int score = 0;
    int total_coins = coins.count;
    int won = 0;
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
                if (ev.key == K_r) {
                    build_level(tm, coins, &sx, &sy);
                    px = sx as float; py = sy as float;
                    vx = 0.0; vy = 0.0;
                    score = 0; won = 0;
                }
                if ((ev.key == K_SPACE || ev.key == K_UP || ev.key == K_w) && on_ground && won == 0) {
                    vy = -490.0;
                    on_ground = false;
                    sfx_jump.play();
                    pg_particles_burst(ps, px + 12.0, py + (ph as float), 10, 90.0, 280, PG_LIGHTGRAY);
                }
            }
        }

        if (won == 0) {
            float dir_x = 0.0;
            if (pg_key_down(K_LEFT) || pg_key_down(K_a))  { dir_x = dir_x - 1.0; }
            if (pg_key_down(K_RIGHT) || pg_key_down(K_d)) { dir_x = dir_x + 1.0; }
            vx = dir_x * 240.0;
            vy = vy + 1200.0 * dt;
            if (vy > 680.0) { vy = 680.0; }

            // Separate X collision
            float next_x = px + vx * dt;
            Rect rx = pg_rect(next_x as int, py as int, pw, ph);
            if (!tm.collides(&rx)) {
                px = next_x;
            } else {
                vx = 0.0;
            }

            // Separate Y collision
            float next_y = py + vy * dt;
            Rect ry = pg_rect(px as int, next_y as int, pw, ph);
            on_ground = false;
            if (!tm.collides(&ry)) {
                py = next_y;
            } else {
                if (vy > 0.0) {
                    int bottom_tile = ((next_y as int) + ph - 1) / TILE;
                    py = (bottom_tile * TILE - ph) as float;
                    on_ground = true;
                }
                vy = 0.0;
            }

            // Respawn if fell in pit
            if ((py as int) > MAP_H * TILE + 40) {
                px = sx as float;
                py = sy as float;
                vx = 0.0; vy = 0.0;
                pg_camera_shake(&cam, 6.0, 200);
            }

            // Collect coins
            Rect pbox = pg_rect(px as int, py as int, pw, ph);
            int ci = 0;
            while (ci < coins.count) {
                Sprite* c = coins.items[ci];
                if (c != null && c.alive == 1 && pg_sprite_collides_rect(c, &pbox)) {
                    c.kill();
                    score = score + 1;
                    pg_particles_burst(ps, c.fx + 8.0, c.fy + 8.0, 16, 150.0, 380, PG_GOLD);
                    if (score >= total_coins) {
                        won = 1;
                        sfx_win.play();
                    } else {
                        sfx_coin.play();
                    }
                }
                ci = ci + 1;
            }
            coins.prune();
        }

        pg_particles_update(ps, dt_ms);
        pg_camera_update(&cam, dt_ms);
        cam.follow(px + 12.0, py + 15.0, 0.14);
        cam.clamp(MAP_W * TILE, MAP_H * TILE);

        int ox = cam.offx();
        int oy = cam.offy();

        // Sky gradient
        pg_draw_gradient_v(screen, 0, 0, SCR_W, SCR_H, pg_rgb(18, 28, 56), pg_rgb(44, 78, 128));

        // Tilemap + coins + particles
        tm.draw(screen, ox, oy);
        coins.drawcam(screen, ox, oy);
        ps.draw(screen, ox, oy);

        // Player character
        int psx = (px as int) - ox;
        int psy = (py as int) - oy;
        pg_draw_rounded_rect(screen, psx, psy, pw, ph, 5, PG_CYAN, 0);
        pg_draw_rect_xy(screen, psx + 5, psy + 7, 5, 5, PG_NAVY, 0);
        pg_draw_rect_xy(screen, psx + 14, psy + 7, 5, 5, PG_NAVY, 0);

        // HUD
        pg_draw_rect_alpha(screen, 10, 10, 290, 30, PG_BLACK, 180);
        pg_font_draw(&font, screen, "COINS:", 20, 17, PG_LIGHTGRAY);
        pg_font_draw(&font, screen, pg_int_to_str(score), 74, 17, PG_GOLD);
        pg_font_draw(&font, screen, "/", 98, 17, PG_LIGHTGRAY);
        pg_font_draw(&font, screen, pg_int_to_str(total_coins), 110, 17, PG_GOLD);
        pg_font_draw(&font, screen, "FPS:", 170, 17, PG_LIGHTGRAY);
        pg_font_draw(&font, screen, pg_int_to_str(clock.fps() as int), 210, 17, PG_LIME);

        if (won == 1) {
            pg_draw_rect_alpha(screen, 210, 150, 380, 120, PG_BLACK, 200);
            pg_draw_rounded_rect(screen, 210, 150, 380, 120, 10, PG_GOLD, 2);
            pg_font_draw_centered(&big_font, screen, "LEVEL CLEAR!", SCR_W / 2, 175, PG_GOLD);
            pg_font_draw_centered(&font, screen, "Press R to Replay or ESC to Quit", SCR_W / 2, 228, PG_WHITE);
        }

        pg_display_flip();
    }

    pg_sound_free(&sfx_jump);
    pg_sound_free(&sfx_coin);
    pg_sound_free(&sfx_win);
    pg_tilemap_free(tm);
    pg_group_free(coins);
    pg_particles_free(ps);
    pg_quit();
    return 0;
}
