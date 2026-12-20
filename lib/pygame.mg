// ============================================================================
// Magnetar Pygame-Style Game Development Library (lib/pygame.mg)
// مكتبة متكاملة لصنع الألعاب بلغة Magnetar بأسلوب Pygame (بدون libc)
//
// Features / المزايا:
//   - Display & Window : pg_init, pg_quit, pg_display_set_mode, flip/update, caption
//   - Surfaces         : offscreen & screen Surface, fill, blit, colorkey, alpha, clip
//   - Events & Input   : Event polling (QUIT/KEYDOWN/KEYUP/MOUSE/WHEEL/RESIZE),
//                        continuous held-key state (pg_key_down), edge detection
//   - Drawing          : rect, rounded_rect, circle, ellipse, line, aaline,
//                        polygon, triangle, arc, gradients (with clipping & alpha)
//   - Math & Geometry  : Vector2, Rect (colliderect/collidepoint/move/clamp), PRNG
//   - Time & FPS       : Clock (monotonic sys_clock_gettime), tick(fps), dt, fps
//   - Images & Xform   : pg_image_load / save (PNG/BMP/PPM/PGM/TGA), scale, flip, rotate
//   - Font & Text      : Font, pg_font_render -> Surface*, pg_draw_text, int formatter
//   - Audio / Mixer    : Non-blocking Sound + retro SFX (jump, coin, laser, explosion)
//   - Engine Helpers   : Sprite, SpriteGroup, Camera2D (smooth + shake), ParticleSystem, Tilemap
//
// Usage:
//   use "pygame.mg";
// ============================================================================

use "gui.mg";
use "image.mg";
use "audio.mg";

// ─── Extra Linux x86_64 Syscalls & Math Builtins ─────────────────────────────
extern fn sys_clock_gettime(int clk, int* tp) -> int;
extern fn sys_getrandom(char* buf, int len, int flags) -> int;
extern fn sys_getpid() -> int;
extern fn sys_kill(int pid, int sig) -> int;
extern fn sqrt(float x) -> float;
extern fn sin(float x) -> float;
extern fn cos(float x) -> float;

static const int PG_CLOCK_MONOTONIC = 1;
static const float PG_PI = 3.14159265;

// ─── Event Types ─────────────────────────────────────────────────────────────
static const int PG_NOEVENT         = 0;
static const int PG_QUIT            = 1;
static const int PG_KEYDOWN         = 2;
static const int PG_KEYUP           = 3;
static const int PG_MOUSEMOTION     = 4;
static const int PG_MOUSEBUTTONDOWN = 5;
static const int PG_MOUSEBUTTONUP   = 6;
static const int PG_MOUSEWHEEL      = 7;
static const int PG_VIDEORESIZE     = 8;

// ─── Mouse Buttons ───────────────────────────────────────────────────────────
static const int PG_BUTTON_LEFT   = 1;
static const int PG_BUTTON_MIDDLE = 2;
static const int PG_BUTTON_RIGHT  = 3;

// ─── Key Constants (Canonical Pygame-style K_*) ──────────────────────────────
static const int K_BACKSPACE    = 8;
static const int K_TAB          = 9;
static const int K_RETURN       = 10;
static const int K_ESCAPE       = 27;
static const int K_SPACE        = 32;
static const int K_QUOTE        = 39;
static const int K_COMMA        = 44;
static const int K_MINUS        = 45;
static const int K_PERIOD       = 46;
static const int K_SLASH        = 47;
static const int K_0            = 48;
static const int K_1            = 49;
static const int K_2            = 50;
static const int K_3            = 51;
static const int K_4            = 52;
static const int K_5            = 53;
static const int K_6            = 54;
static const int K_7            = 55;
static const int K_8            = 56;
static const int K_9            = 57;
static const int K_SEMICOLON    = 59;
static const int K_EQUALS       = 61;
static const int K_LEFTBRACKET  = 91;
static const int K_BACKSLASH    = 92;
static const int K_RIGHTBRACKET = 93;
static const int K_BACKQUOTE    = 96;

static const int K_a = 97;
static const int K_b = 98;
static const int K_c = 99;
static const int K_d = 100;
static const int K_e = 101;
static const int K_f = 102;
static const int K_g = 103;
static const int K_h = 104;
static const int K_i = 105;
static const int K_j = 106;
static const int K_k = 107;
static const int K_l = 108;
static const int K_m = 109;
static const int K_n = 110;
static const int K_o = 111;
static const int K_p = 112;
static const int K_q = 113;
static const int K_r = 114;
static const int K_s = 115;
static const int K_t = 116;
static const int K_u = 117;
static const int K_v = 118;
static const int K_w = 119;
static const int K_x = 120;
static const int K_y = 121;
static const int K_z = 122;

static const int K_DELETE   = 127;
static const int K_UP       = 128;
static const int K_DOWN     = 129;
static const int K_LEFT     = 130;
static const int K_RIGHT    = 131;
static const int K_HOME     = 132;
static const int K_END      = 133;
static const int K_PAGEUP   = 134;
static const int K_PAGEDOWN = 135;
static const int K_INSERT   = 136;

static const int K_LSHIFT   = 140;
static const int K_RSHIFT   = 141;
static const int K_LCTRL    = 142;
static const int K_RCTRL    = 143;
static const int K_LALT     = 144;
static const int K_RALT     = 145;
static const int K_CAPSLOCK = 146;

static const int K_F1  = 151;
static const int K_F2  = 152;
static const int K_F3  = 153;
static const int K_F4  = 154;
static const int K_F5  = 155;
static const int K_F6  = 156;
static const int K_F7  = 157;
static const int K_F8  = 158;
static const int K_F9  = 159;
static const int K_F10 = 160;
static const int K_F11 = 161;
static const int K_F12 = 162;

static const int KMOD_NONE  = 0;
static const int KMOD_SHIFT = 1;
static const int KMOD_CTRL  = 2;
static const int KMOD_ALT   = 4;

// ─── Named Colors (0xRRGGBB / 0xAARRGGBB) ────────────────────────────────────
static const int PG_BLACK       = 0x000000;
static const int PG_WHITE       = 0xFFFFFF;
static const int PG_RED         = 0xFF3232;
static const int PG_GREEN       = 0x32DC64;
static const int PG_BLUE        = 0x3278FF;
static const int PG_YELLOW      = 0xFFE632;
static const int PG_CYAN        = 0x00E5FF;
static const int PG_MAGENTA     = 0xFF32DC;
static const int PG_ORANGE      = 0xFF8C1E;
static const int PG_PURPLE      = 0x9B4DFF;
static const int PG_PINK        = 0xFF69B4;
static const int PG_GRAY        = 0x808080;
static const int PG_DARKGRAY    = 0x323642;
static const int PG_LIGHTGRAY   = 0xC0C4CE;
static const int PG_NAVY        = 0x10182E;
static const int PG_TEAL        = 0x009688;
static const int PG_GOLD        = 0xFFD700;
static const int PG_SKY         = 0x50B4FF;
static const int PG_LIME        = 0x96FF32;
static const int PG_CRIMSON     = 0xDC143C;
static const int PG_CORAL       = 0xFF6B6B;
static const int PG_TRANSPARENT = 0x00000000;

// ─── Internal Engine State ───────────────────────────────────────────────────
static int PG_INITIALIZED = 0;
static int PG_START_MS = 0;
static int PG_RNG_STATE = 88172645463325252;
static int* PG_TS_SCRATCH = 0;
static char* PG_KEY_PREV = 0;
static char* PG_KEY_CURR = 0;
static int PG_MOUSE_PREV_L = 0;
static int PG_MOUSE_PREV_M = 0;
static int PG_MOUSE_PREV_R = 0;
static int PG_MOUSE_REL_X = 0;
static int PG_MOUSE_REL_Y = 0;
static int PG_MOUSE_LAST_X = 0;
static int PG_MOUSE_LAST_Y = 0;
static string PG_LAST_ERROR = "";

// String ring buffer for pg_int_to_str
static char* PG_STR_POOL = 0;
static int PG_STR_IDX = 0;

// Audio tracking
static int PG_SFX_COUNTER = 0;
static int PG_MUSIC_PID = 0 - 1;

// ============================================================================
// 1. Color & Math Utilities
// ============================================================================

fn pg_rgb(int r, int g, int b) -> int {
    if (r < 0) { r = 0; } if (r > 255) { r = 255; }
    if (g < 0) { g = 0; } if (g > 255) { g = 255; }
    if (b < 0) { b = 0; } if (b > 255) { b = 255; }
    return (r << 16) | (g << 8) | b;
}

fn pg_rgba(int r, int g, int b, int a) -> int {
    if (r < 0) { r = 0; } if (r > 255) { r = 255; }
    if (g < 0) { g = 0; } if (g > 255) { g = 255; }
    if (b < 0) { b = 0; } if (b > 255) { b = 255; }
    if (a < 0) { a = 0; } if (a > 255) { a = 255; }
    return (a << 24) | (r << 16) | (g << 8) | b;
}

fn pg_color_r(int c) -> int { return (c >> 16) & 255; }
fn pg_color_g(int c) -> int { return (c >> 8) & 255; }
fn pg_color_b(int c) -> int { return c & 255; }
fn pg_color_a(int c) -> int { return (c >> 24) & 255; }

fn pg_lerp_color(int c1, int c2, int t, int denom) -> int {
    if (denom <= 0) { return c1; }
    if (t <= 0) { return c1; }
    if (t >= denom) { return c2; }
    int r1 = (c1 >> 16) & 255; int g1 = (c1 >> 8) & 255; int b1 = c1 & 255;
    int r2 = (c2 >> 16) & 255; int g2 = (c2 >> 8) & 255; int b2 = c2 & 255;
    int r = r1 + (r2 - r1) * t / denom;
    int g = g1 + (g2 - g1) * t / denom;
    int b = b1 + (b2 - b1) * t / denom;
    return (r << 16) | (g << 8) | b;
}

fn pg_hsv(int h_deg, int s_pct, int v_pct) -> int {
    int h = h_deg % 360;
    if (h < 0) { h = h + 360; }
    if (s_pct < 0) { s_pct = 0; } if (s_pct > 100) { s_pct = 100; }
    if (v_pct < 0) { v_pct = 0; } if (v_pct > 100) { v_pct = 100; }
    int v = v_pct * 255 / 100;
    if (s_pct == 0) { return pg_rgb(v, v, v); }
    int region = h / 60;
    int rem = (h - region * 60) * 255 / 60;
    int p = v * (100 - s_pct) / 100;
    int q = v * (100 - s_pct * rem / 255) / 100;
    int t = v * (100 - s_pct * (255 - rem) / 255) / 100;
    if (region == 0) { return pg_rgb(v, t, p); }
    if (region == 1) { return pg_rgb(q, v, p); }
    if (region == 2) { return pg_rgb(p, v, t); }
    if (region == 3) { return pg_rgb(p, q, v); }
    if (region == 4) { return pg_rgb(t, p, v); }
    return pg_rgb(v, p, q);
}

fn pg_abs(int v) -> int { if (v < 0) { return 0 - v; } return v; }
fn pg_min(int a, int b) -> int { if (a < b) { return a; } return b; }
fn pg_max(int a, int b) -> int { if (a > b) { return a; } return b; }
fn pg_clamp(int v, int lo, int hi) -> int { if (v < lo) { return lo; } if (v > hi) { return hi; } return v; }
fn pg_lerp(int a, int b, int t, int denom) -> int {
    if (denom <= 0) { return a; }
    return a + (b - a) * t / denom;
}

fn pg_fabs(float v) -> float { if (v < 0.0) { return 0.0 - v; } return v; }
fn pg_fmin(float a, float b) -> float { if (a < b) { return a; } return b; }
fn pg_fmax(float a, float b) -> float { if (a > b) { return a; } return b; }
fn pg_fclamp(float v, float lo, float hi) -> float {
    if (v < lo) { return lo; }
    if (v > hi) { return hi; }
    return v;
}
fn pg_flerp(float a, float b, float t) -> float { return a + (b - a) * t; }

fn pg_deg_to_rad(float deg) -> float { return deg * PG_PI / 180.0; }
fn pg_rad_to_deg(float rad) -> float { return rad * 180.0 / PG_PI; }
fn pg_sin_deg(float deg) -> float { return sin(deg * PG_PI / 180.0); }
fn pg_cos_deg(float deg) -> float { return cos(deg * PG_PI / 180.0); }

fn pg_atan2(float y, float x) -> float {
    if (x == 0.0) {
        if (y > 0.0) { return PG_PI / 2.0; }
        if (y < 0.0) { return 0.0 - PG_PI / 2.0; }
        return 0.0;
    }
    float ax = pg_fabs(x);
    float ay = pg_fabs(y);
    float mn = ay;
    float mx = ax;
    if (ax < ay) { mn = ax; mx = ay; }
    float a = mn / mx;
    float s = a * a;
    float r = (((-0.0464964749 * s + 0.15931422) * s - 0.327622764) * s * a + a);
    if (ay > ax) { r = 1.57079637 - r; }
    if (x < 0.0) { r = 3.14159274 - r; }
    if (y < 0.0) { r = 0.0 - r; }
    return r;
}

fn pg_dist(float x0, float y0, float x1, float y1) -> float {
    float dx = x1 - x0;
    float dy = y1 - y0;
    return sqrt(dx * dx + dy * dy);
}

fn pg_angle_deg(float x0, float y0, float x1, float y1) -> float {
    return pg_atan2(y1 - y0, x1 - x0) * 180.0 / PG_PI;
}

fn pg_seed(int seed) -> void {
    if (seed == 0) { seed = 88172645463325252; }
    PG_RNG_STATE = seed;
}

fn _pg_rng_u64() -> int {
    int x = PG_RNG_STATE;
    if (x == 0) { x = 88172645463325252; }
    x = x ^ (x >> 12);
    x = x ^ (x << 25);
    x = x ^ (x >> 27);
    PG_RNG_STATE = x;
    return x * 2685821657736338717;
}

fn pg_randint(int lo, int hi) -> int {
    if (hi <= lo) { return lo; }
    int span = hi - lo + 1;
    int r = _pg_rng_u64();
    if (r < 0) { r = 0 - r; }
    return lo + (r % span);
}

fn pg_randfloat(float lo, float hi) -> float {
    int r = _pg_rng_u64();
    if (r < 0) { r = 0 - r; }
    int m = r & 16777215;
    float u = (m as float) / 16777216.0;
    return lo + u * (hi - lo);
}

fn _pg_ensure_str_pool() -> void {
    if (PG_STR_POOL == 0) {
        PG_STR_POOL = alloc<char>(1024);
        _zero(PG_STR_POOL, 1024);
        PG_STR_IDX = 0;
    }
}

fn pg_int_to_str(int v) -> string {
    _pg_ensure_str_pool();
    char* buf = PG_STR_POOL + PG_STR_IDX * 32;
    PG_STR_IDX = PG_STR_IDX + 1;
    if (PG_STR_IDX >= 32) { PG_STR_IDX = 0; }
    int i = 0;
    int neg = 0;
    if (v < 0) { neg = 1; v = 0 - v; }
    if (v == 0) {
        *(buf + 0) = 48;
        *(buf + 1) = 0;
        return cast<string>(buf);
    }
    char[24] tmp;
    while (v > 0 && i < 23) {
        int d = v - (v / 10) * 10;
        tmp[i] = 48 + d;
        v = v / 10;
        i = i + 1;
    }
    int o = 0;
    if (neg == 1) {
        *(buf + 0) = 45;
        o = 1;
    }
    while (i > 0) {
        i = i - 1;
        *(buf + o) = tmp[i];
        o = o + 1;
    }
    *(buf + o) = 0;
    return cast<string>(buf);
}

// ============================================================================
// 2. Vector2 & Rect
//    (All single-word methods for Magnetar DCE compatibility + pg_* helpers)
// ============================================================================

struct Vector2 {
    float x;
    float y;

    fn lensq() -> float { return this.x * this.x + this.y * this.y; }
    fn length() -> float { return sqrt(this.x * this.x + this.y * this.y); }
    fn dot(Vector2* o) -> float { return this.x * o.x + this.y * o.y; }
    fn cross(Vector2* o) -> float { return this.x * o.y - this.y * o.x; }
    fn dist(Vector2* o) -> float {
        float dx = o.x - this.x;
        float dy = o.y - this.y;
        return sqrt(dx * dx + dy * dy);
    }
    fn add(Vector2* o) -> void { this.x = this.x + o.x; this.y = this.y + o.y; }
    fn sub(Vector2* o) -> void { this.x = this.x - o.x; this.y = this.y - o.y; }
    fn scale(float s) -> void { this.x = this.x * s; this.y = this.y * s; }
    fn normalize() -> void {
        float l = sqrt(this.x * this.x + this.y * this.y);
        if (l > 0.00001) {
            this.x = this.x / l;
            this.y = this.y / l;
        }
    }
    fn rotate(float deg) -> void {
        float rad = deg * PG_PI / 180.0;
        float c = cos(rad);
        float s = sin(rad);
        float nx = this.x * c - this.y * s;
        float ny = this.x * s + this.y * c;
        this.x = nx;
        this.y = ny;
    }
}

fn pg_vec2(float x, float y) -> Vector2 {
    Vector2 v;
    v.x = x;
    v.y = y;
    return v;
}

fn pg_vec2_add(Vector2 a, Vector2 b) -> Vector2 { return pg_vec2(a.x + b.x, a.y + b.y); }
fn pg_vec2_sub(Vector2 a, Vector2 b) -> Vector2 { return pg_vec2(a.x - b.x, a.y - b.y); }
fn pg_vec2_scale(Vector2 v, float s) -> Vector2 { return pg_vec2(v.x * s, v.y * s); }
fn pg_vec2_lerp(Vector2 a, Vector2 b, float t) -> Vector2 {
    return pg_vec2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
}
fn pg_vec2_norm(Vector2 v) -> Vector2 {
    float l = sqrt(v.x * v.x + v.y * v.y);
    if (l <= 0.00001) { return pg_vec2(0.0, 0.0); }
    return pg_vec2(v.x / l, v.y / l);
}
fn pg_vec2_from_angle(float deg, float mag) -> Vector2 {
    float rad = deg * PG_PI / 180.0;
    return pg_vec2(cos(rad) * mag, sin(rad) * mag);
}

struct Rect {
    int x;
    int y;
    int w;
    int h;

    fn left() -> int { return this.x; }
    fn right() -> int { return this.x + this.w; }
    fn top() -> int { return this.y; }
    fn bottom() -> int { return this.y + this.h; }
    fn centerx() -> int { return this.x + this.w / 2; }
    fn centery() -> int { return this.y + this.h / 2; }

    fn translate(int dx, int dy) -> void {
        this.x = this.x + dx;
        this.y = this.y + dy;
    }

    fn inflate(int dw, int dh) -> void {
        this.x = this.x - dw / 2;
        this.y = this.y - dh / 2;
        this.w = this.w + dw;
        this.h = this.h + dh;
        if (this.w < 0) { this.w = 0; }
        if (this.h < 0) { this.h = 0; }
    }

    fn clamp(Rect* b) -> void {
        if (this.w >= b.w) { this.x = b.x + (b.w - this.w) / 2; }
        else {
            if (this.x < b.x) { this.x = b.x; }
            if (this.x + this.w > b.x + b.w) { this.x = b.x + b.w - this.w; }
        }
        if (this.h >= b.h) { this.y = b.y + (b.h - this.h) / 2; }
        else {
            if (this.y < b.y) { this.y = b.y; }
            if (this.y + this.h > b.y + b.h) { this.y = b.y + b.h - this.h; }
        }
    }

    fn collidepoint(int px, int py) -> bool {
        if (px < this.x || py < this.y) { return false; }
        if (px >= this.x + this.w || py >= this.y + this.h) { return false; }
        return true;
    }

    fn colliderect(Rect* other) -> bool {
        if (this.w <= 0 || this.h <= 0 || other.w <= 0 || other.h <= 0) { return false; }
        if (this.x + this.w <= other.x) { return false; }
        if (other.x + other.w <= this.x) { return false; }
        if (this.y + this.h <= other.y) { return false; }
        if (other.y + other.h <= this.y) { return false; }
        return true;
    }

    fn contains(Rect* other) -> bool {
        return other.x >= this.x &&
               other.y >= this.y &&
               other.x + other.w <= this.x + this.w &&
               other.y + other.h <= this.y + this.h;
    }
}

fn pg_rect(int x, int y, int w, int h) -> Rect {
    Rect r;
    r.x = x; r.y = y; r.w = w; r.h = h;
    return r;
}

fn pg_rect_from_center(int cx, int cy, int w, int h) -> Rect {
    return pg_rect(cx - w / 2, cy - h / 2, w, h);
}

fn pg_rect_set_center(Rect* r, int cx, int cy) -> void {
    r.x = cx - r.w / 2;
    r.y = cy - r.h / 2;
}

fn pg_rects_overlap(Rect* a, Rect* b) -> bool {
    if (a == null || b == null) { return false; }
    if (a.w <= 0 || a.h <= 0 || b.w <= 0 || b.h <= 0) { return false; }
    if (a.x + a.w <= b.x) { return false; }
    if (b.x + b.w <= a.x) { return false; }
    if (a.y + a.h <= b.y) { return false; }
    if (b.y + b.h <= a.y) { return false; }
    return true;
}

fn pg_rect_collidepoint(Rect* r, int px, int py) -> bool {
    if (r == null) { return false; }
    if (px < r.x || py < r.y) { return false; }
    if (px >= r.x + r.w || py >= r.y + r.h) { return false; }
    return true;
}

fn pg_rect_move(Rect r, int dx, int dy) -> Rect {
    return pg_rect(r.x + dx, r.y + dy, r.w, r.h);
}

fn pg_rect_move_ip(Rect* r, int dx, int dy) -> void {
    r.x = r.x + dx;
    r.y = r.y + dy;
}

fn pg_rect_inflate(Rect r, int dw, int dh) -> Rect {
    Rect o;
    o.x = r.x - dw / 2;
    o.y = r.y - dh / 2;
    o.w = r.w + dw;
    o.h = r.h + dh;
    if (o.w < 0) { o.w = 0; }
    if (o.h < 0) { o.h = 0; }
    return o;
}

fn pg_rect_clamp(Rect r, Rect b) -> Rect {
    Rect o = r;
    if (o.w >= b.w) { o.x = b.x + (b.w - o.w) / 2; }
    else {
        if (o.x < b.x) { o.x = b.x; }
        if (o.x + o.w > b.x + b.w) { o.x = b.x + b.w - o.w; }
    }
    if (o.h >= b.h) { o.y = b.y + (b.h - o.h) / 2; }
    else {
        if (o.y < b.y) { o.y = b.y; }
        if (o.y + o.h > b.y + b.h) { o.y = b.y + b.h - o.h; }
    }
    return o;
}

fn pg_rect_clip(Rect a, Rect b) -> Rect {
    int x0 = pg_max(a.x, b.x);
    int y0 = pg_max(a.y, b.y);
    int x1 = pg_min(a.x + a.w, b.x + b.w);
    int y1 = pg_min(a.y + a.h, b.y + b.h);
    if (x1 <= x0 || y1 <= y0) { return pg_rect(x0, y0, 0, 0); }
    return pg_rect(x0, y0, x1 - x0, y1 - y0);
}

fn pg_rect_union(Rect a, Rect b) -> Rect {
    int x0 = pg_min(a.x, b.x);
    int y0 = pg_min(a.y, b.y);
    int x1 = pg_max(a.x + a.w, b.x + b.w);
    int y1 = pg_max(a.y + a.h, b.y + b.h);
    return pg_rect(x0, y0, x1 - x0, y1 - y0);
}

fn pg_rect_collidelist(Rect r, Rect* list, int count) -> int {
    int i = 0;
    while (i < count) {
        if (pg_rects_overlap(&r, list + i)) { return i; }
        i = i + 1;
    }
    return 0 - 1;
}

// ============================================================================
// 3. Monotonic Time & Clock
// ============================================================================

fn _pg_raw_ms() -> int {
    if (PG_TS_SCRATCH == 0) {
        PG_TS_SCRATCH = alloc<int>(2);
    }
    PG_TS_SCRATCH[0] = 0;
    PG_TS_SCRATCH[1] = 0;
    sys_clock_gettime(PG_CLOCK_MONOTONIC, PG_TS_SCRATCH);
    return PG_TS_SCRATCH[0] * 1000 + PG_TS_SCRATCH[1] / 1000000;
}

fn pg_time_get_ticks() -> int {
    if (PG_START_MS == 0) { PG_START_MS = _pg_raw_ms(); }
    int dt = _pg_raw_ms() - PG_START_MS;
    if (dt < 0) { return 0; }
    return dt;
}

fn pg_time_delay(int ms) -> void {
    if (ms > 0) { sleep_ms(ms); }
}

struct Clock {
    int last_ms;
    int dt_ms;
    int frame_count;
    float fps_avg;

    fn tick(int target_fps) -> int {
        return pg_clock_tick(this, target_fps);
    }

    fn time() -> int { return this.dt_ms; }
    fn fps() -> float { return this.fps_avg; }
    fn dt() -> float { return (this.dt_ms as float) / 1000.0; }
}

fn pg_clock() -> Clock {
    Clock c;
    c.last_ms = _pg_raw_ms();
    c.dt_ms = 16;
    c.frame_count = 0;
    c.fps_avg = 60.0;
    return c;
}

fn pg_clock_tick(Clock* clk, int target_fps) -> int {
    int now = _pg_raw_ms();
    int work_ms = now - clk.last_ms;
    if (work_ms < 0) { work_ms = 0; }
    if (target_fps > 0) {
        int budget = 1000 / target_fps;
        int rem = budget - work_ms;
        if (rem > 0) {
            sleep_ms(rem);
            now = _pg_raw_ms();
        }
    }
    int total = now - clk.last_ms;
    if (total <= 0) { total = 1; }
    if (total > 250) { total = 250; }
    clk.dt_ms = total;
    clk.last_ms = now;
    clk.frame_count = clk.frame_count + 1;
    float inst_fps = 1000.0 / (total as float);
    if (clk.frame_count == 1) { clk.fps_avg = inst_fps; }
    else { clk.fps_avg = clk.fps_avg * 0.9 + inst_fps * 0.1; }
    return clk.dt_ms;
}

fn pg_clock_get_fps(Clock* clk) -> float { return clk.fps_avg; }
fn pg_clock_get_time(Clock* clk) -> int { return clk.dt_ms; }
fn pg_clock_dt_sec(Clock* clk) -> float { return (clk.dt_ms as float) / 1000.0; }

// ============================================================================
// 4. Surface (Offscreen & Display Backbuffer)
// ============================================================================

struct Surface {
    int w;
    int h;
    int pitch;
    char* pixels;
    int is_screen;
    int has_colorkey;
    int colorkey;
    int alpha;
    int per_pixel_alpha;
    int clip_on;
    int clip_x;
    int clip_y;
    int clip_w;
    int clip_h;

    fn width() -> int { return pg_surface_width(this); }
    fn height() -> int { return pg_surface_height(this); }
    fn colorkey(int color) -> void { pg_surface_set_colorkey(this, color); }
    fn alpha(int a) -> void { pg_surface_set_alpha(this, a); }
    fn clip(int x, int y, int w, int h) -> void { pg_surface_set_clip(this, x, y, w, h); }
    fn unclip() -> void { pg_surface_clear_clip(this); }
    fn fill(int color) -> void { pg_surface_fill(this, color); }
    fn fillrect(int x, int y, int w, int h, int color) -> void { pg_surface_fill_rect(this, x, y, w, h, color); }
    fn setat(int x, int y, int color) -> void { pg_surface_set_at(this, x, y, color); }
    fn getat(int x, int y) -> int { return pg_surface_get_at(this, x, y); }
    fn blit(Surface* src, int dx, int dy) -> void { pg_surface_blit(this, src, dx, dy); }
    fn blitarea(Surface* src, int dx, int dy, int sx, int sy, int sw, int sh) -> void {
        pg_surface_blit_area(this, src, dx, dy, sx, sy, sw, sh);
    }
}

static Surface* PG_SCREEN_SURF = null;
static int PG_SCREEN_READY = 0;

fn _pg_sync_surface(Surface* s) -> void {
    if (s == null) { return; }
    if (s.is_screen == 1 && G_DRAW > 0) {
        s.w = G_XRES;
        s.h = G_YRES;
        s.pitch = G_XRES * 4;
        s.pixels = cast<char*>(G_DRAW);
    }
}

fn pg_surface_width(Surface* s) -> int {
    if (s == null) { return 0; }
    _pg_sync_surface(s);
    return s.w;
}

fn pg_surface_height(Surface* s) -> int {
    if (s == null) { return 0; }
    _pg_sync_surface(s);
    return s.h;
}

fn pg_surface_set_colorkey(Surface* s, int color) -> void {
    if (s == null) { return; }
    s.has_colorkey = 1;
    s.colorkey = color & 0xFFFFFF;
}

fn pg_surface_clear_colorkey(Surface* s) -> void {
    if (s != null) { s.has_colorkey = 0; }
}

fn pg_surface_set_alpha(Surface* s, int a) -> void {
    if (s == null) { return; }
    if (a < 0) { a = 0; }
    if (a > 255) { a = 255; }
    s.alpha = a;
}

fn pg_surface_set_clip(Surface* s, int x, int y, int w, int h) -> void {
    if (s == null) { return; }
    s.clip_on = 1;
    s.clip_x = x; s.clip_y = y;
    s.clip_w = w; s.clip_h = h;
}

fn pg_surface_clear_clip(Surface* s) -> void {
    if (s != null) { s.clip_on = 0; }
}

fn _pg_in_clip(Surface* s, int x, int y) -> bool {
    if (x < 0 || y < 0 || x >= s.w || y >= s.h) { return false; }
    if (s.clip_on == 1) {
        if (x < s.clip_x || y < s.clip_y) { return false; }
        if (x >= s.clip_x + s.clip_w || y >= s.clip_y + s.clip_h) { return false; }
    }
    return true;
}

fn pg_surface_set_at(Surface* s, int x, int y, int color) -> void {
    _pg_sync_surface(s);
    if (s == null || s.pixels == null) { return; }
    if (!_pg_in_clip(s, x, y)) { return; }
    int off = y * s.pitch + x * 4;
    char* p = s.pixels + off;
    *(p + 0) = color & 255;
    *(p + 1) = (color >> 8) & 255;
    *(p + 2) = (color >> 16) & 255;
    int a = (color >> 24) & 255;
    if (s.per_pixel_alpha == 0 && a == 0 && s.is_screen == 0) { a = 255; }
    *(p + 3) = a;
}

fn pg_surface_get_at(Surface* s, int x, int y) -> int {
    _pg_sync_surface(s);
    if (s == null || s.pixels == null || x < 0 || y < 0 || x >= s.w || y >= s.h) { return 0; }
    int off = y * s.pitch + x * 4;
    char* p = s.pixels + off;
    int b = _byte_val(*(p + 0));
    int g = _byte_val(*(p + 1));
    int r = _byte_val(*(p + 2));
    int a = _byte_val(*(p + 3));
    return (a << 24) | (r << 16) | (g << 8) | b;
}

fn _pg_blend_px_raw(Surface* s, int x, int y, int color, int alpha) -> void {
    if (alpha <= 0) { return; }
    if (alpha >= 255) { pg_surface_set_at(s, x, y, color); return; }
    _pg_sync_surface(s);
    if (s == null || s.pixels == null) { return; }
    if (!_pg_in_clip(s, x, y)) { return; }
    int off = y * s.pitch + x * 4;
    char* p = s.pixels + off;
    int db = _byte_val(*(p + 0));
    int dg = _byte_val(*(p + 1));
    int dr = _byte_val(*(p + 2));
    int sb = color & 255;
    int sg = (color >> 8) & 255;
    int sr = (color >> 16) & 255;
    int inv = 255 - alpha;
    *(p + 0) = (db * inv + sb * alpha) / 255;
    *(p + 1) = (dg * inv + sg * alpha) / 255;
    *(p + 2) = (dr * inv + sr * alpha) / 255;
    if (s.per_pixel_alpha == 1) {
        int da = _byte_val(*(p + 3));
        int oa = alpha + da * inv / 255;
        if (oa > 255) { oa = 255; }
        *(p + 3) = oa;
    }
}

fn pg_surface_fill_rect(Surface* s, int x, int y, int w, int h, int color) -> void {
    _pg_sync_surface(s);
    if (s == null || s.pixels == null || w <= 0 || h <= 0) { return; }
    int x0 = x; int y0 = y;
    int x1 = x + w; int y1 = y + h;
    int cx0 = 0; int cy0 = 0; int cx1 = s.w; int cy1 = s.h;
    if (s.clip_on == 1) {
        if (s.clip_x > cx0) { cx0 = s.clip_x; }
        if (s.clip_y > cy0) { cy0 = s.clip_y; }
        if (s.clip_x + s.clip_w < cx1) { cx1 = s.clip_x + s.clip_w; }
        if (s.clip_y + s.clip_h < cy1) { cy1 = s.clip_y + s.clip_h; }
    }
    if (x0 < cx0) { x0 = cx0; }
    if (y0 < cy0) { y0 = cy0; }
    if (x1 > cx1) { x1 = cx1; }
    if (y1 > cy1) { y1 = cy1; }
    if (x0 >= x1 || y0 >= y1) { return; }
    int b = color & 255;
    int g = (color >> 8) & 255;
    int r = (color >> 16) & 255;
    int a = (color >> 24) & 255;
    if (s.per_pixel_alpha == 0 && a == 0 && s.is_screen == 0) { a = 255; }
    int pix = (a << 24) | (r << 16) | (g << 8) | b;
    int qw = pix | (pix << 32);
    char* fb = s.pixels;
    int ry = y0;
    while (ry < y1) {
        int row_off = ry * s.pitch;
        int cx = x0;
        while (cx + 2 <= x1) {
            *(cast<int*>(fb + row_off + cx * 4)) = qw;
            cx = cx + 2;
        }
        if (cx < x1) {
            char* po = fb + (row_off + cx * 4);
            *(po + 0) = b;
            *(po + 1) = g;
            *(po + 2) = r;
            *(po + 3) = a;
        }
        ry = ry + 1;
    }
}

fn pg_surface_fill(Surface* s, int color) -> void {
    _pg_sync_surface(s);
    if (s == null || s.pixels == null || s.w <= 0 || s.h <= 0) { return; }
    if (s.clip_on == 1) {
        pg_surface_fill_rect(s, s.clip_x, s.clip_y, s.clip_w, s.clip_h, color);
        return;
    }
    int b = color & 255;
    int g = (color >> 8) & 255;
    int r = (color >> 16) & 255;
    int a = (color >> 24) & 255;
    if (s.per_pixel_alpha == 0 && a == 0 && s.is_screen == 0) { a = 255; }
    int pix = (a << 24) | (r << 16) | (g << 8) | b;
    int qw = pix | (pix << 32);
    int total_bytes = s.w * s.h * 4;
    char* fb = s.pixels;
    int i = 0;
    while (i + 32 <= total_bytes) {
        *(cast<int*>(fb + i)) = qw;
        *(cast<int*>(fb + i + 8)) = qw;
        *(cast<int*>(fb + i + 16)) = qw;
        *(cast<int*>(fb + i + 24)) = qw;
        i = i + 32;
    }
    while (i + 8 <= total_bytes) {
        *(cast<int*>(fb + i)) = qw;
        i = i + 8;
    }
    if (i + 4 <= total_bytes) {
        char* po = fb + i;
        *(po + 0) = b;
        *(po + 1) = g;
        *(po + 2) = r;
        *(po + 3) = a;
    }
}

fn pg_surface(int w, int h) -> Surface* {
    if (w <= 0) { w = 1; }
    if (h <= 0) { h = 1; }
    Surface* s = new Surface;
    s.w = w;
    s.h = h;
    s.pitch = w * 4;
    s.pixels = alloc<char>(w * h * 4);
    _zero(s.pixels, w * h * 4);
    s.is_screen = 0;
    s.has_colorkey = 0;
    s.colorkey = 0;
    s.alpha = 255;
    s.per_pixel_alpha = 0;
    s.clip_on = 0;
    s.clip_x = 0; s.clip_y = 0; s.clip_w = w; s.clip_h = h;
    return s;
}

fn pg_surface_alpha(int w, int h) -> Surface* {
    Surface* s = pg_surface(w, h);
    s.per_pixel_alpha = 1;
    return s;
}

fn pg_surface_free(Surface* s) -> void {
    if (s == null || s.is_screen == 1) { return; }
    if (s.pixels != null) {
        free(s.pixels);
        s.pixels = null;
    }
    free(s);
}

fn pg_surface_copy(Surface* src) -> Surface* {
    if (src == null) { return null; }
    _pg_sync_surface(src);
    Surface* dst = pg_surface(src.w, src.h);
    dst.has_colorkey = src.has_colorkey;
    dst.colorkey = src.colorkey;
    dst.alpha = src.alpha;
    dst.per_pixel_alpha = src.per_pixel_alpha;
    _memcpy(dst.pixels, src.pixels, src.w * src.h * 4);
    return dst;
}

fn pg_surface_rect(Surface* s, int x, int y) -> Rect {
    if (s == null) { return pg_rect(x, y, 0, 0); }
    _pg_sync_surface(s);
    return pg_rect(x, y, s.w, s.h);
}

fn pg_surface_blit_area(Surface* dst, Surface* src, int dx, int dy, int sx, int sy, int sw, int sh) -> void {
    if (dst == null || src == null) { return; }
    _pg_sync_surface(dst);
    _pg_sync_surface(src);
    if (dst.pixels == null || src.pixels == null) { return; }
    if (src.alpha <= 0 || sw <= 0 || sh <= 0) { return; }

    if (sx < 0) { dx = dx - sx; sw = sw + sx; sx = 0; }
    if (sy < 0) { dy = dy - sy; sh = sh + sy; sy = 0; }
    if (sx + sw > src.w) { sw = src.w - sx; }
    if (sy + sh > src.h) { sh = src.h - sy; }
    if (sw <= 0 || sh <= 0) { return; }

    int cx0 = 0; int cy0 = 0; int cx1 = dst.w; int cy1 = dst.h;
    if (dst.clip_on == 1) {
        if (dst.clip_x > cx0) { cx0 = dst.clip_x; }
        if (dst.clip_y > cy0) { cy0 = dst.clip_y; }
        if (dst.clip_x + dst.clip_w < cx1) { cx1 = dst.clip_x + dst.clip_w; }
        if (dst.clip_y + dst.clip_h < cy1) { cy1 = dst.clip_y + dst.clip_h; }
    }
    if (dx < cx0) { int d = cx0 - dx; sx = sx + d; sw = sw - d; dx = cx0; }
    if (dy < cy0) { int d = cy0 - dy; sy = sy + d; sh = sh - d; dy = cy0; }
    if (dx + sw > cx1) { sw = cx1 - dx; }
    if (dy + sh > cy1) { sh = cy1 - dy; }
    if (sw <= 0 || sh <= 0) { return; }

    // Fast path: opaque blit -> _memcpy per scanline
    if (src.has_colorkey == 0 && src.alpha >= 255 && src.per_pixel_alpha == 0) {
        int row = 0;
        int row_bytes = sw * 4;
        while (row < sh) {
            char* srow = src.pixels + (sy + row) * src.pitch + sx * 4;
            char* drow = dst.pixels + (dy + row) * dst.pitch + dx * 4;
            _memcpy(drow, srow, row_bytes);
            row = row + 1;
        }
        return;
    }

    int ck = src.colorkey & 0xFFFFFF;
    int surf_a = src.alpha;
    int use_ck = src.has_colorkey;
    int use_ppa = src.per_pixel_alpha;

    int row = 0;
    while (row < sh) {
        char* srow = src.pixels + (sy + row) * src.pitch + sx * 4;
        char* drow = dst.pixels + (dy + row) * dst.pitch + dx * 4;
        int col = 0;
        while (col < sw) {
            int off = col * 4;
            char* sp = srow + off;
            char* dp = drow + off;
            int sb = _byte_val(*(sp + 0));
            int sg = _byte_val(*(sp + 1));
            int sr = _byte_val(*(sp + 2));
            int sa = _byte_val(*(sp + 3));
            if (use_ck == 1) {
                int rgb = (sr << 16) | (sg << 8) | sb;
                if (rgb == ck) {
                    col = col + 1;
                    continue;
                }
            }
            int eff_a = surf_a;
            if (use_ppa == 1) { eff_a = sa * surf_a / 255; }
            if (eff_a <= 0) { col = col + 1; continue; }
            if (eff_a >= 255) {
                *(dp + 0) = sb;
                *(dp + 1) = sg;
                *(dp + 2) = sr;
                if (dst.per_pixel_alpha == 1) { *(dp + 3) = 255; }
                else { *(dp + 3) = 0; }
            } else {
                int db = _byte_val(*(dp + 0));
                int dg = _byte_val(*(dp + 1));
                int dr = _byte_val(*(dp + 2));
                int inv = 255 - eff_a;
                *(dp + 0) = (db * inv + sb * eff_a) / 255;
                *(dp + 1) = (dg * inv + sg * eff_a) / 255;
                *(dp + 2) = (dr * inv + sr * eff_a) / 255;
                if (dst.per_pixel_alpha == 1) {
                    int da = _byte_val(*(dp + 3));
                    int oa = eff_a + da * inv / 255;
                    if (oa > 255) { oa = 255; }
                    *(dp + 3) = oa;
                }
            }
            col = col + 1;
        }
        row = row + 1;
    }
}

fn pg_surface_blit(Surface* dst, Surface* src, int dx, int dy) -> void {
    if (src == null) { return; }
    _pg_sync_surface(src);
    pg_surface_blit_area(dst, src, dx, dy, 0, 0, src.w, src.h);
}

fn pg_surface_subsurface(Surface* src, int sx, int sy, int sw, int sh) -> Surface* {
    if (src == null || sw <= 0 || sh <= 0) { return null; }
    _pg_sync_surface(src);
    Surface* dst = pg_surface(sw, sh);
    dst.has_colorkey = src.has_colorkey;
    dst.colorkey = src.colorkey;
    dst.alpha = src.alpha;
    dst.per_pixel_alpha = src.per_pixel_alpha;
    pg_surface_blit_area(dst, src, 0, 0, sx, sy, sw, sh);
    return dst;
}

// ============================================================================
// 5. Core Init, Quit & Display
// ============================================================================

fn pg_init() -> int {
    if (PG_INITIALIZED == 1) { return 0; }
    PG_START_MS = _pg_raw_ms();

    char* rbuf = alloc<char>(8);
    int got = sys_getrandom(rbuf, 8, 0);
    if (got == 8) {
        int s = 0;
        int i = 0;
        while (i < 8) {
            s = s | ((_byte_val(*(rbuf + i))) << (i * 8));
            i = i + 1;
        }
        pg_seed(s);
    } else {
        pg_seed(PG_START_MS ^ 0x9E3779B97F4A7C15);
    }
    free(rbuf);

    if (PG_KEY_PREV == 0) { PG_KEY_PREV = alloc<char>(256); }
    if (PG_KEY_CURR == 0) { PG_KEY_CURR = alloc<char>(256); }
    _zero(PG_KEY_PREV, 256);
    _zero(PG_KEY_CURR, 256);

    PG_MOUSE_PREV_L = 0;
    PG_MOUSE_PREV_M = 0;
    PG_MOUSE_PREV_R = 0;
    PG_MOUSE_REL_X = 0;
    PG_MOUSE_REL_Y = 0;
    PG_MOUSE_LAST_X = 0;
    PG_MOUSE_LAST_Y = 0;
    PG_LAST_ERROR = "";

    audio_init_env();
    PG_INITIALIZED = 1;
    return 0;
}

fn pg_get_error() -> string { return PG_LAST_ERROR; }

fn pg_display_set_mode(int w, int h, string title) -> Surface* {
    if (PG_INITIALIZED == 0) { pg_init(); }
    int err = gui_init_window(w, h, title);
    if (err != 0) {
        PG_LAST_ERROR = "Failed to initialize display window (X11/DRM/FB)";
        return null;
    }
    if (PG_SCREEN_SURF == null) { PG_SCREEN_SURF = new Surface; }
    PG_SCREEN_SURF.w = G_XRES;
    PG_SCREEN_SURF.h = G_YRES;
    PG_SCREEN_SURF.pitch = G_XRES * 4;
    PG_SCREEN_SURF.pixels = cast<char*>(G_DRAW);
    PG_SCREEN_SURF.is_screen = 1;
    PG_SCREEN_SURF.has_colorkey = 0;
    PG_SCREEN_SURF.colorkey = 0;
    PG_SCREEN_SURF.alpha = 255;
    PG_SCREEN_SURF.per_pixel_alpha = 0;
    PG_SCREEN_SURF.clip_on = 0;
    PG_SCREEN_READY = 1;
    PG_MOUSE_LAST_X = gui_mouse_x();
    PG_MOUSE_LAST_Y = gui_mouse_y();
    return PG_SCREEN_SURF;
}

fn pg_display_get_surface() -> Surface* {
    if (PG_SCREEN_READY == 0 || PG_SCREEN_SURF == null) { return null; }
    _pg_sync_surface(PG_SCREEN_SURF);
    return PG_SCREEN_SURF;
}

fn pg_display_set_caption(string title) -> void { gui_set_title(title); }
fn pg_display_set_decorated(int on) -> void { gui_set_decorated(on); }
fn pg_display_flip() -> void { gui_present(); }
fn pg_display_update() -> void { gui_present(); }
fn pg_display_w() -> int { return G_XRES; }
fn pg_display_h() -> int { return G_YRES; }

fn pg_mixer_music_stop() -> void {
    if (PG_MUSIC_PID > 0) {
        sys_kill(PG_MUSIC_PID, 9);
        int st = 0;
        sys_wait4(PG_MUSIC_PID, &st, 0, null);
        PG_MUSIC_PID = 0 - 1;
    }
}

fn pg_quit() -> void {
    pg_mixer_music_stop();
    int st = 0;
    while (sys_wait4(0 - 1, &st, 1, null) > 0) { }
    gui_shutdown();
    PG_SCREEN_READY = 0;
    PG_INITIALIZED = 0;
}

// ============================================================================
// 6. Events, Keyboard & Mouse
// ============================================================================

struct Event {
    int type;
    int key;
    int unicode;
    int mod;
    int button;
    int x;
    int y;
    int rel_x;
    int rel_y;
}

fn pg_event_pump() -> void {
    if (PG_INITIALIZED == 0) { pg_init(); }
    _memcpy(PG_KEY_PREV, PG_KEY_CURR, 256);
    PG_MOUSE_PREV_L = gui_mouse_left();
    PG_MOUSE_PREV_M = gui_mouse_middle();
    PG_MOUSE_PREV_R = gui_mouse_right();

    gui_read_mouse();

    int i = 0;
    while (i < 256) {
        *(PG_KEY_CURR + i) = gui_key_down(i);
        i = i + 1;
    }

    int mx = gui_mouse_x();
    int my = gui_mouse_y();
    PG_MOUSE_REL_X = mx - PG_MOUSE_LAST_X;
    PG_MOUSE_REL_Y = my - PG_MOUSE_LAST_Y;
    PG_MOUSE_LAST_X = mx;
    PG_MOUSE_LAST_Y = my;

    int st = 0;
    while (sys_wait4(0 - 1, &st, 1, null) > 0) { }
}

fn pg_event_poll(Event* ev) -> bool {
    int t = 0; int a = 0; int b = 0; int c = 0; int d = 0; int e = 0;
    if (gui_gev_pop(&t, &a, &b, &c, &d, &e) == 0) {
        ev.type = PG_NOEVENT;
        return false;
    }
    ev.type = t;
    ev.key = 0; ev.unicode = 0; ev.mod = 0; ev.button = 0;
    ev.x = 0; ev.y = 0; ev.rel_x = 0; ev.rel_y = 0;

    if (t == PG_KEYDOWN || t == PG_KEYUP) {
        ev.key = a;
        ev.unicode = b;
        ev.mod = c;
    } else if (t == PG_MOUSEMOTION) {
        ev.button = a;
        ev.x = b;
        ev.y = c;
        ev.rel_x = d;
        ev.rel_y = e;
    } else if (t == PG_MOUSEBUTTONDOWN || t == PG_MOUSEBUTTONUP) {
        ev.button = a;
        ev.x = b;
        ev.y = c;
    } else if (t == PG_MOUSEWHEEL) {
        ev.rel_x = a;
        ev.rel_y = b;
        ev.x = c;
        ev.y = d;
    } else if (t == PG_VIDEORESIZE) {
        ev.x = a;
        ev.y = b;
    }
    return true;
}

fn pg_event_clear() -> void { gui_gev_clear(); }
fn pg_quit_requested() -> bool { return gui_close_requested() == 1; }

fn pg_key_down(int k) -> bool {
    if (k < 0 || k >= 256 || PG_KEY_CURR == 0) { return false; }
    return _byte_val(*(PG_KEY_CURR + k)) == 1;
}

fn pg_key_just_pressed(int k) -> bool {
    if (k < 0 || k >= 256 || PG_KEY_CURR == 0 || PG_KEY_PREV == 0) { return false; }
    return _byte_val(*(PG_KEY_CURR + k)) == 1 && _byte_val(*(PG_KEY_PREV + k)) == 0;
}

fn pg_key_just_released(int k) -> bool {
    if (k < 0 || k >= 256 || PG_KEY_CURR == 0 || PG_KEY_PREV == 0) { return false; }
    return _byte_val(*(PG_KEY_CURR + k)) == 0 && _byte_val(*(PG_KEY_PREV + k)) == 1;
}

fn pg_key_mods() -> int {
    return gui_shift_down() + gui_ctrl_down() * 2 + gui_alt_down() * 4;
}

fn pg_mouse_x() -> int { return gui_mouse_x(); }
fn pg_mouse_y() -> int { return gui_mouse_y(); }
fn pg_mouse_get_pos(int* x, int* y) -> void { *x = gui_mouse_x(); *y = gui_mouse_y(); }
fn pg_mouse_get_rel(int* dx, int* dy) -> void { *dx = PG_MOUSE_REL_X; *dy = PG_MOUSE_REL_Y; }

fn pg_mouse_pressed(int btn) -> bool {
    if (btn == PG_BUTTON_LEFT) { return gui_mouse_left() == 1; }
    if (btn == PG_BUTTON_MIDDLE) { return gui_mouse_middle() == 1; }
    if (btn == PG_BUTTON_RIGHT) { return gui_mouse_right() == 1; }
    return false;
}

fn pg_mouse_just_pressed(int btn) -> bool {
    if (btn == PG_BUTTON_LEFT) { return gui_mouse_left() == 1 && PG_MOUSE_PREV_L == 0; }
    if (btn == PG_BUTTON_MIDDLE) { return gui_mouse_middle() == 1 && PG_MOUSE_PREV_M == 0; }
    if (btn == PG_BUTTON_RIGHT) { return gui_mouse_right() == 1 && PG_MOUSE_PREV_R == 0; }
    return false;
}

// ============================================================================
// 7. Drawing Primitives on Any Surface (Screen or Offscreen)
// ============================================================================

fn pg_draw_pixel(Surface* s, int x, int y, int color) -> void {
    pg_surface_set_at(s, x, y, color);
}

fn pg_draw_pixel_alpha(Surface* s, int x, int y, int color, int alpha) -> void {
    _pg_blend_px_raw(s, x, y, color, alpha);
}

fn pg_draw_rect_xy(Surface* s, int x, int y, int w, int h, int color, int width) -> void {
    if (s == null || w <= 0 || h <= 0) { return; }
    if (width <= 0) {
        pg_surface_fill_rect(s, x, y, w, h, color);
        return;
    }
    int t = width;
    if (t * 2 > w) { t = w / 2; }
    if (t * 2 > h) { t = h / 2; }
    if (t < 1) { t = 1; }
    pg_surface_fill_rect(s, x, y, w, t, color);
    pg_surface_fill_rect(s, x, y + h - t, w, t, color);
    pg_surface_fill_rect(s, x, y + t, t, h - 2 * t, color);
    pg_surface_fill_rect(s, x + w - t, y + t, t, h - 2 * t, color);
}

fn pg_draw_rect(Surface* s, Rect* r, int color, int width) -> void {
    if (r == null) { return; }
    pg_draw_rect_xy(s, r.x, r.y, r.w, r.h, color, width);
}

fn pg_draw_rect_alpha(Surface* s, int x, int y, int w, int h, int color, int alpha) -> void {
    if (s == null || w <= 0 || h <= 0 || alpha <= 0) { return; }
    if (alpha >= 255) { pg_surface_fill_rect(s, x, y, w, h, color); return; }
    _pg_sync_surface(s);
    int x0 = pg_max(0, x);
    int y0 = pg_max(0, y);
    int x1 = pg_min(s.w, x + w);
    int y1 = pg_min(s.h, y + h);
    int py = y0;
    while (py < y1) {
        int px = x0;
        while (px < x1) {
            _pg_blend_px_raw(s, px, py, color, alpha);
            px = px + 1;
        }
        py = py + 1;
    }
}

fn pg_draw_rounded_rect(Surface* s, int x, int y, int w, int h, int r, int color, int width) -> void {
    if (s == null || w <= 0 || h <= 0) { return; }
    if (r <= 0) { pg_draw_rect_xy(s, x, y, w, h, color, width); return; }
    if (r > w / 2) { r = w / 2; }
    if (r > h / 2) { r = h / 2; }

    int py = 0;
    while (py < h) {
        int inset = 0;
        if (py < r) {
            int dy = r - py - 1;
            int dx = _isqrt(r * r - dy * dy);
            inset = r - dx;
        } else if (py >= h - r) {
            int dy = py - (h - r);
            int dx = _isqrt(r * r - dy * dy);
            inset = r - dx;
        }
        int lx = x + inset;
        int rx = x + w - inset;
        int span_w = rx - lx;
        if (span_w > 0) {
            if (width <= 0) {
                pg_surface_fill_rect(s, lx, y + py, span_w, 1, color);
            } else {
                if (py < width || py >= h - width) {
                    pg_surface_fill_rect(s, lx, y + py, span_w, 1, color);
                } else {
                    int tw = pg_min(width, span_w);
                    pg_surface_fill_rect(s, lx, y + py, tw, 1, color);
                    pg_surface_fill_rect(s, rx - tw, y + py, tw, 1, color);
                }
            }
        }
        py = py + 1;
    }
}

fn pg_draw_circle(Surface* s, int cx, int cy, int r, int color, int width) -> void {
    if (s == null || r < 0) { return; }
    if (r == 0) { pg_surface_set_at(s, cx, cy, color); return; }
    if (width <= 0 || width >= r) {
        int dy = 0 - r;
        int r2 = r * r;
        while (dy <= r) {
            int dx = _isqrt(r2 - dy * dy);
            pg_surface_fill_rect(s, cx - dx, cy + dy, dx * 2 + 1, 1, color);
            dy = dy + 1;
        }
        return;
    }
    if (width == 1) {
        int x = r;
        int y = 0;
        int err = 1 - x;
        while (x >= y) {
            pg_surface_set_at(s, cx + x, cy + y, color);
            pg_surface_set_at(s, cx + y, cy + x, color);
            pg_surface_set_at(s, cx - y, cy + x, color);
            pg_surface_set_at(s, cx - x, cy + y, color);
            pg_surface_set_at(s, cx - x, cy - y, color);
            pg_surface_set_at(s, cx - y, cy - x, color);
            pg_surface_set_at(s, cx + y, cy - x, color);
            pg_surface_set_at(s, cx + x, cy - y, color);
            y = y + 1;
            if (err < 0) { err = err + 2 * y + 1; }
            else { x = x - 1; err = err + 2 * (y - x) + 1; }
        }
        return;
    }
    int r_out = r;
    int r_in = r - width;
    if (r_in < 0) { r_in = 0; }
    int ro2 = r_out * r_out;
    int ri2 = r_in * r_in;
    int dy = 0 - r_out;
    while (dy <= r_out) {
        int dx_out = _isqrt(ro2 - dy * dy);
        if (pg_abs(dy) >= r_in) {
            pg_surface_fill_rect(s, cx - dx_out, cy + dy, dx_out * 2 + 1, 1, color);
        } else {
            int dx_in = _isqrt(ri2 - dy * dy);
            int lw = dx_out - dx_in + 1;
            if (lw > 0) {
                pg_surface_fill_rect(s, cx - dx_out, cy + dy, lw, 1, color);
                pg_surface_fill_rect(s, cx + dx_in, cy + dy, lw, 1, color);
            }
        }
        dy = dy + 1;
    }
}

fn pg_draw_circle_alpha(Surface* s, int cx, int cy, int r, int color, int alpha) -> void {
    if (s == null || r <= 0 || alpha <= 0) { return; }
    if (alpha >= 255) { pg_draw_circle(s, cx, cy, r, color, 0); return; }
    int r2 = r * r;
    int dy = 0 - r;
    while (dy <= r) {
        int dx = _isqrt(r2 - dy * dy);
        int px = cx - dx;
        while (px <= cx + dx) {
            _pg_blend_px_raw(s, px, cy + dy, color, alpha);
            px = px + 1;
        }
        dy = dy + 1;
    }
}

fn pg_draw_ellipse(Surface* s, int x, int y, int w, int h, int color, int width) -> void {
    if (s == null || w <= 0 || h <= 0) { return; }
    int rx = w / 2;
    int ry = h / 2;
    if (rx <= 0 || ry <= 0) { pg_surface_fill_rect(s, x, y, w, h, color); return; }
    int cx = x + rx;
    int cy = y + ry;
    int rx2 = rx * rx;
    int ry2 = ry * ry;
    int dy = 0 - ry;
    while (dy <= ry) {
        int num = rx2 * (ry2 - dy * dy);
        int dx = 0;
        if (num > 0) { dx = _isqrt(num / ry2); }
        if (width <= 0) {
            pg_surface_fill_rect(s, cx - dx, cy + dy, dx * 2 + 1, 1, color);
        } else {
            int irx = rx - width;
            int iry = ry - width;
            if (irx <= 0 || iry <= 0 || pg_abs(dy) >= iry) {
                pg_surface_fill_rect(s, cx - dx, cy + dy, dx * 2 + 1, 1, color);
            } else {
                int inum = irx * irx * (iry * iry - dy * dy);
                int idx = 0;
                if (inum > 0) { idx = _isqrt(inum / (iry * iry)); }
                int seg = dx - idx + 1;
                if (seg > 0) {
                    pg_surface_fill_rect(s, cx - dx, cy + dy, seg, 1, color);
                    pg_surface_fill_rect(s, cx + idx, cy + dy, seg, 1, color);
                }
            }
        }
        dy = dy + 1;
    }
}

fn pg_draw_line(Surface* s, int x0, int y0, int x1, int y1, int color, int width) -> void {
    if (s == null) { return; }
    if (width <= 1) {
        int dx = pg_abs(x1 - x0);
        int sx = 0 - 1; if (x0 < x1) { sx = 1; }
        int dy = 0 - pg_abs(y1 - y0);
        int sy = 0 - 1; if (y0 < y1) { sy = 1; }
        int err = dx + dy;
        int x = x0; int y = y0;
        while (true) {
            pg_surface_set_at(s, x, y, color);
            if (x == x1 && y == y1) { break; }
            int e2 = err + err;
            if (e2 >= dy) { if (x == x1) { break; } err = err + dy; x = x + sx; }
            if (e2 <= dx) { if (y == y1) { break; } err = err + dx; y = y + sy; }
        }
        return;
    }
    int r = width / 2;
    int dx = pg_abs(x1 - x0);
    int sx = 0 - 1; if (x0 < x1) { sx = 1; }
    int dy = 0 - pg_abs(y1 - y0);
    int sy = 0 - 1; if (y0 < y1) { sy = 1; }
    int err = dx + dy;
    int x = x0; int y = y0;
    while (true) {
        pg_draw_circle(s, x, y, r, color, 0);
        if (x == x1 && y == y1) { break; }
        int e2 = err + err;
        if (e2 >= dy) { if (x == x1) { break; } err = err + dy; x = x + sx; }
        if (e2 <= dx) { if (y == y1) { break; } err = err + dx; y = y + sy; }
    }
}

fn pg_draw_aaline(Surface* s, int x0, int y0, int x1, int y1, int color) -> void {
    if (s == null) { return; }
    int dx = pg_abs(x1 - x0);
    int dy = pg_abs(y1 - y0);
    if (dx == 0 || dy == 0) { pg_draw_line(s, x0, y0, x1, y1, color, 1); return; }
    int steep = 0;
    if (dy > dx) { steep = 1; int t = x0; x0 = y0; y0 = t; t = x1; x1 = y1; y1 = t; }
    if (x0 > x1) { int t = x0; x0 = x1; x1 = t; t = y0; y0 = y1; y1 = t; }
    int ddx = x1 - x0;
    int ddy = y1 - y0;
    int grad_fp = ddy * 256 / ddx;
    int y_fp = y0 * 256;
    int x = x0;
    while (x <= x1) {
        int yi = y_fp / 256;
        if (y_fp < 0 && (y_fp % 256) != 0) { yi = yi - 1; }
        int frac = y_fp - yi * 256;
        if (steep == 1) {
            _pg_blend_px_raw(s, yi, x, color, 255 - frac);
            _pg_blend_px_raw(s, yi + 1, x, color, frac);
        } else {
            _pg_blend_px_raw(s, x, yi, color, 255 - frac);
            _pg_blend_px_raw(s, x, yi + 1, color, frac);
        }
        y_fp = y_fp + grad_fp;
        x = x + 1;
    }
}

fn pg_draw_lines(Surface* s, int* xs, int* ys, int count, bool closed, int color, int width) -> void {
    if (s == null || xs == null || ys == null || count < 2) { return; }
    int i = 0;
    while (i < count - 1) {
        pg_draw_line(s, xs[i], ys[i], xs[i + 1], ys[i + 1], color, width);
        i = i + 1;
    }
    if (closed) {
        pg_draw_line(s, xs[count - 1], ys[count - 1], xs[0], ys[0], color, width);
    }
}

fn pg_draw_polygon(Surface* s, int* xs, int* ys, int count, int color, int width) -> void {
    if (s == null || xs == null || ys == null || count < 3) { return; }
    if (width > 0) {
        pg_draw_lines(s, xs, ys, count, true, color, width);
        return;
    }
    int ymin = ys[0];
    int ymax = ys[0];
    int i = 1;
    while (i < count) {
        if (ys[i] < ymin) { ymin = ys[i]; }
        if (ys[i] > ymax) { ymax = ys[i]; }
        i = i + 1;
    }
    _pg_sync_surface(s);
    if (ymin < 0) { ymin = 0; }
    if (ymax >= s.h) { ymax = s.h - 1; }

    int max_nodes = count + 4;
    int* nodes = alloc<int>(max_nodes);
    int py = ymin;
    while (py <= ymax) {
        int n = 0;
        int j = count - 1;
        i = 0;
        while (i < count) {
            int yi = ys[i];
            int yj = ys[j];
            if ((yi < py && yj >= py) || (yj < py && yi >= py)) {
                int xint = xs[i] + (py - yi) * (xs[j] - xs[i]) / (yj - yi);
                if (n < max_nodes) {
                    nodes[n] = xint;
                    n = n + 1;
                }
            }
            j = i;
            i = i + 1;
        }
        int a = 0;
        while (a < n - 1) {
            int b = a + 1;
            while (b < n) {
                if (nodes[b] < nodes[a]) {
                    int tmp = nodes[a];
                    nodes[a] = nodes[b];
                    nodes[b] = tmp;
                }
                b = b + 1;
            }
            a = a + 1;
        }
        i = 0;
        while (i + 1 < n) {
            int x0 = nodes[i];
            int x1 = nodes[i + 1];
            if (x1 >= x0) {
                pg_surface_fill_rect(s, x0, py, x1 - x0 + 1, 1, color);
            }
            i = i + 2;
        }
        py = py + 1;
    }
    free(nodes);
}

fn pg_draw_triangle(Surface* s, int x0, int y0, int x1, int y1, int x2, int y2, int color, int width) -> void {
    int* xs = alloc<int>(3);
    int* ys = alloc<int>(3);
    xs[0] = x0; xs[1] = x1; xs[2] = x2;
    ys[0] = y0; ys[1] = y1; ys[2] = y2;
    pg_draw_polygon(s, xs, ys, 3, color, width);
    free(xs);
    free(ys);
}

fn pg_draw_arc(Surface* s, int cx, int cy, int r, int start_deg, int end_deg, int color, int width) -> void {
    if (s == null || r <= 0) { return; }
    if (end_deg < start_deg) {
        int tmp = start_deg; start_deg = end_deg; end_deg = tmp;
    }
    int steps = (end_deg - start_deg) * r / 45;
    if (steps < 8) { steps = 8; }
    if (steps > 360) { steps = 360; }
    int prev_x = cx + ((r as float) * pg_cos_deg(start_deg as float)) as int;
    int prev_y = cy - ((r as float) * pg_sin_deg(start_deg as float)) as int;
    int i = 1;
    while (i <= steps) {
        float ang = (start_deg as float) + ((end_deg - start_deg) as float) * (i as float) / (steps as float);
        int nx = cx + ((r as float) * pg_cos_deg(ang)) as int;
        int ny = cy - ((r as float) * pg_sin_deg(ang)) as int;
        pg_draw_line(s, prev_x, prev_y, nx, ny, color, width);
        prev_x = nx;
        prev_y = ny;
        i = i + 1;
    }
}

fn pg_draw_gradient_v(Surface* s, int x, int y, int w, int h, int c_top, int c_bot) -> void {
    if (s == null || w <= 0 || h <= 0) { return; }
    int row = 0;
    while (row < h) {
        int col = pg_lerp_color(c_top, c_bot, row, h);
        pg_surface_fill_rect(s, x, y + row, w, 1, col);
        row = row + 1;
    }
}

fn pg_draw_gradient_h(Surface* s, int x, int y, int w, int h, int c_left, int c_right) -> void {
    if (s == null || w <= 0 || h <= 0) { return; }
    int col_i = 0;
    while (col_i < w) {
        int col = pg_lerp_color(c_left, c_right, col_i, w);
        pg_surface_fill_rect(s, x + col_i, y, 1, h, col);
        col_i = col_i + 1;
    }
}

// ============================================================================
// 8. Image Loading / Saving & Surface Transforms
// ============================================================================

fn pg_image_load(string path) -> Surface* {
    Image* img = image_load(path);
    if (img == null) { return null; }
    Surface* s = pg_surface_alpha(img.width, img.height);
    int y = 0;
    while (y < img.height) {
        int x = 0;
        while (x < img.width) {
            char* sp = img.data + y * img.stride + x * 4;
            int r = _byte_val(*(sp + 0));
            int g = _byte_val(*(sp + 1));
            int b = _byte_val(*(sp + 2));
            int a = _byte_val(*(sp + 3));
            char* dp = s.pixels + y * s.pitch + x * 4;
            *(dp + 0) = b;
            *(dp + 1) = g;
            *(dp + 2) = r;
            *(dp + 3) = a;
            x = x + 1;
        }
        y = y + 1;
    }
    image_destroy(img);
    return s;
}

fn pg_image_save(Surface* s, string path) -> bool {
    if (s == null) { return false; }
    _pg_sync_surface(s);
    Image* img = image_new(s.w, s.h);
    if (img == null) { return false; }
    int y = 0;
    while (y < s.h) {
        int x = 0;
        while (x < s.w) {
            char* sp = s.pixels + y * s.pitch + x * 4;
            int b = _byte_val(*(sp + 0));
            int g = _byte_val(*(sp + 1));
            int r = _byte_val(*(sp + 2));
            int a = _byte_val(*(sp + 3));
            if (s.per_pixel_alpha == 0) { a = 255; }
            char* dp = img.data + y * img.stride + x * 4;
            *(dp + 0) = r;
            *(dp + 1) = g;
            *(dp + 2) = b;
            *(dp + 3) = a;
            x = x + 1;
        }
        y = y + 1;
    }
    bool ok = image_save(img, path);
    image_destroy(img);
    return ok;
}

fn pg_transform_scale(Surface* src, int new_w, int new_h) -> Surface* {
    if (src == null || new_w <= 0 || new_h <= 0) { return null; }
    _pg_sync_surface(src);
    Surface* dst = pg_surface(new_w, new_h);
    dst.has_colorkey = src.has_colorkey;
    dst.colorkey = src.colorkey;
    dst.alpha = src.alpha;
    dst.per_pixel_alpha = src.per_pixel_alpha;
    int dy = 0;
    while (dy < new_h) {
        int sy = dy * src.h / new_h;
        int dx = 0;
        while (dx < new_w) {
            int sx = dx * src.w / new_w;
            char* sp = src.pixels + sy * src.pitch + sx * 4;
            char* dp = dst.pixels + dy * dst.pitch + dx * 4;
            *(dp + 0) = *(sp + 0);
            *(dp + 1) = *(sp + 1);
            *(dp + 2) = *(sp + 2);
            *(dp + 3) = *(sp + 3);
            dx = dx + 1;
        }
        dy = dy + 1;
    }
    return dst;
}

fn pg_transform_scale2x(Surface* src) -> Surface* {
    if (src == null) { return null; }
    _pg_sync_surface(src);
    return pg_transform_scale(src, src.w * 2, src.h * 2);
}

fn pg_transform_flip(Surface* src, bool flip_x, bool flip_y) -> Surface* {
    if (src == null) { return null; }
    _pg_sync_surface(src);
    Surface* dst = pg_surface(src.w, src.h);
    dst.has_colorkey = src.has_colorkey;
    dst.colorkey = src.colorkey;
    dst.alpha = src.alpha;
    dst.per_pixel_alpha = src.per_pixel_alpha;
    int y = 0;
    while (y < src.h) {
        int sy = y;
        if (flip_y) { sy = src.h - 1 - y; }
        int x = 0;
        while (x < src.w) {
            int sx = x;
            if (flip_x) { sx = src.w - 1 - x; }
            char* sp = src.pixels + sy * src.pitch + sx * 4;
            char* dp = dst.pixels + y * dst.pitch + x * 4;
            *(dp + 0) = *(sp + 0);
            *(dp + 1) = *(sp + 1);
            *(dp + 2) = *(sp + 2);
            *(dp + 3) = *(sp + 3);
            x = x + 1;
        }
        y = y + 1;
    }
    return dst;
}

fn pg_transform_rotate(Surface* src, float angle_deg) -> Surface* {
    if (src == null) { return null; }
    _pg_sync_surface(src);
    float rad = angle_deg * PG_PI / 180.0;
    float c = cos(rad);
    float s = sin(rad);
    float ac = pg_fabs(c);
    float abs_s = pg_fabs(s);
    int nw = ((src.w as float) * ac + (src.h as float) * abs_s + 0.99) as int;
    int nh = ((src.w as float) * abs_s + (src.h as float) * ac + 0.99) as int;
    if (nw < 1) { nw = 1; }
    if (nh < 1) { nh = 1; }

    Surface* dst = pg_surface_alpha(nw, nh);
    dst.alpha = src.alpha;

    float ocx = (src.w as float) / 2.0;
    float ocy = (src.h as float) / 2.0;
    float ncx = (nw as float) / 2.0;
    float ncy = (nh as float) / 2.0;
    int ck = src.colorkey & 0xFFFFFF;

    int y = 0;
    while (y < nh) {
        float dy = (y as float) - ncy;
        int x = 0;
        while (x < nw) {
            float dx = (x as float) - ncx;
            float fsx = dx * c + dy * s + ocx;
            float fsy = (0.0 - dx) * s + dy * c + ocy;
            int sx = fsx as int;
            int sy = fsy as int;
            if (fsx >= 0.0 && fsy >= 0.0 && sx < src.w && sy < src.h) {
                char* sp = src.pixels + sy * src.pitch + sx * 4;
                int b = _byte_val(*(sp + 0));
                int g = _byte_val(*(sp + 1));
                int r = _byte_val(*(sp + 2));
                int a = _byte_val(*(sp + 3));
                if (src.per_pixel_alpha == 0) { a = 255; }
                if (src.has_colorkey == 1) {
                    if (((r << 16) | (g << 8) | b) == ck) { a = 0; }
                }
                if (a > 0) {
                    char* dp = dst.pixels + y * dst.pitch + x * 4;
                    *(dp + 0) = b;
                    *(dp + 1) = g;
                    *(dp + 2) = r;
                    *(dp + 3) = a;
                }
            }
            x = x + 1;
        }
        y = y + 1;
    }
    return dst;
}

// ============================================================================
// 9. Font & Text Rendering
// ============================================================================

struct Font {
    int scale;
    int spacing;
    int bold;
}

fn pg_font(int scale) -> Font {
    Font f;
    if (scale < 1) { scale = 1; }
    if (scale > 8) { scale = 8; }
    f.scale = scale;
    f.spacing = 0;
    f.bold = 0;
    return f;
}

fn pg_font_ex(int scale, int spacing, int bold) -> Font {
    Font f = pg_font(scale);
    f.spacing = spacing;
    f.bold = bold;
    return f;
}

fn pg_font_size(Font* f, string text, int* w, int* h) -> void {
    int n = _str_len(text);
    int sc = 1; int sp = 0;
    if (f != null) { sc = f.scale; sp = f.spacing; }
    if (n <= 0) { *w = 0; *h = 16 * sc; return; }
    *w = n * 8 * sc + (n - 1) * sp;
    *h = 16 * sc;
}

fn pg_font_draw(Font* f, Surface* dst, string text, int x, int y, int fg) -> void {
    if (dst == null) { return; }
    _load_font();
    int sc = 1; int sp = 0; int bold = 0;
    if (f != null) { sc = f.scale; sp = f.spacing; bold = f.bold; }
    int alpha = (fg >> 24) & 255;
    if (alpha == 0) { alpha = 255; }
    char* t = cast<char*>(text);
    int i = 0;
    int cx = x;
    while (_byte_val(*(t + i)) != 0) {
        int ch = _byte_val(*(t + i));
        if (ch >= 32 && ch <= 126) {
            int ci = ch - 32;
            int ry = 0;
            while (ry < 16) {
                int bv = _font_byte(ci, ry);
                int bx = 0;
                while (bx < 8) {
                    if (_bit_at(bv, 7 - bx) == 1) {
                        int sy = 0;
                        while (sy < sc) {
                            int sx = 0;
                            while (sx < sc) {
                                _pg_blend_px_raw(dst, cx + bx * sc + sx, y + ry * sc + sy, fg, alpha);
                                if (bold == 1) {
                                    _pg_blend_px_raw(dst, cx + bx * sc + sx + 1, y + ry * sc + sy, fg, alpha);
                                }
                                sx = sx + 1;
                            }
                            sy = sy + 1;
                        }
                    }
                    bx = bx + 1;
                }
                ry = ry + 1;
            }
        }
        cx = cx + 8 * sc + sp;
        i = i + 1;
    }
}

fn pg_font_draw_centered(Font* f, Surface* dst, string text, int cx, int y, int fg) -> void {
    int tw = 0; int th = 0;
    pg_font_size(f, text, &tw, &th);
    pg_font_draw(f, dst, text, cx - tw / 2, y, fg);
}

fn pg_font_render(Font* f, string text, int fg, int bg) -> Surface* {
    int tw = 0; int th = 0;
    pg_font_size(f, text, &tw, &th);
    if (tw <= 0) { tw = 1; }
    Surface* surf = null;
    if (bg < 0) {
        surf = pg_surface_alpha(tw, th);
        int alpha = (fg >> 24) & 255;
        if (alpha == 0) { alpha = 255; }
        pg_font_draw(f, surf, text, 0, 0, pg_rgba(pg_color_r(fg), pg_color_g(fg), pg_color_b(fg), alpha));
    } else {
        surf = pg_surface(tw, th);
        pg_surface_fill(surf, bg);
        pg_font_draw(f, surf, text, 0, 0, fg);
    }
    return surf;
}

fn pg_draw_text(Surface* dst, int x, int y, string text, int fg, int scale) -> void {
    Font f = pg_font(scale);
    pg_font_draw(&f, dst, text, x, y, fg);
}

fn pg_draw_text_centered(Surface* dst, int cx, int y, string text, int fg, int scale) -> void {
    Font f = pg_font(scale);
    pg_font_draw_centered(&f, dst, text, cx, y, fg);
}

// ============================================================================
// 10. Audio / Mixer & Retro Game SFX (Non-Blocking)
// ============================================================================

struct Sound {
    string wav_path;
    int duration_ms;
    int valid;
    int owns_tmp;

    fn play() -> int {
        if (this.valid == 0) { return 0 - 1; }
        return audio_play_file(this.wav_path, 0);
    }

    fn waitplay() -> int {
        if (this.valid == 0) { return 0 - 1; }
        return audio_play_file(this.wav_path, 1);
    }
}

fn pg_sound_play(Sound* s) -> int {
    if (s == null || s.valid == 0) { return 0 - 1; }
    return audio_play_file(s.wav_path, 0);
}

fn _pg_make_sfx_path() -> string {
    _pg_ensure_str_pool();
    PG_SFX_COUNTER = PG_SFX_COUNTER + 1;
    int pid = sys_getpid();
    char* buf = PG_STR_POOL + PG_STR_IDX * 32;
    PG_STR_IDX = PG_STR_IDX + 1;
    if (PG_STR_IDX >= 32) { PG_STR_IDX = 0; }
    string prefix = "/tmp/mgpg_";
    char* pp = cast<char*>(prefix);
    int o = 0;
    while (*(pp + o) != 0) { *(buf + o) = *(pp + o); o = o + 1; }
    string sp = pg_int_to_str(pid);
    char* spp = cast<char*>(sp);
    int i = 0;
    while (*(spp + i) != 0 && o < 22) { *(buf + o) = *(spp + i); o = o + 1; i = i + 1; }
    *(buf + o) = 95; o = o + 1;
    string sc = pg_int_to_str(PG_SFX_COUNTER);
    char* scp = cast<char*>(sc);
    i = 0;
    while (*(scp + i) != 0 && o < 27) { *(buf + o) = *(scp + i); o = o + 1; i = i + 1; }
    char* ep = buf + o;
    *(ep + 0) = 46; *(ep + 1) = 119; *(ep + 2) = 97; *(ep + 3) = 118; *(ep + 4) = 0;
    return cast<string>(buf);
}

fn pg_sound_load(string wav_path) -> Sound {
    Sound s;
    s.wav_path = wav_path;
    s.duration_ms = 0;
    s.valid = 0;
    s.owns_tmp = 0;
    AudioClip c = audio_load_wav(wav_path);
    if (c.valid == 1) {
        s.duration_ms = audio_duration_ms(&c);
        s.valid = 1;
        audio_clip_free(&c);
    }
    return s;
}

fn pg_sound_from_clip(AudioClip* c) -> Sound {
    Sound s;
    s.valid = 0;
    s.owns_tmp = 0;
    s.duration_ms = 0;
    s.wav_path = "";
    if (c == null || c.valid == 0) { return s; }
    string path = _pg_make_sfx_path();
    int plen = _str_len(path);
    char* perm = alloc<char>(plen + 1);
    _memcpy(perm, cast<char*>(path), plen + 1);
    if (audio_write_wav(cast<string>(perm), c)) {
        s.wav_path = cast<string>(perm);
        s.duration_ms = audio_duration_ms(c);
        s.valid = 1;
        s.owns_tmp = 1;
    } else {
        free(perm);
    }
    return s;
}

fn pg_sound_free(Sound* s) -> void {
    if (s == null) { return; }
    if (s.owns_tmp == 1 && s.valid == 1) {
        sys_unlink(s.wav_path);
        free(cast<char*>(s.wav_path));
    }
    s.valid = 0;
    s.owns_tmp = 0;
}

fn pg_sound_tone(int freq_hz, int duration_ms, int wave, int volume) -> Sound {
    AudioClip c = audio_generate_tone(freq_hz, duration_ms, 22050, 1, 16, wave, volume);
    Sound s = pg_sound_from_clip(&c);
    audio_clip_free(&c);
    return s;
}

fn pg_sound_sweep(int f_start, int f_end, int duration_ms, int wave, int volume) -> Sound {
    if (duration_ms <= 0) { duration_ms = 120; }
    if (volume < 0) { volume = 0; } if (volume > 100) { volume = 100; }
    int sr = 22050;
    int frames = sr * duration_ms / 1000;
    if (frames < 1) { frames = 1; }
    AudioClip c = audio_make_clip(sr, 1, 16, frames * 2);
    if (c.valid == 0) {
        Sound empty; empty.valid = 0; empty.owns_tmp = 0; return empty;
    }
    int phase = 0;
    int i = 0;
    while (i < frames) {
        int freq = f_start + (f_end - f_start) * i / frames;
        if (freq < 20) { freq = 20; }
        int period = sr / freq;
        if (period < 2) { period = 2; }
        phase = phase + 1;
        if (phase >= period) { phase = 0; }

        int env = 100 - (i * 95 / frames);
        int amp = 32000 * volume / 100 * env / 100;
        int sample = amp;
        if (wave == 2) {
            int r = (i * 1103515245 + 12345);
            if (r < 0) { r = 0 - r; }
            int rv = r - (r / 65536) * 65536;
            sample = (rv - 32768) * volume / 100 * env / 100;
        } else {
            if (phase >= period / 2) { sample = 0 - amp; }
        }
        int v = sample;
        if (v < 0) { v = v + 65536; }
        char* cp = c.data + i * 2;
        *(cp + 0) = v & 255;
        *(cp + 1) = (v / 256) & 255;
        i = i + 1;
    }
    Sound s = pg_sound_from_clip(&c);
    audio_clip_free(&c);
    return s;
}

fn pg_sfx_jump() -> Sound      { return pg_sound_sweep(260, 720, 140, 1, 55); }
fn pg_sfx_coin() -> Sound      { return pg_sound_sweep(988, 1319, 130, 1, 55); }
fn pg_sfx_laser() -> Sound     { return pg_sound_sweep(1100, 180, 120, 1, 50); }
fn pg_sfx_hit() -> Sound       { return pg_sound_sweep(180, 55, 110, 2, 65); }
fn pg_sfx_explosion() -> Sound { return pg_sound_sweep(140, 32, 340, 2, 75); }
fn pg_sfx_powerup() -> Sound   { return pg_sound_sweep(330, 1050, 240, 1, 55); }

fn pg_mixer_music_play(string path) -> int {
    pg_mixer_music_stop();
    PG_MUSIC_PID = audio_play_file(path, 0);
    return PG_MUSIC_PID;
}

// ============================================================================
// 11. Sprites, SpriteGroup, Camera2D, ParticleSystem & Tilemap
// ============================================================================

static const int PG_SHAPE_RECT   = 0;
static const int PG_SHAPE_CIRCLE = 1;
static const int PG_SHAPE_IMAGE  = 2;

struct Sprite {
    Rect rect;
    float fx;
    float fy;
    float vx;
    float vy;
    Surface* image;
    int color;
    int shape;
    int radius;
    int visible;
    int alive;
    int tag;

    fn kill() -> void { this.alive = 0; this.visible = 0; }
    fn setpos(float x, float y) -> void { pg_sprite_set_pos(this, x, y); }
    fn movedt(float dt) -> void { pg_sprite_move_dt(this, dt); }
    fn collides(Sprite* other) -> bool { return pg_sprite_collides(this, other); }
    fn collidesrect(Rect* r) -> bool { return pg_sprite_collides_rect(this, r); }
}

fn pg_sprite_set_pos(Sprite* sp, float x, float y) -> void {
    if (sp == null) { return; }
    sp.fx = x;
    sp.fy = y;
    sp.rect.x = x as int;
    sp.rect.y = y as int;
}

fn pg_sprite_move_dt(Sprite* sp, float dt) -> void {
    if (sp == null) { return; }
    sp.fx = sp.fx + sp.vx * dt;
    sp.fy = sp.fy + sp.vy * dt;
    sp.rect.x = sp.fx as int;
    sp.rect.y = sp.fy as int;
}

fn pg_sprite_collides(Sprite* a, Sprite* b) -> bool {
    if (a == null || b == null || a.alive == 0 || b.alive == 0) { return false; }
    if (a.rect.w <= 0 || a.rect.h <= 0 || b.rect.w <= 0 || b.rect.h <= 0) { return false; }
    if (a.rect.x + a.rect.w <= b.rect.x) { return false; }
    if (b.rect.x + b.rect.w <= a.rect.x) { return false; }
    if (a.rect.y + a.rect.h <= b.rect.y) { return false; }
    if (b.rect.y + b.rect.h <= a.rect.y) { return false; }
    return true;
}

fn pg_sprite_collides_rect(Sprite* sp, Rect* r) -> bool {
    if (sp == null || r == null || sp.alive == 0) { return false; }
    if (sp.rect.w <= 0 || sp.rect.h <= 0 || r.w <= 0 || r.h <= 0) { return false; }
    if (sp.rect.x + sp.rect.w <= r.x) { return false; }
    if (r.x + r.w <= sp.rect.x) { return false; }
    if (sp.rect.y + sp.rect.h <= r.y) { return false; }
    if (r.y + r.h <= sp.rect.y) { return false; }
    return true;
}

fn pg_sprite_rect(int x, int y, int w, int h, int color) -> Sprite* {
    Sprite* sp = new Sprite;
    sp.rect = pg_rect(x, y, w, h);
    sp.fx = x as float; sp.fy = y as float;
    sp.vx = 0.0; sp.vy = 0.0;
    sp.image = null;
    sp.color = color;
    sp.shape = PG_SHAPE_RECT;
    sp.radius = w / 2;
    sp.visible = 1;
    sp.alive = 1;
    sp.tag = 0;
    return sp;
}

fn pg_sprite_circle(int cx, int cy, int r, int color) -> Sprite* {
    Sprite* sp = pg_sprite_rect(cx - r, cy - r, r * 2, r * 2, color);
    sp.shape = PG_SHAPE_CIRCLE;
    sp.radius = r;
    return sp;
}

fn pg_sprite_image(Surface* img, int x, int y) -> Sprite* {
    int w = 16; int h = 16;
    if (img != null) { w = img.w; h = img.h; }
    Sprite* sp = pg_sprite_rect(x, y, w, h, PG_WHITE);
    sp.image = img;
    sp.shape = PG_SHAPE_IMAGE;
    return sp;
}

fn pg_sprite_draw(Sprite* sp, Surface* dst, int cam_x, int cam_y) -> void {
    if (sp == null || dst == null || sp.visible == 0 || sp.alive == 0) { return; }
    int sx = sp.rect.x - cam_x;
    int sy = sp.rect.y - cam_y;
    if (sp.image != null) {
        pg_surface_blit(dst, sp.image, sx, sy);
    } else if (sp.shape == PG_SHAPE_CIRCLE) {
        pg_draw_circle(dst, sx + sp.radius, sy + sp.radius, sp.radius, sp.color, 0);
    } else {
        pg_surface_fill_rect(dst, sx, sy, sp.rect.w, sp.rect.h, sp.color);
    }
}

struct SpriteGroup {
    Sprite** items;
    int count;
    int cap;

    fn add(Sprite* sp) -> void { pg_group_add(this, sp); }
    fn remove(Sprite* sp) -> void { pg_group_remove(this, sp); }
    fn clear() -> void { this.count = 0; }
    fn updatedt(float dt) -> void { pg_group_update_dt(this, dt); }
    fn prune() -> void { pg_group_prune_dead(this); }
    fn drawcam(Surface* dst, int cam_x, int cam_y) -> void { pg_group_draw_cam(this, dst, cam_x, cam_y); }
    fn draw(Surface* dst) -> void { pg_group_draw_cam(this, dst, 0, 0); }
}

fn pg_group_new() -> SpriteGroup* {
    SpriteGroup* g = new SpriteGroup;
    g.cap = 32;
    g.count = 0;
    g.items = alloc<Sprite*>(g.cap);
    return g;
}

fn pg_group_free(SpriteGroup* g) -> void {
    if (g == null) { return; }
    if (g.items != null) { free(g.items); }
    free(g);
}

fn pg_group_add(SpriteGroup* g, Sprite* sp) -> void {
    if (g == null || sp == null) { return; }
    int i = 0;
    while (i < g.count) {
        if (g.items[i] == sp) { return; }
        i = i + 1;
    }
    if (g.count >= g.cap) {
        int ncap = g.cap * 2;
        if (ncap < 16) { ncap = 16; }
        Sprite** ni = alloc<Sprite*>(ncap);
        i = 0;
        while (i < g.count) { ni[i] = g.items[i]; i = i + 1; }
        if (g.items != null) { free(g.items); }
        g.items = ni;
        g.cap = ncap;
    }
    g.items[g.count] = sp;
    g.count = g.count + 1;
}

fn pg_group_remove(SpriteGroup* g, Sprite* sp) -> void {
    if (g == null) { return; }
    int i = 0;
    while (i < g.count) {
        if (g.items[i] == sp) {
            g.items[i] = g.items[g.count - 1];
            g.count = g.count - 1;
            return;
        }
        i = i + 1;
    }
}

fn pg_group_update_dt(SpriteGroup* g, float dt) -> void {
    if (g == null) { return; }
    int i = 0;
    while (i < g.count) {
        Sprite* sp = g.items[i];
        if (sp != null && sp.alive == 1) {
            pg_sprite_move_dt(sp, dt);
        }
        i = i + 1;
    }
}

fn pg_group_prune_dead(SpriteGroup* g) -> void {
    if (g == null) { return; }
    int i = 0;
    while (i < g.count) {
        Sprite* sp = g.items[i];
        if (sp == null || sp.alive == 0) {
            g.items[i] = g.items[g.count - 1];
            g.count = g.count - 1;
        } else {
            i = i + 1;
        }
    }
}

fn pg_group_draw_cam(SpriteGroup* g, Surface* dst, int cam_x, int cam_y) -> void {
    if (g == null || dst == null) { return; }
    int i = 0;
    while (i < g.count) {
        pg_sprite_draw(g.items[i], dst, cam_x, cam_y);
        i = i + 1;
    }
}

fn pg_group_draw(SpriteGroup* g, Surface* dst) -> void {
    pg_group_draw_cam(g, dst, 0, 0);
}

fn pg_sprite_collide_group(Sprite* sp, SpriteGroup* g, bool dokill) -> Sprite* {
    if (sp == null || g == null || sp.alive == 0) { return null; }
    int i = 0;
    while (i < g.count) {
        Sprite* other = g.items[i];
        if (other != null && other.alive == 1 && other != sp) {
            if (pg_sprite_collides(sp, other)) {
                if (dokill) { other.alive = 0; other.visible = 0; }
                return other;
            }
        }
        i = i + 1;
    }
    return null;
}

// ─── Camera2D with Smooth Follow & Screen Shake ─────────────────────────────
struct Camera2D {
    float x;
    float y;
    int w;
    int h;
    float shake_amp;
    int shake_ms;
    int shake_ox;
    int shake_oy;

    fn follow(float tx, float ty, float smooth) -> void { pg_camera_follow(this, tx, ty, smooth); }
    fn clamp(int world_w, int world_h) -> void { pg_camera_clamp(this, world_w, world_h); }
    fn shake(float amp, int duration_ms) -> void { pg_camera_shake(this, amp, duration_ms); }
    fn update(int dt_ms) -> void { pg_camera_update(this, dt_ms); }
    fn offx() -> int { return (this.x as int) + this.shake_ox; }
    fn offy() -> int { return (this.y as int) + this.shake_oy; }
}

fn pg_camera(int w, int h) -> Camera2D {
    Camera2D c;
    c.x = 0.0; c.y = 0.0;
    c.w = w; c.h = h;
    c.shake_amp = 0.0; c.shake_ms = 0;
    c.shake_ox = 0; c.shake_oy = 0;
    return c;
}

fn pg_camera_follow(Camera2D* c, float tx, float ty, float smooth) -> void {
    float target_x = tx - (c.w as float) / 2.0;
    float target_y = ty - (c.h as float) / 2.0;
    if (smooth <= 0.0 || smooth >= 1.0) {
        c.x = target_x;
        c.y = target_y;
    } else {
        c.x = c.x + (target_x - c.x) * smooth;
        c.y = c.y + (target_y - c.y) * smooth;
    }
}

fn pg_camera_clamp(Camera2D* c, int world_w, int world_h) -> void {
    float max_x = (world_w - c.w) as float;
    float max_y = (world_h - c.h) as float;
    if (max_x < 0.0) { max_x = 0.0; }
    if (max_y < 0.0) { max_y = 0.0; }
    if (c.x < 0.0) { c.x = 0.0; }
    if (c.y < 0.0) { c.y = 0.0; }
    if (c.x > max_x) { c.x = max_x; }
    if (c.y > max_y) { c.y = max_y; }
}

fn pg_camera_shake(Camera2D* c, float amp, int duration_ms) -> void {
    c.shake_amp = amp;
    c.shake_ms = duration_ms;
}

fn pg_camera_update(Camera2D* c, int dt_ms) -> void {
    if (c.shake_ms > 0) {
        c.shake_ms = c.shake_ms - dt_ms;
        if (c.shake_ms <= 0) {
            c.shake_ms = 0;
            c.shake_ox = 0;
            c.shake_oy = 0;
        } else {
            int ia = c.shake_amp as int;
            if (ia < 1) { ia = 1; }
            c.shake_ox = pg_randint(0 - ia, ia);
            c.shake_oy = pg_randint(0 - ia, ia);
        }
    }
}

// ─── Particle System (Arcade Juice: Sparks, Explosions, Trails) ─────────────
static const int PG_MAX_PARTICLES = 512;

struct ParticleSystem {
    float* x;
    float* y;
    float* vx;
    float* vy;
    int* life_ms;
    int* max_life_ms;
    int* size;
    int* color;
    int* active;
    float gravity;

    fn emit(float px, float py, float pvx, float pvy, int life, int sz, int col) -> void {
        pg_particles_emit(this, px, py, pvx, pvy, life, sz, col);
    }
    fn burst(float px, float py, int count, float speed, int life_ms, int col) -> void {
        pg_particles_burst(this, px, py, count, speed, life_ms, col);
    }
    fn update(int dt_ms) -> void { pg_particles_update(this, dt_ms); }
    fn draw(Surface* dst, int cam_x, int cam_y) -> void { pg_particles_draw(this, dst, cam_x, cam_y); }
}

fn pg_particles_new(float gravity) -> ParticleSystem* {
    ParticleSystem* ps = new ParticleSystem;
    ps.x = alloc<float>(PG_MAX_PARTICLES);
    ps.y = alloc<float>(PG_MAX_PARTICLES);
    ps.vx = alloc<float>(PG_MAX_PARTICLES);
    ps.vy = alloc<float>(PG_MAX_PARTICLES);
    ps.life_ms = alloc<int>(PG_MAX_PARTICLES);
    ps.max_life_ms = alloc<int>(PG_MAX_PARTICLES);
    ps.size = alloc<int>(PG_MAX_PARTICLES);
    ps.color = alloc<int>(PG_MAX_PARTICLES);
    ps.active = alloc<int>(PG_MAX_PARTICLES);
    int i = 0;
    while (i < PG_MAX_PARTICLES) { ps.active[i] = 0; i = i + 1; }
    ps.gravity = gravity;
    return ps;
}

fn pg_particles_emit(ParticleSystem* ps, float px, float py, float pvx, float pvy, int life, int sz, int col) -> void {
    if (ps == null) { return; }
    int i = 0;
    while (i < PG_MAX_PARTICLES) {
        if (ps.active[i] == 0) {
            ps.x[i] = px; ps.y[i] = py;
            ps.vx[i] = pvx; ps.vy[i] = pvy;
            ps.life_ms[i] = life;
            ps.max_life_ms[i] = life;
            ps.size[i] = sz;
            ps.color[i] = col;
            ps.active[i] = 1;
            return;
        }
        i = i + 1;
    }
}

fn pg_particles_burst(ParticleSystem* ps, float px, float py, int count, float speed, int life_ms, int col) -> void {
    if (ps == null) { return; }
    int i = 0;
    while (i < count) {
        float ang = pg_randfloat(0.0, 360.0);
        float spd = pg_randfloat(speed * 0.3, speed);
        float pvx = pg_cos_deg(ang) * spd;
        float pvy = pg_sin_deg(ang) * spd;
        int sz = pg_randint(2, 5);
        int l = pg_randint(life_ms / 2, life_ms);
        pg_particles_emit(ps, px, py, pvx, pvy, l, sz, col);
        i = i + 1;
    }
}

fn pg_particles_update(ParticleSystem* ps, int dt_ms) -> void {
    if (ps == null) { return; }
    float dt = (dt_ms as float) / 1000.0;
    int i = 0;
    while (i < PG_MAX_PARTICLES) {
        if (ps.active[i] == 1) {
            ps.life_ms[i] = ps.life_ms[i] - dt_ms;
            if (ps.life_ms[i] <= 0) {
                ps.active[i] = 0;
            } else {
                ps.vy[i] = ps.vy[i] + ps.gravity * dt;
                ps.x[i] = ps.x[i] + ps.vx[i] * dt;
                ps.y[i] = ps.y[i] + ps.vy[i] * dt;
            }
        }
        i = i + 1;
    }
}

fn pg_particles_draw(ParticleSystem* ps, Surface* dst, int cam_x, int cam_y) -> void {
    if (ps == null || dst == null) { return; }
    int i = 0;
    while (i < PG_MAX_PARTICLES) {
        if (ps.active[i] == 1) {
            int sx = (ps.x[i] as int) - cam_x;
            int sy = (ps.y[i] as int) - cam_y;
            int sz = ps.size[i];
            int al = 255;
            if (ps.max_life_ms[i] > 0) {
                al = ps.life_ms[i] * 255 / ps.max_life_ms[i];
            }
            if (al >= 220) {
                pg_surface_fill_rect(dst, sx - sz / 2, sy - sz / 2, sz, sz, ps.color[i]);
            } else if (al > 10) {
                pg_draw_rect_alpha(dst, sx - sz / 2, sy - sz / 2, sz, sz, ps.color[i], al);
            }
        }
        i = i + 1;
    }
}

fn pg_particles_free(ParticleSystem* ps) -> void {
    if (ps == null) { return; }
    free(ps.x); free(ps.y); free(ps.vx); free(ps.vy);
    free(ps.life_ms); free(ps.max_life_ms); free(ps.size);
    free(ps.color); free(ps.active);
    free(ps);
}

// ─── Tilemap (Colors or Sprite Surfaces + AABB Collision) ────────────────────
struct Tilemap {
    int* tiles;
    int map_w;
    int map_h;
    int tile_w;
    int tile_h;
    int* colors;
    Surface** tile_surfs;
    int palette_size;

    fn set(int tx, int ty, int id) -> void { pg_tilemap_set(this, tx, ty, id); }
    fn get(int tx, int ty) -> int { return pg_tilemap_get(this, tx, ty); }
    fn setcolor(int id, int color) -> void { pg_tilemap_set_color(this, id, color); }
    fn setsurf(int id, Surface* surf) -> void { pg_tilemap_set_surface(this, id, surf); }
    fn collides(Rect* r) -> bool { return pg_tilemap_collides(this, r); }
    fn draw(Surface* dst, int cam_x, int cam_y) -> void { pg_tilemap_draw(this, dst, cam_x, cam_y); }
}

fn pg_tilemap_set(Tilemap* tm, int tx, int ty, int id) -> void {
    if (tm == null || tx < 0 || ty < 0 || tx >= tm.map_w || ty >= tm.map_h) { return; }
    tm.tiles[ty * tm.map_w + tx] = id;
}

fn pg_tilemap_get(Tilemap* tm, int tx, int ty) -> int {
    if (tm == null || tx < 0 || ty < 0 || tx >= tm.map_w || ty >= tm.map_h) { return 0; }
    return tm.tiles[ty * tm.map_w + tx];
}

fn pg_tilemap_set_color(Tilemap* tm, int id, int color) -> void {
    if (tm == null || id < 0 || id >= tm.palette_size) { return; }
    tm.colors[id] = color;
}

fn pg_tilemap_set_surface(Tilemap* tm, int id, Surface* surf) -> void {
    if (tm == null || id < 0 || id >= tm.palette_size) { return; }
    tm.tile_surfs[id] = surf;
}

fn pg_tilemap_collides(Tilemap* tm, Rect* r) -> bool {
    if (tm == null || r == null || r.w <= 0 || r.h <= 0) { return false; }
    int x0 = r.x / tm.tile_w;
    int y0 = r.y / tm.tile_h;
    int x1 = (r.x + r.w - 1) / tm.tile_w;
    int y1 = (r.y + r.h - 1) / tm.tile_h;
    if (x0 < 0) { x0 = 0; }
    if (y0 < 0) { y0 = 0; }
    if (x1 >= tm.map_w) { x1 = tm.map_w - 1; }
    if (y1 >= tm.map_h) { y1 = tm.map_h - 1; }
    int ty = y0;
    while (ty <= y1) {
        int tx = x0;
        while (tx <= x1) {
            if (tm.tiles[ty * tm.map_w + tx] > 0) { return true; }
            tx = tx + 1;
        }
        ty = ty + 1;
    }
    return false;
}

fn pg_tilemap_draw(Tilemap* tm, Surface* dst, int cam_x, int cam_y) -> void {
    if (tm == null || dst == null) { return; }
    _pg_sync_surface(dst);
    int x0 = cam_x / tm.tile_w - 1;
    int y0 = cam_y / tm.tile_h - 1;
    int x1 = (cam_x + dst.w) / tm.tile_w + 1;
    int y1 = (cam_y + dst.h) / tm.tile_h + 1;
    if (x0 < 0) { x0 = 0; }
    if (y0 < 0) { y0 = 0; }
    if (x1 >= tm.map_w) { x1 = tm.map_w - 1; }
    if (y1 >= tm.map_h) { y1 = tm.map_h - 1; }
    int ty = y0;
    while (ty <= y1) {
        int tx = x0;
        while (tx <= x1) {
            int id = tm.tiles[ty * tm.map_w + tx];
            if (id > 0 && id < tm.palette_size) {
                int sx = tx * tm.tile_w - cam_x;
                int sy = ty * tm.tile_h - cam_y;
                if (tm.tile_surfs[id] != null) {
                    pg_surface_blit(dst, tm.tile_surfs[id], sx, sy);
                } else {
                    pg_surface_fill_rect(dst, sx, sy, tm.tile_w, tm.tile_h, tm.colors[id]);
                }
            }
            tx = tx + 1;
        }
        ty = ty + 1;
    }
}

fn pg_tilemap(int map_w, int map_h, int tile_w, int tile_h) -> Tilemap* {
    Tilemap* tm = new Tilemap;
    tm.map_w = map_w; tm.map_h = map_h;
    tm.tile_w = tile_w; tm.tile_h = tile_h;
    int n = map_w * map_h;
    tm.tiles = alloc<int>(n);
    int i = 0;
    while (i < n) { tm.tiles[i] = 0; i = i + 1; }
    tm.palette_size = 64;
    tm.colors = alloc<int>(64);
    tm.tile_surfs = alloc<Surface*>(64);
    i = 0;
    while (i < 64) {
        tm.colors[i] = PG_GRAY;
        tm.tile_surfs[i] = null;
        i = i + 1;
    }
    return tm;
}

fn pg_tilemap_free(Tilemap* tm) -> void {
    if (tm == null) { return; }
    free(tm.tiles);
    free(tm.colors);
    free(tm.tile_surfs);
    free(tm);
}
