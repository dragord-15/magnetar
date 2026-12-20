#include "game.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bool file_has_obj(const char *root, char *objPath, size_t size) {
    if (!root || root[0] == '\0') { return false; }
    snprintf(objPath, size, "%s/map.obj", root);
    return FileExists(objPath);
}

static bool find_assets(char *rootOut, size_t rootSize, char *objOut,
                        size_t objSize) {
    const char *roots[] = {
        "game/assets",
        "assets",
        "../assets",
        "../../game/assets",
        NULL
    };
    for (int i = 0; roots[i] != NULL; i++) {
        if (file_has_obj(roots[i], objOut, objSize)) {
            snprintf(rootOut, rootSize, "%s", roots[i]);
            return true;
        }
    }

    const char *app = GetApplicationDirectory();
    if (app && app[0] != '\0') {
        char candidate[1024];
        snprintf(candidate, sizeof(candidate), "%sassets", app);
        if (file_has_obj(candidate, objOut, objSize)) {
            snprintf(rootOut, rootSize, "%.511s", candidate);
            return true;
        }
        snprintf(candidate, sizeof(candidate), "%s../assets", app);
        if (file_has_obj(candidate, objOut, objSize)) {
            snprintf(rootOut, rootSize, "%.511s", candidate);
            return true;
        }
        snprintf(candidate, sizeof(candidate), "%s../../game/assets", app);
        if (file_has_obj(candidate, objOut, objSize)) {
            snprintf(rootOut, rootSize, "%.511s", candidate);
            return true;
        }
    }
    return false;
}

static void update_menu_camera(Game *game) {
    float t = (float)GetTime();
    float angle = t * 0.075f;
    Vector3 focus = game->level.spawn;
    focus.y += 2.4f;
    float radius = 46.0f;
    game->camera.position = (Vector3){
        focus.x + sinf(angle) * radius,
        focus.y + 20.0f + sinf(t * 0.2f) * 2.0f,
        focus.z + cosf(angle) * radius
    };
    game->camera.target = focus;
    game->camera.up = (Vector3){ 0.0f, 1.0f, 0.0f };
    game->camera.fovy = 60.0f;
    game->camera.projection = CAMERA_PERSPECTIVE;
}

static int run_selftest(Game *game) {
    int failures = 0;
    int checks = 0;

#define SELFTEST_CHECK(cond, label) \
    do { \
        checks++; \
        if (cond) { \
            TraceLog(LOG_INFO, "SELFTEST OK: %s", label); \
        } else { \
            TraceLog(LOG_ERROR, "SELFTEST FAIL: %s", label); \
            failures++; \
        } \
    } while (0)

    SELFTEST_CHECK(game->characterLoaded, "character model loaded");
    game->viewMode = VIEW_FIRST;
    game_toggle_view(game);
    SELFTEST_CHECK(game->viewMode == VIEW_THIRD, "camera view toggles");
    game->viewMode = VIEW_FIRST;

    Vector3 ground = { 0 };
    bool hasGround = level_ground_at(&game->level, game->level.spawn.x,
                                     game->level.spawn.z,
                                     game->level.spawn.y + 2.0f, 8.0f,
                                     &ground, NULL);
    SELFTEST_CHECK(hasGround, "spawn has ground");
    SELFTEST_CHECK(fabsf(ground.y - game->level.spawn.y) < 1.0f,
                   "spawn rests on ground");

    game->state = STATE_PLAY;
    game->pos = game->level.spawn;
    game->pos.y += 0.05f;
    game->yaw = 0.0f;
    game->pitch = 0.0f;
    game->ammo = game_weapon_capacity(game->weapon);
    game->shotsFired = 0;
    game->shotsHit = 0;

    int target = -1;
    for (int i = 0; i < MAX_ENEMIES; i++) {
        if (game->enemies[i].alive) { target = i; break; }
    }
    SELFTEST_CHECK(target >= 0, "an enemy exists for shooting");
    if (target >= 0) {
        Enemy *e = &game->enemies[target];
        Vector3 forward = game_forward(game);
        Vector3 eye = { game->pos.x, game->pos.y + PLAYER_EYE, game->pos.z };
        e->alive = true;
        e->hp = 100.0f;
        e->pos = (Vector3){ eye.x + forward.x * 5.0f,
                            eye.y + forward.y * 5.0f,
                            eye.z + forward.z * 5.0f };
        int ammoBefore = game->ammo;
        game_shoot(game);
        SELFTEST_CHECK(game->ammo == ammoBefore - 1, "shooting spends ammo");
        SELFTEST_CHECK(e->hp < 100.0f, "hitscan damages enemy");
        bool anyParticle = false;
        for (int i = 0; i < MAX_PARTICLES; i++) {
            if (game->particles[i].active) { anyParticle = true; }
        }
        SELFTEST_CHECK(anyParticle, "impact spawns particles");
        SELFTEST_CHECK(game->shake > 0.0f, "shooting adds camera shake");
        SELFTEST_CHECK(e->stagger > 0.0f, "enemy reacts to hit");

        e->hp = 10.0f;
        int killsBefore = game->kills;
        game_shoot(game);
        SELFTEST_CHECK(!e->alive && game->kills == killsBefore + 1,
                       "enemy can be killed");
        SELFTEST_CHECK(game->killFlash > 0.0f, "kill adds flash");
    }

    game_reset(game);
    game->state = STATE_PLAY;
    for (int i = 0; i < MAX_CORES; i++) {
        game->pos = game->cores[i].pos;
        game->pos.y += 0.05f;
        game_update(game, 0.016f);
    }
    SELFTEST_CHECK(game->coresCollected == MAX_CORES,
                   "all cores are collectible");
    SELFTEST_CHECK(game->extractionActive, "extraction unlocks after cores");

    game->pos = game->level.spawn;
    game->pos.y += 0.05f;
    game_update(game, 0.016f);
    SELFTEST_CHECK(game->state == STATE_WIN, "returning to extraction wins");

    game_reset(game);
    SELFTEST_CHECK(game->coresCollected == 0, "reset clears core progress");
    SELFTEST_CHECK(game->health == game->maxHealth, "reset restores health");
    SELFTEST_CHECK(game->enemyAlive == 3, "reset spawns three enemies");

    {
        bool valid = true;
        int typeCount[ENEMY_TYPE_COUNT] = { 0 };
        for (int i = 0; i < MAX_ENEMIES; i++) {
            Enemy *e = &game->enemies[i];
            if (!e->alive) { continue; }
            if (e->type < 0 || e->type >= ENEMY_TYPE_COUNT) { valid = false; }
            if (e->state < ENEMY_PATROL || e->state > ENEMY_INVESTIGATE) {
                valid = false;
            }
            if (e->hp <= 0.0f || e->speed <= 0.0f) { valid = false; }
            if (e->type >= 0 && e->type < ENEMY_TYPE_COUNT) {
                typeCount[e->type]++;
            }
        }
        SELFTEST_CHECK(valid, "enemy types and states are valid");
        SELFTEST_CHECK(typeCount[ENEMY_MELEE] >= 2
                       && typeCount[ENEMY_RANGED] >= 1,
                       "initial squad mixes melee and ranged");
    }

    game->state = STATE_PLAY;
    {
        Enemy *victim = NULL;
        for (int i = 0; i < MAX_ENEMIES; i++) {
            if (game->enemies[i].alive) {
                victim = &game->enemies[i];
                break;
            }
        }
        if (victim) {
            victim->type = ENEMY_MELEE;
            victim->state = ENEMY_CHASE;
            victim->hp = 1000.0f;
            victim->attackTimer = 999.0f;
            victim->fireTimer = 999.0f;
            victim->pos = (Vector3){ game->pos.x + 3.0f,
                                     game->pos.y + 1.35f,
                                     game->pos.z };
            game->pulseCooldown = 0.0f;
            game->enemyTracers[0].active = true;
            game->enemyTracers[0].life = 1.0f;
            game->enemyTracers[0].start = game->pos;
            game->enemyTracers[0].end = victim->pos;
            game->drops[0].active = true;
            game->drops[0].type = 0;
            game->drops[0].pos = (Vector3){ game->pos.x + 2.5f,
                                            game->pos.y + 0.3f,
                                            game->pos.z };
            game_use_pulse(game);
            SELFTEST_CHECK(game->pulseCooldown > 0.0f,
                           "magnetar pulse starts cooldown");
            SELFTEST_CHECK(victim->hp < 1000.0f,
                           "magnetar pulse damages enemies");
            SELFTEST_CHECK(!game->enemyTracers[0].active,
                           "magnetar pulse clears projectiles");
            float ddx = game->drops[0].pos.x - game->pos.x;
            float ddz = game->drops[0].pos.z - game->pos.z;
            SELFTEST_CHECK(game->drops[0].active
                           && sqrtf(ddx * ddx + ddz * ddz) < 0.5f,
                           "magnetar pulse pulls drops");
            float hpAfter = victim->hp;
            game_use_pulse(game);
            SELFTEST_CHECK(victim->hp == hpAfter,
                           "pulse respects cooldown");
        } else {
            SELFTEST_CHECK(false, "magnetar pulse starts cooldown");
            SELFTEST_CHECK(false, "magnetar pulse damages enemies");
            SELFTEST_CHECK(false, "magnetar pulse clears projectiles");
            SELFTEST_CHECK(false, "magnetar pulse pulls drops");
            SELFTEST_CHECK(false, "pulse respects cooldown");
        }
    }

    game->state = STATE_PLAY;
    game->health = game->maxHealth;
    memset(game->drops, 0, sizeof(game->drops));
    {
        Enemy *ranged = NULL;
        for (int i = 0; i < MAX_ENEMIES; i++) {
            if (game->enemies[i].alive) {
                ranged = &game->enemies[i];
                break;
            }
        }
        if (ranged) {
            Vector3 forward = game_forward(game);
            Vector3 eye = { game->pos.x, game->pos.y + PLAYER_EYE,
                            game->pos.z };
            ranged->type = ENEMY_RANGED;
            ranged->state = ENEMY_CHASE;
            ranged->hp = 100.0f;
            ranged->fireTimer = 0.0f;
            ranged->lostTimer = 0.0f;
            ranged->pos = (Vector3){ eye.x + forward.x * 9.0f,
                                     eye.y + forward.y * 9.0f,
                                     eye.z + forward.z * 9.0f };
            game_update(game, 0.016f);
            SELFTEST_CHECK(game->health < game->maxHealth,
                           "ranged enemy hitscan fires");
        } else {
            SELFTEST_CHECK(false, "ranged enemy hitscan fires");
        }
    }

    {
        Enemy *ai = NULL;
        for (int i = 0; i < MAX_ENEMIES; i++) {
            if (game->enemies[i].alive) {
                ai = &game->enemies[i];
                break;
            }
        }
        if (ai) {
            ai->type = ENEMY_MELEE;
            ai->state = ENEMY_CHASE;
            ai->lostTimer = 3.5f;
            ai->pos = (Vector3){ game->pos.x + 200.0f,
                                 game->pos.y + 1.35f,
                                 game->pos.z + 200.0f };
            game_update(game, 0.016f);
            SELFTEST_CHECK(ai->state == ENEMY_INVESTIGATE,
                           "enemy investigates lost target");
            ai->stateTimer = 0.0f;
            game_update(game, 0.016f);
            SELFTEST_CHECK(ai->state == ENEMY_PATROL,
                           "enemy returns to patrol");
        } else {
            SELFTEST_CHECK(false, "enemy investigates lost target");
            SELFTEST_CHECK(false, "enemy returns to patrol");
        }
    }

    game->state = STATE_PLAY;
    game->health = 4.0f;
    for (int i = 0; i < MAX_ENEMIES; i++) {
        if (!game->enemies[i].alive) { continue; }
        Enemy *e = &game->enemies[i];
        e->type = ENEMY_MELEE;
        e->state = ENEMY_CHASE;
        e->pos = game->pos;
        e->pos.x += 0.4f;
        e->attackTimer = 0.0f;
        e->fireTimer = 99.0f;
        break;
    }
    game_update(game, 0.016f);
    SELFTEST_CHECK(game->state == STATE_LOSE, "enemy contact can end the run");

    TraceLog(LOG_INFO, "SELFTEST: %d checks, %d failures", checks, failures);
    return failures == 0 ? 0 : 1;
#undef SELFTEST_CHECK
}

static void begin_play(Game *game) {
    game_reset(game);
    game->state = STATE_PLAY;
    DisableCursor();
    SetMousePosition(GetScreenWidth() / 2, GetScreenHeight() / 2);
}

static void resume_play(Game *game) {
    game->state = STATE_PLAY;
    DisableCursor();
    SetMousePosition(GetScreenWidth() / 2, GetScreenHeight() / 2);
}

int main(int argc, char **argv) {
    bool audioEnabled = true;
    int smokeFrames = 0;
    const char *screenshotPath = "game/build/smoke.png";
    const char *forcedRoot = NULL;
    bool verbose = false;
    bool selfTest = false;
    bool startThird = false;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--no-audio") == 0) {
            audioEnabled = false;
        } else if (strcmp(argv[i], "--smoke") == 0 && i + 1 < argc) {
            smokeFrames = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--screenshot") == 0 && i + 1 < argc) {
            screenshotPath = argv[++i];
        } else if ((strcmp(argv[i], "--assets") == 0
                    || strcmp(argv[i], "--path") == 0) && i + 1 < argc) {
            forcedRoot = argv[++i];
        } else if (strcmp(argv[i], "--verbose") == 0) {
            verbose = true;
        } else if (strcmp(argv[i], "--third") == 0) {
            startThird = true;
        } else if (strcmp(argv[i], "--selftest") == 0) {
            selfTest = true;
            verbose = true;
        } else if (strcmp(argv[i], "--help") == 0) {
            printf("Magnetar: Overgrown Protocol\n");
            printf("Usage: %s [--no-audio] [--smoke N] [--screenshot PATH]"
                   " [--assets DIR] [--selftest] [--verbose] [--third]\n",
                   argv[0]);
            return 0;
        }
    }

    SetTraceLogLevel(verbose ? LOG_INFO : LOG_WARNING);
    SetConfigFlags(FLAG_MSAA_4X_HINT | FLAG_VSYNC_HINT);
    InitWindow(1280, 720, "Magnetar: Overgrown Protocol");
    if (!IsWindowReady()) {
        fprintf(stderr, "Failed to create window.\n");
        return 1;
    }
    SetExitKey(KEY_NULL);
    SetTargetFPS(300);

    audio_set_enabled(audioEnabled);
    audio_init();

    char assetRoot[512] = { 0 };
    char objPath[1024] = { 0 };
    bool haveAssets = false;
    if (forcedRoot) {
        snprintf(assetRoot, sizeof(assetRoot), "%s", forcedRoot);
        haveAssets = file_has_obj(assetRoot, objPath, sizeof(objPath));
    }
    if (!haveAssets) {
        haveAssets = find_assets(assetRoot, sizeof(assetRoot),
                                 objPath, sizeof(objPath));
    }
    if (!haveAssets) {
        BeginDrawing();
        ClearBackground((Color){ 20, 10, 10, 255 });
        DrawRectangleGradientV(0, 0, GetScreenWidth(), GetScreenHeight(),
                               (Color){ 20, 10, 10, 255 },
                               (Color){ 8, 4, 4, 255 });
        DrawText("Missing game assets: map.obj", 60, 90, 34, RAYWHITE);
        DrawText("Run the game from the repository root, or pass --assets DIR.",
                 60, 150, 20, (Color){ 220, 180, 180, 255 });
        EndDrawing();
        for (int i = 0; i < 240; i++) { BeginDrawing(); EndDrawing(); }
        CloseWindow();
        audio_shutdown();
        return 1;
    }

    BeginDrawing();
    ClearBackground((Color){ 8, 16, 26, 255 });
    DrawRectangleGradientV(0, 0, GetScreenWidth(), GetScreenHeight(),
                           (Color){ 8, 16, 26, 255 },
                           (Color){ 4, 8, 12, 255 });
    DrawText("INITIALIZING MAGNETAR SUIT...", 60, 90, 30, RAYWHITE);
    DrawText("Loading overgrown sector geometry", 60, 136, 20,
             (Color){ 140, 200, 220, 255 });
    DrawText(TextFormat("Source: %s", objPath), 60, 166, 14,
             (Color){ 100, 140, 155, 255 });
    EndDrawing();

    Game game;
    memset(&game, 0, sizeof(game));
    if (!level_load(&game.level, objPath)) {
        BeginDrawing();
        ClearBackground((Color){ 24, 8, 8, 255 });
        DrawRectangleGradientV(0, 0, GetScreenWidth(), GetScreenHeight(),
                               (Color){ 24, 8, 8, 255 },
                               (Color){ 8, 4, 4, 255 });
        DrawText("Failed to load the level geometry.", 60, 90, 30, RAYWHITE);
        DrawText("See the console output for details.", 60, 136, 20,
                 (Color){ 220, 160, 160, 255 });
        EndDrawing();
        for (int i = 0; i < 240; i++) { BeginDrawing(); EndDrawing(); }
        CloseWindow();
        audio_shutdown();
        return 1;
    }

    game_load_character(&game);
    game.viewMode = startThird ? VIEW_THIRD : VIEW_FIRST;

    SetRandomSeed((unsigned int)GetTime() ^ 0x9e3779b9u);
    game_reset(&game);
    game.state = STATE_MENU;
    game.time = 0.0f;

    if (selfTest) {
        int code = run_selftest(&game);
        game_unload_character(&game);
        level_unload(&game.level);
        audio_shutdown();
        CloseWindow();
        return code;
    }

    if (smokeFrames > 0) {
        game.state = STATE_PLAY;
        game.time = 0.1f;
        game_update(&game, 0.016f);
    }

    int frame = 0;
    bool running = true;
    while (running && !WindowShouldClose()) {
        BeginDrawing();
        float dt = GetFrameTime();
        if (dt > 0.05f) { dt = 0.05f; }
        if (dt <= 0.0f) { dt = 0.001f; }

        if (IsKeyPressed(KEY_F11) || IsKeyPressed(KEY_TAB)) {
            ToggleFullscreen();
        }

        if (game.state == STATE_MENU) {
            ShowCursor();
            if (IsKeyPressed(KEY_ESCAPE)) {
                running = false;
                break;
            }
            if (IsKeyPressed(KEY_ENTER) || IsKeyPressed(KEY_KP_ENTER)
                || IsKeyPressed(KEY_SPACE)
                || IsMouseButtonPressed(MOUSE_BUTTON_LEFT)) {
                begin_play(&game);
            }
        } else if (game.state == STATE_PLAY) {
            if (IsKeyPressed(KEY_ESCAPE) || IsKeyPressed(KEY_P)) {
                game.state = STATE_PAUSE;
                ShowCursor();
            } else {
                if (IsKeyPressed(KEY_V)) {
                    game_toggle_view(&game);
                }
                game_update(&game, dt);
                if (game.state == STATE_LOSE || game.state == STATE_WIN) {
                    ShowCursor();
                }
            }
        } else if (game.state == STATE_PAUSE) {
            if (IsKeyPressed(KEY_ESCAPE) || IsKeyPressed(KEY_P)) {
                resume_play(&game);
            } else if (IsKeyPressed(KEY_R)) {
                begin_play(&game);
            } else if (IsKeyPressed(KEY_M)) {
                game.state = STATE_MENU;
                ShowCursor();
            } else if (IsKeyPressed(KEY_V)) {
                game_toggle_view(&game);
            }
        } else if (game.state == STATE_WIN || game.state == STATE_LOSE) {
            if (IsKeyPressed(KEY_R)) {
                begin_play(&game);
            } else if (IsKeyPressed(KEY_ENTER) || IsKeyPressed(KEY_ESCAPE)) {
                game.state = STATE_MENU;
                ShowCursor();
            }
        }

        if (game.state == STATE_MENU) {
            update_menu_camera(&game);
            render_world(&game);
            render_menu(&game);
        } else if (game.state == STATE_PLAY) {
            render_world(&game);
            render_hud(&game);
        } else if (game.state == STATE_PAUSE) {
            render_world(&game);
            render_hud(&game);
            render_pause(&game);
        } else {
            render_world(&game);
            render_end(&game);
        }

        EndDrawing();
        frame++;
        if (verbose && smokeFrames <= 0 && game.state == STATE_PLAY) {
            static float nextDebug = 0.0f;
            float now = (float)GetTime();
            if (now >= nextDebug) {
                nextDebug = now + 1.0f;
                TraceLog(LOG_INFO, "DBG t=%.1f pos=(%.2f,%.2f,%.2f) yaw=%.2f"
                         " pitch=%.2f grounded=%d velY=%.2f", now,
                         game.pos.x, game.pos.y, game.pos.z, game.yaw,
                         game.pitch, game.grounded ? 1 : 0,
                         game.velocity.y);
            }
        }
        if (smokeFrames > 0 && frame >= smokeFrames) {
            TakeScreenshot(screenshotPath);
            TraceLog(LOG_INFO, "SMOKE: screenshot saved to %s", screenshotPath);
            TraceLog(LOG_INFO, "SMOKE: state=%d health=%.0f cores=%d/%d"
                     " kills=%d enemies=%d fps=%d",
                     (int)game.state, game.health, game.coresCollected,
                     MAX_CORES, game.kills, game.enemyAlive, GetFPS());
            break;
        }
    }

    game_unload_character(&game);
    level_unload(&game.level);
    audio_shutdown();
    CloseWindow();
    return 0;
}
