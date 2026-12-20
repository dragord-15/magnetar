#include "game.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

static float clampf(float v, float lo, float hi) {
    if (v < lo) { return lo; }
    if (v > hi) { return hi; }
    return v;
}

static float horizontal_distance(Vector3 a, Vector3 b) {
    float dx = a.x - b.x;
    float dz = a.z - b.z;
    return sqrtf(dx * dx + dz * dz);
}

Vector3 game_forward(const Game *game) {
    float cp = cosf(game->pitch + game->recoil);
    return (Vector3){ sinf(game->yaw) * cp,
                      sinf(game->pitch + game->recoil),
                      cosf(game->yaw) * cp };
}

Vector3 game_right(const Game *game) {
    return (Vector3){ cosf(game->yaw), 0.0f, -sinf(game->yaw) };
}

void game_set_message(Game *game, const char *text) {
    snprintf(game->message, sizeof(game->message), "%s", text);
    game->messageTimer = 3.2f;
}

void game_load_character(Game *game) {
    char path[1024];
    snprintf(path, sizeof(path), "%s/character.glb", game->level.assetRoot);
    game->character = LoadModel(path);
    game->characterLoaded = IsModelValid(game->character);
    if (game->characterLoaded) {
        for (int i = 0; i < game->character.materialCount; i++) {
            Material *mat = &game->character.materials[i];
            if (mat->maps[MATERIAL_MAP_DIFFUSE].texture.id != 0) {
                SetTextureFilter(mat->maps[MATERIAL_MAP_DIFFUSE].texture,
                                 TEXTURE_FILTER_BILINEAR);
            }
        }
        TraceLog(LOG_INFO, "CHARACTER: loaded %s (%d meshes, %d materials)",
                 path, game->character.meshCount,
                 game->character.materialCount);
    } else {
        TraceLog(LOG_WARNING, "CHARACTER: failed to load %s, using fallback",
                 path);
    }
}

void game_unload_character(Game *game) {
    if (game->characterLoaded) {
        UnloadModel(game->character);
        memset(&game->character, 0, sizeof(game->character));
        game->characterLoaded = false;
    }
}

void game_toggle_view(Game *game) {
    game->viewMode = game->viewMode == VIEW_FIRST ? VIEW_THIRD : VIEW_FIRST;
    game_set_message(game, game->viewMode == VIEW_THIRD
                              ? "CAMERA: THIRD PERSON"
                              : "CAMERA: FIRST PERSON");
}

static bool ray_sphere(Vector3 origin, Vector3 dir, Vector3 center,
                       float radius, float *tOut) {
    Vector3 oc = { origin.x - center.x, origin.y - center.y, origin.z - center.z };
    float b = oc.x * dir.x + oc.y * dir.y + oc.z * dir.z;
    float c = oc.x * oc.x + oc.y * oc.y + oc.z * oc.z - radius * radius;
    float h = b * b - c;
    if (h < 0.0f) { return false; }
    h = sqrtf(h);
    float t = -b - h;
    if (t < 0.002f) {
        t = -b + h;
        if (t < 0.002f) { return false; }
    }
    *tOut = t;
    return true;
}

static void spawn_particles(Game *game, Vector3 pos, Vector3 dir,
                            Color color, int count, float speed,
                            float size) {
    Vector3 base = dir;
    float len = sqrtf(base.x * base.x + base.y * base.y + base.z * base.z);
    if (len < 0.001f) {
        base = (Vector3){ 0.0f, 1.0f, 0.0f };
    } else {
        base.x /= len; base.y /= len; base.z /= len;
    }
    for (int i = 0; i < count; i++) {
        Particle *p = NULL;
        for (int j = 0; j < MAX_PARTICLES; j++) {
            if (!game->particles[j].active) {
                p = &game->particles[j];
                break;
            }
        }
        if (!p) { return; }
        float rx = (float)GetRandomValue(-100, 100) / 100.0f;
        float ry = (float)GetRandomValue(-100, 100) / 100.0f;
        float rz = (float)GetRandomValue(-100, 100) / 100.0f;
        Vector3 vel = { base.x * 0.65f + rx * 0.95f,
                        base.y * 0.45f + ry * 0.85f + 0.45f,
                        base.z * 0.65f + rz * 0.95f };
        float vlen = sqrtf(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z);
        if (vlen < 0.001f) { vlen = 1.0f; }
        float spd = speed * (0.45f
                             + (float)GetRandomValue(0, 100) / 100.0f);
        p->active = true;
        p->pos = pos;
        p->vel = (Vector3){ vel.x / vlen * spd, vel.y / vlen * spd,
                            vel.z / vlen * spd };
        p->maxLife = 0.22f
                     + (float)GetRandomValue(0, 30) / 100.0f;
        p->life = p->maxLife;
        p->size = size * (0.6f
                          + (float)GetRandomValue(0, 70) / 100.0f);
        p->color = color;
    }
}

static void update_particles(Game *game, float dt) {
    for (int i = 0; i < MAX_PARTICLES; i++) {
        Particle *p = &game->particles[i];
        if (!p->active) { continue; }
        p->life -= dt;
        if (p->life <= 0.0f) {
            p->active = false;
            continue;
        }
        p->vel.y -= 11.0f * dt;
        p->vel.x *= expf(-dt * 1.6f);
        p->vel.z *= expf(-dt * 1.6f);
        p->pos.x += p->vel.x * dt;
        p->pos.y += p->vel.y * dt;
        p->pos.z += p->vel.z * dt;
    }
}


#define WEAPON_COUNT 3
static const WeaponStats WEAPONS[WEAPON_COUNT] = {
    {"PULSE RIFLE", 12, 34.0f, 0.115f, 1.15f, 220.0f, 0.020f, 0.045f, 0.0015f, false, (Color){255, 240, 170, 255}},
    {"ARC SMG", 30, 15.0f, 0.072f, 1.35f, 140.0f, 0.012f, 0.030f, 0.012f, false, (Color){255, 170, 90, 255}},
    {"RAIL CANNON", 4, 110.0f, 0.75f, 1.8f, 300.0f, 0.075f, 0.18f, 0.0f, true, (Color){90, 220, 255, 255}}
};

const char *game_weapon_name(int weapon) { return WEAPONS[weapon].name; }
int game_weapon_capacity(int weapon) { return WEAPONS[weapon].magSize; }
static void damage_player(Game *game, float amount) {
    if (game->state != STATE_PLAY) { return; }
    game->health -= amount;
    game->regenDelay = 6.0f;
    game->damageFlash = clampf(game->damageFlash + amount * 0.045f, 0.0f, 1.0f);
    game->shake = clampf(game->shake + amount * 0.030f, 0.0f, 1.0f);
    Vector3 hit = { game->pos.x, game->pos.y + 1.05f, game->pos.z };
    Vector3 up = { 0.0f, 1.0f, 0.0f };
    spawn_particles(game, hit, up, (Color){ 255, 70, 60, 255 }, 6,
                    2.6f, 0.035f);
    audio_play(SND_HURT);
    if (game->health <= 0.0f) {
        game->health = 0.0f;
        game->state = STATE_LOSE;
        ShowCursor();
    }
}

static void add_drop(Game *game, Vector3 pos) {
    for (int i = 0; i < MAX_DROPS; i++) {
        if (!game->drops[i].active) {
            game->drops[i].active = true;
            game->drops[i].type = 0;
            game->drops[i].pos = pos;
            game->drops[i].spin = (float)GetRandomValue(0, 628) / 100.0f;
            return;
        }
    }
}

static void kill_enemy(Game *game, Enemy *e, Vector3 at, Vector3 dir) {
    e->alive = false;
    game->kills++;
    game->killFlash = 1.0f;
    game->shake = clampf(game->shake + 0.16f, 0.0f, 1.0f);
    spawn_particles(game, at, dir, (Color){ 255, 220, 140, 255 },
                    18, 5.2f, 0.060f);
    audio_play(SND_KILL);
    if (GetRandomValue(0, 99) < 32) {
        Vector3 dropPos = e->pos;
        Vector3 ground;
        if (level_ground_at(&game->level, dropPos.x, dropPos.z,
                            dropPos.y + 2.0f, 20.0f, &ground, NULL)) {
            dropPos = ground;
        }
        dropPos.y += 0.35f;
        add_drop(game, dropPos);
    }
    game->enemyAlive--;
    if (game->enemyAlive < 0) { game->enemyAlive = 0; }
}

void game_spawn_enemy(Game *game, bool initial) {
    Level *level = &game->level;
    Vector3 p = { 0 };
    bool found = false;
    for (int attempt = 0; attempt < 120; attempt++) {
        Vector3 candidate;
        if (!level_find_open_point(level, &candidate,
                                   level->baseHeight - 1.8f,
                                   level->baseHeight + 4.5f)) {
            continue;
        }
        float d = horizontal_distance(candidate, game->pos);
        float minD = initial ? 16.0f : 22.0f;
        if (d < minD || d > 90.0f) { continue; }
        p = candidate;
        found = true;
        break;
    }
    if (!found) {
        p = level->spawn;
        p.x += (float)GetRandomValue(-40, 40);
        p.z += (float)GetRandomValue(-40, 40);
        Vector3 ground;
        if (level_ground_at(level, p.x, p.z, level->spawn.y + 6.0f,
                            20.0f, &ground, NULL)) {
            p = ground;
        }
    }

    for (int i = 0; i < MAX_ENEMIES; i++) {
        Enemy *e = &game->enemies[i];
        if (e->alive) { continue; }
        memset(e, 0, sizeof(*e));
        e->alive = true;
        e->pos = (Vector3){ p.x, p.y + 1.35f, p.z };
        e->home = p;
        e->state = ENEMY_CHASE;
        e->lastSeen = game->pos;
        e->patrol = p;
        e->patrolTimer = 1.0f + (float)GetRandomValue(0, 300) / 100.0f;
        e->angle = (float)GetRandomValue(0, 628) / 100.0f;
        e->bob = (float)GetRandomValue(0, 628) / 100.0f;
        e->strafeDir = GetRandomValue(0, 1) ? 1 : -1;
        e->strafeTimer = 1.4f + (float)GetRandomValue(0, 200) / 100.0f;
        e->facing = atan2f(game->pos.x - p.x, game->pos.z - p.z);

        if (initial) {
            e->type = game->enemyAlive >= 2 ? ENEMY_RANGED : ENEMY_MELEE;
        } else {
            int roll = GetRandomValue(0, 99);
            e->type = ENEMY_MELEE;
            if (game->coresCollected >= 4 && roll < 22) {
                e->type = ENEMY_TANK;
            } else if (game->coresCollected >= 1 && roll < 50) {
                e->type = ENEMY_RANGED;
            } else if (roll < 12) {
                e->type = ENEMY_RANGED;
            }
        }

        float coreScale = (float)game->coresCollected;
        if (e->type == ENEMY_RANGED) {
            e->hp = 60.0f + coreScale * 6.0f;
            e->speed = 3.0f + coreScale * 0.18f;
            e->attackTimer = 2.0f;
            e->fireTimer = 1.0f + (float)GetRandomValue(0, 80) / 100.0f;
        } else if (e->type == ENEMY_TANK) {
            e->hp = 240.0f + coreScale * 20.0f;
            e->speed = 1.8f + coreScale * 0.10f;
            e->attackTimer = 0.9f + (float)GetRandomValue(0, 40) / 100.0f;
        } else {
            e->hp = 80.0f + coreScale * 8.0f;
            e->speed = 2.8f + coreScale * 0.22f
                       + (float)GetRandomValue(0, 50) / 100.0f;
            e->attackTimer = 0.6f + (float)GetRandomValue(0, 60) / 100.0f;
        }
        if (e->speed > 5.5f) { e->speed = 5.5f; }
        TraceLog(LOG_INFO, "ENEMY type=%d spawned at (%.1f, %.1f, %.1f)",
                 e->type, p.x, p.y, p.z);
        game->enemyAlive++;
        return;
    }
}

static void place_cores(Game *game) {
    Level *level = &game->level;
    int placed = 0;
    for (int i = 0; i < MAX_CORES; i++) {
        Vector3 chosen = level->spawn;
        bool found = false;
        for (int attempt = 0; attempt < 260; attempt++) {
            Vector3 candidate;
            if (!level_find_open_point(level, &candidate,
                                       level->baseHeight - 1.4f,
                                       level->baseHeight + 2.6f)) {
                continue;
            }
            float d = horizontal_distance(candidate, level->spawn);
            if (d < 18.0f || d > 115.0f) { continue; }
            bool tooClose = false;
            for (int j = 0; j < placed; j++) {
                if (horizontal_distance(candidate, game->cores[j].pos) < 22.0f) {
                    tooClose = true;
                    break;
                }
            }
            if (tooClose) { continue; }
            chosen = candidate;
            found = true;
            break;
        }
        if (!found) {
            float angle = (float)i * 1.2566f + 0.4f;
            float distance = 28.0f + (float)i * 12.0f;
            Vector3 probe = level->spawn;
            probe.x += sinf(angle) * distance;
            probe.z += cosf(angle) * distance;
            Vector3 ground;
            if (level_ground_at(level, probe.x, probe.z,
                                level->spawn.y + 8.0f, 30.0f, &ground, NULL)) {
                chosen = ground;
            }
        }
        game->cores[i].pos = chosen;
        game->cores[i].active = true;
        TraceLog(LOG_INFO, "CORE %d at (%.1f, %.1f, %.1f)%s", i,
                 chosen.x, chosen.y, chosen.z, found ? "" : " [fallback]");
        game->cores[i].spin = (float)GetRandomValue(0, 628) / 100.0f;
    }
    game->coresCollected = 0;
    game->extractionActive = false;
}

void game_reset(Game *game) {
    Level *level = &game->level;
    game->pos = level->spawn;
    game->pos.y += 0.05f;
    game->velocity = (Vector3){ 0.0f, 0.0f, 0.0f };
    game->grounded = true;

    float dx = (level->bounds.min.x + level->bounds.max.x) * 0.5f - game->pos.x;
    float dz = (level->bounds.min.z + level->bounds.max.z) * 0.5f - game->pos.z;
    if (fabsf(dx) + fabsf(dz) < 0.01f) { dz = 1.0f; }
    game->yaw = atan2f(dx, dz);
    game->pitch = -0.03f;
    game->recoil = 0.0f;
    game->bobPhase = 0.0f;
    game->stepShake = 0.0f;

    game->health = 100.0f;
    game->maxHealth = 100.0f;
    game->regenDelay = 0.0f;
    game->damageFlash = 0.0f;

    game->weapon = 0;
    game->ammo = WEAPONS[0].magSize;
    game->reloading = false;
    game->reloadTimer = 0.0f;
    game->fireCooldown = 0.0f;
    game->muzzleTimer = 0.0f;
    game->tracerTimer = 0.0f;
    game->hitMarker = 0.0f;
    game->shake = 0.0f;
    game->killFlash = 0.0f;
    game->pulseCooldown = 0.0f;
    game->pulseTimer = 0.0f;
    game->pulseRadius = 0.0f;
    game->pulseOrigin = game->pos;

    memset(game->particles, 0, sizeof(game->particles));
    memset(game->enemies, 0, sizeof(game->enemies));
    memset(game->enemyTracers, 0, sizeof(game->enemyTracers));
    memset(game->drops, 0, sizeof(game->drops));
    game->enemyAlive = 0;
    game->spawnTimer = 3.0f;

    game->kills = 0;
    game->shotsFired = 0;
    game->shotsHit = 0;
    game->frames = 0;
    game->playTime = 0.0f;
    game->message[0] = '\0';
    game->messageTimer = 0.0f;

    place_cores(game);
    for (int i = 0; i < 3; i++) { game_spawn_enemy(game, true); }
    game_set_message(game, "RECOVER THE MAGNETAR CORES");
}

static void move_axis(Game *game, float dx, float dz) {
    float length = sqrtf(dx * dx + dz * dz);
    if (length < 1e-6f) { return; }
    Level *level = &game->level;
    Vector3 dir = { dx / length, 0.0f, dz / length };

    /* Refuse to walk into a ledge taller than the step height. */
    Vector3 targetGround;
    bool hasGround = level_ground_at(level, game->pos.x + dx, game->pos.z + dz,
                                     game->pos.y + PLAYER_STEP + 0.5f,
                                     PLAYER_STEP + 3.5f, &targetGround, NULL);
    if (hasGround && targetGround.y > game->pos.y + PLAYER_STEP + 0.02f) {
        return;
    }

    /* Wall probe at chest height. */
    Vector3 from = { game->pos.x, game->pos.y + 1.05f, game->pos.z };
    RayCollision hit;
    float reach = length + PLAYER_RADIUS;
    if (level_raycast(level, from, dir, reach, &hit)) {
        float allowed = hit.distance - PLAYER_RADIUS;
        if (allowed < 0.0f) { allowed = 0.0f; }
        if (allowed < length) {
            game->pos.x += dir.x * allowed;
            game->pos.z += dir.z * allowed;
            return;
        }
    }
    game->pos.x += dx;
    game->pos.z += dz;
}

static void update_player(Game *game, float dt) {
    Level *level = &game->level;

    Vector3 forward = { sinf(game->yaw), 0.0f, cosf(game->yaw) };
    Vector3 right = { cosf(game->yaw), 0.0f, -sinf(game->yaw) };
    float ix = 0.0f;
    float iz = 0.0f;
    if (IsKeyDown(KEY_W) || IsKeyDown(KEY_UP)) { iz += 1.0f; }
    if (IsKeyDown(KEY_S) || IsKeyDown(KEY_DOWN)) { iz -= 1.0f; }
    if (IsKeyDown(KEY_D) || IsKeyDown(KEY_RIGHT)) { ix += 1.0f; }
    if (IsKeyDown(KEY_A) || IsKeyDown(KEY_LEFT)) { ix -= 1.0f; }

    float startX = game->pos.x;
    float startZ = game->pos.z;
    bool wasGrounded = game->grounded;
    float preFallSpeed = game->velocity.y;

    float mx = forward.x * iz + right.x * ix;
    float mz = forward.z * iz + right.z * ix;
    float mlen = sqrtf(mx * mx + mz * mz);
    bool moving = mlen > 0.001f;
    if (moving) {
        mx /= mlen;
        mz /= mlen;
    }

    bool sprint = IsKeyDown(KEY_LEFT_SHIFT);
    float speed = sprint ? RUN_SPEED : WALK_SPEED;
    if (moving) {
        float dist = speed * dt;
        move_axis(game, mx * dist, 0.0f);
        move_axis(game, 0.0f, mz * dist);
        game->bobPhase += dt * (sprint ? 13.0f : 9.0f);
        game->stepShake = sinf(game->bobPhase) * (sprint ? 0.028f : 0.016f);
    } else {
        game->stepShake *= 0.85f;
    }

    if (IsKeyPressed(KEY_SPACE) && game->grounded) {
        game->velocity.y = JUMP_SPEED;
        game->grounded = false;
    }

    if (!game->grounded) {
        game->velocity.y -= GRAVITY * dt;
    } else {
        game->velocity.y = 0.0f;
    }

    float oldY = game->pos.y;
    game->pos.y += game->velocity.y * dt;

    Vector3 ground;
    if (level_ground_at(level, game->pos.x, game->pos.z,
                        oldY + PLAYER_STEP + 0.6f, 60.0f, &ground, NULL)) {
        if (game->pos.y <= ground.y + 0.012f) {
            game->pos.y = ground.y;
            game->velocity.y = 0.0f;
            game->grounded = true;
        } else if (game->grounded && game->pos.y - ground.y < 0.66f) {
            game->pos.y = ground.y;
            game->velocity.y = 0.0f;
            game->grounded = true;
        } else {
            game->grounded = false;
        }
    } else {
        game->grounded = false;
    }

    if (game->pos.y < level->bounds.min.y - 25.0f) {
        game->pos = level->spawn;
        game->pos.y += 0.1f;
        game->velocity.y = 0.0f;
        game->grounded = true;
        damage_player(game, 12.0f);
        game_set_message(game, "SIGNAL LOST - REBOOTING AT INSERTION");
    }

    float movedX = game->pos.x - startX;
    float movedZ = game->pos.z - startZ;
    float planarSpeed = sqrtf(movedX * movedX + movedZ * movedZ)
                        / (dt > 1e-5f ? dt : 1.0f);
    float targetBlend = moving ? 1.0f : 0.0f;
    game->moveBlend += (targetBlend - game->moveBlend)
                       * clampf(dt * 9.0f, 0.0f, 1.0f);
    float speedFactor = clampf(planarSpeed / RUN_SPEED, 0.0f, 1.0f);
    float idleSway = sinf(game->time * 1.7f) * 0.006f;
    game->bodyBob = sinf(game->bobPhase * 2.0f) * 0.026f * game->moveBlend
                    + idleSway;
    float targetLean = iz * (sprint ? 0.13f : 0.085f)
                       + speedFactor * 0.02f;
    float targetRoll = -ix * 0.085f * game->moveBlend;
    game->bodyLean += (targetLean - game->bodyLean)
                      * clampf(dt * 10.0f, 0.0f, 1.0f);
    game->bodyRoll += (targetRoll - game->bodyRoll)
                      * clampf(dt * 12.0f, 0.0f, 1.0f);
    if (!wasGrounded && game->grounded && preFallSpeed < -2.0f) {
        game->bodyLand = clampf(preFallSpeed * 0.012f, -0.11f, 0.0f);
    }
    game->bodyLand *= expf(-dt * 8.0f);

    if (game->regenDelay > 0.0f) {
        game->regenDelay -= dt;
    } else if (game->health < game->maxHealth) {
        game->health = clampf(game->health + 5.5f * dt, 0.0f,
                              game->maxHealth);
    }
}

static float angle_approach(float current, float target, float maxStep) {
    float delta = target - current;
    while (delta > PI) { delta -= 2.0f * PI; }
    while (delta < -PI) { delta += 2.0f * PI; }
    if (delta > maxStep) { delta = maxStep; }
    if (delta < -maxStep) { delta = -maxStep; }
    return current + delta;
}

static float enemy_view_range(const Enemy *e) {
    if (e->type == ENEMY_RANGED) { return 50.0f; }
    if (e->type == ENEMY_TANK) { return 38.0f; }
    return 42.0f;
}

static bool enemy_can_see(Game *game, Enemy *e, float dist) {
    if (dist > enemy_view_range(e)) { return false; }
    if (fabsf(e->pos.y - (game->pos.y + 1.0f)) > 5.5f) { return false; }

    Vector3 from = { e->pos.x, e->pos.y + 0.45f, e->pos.z };
    Vector3 to = { game->pos.x, game->pos.y + 1.05f, game->pos.z };
    Vector3 dir = { to.x - from.x, to.y - from.y, to.z - from.z };
    float len = sqrtf(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z);
    if (len < 0.01f) { return true; }
    dir.x /= len; dir.y /= len; dir.z /= len;
    RayCollision hit;
    if (len > 0.4f
        && level_raycast(&game->level, from, dir, len - 0.20f, &hit)) {
        return false;
    }
    return true;
}

static void enemy_add_tracer(Game *game, Vector3 start, Vector3 end) {
    for (int i = 0; i < MAX_ENEMY_TRACERS; i++) {
        EnemyTracer *t = &game->enemyTracers[i];
        if (t->active) { continue; }
        t->active = true;
        t->start = start;
        t->end = end;
        t->life = 0.20f;
        return;
    }
}

static void enemy_move(Game *game, Enemy *e, float dx, float dz,
                       float step) {
    if (step <= 0.0f) { return; }
    Level *level = &game->level;
    float radius = e->type == ENEMY_TANK ? 0.85f : 0.65f;
    Vector3 probe = e->pos;
    RayCollision hit;
    bool blockedX = false;
    if (fabsf(dx) > 0.001f) {
        Vector3 dirX = { dx, 0.0f, 0.0f };
        if (level_raycast(level, probe, dirX, step + radius, &hit)) {
            blockedX = true;
        }
    }
    if (!blockedX) { e->pos.x += dx * step; }

    probe = e->pos;
    bool blockedZ = false;
    if (fabsf(dz) > 0.001f) {
        Vector3 dirZ = { 0.0f, 0.0f, dz };
        if (level_raycast(level, probe, dirZ, step + radius, &hit)) {
            blockedZ = true;
        }
    }
    if (!blockedZ) { e->pos.z += dz * step; }

    if (blockedX && blockedZ) {
        e->pos.x += dz * step * 0.8f;
        e->pos.z -= dx * step * 0.8f;
    }
}

static void enemy_snap_ground(Game *game, Enemy *e, float dt) {
    Vector3 ground;
    if (level_ground_at(&game->level, e->pos.x, e->pos.z, e->pos.y + 2.0f,
                        30.0f, &ground, NULL)) {
        float targetY = ground.y + 1.35f;
        e->pos.y += (targetY - e->pos.y) * clampf(dt * 6.0f, 0.0f, 1.0f);
        if (fabsf(targetY - e->pos.y) > 3.0f) { e->pos.y = targetY; }
    }
}

static void enemy_pick_patrol(Game *game, Enemy *e) {
    Level *level = &game->level;
    for (int attempt = 0; attempt < 8; attempt++) {
        float a = (float)GetRandomValue(0, 628) / 100.0f;
        float radius = 3.0f + (float)GetRandomValue(0, 600) / 100.0f;
        Vector3 candidate = { e->home.x + sinf(a) * radius, e->home.y,
                              e->home.z + cosf(a) * radius };
        Vector3 ground;
        if (level_ground_at(level, candidate.x, candidate.z,
                            e->home.y + 4.0f, 12.0f, &ground, NULL)) {
            e->patrol = ground;
            return;
        }
    }
    e->patrol = e->home;
}

static void enemy_fire(Game *game, Enemy *e) {
    Vector3 from = { e->pos.x, e->pos.y + 0.55f, e->pos.z };
    Vector3 to = { game->pos.x, game->pos.y + 1.05f, game->pos.z };
    enemy_add_tracer(game, from, to);
    e->flash = 0.75f;
    e->fireTimer = 1.45f + (float)GetRandomValue(0, 70) / 100.0f;
    game->hurtDirection = atan2f(e->pos.x - game->pos.x,
                                 e->pos.z - game->pos.z);
    audio_play(SND_SHOOT);
    damage_player(game, 4.5f + (float)game->coresCollected * 0.35f);
}

static void update_enemy_tracers(Game *game, float dt) {
    for (int i = 0; i < MAX_ENEMY_TRACERS; i++) {
        EnemyTracer *t = &game->enemyTracers[i];
        if (!t->active) { continue; }
        t->life -= dt;
        if (t->life <= 0.0f) { t->active = false; }
    }
}

static void update_enemies(Game *game, float dt) {
    int alive = 0;
    for (int i = 0; i < MAX_ENEMIES; i++) {
        Enemy *e = &game->enemies[i];
        if (!e->alive) { continue; }
        alive++;

        e->flash = clampf(e->flash - dt * 4.0f, 0.0f, 1.0f);
        e->stagger = clampf(e->stagger - dt * 4.0f, 0.0f, 1.0f);
        e->bob += dt * (3.0f + e->speed * 1.6f);
        if (e->attackTimer > 0.0f) { e->attackTimer -= dt; }
        if (e->fireTimer > 0.0f) { e->fireTimer -= dt; }

        float dx = game->pos.x - e->pos.x;
        float dz = game->pos.z - e->pos.z;
        float dist = sqrtf(dx * dx + dz * dz);
        float ndx = dx, ndz = dz;
        if (dist > 0.001f) { ndx /= dist; ndz /= dist; }

        bool sees = enemy_can_see(game, e, dist);
        if (sees) {
            e->state = ENEMY_CHASE;
            e->lastSeen = game->pos;
            e->lostTimer = 0.0f;
        } else {
            e->lostTimer += dt;
        }

        float moveX = 0.0f;
        float moveZ = 0.0f;
        float step = 0.0f;
        bool moving = false;

        if (e->state == ENEMY_PATROL) {
            e->patrolTimer -= dt;
            if (e->patrolTimer <= 0.0f) {
                enemy_pick_patrol(game, e);
                e->patrolTimer = 3.0f
                                 + (float)GetRandomValue(0, 400) / 100.0f;
            }
            float pdx = e->patrol.x - e->pos.x;
            float pdz = e->patrol.z - e->pos.z;
            float pd = sqrtf(pdx * pdx + pdz * pdz);
            if (pd > 0.8f) {
                moveX = pdx / pd;
                moveZ = pdz / pd;
                step = e->speed * 0.45f * dt;
                moving = true;
            }
        } else if (e->state == ENEMY_INVESTIGATE) {
            e->stateTimer -= dt;
            float pdx = e->lastSeen.x - e->pos.x;
            float pdz = e->lastSeen.z - e->pos.z;
            float pd = sqrtf(pdx * pdx + pdz * pdz);
            if (pd > 1.2f) {
                moveX = pdx / pd;
                moveZ = pdz / pd;
                step = e->speed * 0.80f * dt;
                moving = true;
            }
            if (pd < 1.2f || e->stateTimer <= 0.0f) {
                e->state = ENEMY_PATROL;
                e->patrolTimer = 0.0f;
            }
        }

        if (e->state == ENEMY_CHASE) {
            if (!sees && e->lostTimer > 3.0f
                && dist > enemy_view_range(e) * 0.75f) {
                e->state = ENEMY_INVESTIGATE;
                e->stateTimer = 5.0f;
            } else if (e->type == ENEMY_RANGED) {
                if (dist > 15.0f) {
                    moveX = ndx;
                    moveZ = ndz;
                    step = e->speed * dt;
                    moving = true;
                } else if (dist < 8.5f) {
                    moveX = -ndx;
                    moveZ = -ndz;
                    step = e->speed * dt;
                    moving = true;
                } else {
                    e->strafeTimer -= dt;
                    if (e->strafeTimer <= 0.0f) {
                        e->strafeDir = -e->strafeDir;
                        e->strafeTimer = 1.4f
                                         + (float)GetRandomValue(0, 160)
                                               / 100.0f;
                    }
                    moveX = -ndz * (float)e->strafeDir;
                    moveZ = ndx * (float)e->strafeDir;
                    step = e->speed * 0.72f * dt;
                    moving = true;
                }
                if (sees && dist < 30.0f && e->fireTimer <= 0.0f) {
                    enemy_fire(game, e);
                }
            } else {
                float range = e->type == ENEMY_TANK ? 2.9f : 2.25f;
                if (dist > range * 0.92f) {
                    moveX = ndx;
                    moveZ = ndz;
                    step = e->speed * dt;
                    moving = true;
                }
                float vertical = fabsf(e->pos.y - (game->pos.y + 1.2f));
                if (dist < range && vertical < 2.8f
                    && e->attackTimer <= 0.0f) {
                    float dmg = e->type == ENEMY_TANK ? 14.0f : 8.5f;
                    float interval = e->type == ENEMY_TANK ? 1.15f : 0.85f;
                    e->attackTimer = interval;
                    e->flash = 1.0f;
                    damage_player(game, dmg);
                    game->hurtDirection = atan2f(e->pos.x - game->pos.x,
                                                 e->pos.z - game->pos.z);
                    float push = e->type == ENEMY_TANK ? 0.42f : 0.25f;
                    move_axis(game, -ndx * push, 0.0f);
                    move_axis(game, 0.0f, -ndz * push);
                }
            }
        }

        if (moving) {
            enemy_move(game, e, moveX, moveZ, step);
        }

        float targetFacing = e->facing;
        if (sees || e->state == ENEMY_CHASE) {
            targetFacing = atan2f(dx, dz);
        } else if (moving) {
            targetFacing = atan2f(moveX, moveZ);
        }
        e->facing = angle_approach(e->facing, targetFacing, dt * 7.0f);

        enemy_snap_ground(game, e, dt);
    }
    game->enemyAlive = alive;

    game->spawnTimer -= dt;
    int maxAlive = 4 + game->coresCollected * 3;
    if (maxAlive > 20) { maxAlive = 20; }
    if (game->extractionActive) {
        maxAlive = 10;
        game->spawnTimer -= dt * 2.0f;
    }
    if (game->enemyAlive < maxAlive && game->spawnTimer <= 0.0f) {
        game_spawn_enemy(game, false);
        float delay = 4.2f - (float)game->coresCollected * 0.45f;
        if (delay < 1.2f) { delay = 1.2f; }
        game->spawnTimer = delay;
    }

    update_enemy_tracers(game, dt);
}

static void update_pickups(Game *game, float dt) {
    for (int i = 0; i < MAX_CORES; i++) {
        CorePickup *c = &game->cores[i];
        if (!c->active) { continue; }
        c->spin += dt * 1.8f;
        Vector3 center = { c->pos.x, c->pos.y + 1.10f, c->pos.z };
        if (horizontal_distance(game->pos, c->pos) < 2.4f
            && fabsf((game->pos.y + 1.0f) - center.y) < 2.4f) {
            c->active = false;
            game->coresCollected++;
            game->health = clampf(game->health + 12.0f, 0.0f, game->maxHealth);
            audio_play(SND_PICKUP);
            char msg[128];
            if (game->coresCollected >= MAX_CORES) {
                game->extractionActive = true;
                snprintf(msg, sizeof(msg), "ALL CORES RECOVERED - RETURN TO EXTRACTION");
            } else {
                snprintf(msg, sizeof(msg), "CORE RECOVERED  %d / %d",
                         game->coresCollected, MAX_CORES);
            }
            game_set_message(game, msg);
        }
    }

    for (int i = 0; i < MAX_DROPS; i++) {
        Drop *d = &game->drops[i];
        if (!d->active) { continue; }
        d->spin += dt * 2.4f;
        if (horizontal_distance(game->pos, d->pos) < 1.9f
            && fabsf(game->pos.y - d->pos.y) < 2.2f) {
            if (game->health >= game->maxHealth - 0.5f) { continue; }
            d->active = false;
            game->health = clampf(game->health + 26.0f, 0.0f,
                                  game->maxHealth);
            audio_play(SND_PICKUP);
            game_set_message(game, "FIELD REPAIR +26");
        }
    }

    if (game->extractionActive) {
        if (horizontal_distance(game->pos, game->level.spawn) < 3.2f
            && fabsf(game->pos.y - game->level.spawn.y) < 3.0f) {
            game->state = STATE_WIN;
            audio_play(SND_WIN);
            ShowCursor();
        }
    }
}

static void update_weapon(Game *game, float dt) {
    if (game->fireCooldown > 0.0f) { game->fireCooldown -= dt; }
    if (game->muzzleTimer > 0.0f) { game->muzzleTimer -= dt; }
    if (game->tracerTimer > 0.0f) { game->tracerTimer -= dt; }
    if (game->hitMarker > 0.0f) { game->hitMarker -= dt; }
    if (game->killFlash > 0.0f) {
        game->killFlash = clampf(game->killFlash - dt * 3.5f, 0.0f, 1.0f);
    }
    if (game->pulseCooldown > 0.0f) { game->pulseCooldown -= dt; }
    if (game->pulseTimer > 0.0f) { game->pulseTimer -= dt; }
    game->recoil *= expf(-dt * 12.0f);

    if (game->reloading) {
        game->reloadTimer -= dt;
        if (game->reloadTimer <= 0.0f) {
            game->reloading = false;
            game->ammo = WEAPONS[game->weapon].magSize;
            audio_play(SND_RELOAD);
        }
    }

    if (IsKeyPressed(KEY_R) && !game->reloading && game->ammo < WEAPONS[game->weapon].magSize) {
        game->reloading = true;
        game->reloadTimer = 1.15f;
        audio_play(SND_RELOAD);
    }

    if (IsKeyPressed(KEY_ONE)) {
        game->weapon = 0;
        game->ammo = WEAPONS[0].magSize;
        game->fireCooldown = 0.0f;
        game->recoil = 0.0f;
    } else if (IsKeyPressed(KEY_TWO)) {
        game->weapon = 1;
        game->ammo = WEAPONS[1].magSize;
        game->fireCooldown = 0.0f;
        game->recoil = 0.0f;
    } else if (IsKeyPressed(KEY_THREE)) {
        game->weapon = 2;
        game->ammo = WEAPONS[2].magSize;
        game->fireCooldown = 0.0f;
        game->recoil = 0.0f;
    } else if (GetMouseWheelMove() > 0.0f) {
        game->weapon = (game->weapon + 1) % WEAPON_COUNT;
        game->ammo = WEAPONS[game->weapon].magSize;
        game->fireCooldown = 0.0f;
        game->recoil = 0.0f;
    } else if (GetMouseWheelMove() < 0.0f) {
        game->weapon = (game->weapon - 1 + WEAPON_COUNT) % WEAPON_COUNT;
        game->ammo = WEAPONS[game->weapon].magSize;
        game->fireCooldown = 0.0f;
        game->recoil = 0.0f;
    }

    if (IsMouseButtonDown(MOUSE_BUTTON_LEFT) && !game->reloading) {
        if (game->ammo > 0) {
            if (game->fireCooldown <= 0.0f) { game_shoot(game); }
        } else if (game->fireCooldown <= 0.0f) {
            audio_play(SND_EMPTY);
            game->fireCooldown = 0.30f;
            game->reloading = true;
            game->reloadTimer = 1.15f;
        }
    }
}

void game_shoot(Game *game) {
    if (game->ammo <= 0) { return; }
    game->ammo--;
    game->shotsFired++;
    game->fireCooldown = WEAPONS[game->weapon].fireInterval;
    game->recoil += WEAPONS[game->weapon].recoil;
    if (game->recoil > WEAPONS[game->weapon].maxRecoil) {
        game->recoil = WEAPONS[game->weapon].maxRecoil;
    }
    game->muzzleTimer = 0.065f;
    game->shake = clampf(game->shake + WEAPONS[game->weapon].shake, 0.0f, 1.0f);

    Vector3 dir = game_forward(game);
    Vector3 origin = { game->pos.x, game->pos.y + PLAYER_EYE, game->pos.z };
    Vector3 right = game_right(game);

    float maxDist = WEAPONS[game->weapon].range;
    RayCollision envHit;
    bool hasEnv = level_raycast(&game->level, origin, dir, maxDist, &envHit);
    if (hasEnv) { maxDist = envHit.distance; }

    int bestEnemy = -1;
    float bestDist = maxDist;
    for (int i = 0; i < MAX_ENEMIES; i++) {
        Enemy *e = &game->enemies[i];
        if (!e->alive) { continue; }
        float t = 0.0f;
        float radius = e->type == ENEMY_TANK ? 1.18f : 0.95f;
        if (ray_sphere(origin, dir, e->pos, radius, &t) && t < bestDist) {
            bestDist = t;
            bestEnemy = i;
        }
    }

    Vector3 end;
    if (bestEnemy >= 0) {
        Enemy *e = &game->enemies[bestEnemy];
        e->hp -= WEAPONS[game->weapon].damage;
        e->flash = 1.0f;
        e->stagger = e->type == ENEMY_TANK ? 0.10f : 0.22f;
        game->shotsHit++;
        game->hitMarker = 0.18f;
        audio_play(SND_HIT);
        end = (Vector3){ origin.x + dir.x * bestDist,
                         origin.y + dir.y * bestDist,
                         origin.z + dir.z * bestDist };
        spawn_particles(game, end, dir, WEAPONS[game->weapon].tracerColor,
                        8, 3.4f, 0.045f);
        game->shake = clampf(game->shake + 0.025f, 0.0f, 1.0f);
        if (e->hp <= 0.0f) {
            kill_enemy(game, e, end, dir);
        }
    } else if (hasEnv) {
        end = envHit.point;
        spawn_particles(game, end, dir, WEAPONS[game->weapon].tracerColor,
                        6, 2.2f, 0.035f);
    } else {
        end = (Vector3){ origin.x + dir.x * WEAPONS[game->weapon].range,
                         origin.y + dir.y * WEAPONS[game->weapon].range,
                         origin.z + dir.z * WEAPONS[game->weapon].range };
    }

    float spread = WEAPONS[game->weapon].spread;
    Vector3 spreadDir = dir;
    if (spread > 0.0f) {
        float sx = (float)GetRandomValue(-100, 100) / 100.0f * spread;
        float sz = (float)GetRandomValue(-100, 100) / 100.0f * spread;
        spreadDir = (Vector3){ dir.x + sx, dir.y, dir.z + sz };
        float slen = sqrtf(spreadDir.x * spreadDir.x + spreadDir.y * spreadDir.y + spreadDir.z * spreadDir.z);
        if (slen > 0.001f) {
            spreadDir.x /= slen;
            spreadDir.y /= slen;
            spreadDir.z /= slen;
        }
    }
    dir = spreadDir;

    game->tracerStart = (Vector3){ origin.x + dir.x * 0.55f
                                            + right.x * 0.14f - 0.06f * 0.0f,
                                   origin.y + dir.y * 0.55f - 0.10f,
                                   origin.z + dir.z * 0.55f
                                        + right.z * 0.14f };
    game->tracerEnd = end;
    game->tracerTimer = 0.055f;
    game->muzzlePos = game->tracerStart;
    audio_play(SND_SHOOT);
}

void game_use_pulse(Game *game) {
    if (game->state != STATE_PLAY) { return; }
    if (game->pulseCooldown > 0.0f) { return; }

    float radius = 9.0f + (float)game->coresCollected * 0.5f;
    game->pulseCooldown = 8.0f;
    game->pulseTimer = 0.50f;
    game->pulseRadius = radius;
    game->pulseOrigin = (Vector3){ game->pos.x, game->pos.y, game->pos.z };

    Vector3 up = { 0.0f, 1.0f, 0.0f };
    Vector3 center = { game->pos.x, game->pos.y + 0.6f, game->pos.z };
    spawn_particles(game, center, up, (Color){ 90, 220, 255, 255 }, 28,
                    6.5f, 0.055f);

    for (int i = 0; i < MAX_ENEMY_TRACERS; i++) {
        EnemyTracer *t = &game->enemyTracers[i];
        if (!t->active) { continue; }
        float dx = t->end.x - game->pos.x;
        float dz = t->end.z - game->pos.z;
        if (sqrtf(dx * dx + dz * dz) < radius + 4.0f) {
            t->active = false;
        }
    }

    for (int i = 0; i < MAX_DROPS; i++) {
        Drop *d = &game->drops[i];
        if (!d->active) { continue; }
        float dx = d->pos.x - game->pos.x;
        float dz = d->pos.z - game->pos.z;
        if (sqrtf(dx * dx + dz * dz) < radius + 3.0f) {
            d->pos = (Vector3){ game->pos.x, game->pos.y + 0.3f,
                                game->pos.z };
            spawn_particles(game, d->pos, up, (Color){ 90, 235, 150, 255 },
                            4, 2.5f, 0.035f);
        }
    }

    float damage = 14.0f + (float)game->coresCollected * 4.0f;
    for (int i = 0; i < MAX_ENEMIES; i++) {
        Enemy *e = &game->enemies[i];
        if (!e->alive) { continue; }
        float dx = e->pos.x - game->pos.x;
        float dz = e->pos.z - game->pos.z;
        float dist = sqrtf(dx * dx + dz * dz);
        float vertical = fabsf(e->pos.y - (game->pos.y + 1.0f));
        if (dist > radius || vertical > 5.0f) { continue; }

        e->hp -= damage;
        e->flash = 1.0f;
        e->stagger = 0.55f;
        e->state = ENEMY_CHASE;
        e->lastSeen = game->pos;
        e->lostTimer = 0.0f;
        if (dist > 0.15f) {
            float nx = dx / dist;
            float nz = dz / dist;
            float push = 0.4f + 1.9f * (1.0f - dist / radius);
            enemy_move(game, e, nx, nz, push);
        }
        Vector3 at = { e->pos.x, e->pos.y, e->pos.z };
        spawn_particles(game, at, up, (Color){ 90, 220, 255, 255 },
                        5, 3.6f, 0.040f);
        if (e->hp <= 0.0f) {
            kill_enemy(game, e, at, up);
        }
    }

    game->shake = clampf(game->shake + 0.30f, 0.0f, 1.0f);
    audio_play(SND_PULSE);
    game_set_message(game, "MAGNETAR PULSE");
}

void game_update(Game *game, float dt) {
    if (game->state != STATE_PLAY) { return; }
    game->time += dt;
    game->playTime += dt;
    game->frames++;

    if (IsCursorHidden()) {
        Vector2 delta = GetMouseDelta();
        game->yaw -= delta.x * 0.0026f;
        game->pitch -= delta.y * 0.0022f;
        game->pitch = clampf(game->pitch, -1.45f, 1.45f);
    }

    game->damageFlash = clampf(game->damageFlash - dt * 1.8f, 0.0f, 1.0f);
    if (game->messageTimer > 0.0f) { game->messageTimer -= dt; }

    update_player(game, dt);
    update_weapon(game, dt);
    if (IsKeyPressed(KEY_Q)) { game_use_pulse(game); }
    update_enemies(game, dt);
    update_pickups(game, dt);
    update_particles(game, dt);

    float eye = PLAYER_EYE + game->stepShake;
    Vector3 forward = game_forward(game);
    Vector3 eyePos = { game->pos.x, game->pos.y + eye, game->pos.z };

    if (game->viewMode == VIEW_THIRD) {
        Vector3 flat = { sinf(game->yaw), 0.0f, cosf(game->yaw) };
        Vector3 pivot = { game->pos.x, game->pos.y + PLAYER_EYE * 0.80f,
                          game->pos.z };
        Vector3 desired = { game->pos.x - flat.x * 5.2f,
                            game->pos.y + eye + 1.90f,
                            game->pos.z - flat.z * 5.2f };
        Vector3 toCam = { desired.x - pivot.x, desired.y - pivot.y,
                          desired.z - pivot.z };
        float len = sqrtf(toCam.x * toCam.x + toCam.y * toCam.y
                          + toCam.z * toCam.z);
        if (len > 0.01f) {
            Vector3 dir = { toCam.x / len, toCam.y / len, toCam.z / len };
            RayCollision hit;
            if (level_raycast(&game->level, pivot, dir, len + 0.35f, &hit)) {
                float allowed = hit.distance - 0.30f;
                if (allowed < 0.30f) { allowed = 0.30f; }
                desired = (Vector3){ pivot.x + dir.x * allowed,
                                     pivot.y + dir.y * allowed,
                                     pivot.z + dir.z * allowed };
            }
        }
        Vector3 ground;
        if (level_ground_at(&game->level, desired.x, desired.z,
                            desired.y + 1.0f,
                            desired.y - game->level.bounds.min.y + 2.0f,
                            &ground, NULL)) {
            if (desired.y < ground.y + 0.35f) {
                desired.y = ground.y + 0.35f;
            }
        }
        game->camera.position = desired;
        game->camera.target = (Vector3){ eyePos.x + forward.x * 20.0f,
                                         eyePos.y + forward.y * 20.0f,
                                         eyePos.z + forward.z * 20.0f };
    } else {
        game->camera.position = eyePos;
        game->camera.target = (Vector3){ eyePos.x + forward.x,
                                         eyePos.y + forward.y,
                                         eyePos.z + forward.z };
    }
    if (game->shake > 0.001f) {
        float t = game->time;
        float ax = game->shake * (sinf(t * 91.0f) * 0.020f
                                  + sinf(t * 151.0f + 0.7f) * 0.012f);
        float ay = game->shake * (sinf(t * 83.0f + 1.7f) * 0.018f
                                  + sinf(t * 139.0f) * 0.010f);
        Vector3 viewTo = { game->camera.target.x - game->camera.position.x,
                           game->camera.target.y - game->camera.position.y,
                           game->camera.target.z - game->camera.position.z };
        float viewDist = sqrtf(viewTo.x * viewTo.x + viewTo.y * viewTo.y
                               + viewTo.z * viewTo.z);
        Vector3 flatRight = { cosf(game->yaw), 0.0f, -sinf(game->yaw) };
        game->camera.target.x += flatRight.x * ay * viewDist;
        game->camera.target.y += ax * viewDist;
        game->camera.target.z += flatRight.z * ay * viewDist;
        game->camera.position.x += flatRight.x * game->shake * 0.020f
                                    * sinf(t * 117.0f);
        game->camera.position.y += game->shake * 0.014f * sinf(t * 131.0f);
        game->camera.position.z += flatRight.z * game->shake * 0.020f
                                    * sinf(t * 117.0f);
    }
    game->shake *= expf(-dt * 6.5f);
    if (game->shake < 0.001f) { game->shake = 0.0f; }
    game->camera.up = (Vector3){ 0.0f, 1.0f, 0.0f };
    game->camera.fovy = 74.0f;

    game->camera.projection = CAMERA_PERSPECTIVE;
}
