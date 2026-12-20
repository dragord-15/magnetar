#ifndef MAGNETAR_GAME_H
#define MAGNETAR_GAME_H

#include "raylib.h"

#include <math.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_ENEMIES 8
#define MAX_CORES 6
#define SND_SHOOT 0
#define SND_HIT 1
#define SND_PICKUP 2
#define SND_HURT 3
#define SND_KILL 4
#define SND_RELOAD 5
#define SND_WIN 6
#define SND_EMPTY 7
#define SND_PULSE 8
#define SND_COUNT 9

#define MAX_DROPS 12
#define MAX_PARTICLES 96
#define MAX_ENEMY_TRACERS 16
#define MAX_LEVEL_MESHES 512
#define PLAYER_EYE 1.62f
#define PLAYER_RADIUS 0.32f
#define PLAYER_STEP 0.48f
#define WALK_SPEED 4.2f
#define RUN_SPEED 6.5f
#define GRAVITY 22.0f
#define JUMP_SPEED 8.0f

typedef enum GameState { STATE_MENU, STATE_PLAY, STATE_PAUSE, STATE_WIN, STATE_LOSE, STATE_LOGIN } GameState;
typedef enum ViewMode { VIEW_FIRST, VIEW_THIRD } ViewMode;
typedef enum EnemyType { ENEMY_MELEE, ENEMY_RANGED, ENEMY_TANK, ENEMY_TYPE_COUNT } EnemyType;
typedef enum EnemyState { ENEMY_PATROL, ENEMY_INVESTIGATE, ENEMY_CHASE } EnemyState;

typedef struct LevelMesh {
    char name[96];
    Mesh mesh;
    Material material;
    Texture2D texture;
    BoundingBox bounds;
    bool hasTexture;
} LevelMesh;

typedef struct BvhNode {
    BoundingBox box;
    int left, right, start, count;
} BvhNode;

typedef struct Level {
    LevelMesh meshes[MAX_LEVEL_MESHES];
    int meshCount;
    BoundingBox bounds;
    Vector3 spawn;
    float baseHeight;
    char assetRoot[512];
    Vector3 *triVerts;
    int *triOrder;
    BvhNode *nodes;
    int triCount, nodeCount;
} Level;

typedef struct Enemy {
    Vector3 pos, home, patrol, lastSeen;
    EnemyType type;
    EnemyState state;
    bool alive;
    float hp, speed, facing, angle, bob, flash;
    float attackTimer, fireTimer, lostTimer, patrolTimer, stateTimer;
    float stagger, strafeDir, strafeTimer;
} Enemy;

typedef struct CorePickup { Vector3 pos; bool active; float spin; } CorePickup;
typedef struct Drop { Vector3 pos; bool active; int type; float spin; } Drop;
typedef struct Particle {
    Vector3 pos, vel;
    bool active;
    float life, maxLife, size;
    Color color;
} Particle;
typedef struct EnemyTracer { Vector3 start, end; bool active; float life; } EnemyTracer;

typedef struct WeaponStats {
    const char *name;
    int magSize;
    float damage, fireInterval, recoil, range, spread, maxRecoil, shake;
    bool penetrates;
    Color tracerColor;
} WeaponStats;

typedef struct Game {
    Level level;
    Model character;
    bool characterLoaded;
    Enemy enemies[MAX_ENEMIES];
    CorePickup cores[MAX_CORES];
    Drop drops[MAX_DROPS];
    Particle particles[MAX_PARTICLES];
    EnemyTracer enemyTracers[MAX_ENEMY_TRACERS];
    Camera3D camera;
    GameState state;
    ViewMode viewMode;
    Vector3 pos, velocity, pulseOrigin, tracerStart, tracerEnd, muzzlePos;
    float yaw, pitch, recoil, health, maxHealth, shake, damageFlash, killFlash;
    float hurtDirection, pulseCooldown, pulseRadius, pulseTimer, fireCooldown;
    float reloadTimer, muzzleTimer, tracerTimer, messageTimer, playTime, time;
    float regenDelay, spawnTimer, bobPhase, bodyBob, bodyLand, bodyLean;
    float bodyRoll, moveBlend, stepShake;
    int ammo, weapon, coresCollected, enemyAlive, kills, shotsFired, shotsHit, frames;
    bool extractionActive, reloading, grounded, hitMarker;
    char message[256];
    char username[32];
    char password[32];
    int usernameLen, passwordLen, loginFocus;
    bool loginError;
} Game;

bool level_load(Level *level, const char *objPath);
void level_unload(Level *level);
bool level_raycast(Level *level, Vector3 origin, Vector3 dir, float maxDist, RayCollision *hit);
bool level_ground_at(Level *level, float x, float z, float fromY, float maxDrop, Vector3 *point, Vector3 *normal);
Vector3 level_find_spawn(Level *level);
bool level_find_open_point(Level *level, Vector3 *out, float minY, float maxY);
void game_reset(Game *game);
void game_update(Game *game, float dt);
void game_shoot(Game *game);
void game_use_pulse(Game *game);
void game_spawn_enemy(Game *game, bool initial);
void game_set_message(Game *game, const char *text);
Vector3 game_forward(const Game *game);
Vector3 game_right(const Game *game);
void game_toggle_view(Game *game);
void game_load_character(Game *game);
void game_unload_character(Game *game);
const char *game_weapon_name(int weapon);
int game_weapon_capacity(int weapon);
void audio_init(void);
void audio_set_enabled(bool enabled);
void audio_play(int id);
void audio_shutdown(void);
void render_world(Game *game);
void render_hud(Game *game);
void render_menu(Game *game);
void render_pause(Game *game);
void render_end(Game *game);
void render_login(Game *game);

#endif /* MAGNETAR_GAME_H */
