#include "game.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

#include "rlgl.h"
#define RAYMATH_STATIC_INLINE
#include "raymath.h"

static const Matrix IDENTITY_MATRIX = {
    1.0f, 0.0f, 0.0f, 0.0f,
    0.0f, 1.0f, 0.0f, 0.0f,
    0.0f, 0.0f, 1.0f, 0.0f,
    0.0f, 0.0f, 0.0f, 1.0f
};


static void draw_character_model(Game *game, Vector3 feet, float yaw,
                                 float scale, Color tint, float bobY,
                                 float lean, float roll) {
    if (!game->characterLoaded) { return; }

    Matrix transform = MatrixMultiply(
        MatrixScale(scale, scale, scale),
        MatrixMultiply(
            MatrixRotateZ(roll),
            MatrixMultiply(
                MatrixRotateX(lean),
                MatrixMultiply(
                    MatrixRotateY(yaw * RAD2DEG - 90.0f),
                    MatrixTranslate(feet.x, feet.y + bobY, feet.z)))));

    rlDisableBackfaceCulling();
    for (int i = 0; i < game->character.meshCount; i++) {
        int materialIndex = game->character.meshMaterial
                                ? game->character.meshMaterial[i] : 0;
        Material *material = &game->character.materials[materialIndex];
        Color oldColor = (Color){ 255, 255, 255, 255 };
        bool tinted = material->maps != NULL;
        if (tinted) {
            oldColor = material->maps[0].color;
            material->maps[0].color = tint;
        }
        DrawMesh(game->character.meshes[i], *material, transform);
        if (tinted) { material->maps[0].color = oldColor; }
    }
    rlEnableBackfaceCulling();
}

static float clamp01(float v) {
    if (v < 0.0f) { return 0.0f; }
    if (v > 1.0f) { return 1.0f; }
    return v;
}

static void draw_centered(const char *text, int y, int size, Color color) {
    int width = MeasureText(text, size);
    DrawText(text, (GetScreenWidth() - width) / 2, y, size, color);
}

static Vector2 mini_point(Vector3 world, Rectangle rect, const Level *level) {
    float spanX = level->bounds.max.x - level->bounds.min.x;
    float spanZ = level->bounds.max.z - level->bounds.min.z;
    if (spanX < 0.01f) { spanX = 1.0f; }
    if (spanZ < 0.01f) { spanZ = 1.0f; }
    float u = (world.x - level->bounds.min.x) / spanX;
    float v = (world.z - level->bounds.min.z) / spanZ;
    return (Vector2){ rect.x + u * rect.width,
                      rect.y + (1.0f - v) * rect.height };
}

static bool nearest_objective(const Game *game, Vector3 *out, const char **label) {
    if (game->extractionActive) {
        *out = game->level.spawn;
        *label = "EXTRACTION";
        return true;
    }
    float best = 1e30f;
    int bestIndex = -1;
    for (int i = 0; i < MAX_CORES; i++) {
        if (!game->cores[i].active) { continue; }
        float dx = game->cores[i].pos.x - game->pos.x;
        float dz = game->cores[i].pos.z - game->pos.z;
        float d = dx * dx + dz * dz;
        if (d < best) {
            best = d;
            bestIndex = i;
        }
    }
    if (bestIndex < 0) { return false; }
    *out = game->cores[bestIndex].pos;
    *label = "CORE";
    return true;
}

void render_world(Game *game) {
    int width = GetScreenWidth();
    int height = GetScreenHeight();

    ClearBackground((Color){ 24, 34, 52, 255 });
    DrawRectangleGradientV(0, 0, width, height,
                           (Color){ 24, 34, 52, 255 },
                           (Color){ 96, 92, 86, 255 });
    DrawCircleGradient((Vector2){ (float)(width / 2 + width / 6),
                                   (float)(height / 3) },
                       height * 0.35f,
                       (Color){ 255, 196, 132, 90 },
                       (Color){ 255, 196, 132, 0 });

    BeginMode3D(game->camera);
    rlDisableBackfaceCulling();

    for (int i = 0; i < game->level.meshCount; i++) {
        LevelMesh *lm = &game->level.meshes[i];
        DrawMesh(lm->mesh, lm->material, IDENTITY_MATRIX);
    }
    rlEnableBackfaceCulling();

    float camDx = game->camera.position.x - game->pos.x;
    float camDz = game->camera.position.z - game->pos.z;
    float camDist = sqrtf(camDx * camDx + camDz * camDz);
    if (game->viewMode == VIEW_THIRD && camDist > 1.3f) {
        if (game->characterLoaded) {
            draw_character_model(game, game->pos, game->yaw, 1.0f,
                                 (Color){ 245, 250, 255, 255 },
                                 game->bodyBob + game->bodyLand,
                                 game->bodyLean, game->bodyRoll);
        } else {
            DrawCubeV((Vector3){ game->pos.x, game->pos.y + 0.9f,
                                 game->pos.z },
                      (Vector3){ 0.55f, 1.8f, 0.55f },
                      (Color){ 205, 220, 230, 255 });
        }
    }

    float time = game->time;

    for (int i = 0; i < MAX_CORES; i++) {
        CorePickup *c = &game->cores[i];
        if (!c->active) { continue; }
        Vector3 center = { c->pos.x, c->pos.y + 1.10f, c->pos.z };
        Vector3 beamTop = { center.x, center.y + 18.0f, center.z };
        DrawCylinderEx(center, beamTop, 0.10f, 0.30f, 8,
                       (Color){ 90, 220, 255, 26 });
        DrawSphereEx(center, 0.34f, 8, 10, (Color){ 150, 240, 255, 255 });
        DrawSphereWires(center, 0.58f, 6, 8, (Color){ 80, 190, 230, 180 });
        for (int k = 0; k < 3; k++) {
            float a = c->spin + (float)k * 2.0943951f;
            Vector3 orb = { center.x + cosf(a) * 0.85f,
                            center.y + sinf(time * 2.0f + (float)k) * 0.20f,
                            center.z + sinf(a) * 0.85f };
            DrawSphereEx(orb, 0.11f, 5, 6, (Color){ 190, 255, 255, 255 });
        }
    }

    for (int i = 0; i < MAX_DROPS; i++) {
        Drop *d = &game->drops[i];
        if (!d->active) { continue; }
        Vector3 p = { d->pos.x, d->pos.y + sinf(d->spin) * 0.10f, d->pos.z };
        DrawCubeV(p, (Vector3){ 0.18f, 0.62f, 0.18f },
                  (Color){ 90, 235, 140, 255 });
        DrawCubeV(p, (Vector3){ 0.62f, 0.18f, 0.18f },
                  (Color){ 90, 235, 140, 255 });
        DrawSphereWires(p, 0.42f, 5, 6, (Color){ 120, 255, 170, 120 });
    }

    for (int i = 0; i < MAX_ENEMIES; i++) {
        Enemy *e = &game->enemies[i];
        if (!e->alive) { continue; }

        Color glow = (Color){ 255, 95, 75, 255 };
        Color tint = (Color){ 255, 185, 175, 255 };
        float scale = 0.92f;
        if (e->type == ENEMY_RANGED) {
            glow = (Color){ 255, 90, 230, 255 };
            tint = (Color){ 235, 155, 245, 255 };
            scale = 0.86f;
        } else if (e->type == ENEMY_TANK) {
            glow = (Color){ 255, 150, 70, 255 };
            tint = (Color){ 245, 190, 150, 255 };
            scale = 1.16f;
        }
        if (e->flash > 0.0f) {
            tint = (Color){ 255, 245, 220, 255 };
        }

        Vector3 feet = { e->pos.x, e->pos.y - 1.35f, e->pos.z };
        float edx = game->pos.x - e->pos.x;
        float edz = game->pos.z - e->pos.z;
        bool nearEnemy = (edx * edx + edz * edz) < 65.0f * 65.0f;
        if (game->characterLoaded && nearEnemy) {
            float eBob = fabsf(sinf(e->bob)) * 0.02f;
            float eLean = 0.05f + e->speed * 0.006f + e->stagger * 0.55f;
            float eRoll = sinf(e->bob) * 0.035f
                          + sinf(e->bob * 7.3f) * e->stagger * 0.12f;
            draw_character_model(game, feet, e->facing, scale, tint,
                                 eBob, eLean, eRoll);
        } else {
            DrawSphereEx(e->pos, 0.78f * scale, 8, 10, glow);
            DrawSphereWires(e->pos, 0.92f * scale, 5, 8,
                            (Color){ glow.r, glow.g, glow.b, 120 });
        }
        DrawSphereEx((Vector3){ e->pos.x, e->pos.y + 0.18f, e->pos.z },
                     0.10f + 0.03f * scale, 5, 6, glow);
        DrawCircle3D((Vector3){ feet.x, feet.y + 0.05f, feet.z },
                     0.55f * scale, (Vector3){ 1.0f, 0.0f, 0.0f }, 90.0f,
                     (Color){ glow.r, glow.g, glow.b, 90 });
    }

    for (int i = 0; i < MAX_ENEMY_TRACERS; i++) {
        EnemyTracer *t = &game->enemyTracers[i];
        if (!t->active) { continue; }
        float alpha = clamp01(t->life / 0.20f);
        Color tracer = (Color){ 255, 150, 110,
                                (unsigned char)(alpha * 230.0f) };
        DrawLine3D(t->start, t->end, tracer);
        DrawSphereEx(t->end, 0.07f, 4, 5,
                     (Color){ 255, 210, 150,
                              (unsigned char)(alpha * 255.0f) });
    }

    for (int i = 0; i < MAX_PARTICLES; i++) {
        Particle *p = &game->particles[i];
        if (!p->active) { continue; }
        float lifeFrac = clamp01(p->life / p->maxLife);
        Color c = { p->color.r, p->color.g, p->color.b,
                    (unsigned char)(lifeFrac * 235.0f) };
        Vector3 scale = { p->size, p->size, p->size };
        DrawCubeV(p->pos, scale, c);
        if (p->size > 0.052f) {
            DrawSphereEx(p->pos, p->size * 0.75f, 3, 4, c);
        }
    }

    if (game->pulseTimer > 0.0f) {
        float frac = 1.0f - game->pulseTimer / 0.50f;
        if (frac < 0.0f) { frac = 0.0f; }
        float radius = game->pulseRadius * frac;
        if (radius < 0.10f) { radius = 0.10f; }
        float alpha = clamp01(game->pulseTimer / 0.50f);
        unsigned char a = (unsigned char)(alpha * 210.0f);
        Vector3 base = { game->pulseOrigin.x,
                         game->pulseOrigin.y + 0.25f,
                         game->pulseOrigin.z };
        DrawCircle3D(base, radius, (Vector3){ 1.0f, 0.0f, 0.0f }, 90.0f,
                     (Color){ 90, 220, 255, a });
        DrawCircle3D((Vector3){ base.x, base.y + 1.10f, base.z },
                     radius * 0.88f, (Vector3){ 1.0f, 0.0f, 0.0f },
                     90.0f, (Color){ 130, 240, 255,
                                     (unsigned char)(alpha * 140.0f) });
        DrawCylinderWiresEx(base,
                            (Vector3){ base.x, base.y + 2.5f, base.z },
                            radius, radius * 0.94f, 32,
                            (Color){ 110, 230, 255,
                                     (unsigned char)(alpha * 165.0f) });
        DrawSphereWires((Vector3){ base.x, base.y + 1.00f, base.z },
                        radius, 10, 20,
                        (Color){ 120, 235, 255,
                                 (unsigned char)(alpha * 200.0f) });
    }

    if (game->extractionActive) {
        Vector3 base = game->level.spawn;
        float pulse = 1.0f + sinf(time * 3.0f) * 0.12f;
        DrawCylinderEx(base, (Vector3){ base.x, base.y + 24.0f, base.z },
                       0.6f, 2.2f, 12, (Color){ 90, 255, 150, 22 });
        DrawCircle3D((Vector3){ base.x, base.y + 0.06f, base.z }, 3.0f * pulse,
                     (Vector3){ 1.0f, 0.0f, 0.0f }, 90.0f,
                     (Color){ 90, 255, 150, 220 });
        DrawCircle3D((Vector3){ base.x, base.y + 1.2f, base.z }, 2.4f,
                     (Vector3){ 1.0f, 0.0f, 0.0f },
                     time * 90.0f, (Color){ 160, 255, 200, 180 });
    }

    if (game->tracerTimer > 0.0f) {
        DrawLine3D(game->tracerStart, game->tracerEnd,
                   (Color){ 255, 240, 170, 230 });
    }
    if (game->muzzleTimer > 0.0f) {
        DrawSphereEx(game->muzzlePos, 0.16f, 5, 6,
                     (Color){ 255, 244, 190, 255 });
        DrawSphereEx(game->muzzlePos, 0.34f, 5, 6,
                     (Color){ 255, 190, 90, 90 });
    }

    EndMode3D();
}

static void draw_crosshair(Game *game) {
    int cx = GetScreenWidth() / 2;
    int cy = GetScreenHeight() / 2;
    float spread = 7.0f + game->recoil * 90.0f;
    Color c = (Color){ 235, 250, 255, 210 };
    if (game->hitMarker > 0.0f) {
        c = (Color){ 255, 90, 80, 255 };
    }
    DrawLine(cx - (int)spread - 6, cy, cx - (int)spread, cy, c);
    DrawLine(cx + (int)spread, cy, cx + (int)spread + 6, cy, c);
    DrawLine(cx, cy - (int)spread - 6, cx, cy - (int)spread, c);
    DrawLine(cx, cy + (int)spread, cx, cy + (int)spread + 6, c);
    DrawPixel(cx, cy, c);

    if (game->hitMarker > 0.0f) {
        int s = 9;
        DrawLine(cx - s, cy - s, cx - 3, cy - 3, c);
        DrawLine(cx + s, cy - s, cx + 3, cy - 3, c);
        DrawLine(cx - s, cy + s, cx - 3, cy + 3, c);
        DrawLine(cx + s, cy + s, cx + 3, cy + 3, c);
    }
}

static void draw_health(Game *game) {
    int width = GetScreenWidth();
    int height = GetScreenHeight();
    int x = 26;
    int y = height - 74;
    int w = 260;
    int h = 20;

    float ratio = clamp01(game->health / game->maxHealth);
    Color fill = (Color){ 80, 220, 140, 255 };
    if (ratio < 0.35f) { fill = (Color){ 235, 70, 60, 255 }; }
    else if (ratio < 0.65f) { fill = (Color){ 245, 190, 70, 255 }; }

    DrawRectangle(x, y, w, h, (Color){ 8, 12, 18, 190 });
    DrawRectangle(x + 2, y + 2, (int)((w - 4) * ratio), h - 4, fill);
    DrawRectangleLines(x, y, w, h, (Color){ 150, 175, 190, 220 });
    DrawText("INTEGRITY", x, y - 18, 14, (Color){ 175, 205, 220, 255 });

    char buf[64];
    snprintf(buf, sizeof(buf), "%d", (int)ceilf(game->health));
    DrawText(buf, x + w + 12, y - 2, 22, (Color){ 235, 245, 250, 255 });

    /* ammo */
    int ax = width - 190;
    int ay = height - 86;
    DrawText("MAG", ax, ay - 20, 14, (Color){ 175, 205, 220, 255 });
    snprintf(buf, sizeof(buf), "%02d", game->ammo);
    DrawText(buf, ax, ay, 52, (Color){ 240, 248, 255, 255 });
    DrawText("INFINITE RESERVE", ax + 4, ay + 58, 12,
             (Color){ 130, 160, 170, 255 });

    if (game->reloading) {
        float p = 1.0f - clamp01(game->reloadTimer / 1.15f);
        DrawRectangle(ax, ay + 78, 150, 6, (Color){ 20, 30, 40, 220 });
        DrawRectangle(ax, ay + 78, (int)(150.0f * p), 6,
                      (Color){ 255, 205, 90, 255 });
        DrawText("RELOADING", ax, ay + 88, 14,
                 (Color){ 255, 205, 90, 255 });
    } else if (game->ammo == 0) {
        DrawText("PRESS R TO RELOAD", ax - 10, ay + 78, 15,
                 (Color){ 255, 110, 90, 255 });
    }

    /* weapon */
    int wx = width - 190;
    int wy = height - 50;
    DrawText(TextFormat("WEAPON %d", game->weapon + 1), wx, wy, 14,
             (Color){ 200, 220, 240, 255 });
    snprintf(buf, sizeof(buf), "AMMO %d/%d", game->ammo,
             game_weapon_capacity(game->weapon));
    DrawText(buf, wx + 50, wy, 14, (Color){ 180, 210, 230, 255 });
}

static void draw_minimap(Game *game) {
    int width = GetScreenWidth();
    Rectangle rect = { width - 232.0f, 22.0f, 208.0f, 196.0f };
    DrawRectangleRounded(rect, 0.08f, 6, (Color){ 8, 14, 20, 200 });
    DrawRectangleLinesEx(rect, 2.0f, (Color){ 70, 110, 130, 220 });

    Rectangle inner = { rect.x + 8, rect.y + 8, rect.width - 16, rect.height - 16 };
    DrawRectangleLinesEx(inner, 1.0f, (Color){ 40, 70, 85, 150 });
    for (int i = 1; i < 4; i++) {
        float fx = inner.x + inner.width * (float)i / 4.0f;
        float fy = inner.y + inner.height * (float)i / 4.0f;
        DrawLine((int)fx, (int)inner.y, (int)fx, (int)(inner.y + inner.height),
                 (Color){ 30, 52, 62, 120 });
        DrawLine((int)inner.x, (int)fy, (int)(inner.x + inner.width), (int)fy,
                 (Color){ 30, 52, 62, 120 });
    }

    Vector2 extract = mini_point(game->level.spawn, inner, &game->level);
    if (game->extractionActive) {
        DrawCircleV(extract, 6.0f, (Color){ 80, 255, 150, 255 });
        DrawCircleLinesV(extract, 10.0f, (Color){ 80, 255, 150, 160 });
    } else {
        DrawCircleV(extract, 4.0f, (Color){ 80, 200, 140, 180 });
    }

    for (int i = 0; i < MAX_CORES; i++) {
        if (!game->cores[i].active) { continue; }
        Vector2 p = mini_point(game->cores[i].pos, inner, &game->level);
        DrawCircleV(p, 4.5f, (Color){ 90, 225, 255, 255 });
        DrawCircleLinesV(p, 7.5f, (Color){ 90, 225, 255, 140 });
    }

    for (int i = 0; i < MAX_ENEMIES; i++) {
        if (!game->enemies[i].alive) { continue; }
        Vector2 p = mini_point(game->enemies[i].pos, inner, &game->level);
        DrawCircleV(p, 3.0f, (Color){ 255, 85, 70, 255 });
    }

    Vector2 me = mini_point(game->pos, inner, &game->level);
    float fx = sinf(game->yaw);
    float fz = -cosf(game->yaw);
    Vector2 tip = { me.x + fx * 9.0f, me.y + fz * 9.0f };
    Vector2 left = { me.x - fz * 5.0f - fx * 4.0f,
                     me.y + fx * 5.0f - fz * 4.0f };
    Vector2 right = { me.x + fz * 5.0f - fx * 4.0f,
                      me.y - fx * 5.0f - fz * 4.0f };
    DrawTriangle(tip, right, left, (Color){ 245, 250, 255, 255 });
    DrawCircleV(me, 3.0f, (Color){ 245, 250, 255, 255 });

    DrawText("TACTICAL", (int)rect.x + 8, (int)(rect.y + rect.height) + 6, 12,
             (Color){ 120, 160, 175, 255 });
}

void render_hud(Game *game) {
    int width = GetScreenWidth();
    int height = GetScreenHeight();

    if (game->damageFlash > 0.0f) {
        int alpha = (int)(game->damageFlash * 150.0f);
        Color red = (Color){ 220, 30, 20, alpha };
        Color clear = (Color){ 220, 30, 20, 0 };
        DrawRectangleGradientV(0, 0, width, height / 3, red, clear);
        DrawRectangleGradientV(0, height - height / 3, width, height / 3,
                               clear, red);
    }
    if (game->killFlash > 0.0f) {
        int alpha = (int)(game->killFlash * 45.0f);
        Color gold = (Color){ 255, 205, 90, alpha };
        Color clearGold = (Color){ 255, 205, 90, 0 };
        DrawRectangleGradientV(0, 0, width, height / 5, gold, clearGold);
        DrawRectangleGradientV(0, height - height / 5, width, height / 5,
                               clearGold, gold);
    }
    if (game->muzzleTimer > 0.0f) {
        DrawRectangle(0, 0, width, height, (Color){ 255, 244, 190, 9 });
    }
    if (game->health < 30.0f && game->state == STATE_PLAY) {
        float pulse = 0.35f + sinf(game->time * 5.0f) * 0.12f;
        Color low = (Color){ 190, 20, 15, (unsigned char)(pulse * 140.0f) };
        DrawRectangleLinesEx((Rectangle){ 3, 3, (float)width - 6,
                                          (float)height - 6 }, 6.0f, low);
    }

    DrawText(TextFormat("POWER CELLS  %d / %d", game->coresCollected, MAX_CORES),
             28, 24, 21, (Color){ 210, 240, 255, 255 });
    if (game->extractionActive) {
        DrawText("OBJECTIVE: RETURN TO EXTRACTION", 28, 50, 16,
                 (Color){ 120, 255, 170, 255 });
    } else {
        DrawText("OBJECTIVE: RECOVER THE MAGNETAR CORES", 28, 50, 16,
                 (Color){ 160, 200, 215, 255 });
    }

    char stats[128];
    snprintf(stats, sizeof(stats), "KILLS %d   ACCURACY %d%%",
             game->kills,
             game->shotsFired > 0 ? (game->shotsHit * 100 / game->shotsFired) : 0);
    DrawText(stats, 28, 74, 14, (Color){ 120, 150, 165, 255 });
    DrawText(TextFormat("VIEW  %s   [V]",
                        game->viewMode == VIEW_THIRD ? "THIRD" : "FIRST"),
             28, 92, 12, (Color){ 105, 190, 205, 220 });
    if (game->pulseCooldown <= 0.0f) {
        DrawText("MAGNETAR PULSE  [Q]  READY", 28, 110, 12,
                 (Color){ 90, 235, 255, 235 });
    } else {
        DrawText(TextFormat("MAGNETAR PULSE  [Q]  %.1fs",
                            game->pulseCooldown),
                 28, 110, 12, (Color){ 100, 135, 150, 210 });
    }
    /* weapon display */
    if (game->frames >= 1 && game->frames <= 100) { /* only first 100 frames */
        DrawText(TextFormat("WEAPON %d  AMMO %d/%d", game->weapon + 1, game->ammo,
                             game_weapon_capacity(game->weapon)),
                 28, 130, 12, (Color){ 90, 235, 255, 235 });
    }

    draw_minimap(game);
    draw_crosshair(game);
    draw_health(game);

    Vector3 target;
    const char *label = NULL;
    if (nearest_objective(game, &target, &label)) {
        float dx = target.x - game->pos.x;
        float dz = target.z - game->pos.z;
        float dist = sqrtf(dx * dx + dz * dz);
        float angle = atan2f(dx, dz) - game->yaw;
        while (angle > 3.14159265f) { angle -= 6.2831853f; }
        while (angle < -3.14159265f) { angle += 6.2831853f; }
        float normalized = angle / 1.5707963f;
        if (normalized < -1.35f) { normalized = -1.35f; }
        if (normalized > 1.35f) { normalized = 1.35f; }
        int cx = width / 2 + (int)(normalized * width * 0.22f);
        int cy = 104;
        DrawTriangle((Vector2){ (float)cx, (float)(cy + 12) },
                     (Vector2){ (float)(cx - 9), (float)(cy - 4) },
                     (Vector2){ (float)(cx + 9), (float)(cy - 4) },
                     (Color){ 140, 245, 255, 220 });
        DrawText(TextFormat("%s  %dm", label, (int)dist), cx - 34, cy + 16, 14,
                 (Color){ 170, 220, 235, 255 });
    }

    if (game->messageTimer > 0.0f && game->message[0] != '\0') {
        float alpha = game->messageTimer > 0.6f ? 1.0f : game->messageTimer / 0.6f;
        int a = (int)(alpha * 255.0f);
        int w = MeasureText(game->message, 22);
        DrawRectangle(width / 2 - w / 2 - 16, height - 150, w + 32, 38,
                      (Color){ 6, 12, 16, (unsigned char)(a * 0.65f) });
        DrawText(game->message, width / 2 - w / 2, height - 143, 22,
                 (Color){ 220, 250, 255, (unsigned char)a });
    }

    DrawText(TextFormat("%d FPS", GetFPS()), 28, height - 26, 12,
             (Color){ 90, 120, 130, 180 });
}

void render_menu(Game *game) {
    int width = GetScreenWidth();
    int height = GetScreenHeight();

    DrawRectangle(0, 0, width, height, (Color){ 5, 9, 14, 150 });
    DrawRectangleGradientV(0, 0, width, height / 2,
                           (Color){ 8, 16, 26, 190 },
                           (Color){ 8, 16, 26, 40 });
    DrawRectangleGradientV(0, height / 2, width, height / 2,
                           (Color){ 8, 16, 26, 40 },
                           (Color){ 4, 8, 12, 230 });

    draw_centered("M A G N E T A R", height / 2 - 150, 64,
                  (Color){ 120, 235, 255, 255 });
    draw_centered("O V E R G R O W N   P R O T O C O L", height / 2 - 76, 24,
                  (Color){ 245, 190, 110, 255 });
    draw_centered("Recover the magnetar cores. Survive the drones. Escape.",
                  height / 2 - 34, 18, (Color){ 175, 200, 210, 255 });

    int boxW = 640;
    int boxX = (width - boxW) / 2;
    DrawRectangle(boxX, height / 2 + 6, boxW, 216,
                  (Color){ 6, 12, 18, 165 });
    DrawRectangleLinesEx((Rectangle){ (float)boxX, (float)height / 2 + 6,
                                      (float)boxW, 216.0f },
                         1.0f, (Color){ 70, 120, 140, 160 });
    DrawText("WASD / ARROWS   MOVE", boxX + 26, height / 2 + 24, 18,
             (Color){ 210, 235, 245, 255 });
    DrawText("MOUSE           LOOK", boxX + 26, height / 2 + 50, 18,
             (Color){ 210, 235, 245, 255 });
    DrawText("LEFT CLICK      FIRE", boxX + 26, height / 2 + 76, 18,
             (Color){ 210, 235, 245, 255 });
    DrawText("SHIFT / SPACE   SPRINT / JUMP", boxX + 26, height / 2 + 102, 18,
             (Color){ 210, 235, 245, 255 });
    DrawText("R / ESC         RELOAD / PAUSE", boxX + 26, height / 2 + 128, 18,
             (Color){ 210, 235, 245, 255 });
    DrawText("TAB             FULLSCREEN", boxX + 26, height / 2 + 154, 18,
             (Color){ 210, 235, 245, 255 });
    DrawText("V               TOGGLE CAMERA", boxX + 26, height / 2 + 180, 18,
             (Color){ 210, 235, 245, 255 });
    DrawText("Q               MAGNETAR PULSE", boxX + 352,
             height / 2 + 180, 18, (Color){ 90, 220, 255, 255 });

    float blink = 0.55f + sinf((float)GetTime() * 3.0f) * 0.45f;
    draw_centered("PRESS ENTER OR CLICK TO DEPLOY", height - 130, 26,
                  (Color){ 120, 245, 170, (unsigned char)(blink * 255.0f) });
    draw_centered("F11 FULLSCREEN  -  ESC QUIT", height - 80, 15,
                  (Color){ 120, 150, 160, 220 });
}

void render_pause(Game *game) {
    int width = GetScreenWidth();
    int height = GetScreenHeight();
    DrawRectangle(0, 0, width, height, (Color){ 4, 8, 12, 175 });
    draw_centered("PAUSED", height / 2 - 90, 56, (Color){ 120, 235, 255, 255 });
    draw_centered("ESC / P   RESUME", height / 2 - 10, 22,
                  (Color){ 220, 240, 250, 255 });
    draw_centered("R         RESTART RUN", height / 2 + 24, 22,
                  (Color){ 220, 240, 250, 255 });
    draw_centered("M         RETURN TO MENU", height / 2 + 58, 22,
                  (Color){ 175, 200, 210, 255 });
    draw_centered("V         TOGGLE CAMERA", height / 2 + 92, 22,
                  (Color){ 175, 200, 210, 255 });
    draw_centered("Q         MAGNETAR PULSE", height / 2 + 126, 22,
                  (Color){ 90, 220, 255, 255 });
    char info[128];
    snprintf(info, sizeof(info), "CORES %d/%d   KILLS %d",
             game->coresCollected, MAX_CORES, game->kills);
    draw_centered(info, height / 2 + 152, 18, (Color){ 140, 180, 195, 255 });
}

void render_end(Game *game) {
    int width = GetScreenWidth();
    int height = GetScreenHeight();
    bool won = game->state == STATE_WIN;
    Color accent = won ? (Color){ 120, 255, 170, 255 }
                       : (Color){ 255, 90, 80, 255 };

    DrawRectangle(0, 0, width, height, (Color){ 4, 8, 12, 185 });
    draw_centered(won ? "EXTRACTION COMPLETE" : "SIGNAL LOST",
                  height / 2 - 130, 54, accent);
    draw_centered(won ? "You made it out with the cores."
                      : "The drones overwhelmed your suit.",
                  height / 2 - 62, 20, (Color){ 210, 230, 240, 255 });

    char buf[128];
    int acc = game->shotsFired > 0
                  ? (game->shotsHit * 100 / game->shotsFired) : 0;
    snprintf(buf, sizeof(buf), "CORES %d/%d", game->coresCollected, MAX_CORES);
    draw_centered(buf, height / 2 + 4, 24, (Color){ 160, 210, 225, 255 });
    snprintf(buf, sizeof(buf), "DRONES DESTROYED  %d", game->kills);
    draw_centered(buf, height / 2 + 38, 24, (Color){ 160, 210, 225, 255 });
    snprintf(buf, sizeof(buf), "ACCURACY  %d%%", acc);
    draw_centered(buf, height / 2 + 72, 24, (Color){ 160, 210, 225, 255 });
    snprintf(buf, sizeof(buf), "TIME  %d:%02d", (int)game->playTime / 60,
             (int)game->playTime % 60);
    draw_centered(buf, height / 2 + 106, 24, (Color){ 160, 210, 225, 255 });

    float blink = 0.55f + sinf((float)GetTime() * 3.0f) * 0.45f;
    draw_centered("PRESS R TO REDEPLOY   -   ENTER FOR MENU", height - 110, 22,
                  (Color){ 220, 245, 250, (unsigned char)(blink * 255.0f) });
}
