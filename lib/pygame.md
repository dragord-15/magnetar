# lib/pygame.mg

Pygame-style 2D Game Development Library for Magnetar (pure syscalls, no libc).

## Quick Start
```magnetar
use "pygame.mg";

fn main() -> int {
    pg_init();
    Surface* screen = pg_display_set_mode(800, 600, "My Magnetar Game");
    Clock clock = pg_clock();

    int x = 380;
    int y = 280;
    bool running = true;
    Event ev;

    while (running) {
        clock.tick(60);
        float dt = clock.dt();

        pg_event_pump();
        if (pg_quit_requested()) { running = false; }
        while (pg_event_poll(&ev)) {
            if (ev.type == PG_QUIT) { running = false; }
            if (ev.type == PG_KEYDOWN && ev.key == K_ESCAPE) { running = false; }
        }

        if (pg_key_down(K_LEFT)  || pg_key_down(K_a)) { x = x - 5; }
        if (pg_key_down(K_RIGHT) || pg_key_down(K_d)) { x = x + 5; }
        if (pg_key_down(K_UP)    || pg_key_down(K_w)) { y = y - 5; }
        if (pg_key_down(K_DOWN)  || pg_key_down(K_s)) { y = y + 5; }

        screen.fill(PG_NAVY);
        pg_draw_circle(screen, x, y, 20, PG_CYAN, 0);
        pg_draw_text(screen, 16, 16, "WASD/Arrows to move, ESC quit", PG_WHITE, 1);
        pg_display_flip();
    }

    pg_quit();
    return 0;
}
```

## Subsystems
- **Display**: `pg_init`, `pg_quit`, `pg_display_set_mode`, `pg_display_flip`, `pg_display_set_caption`
- **Surface**: `pg_surface`, `pg_surface_alpha`, `fill`, `fillrect`, `blit`, `colorkey`, `alpha`, `clip`, `pg_surface_subsurface`
- **Draw**: `pg_draw_pixel`, `pg_draw_rect`, `pg_draw_rounded_rect`, `pg_draw_circle`, `pg_draw_ellipse`, `pg_draw_line`, `pg_draw_aaline`, `pg_draw_polygon`, `pg_draw_triangle`, `pg_draw_arc`, `pg_draw_gradient_v/h`
- **Events & Input**: `pg_event_pump`, `pg_event_poll`, `pg_key_down`, `pg_key_just_pressed`, `pg_key_just_released`, `pg_mouse_x/y`, `pg_mouse_pressed`, `pg_mouse_just_pressed`
- **Time**: `Clock` (`tick`, `dt`, `fps`, `time`), `pg_time_get_ticks`, `pg_time_delay`
- **Math & Geometry**: `Vector2`, `Rect`, `pg_randint`, `pg_randfloat`, `pg_sin_deg`, `pg_cos_deg`, `pg_atan2`, `pg_dist`
- **Image & Transform**: `pg_image_load`, `pg_image_save` (PNG/BMP/PPM/PGM/TGA), `pg_transform_scale`, `pg_transform_flip`, `pg_transform_rotate`
- **Font**: `Font`, `pg_font`, `pg_font_render`, `pg_font_draw`, `pg_font_draw_centered`, `pg_draw_text`
- **Audio / SFX**: `Sound` (`play`), `pg_sound_load`, `pg_sound_tone`, `pg_sound_sweep`, `pg_sfx_jump/coin/laser/hit/explosion/powerup`, `pg_mixer_music_play/stop`
- **Engine**: `Sprite`, `SpriteGroup`, `Camera2D` (smooth follow + screen shake), `ParticleSystem`, `Tilemap`

## Build Examples
```sh
./magc examples/pygame_space_shooter.mg -o build/space_shooter && ./build/space_shooter
./magc examples/pygame_platformer.mg -o build/platformer && ./build/platformer
```
