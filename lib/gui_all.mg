// gui_all.mg — Unified Magnetar GUI library (base + SCI-FI HUD).
//
// Merged from these three sources, with no methods dropped:
//   gui.mg                  canonical newest base; already a superset of
//                           lib/gui.mg and lib11/gui.mg (both identical).
//   lib/gui.mg / lib11/gui.mg  older GUI revision; every definition is
//                           present in the base below.
//   lib/gui_scifi_hud.mg    appended below as the "SCI-FI HUD" sections.
//
// Usage: use "lib/gui_all.mg";
// No external libraries. Pure syscall GUI (X11 / DRM / framebuffer).
//
// gui.mg — Magnetar GUI Module (Professional Dual-Mode: Direct card0 + X11 Desktop Window)
// Pure syscall GUI with VGA 8x16 font rendering
//
// Dual-Mode Architecture:
//   1. Desktop Window Mode (like Tkinter/GTK/Qt):
//      - Real desktop window via /tmp/.X11-unix/X0 Unix domain socket & X11 wire protocol.
//      - Dynamic resizing and fullscreen support without distortion.
//      - Zero external dependencies: NO libc, NO libX11.
//   2. Direct Card0 Mode (/dev/dri/cardN DRM/KMS):
//      - Draws directly to physical scanout buffer via dumb buffers.
//      - Fallback to /dev/fb0.

// ─── Syscall Externs ────────────────────────────────────
extern fn sys_open(string path, int flags, int mode) -> int;
extern fn sys_close(int fd) -> int;
extern fn sys_read(int fd, char* buf, int count) -> int;
extern fn sys_write(int fd, char* data, int count) -> int;
extern fn sys_mmap(int addr, int len, int prot, int flags, int fd, int off) -> int;
extern fn sys_munmap(int addr, int len) -> int;
extern fn sys_ioctl(int fd, int req, int arg) -> int;

// ─── Socket & System Externs ────────────────────────────
extern fn sys_socket(int domain, int type, int protocol) -> int;
extern fn sys_connect(int fd, char* addr, int addrlen) -> int;
extern fn sys_send(int fd, char* buf, int count, int flags) -> int;
extern fn sys_recv(int fd, char* buf, int count, int flags) -> int;
extern fn sys_poll(char* fds, int nfds, int timeout) -> int;
extern fn sleep_ms(int ms) -> void;
extern fn print_str(string s) -> void;
extern fn print_int(int n) -> void;

// ─── Constants ───────────────────────────────────────────
static const int FBIOGET_VSCREENINFO = 17920;
static const int MAP_SHARED = 1;
static const int MAP_PRIVATE = 2;
static const int MAP_ANONYMOUS = 32;
static const int PROT_RW = 3;
static const int O_RDONLY = 0;
static const int O_RDWR = 2;
static const int O_NONBLOCK = 2048;

// ─── DRM/KMS Constants (Linux /dev/dri/cardN) ────────────
static const int DRM_IOCTL_GETRESOURCES  = 0xC04064A0;
static const int DRM_IOCTL_GETCRTC       = 0xC06864A1;
static const int DRM_IOCTL_SETCRTC       = 0xC06864A2;
static const int DRM_IOCTL_GETENCODER    = 0xC01464A6;
static const int DRM_IOCTL_GETCONNECTOR  = 0xC05064A7;
static const int DRM_IOCTL_ADDFB         = 0xC01C64AE;
static const int DRM_IOCTL_RMFB          = 0xC00464AF;
static const int DRM_IOCTL_CREATE_DUMB   = 0xC02064B2;
static const int DRM_IOCTL_MAP_DUMB      = 0xC01064B3;
static const int DRM_IOCTL_DESTROY_DUMB  = 0xC00464B4;
static const int DRM_FORMAT_XRGB8888     = 0x34325258;
static const int DRM_MODE_CONNECTED      = 1;
static const int DRM_MODE_TYPE_PREFERRED = 8;

// ─── Standard Colors ─────────────────────────────────────
static const int COLOR_BLACK     = 0;
static const int COLOR_WHITE     = 16777215;
static const int COLOR_RED       = 16711680;
static const int COLOR_GREEN     = 65280;
static const int COLOR_BLUE      = 255;
static const int COLOR_GRAY      = 8421504;
static const int COLOR_DARKGRAY  = 4210752;
static const int COLOR_LIGHTGRAY = 12632256;

// ─── Display Buffers & Sizing ────────────────────────────
static int G_FB_FD = 0;
static int G_FB_ADDR = 0;
static int G_BACK = 0;
static int G_DRAW = 0;
static int G_FB_SIZE = 0;
static int G_FB_CAPACITY = 0;
static int G_XRES = 0;
static int G_YRES = 0;
static int G_BPP = 0;
static int G_GUI_SCALE = 1;

static int G_MOUSE_FD = 0 - 1;
static int G_MOUSE_X = 0;
static int G_MOUSE_Y = 0;
static int G_MOUSE_BTN = 0;
static int G_MOUSE_PREV_BTN = 0;
static int G_MOUSE_CLICK = 0;
static int G_MOUSE_RIGHT = 0;
static int G_MOUSE_RIGHT_CLICK = 0;
static int G_MOUSE_WHEEL = 0;
static int G_MBUF = 0;
static int G_MOUSE_PENDING = 0;
static int G_MOUSE_SPEED = 2;
static int G_KB_FD = 0 - 1;
static int G_KB_STATE = 0;
static int G_KB_QUEUE = 0;
static int G_KB_MODQ = 0;
static int G_KB_LAST_MOD = 0;
static int G_KB_HEAD = 0;
static int G_KB_COUNT = 0;
static int G_KB_CAPS = 0;
static int G_KB_DROPPED = 0;
static int G_KB_SHIFT = 0;
static int G_KB_CTRL = 0;

// DRM/KMS state
static int G_DRM_ACTIVE = 0;
static int G_DRM_FB_ID = 0;
static int G_DRM_HANDLE = 0;
static int G_DRM_PITCH = 0;
static int G_DRM_CRTC_ID = 0;
static int G_DRM_CONN_ID = 0;
static int G_DRM_ENC_ID = 0;
static int G_DRM_MODE = 0;

static int G_FB_WIDTH = 0;
static int G_FB_HEIGHT = 0;

// ─── X11 Backend Constants & State ───────────────────────
static const int AF_UNIX = 1;
static const int X11_SOCK_STREAM = 1;

static const int X11_OP_CREATE_WINDOW  = 1;
static const int X11_OP_DESTROY_WINDOW = 4;
static const int X11_OP_MAP_WINDOW     = 8;
static const int X11_OP_INTERN_ATOM    = 16;
static const int X11_OP_CHANGE_PROP    = 18;
static const int X11_OP_CREATE_GC      = 55;
static const int X11_OP_FREE_GC        = 60;
static const int X11_OP_PUT_IMAGE      = 72;

static const int X11_EV_KEY_PRESS      = 2;
static const int X11_EV_KEY_RELEASE    = 3;
static const int X11_EV_BUTTON_PRESS   = 4;
static const int X11_EV_BUTTON_RELEASE = 5;
static const int X11_EV_MOTION_NOTIFY  = 6;
static const int X11_EV_EXPOSE         = 12;
static const int X11_EV_CONFIGURE      = 22;
static const int X11_EV_CLIENT_MESSAGE = 33;

static const int X11_MASK_KEY    = 3;
static const int X11_MASK_BUTTON = 12;
static const int X11_MASK_MOTION = 64;
static const int X11_MASK_EXPOSE = 32768;
static const int X11_MASK_STRUCT = 131072;
static const int X11_IMAGE_Zpixmap = 2;

static int G_X11_ACTIVE = 0;
static int G_X11_HIDE_DECOR = 0;
static int G_X11_FD = 0 - 1;
static int G_X11_ROOT = 0;
static int G_X11_ROOT_DEPTH = 0;
static int G_X11_ROOT_VISUAL = 0;
static int G_X11_WID = 0;
static int G_X11_GC = 0;
static int G_X11_RID_BASE = 0;
static int G_X11_RID_NEXT = 0;
static int G_X11_ATOM_WM_PROTO = 0;
static int G_X11_ATOM_WM_DEL = 0;
static int G_X11_ATOM_WM_CHANGE_STATE = 0;
static int G_X11_ATOM_NET_STATE = 0;
static int G_X11_ATOM_NET_MAX_VERT = 0;
static int G_X11_ATOM_NET_MAX_HORZ = 0;
static int G_X11_ATOM_NET_WORKAREA = 0;
static int G_X11_SCREEN_W = 0;
static int G_X11_SCREEN_H = 0;
static int G_X11_WORK_X = 0;
static int G_X11_WORK_Y = 0;
static int G_X11_WORK_W = 0;
static int G_X11_WORK_H = 0;
static int G_SHAPE_EXT = 0;
static int SF_TRANSPARENT = 0;
static char* SF_MASK = 0;
static int SF_MASK_STRIDE = 0;
static int SF_MASK_SIZE = 0;
static int SF_MASK_WID = 0;
static int G_SF_MAXIMIZED = 0;
static int DSK_READY = 0;
static int G_SF_SAVED_X = 0;
static int G_SF_SAVED_Y = 0;
static int G_SF_SAVED_W = 0;
static int G_SF_SAVED_H = 0;
static int G_X11_WIN_W = 0;
static int G_X11_WIN_H = 0;
static int G_X11_WIN_X = 100;
static int G_X11_WIN_Y = 100;
static int G_MOUSE_ROOT_X = 0;
static int G_MOUSE_ROOT_Y = 0;
static int DSK_DRAG_ROOT_X11 = 0;
static int DSK_ROOT_DRAG_START_X = 0;
static int DSK_ROOT_DRAG_START_Y = 0;
static int DSK_ROOT_WIN_START_X = 0;
static int DSK_ROOT_WIN_START_Y = 0;
static int G_X11_CLOSE_REQ = 0;
static char* G_X11_EVBUF = 0;
static char* G_X11_REQ_BUF = 0;
static char* G_PFD_SCRATCH = 0;   // 8 bytes for pollfd in _x11_process_events
static char* G_EV_SCRATCH = 0;    // 32 bytes for X11 events
static char* G_REQ_SCRATCH = 0;   // 512 bytes for small requests (< 256 bytes)
static int G_KB_CAPS_HELD = 0;    // Prevents CapsLock auto-repeat toggle
static int G_GUI_DEBUG = 0;        // Debug: 1 = draw magenta outlines on every rect call

static char* G_X11_AUTH_NAME = 0;
static int G_X11_AUTH_NAME_LEN = 0;
static char* G_X11_AUTH_DATA = 0;
static int G_X11_AUTH_DATA_LEN = 0;

// ─── Font Data (VGA 8x16, ASCII 32-126) ─────────────────
static string G_FONT;

// ─── Internal Bit/Math Helpers ───────────────────────────
fn _byte_val(int v) -> int {
    int b = v - (v / 256) * 256;
    if (b < 0) { b = b + 256; }
    return b;
}

fn _hex_val(int ch) -> int {
    if (ch >= 65 && ch <= 70) { return ch - 55; }
    if (ch >= 97 && ch <= 102) { return ch - 87; }
    return ch - 48;
}

fn _bit_at(int bv, int pos) -> int {
    int div = 1;
    if (pos == 1) { div = 2; }
    else if (pos == 2) { div = 4; }
    else if (pos == 3) { div = 8; }
    else if (pos == 4) { div = 16; }
    else if (pos == 5) { div = 32; }
    else if (pos == 6) { div = 64; }
    else if (pos == 7) { div = 128; }
    int v = bv / div;
    return v - (v / 2) * 2;
}

fn _font_byte(int ci, int row) -> int {
    int off = (ci * 16 + row) * 2;
    char* f = cast<char*>(G_FONT);
    int hi = _hex_val(_byte_val(*(f + off)));
    int lo = _hex_val(_byte_val(*(f + off + 1)));
    return hi * 16 + lo;
}

fn _str_len(string s) -> int {
    if (cast<int>(s) <= 0) { return 0; }
    char* p = cast<char*>(s);
    int n = 0;
    while (_byte_val(*(p + n)) != 0) { n = n + 1; }
    return n;
}

// دالة مساعدة لطباعة الأخطاء التشخيصية إلى stderr بدون استخدام libc
fn _dbg_err(string msg, int code) -> void {
    int mlen = _str_len(msg);
    if (mlen > 0) {
        sys_write(2, cast<char*>(msg), mlen);
    }
    if (code != 0) {
        char* buf = alloc<char>(32);
        _zero(buf, 32);
        int val = code;
        int is_neg = 0;
        if (val < 0) { is_neg = 1; val = 0 - val; }
        int pos = 30;
        if (val == 0) {
            *(buf + pos) = 48;
            pos = pos - 1;
        } else {
            while (val > 0) {
                *(buf + pos) = 48 + (val - (val / 10) * 10);
                pos = pos - 1;
                val = val / 10;
            }
        }
        if (is_neg == 1) {
            *(buf + pos) = 45; // '-'
            pos = pos - 1;
        }
        sys_write(2, cast<char*>(" ["), 2);
        sys_write(2, buf + pos + 1, 30 - pos);
        sys_write(2, cast<char*>("]"), 1);
        free(buf);
    }
    sys_write(2, cast<char*>("\n"), 1);
}

fn gui_rgb(int r, int g, int b) -> int {
    if (r < 0) { r = 0; } if (r > 255) { r = 255; }
    if (g < 0) { g = 0; } if (g > 255) { g = 255; }
    if (b < 0) { b = 0; } if (b > 255) { b = 255; }
    return r * 65536 + g * 256 + b;
}

// Mix two colors. t = 0 returns c1, t = 255 returns c2.
fn gui_mix_color(int c1, int c2, int t) -> int {
    if (t <= 0) { return c1; }
    if (t >= 255) { return c2; }
    int r1 = c1 / 65536;
    int g1 = (c1 / 256) - (c1 / 65536) * 256;
    int b1 = c1 - (c1 / 256) * 256;
    int r2 = c2 / 65536;
    int g2 = (c2 / 256) - (c2 / 65536) * 256;
    int b2 = c2 - (c2 / 256) * 256;
    int r = r1 + (r2 - r1) * t / 255;
    int g = g1 + (g2 - g1) * t / 255;
    int b = b1 + (b2 - b1) * t / 255;
    return gui_rgb(r, g, b);
}

fn gui_lighten(int color, int amount) -> int {
    return gui_mix_color(color, gui_rgb(255, 255, 255), amount);
}

fn gui_darken(int color, int amount) -> int {
    return gui_mix_color(color, gui_rgb(0, 0, 0), amount);
}

fn _fb_u32(char* p, int off) -> int {
    int v = 0;
    int i = 3;
    while (i >= 0) {
        int b = _byte_val(*(p + off + i));
        v = v * 256 + b;
        i = i - 1;
    }
    return v;
}

fn _fb_px(int idx, int color) -> void {
    char* fb = cast<char*>(G_DRAW) + idx * 4;
    int b = color - (color / 256) * 256;
    int g = (color / 256) - (color / 65536) * 256;
    int r = color / 65536;
    *(fb + 0) = b;
    *(fb + 1) = g;
    *(fb + 2) = r;
    // إذا كان العمق 32-بت (ARGB) نكتب alpha=255 حتى لا تتجاهل مدراء النوافذ (Compositors) الإطار
    int a = 0;
    if (G_X11_ROOT_DEPTH == 32) { a = 255; }
    *(fb + 3) = a;
}

fn _rd16(char* p, int off) -> int {
    int lo = _byte_val(*(p + off));
    int hi = _byte_val(*(p + off + 1));
    return lo + hi * 256;
}

fn _rd64(char* p, int off) -> int {
    int lo = _fb_u32(p, off);
    int hi = _fb_u32(p, off + 4);
    return hi * 65536 * 65536 + lo;
}

fn _wr8(char* p, int off, int v) -> void {
    *(p + off) = _byte_val(v);
}

fn _wr16(char* p, int off, int v) -> void {
    _wr8(p, off, v);
    _wr8(p, off + 1, v / 256);
}

fn _wr32(char* p, int off, int v) -> void {
    _wr16(p, off, v);
    _wr16(p, off + 2, v / 65536);
}

fn _wr64(char* p, int off, int v) -> void {
    _wr32(p, off, v);
    _wr32(p, off + 4, v / 65536 / 65536);
}

fn _zero(char* p, int n) -> void {
    int i = 0;
    while (i + 8 <= n) {
        *(cast<int*>(p + i)) = 0;
        i = i + 8;
    }
    while (i < n) { *(p + i) = 0; i = i + 1; }
}

fn _memcpy(char* d, char* s, int n) -> void {
    int i = 0;
    while (i + 8 <= n) {
        *(cast<int*>(d + i)) = *(cast<int*>(s + i));
        i = i + 8;
    }
    while (i < n) {
        *(d + i) = *(s + i);
        i = i + 1;
    }
}

fn _pad4(int n) -> int {
    int r = n - (n / 4) * 4;
    if (r == 0) { return n; }
    return n + 4 - r;
}

// ─── Real Linux Environment Reader (/proc/self/environ) ──
fn _real_get_env(string key) -> string {
    int fd = sys_open("/proc/self/environ", 0, 0);
    if (fd < 0) { return ""; }
    char* buf = alloc<char>(16384);
    _zero(buf, 16384);
    int n = sys_read(fd, buf, 16384);
    sys_close(fd);
    if (n <= 0) {
        free(buf);
        return "";
    }

    int klen = _str_len(key);
    char* kp = cast<char*>(key);
    int i = 0;
    while (i < n) {
        int matched = 1;
        int j = 0;
        while (j < klen) {
            if (_byte_val(*(buf + i + j)) != _byte_val(*(kp + j))) {
                matched = 0;
                j = klen;
            } else {
                j = j + 1;
            }
        }
        if (matched == 1 && _byte_val(*(buf + i + klen)) == 61) {
            int vstart = i + klen + 1;
            int vend = vstart;
            while (vend < n && _byte_val(*(buf + vend)) != 0) {
                vend = vend + 1;
            }
            int vlen = vend - vstart;
            char* val = alloc<char>(vlen + 2);
            _zero(val, vlen + 2);
            int k = 0;
            while (k < vlen) {
                *(val + k) = *(buf + vstart + k);
                k = k + 1;
            }
            *(val + k) = 0;
            free(buf);
            return cast<string>(val);
        }
        while (i < n && _byte_val(*(buf + i)) != 0) {
            i = i + 1;
        }
        i = i + 1;
    }
    free(buf);
    return "";
}

// ─── X11 MIT-MAGIC-COOKIE-1 Reader ───────────────────────
fn _x11_read_auth() -> int {
    string path = _real_get_env("XAUTHORITY");
    if (_str_len(path) == 0) {
        string home = _real_get_env("HOME");
        if (_str_len(home) == 0) { return 0; }
        char* buf = alloc<char>(256);
        _zero(buf, 256);
        char* hp = cast<char*>(home);
        int hi = 0;
        while (_byte_val(*(hp + hi)) != 0) {
            *(buf + hi) = *(hp + hi);
            hi = hi + 1;
        }
        char* suf = cast<char*>("/.Xauthority");
        int si = 0;
        while (_byte_val(*(suf + si)) != 0) {
            *(buf + hi + si) = *(suf + si);
            si = si + 1;
        }
        path = cast<string>(buf);
    }

    int fd = sys_open(path, 0, 0);
    if (fd < 0) { return 0; }

    char* abuf = alloc<char>(1024);
    _zero(abuf, 1024);
    int n = sys_read(fd, abuf, 1024);
    sys_close(fd);
    if (n < 16) {
        free(abuf);
        return 0;
    }

    int pos = 0;
    while (pos + 10 < n) {
        pos = pos + 2;
        int alen = _byte_val(*(abuf + pos)) * 256 + _byte_val(*(abuf + pos + 1));
        pos = pos + 2 + alen;
        if (pos + 4 >= n) { break; }
        int nlen = _byte_val(*(abuf + pos)) * 256 + _byte_val(*(abuf + pos + 1));
        pos = pos + 2 + nlen;
        if (pos + 4 >= n) { break; }
        int namelen = _byte_val(*(abuf + pos)) * 256 + _byte_val(*(abuf + pos + 1));
        pos = pos + 2;
        if (pos + namelen + 2 > n) { break; }
        char* nameptr = abuf + pos;
        pos = pos + namelen;
        int datalen = _byte_val(*(abuf + pos)) * 256 + _byte_val(*(abuf + pos + 1));
        pos = pos + 2;
        if (pos + datalen > n) { break; }
        char* dataptr = abuf + pos;

        G_X11_AUTH_NAME_LEN = namelen;
        G_X11_AUTH_DATA_LEN = datalen;
        G_X11_AUTH_NAME = alloc<char>(namelen + 4);
        _zero(G_X11_AUTH_NAME, namelen + 4);
        _memcpy(G_X11_AUTH_NAME, nameptr, namelen);
        G_X11_AUTH_DATA = alloc<char>(datalen + 4);
        _zero(G_X11_AUTH_DATA, datalen + 4);
        _memcpy(G_X11_AUTH_DATA, dataptr, datalen);

        free(abuf);
        return 1;
    }
    free(abuf);
    return 0;
}

fn _x11_send(char* buf, int len) -> int {
    int sent = 0;
    while (sent < len) {
        int n = sys_send(G_X11_FD, buf + sent, len - sent, 0);
        if (n <= 0) { return 0 - 1; }
        sent = sent + n;
    }
    return 0;
}

fn _x11_recv(char* buf, int len) -> int {
    int got = 0;
    while (got < len) {
        int n = sys_recv(G_X11_FD, buf + got, len - got, 0);
        if (n <= 0) { return 0 - 1; }
        got = got + n;
    }
    return got;
}

fn _x11_connect() -> int {
    int fd = sys_socket(AF_UNIX, X11_SOCK_STREAM, 0);
    if (fd < 0) { return 0 - 1; }

    int disp_num = 0;
    string disp = _real_get_env("DISPLAY");
    if (_str_len(disp) > 0) {
        char* dp = cast<char*>(disp);
        int di = 0;
        while (_byte_val(*(dp + di)) != 0) {
            if (*(dp + di) == 58) { // ':'
                di = di + 1;
                disp_num = 0;
                // دعم أرقام شاشات متعددة المنازل مثل :0, :1, :10, :100
                while (_byte_val(*(dp + di)) >= 48 && _byte_val(*(dp + di)) <= 57) {
                    disp_num = disp_num * 10 + (_byte_val(*(dp + di)) - 48);
                    di = di + 1;
                }
                break;
            }
            di = di + 1;
        }
    }

    char* addr = alloc<char>(110);
    _zero(addr, 110);
    _wr16(addr, 0, AF_UNIX);
    char* basepath = cast<char*>("/tmp/.X11-unix/X");
    int bi = 0;
    while (_byte_val(*(basepath + bi)) != 0) {
        *(addr + 2 + bi) = *(basepath + bi);
        bi = bi + 1;
    }
    // كتابة رقم الشاشة بالكامل في مسار Unix socket
    if (disp_num == 0) {
        *(addr + 2 + bi) = 48;
        bi = bi + 1;
    } else {
        char* dbuf = alloc<char>(16);
        _zero(dbuf, 16);
        int temp = disp_num;
        int dpos = 14;
        while (temp > 0) {
            *(dbuf + dpos) = 48 + (temp - (temp / 10) * 10);
            dpos = dpos - 1;
            temp = temp / 10;
        }
        int si = dpos + 1;
        while (si <= 14) {
            *(addr + 2 + bi) = *(dbuf + si);
            bi = bi + 1;
            si = si + 1;
        }
        free(dbuf);
    }
    *(addr + 2 + bi) = 0;

    int r = sys_connect(fd, addr, 110);
    free(addr);
    if (r < 0) {
        sys_close(fd);
        return 0 - 2;
    }

    G_X11_FD = fd;

    int has_auth = _x11_read_auth();
    int name_pad = _pad4(G_X11_AUTH_NAME_LEN);
    int data_pad = _pad4(G_X11_AUTH_DATA_LEN);
    int setup_len = 12;
    if (has_auth == 1) {
        setup_len = 12 + name_pad + data_pad;
    }

    char* setup = alloc<char>(setup_len);
    _zero(setup, setup_len);
    *(setup + 0) = 108;
    _wr16(setup, 2, 11);
    _wr16(setup, 4, 0);
    if (has_auth == 1) {
        _wr16(setup, 6, G_X11_AUTH_NAME_LEN);
        _wr16(setup, 8, G_X11_AUTH_DATA_LEN);
        _memcpy(setup + 12, G_X11_AUTH_NAME, G_X11_AUTH_NAME_LEN);
        _memcpy(setup + 12 + name_pad, G_X11_AUTH_DATA, G_X11_AUTH_DATA_LEN);
    }

    int sent = sys_send(fd, setup, setup_len, 0);
    free(setup);
    if (sent < setup_len) {
        sys_close(fd);
        return 0 - 3;
    }

    char* hdr = alloc<char>(8);
    _zero(hdr, 8);
    r = _x11_recv(hdr, 8);
    if (r < 8) {
        free(hdr);
        sys_close(fd);
        return 0 - 4;
    }
    int status = _byte_val(*(hdr + 0));
    if (status != 1) {
        free(hdr);
        sys_close(fd);
        return 0 - 5;
    }

    int add_len = _rd16(hdr, 6) * 4;
    free(hdr);

    char* info = alloc<char>(add_len + 16);
    _zero(info, add_len + 16);
    r = _x11_recv(info, add_len);
    if (r < add_len) {
        free(info);
        sys_close(fd);
        return 0 - 6;
    }

    G_X11_RID_BASE = _fb_u32(info, 4);
    int vendor_len = _rd16(info, 16);
    int num_formats = _byte_val(*(info + 21));
    int off = 32 + _pad4(vendor_len) + num_formats * 8;
    G_X11_ROOT = _fb_u32(info, off);
    G_X11_ROOT_VISUAL = _fb_u32(info, off + 32);
    G_X11_ROOT_DEPTH = _byte_val(*(info + off + 38));
    G_X11_SCREEN_W = _rd16(info, off + 20);
    G_X11_SCREEN_H = _rd16(info, off + 22);

    free(info);
    G_X11_RID_NEXT = 1;
    G_X11_CLOSE_REQ = 0;
    return 0;
}

fn _x11_intern_atom(string name, int only_if_exists) -> int {
    int name_len = _str_len(name);
    int req_len = 8 + _pad4(name_len);
    char* req = G_REQ_SCRATCH;
    int use_heap = 0;
    if (req == 0 || req_len > 480) {
        req = alloc<char>(req_len);
        use_heap = 1;
    }
    _zero(req, req_len);
    *(req + 0) = X11_OP_INTERN_ATOM;
    *(req + 1) = only_if_exists;
    _wr16(req, 2, req_len / 4);
    _wr16(req, 4, name_len);
    char* np = cast<char*>(name);
    int i = 0;
    while (i < name_len) {
        *(req + 8 + i) = *(np + i);
        i = i + 1;
    }
    _x11_send(req, req_len);
    if (use_heap == 1) { free(req); }

    char* reply = G_REQ_SCRATCH;
    if (reply == 0) {
        reply = alloc<char>(32);
        use_heap = 1;
    } else {
        use_heap = 0;
    }
    _zero(reply, 32);
    _x11_recv(reply, 32);
    int atom = _fb_u32(reply, 8);
    if (use_heap == 1) { free(reply); }
    return atom;
}

fn _x11_get_workarea() -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0) { return; }
    if (G_X11_ATOM_NET_WORKAREA == 0) {
        G_X11_ATOM_NET_WORKAREA = _x11_intern_atom("_NET_WORKAREA", 1);
    }
    if (G_X11_ATOM_NET_WORKAREA == 0) { return; }

    char* req = alloc<char>(24);
    _zero(req, 24);
    *(req + 0) = 20; // GetProperty
    *(req + 1) = 0;
    _wr16(req, 2, 6);
    _wr32(req, 4, G_X11_ROOT);
    _wr32(req, 8, G_X11_ATOM_NET_WORKAREA);
    _wr32(req, 12, 0);
    _wr32(req, 16, 0);
    _wr32(req, 20, 4);
    _x11_send(req, 24);
    free(req);

    char* reply = alloc<char>(48);
    _zero(reply, 48);
    if (_x11_recv(reply, 32) < 32) { free(reply); return; }
    int n = _fb_u32(reply, 16);
    if (n >= 4) {
        if (_x11_recv(reply + 32, 16) < 16) { free(reply); return; }
        G_X11_WORK_X = _fb_u32(reply, 32);
        G_X11_WORK_Y = _fb_u32(reply, 36);
        G_X11_WORK_W = _fb_u32(reply, 40);
        G_X11_WORK_H = _fb_u32(reply, 44);
    }
    free(reply);

    if (G_X11_WORK_W <= 0) {
        G_X11_WORK_X = 0;
        G_X11_WORK_Y = 0;
        G_X11_WORK_W = G_X11_SCREEN_W;
        G_X11_WORK_H = G_X11_SCREEN_H;
        if (G_X11_WORK_H > 40) { G_X11_WORK_H = G_X11_WORK_H - 40; }
    }
}

fn _x11_create_window(int x, int y, int w, int h) -> int {
    int wid = G_X11_RID_BASE + G_X11_RID_NEXT;
    G_X11_RID_NEXT = G_X11_RID_NEXT + 1;

    int req_len = 44;
    char* req = alloc<char>(req_len);
    _zero(req, req_len);
    *(req + 0) = X11_OP_CREATE_WINDOW;
    *(req + 1) = G_X11_ROOT_DEPTH;
    _wr16(req, 2, 11);
    _wr32(req, 4, wid);
    _wr32(req, 8, G_X11_ROOT);
    _wr16(req, 12, x);
    _wr16(req, 14, y);
    _wr16(req, 16, w);
    _wr16(req, 18, h);
    _wr16(req, 20, 1);
    _wr16(req, 22, 1);
    _wr32(req, 24, G_X11_ROOT_VISUAL);
    _wr32(req, 28, 2 + 8 + 2048);
    _wr32(req, 32, 0x141824);
    _wr32(req, 36, 0x36425a);
    _wr32(req, 40, X11_MASK_KEY + X11_MASK_BUTTON + X11_MASK_MOTION + X11_MASK_EXPOSE + X11_MASK_STRUCT);

    _x11_send(req, req_len);
    free(req);
    return wid;
}

fn _x11_set_title(int wid, string title) -> void {
    int tlen = _str_len(title);
    int req_len = 24 + _pad4(tlen);
    char* req = alloc<char>(req_len);
    _zero(req, req_len);
    *(req + 0) = X11_OP_CHANGE_PROP;
    *(req + 1) = 0;
    _wr16(req, 2, req_len / 4);
    _wr32(req, 4, wid);
    _wr32(req, 8, 39);
    _wr32(req, 12, 31);
    *(req + 16) = 8;
    _wr32(req, 20, tlen);
    char* tp = cast<char*>(title);
    int i = 0;
    while (i < tlen) {
        *(req + 24 + i) = *(tp + i);
        i = i + 1;
    }
    _x11_send(req, req_len);
    free(req);
}

fn _x11_setup_wm_delete(int wid) -> void {
    G_X11_ATOM_WM_PROTO = _x11_intern_atom("WM_PROTOCOLS", 0);
    G_X11_ATOM_WM_DEL = _x11_intern_atom("WM_DELETE_WINDOW", 0);

    int req_len = 28;
    char* req = alloc<char>(req_len);
    _zero(req, req_len);
    *(req + 0) = X11_OP_CHANGE_PROP;
    *(req + 1) = 0;
    _wr16(req, 2, req_len / 4);
    _wr32(req, 4, wid);
    _wr32(req, 8, G_X11_ATOM_WM_PROTO);
    _wr32(req, 12, 4);
    *(req + 16) = 32;
    _wr32(req, 20, 1);
    _wr32(req, 24, G_X11_ATOM_WM_DEL);
    _x11_send(req, req_len);
    free(req);
}

// Ask the window manager to show or hide the OS title bar / border.
// on = 1 keeps normal OS decorations, on = 0 makes the window borderless.
fn _x11_set_decorations(int wid, int on) -> void {
    int atom = _x11_intern_atom("_MOTIF_WM_HINTS", 0);
    int deco = 1;
    if (on == 0) { deco = 0; }
    int req_len = 44;
    char* req = alloc<char>(req_len);
    _zero(req, req_len);
    *(req + 0) = X11_OP_CHANGE_PROP;
    *(req + 1) = 0;
    _wr16(req, 2, req_len / 4);
    _wr32(req, 4, wid);
    _wr32(req, 8, atom);
    _wr32(req, 12, atom);
    *(req + 16) = 32;
    _wr32(req, 20, 5);
    _wr32(req, 24, 3);       // MWM_HINTS_DECORATIONS | MWM_HINTS_FUNCTIONS
    _wr32(req, 28, 1);       // MWM_FUNC_ALL: keep move/resize via WM + our own edges
    _wr32(req, 32, deco);    // decorations
    _wr32(req, 36, 0);       // input mode
    _wr32(req, 40, 0);       // status
    _x11_send(req, req_len);
    free(req);
}

fn _x11_client_message(int dest, int mask, int event_win, int msg_type, int d0, int d1, int d2, int d3, int d4) -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0) { return; }
    int req_len = 44;
    char* req = G_REQ_SCRATCH;
    int use_heap = 0;
    if (req == 0) {
        req = alloc<char>(req_len);
        use_heap = 1;
    }
    _zero(req, req_len);
    *(req + 0) = 25;        // SendEvent
    *(req + 1) = 0;         // propagate = False
    _wr16(req, 2, req_len / 4);
    _wr32(req, 4, dest);
    _wr32(req, 8, mask);
    *(req + 12) = 33;       // ClientMessage
    *(req + 13) = 32;       // format = 32
    _wr16(req, 14, 0);
    _wr32(req, 16, event_win);
    _wr32(req, 20, msg_type);
    _wr32(req, 24, d0);
    _wr32(req, 28, d1);
    _wr32(req, 32, d2);
    _wr32(req, 36, d3);
    _wr32(req, 40, d4);
    _x11_send(req, req_len);
    if (use_heap == 1) { free(req); }
}

fn _x11_configure_window(int wid, int mask, int x, int y, int w, int h) -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0) { return; }
    int req_len = 28;
    char* req = alloc<char>(req_len);
    _zero(req, req_len);
    *(req + 0) = 12;
    *(req + 1) = 0;
    _wr16(req, 2, req_len / 4);
    _wr32(req, 4, wid);
    _wr16(req, 8, mask);
    _wr16(req, 10, 0);
    _wr32(req, 12, x);
    _wr32(req, 16, y);
    _wr32(req, 20, w);
    _wr32(req, 24, h);
    _x11_send(req, req_len);
    free(req);
    if (mask & 1) { G_X11_WIN_X = x; }
    if (mask & 2) { G_X11_WIN_Y = y; }
}

fn _x11_grab_pointer(int wid) -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0) { return; }
    int req_len = 24;
    char* req = alloc<char>(req_len);
    _zero(req, req_len);
    *(req + 0) = 26;        // GrabPointer
    *(req + 1) = 0;         // owner_events = False
    _wr16(req, 2, req_len / 4);
    _wr32(req, 4, wid);
    _wr16(req, 8, X11_MASK_BUTTON + X11_MASK_MOTION);
    *(req + 10) = 1;        // pointer_mode = Asynchronous
    *(req + 11) = 1;        // keyboard_mode = Asynchronous
    _wr32(req, 12, 0);
    _wr32(req, 16, 0);
    _wr32(req, 20, 0);
    _x11_send(req, req_len);
    free(req);
    char* reply = alloc<char>(32);
    _zero(reply, 32);
    _x11_recv(reply, 32);
    free(reply);
}

fn _x11_ungrab_pointer() -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0) { return; }
    char* req = alloc<char>(8);
    _zero(req, 8);
    *(req + 0) = 28;
    _wr16(req, 2, 2);
    _wr32(req, 4, 0);
    _x11_send(req, 8);
    free(req);
}

fn _x11_resize_window(int wid, int x, int y, int w, int h) -> void {
    _x11_configure_window(wid, 1 + 2 + 4 + 8, x, y, w, h);
}

fn _x11_iconify(int wid) -> void {
    if (G_X11_ATOM_WM_CHANGE_STATE == 0) {
        G_X11_ATOM_WM_CHANGE_STATE = _x11_intern_atom("WM_CHANGE_STATE", 0);
    }
    _x11_client_message(G_X11_ROOT, 0x180000, wid, G_X11_ATOM_WM_CHANGE_STATE, 3, 0, 0, 0, 0);
}

fn _x11_set_root_background(int color) -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0) { return; }
    char* req = alloc<char>(16);
    _zero(req, 16);
    *(req + 0) = 2; // ChangeWindowAttributes
    _wr16(req, 2, 4);
    _wr32(req, 4, G_X11_ROOT);
    _wr32(req, 8, 2); // CWBackPixel
    _wr32(req, 12, color);
    _x11_send(req, 16);
    free(req);
}

fn _x11_toggle_maximize(int wid, int on) -> void {
    if (G_X11_ATOM_NET_STATE == 0) {
        G_X11_ATOM_NET_STATE = _x11_intern_atom("_NET_WM_STATE", 0);
    }
    if (G_X11_ATOM_NET_MAX_VERT == 0) {
        G_X11_ATOM_NET_MAX_VERT = _x11_intern_atom("_NET_WM_STATE_MAXIMIZED_VERT", 0);
    }
    if (G_X11_ATOM_NET_MAX_HORZ == 0) {
        G_X11_ATOM_NET_MAX_HORZ = _x11_intern_atom("_NET_WM_STATE_MAXIMIZED_HORZ", 0);
    }
    _x11_client_message(G_X11_ROOT, 0x180000, wid, G_X11_ATOM_NET_STATE, on, G_X11_ATOM_NET_MAX_VERT, G_X11_ATOM_NET_MAX_HORZ, 0, 0);
}

fn _x11_move_window(int wid, int x, int y) -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0) { return; }
    int req_len = 20;
    char* req = alloc<char>(req_len);
    _zero(req, req_len);
    *(req + 0) = 12; // X11_OP_CONFIGURE_WINDOW
    *(req + 1) = 0;
    _wr16(req, 2, 5); // 20 / 4 = 5 words
    _wr32(req, 4, wid);
    _wr16(req, 8, 3); // mask: 1 (X) | 2 (Y) = 3
    _wr16(req, 10, 0);
    _wr32(req, 12, x);
    _wr32(req, 16, y);
    _x11_send(req, req_len);
    free(req);
    G_X11_WIN_X = x;
    G_X11_WIN_Y = y;
}

fn _x11_create_gc(int drawable) -> int {
    int gc = G_X11_RID_BASE + G_X11_RID_NEXT;
    G_X11_RID_NEXT = G_X11_RID_NEXT + 1;

    char* req = alloc<char>(16);
    _zero(req, 16);
    *(req + 0) = X11_OP_CREATE_GC;
    _wr16(req, 2, 4);
    _wr32(req, 4, gc);
    _wr32(req, 8, drawable);
    _wr32(req, 12, 0);
    _x11_send(req, 16);
    free(req);
    return gc;
}

fn _x11_query_shape() -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD <= 0 || G_SHAPE_EXT != 0) { return; }
    char* req = alloc<char>(16);
    _zero(req, 16);
    *(req + 0) = 98;
    _wr16(req, 2, 4);
    _wr16(req, 4, 5);
    *(req + 8) = 83;
    *(req + 9) = 72;
    *(req + 10) = 65;
    *(req + 11) = 80;
    *(req + 12) = 69;
    _x11_send(req, 16);
    free(req);

    char* reply = alloc<char>(32);
    _zero(reply, 32);
    _x11_recv(reply, 32);
    if (_byte_val(*(reply + 8)) != 0) {
        G_SHAPE_EXT = _byte_val(*(reply + 9));
    }
    free(reply);
}

fn _x11_clear_shape() -> void {
    if (G_SHAPE_EXT == 0) { return; }
    char* req = alloc<char>(20);
    _zero(req, 20);
    *(req + 0) = G_SHAPE_EXT;
    *(req + 1) = 2;
    _wr16(req, 2, 5);
    *(req + 4) = 0;
    *(req + 5) = 0;
    _wr32(req, 8, G_X11_WID);
    _wr16(req, 12, 0);
    _wr16(req, 14, 0);
    _wr32(req, 16, 0);
    _x11_send(req, 20);
    free(req);
}

// تحسين الأداء: مسح قناع التشكيل RLE بمرور واحد O(w*h) بدلاً من مرتين،
// مع التخطي السريع للبايتات الفارغة واكتشاف حدود المستطيلات مباشرة وتجميعها في حزم (Batching).
fn _x11_apply_shape_mask() -> void {
    if (SF_TRANSPARENT == 0 || G_SF_MAXIMIZED == 1) {
        _x11_clear_shape();
        return;
    }
    if (G_SHAPE_EXT == 0 || SF_MASK == 0 || SF_MASK_WID != G_X11_WID) { return; }
    int w = G_X11_WIN_W;
    int h = G_X11_WIN_H;
    int stride = SF_MASK_STRIDE;
    if (w <= 0 || h <= 0 || stride <= 0) { return; }

    int cap_rects = h * 4 + 1024;
    char* rects = alloc<char>(cap_rects * 8);
    int ri = 0;

    int py = 0;
    while (py < h) {
        int px = 0;
        int row_off = py * stride;
        while (px < w) {
            int off = row_off + px / 8;
            int bit = 7 - (px - (px / 8) * 8);
            int val = _byte_val(*(SF_MASK + off));

            // تخطي سريع للبايتات الصفرية بالكامل عند حدود البايت
            if (val == 0 && bit == 7 && px + 8 <= w) {
                px = px + 8;
                continue;
            }

            if ((val & (1 << bit)) == 0) {
                px = px + 1;
                continue;
            }

            // بداية انتقال البكسلات النشطة (0 -> 1)
            int start = px;
            px = px + 1;
            while (px < w) {
                off = row_off + px / 8;
                bit = 7 - (px - (px / 8) * 8);
                val = _byte_val(*(SF_MASK + off));
                if (val == 255 && bit == 7 && px + 8 <= w) {
                    px = px + 8;
                    continue;
                }
                if ((val & (1 << bit)) == 0) { break; }
                px = px + 1;
            }

            // تخزين المستطيل مباشرة في مصفوفة rects مع زيادة السعة ديناميكياً إن لزم
            if (ri >= cap_rects) {
                int new_cap = cap_rects * 2;
                char* new_rects = alloc<char>(new_cap * 8);
                _memcpy(new_rects, rects, ri * 8);
                free(rects);
                rects = new_rects;
                cap_rects = new_cap;
            }

            int ro = ri * 8;
            _wr16(rects, ro + 0, start);
            _wr16(rects, ro + 2, py);
            _wr16(rects, ro + 4, px - start);
            _wr16(rects, ro + 6, 1);
            ri = ri + 1;
        }
        py = py + 1;
    }

    if (ri == 0) {
        free(rects);
        _x11_clear_shape();
        return;
    }

    int nruns = ri;
    int idx = 0;
    int op = 0; // ShapeSet = 0, ShapeUnion = 1
    while (idx < nruns) {
        int n = nruns - idx;
        if (n > 4000) { n = 4000; }
        int len = 16 + n * 8;
        char* req = alloc<char>(len);
        _zero(req, len);
        *(req + 0) = G_SHAPE_EXT;
        *(req + 1) = 1; // ShapeRectangles
        _wr16(req, 2, len / 4);
        *(req + 4) = op;
        *(req + 5) = 0;
        *(req + 6) = 0;
        *(req + 7) = 0;
        _wr32(req, 8, G_X11_WID);
        _wr16(req, 12, 0); // x-offset
        _wr16(req, 14, 0); // y-offset
        _memcpy(req + 16, rects + idx * 8, n * 8);
        _x11_send(req, len);
        free(req);
        op = 1;
        idx = idx + n;
    }
    free(rects);
}

fn _x11_map_window(int wid) -> void {
    char* req = alloc<char>(8);
    _zero(req, 8);
    *(req + 0) = X11_OP_MAP_WINDOW;
    _wr16(req, 2, 2);
    _wr32(req, 4, wid);
    _x11_send(req, 8);
    free(req);
}

fn _x11_put_image() -> void {
    if (G_X11_ACTIVE == 0 || G_DRAW <= 0) { return; }
    int w = G_X11_WIN_W;
    int h = G_X11_WIN_H;

    if (G_X11_REQ_BUF == 0) {
        G_X11_REQ_BUF = alloc<char>(262144);
    }

    int max_rows = 60000 / w;
    if (max_rows < 1) { max_rows = 1; }
    if (max_rows > h) { max_rows = h; }

    int row = 0;
    while (row < h) {
        int chunk = max_rows;
        if (row + chunk > h) { chunk = h - row; }
        int dbytes = w * chunk * 4;
        int preq_len = _pad4(24 + dbytes);

        char* req = G_X11_REQ_BUF;
        *(req + 0) = X11_OP_PUT_IMAGE;
        *(req + 1) = X11_IMAGE_Zpixmap;
        _wr16(req, 2, preq_len / 4);
        _wr32(req, 4, G_X11_WID);
        _wr32(req, 8, G_X11_GC);
        _wr16(req, 12, w);
        _wr16(req, 14, chunk);
        _wr16(req, 16, 0);
        _wr16(req, 18, row);
        *(req + 20) = 0;
        *(req + 21) = G_X11_ROOT_DEPTH;
        _wr16(req, 22, 0);

        char* src = cast<char*>(G_DRAW) + row * w * 4;
        _memcpy(req + 24, src, dbytes);
        _x11_send(req, preq_len);
        row = row + chunk;
    }
    _x11_apply_shape_mask();
}

// Forward declarations

// ─── Dynamic Fullscreen / Window Resize Handler ─────────
// Resizes backbuffer capacity and updates G_XRES / G_YRES smoothly without distortion.
// Heavy desktop redraw is skipped for non-desktop apps (e.g. vision_color) to avoid flicker/lag.
fn _x11_handle_resize(int new_w, int new_h) -> void {
    if (new_w <= 0 || new_h <= 0) { return; }
    int req_bytes = new_w * new_h * 4;

    // Check if we need to expand backing buffer
    if (req_bytes > G_FB_CAPACITY) {
        if (G_BACK > 0) {
            sys_munmap(G_BACK, G_FB_CAPACITY);
        }
        // Allocate with generous 4MB headroom to avoid constant re-mmap during dragging
        G_FB_CAPACITY = req_bytes + 4194304;
        G_BACK = sys_mmap(0, G_FB_CAPACITY, PROT_RW, MAP_PRIVATE + MAP_ANONYMOUS, 0 - 1, 0);
        G_DRAW = G_BACK;
        G_FB_ADDR = G_BACK;
    }

    G_X11_WIN_W = new_w;
    G_X11_WIN_H = new_h;
    G_XRES = new_w;
    G_YRES = new_h;
    G_FB_WIDTH = new_w;
    G_FB_HEIGHT = new_h;
    G_FB_SIZE = req_bytes;

    // Only desktop/app-mode GUIs should trigger dsk layout redraw during resize.
    if (DSK_READY == 1) {
        dsk_on_resize();
        _x11_put_image();
    }
}

fn _x11_process_events() -> void {
    if (G_X11_ACTIVE == 0 || G_X11_FD < 0) { return; }

    // استخدام G_PFD_SCRATCH الثابت بدلاً من التخصيص المتكرر لمنع تسريب الذاكرة
    char* pfd = G_PFD_SCRATCH;
    int use_heap_pfd = 0;
    if (pfd == 0) {
        pfd = alloc<char>(8);
        use_heap_pfd = 1;
    }
    _zero(pfd, 8);
    _wr32(pfd, 0, G_X11_FD);
    _wr16(pfd, 4, 1);
    int pr = sys_poll(pfd, 1, 0);
    if (pr <= 0) {
        if (use_heap_pfd == 1) { free(pfd); }
        return;
    }
    if (use_heap_pfd == 1) { free(pfd); }

    if (G_EV_SCRATCH == 0) {
        G_EV_SCRATCH = alloc<char>(32);
    }
    G_X11_EVBUF = G_EV_SCRATCH;

    int max_ev = 64;
    int ei = 0;
    while (ei < max_ev) {
        char* pfd2 = G_PFD_SCRATCH;
        int use_heap_pfd2 = 0;
        if (pfd2 == 0) {
            pfd2 = alloc<char>(8);
            use_heap_pfd2 = 1;
        }
        _zero(pfd2, 8);
        _wr32(pfd2, 0, G_X11_FD);
        _wr16(pfd2, 4, 1);
        int pr2 = sys_poll(pfd2, 1, 0);
        if (use_heap_pfd2 == 1) { free(pfd2); }
        if (pr2 <= 0) { return; }

        _zero(G_X11_EVBUF, 32);
        // Use MSG_DONTWAIT (64) to avoid blocking the desktop loop when poll
        // reports stale/readiness or partial event data is unavailable.
        int n = sys_recv(G_X11_FD, G_X11_EVBUF, 32, 64);
        if (n < 32) { return; }

        int code = _byte_val(*(G_X11_EVBUF + 0));
        code = code - (code / 128) * 128;
        if (code == X11_EV_EXPOSE) {
            // Expose w/h are the exposed region, not window size; just repaint.
            _x11_put_image();
        }
        else if (code == X11_EV_CONFIGURE) {
            int cur_x = _rd16(G_X11_EVBUF, 16);
            int cur_y = _rd16(G_X11_EVBUF, 18);
            if (cur_x > 0 || cur_y > 0) {
                G_X11_WIN_X = cur_x;
                G_X11_WIN_Y = cur_y;
            }
            int new_w = _rd16(G_X11_EVBUF, 20);
            int new_h = _rd16(G_X11_EVBUF, 22);
            if (new_w > 0 && new_h > 0 && (new_w != G_XRES || new_h != G_YRES)) {
                _x11_handle_resize(new_w, new_h);
            }
        }
        else if (code == X11_EV_BUTTON_PRESS) {
            int root_bx = _rd16(G_X11_EVBUF, 20);
            int root_by = _rd16(G_X11_EVBUF, 22);
            G_MOUSE_ROOT_X = root_bx;
            G_MOUSE_ROOT_Y = root_by;
            int bx = _rd16(G_X11_EVBUF, 24);
            int by = _rd16(G_X11_EVBUF, 26);
            int btn = _byte_val(*(G_X11_EVBUF + 1));
            G_MOUSE_X = bx;
            G_MOUSE_Y = by;
            if (btn == 1) {
                G_MOUSE_BTN = 1;
                if (G_MOUSE_PREV_BTN == 0) {
                    G_MOUSE_CLICK = 1;
                }
                G_MOUSE_PREV_BTN = 1;
            }
            else if (btn == 3) {
                G_MOUSE_RIGHT = 1;
                G_MOUSE_RIGHT_CLICK = 1;
            }
            else if (btn == 4) { G_MOUSE_WHEEL = G_MOUSE_WHEEL - 1; }
            else if (btn == 5) { G_MOUSE_WHEEL = G_MOUSE_WHEEL + 1; }
        }
        else if (code == X11_EV_BUTTON_RELEASE) {
            int bx = _rd16(G_X11_EVBUF, 24);
            int by = _rd16(G_X11_EVBUF, 26);
            int btn = _byte_val(*(G_X11_EVBUF + 1));
            G_MOUSE_X = bx;
            G_MOUSE_Y = by;
            if (btn == 1) {
                G_MOUSE_BTN = 0;
                G_MOUSE_PREV_BTN = 0;
            }
            else if (btn == 3) { G_MOUSE_RIGHT = 0; }
        }
        else if (code == X11_EV_MOTION_NOTIFY) {
            int root_mx = _rd16(G_X11_EVBUF, 20);
            int root_my = _rd16(G_X11_EVBUF, 22);
            G_MOUSE_ROOT_X = root_mx;
            G_MOUSE_ROOT_Y = root_my;
            int mx = _rd16(G_X11_EVBUF, 24);
            int my = _rd16(G_X11_EVBUF, 26);
            G_MOUSE_X = mx;
            G_MOUSE_Y = my;
        }
        else if (code == X11_EV_KEY_PRESS) {
            int keycode = _byte_val(*(G_X11_EVBUF + 1));
            if (keycode == 50 || keycode == 62) { G_KB_SHIFT = 1; }
            else if (keycode == 37 || keycode == 105) { G_KB_CTRL = 1; }
            else if (keycode == 66) {
                // منع التبديل المتكرر العشوائي بسبب auto-repeat
                if (G_KB_CAPS_HELD == 0) {
                    G_KB_CAPS = 1 - G_KB_CAPS;
                    G_KB_CAPS_HELD = 1;
                }
            }
            else {
                int k = _x11_key_ascii(keycode);
                if (k >= 0 && G_KB_COUNT < 64 && G_KB_QUEUE > 0) {
                    char* q = cast<char*>(G_KB_QUEUE);
                    *(q + G_KB_HEAD) = k;
                    if (G_KB_MODQ > 0) {
                        char* mq = cast<char*>(G_KB_MODQ);
                        *(mq + G_KB_HEAD) = G_KB_CTRL + G_KB_SHIFT * 2;
                    }
                    G_KB_HEAD = G_KB_HEAD + 1;
                    if (G_KB_HEAD >= 64) { G_KB_HEAD = 0; }
                    G_KB_COUNT = G_KB_COUNT + 1;
                }
            }
        }
        else if (code == X11_EV_KEY_RELEASE) {
            int keycode = _byte_val(*(G_X11_EVBUF + 1));
            if (keycode == 50 || keycode == 62) { G_KB_SHIFT = 0; }
            else if (keycode == 37 || keycode == 105) { G_KB_CTRL = 0; }
            else if (keycode == 66) {
                G_KB_CAPS_HELD = 0;
            }
        }
        else if (code == X11_EV_CLIENT_MESSAGE) {
            int msg_type = _fb_u32(G_X11_EVBUF, 8);
            int data0 = _fb_u32(G_X11_EVBUF, 12);
            if (msg_type == G_X11_ATOM_WM_PROTO && data0 == G_X11_ATOM_WM_DEL) {
                G_X11_CLOSE_REQ = 1;
            }
        }
        ei = ei + 1;
    }
}

fn _x11_init(int w, int h, string title) -> int {
    int r = _x11_connect();
    if (r < 0) { return r; }

    G_X11_WIN_W = w;
    G_X11_WIN_H = h;
    G_XRES = w;
    G_YRES = h;
    G_BPP = 32;

    G_X11_WID = _x11_create_window(100, 100, w, h);
    _x11_set_title(G_X11_WID, title);
    _x11_setup_wm_delete(G_X11_WID);
    G_X11_GC = _x11_create_gc(G_X11_WID);
    if (G_X11_HIDE_DECOR == 1) { _x11_set_decorations(G_X11_WID, 0); }
    _x11_map_window(G_X11_WID);

    // Initial buffer capacity: 4K (3840x2160x4 = 33MB virtual memory)
    // Anonymous memory only commits physical RAM on demand!
    G_FB_CAPACITY = 3840 * 2160 * 4;
    G_FB_SIZE = w * h * 4;
    G_BACK = sys_mmap(0, G_FB_CAPACITY, PROT_RW, MAP_PRIVATE + MAP_ANONYMOUS, 0 - 1, 0);
    if (G_BACK == 0 - 1 || G_BACK == 0) {
        G_FB_CAPACITY = G_FB_SIZE;
        G_BACK = cast<int>(alloc<char>(G_FB_SIZE));
    }
    G_DRAW = G_BACK;
    G_FB_ADDR = G_BACK;
    G_FB_WIDTH = w;
    G_FB_HEIGHT = h;
    G_X11_ACTIVE = 1;

    G_KB_QUEUE = cast<int>(alloc<char>(64));
    G_KB_MODQ = cast<int>(alloc<char>(64));
    G_KB_HEAD = 0;
    G_KB_COUNT = 0;

    // تخصيص مخازن الذاكرة الدائمة (Scratch Buffers) مرة واحدة لمنع أي تسريب
    G_PFD_SCRATCH = alloc<char>(8);
    G_EV_SCRATCH = alloc<char>(32);
    G_REQ_SCRATCH = alloc<char>(512);
    G_X11_EVBUF = G_EV_SCRATCH;
    G_X11_REQ_BUF = alloc<char>(262144);

    G_MOUSE_X = w / 2;
    G_MOUSE_Y = h / 2;
    G_MOUSE_BTN = 0;
    G_MOUSE_PREV_BTN = 0;
    G_MOUSE_CLICK = 0;

    // استبدال sleep_ms(30) الثابت بحلقة polling سريعة تنتظر تجهيز النافذة
    int waited = 0;
    while (waited < 100) {
        _x11_process_events();
        if (G_X11_CLOSE_REQ == 0) {
            sleep_ms(5);
            waited = waited + 5;
        } else {
            break;
        }
    }
    return 0;
}

fn _x11_shutdown() -> void {
    if (G_X11_ACTIVE == 1 && G_X11_GC > 0) {
        char* req = alloc<char>(8);
        _zero(req, 8);
        *(req + 0) = X11_OP_FREE_GC;
        _wr16(req, 2, 2);
        _wr32(req, 4, G_X11_GC);
        _x11_send(req, 8);
        free(req);
    }
    if (G_X11_ACTIVE == 1 && G_X11_WID > 0) {
        char* req = alloc<char>(8);
        _zero(req, 8);
        *(req + 0) = X11_OP_DESTROY_WINDOW;
        _wr16(req, 2, 2);
        _wr32(req, 4, G_X11_WID);
        _x11_send(req, 8);
        free(req);
    }
    if (G_X11_FD > 0) {
        sys_close(G_X11_FD);
    }
    if (SF_MASK != 0) { free(SF_MASK); SF_MASK = 0; }
    SF_MASK_SIZE = 0; SF_MASK_STRIDE = 0; SF_MASK_WID = 0;
    if (RAIN_INIT == 1) {
        if (RAIN_COL_X != null) { free(RAIN_COL_X); RAIN_COL_X = null; }
        if (RAIN_COL_Y != null) { free(RAIN_COL_Y); RAIN_COL_Y = null; }
        if (RAIN_COL_SPD != null) { free(RAIN_COL_SPD); RAIN_COL_SPD = null; }
        RAIN_INIT = 0;
    }
    if (G_X11_AUTH_NAME != 0) { free(G_X11_AUTH_NAME); G_X11_AUTH_NAME = 0; }
    if (G_X11_AUTH_DATA != 0) { free(G_X11_AUTH_DATA); G_X11_AUTH_DATA = 0; }
    if (G_PFD_SCRATCH != 0) {
        free(G_PFD_SCRATCH);
        G_PFD_SCRATCH = 0;
    }
    if (G_EV_SCRATCH != 0) {
        free(G_EV_SCRATCH);
        G_EV_SCRATCH = 0;
        G_X11_EVBUF = 0;
    }
    if (G_REQ_SCRATCH != 0) {
        free(G_REQ_SCRATCH);
        G_REQ_SCRATCH = 0;
    }
    if (G_X11_REQ_BUF != 0) {
        free(G_X11_REQ_BUF);
        G_X11_REQ_BUF = 0;
    }
    if (G_BACK > 0) {
        sys_munmap(G_BACK, G_FB_CAPACITY);
        G_BACK = 0;
        G_DRAW = 0;
        G_FB_ADDR = 0;
    }
    G_X11_ACTIVE = 0;
    G_X11_FD = 0 - 1;
    G_X11_WID = 0;
    G_X11_GC = 0;
}

fn gui_close_requested() -> int {
    return G_X11_CLOSE_REQ;
}

fn gui_is_x11() -> int {
    return G_X11_ACTIVE;
}

fn gui_is_framebuffer() -> int {
    if (G_X11_ACTIVE == 1) { return 0; }
    if (G_FB_FD > 0 || G_DRM_ACTIVE == 1) { return 1; }
    return 0;
}

// Enable or disable the OS window decorations (title bar + border).
// Useful to avoid a double title bar when the app draws its own.
fn gui_set_decorated(int on) -> void {
    if (G_X11_ACTIVE == 1 && G_X11_WID > 0) {
        _x11_set_decorations(G_X11_WID, on);
    }
}

// ─── Direct DRM/KMS Hardware (card0) ─────────────────────
fn _drm_open() -> int {
    int fd = sys_open("/dev/dri/card0", O_RDWR, 0);
    if (fd >= 0) { return fd; }
    fd = sys_open("/dev/dri/card1", O_RDWR, 0);
    if (fd >= 0) { return fd; }
    return sys_open("/dev/dri/card2", O_RDWR, 0);
}

fn _drm_pick_connector(int fd, int nconn, char* conn_ids, char* modebuf) -> int {
    int c = 0;
    while (c < nconn) {
        int cid = _fb_u32(conn_ids, c * 4);
        char* cq = alloc<char>(80);
        _zero(cq, 80);
        _wr32(cq, 48, cid);
        sys_ioctl(fd, DRM_IOCTL_GETCONNECTOR, cast<int>(cq));
        int stat = _fb_u32(cq, 60);
        int nmodes = _fb_u32(cq, 32);
        int nencs = _fb_u32(cq, 40);
        if (stat == DRM_MODE_CONNECTED && nmodes > 0) {
            char* modes = alloc<char>(nmodes * 68 + 16);
            char* encs = alloc<char>(nencs * 4 + 16);
            _zero(modes, nmodes * 68 + 16);
            _zero(encs, nencs * 4 + 16);
            _wr64(cq, 8, cast<int>(modes));
            _wr64(cq, 0, cast<int>(encs));
            _wr32(cq, 32, nmodes);
            _wr32(cq, 40, nencs);
            int r = sys_ioctl(fd, DRM_IOCTL_GETCONNECTOR, cast<int>(cq));
            if (r >= 0) {
                int best = 0;
                int mi = 0;
                while (mi < nmodes) {
                    int mt = _fb_u32(modes, mi * 68 + 32);
                    int nonpf = mt / DRM_MODE_TYPE_PREFERRED;
                    if (nonpf - (nonpf / 2) * 2 == 1) {
                        best = mi;
                        mi = nmodes;
                    } else {
                        mi = mi + 1;
                    }
                }
                _memcpy(modebuf, modes + best * 68, 68);
                G_DRM_CONN_ID = cid;
                G_DRM_ENC_ID = _fb_u32(cq, 44);
                free(modes);
                free(encs);
                free(cq);
                return 1;
            }
            free(modes);
            free(encs);
        }
        free(cq);
        c = c + 1;
    }
    return 0;
}

fn _drm_init() -> int {
    int fd = _drm_open();
    if (fd < 0) { return 1; }

    char* res = alloc<char>(64);
    _zero(res, 64);
    int r = sys_ioctl(fd, DRM_IOCTL_GETRESOURCES, cast<int>(res));
    int nconn = _fb_u32(res, 40);
    int ncrts = _fb_u32(res, 36);
    if (r < 0 || nconn <= 0) {
        free(res);
        sys_close(fd);
        return 2;
    }
    char* conn_ids = alloc<char>(nconn * 4 + 16);
    char* crtc_ids = alloc<char>(ncrts * 4 + 16);
    _zero(conn_ids, nconn * 4 + 16);
    _zero(crtc_ids, ncrts * 4 + 16);
    _wr64(res, 16, cast<int>(conn_ids));
    if (ncrts > 0) {
        _wr64(res, 8, cast<int>(crtc_ids));
    }
    r = sys_ioctl(fd, DRM_IOCTL_GETRESOURCES, cast<int>(res));
    free(res);
    if (r < 0) {
        free(conn_ids);
        free(crtc_ids);
        sys_close(fd);
        return 3;
    }

    char* modebuf = alloc<char>(68);
    _zero(modebuf, 68);
    int ok = _drm_pick_connector(fd, nconn, conn_ids, modebuf);
    free(conn_ids);
    free(crtc_ids);
    if (ok == 0) {
        free(modebuf);
        sys_close(fd);
        return 4;
    }
    G_XRES = _rd16(modebuf, 4);
    G_YRES = _rd16(modebuf, 14);
    if (G_XRES <= 0 || G_YRES <= 0) {
        free(modebuf);
        sys_close(fd);
        return 5;
    }

    char* enc = alloc<char>(24);
    _zero(enc, 24);
    _wr32(enc, 0, G_DRM_ENC_ID);
    r = sys_ioctl(fd, DRM_IOCTL_GETENCODER, cast<int>(enc));
    int crtc_id = 0;
    if (r >= 0) { crtc_id = _fb_u32(enc, 8); }
    free(enc);
    if (crtc_id <= 0) {
        free(modebuf);
        sys_close(fd);
        return 6;
    }
    G_DRM_CRTC_ID = crtc_id;

    char* dum = alloc<char>(32);
    _zero(dum, 32);
    _wr32(dum, 0, G_YRES);
    _wr32(dum, 4, G_XRES);
    _wr32(dum, 8, 32);
    r = sys_ioctl(fd, DRM_IOCTL_CREATE_DUMB, cast<int>(dum));
    if (r < 0) {
        free(dum);
        free(modebuf);
        sys_close(fd);
        return 7;
    }
    int handle = _fb_u32(dum, 16);
    int pitch = _fb_u32(dum, 20);
    int dsize = _rd64(dum, 24);
    free(dum);
    if (dsize <= 0) {
        free(modebuf);
        sys_close(fd);
        return 8;
    }

    char* mp = alloc<char>(16);
    _zero(mp, 16);
    _wr32(mp, 0, handle);
    r = sys_ioctl(fd, DRM_IOCTL_MAP_DUMB, cast<int>(mp));
    if (r < 0) {
        free(mp);
        free(modebuf);
        sys_close(fd);
        return 9;
    }
    int boff = _rd64(mp, 8);
    free(mp);

    int faddr = sys_mmap(0, dsize, PROT_RW, MAP_SHARED, fd, boff);
    if (faddr == 0 - 1) {
        free(modebuf);
        sys_close(fd);
        return 10;
    }

    char* fbw = alloc<char>(32);
    _zero(fbw, 32);
    _wr32(fbw, 4, G_XRES);
    _wr32(fbw, 8, G_YRES);
    _wr32(fbw, 12, pitch);
    _wr32(fbw, 16, 32);
    _wr32(fbw, 20, 24);
    _wr32(fbw, 24, handle);
    r = sys_ioctl(fd, DRM_IOCTL_ADDFB, cast<int>(fbw));
    if (r < 0) {
        free(fbw);
        free(modebuf);
        sys_munmap(faddr, dsize);
        sys_close(fd);
        return 11;
    }
    int fbid = _fb_u32(fbw, 0);
    free(fbw);

    char* connref = alloc<char>(8);
    _zero(connref, 8);
    _wr32(connref, 0, G_DRM_CONN_ID);
    char* crtc = alloc<char>(104);
    _zero(crtc, 104);
    _wr64(crtc, 0, cast<int>(connref));
    _wr32(crtc, 8, 1);
    _wr32(crtc, 12, crtc_id);
    _wr32(crtc, 16, fbid);
    _wr32(crtc, 20, 0);
    _wr32(crtc, 24, 0);
    _wr32(crtc, 28, 0);
    _wr32(crtc, 32, 1);
    _memcpy(crtc + 36, modebuf, 68);
    r = sys_ioctl(fd, DRM_IOCTL_SETCRTC, cast<int>(crtc));
    free(crtc);
    free(connref);
    if (r < 0) {
        sys_munmap(faddr, dsize);
        sys_close(fd);
        return 12;
    }

    G_FB_FD = fd;
    G_FB_ADDR = faddr;
    G_FB_SIZE = dsize;
    G_BPP = 32;
    G_DRM_ACTIVE = 1;
    G_DRM_FB_ID = fbid;
    G_DRM_HANDLE = handle;
    G_DRM_PITCH = pitch;
    G_DRM_MODE = cast<int>(modebuf);

    G_BACK = sys_mmap(0, G_FB_SIZE, PROT_RW, MAP_PRIVATE + MAP_ANONYMOUS, 0 - 1, 0);
    if (G_BACK == 0 - 1 || G_BACK == 0) {
        G_BACK = 0;
        G_DRAW = G_FB_ADDR;
    } else {
        G_DRAW = G_BACK;
    }

    G_FB_WIDTH = G_XRES;
    G_FB_HEIGHT = G_YRES;
    return 0;
}

fn _fb_init() -> int {
    int drm_err = _drm_init();
    if (drm_err == 0) {
        G_MOUSE_FD = sys_open("/dev/input/mice", O_RDONLY + O_NONBLOCK, 0);
        G_MOUSE_X = G_XRES / 2;
        G_MOUSE_Y = G_YRES / 2;
        G_MBUF = cast<int>(alloc<char>(8));
        return 0;
    }

    G_FB_FD = sys_open("/dev/fb0", O_RDWR, 0);
    if (G_FB_FD < 0) {
        return 1;
    }

    char* info = alloc<char>(200);
    int r = sys_ioctl(G_FB_FD, FBIOGET_VSCREENINFO, cast<int>(info));
    if (r < 0) {
        free(info);
        sys_close(G_FB_FD);
        return 2;
    }

    G_XRES = _fb_u32(info, 0);
    G_YRES = _fb_u32(info, 4);
    G_BPP = _fb_u32(info, 24);
    free(info);

    if (G_BPP != 32) {
        sys_close(G_FB_FD);
        return 3;
    }

    G_FB_SIZE = G_XRES * G_YRES * 4;
    G_FB_ADDR = sys_mmap(0, G_FB_SIZE, PROT_RW, MAP_SHARED, G_FB_FD, 0);
    if (G_FB_ADDR == 0 - 1) {
        sys_close(G_FB_FD);
        return 4;
    }

    G_BACK = sys_mmap(0, G_FB_SIZE, PROT_RW, MAP_PRIVATE + MAP_ANONYMOUS, 0 - 1, 0);
    if (G_BACK == 0 - 1 || G_BACK == 0) {
        G_BACK = 0;
        G_DRAW = G_FB_ADDR;
    } else {
        G_DRAW = G_BACK;
    }

    G_FB_WIDTH = G_XRES;
    G_FB_HEIGHT = G_YRES;
    G_MOUSE_FD = sys_open("/dev/input/mice", O_RDONLY + O_NONBLOCK, 0);
    G_MOUSE_X = G_XRES / 2;
    G_MOUSE_Y = G_YRES / 2;
    G_MBUF = cast<int>(alloc<char>(8));
    return 0;
}

fn _load_font() -> void {
    G_FONT = "000000000000000000000000000000000000183c3c3c18181800181800000000006666662400000000000000000000000000006c6cfe6c6c6cfe6c6c0000000018187cc6c2c07c060686c67c1818000000000000c2c60c183060c686000000000000386c6c3876dccccccc76000000000030303020000000000000000000000000000c18303030303030180c00000000000030180c0c0c0c0c0c1830000000000000000000663cff3c66000000000000000000000018187e18180000000000000000000000000000001818183000000000000000000000fe0000000000000000000000000000000000001818000000000000000002060c183060c080000000000000386cc6c6d6d6c6c66c380000000000001838781818181818187e0000000000007cc6060c183060c0c6fe0000000000007cc606063c060606c67c0000000000000c1c3c6cccfe0c0c0c1e000000000000fec0c0c0fc060606c67c0000000000003860c0c0fcc6c6c6c67c000000000000fec606060c18303030300000000000007cc6c6c67cc6c6c6c67c0000000000007cc6c6c67e0606060c78000000000000000018180000001818000000000000000000181800000018183000000000000000060c18306030180c060000000000000000007e00007e000000000000000000006030180c060c1830600000000000007cc6c60c181818001818000000000000007cc6c6dedededcc07c00000000000010386cc6c6fec6c6c6c6000000000000fc6666667c66666666fc0000000000003c66c2c0c0c0c0c2663c000000000000f86c6666666666666cf8000000000000fe6662687868606266fe000000000000fe6662687868606060f00000000000003c66c2c0c0dec6c6663a000000000000c6c6c6c6fec6c6c6c6c60000000000003c18181818181818183c0000000000001e0c0c0c0c0ccccccc78000000000000e666666c78786c6666e6000000000000f06060606060606266fe000000000000c6eefefed6c6c6c6c6c6000000000000c6e6f6fedecec6c6c6c60000000000007cc6c6c6c6c6c6c6c67c000000000000fc6666667c60606060f00000000000007cc6c6c6c6c6c6d6de7c0c0e00000000fc6666667c6c666666e60000000000007cc6c660380c06c6c67c0000000000007e7e5a1818181818183c000000000000c6c6c6c6c6c6c6c6c67c000000000000c6c6c6c6c6c6c66c3810000000000000c6c6c6c6d6d6d6feee6c000000000000c6c66c7c38387c6cc6c6000000000000666666663c181818183c000000000000fec6860c183060c2c6fe0000000000003c30303030303030303c0000000000000080c0e070381c0e06020000000000003c0c0c0c0c0c0c0c0c3c0000000010386cc600000000000000000000000000000000000000000000000000ff0000303018000000000000000000000000000000000000780c7ccccccc76000000000000e06060786c666666667c0000000000000000007cc6c0c0c0c67c0000000000001c0c0c3c6ccccccccc760000000000000000007cc6fec0c0c67c000000000000386c6460f060606060f000000000000000000076cccccccccc7c0ccc78000000e060606c7666666666e60000000000001818003818181818183c0000000000000606000e06060606060666663c000000e06060666c78786c66e60000000000003818181818181818183c000000000000000000ecfed6d6d6d6c6000000000000000000dc6666666666660000000000000000007cc6c6c6c6c67c000000000000000000dc66666666667c6060f000000000000076cccccccccc7c0c0c1e000000000000dc7666606060f00000000000000000007cc660380cc67c000000000000103030fc30303030361c000000000000000000cccccccccccc7600000000000000000066666666663c18000000000000000000c6c6d6d6d6fe6c000000000000000000c66c3838386cc6000000000000000000c6c6c6c6c6c67e060cf8000000000000fecc183060c6fe0000000000000e18181870181818180e00000000000018181818181818181818000000000000701818180e181818187000000000000076dc000000000000000000000000";
}

// ─── Dual-Mode Public Init Functions ──────────────────────
fn gui_init_window(int width, int height, string title) -> int {
    _load_font();
    int r = _x11_init(width, height, title);
    if (r == 0) { return 0; }
    return _fb_init();
}

fn gui_init_framebuffer() -> int {
    _load_font();
    return _fb_init();
}

fn gui_init_card0() -> int {
    _load_font();
    return _fb_init();
}

fn gui_init() -> int {
    _load_font();
    string disp = _real_get_env("DISPLAY");
    if (_str_len(disp) > 0) {
        int r = _x11_init(800, 560, "Falcon App");
        if (r == 0) { return 0; }
    }
    return _fb_init();
}

fn gui_shutdown() -> void {
    if (G_X11_ACTIVE == 1) {
        _x11_shutdown();
    }
    if (G_BACK > 0 && G_X11_ACTIVE == 0) {
        sys_munmap(G_BACK, G_FB_SIZE);
        G_BACK = 0;
        G_DRAW = 0;
    }
    if (G_FB_ADDR > 0 && G_X11_ACTIVE == 0) {
        sys_munmap(G_FB_ADDR, G_FB_SIZE);
        G_FB_ADDR = 0;
    }
    if (G_DRM_ACTIVE == 1) {
        if (G_DRM_FB_ID > 0 && G_FB_FD > 0) {
            char* rm = alloc<char>(8);
            _zero(rm, 8);
            _wr32(rm, 0, G_DRM_FB_ID);
            sys_ioctl(G_FB_FD, DRM_IOCTL_RMFB, cast<int>(rm));
            free(rm);
            G_DRM_FB_ID = 0;
        }
        if (G_DRM_HANDLE > 0 && G_FB_FD > 0) {
            char* dd = alloc<char>(8);
            _zero(dd, 8);
            _wr32(dd, 0, G_DRM_HANDLE);
            sys_ioctl(G_FB_FD, DRM_IOCTL_DESTROY_DUMB, cast<int>(dd));
            free(dd);
            G_DRM_HANDLE = 0;
        }
        if (G_DRM_MODE > 0) {
            free(cast<char*>(G_DRM_MODE));
            G_DRM_MODE = 0;
        }
        G_DRM_ACTIVE = 0;
    }
    if (G_FB_FD > 0) {
        sys_close(G_FB_FD);
        G_FB_FD = 0;
    }
    if (G_MOUSE_FD >= 0) {
        sys_close(G_MOUSE_FD);
        G_MOUSE_FD = 0 - 1;
    }
    G_MOUSE_PENDING = 0;
    G_MOUSE_BTN = 0;
    G_MOUSE_PREV_BTN = 0;
    G_MOUSE_CLICK = 0;
    if (G_MBUF > 0) {
        free(cast<char*>(G_MBUF));
        G_MBUF = 0;
    }
    if (G_KB_QUEUE > 0) {
        free(cast<char*>(G_KB_QUEUE));
        G_KB_QUEUE = 0;
    }
    if (G_KB_MODQ > 0) {
        free(cast<char*>(G_KB_MODQ));
        G_KB_MODQ = 0;
    }
    G_KB_COUNT = 0;
    G_KB_HEAD = 0;
}

// ─── Drawing Primitives ──────────────────────────────────
fn gui_clear(int color) -> void {
    if (G_DRAW <= 0) { return; }
    int b = color - (color / 256) * 256;
    int total_bytes = G_XRES * G_YRES * 4;
    if (G_BPP == 32) {
        int g = (color / 256) - (color / 65536) * 256;
        int r = color / 65536;
        int a = 0;
        if (G_X11_ROOT_DEPTH == 32) { a = 255; }
        // إصلاح [1]: pix | (pix << 32) بدل الجمع الذي يتجاوز 32-bit.
        // في Magnetar int = 64-bit ← العملية صحيحة رياضياً وتُنتج كلمة 8-بايت تحتوي على
        // بكسلين متماثلين مما يسمح بكتابة بكسلين لكل تكرار.
        int pix = (a * 16777216) + (r * 65536) + (g * 256) + b;
        int upix = pix & 4294967295;
        int qw = upix | (upix << 32);
        char* fb = cast<char*>(G_DRAW);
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
        while (i + 4 <= total_bytes) {
            *(cast<int*>(fb + i)) = pix;
            i = i + 4;
        }
    } else if (G_BPP == 8) {
        char* fb = cast<char*>(G_DRAW);
        int total = G_XRES * G_YRES;
        int i = 0;
        while (i < total) {
            *(fb + i) = b;
            i = i + 1;
        }
    }
}

fn gui_present() -> void {
    if (G_X11_ACTIVE == 1) {
        _x11_put_image();
        return;
    }

    if (G_BACK <= 0 || G_FB_ADDR <= 0) { return; }
    int rowbytes = G_XRES * 4;
    if (G_DRM_ACTIVE == 1 && G_DRM_PITCH != rowbytes) {
        char* src = cast<char*>(G_BACK);
        char* dst = cast<char*>(G_FB_ADDR);
        int y = 0;
        while (y < G_YRES) {
            char* srow = src + y * rowbytes;
            char* drow = dst + y * G_DRM_PITCH;
            int i = 0;
            while (i < rowbytes) {
                *(drow + i) = *(srow + i);
                i = i + 1;
            }
            y = y + 1;
        }
        return;
    }
    char* src = cast<char*>(G_BACK);
    char* dst = cast<char*>(G_FB_ADDR);
    int total = G_XRES * G_YRES * 4;
    int i = 0;
    while (i + 8 <= total) {
        *(cast<int*>(dst + i)) = *(cast<int*>(src + i));
        i = i + 8;
    }
    while (i < total) {
        *(dst + i) = *(src + i);
        i = i + 1;
    }
}

// Save the current back buffer as a portable RGB image. This is useful for
// framebuffer/headless verification where an X11 window screenshot is not
// available. Pixels in the GUI buffer are stored as B,G,R,A.
fn gui_save_ppm(string path) -> int {
    if (G_DRAW <= 0 || G_XRES <= 0 || G_YRES <= 0) { return -1; }
    int fd = sys_open(path, 577, 420);
    if (fd < 0) { return -1; }
    char* header = alloc<char>(32);
    if (header == null) { sys_close(fd); return -1; }
    // Current GLB viewer dimensions are below 10000, so fixed-width decimal
    // formatting keeps this helper independent of string conversion helpers.
    int pos = 0;
    char* prefix = cast<char*>("P6\n");
    *(header + pos) = *prefix; pos = pos + 1;
    *(header + pos) = *(prefix + 1); pos = pos + 1;
    *(header + pos) = *(prefix + 2); pos = pos + 1;
    int value = G_XRES;
    char* digits = alloc<char>(16);
    int count = 0;
    while (value > 0) { *(digits + count) = cast<char>(48 + value - (value / 10) * 10); count = count + 1; value = value / 10; }
    int di = count - 1;
    while (di >= 0) { *(header + pos) = *(digits + di); pos = pos + 1; di = di - 1; }
    *(header + pos) = cast<char>(32); pos = pos + 1;
    value = G_YRES; count = 0;
    while (value > 0) { *(digits + count) = cast<char>(48 + value - (value / 10) * 10); count = count + 1; value = value / 10; }
    di = count - 1;
    while (di >= 0) { *(header + pos) = *(digits + di); pos = pos + 1; di = di - 1; }
    *(header + pos) = cast<char>(10); pos = pos + 1;
    *(header + pos) = cast<char>(50); pos = pos + 1;
    *(header + pos) = cast<char>(53); pos = pos + 1;
    *(header + pos) = cast<char>(53); pos = pos + 1;
    *(header + pos) = cast<char>(10); pos = pos + 1;
    sys_write(fd, header, pos);
    free(header); free(digits);
    char* row = alloc<char>(G_XRES * 3);
    if (row == null) { sys_close(fd); return -1; }
    int y = 0;
    while (y < G_YRES) {
        int x = 0;
        while (x < G_XRES) {
            char* pixel = cast<char*>(G_DRAW) + (y * G_XRES + x) * 4;
            *(row + x * 3) = *(pixel + 2);
            *(row + x * 3 + 1) = *(pixel + 1);
            *(row + x * 3 + 2) = *(pixel);
            x = x + 1;
        }
        sys_write(fd, row, G_XRES * 3);
        y = y + 1;
    }
    free(row); sys_close(fd); return 0;
}

fn gui_put_pixel(int x, int y, int color) -> void {
    if (G_DRAW <= 0) { return; }
    if (x < 0 || y < 0) { return; }
    if (x >= G_XRES || y >= G_YRES) { return; }
    int pixel_idx = y * G_XRES + x;
    if (G_BPP == 32) {
        _fb_px(pixel_idx, color);
    } else if (G_BPP == 8) {
        char* fb = cast<char*>(G_DRAW) + pixel_idx;
        *(fb) = color - (color / 256) * 256;
    }
}

fn gui_fill_rect(int x, int y, int w, int h, int color) -> void {
    if (G_DRAW <= 0) { return; }
    // FIX[1]: clip صريح قبل أي رسم — يمنع overflow خارج حدود الشاشة
    if (x >= G_XRES || y >= G_YRES) { return; }
    if (x + w <= 0 || y + h <= 0) { return; }
    int x0 = x;
    if (x0 < 0) { x0 = 0; }
    int y0 = y;
    if (y0 < 0) { y0 = 0; }
    int x1 = x + w;
    if (x1 > G_XRES) { x1 = G_XRES; }
    int y1 = y + h;
    if (y1 > G_YRES) { y1 = G_YRES; }
    // حجم الرسم الفعلي بعد الـ clip
    int cw = x1 - x0;
    int ch2 = y1 - y0;
    if (cw <= 0 || ch2 <= 0) { return; }
    int b = color - (color / 256) * 256;
    int g = (color / 256) - (color / 65536) * 256;
    int r = color / 65536;
    int a = 0;
    if (G_X11_ROOT_DEPTH == 32) { a = 255; }
    char* fb = cast<char*>(G_DRAW);

    if (G_BPP == 32) {
        // FIX[1]: pix | (pix<<32) بدل الحساب الذي يتجاوز 32-bit
        int pix = (a * 16777216) + (r * 65536) + (g * 256) + b;
        int upix = pix & 4294967295;
        int qw = upix | (upix << 32);
        int ry = y0;
        while (ry < y1) {
            int rowbase = ry * G_XRES;
            int cx = x0;
            // كتابة بكسلين لكل تكرار (8 بايت)
            while (cx + 2 <= x1) {
                *(cast<int*>(fb + (rowbase + cx) * 4)) = qw;
                cx = cx + 2;
            }
            // بكسل فردي متبقٍ
            if (cx < x1) {
                int o = (rowbase + cx) * 4;
                *(fb + o + 0) = b;
                *(fb + o + 1) = g;
                *(fb + o + 2) = r;
                *(fb + o + 3) = a;
            }
            ry = ry + 1;
        }
    } else if (G_BPP == 8) {
        int ry = y0;
        while (ry < y1) {
            int rowbase = ry * G_XRES;
            int cx = x0;
            while (cx < x1) {
                *(fb + rowbase + cx) = b;
                cx = cx + 1;
            }
            ry = ry + 1;
        }
    }
    // FIX[5]: وضع إطار تشخيصي (magenta) عند G_GUI_DEBUG=1
    // تنبيه: نرسم الأضلاع مباشرةً بـ _gui_put_pixel_fast بدل gui_draw_rect
    // لتجنب التكرار اللانهائي (gui_fill_rect → gui_draw_rect → gui_fill_rect)
    if (G_GUI_DEBUG == 1) {
        G_GUI_DEBUG = 0;   // حارس: نعطّل الـ debug مؤقتاً أثناء رسم الإطار
        gui_draw_rect(x0, y0, cw, ch2, gui_rgb(255, 0, 255));
        G_GUI_DEBUG = 1;   // نعيد تفعيله بعد انتهاء رسم الإطار
    }
}

fn gui_draw_rect(int x, int y, int w, int h, int color) -> void {
    gui_fill_rect(x, y, w, 1, color);
    gui_fill_rect(x, y + h - 1, w, 1, color);
    gui_fill_rect(x, y, 1, h, color);
    gui_fill_rect(x + w - 1, y, 1, h, color);
}

// ─── Professional Decorative Primitives ──────────────────

// Vertical Gradient Fill (Top to Bottom)
fn gui_fill_gradient_v(int x, int y, int w, int h, int col_top, int col_bot) -> void {
    // FIX[2]: clip مبكر صريح — لا نرسم خارج حدود الشاشة أو الـ window
    if (G_DRAW <= 0 || h <= 0 || w <= 0) { return; }
    if (x >= G_XRES || y >= G_YRES) { return; }
    if (x + w <= 0 || y + h <= 0) { return; }
    // حدود الرسم الفعلية بعد clip بالشاشة
    int x0 = x; if (x0 < 0) { x0 = 0; }
    int y0 = y; if (y0 < 0) { y0 = 0; }
    int x1 = x + w; if (x1 > G_XRES) { x1 = G_XRES; }
    int y1 = y + h; if (y1 > G_YRES) { y1 = G_YRES; }
    int cw = x1 - x0;
    if (cw <= 0) { return; }

    int r0 = col_top / 65536;
    int g0 = (col_top / 256) - r0 * 256;
    int b0 = col_top - (col_top / 256) * 256;

    int r1 = col_bot / 65536;
    int g1 = (col_bot / 256) - r1 * 256;
    int b1 = col_bot - (col_bot / 256) * 256;

    // استخدم gui_fill_rect المعدّلة — تضمن clip تلقائي لكل سطر
    int row = y0;
    while (row < y1) {
        // t: موضع السطر نسبةً إلى الارتفاع الأصلي غير المقصوص
        int t = (row - y) * 255 / h;
        if (t < 0) { t = 0; }
        if (t > 255) { t = 255; }
        int r = r0 + (r1 - r0) * t / 255;
        int g = g0 + (g1 - g0) * t / 255;
        int b = b0 + (b1 - b0) * t / 255;
        int col = r * 65536 + g * 256 + b;
        gui_fill_rect(x0, row, cw, 1, col);  // x0,cw بدل x,w — يمنع الخروج عن الحدود
        row = row + 1;
    }
}

// Horizontal Gradient Fill (Left to Right)
fn gui_fill_gradient_h(int x, int y, int w, int h, int col_left, int col_right) -> void {
    // FIX[2]: clip مبكر صريح — لا نرسم خارج حدود الشاشة أو الـ window
    if (G_DRAW <= 0 || w <= 0 || h <= 0) { return; }
    if (x >= G_XRES || y >= G_YRES) { return; }
    if (x + w <= 0 || y + h <= 0) { return; }
    int x0 = x; if (x0 < 0) { x0 = 0; }
    int y0 = y; if (y0 < 0) { y0 = 0; }
    int x1 = x + w; if (x1 > G_XRES) { x1 = G_XRES; }
    int y1 = y + h; if (y1 > G_YRES) { y1 = G_YRES; }
    int ch2 = y1 - y0;
    if (ch2 <= 0) { return; }

    int r0 = col_left / 65536;
    int g0 = (col_left / 256) - r0 * 256;
    int b0 = col_left - (col_left / 256) * 256;

    int r1 = col_right / 65536;
    int g1 = (col_right / 256) - r1 * 256;
    int b1 = col_right - (col_right / 256) * 256;

    // استخدم gui_fill_rect المعدّلة — تضمن clip تلقائي لكل عمود
    int col = x0;
    while (col < x1) {
        // t: موضع العمود نسبةً إلى العرض الأصلي غير المقصوص
        int t = (col - x) * 255 / w;
        if (t < 0) { t = 0; }
        if (t > 255) { t = 255; }
        int r = r0 + (r1 - r0) * t / 255;
        int g = g0 + (g1 - g0) * t / 255;
        int b = b0 + (b1 - b0) * t / 255;
        int c = r * 65536 + g * 256 + b;
        gui_fill_rect(col, y0, 1, ch2, c);  // y0,ch2 بدل y,h — يمنع الخروج عن الحدود
        col = col + 1;
    }
}

// Vertical gradient with only the top two corners rounded (title bars).
fn gui_fill_top_rounded_gradient_v(int x, int y, int w, int h, int r, int col_top, int col_bot) -> void {
    if (G_DRAW <= 0 || w <= 0 || h <= 0) { return; }
    if (r < 0) { r = 0; }
    if (r > w / 2) { r = w / 2; }
    if (r > h) { r = h; }
    int r0 = col_top / 65536;
    int g0 = (col_top / 256) - r0 * 256;
    int b0 = col_top - (col_top / 256) * 256;
    int r1 = col_bot / 65536;
    int g1 = (col_bot / 256) - r1 * 256;
    int b1 = col_bot - (col_bot / 256) * 256;
    int row = 0;
    while (row < h) {
        int cr = r0 + (r1 - r0) * row / h;
        int cg = g0 + (g1 - g0) * row / h;
        int cb = b0 + (b1 - b0) * row / h;
        int col = cr * 65536 + cg * 256 + cb;
        int l = x * 256;
        int rr = (x + w) * 256;
        if (row < r) {
            if (_round_span_fp(x, y, w, 2 * r, r, y + row) == 1) {
                l = _SPAN_L;
                rr = _SPAN_R;
            }
        }
        _gui_blend_span_fp(l, rr, y + row, col, 255);
        row = row + 1;
    }
}

// ─── CSS-like Rounded Rectangles (anti-aliased) ──────────
// Fixed-point 8.8 span scratch (single-threaded renderer).
static int _SPAN_L = 0;
static int _SPAN_R = 0;

fn _isqrt(int n) -> int {
    if (n <= 0) { return 0; }
    if (n < 4) { return 1; }
    int x = n;
    int y = (x + 1) / 2;
    while (y < x) {
        x = y;
        y = (x + n / x) / 2;
    }
    return x;
}

// Compute the horizontal span of a rounded rect at row py (8.8 fixed point).
// Sets _SPAN_L/_SPAN_R and returns 1 when the row has any coverage.
fn _round_span_fp(int x, int y, int w, int h, int r, int py) -> int {
    _SPAN_L = 0;
    _SPAN_R = 0;
    if (w <= 0 || h <= 0 || py < y || py >= y + h) { return 0; }
    if (r <= 0) {
        _SPAN_L = x * 256;
        _SPAN_R = (x + w) * 256;
        return 1;
    }
    if (r > w / 2) { r = w / 2; }
    if (r > h / 2) { r = h / 2; }
    int top = y + r;
    int bot = y + h - r;
    int cy_fp = 0;
    int dy_fp = 0;
    if (py < top) {
        cy_fp = top * 256;
        dy_fp = cy_fp - (py * 256 + 128);
    } else if (py >= bot) {
        cy_fp = bot * 256;
        dy_fp = (py * 256 + 128) - cy_fp;
    } else {
        _SPAN_L = x * 256;
        _SPAN_R = (x + w) * 256;
        return 1;
    }
    int rfp = r * 256;
    if (dy_fp < 0) { dy_fp = 0 - dy_fp; }
    if (dy_fp >= rfp) { return 0; }
    int inside = rfp * rfp - dy_fp * dy_fp;
    if (inside < 0) { inside = 0; }
    int dxfp = _isqrt(inside);
    _SPAN_L = (x + r) * 256 - dxfp;
    _SPAN_R = (x + w - r) * 256 + dxfp;
    if (_SPAN_R <= _SPAN_L) { return 0; }
    return 1;
}

// Alpha-blend a single pixel (0..255). Works on the 32-bit BGR backbuffer.
fn _gui_blend_px(int x, int y, int color, int alpha) -> void {
    if (alpha <= 0) { return; }
    if (alpha >= 255) { gui_put_pixel(x, y, color); return; }
    if (G_DRAW <= 0) { return; }
    if (x < 0 || y < 0 || x >= G_XRES || y >= G_YRES) { return; }
    if (G_BPP != 32) {
        if (alpha >= 128) { gui_put_pixel(x, y, color); }
        return;
    }
    int idx = y * G_XRES + x;
    char* fb = cast<char*>(G_DRAW) + idx * 4;
    int b = _byte_val(*(fb + 0));
    int g = _byte_val(*(fb + 1));
    int r = _byte_val(*(fb + 2));
    int cr = color / 65536;
    int cg = (color / 256) - (color / 65536) * 256;
    int cb = color - (color / 256) * 256;
    int nb = (b * (255 - alpha) + cb * alpha) / 255;
    int ng = (g * (255 - alpha) + cg * alpha) / 255;
    int nr = (r * (255 - alpha) + cr * alpha) / 255;
    *(fb + 0) = _byte_val(nb);
    *(fb + 1) = _byte_val(ng);
    *(fb + 2) = _byte_val(nr);
    *(fb + 3) = 0;
}

// Blend a horizontal run given in 8.8 fixed-point coordinates.
fn _gui_blend_span_fp(int lfp, int rfp, int y, int color, int alpha) -> void {
    if (y < 0 || y >= G_YRES || alpha <= 0) { return; }
    int maxfp = G_XRES * 256;
    if (lfp < 0) { lfp = 0; }
    if (rfp > maxfp) { rfp = maxfp; }
    if (rfp <= lfp) { return; }
    int px = lfp / 256;
    int end = (rfp + 255) / 256;
    while (px < end) {
        int lo = px * 256;
        int hi = lo + 256;
        int a0 = lfp;
        if (a0 < lo) { a0 = lo; }
        int a1 = rfp;
        if (a1 > hi) { a1 = hi; }
        int cov = a1 - a0;
        if (cov > 0) {
            int al = cov * alpha / 256;
            if (al > 255) { al = 255; }
            _gui_blend_px(px, y, color, al);
        }
        px = px + 1;
    }
}

fn gui_fill_rect_alpha(int x, int y, int w, int h, int color, int alpha) -> void {
    if (alpha <= 0 || w <= 0 || h <= 0) { return; }
    if (alpha >= 255) { gui_fill_rect(x, y, w, h, color); return; }
    int py = y;
    while (py < y + h) {
        _gui_blend_span_fp(x * 256, (x + w) * 256, py, color, alpha);
        py = py + 1;
    }
}

// Smooth Rounded Rectangle Fill (CSS border-radius, arbitrary radius).
fn gui_fill_rounded_rect(int x, int y, int w, int h, int r, int color) -> void {
    gui_fill_rounded_rect_alpha(x, y, w, h, r, color, 255);
}

fn gui_fill_rounded_rect_alpha(int x, int y, int w, int h, int r, int color, int alpha) -> void {
    if (G_DRAW <= 0 || w <= 0 || h <= 0 || alpha <= 0) { return; }
    if (r < 0) { r = 0; }
    if (r > w / 2) { r = w / 2; }
    if (r > h / 2) { r = h / 2; }
    if (r == 0) { gui_fill_rect_alpha(x, y, w, h, color, alpha); return; }
    if (h > 2 * r) {
        gui_fill_rect_alpha(x, y + r, w, h - 2 * r, color, alpha);
    }
    int i = 0;
    while (i < r) {
        if (_round_span_fp(x, y, w, h, r, y + i) == 1) {
            int l = _SPAN_L;
            int rr = _SPAN_R;
            _gui_blend_span_fp(l, rr, y + i, color, alpha);
        }
        if (_round_span_fp(x, y, w, h, r, y + h - 1 - i) == 1) {
            int l = _SPAN_L;
            int rr = _SPAN_R;
            _gui_blend_span_fp(l, rr, y + h - 1 - i, color, alpha);
        }
        i = i + 1;
    }
}

// Smooth Rounded Rectangle Border with configurable thickness + alpha.
fn _gui_rrect_border(int x, int y, int w, int h, int r, int t, int color, int alpha) -> void {
    if (G_DRAW <= 0 || w <= 0 || h <= 0 || t <= 0 || alpha <= 0) { return; }
    if (r < 0) { r = 0; }
    if (r > w / 2) { r = w / 2; }
    if (r > h / 2) { r = h / 2; }
    if (t > w / 2) { t = w / 2; }
    if (t > h / 2) { t = h / 2; }
    int ir = r - t;
    if (ir < 0) { ir = 0; }
    int py = y;
    while (py < y + h) {
        if (_round_span_fp(x, y, w, h, r, py) == 1) {
            int ol = _SPAN_L;
            int orr = _SPAN_R;
            int inner_ok = _round_span_fp(x + t, y + t, w - 2 * t, h - 2 * t, ir, py);
            if (inner_ok == 0) {
                _gui_blend_span_fp(ol, orr, py, color, alpha);
            } else {
                int il = _SPAN_L;
                int irr = _SPAN_R;
                if (il > ol) { _gui_blend_span_fp(ol, il, py, color, alpha); }
                if (orr > irr) { _gui_blend_span_fp(irr, orr, py, color, alpha); }
            }
        }
        py = py + 1;
    }
}

fn gui_draw_rounded_rect(int x, int y, int w, int h, int r, int color) -> void {
    _gui_rrect_border(x, y, w, h, r, 1, color, 255);
}

fn gui_draw_rounded_rect_w(int x, int y, int w, int h, int r, int t, int color) -> void {
    _gui_rrect_border(x, y, w, h, r, t, color, 255);
}

fn gui_draw_rounded_rect_ex(int x, int y, int w, int h, int r, int t, int color, int alpha) -> void {
    _gui_rrect_border(x, y, w, h, r, t, color, alpha);
}

// Vertical gradient clipped to a rounded rectangle.
fn gui_fill_rounded_gradient_v(int x, int y, int w, int h, int r, int col_top, int col_bot) -> void {
    if (G_DRAW <= 0 || w <= 0 || h <= 0) { return; }
    if (r < 0) { r = 0; }
    if (r > w / 2) { r = w / 2; }
    if (r > h / 2) { r = h / 2; }
    int r0 = col_top / 65536;
    int g0 = (col_top / 256) - r0 * 256;
    int b0 = col_top - (col_top / 256) * 256;
    int r1 = col_bot / 65536;
    int g1 = (col_bot / 256) - r1 * 256;
    int b1 = col_bot - (col_bot / 256) * 256;
    int row = 0;
    while (row < h) {
        int cr = r0 + (r1 - r0) * row / h;
        int cg = g0 + (g1 - g0) * row / h;
        int cb = b0 + (b1 - b0) * row / h;
        int col = cr * 65536 + cg * 256 + cb;
        if (_round_span_fp(x, y, w, h, r, y + row) == 1) {
            _gui_blend_span_fp(_SPAN_L, _SPAN_R, y + row, col, 255);
        }
        row = row + 1;
    }
}

// Filled Circle / Status Indicator (4x4 supersampled edges).
fn gui_fill_circle(int cx, int cy, int r, int color) -> void {
    if (r <= 0) { return; }
    int x0 = cx - r - 1;
    int y0 = cy - r - 1;
    int x1 = cx + r + 1;
    int y1 = cy + r + 1;
    int rr8 = r * 8;
    int rr2 = rr8 * rr8;
    int py = y0;
    while (py <= y1) {
        int px = x0;
        while (px <= x1) {
            int hits = 0;
            int sy = 0;
            while (sy < 4) {
                int sx = 0;
                int dy8 = py * 8 + sy * 2 + 1 - cy * 8;
                while (sx < 4) {
                    int dx8 = px * 8 + sx * 2 + 1 - cx * 8;
                    if (dx8 * dx8 + dy8 * dy8 <= rr2) { hits = hits + 1; }
                    sx = sx + 1;
                }
                sy = sy + 1;
            }
            if (hits > 0) {
                int al = hits * 255 / 16;
                _gui_blend_px(px, py, color, al);
            }
            px = px + 1;
        }
        py = py + 1;
    }
}

// ─── Font / Text Rendering ───────────────────────────────
fn gui_draw_char(int x, int y, int ch, int fg, int bg, int scale) -> void {
    if (ch < 32 || ch > 126) { return; }
    int ci = ch - 32;
    int ry = 0;
    while (ry < 16) {
        int bv = _font_byte(ci, ry);
        int bx = 0;
        while (bx < 8) {
            int on = _bit_at(bv, 7 - bx);
            int color = bg;
            if (on == 1) { color = fg; }
            if (scale == 1) {
                gui_put_pixel(x + bx, y + ry, color);
            } else {
                int sy = 0;
                while (sy < scale) {
                    int sx = 0;
                    while (sx < scale) {
                        gui_put_pixel(x + bx * scale + sx, y + ry * scale + sy, color);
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

// Foreground-only glyph (keeps the existing gradient/background intact).
fn gui_draw_char_fg(int x, int y, int ch, int fg, int alpha) -> void {
    if (ch < 32 || ch > 126) { return; }
    int ci = ch - 32;
    int ry = 0;
    while (ry < 16) {
        int bv = _font_byte(ci, ry);
        int bx = 0;
        while (bx < 8) {
            if (_bit_at(bv, 7 - bx) == 1) {
                int py = 0;
                while (py < G_GUI_SCALE) {
                    int px = 0;
                    while (px < G_GUI_SCALE) {
                        _gui_blend_px(x + bx * G_GUI_SCALE + px, y + ry * G_GUI_SCALE + py, fg, alpha);
                        px = px + 1;
                    }
                    py = py + 1;
                }
            }
            bx = bx + 1;
        }
        ry = ry + 1;
    }
}

fn gui_draw_text_fg(int x, int y, string text, int fg, int alpha) -> void {
    char* t = cast<char*>(text);
    int i = 0;
    int cx = x;
    while (_byte_val(*(t + i)) != 0) {
        int ch = _byte_val(*(t + i));
        if (ch < 32 || ch > 126) { ch = 32; }
        gui_draw_char_fg(cx, y, ch, fg, alpha);
        cx = cx + 8 * G_GUI_SCALE;
        i = i + 1;
    }
}

fn gui_draw_text(int x, int y, string text, int fg, int bg, int scale) -> void {
    char* t = cast<char*>(text);
    int i = 0;
    int cx = x;
    while (_byte_val(*(t + i)) != 0) {
        int ch = _byte_val(*(t + i));
        gui_draw_char(cx, y, ch, fg, bg, scale);
        cx = cx + 8 * scale;
        i = i + 1;
    }
}

fn gui_text_width(string text, int scale) -> int {
    return _str_len(text) * 8 * scale;
}

fn gui_set_scale(int s) -> void {
    if (s >= 1 && s <= 4) { G_GUI_SCALE = s; }
}

fn gui_get_scale() -> int {
    return G_GUI_SCALE;
}

fn _str_at(string s, int i) -> int {
    char* p = cast<char*>(s);
    return _byte_val(*(p + i));
}

// Translate an X11 keycode into ASCII / special key codes.
// Special codes: 8 BackSpace, 9 Tab, 10 Enter, 27 Esc, 127 Delete,
// 128 Up, 129 Down, 130 Left, 131 Right, 132 Home, 133 End,
// 134 PageUp, 135 PageDown, 136 Insert.
fn _x11_key_ascii(int kc) -> int {
    if (kc == 22) { return 8; }
    if (kc == 23) { return 9; }
    if (kc == 36 || kc == 104) { return 10; }
    if (kc == 9) { return 27; }
    if (kc == 65) { return 32; }
    if (kc == 119) { return 127; }
    if (kc == 111) { return 128; }
    if (kc == 116) { return 129; }
    if (kc == 113) { return 130; }
    if (kc == 114) { return 131; }
    if (kc == 110) { return 132; }
    if (kc == 115) { return 133; }
    if (kc == 112) { return 134; }
    if (kc == 117) { return 135; }
    if (kc == 118) { return 136; }
    if (kc >= 10 && kc <= 19) {
        int d = kc - 9;
        if (d == 10) { d = 0; }
        if (G_KB_SHIFT == 0) { return 48 + d; }
        if (d == 1) { return 33; }
        if (d == 2) { return 64; }
        if (d == 3) { return 35; }
        if (d == 4) { return 36; }
        if (d == 5) { return 37; }
        if (d == 6) { return 94; }
        if (d == 7) { return 38; }
        if (d == 8) { return 42; }
        if (d == 9) { return 40; }
        return 41;
    }
    if (kc == 20) { if (G_KB_SHIFT == 1) { return 95; } return 45; }
    if (kc == 21) { if (G_KB_SHIFT == 1) { return 43; } return 61; }
    if (kc == 49) { if (G_KB_SHIFT == 1) { return 126; } return 96; }
    if (kc == 51) { if (G_KB_SHIFT == 1) { return 124; } return 92; }

    int shifted = G_KB_SHIFT;
    if (kc >= 24 && kc <= 35) {
        if (G_KB_CAPS == 1) { shifted = 1 - shifted; }
        if (shifted == 1) {
            int x = _str_at("QWERTYUIOP{}", kc - 24);
            return x;
        }
        return _str_at("qwertyuiop[]", kc - 24);
    }
    if (kc >= 38 && kc <= 48) {
        if (G_KB_CAPS == 1) { shifted = 1 - shifted; }
        if (kc == 47) { if (shifted == 1) { return 58; } return 59; }
        if (kc == 48) { if (shifted == 1) { return 34; } return 39; }
        if (shifted == 1) {
            return _str_at("ASDFGHJKL", kc - 38);
        }
        return _str_at("asdfghjkl", kc - 38);
    }
    if (kc >= 52 && kc <= 61) {
        if (G_KB_CAPS == 1) { shifted = 1 - shifted; }
        if (kc == 59) { if (shifted == 1) { return 60; } return 44; }
        if (kc == 60) { if (shifted == 1) { return 62; } return 46; }
        if (kc == 61) { if (shifted == 1) { return 63; } return 47; }
        if (shifted == 1) {
            return _str_at("ZXCVBNM", kc - 52);
        }
        return _str_at("zxcvbnm", kc - 52);
    }
    return 0 - 1;
}

fn gui_key_available() -> int {
    return G_KB_COUNT;
}

fn gui_shift_down() -> int { return G_KB_SHIFT; }
fn gui_ctrl_down() -> int { return G_KB_CTRL; }
fn gui_key_ctrl() -> int { return G_KB_LAST_MOD - (G_KB_LAST_MOD / 2) * 2; }
fn gui_key_shift() -> int { int v = G_KB_LAST_MOD / 2; return v - (v / 2) * 2; }

// Pop the next keyboard character (ASCII / special code), or -1 if empty.
fn gui_key_poll() -> int {
    if (G_KB_COUNT <= 0 || G_KB_QUEUE <= 0) { return 0 - 1; }
    char* q = cast<char*>(G_KB_QUEUE);
    int r = G_KB_HEAD - G_KB_COUNT;
    if (r < 0) { r = r + 64; }
    int k = _byte_val(*(q + r));
    G_KB_LAST_MOD = 0;
    if (G_KB_MODQ > 0) {
        char* mq = cast<char*>(G_KB_MODQ);
        G_KB_LAST_MOD = _byte_val(*(mq + r));
    }
    G_KB_COUNT = G_KB_COUNT - 1;
    return k;
}

// ─── Mouse Input ─────────────────────────────────────────
fn _mouse_packet(char* mb) -> void {
    int flags = _byte_val(*(mb + 0));
    int dx = _byte_val(*(mb + 1));
    int dy = _byte_val(*(mb + 2));
    if (_bit_at(flags, 4) == 1) { dx = dx - 256; }
    if (_bit_at(flags, 5) == 1) { dy = dy - 256; }
    if (_bit_at(flags, 6) == 0) { G_MOUSE_X = G_MOUSE_X + dx; }
    if (_bit_at(flags, 7) == 0) { G_MOUSE_Y = G_MOUSE_Y - dy; }
    if (G_MOUSE_X < 0) { G_MOUSE_X = 0; }
    if (G_MOUSE_Y < 0) { G_MOUSE_Y = 0; }
    if (G_MOUSE_X >= G_XRES) { G_MOUSE_X = G_XRES - 1; }
    if (G_MOUSE_Y >= G_YRES) { G_MOUSE_Y = G_YRES - 1; }
    G_MOUSE_BTN = _bit_at(flags, 0);
    if (G_MOUSE_BTN == 1 && G_MOUSE_PREV_BTN == 0) {
        G_MOUSE_CLICK = 1;
    }
    G_MOUSE_PREV_BTN = G_MOUSE_BTN;
}

fn gui_read_mouse() -> void {
    G_MOUSE_CLICK = 0;
    G_MOUSE_WHEEL = 0;
    G_MOUSE_RIGHT_CLICK = 0;

    if (G_X11_ACTIVE == 1) {
        _x11_process_events();
        return;
    }

    if (G_MOUSE_FD < 0 || G_MBUF <= 0) { return; }
    char* mb = cast<char*>(G_MBUF);
    int reads = 0;
    while (reads < 256) {
        int wanted = 3 - G_MOUSE_PENDING;
        if (G_MOUSE_PENDING == 0) { wanted = 1; }
        int n = sys_read(G_MOUSE_FD, mb + G_MOUSE_PENDING, wanted);
        if (n <= 0) { return; }
        G_MOUSE_PENDING = G_MOUSE_PENDING + n;
        if (G_MOUSE_PENDING == 1 && _bit_at(_byte_val(*mb), 3) == 0) {
            G_MOUSE_PENDING = 0;
        }
        if (G_MOUSE_PENDING == 3) {
            _mouse_packet(mb);
            G_MOUSE_PENDING = 0;
        }
        reads = reads + 1;
    }
}

fn gui_mouse_x() -> int { return G_MOUSE_X; }
fn gui_mouse_y() -> int { return G_MOUSE_Y; }
fn gui_mouse_left() -> int { return G_MOUSE_BTN - (G_MOUSE_BTN / 2) * 2; }
fn gui_mouse_clicked() -> int { return G_MOUSE_CLICK; }
fn gui_mouse_right() -> int { return G_MOUSE_RIGHT; }
fn gui_mouse_right_clicked() -> int { return G_MOUSE_RIGHT_CLICK; }
fn gui_mouse_wheel() -> int { return G_MOUSE_WHEEL; }

// ─── UI Classes ──────────────────────────────────────────
class Button {
    int bx; int by; int bw; int bh;
    string label;
    int fg; int bg; int border_color;

    fn init(string l, int px, int py, int pw, int ph, int ifg, int ibg, int ibc) -> void {
        this.label = l; this.bx = px; this.by = py; this.bw = pw; this.bh = ph;
        this.fg = ifg; this.bg = ibg; this.border_color = ibc;
    }

    fn draw() -> void {
        gui_fill_rounded_rect(this.bx, this.by, this.bw, this.bh, 4, this.bg);
        gui_draw_rounded_rect(this.bx, this.by, this.bw, this.bh, 4, this.border_color);
        int tw = gui_text_width(this.label, G_GUI_SCALE);
        int tx = this.bx + (this.bw - tw) / 2;
        int ty = this.by + (this.bh - 16 * G_GUI_SCALE) / 2;
        gui_draw_text(tx, ty, this.label, this.fg, this.bg, G_GUI_SCALE);
    }

    fn is_hovered() -> int {
        if (G_MOUSE_X < this.bx) { return 0; }
        if (G_MOUSE_X >= this.bx + this.bw) { return 0; }
        if (G_MOUSE_Y < this.by) { return 0; }
        if (G_MOUSE_Y >= this.by + this.bh) { return 0; }
        return 1;
    }

    fn clicked() -> int {
        if (this.is_hovered() == 1) {
            if (gui_mouse_clicked() == 1) { return 1; }
        }
        return 0;
    }
};

class Window {
    int wx; int wy; int ww; int wh;
    string title;
    int fg; int bg; int border_color; int title_bg;

    fn init(string t, int px, int py, int pw, int ph, int ifg, int ibg, int ibc, int itbg) -> void {
        this.title = t; this.wx = px; this.wy = py; this.ww = pw; this.wh = ph;
        this.fg = ifg; this.bg = ibg; this.border_color = ibc; this.title_bg = itbg;
    }

    fn draw() -> void {
        gui_fill_rounded_rect(this.wx, this.wy, this.ww, this.wh, 4, this.bg);
        gui_draw_rounded_rect(this.wx, this.wy, this.ww, this.wh, 4, this.border_color);
        gui_fill_gradient_v(this.wx + 1, this.wy + 1, this.ww - 2, 24, this.title_bg, this.title_bg - 0x101010);
        gui_draw_text(this.wx + 8, this.wy + 4, this.title, this.fg, this.title_bg, G_GUI_SCALE);
    }

    fn contains(int px, int py) -> int {
        if (px < this.wx) { return 0; }
        if (px >= this.wx + this.ww) { return 0; }
        if (py < this.wy) { return 0; }
        if (py >= this.wy + this.wh) { return 0; }
        return 1;
    }
};

// ─── High-Level Desktop Application Framework ─────────────
static const int WT_NONE      = 0;
static const int WT_LABEL     = 1;
static const int WT_BUTTON    = 2;
static const int WT_CHECKBOX  = 3;
static const int WT_SLIDER    = 4;
static const int WT_PROGRESS  = 5;
static const int WT_TEXTBOX   = 6;
static const int WT_LISTBOX   = 7;
static const int WT_SWITCH    = 8;  // Modern iOS/Android style toggle switch
static const int WT_BADGE     = 9;  // Status badge/pill ("ACTIVE", "PRO", etc.)
static const int WT_SEPARATOR = 10; // Decorative horizontal divider
static const int WT_TABS      = 11; // Tab navigation bar
static const int WT_INPUT     = 12; // Editable single-line text field (keyboard)
static const int WT_CARD      = 13; // Rounded decorative card / panel
static const int WT_SPINNER   = 14; // Animated activity indicator
static const int WT_GAUGE     = 15; // Sci-Fi Telemetry Power Gauge

static const int WF_ENABLED = 1;
static const int WF_HOVER   = 2;
static const int WF_PRESSED = 4;
static const int WF_CHANGED = 8;
static const int WF_FOCUS   = 16;
static const int WF_HIDDEN  = 32;

static const int WINF_VISIBLE = 1;
static const int WINF_FOCUS   = 2;
static const int WINF_SCIFI   = 4;

static const int DSK_MAX_WIDGETS = 256;
static const int DSK_MAX_WINDOWS = 16;
static const int DSK_MAX_ITEMS   = 128;
static const int DSK_INPUT_CAP   = 128;

// Unified visual metrics (everything uses the same rhythm)
static const int DSK_TITLE_H = 30;
static const int DSK_RADIUS  = 6;
static const int DSK_PAD     = 12;
static const int DSK_TASKBAR_H = 44;

static int* W_TYPE;
static int* W_X;
static int* W_Y;
static int* W_W;
static int* W_H;
static int* W_VAL;
static int* W_MIN;
static int* W_MAX;
static int* W_FLAGS;
static int* W_WIN;
static int* W_TXTP;
static int* W_CARET;
static string* W_LBL;
static int w_count;

static int* WIN_X;
static int* WIN_Y;
static int* WIN_W;
static int* WIN_H;
static int* WIN_FLAGS;
static int* WIN_WSTART;
static int* WIN_WCOUNT;
static string* WIN_TITLE;
static int win_count;

static string* LB_TEXT;
static int* LB_OWNER;
static int lb_count;

static int DSK_RUNNING;
static int DSK_ACTIVE;
static int DSK_DRAG_WIN;
static int DSK_DRAG_OX;
static int DSK_DRAG_OY;
static int DSK_SLIDER;
static int DSK_HOVER;
static int DSK_CLICKED;
static int DSK_FOCUS_WID;
static int DSK_APP_MODE;
static int DSK_ROOT;
static int DSK_ROOT_CHROME;
static int DSK_TASKBAR_ON;
static int DSK_HOVER_WIN;
static int DSK_FRAME;
static int DSK_WHEEL;
static int DSK_TOAST_TTL;
static int DSK_SHOW_FPS;
static int DSK_PENDING_SCIFI;
static int DSK_HOVER_EDGE;
static int DSK_RESIZE_EDGE;
static int DSK_RESIZE_WIN;
static int DSK_RESIZE_RX;
static int DSK_RESIZE_RY;
static int DSK_RESIZE_W;
static int DSK_RESIZE_H;
static int DSK_RESIZE_X;
static int DSK_RESIZE_Y;
static char* DSK_SCRATCH;
static int DSK_SCRATCH_IDX;
static char* DSK_TOAST;

// Themes
static int TH_DESKTOP;
static int TH_PANEL;
static int TH_BORDER;
static int TH_TITLE;
static int TH_TITLE_GRAD;
static int TH_TITLE_FG;
static int TH_TEXT;
static int TH_SUBTEXT;
static int TH_BTN;
static int TH_BTN_HOVER;
static int TH_BTN_FG;
static int TH_ACCENT;
static int TH_ACCENT_FG;
static int TH_TASKBAR;
static int TH_SHADOW;
static int TH_SUCCESS;
static int TH_INPUT_BG;
static int TH_CARD;
static int TH_DIVIDER;
static int TH_WARNING;
static int TH_DANGER;
static int TH_INFO;
static int TH_DISABLED;
static int TH_FOCUS;
static int TH_CARET;

// Theme 0: Modern Deep Blue (Classic Falcon)
fn dsk_theme_default() -> void {
    TH_DESKTOP    = gui_rgb(18, 24, 38);
    TH_PANEL      = gui_rgb(238, 242, 248);
    TH_BORDER     = gui_rgb(60, 78, 115);
    TH_TITLE      = gui_rgb(46, 82, 148);
    TH_TITLE_GRAD = gui_rgb(32, 58, 108);
    TH_TITLE_FG   = gui_rgb(255, 255, 255);
    TH_TEXT       = gui_rgb(24, 30, 44);
    TH_SUBTEXT    = gui_rgb(90, 100, 124);
    TH_BTN        = gui_rgb(202, 214, 234);
    TH_BTN_HOVER  = gui_rgb(226, 236, 250);
    TH_BTN_FG     = gui_rgb(20, 34, 65);
    TH_ACCENT     = gui_rgb(48, 138, 224);
    TH_ACCENT_FG  = gui_rgb(255, 255, 255);
    TH_TASKBAR    = gui_rgb(12, 16, 26);
    TH_SHADOW     = gui_rgb(8, 12, 20);
    TH_SUCCESS    = gui_rgb(39, 174, 96);
    TH_INPUT_BG   = gui_rgb(252, 254, 255);
    TH_CARD       = gui_rgb(248, 250, 254);
    TH_DIVIDER    = gui_rgb(202, 210, 226);
    TH_WARNING    = gui_rgb(242, 201, 76);
    TH_DANGER     = gui_rgb(235, 87, 87);
    TH_INFO       = gui_rgb(48, 138, 224);
    TH_DISABLED   = gui_rgb(168, 176, 192);
    TH_FOCUS      = gui_rgb(48, 138, 224);
    TH_CARET      = gui_rgb(24, 30, 44);
}

// Theme 1: Sleek Dark / Midnight
fn dsk_theme_dark() -> void {
    TH_DESKTOP    = gui_rgb(12, 14, 18);
    TH_PANEL      = gui_rgb(28, 32, 42);
    TH_BORDER     = gui_rgb(52, 62, 82);
    TH_TITLE      = gui_rgb(38, 44, 58);
    TH_TITLE_GRAD = gui_rgb(24, 28, 38);
    TH_TITLE_FG   = gui_rgb(230, 236, 248);
    TH_TEXT       = gui_rgb(220, 226, 240);
    TH_SUBTEXT    = gui_rgb(130, 140, 160);
    TH_BTN        = gui_rgb(44, 50, 66);
    TH_BTN_HOVER  = gui_rgb(62, 70, 92);
    TH_BTN_FG     = gui_rgb(235, 240, 252);
    TH_ACCENT     = gui_rgb(70, 155, 245);
    TH_ACCENT_FG  = gui_rgb(12, 16, 24);
    TH_TASKBAR    = gui_rgb(8, 9, 14);
    TH_SHADOW     = gui_rgb(4, 5, 8);
    TH_SUCCESS    = gui_rgb(46, 204, 113);
    TH_INPUT_BG   = gui_rgb(18, 22, 30);
    TH_CARD       = gui_rgb(34, 39, 50);
    TH_DIVIDER    = gui_rgb(52, 62, 82);
    TH_WARNING    = gui_rgb(245, 196, 78);
    TH_DANGER     = gui_rgb(235, 92, 96);
    TH_INFO       = gui_rgb(70, 155, 245);
    TH_DISABLED   = gui_rgb(92, 100, 116);
    TH_FOCUS      = gui_rgb(70, 155, 245);
    TH_CARET      = gui_rgb(235, 240, 252);
}

// Theme 2: Cyberpunk / Neon Violet
fn dsk_theme_cyberpunk() -> void {
    TH_DESKTOP    = gui_rgb(15, 10, 25);
    TH_PANEL      = gui_rgb(32, 22, 52);
    TH_BORDER     = gui_rgb(140, 40, 190);
    TH_TITLE      = gui_rgb(110, 20, 160);
    TH_TITLE_GRAD = gui_rgb(70, 10, 105);
    TH_TITLE_FG   = gui_rgb(255, 240, 255);
    TH_TEXT       = gui_rgb(240, 230, 255);
    TH_SUBTEXT    = gui_rgb(170, 140, 200);
    TH_BTN        = gui_rgb(58, 35, 90);
    TH_BTN_HOVER  = gui_rgb(85, 52, 130);
    TH_BTN_FG     = gui_rgb(0, 240, 255);
    TH_ACCENT     = gui_rgb(0, 220, 240);
    TH_ACCENT_FG  = gui_rgb(10, 10, 20);
    TH_TASKBAR    = gui_rgb(10, 6, 18);
    TH_SHADOW     = gui_rgb(5, 2, 10);
    TH_SUCCESS    = gui_rgb(0, 255, 180);
    TH_INPUT_BG   = gui_rgb(22, 15, 36);
    TH_CARD       = gui_rgb(40, 28, 64);
    TH_DIVIDER    = gui_rgb(110, 40, 150);
    TH_WARNING    = gui_rgb(255, 210, 74);
    TH_DANGER     = gui_rgb(255, 70, 120);
    TH_INFO       = gui_rgb(0, 220, 240);
    TH_DISABLED   = gui_rgb(110, 90, 140);
    TH_FOCUS      = gui_rgb(0, 220, 240);
    TH_CARET      = gui_rgb(255, 240, 255);
}

// Theme 3: Emerald / Modern Forest
fn dsk_theme_emerald() -> void {
    TH_DESKTOP    = gui_rgb(14, 24, 20);
    TH_PANEL      = gui_rgb(24, 38, 32);
    TH_BORDER     = gui_rgb(42, 85, 65);
    TH_TITLE      = gui_rgb(28, 70, 52);
    TH_TITLE_GRAD = gui_rgb(18, 48, 36);
    TH_TITLE_FG   = gui_rgb(240, 255, 245);
    TH_TEXT       = gui_rgb(230, 245, 235);
    TH_SUBTEXT    = gui_rgb(130, 170, 150);
    TH_BTN        = gui_rgb(36, 58, 48);
    TH_BTN_HOVER  = gui_rgb(50, 82, 68);
    TH_BTN_FG     = gui_rgb(235, 255, 240);
    TH_ACCENT     = gui_rgb(46, 185, 120);
    TH_ACCENT_FG  = gui_rgb(10, 25, 18);
    TH_TASKBAR    = gui_rgb(8, 16, 12);
    TH_SHADOW     = gui_rgb(4, 10, 8);
    TH_SUCCESS    = gui_rgb(46, 204, 113);
    TH_INPUT_BG   = gui_rgb(16, 28, 23);
    TH_CARD       = gui_rgb(32, 50, 42);
    TH_DIVIDER    = gui_rgb(42, 85, 65);
    TH_WARNING    = gui_rgb(240, 200, 80);
    TH_DANGER     = gui_rgb(235, 100, 100);
    TH_INFO       = gui_rgb(46, 185, 120);
    TH_DISABLED   = gui_rgb(96, 130, 112);
    TH_FOCUS      = gui_rgb(46, 185, 120);
    TH_CARET      = gui_rgb(240, 255, 245);
}

// Theme 4: Light / Paper
fn dsk_theme_light() -> void {
    TH_DESKTOP    = gui_rgb(232, 236, 244);
    TH_PANEL      = gui_rgb(255, 255, 255);
    TH_BORDER     = gui_rgb(198, 206, 220);
    TH_TITLE      = gui_rgb(245, 247, 252);
    TH_TITLE_GRAD = gui_rgb(228, 233, 242);
    TH_TITLE_FG   = gui_rgb(30, 38, 54);
    TH_TEXT       = gui_rgb(28, 34, 46);
    TH_SUBTEXT    = gui_rgb(110, 120, 138);
    TH_BTN        = gui_rgb(236, 240, 248);
    TH_BTN_HOVER  = gui_rgb(222, 230, 244);
    TH_BTN_FG     = gui_rgb(30, 40, 60);
    TH_ACCENT     = gui_rgb(52, 120, 220);
    TH_ACCENT_FG  = gui_rgb(255, 255, 255);
    TH_TASKBAR    = gui_rgb(246, 248, 252);
    TH_SHADOW     = gui_rgb(196, 202, 216);
    TH_SUCCESS    = gui_rgb(39, 174, 96);
    TH_INPUT_BG   = gui_rgb(255, 255, 255);
    TH_CARD       = gui_rgb(246, 248, 252);
    TH_DIVIDER    = gui_rgb(214, 220, 232);
    TH_WARNING    = gui_rgb(240, 180, 40);
    TH_DANGER     = gui_rgb(224, 72, 80);
    TH_INFO       = gui_rgb(52, 120, 220);
    TH_DISABLED   = gui_rgb(176, 182, 194);
    TH_FOCUS      = gui_rgb(52, 120, 220);
    TH_CARET      = gui_rgb(28, 34, 46);
}

// Theme 5: Sci-Fi / Obsidian Hologram (Cyan Tech)
fn dsk_theme_scifi() -> void {
    TH_DESKTOP    = gui_rgb(5, 5, 8);
    TH_PANEL      = gui_rgb(11, 28, 39);
    TH_BORDER     = gui_rgb(74, 174, 196);
    TH_TITLE      = gui_rgb(27, 55, 70);
    TH_TITLE_GRAD = gui_rgb(14, 32, 44);
    TH_TITLE_FG   = gui_rgb(221, 238, 255);
    TH_TEXT       = gui_rgb(157, 234, 255);
    TH_SUBTEXT    = gui_rgb(77, 138, 158);
    TH_BTN        = gui_rgb(20, 43, 56);
    TH_BTN_HOVER  = gui_rgb(30, 67, 87);
    TH_BTN_FG     = gui_rgb(0, 240, 255);
    TH_ACCENT     = gui_rgb(0, 229, 255);
    TH_ACCENT_FG  = gui_rgb(6, 20, 29);
    TH_TASKBAR    = gui_rgb(6, 9, 14);
    TH_SHADOW     = gui_rgb(2, 4, 6);
    TH_SUCCESS    = gui_rgb(0, 255, 170);
    TH_INPUT_BG   = gui_rgb(9, 21, 30);
    TH_CARD       = gui_rgb(13, 32, 45);
    TH_DIVIDER    = gui_rgb(31, 68, 84);
    TH_WARNING    = gui_rgb(255, 184, 0);
    TH_DANGER     = gui_rgb(255, 51, 85);
    TH_INFO       = gui_rgb(0, 229, 255);
    TH_DISABLED   = gui_rgb(36, 66, 78);
    TH_FOCUS      = gui_rgb(0, 240, 255);
    TH_CARET      = gui_rgb(0, 255, 255);
}

// Theme 6: Sci-Fi Amber / Solar Flare (Hazard Tactical)
fn dsk_theme_scifi_amber() -> void {
    TH_DESKTOP    = gui_rgb(8, 6, 4);
    TH_PANEL      = gui_rgb(32, 22, 10);
    TH_BORDER     = gui_rgb(240, 160, 30);
    TH_TITLE      = gui_rgb(70, 42, 16);
    TH_TITLE_GRAD = gui_rgb(44, 26, 8);
    TH_TITLE_FG   = gui_rgb(255, 240, 210);
    TH_TEXT       = gui_rgb(255, 200, 110);
    TH_SUBTEXT    = gui_rgb(170, 120, 60);
    TH_BTN        = gui_rgb(52, 34, 14);
    TH_BTN_HOVER  = gui_rgb(80, 52, 20);
    TH_BTN_FG     = gui_rgb(255, 180, 0);
    TH_ACCENT     = gui_rgb(255, 170, 0);
    TH_ACCENT_FG  = gui_rgb(18, 10, 2);
    TH_TASKBAR    = gui_rgb(14, 10, 6);
    TH_SHADOW     = gui_rgb(4, 3, 1);
    TH_SUCCESS    = gui_rgb(80, 230, 100);
    TH_INPUT_BG   = gui_rgb(24, 16, 8);
    TH_CARD       = gui_rgb(38, 26, 12);
    TH_DIVIDER    = gui_rgb(90, 56, 20);
    TH_WARNING    = gui_rgb(255, 190, 40);
    TH_DANGER     = gui_rgb(255, 60, 60);
    TH_INFO       = gui_rgb(255, 170, 0);
    TH_DISABLED   = gui_rgb(90, 68, 40);
    TH_FOCUS      = gui_rgb(255, 180, 0);
    TH_CARET      = gui_rgb(255, 210, 60);
}

// Theme 7: Sci-Fi Matrix / Quantum Emerald
fn dsk_theme_scifi_matrix() -> void {
    TH_DESKTOP    = gui_rgb(4, 8, 5);
    TH_PANEL      = gui_rgb(10, 28, 16);
    TH_BORDER     = gui_rgb(30, 220, 110);
    TH_TITLE      = gui_rgb(18, 56, 30);
    TH_TITLE_GRAD = gui_rgb(10, 36, 18);
    TH_TITLE_FG   = gui_rgb(220, 255, 230);
    TH_TEXT       = gui_rgb(110, 255, 160);
    TH_SUBTEXT    = gui_rgb(50, 140, 80);
    TH_BTN        = gui_rgb(16, 46, 26);
    TH_BTN_HOVER  = gui_rgb(26, 70, 40);
    TH_BTN_FG     = gui_rgb(0, 255, 130);
    TH_ACCENT     = gui_rgb(0, 240, 120);
    TH_ACCENT_FG  = gui_rgb(4, 18, 8);
    TH_TASKBAR    = gui_rgb(6, 14, 8);
    TH_SHADOW     = gui_rgb(2, 4, 2);
    TH_SUCCESS    = gui_rgb(0, 255, 140);
    TH_INPUT_BG   = gui_rgb(8, 22, 12);
    TH_CARD       = gui_rgb(12, 34, 18);
    TH_DIVIDER    = gui_rgb(24, 76, 42);
    TH_WARNING    = gui_rgb(255, 200, 40);
    TH_DANGER     = gui_rgb(255, 60, 70);
    TH_INFO       = gui_rgb(0, 240, 120);
    TH_DISABLED   = gui_rgb(40, 80, 54);
    TH_FOCUS      = gui_rgb(0, 255, 130);
    TH_CARET      = gui_rgb(0, 255, 140);
}

// Theme 8: Sci-Fi Crimson / Red Alert
fn dsk_theme_scifi_crimson() -> void {
    TH_DESKTOP    = gui_rgb(10, 4, 6);
    TH_PANEL      = gui_rgb(34, 12, 16);
    TH_BORDER     = gui_rgb(240, 50, 70);
    TH_TITLE      = gui_rgb(70, 16, 24);
    TH_TITLE_GRAD = gui_rgb(44, 8, 14);
    TH_TITLE_FG   = gui_rgb(255, 220, 225);
    TH_TEXT       = gui_rgb(255, 140, 155);
    TH_SUBTEXT    = gui_rgb(170, 60, 75);
    TH_BTN        = gui_rgb(52, 16, 22);
    TH_BTN_HOVER  = gui_rgb(80, 24, 34);
    TH_BTN_FG     = gui_rgb(255, 70, 90);
    TH_ACCENT     = gui_rgb(255, 50, 75);
    TH_ACCENT_FG  = gui_rgb(20, 4, 8);
    TH_TASKBAR    = gui_rgb(14, 6, 8);
    TH_SHADOW     = gui_rgb(4, 1, 2);
    TH_SUCCESS    = gui_rgb(80, 230, 100);
    TH_INPUT_BG   = gui_rgb(24, 8, 12);
    TH_CARD       = gui_rgb(38, 14, 18);
    TH_DIVIDER    = gui_rgb(90, 24, 34);
    TH_WARNING    = gui_rgb(255, 190, 40);
    TH_DANGER     = gui_rgb(255, 40, 50);
    TH_INFO       = gui_rgb(255, 70, 90);
    TH_DISABLED   = gui_rgb(90, 40, 48);
    TH_FOCUS      = gui_rgb(255, 70, 90);
    TH_CARET      = gui_rgb(255, 100, 120);
}

fn dsk_set_theme(int theme_id) -> void {
    if (theme_id == 1) { dsk_theme_dark(); }
    else if (theme_id == 2) { dsk_theme_cyberpunk(); }
    else if (theme_id == 3) { dsk_theme_emerald(); }
    else if (theme_id == 4) { dsk_theme_light(); }
    else if (theme_id == 5) { dsk_theme_scifi(); }
    else if (theme_id == 6) { dsk_theme_scifi_amber(); }
    else if (theme_id == 7) { dsk_theme_scifi_matrix(); }
    else if (theme_id == 8) { dsk_theme_scifi_crimson(); }
    else { dsk_theme_default(); }
}

// Override the accent color at runtime (buttons, sliders, focus ring...)
fn dsk_set_accent(int color) -> void {
    TH_ACCENT = color;
    TH_FOCUS = color;
    TH_INFO = color;
}

fn dsk_str_eq(string a, string b) -> int {
    char* pa = cast<char*>(a);
    char* pb = cast<char*>(b);
    int i = 0;
    int done = 0;
    while (done == 0) {
        int ca = _byte_val(*(pa + i));
        int cb = _byte_val(*(pb + i));
        if (ca == 0 && cb == 0) { return 1; }
        if (ca != cb) { return 0; }
        i = i + 1;
    }
    return 1;
}

// Copy a string into a fixed-size buffer (always NUL terminated).
fn _str_copy(char* dst, string src, int cap) -> int {
    if (cap <= 0) { return 0; }
    char* s = cast<char*>(src);
    int i = 0;
    while (i < cap - 1 && _byte_val(*(s + i)) != 0) {
        *(dst + i) = *(s + i);
        i = i + 1;
    }
    *(dst + i) = 0;
    return i;
}

// Append one character to a fixed buffer.
fn _str_push(char* dst, int cap, int ch) -> void {
    int n = 0;
    while (n < cap - 1 && _byte_val(*(dst + n)) != 0) { n = n + 1; }
    if (n >= cap - 1) { return; }
    *(dst + n) = ch;
    *(dst + n + 1) = 0;
}

// Draw text clipped to a maximum pixel width (no overflow).
fn dsk_text_clip(int x, int y, string text, int fg, int bg, int maxw) -> void {
    if (maxw <= 0) { return; }
    char* t = cast<char*>(text);
    int i = 0;
    int cx = x;
    while (_byte_val(*(t + i)) != 0) {
        int ch = _byte_val(*(t + i));
        if (ch < 32 || ch > 126) { ch = 32; }
        if (cx + 8 * G_GUI_SCALE > x + maxw) { return; }
        gui_draw_char(cx, y, ch, fg, bg, G_GUI_SCALE);
        cx = cx + 8 * G_GUI_SCALE;
        i = i + 1;
    }
}

// Right-aligned / centered text helpers.
fn dsk_text_center(int x, int y, int w, string text, int fg, int bg) -> void {
    int tw = gui_text_width(text, G_GUI_SCALE);
    int tx = x + (w - tw) / 2;
    if (tw > w) { tx = x; }
    dsk_text_clip(tx, y, text, fg, bg, w);
}

// Foreground-only variants (text over gradients / rounded backgrounds).
fn dsk_text_clip_fg(int x, int y, string text, int fg, int maxw) -> void {
    if (maxw <= 0) { return; }
    char* t = cast<char*>(text);
    int i = 0;
    int cx = x;
    while (_byte_val(*(t + i)) != 0) {
        int ch = _byte_val(*(t + i));
        if (ch < 32 || ch > 126) { ch = 32; }
        if (cx + 8 * G_GUI_SCALE > x + maxw) { return; }
        gui_draw_char_fg(cx, y, ch, fg, 255);
        cx = cx + 8 * G_GUI_SCALE;
        i = i + 1;
    }
}

fn dsk_text_center_fg(int x, int y, int w, string text, int fg) -> void {
    int tw = gui_text_width(text, G_GUI_SCALE);
    int tx = x + (w - tw) / 2;
    if (tw > w) { tx = x; }
    dsk_text_clip_fg(tx, y, text, fg, w);
}

// Small toast notification (drawn above everything for ~2 seconds).
fn dsk_toast(string text) -> void {
    if (DSK_TOAST == 0) { return; }
    _str_copy(DSK_TOAST, text, 120);
    DSK_TOAST_TTL = 120;
}

fn dsk_toast_active() -> int { return DSK_TOAST_TTL; }

fn dsk_itoa(int v) -> string {
    char* buf = DSK_SCRATCH + DSK_SCRATCH_IDX * 24;
    DSK_SCRATCH_IDX = (DSK_SCRATCH_IDX + 1) - (DSK_SCRATCH_IDX / 32) * 32;
    int i = 0;
    int neg = 0;
    if (v < 0) { neg = 1; v = 0 - v; }
    if (v == 0) {
        *(buf + 0) = 48;
        *(buf + 1) = 0;
        return cast<string>(buf);
    }
    while (v > 0) {
        *(buf + i) = 48 + (v - (v / 10) * 10);
        v = v / 10;
        i = i + 1;
    }
    if (neg == 1) { *(buf + i) = 45; i = i + 1; }
    *(buf + i) = 0;
    int s = 0;
    int e = i - 1;
    while (s < e) {
        int tmp = _byte_val(*(buf + s));
        *(buf + s) = *(buf + e);
        *(buf + e) = tmp;
        s = s + 1;
        e = e - 1;
    }
    return cast<string>(buf);
}

fn dsk_itoa_pad(int v, int pad) -> string {
    char* buf = DSK_SCRATCH + DSK_SCRATCH_IDX * 24;
    DSK_SCRATCH_IDX = (DSK_SCRATCH_IDX + 1) - (DSK_SCRATCH_IDX / 32) * 32;
    int i = 0;
    int val = v;
    if (val < 0) { val = 0 - val; }
    if (val == 0) {
        *(buf + 0) = 48;
        i = 1;
    } else {
        while (val > 0) {
            *(buf + i) = 48 + (val - (val / 10) * 10);
            val = val / 10;
            i = i + 1;
        }
    }
    while (i < pad) {
        *(buf + i) = 48;
        i = i + 1;
    }
    *(buf + i) = 0;
    int s = 0;
    int e = i - 1;
    while (s < e) {
        int tmp = _byte_val(*(buf + s));
        *(buf + s) = *(buf + e);
        *(buf + e) = tmp;
        s = s + 1;
        e = e - 1;
    }
    return cast<string>(buf);
}

fn dsk_shadow(int x, int y, int w, int h) -> void {
    // Layered soft shadow (CSS-like box-shadow).
    gui_fill_rounded_rect_alpha(x + 2, y + 4, w, h, DSK_RADIUS + 3, TH_SHADOW, 55);
    gui_fill_rounded_rect_alpha(x + 5, y + 8, w, h, DSK_RADIUS + 6, TH_SHADOW, 35);
    gui_fill_rounded_rect_alpha(x + 9, y + 13, w, h, DSK_RADIUS + 9, TH_SHADOW, 20);
}

fn dsk_hline(int x, int y, int w, int color) -> void {
    gui_fill_rect(x, y, w, 1, color);
}

fn dsk_vline(int x, int y, int h, int color) -> void {
    gui_fill_rect(x, y, 1, h, color);
}

fn dsk_line(int x0, int y0, int x1, int y1, int color) -> void {
    int dx = x1 - x0;
    if (dx < 0) { dx = 0 - dx; }
    int dy = y1 - y0;
    if (dy < 0) { dy = 0 - dy; }
    int sx = 1;
    if (x0 > x1) { sx = 0 - 1; }
    int sy = 1;
    if (y0 > y1) { sy = 0 - 1; }
    int err = dx - dy;
    int cx = x0;
    int cy = y0;
    int guard = 0;
    while (guard < 4096) {
        gui_put_pixel(cx, cy, color);
        if (cx == x1 && cy == y1) { return; }
        int e2 = err * 2;
        if (e2 > (0 - dy)) { err = err - dy; cx = cx + sx; }
        if (e2 < dx) { err = err + dx; cy = cy + sy; }
        guard = guard + 1;
    }
}

fn dsk_text_in(int x, int y, int w, int h, string s, int fg, int bg) -> void {
    int tw = gui_text_width(s, G_GUI_SCALE);
    int tx = x + (w - tw) / 2;
    int ty = y + (h - 16 * G_GUI_SCALE) / 2;
    gui_draw_text(tx, ty, s, fg, bg, G_GUI_SCALE);
}

fn gui_draw_line(int x0, int y0, int x1, int y1, int color) -> void {
    dsk_line(x0, y0, x1, y1, color);
}

fn gui_fill_chamfered_rect(int x, int y, int w, int h, int c, int color) -> void {
    if (w <= 0 || h <= 0) { return; }
    if (c * 2 > w) { c = w / 2; }
    if (c * 2 > h) { c = h / 2; }
    if (c <= 0) {
        gui_fill_rect(x, y, w, h, color);
        return;
    }
    if (h > 2 * c) { gui_fill_rect(x, y + c, w, h - 2 * c, color); }
    int row = 0;
    while (row < c) {
        int top_indent = c - row;
        int bottom_indent = row + 1;
        gui_fill_rect(x + top_indent, y + row, w - 2 * top_indent, 1, color);
        gui_fill_rect(x + bottom_indent, y + h - c + row,
                      w - 2 * bottom_indent, 1, color);
        row = row + 1;
    }
}

fn gui_draw_chamfered_rect(int x, int y, int w, int h, int c, int color) -> void {
    if (w <= 0 || h <= 0) { return; }
    if (c * 2 > w) { c = w / 2; }
    if (c * 2 > h) { c = h / 2; }
    if (c <= 0) {
        gui_draw_rect(x, y, w, h, color);
        return;
    }
    int r = x + w - 1;
    int b = y + h - 1;
    dsk_line(x + c, y, r - c, y, color);
    dsk_line(r - c, y, r, y + c, color);
    dsk_line(r, y + c, r, b - c, color);
    dsk_line(r, b - c, r - c, b, color);
    dsk_line(r - c, b, x + c, b, color);
    dsk_line(x + c, b, x, b - c, color);
    dsk_line(x, b - c, x, y + c, color);
    dsk_line(x, y + c, x + c, y, color);
}

fn dsk_window_is_scifi(int id) -> int {
    if (id < 0 || id >= win_count) { return 0; }
    int f = WIN_FLAGS[id] / WINF_SCIFI;
    return f - (f / 2) * 2;
}

fn dsk_alloc_pool() -> int {
    W_TYPE = alloc<int>(DSK_MAX_WIDGETS);
    W_X = alloc<int>(DSK_MAX_WIDGETS);
    W_Y = alloc<int>(DSK_MAX_WIDGETS);
    W_W = alloc<int>(DSK_MAX_WIDGETS);
    W_H = alloc<int>(DSK_MAX_WIDGETS);
    W_VAL = alloc<int>(DSK_MAX_WIDGETS);
    W_MIN = alloc<int>(DSK_MAX_WIDGETS);
    W_MAX = alloc<int>(DSK_MAX_WIDGETS);
    W_FLAGS = alloc<int>(DSK_MAX_WIDGETS);
    W_WIN = alloc<int>(DSK_MAX_WIDGETS);
    W_TXTP = alloc<int>(DSK_MAX_WIDGETS);
    W_CARET = alloc<int>(DSK_MAX_WIDGETS);
    W_LBL = alloc<string>(DSK_MAX_WIDGETS);

    WIN_X = alloc<int>(DSK_MAX_WINDOWS);
    WIN_Y = alloc<int>(DSK_MAX_WINDOWS);
    WIN_W = alloc<int>(DSK_MAX_WINDOWS);
    WIN_H = alloc<int>(DSK_MAX_WINDOWS);
    WIN_FLAGS = alloc<int>(DSK_MAX_WINDOWS);
    WIN_WSTART = alloc<int>(DSK_MAX_WINDOWS);
    WIN_WCOUNT = alloc<int>(DSK_MAX_WINDOWS);
    WIN_TITLE = alloc<string>(DSK_MAX_WINDOWS);

    LB_TEXT = alloc<string>(DSK_MAX_ITEMS);
    LB_OWNER = alloc<int>(DSK_MAX_ITEMS);
    DSK_SCRATCH = alloc<char>(768);
    DSK_SCRATCH_IDX = 0;
    DSK_TOAST = alloc<char>(128);
    _zero(DSK_TOAST, 128);
    return 0;
}

// ─── Futuristic Sci-Fi Chamfered Window Parameters ──────────
static int SF_OUT_TOP    = 0x0a141d;
static int SF_OUT_BOTTOM = 0x0c1a24;
static int SF_BG_TOP     = 0x0e1e2a;
static int SF_BG_BOTTOM  = 0x112634;
static int SF_EDGE       = 0x4aaec4;
static int SF_EDGE_DIM   = 0x224455;
static int SF_INNER      = 0x1b3746;
static int SF_TITLE_FG   = 0xddeeff;
static int SF_TITLE_DIM  = 0x8899aa;
static int SF_BUTTON     = 0x77aacc;
static int SF_BUTTON_DIM = 0x446677;
static int SF_CLOSE      = 0xff5533;
static int SF_HOVER      = 0x2b5568;
static int SF_SHEEN      = 0x6fd8ff;
static int SF_GRID_ON    = 1;

static int SF_X = 0;
static int SF_Y = 0;
static int SF_W = 0;
static int SF_H = 0;
static int SF_RIGHT = 0;
static int SF_BOTTOM = 0;
static int SF_CH = 0;
static int SF_BRIDGE = 0;
static int SF_POD = 0;
static int SF_CTRL = 0;
static int SF_FS = 1;
static int SF_SIMPLE = 0;
static int SF_FOCUSED = 1;
static int SF_OUTSIDE = 0;
static string SF_TITLE;

static int SF_A_L = 0;
static int SF_A_R = 0;
static int SF_B_L = 0;
static int SF_B_R = 0;
static int SF_SPLIT = 0;
static int SF_STEP = 10;

fn _sf_title_scale(int w, int h) -> int {
    if (G_GUI_SCALE >= 2) { return 2; }
    return 1;
}

fn _sf_header_h(int w, int h) -> int {
    return 16 * _sf_title_scale(w, h) + 16;
}

fn dsk_scifi_header_h(int w, int h) -> int { return _sf_header_h(w, h); }

fn dsk_scifi_set_palette(int edge, int inner, int sheen, int title_fg) -> void {
    SF_EDGE = edge;
    SF_INNER = inner;
    SF_SHEEN = sheen;
    SF_TITLE_FG = title_fg;
    SF_BUTTON = gui_mix_color(edge, 0xffffff, 80);
    SF_EDGE_DIM = gui_darken(edge, 90);
    SF_BUTTON_DIM = gui_darken(SF_BUTTON, 90);
    dsk_set_accent(edge);
}

fn dsk_scifi_set_theme_preset(int preset) -> void {
    if (preset == 1) {
        dsk_theme_scifi_matrix();
        dsk_scifi_set_palette(0x1edc6e, 0x12381e, 0x50ff90, 0xdcffe6);
        SF_OUT_TOP = 0x040805;
        SF_OUT_BOTTOM = 0x08140c;
        SF_BG_TOP = 0x0a1c10;
        SF_BG_BOTTOM = 0x0f2a18;
    } else if (preset == 2) {
        dsk_theme_scifi_amber();
        dsk_scifi_set_palette(0xf0a01e, 0x462a10, 0xffc850, 0xfff0d2);
        SF_OUT_TOP = 0x080604;
        SF_OUT_BOTTOM = 0x140e06;
        SF_BG_TOP = 0x20160a;
        SF_BG_BOTTOM = 0x2e200e;
    } else if (preset == 3) {
        dsk_theme_scifi_crimson();
        dsk_scifi_set_palette(0xf03246, 0x461018, 0xff6070, 0xffdcdc);
        SF_OUT_TOP = 0x0a0406;
        SF_OUT_BOTTOM = 0x16080c;
        SF_BG_TOP = 0x220c10;
        SF_BG_BOTTOM = 0x301016;
    } else if (preset == 4) {
        dsk_theme_cyberpunk();
        dsk_scifi_set_palette(0x00f0ff, 0x401060, 0xbf00ff, 0xfff0ff);
        SF_OUT_TOP = 0x0f0a19;
        SF_OUT_BOTTOM = 0x181028;
        SF_BG_TOP = 0x201634;
        SF_BG_BOTTOM = 0x2c1e48;
    } else {
        dsk_theme_scifi();
        dsk_scifi_set_palette(0x4aaec4, 0x1b3746, 0x6fd8ff, 0xddeeff);
        SF_OUT_TOP = 0x0a141d;
        SF_OUT_BOTTOM = 0x0c1a24;
        SF_BG_TOP = 0x0e1e2a;
        SF_BG_BOTTOM = 0x112634;
    }
}

fn dsk_scifi_set_grid(int on) -> void {
    SF_GRID_ON = on;
}

fn _dsk_reset(int app_mode) -> void {
    dsk_alloc_pool();
    if (DSK_PENDING_SCIFI == 1) { dsk_theme_scifi(); }
    else { dsk_theme_default(); }
    w_count = 0;
    win_count = 0;
    lb_count = 0;
    DSK_READY = 1;
    DSK_RUNNING = 1;
    DSK_ACTIVE = 0 - 1;
    DSK_DRAG_WIN = 0 - 1;
    DSK_SLIDER = 0 - 1;
    DSK_HOVER = 0 - 1;
    DSK_CLICKED = 0 - 1;
    DSK_FOCUS_WID = 0 - 1;
    DSK_APP_MODE = app_mode;
    DSK_ROOT = 0 - 1;
    DSK_ROOT_CHROME = 0;
    DSK_TASKBAR_ON = 1;
    DSK_HOVER_WIN = 0 - 1;
    DSK_FRAME = 0;
    DSK_WHEEL = 0;
    DSK_TOAST_TTL = 0;
    DSK_SHOW_FPS = 0;
}

fn dsk_init() -> int {
    int err = gui_init();
    if (err != 0) { return err; }
    _dsk_reset(0);
    return 0;
}

fn dsk_init_window(int w, int h, string title) -> int {
    int err = gui_init_window(w, h, title);
    if (err != 0) { return err; }
    _dsk_reset(1);
    // One OS window, one application root window that fills the client area.
    DSK_ROOT = dsk_add_window(title, 0, 0, G_XRES, G_YRES);
    DSK_TASKBAR_ON = 0;

    // Sci-fi windows draw their own chamfered wall. The OS decorations were
    // already disabled before the X11 window was mapped, so no resize flicker.
    if (DSK_PENDING_SCIFI == 1) {
        if (DSK_ROOT >= 0) { WIN_FLAGS[DSK_ROOT] = WIN_FLAGS[DSK_ROOT] + WINF_SCIFI; }
        DSK_ROOT_CHROME = 1;
        if (gui_is_x11() == 1) {
            _x11_set_root_background(0x101820);
            _x11_query_shape();
            _x11_get_workarea();
        }
        dsk_focus_window(DSK_ROOT);
        dsk_on_resize();
        return 0;
    }

    // On X11 the OS already draws a title bar, so the root content must not
    // draw a second one. On framebuffer we draw our own title bar.
    if (gui_is_x11() == 1) { DSK_ROOT_CHROME = 0; gui_set_decorated(1); }
    else { DSK_ROOT_CHROME = 1; }
    return 0;
}

// Single-call application entry: returns the root window handle (or -1).
// Use this instead of calling dsk_init_window() + dsk_add_window().
fn dsk_open(int w, int h, string title) -> int {
    int err = dsk_init_window(w, h, title);
    if (err != 0) { return 0 - 1; }
    return dsk_root();
}

// Single-call application entry for a futuristic sci-fi window.
// The chamfered frame is the true boundary of the client area: it is drawn
// inside the exact buffer bounds, clipped, and repainted over widget overflow.
// ─────────────────────────────────────────────────────────────────────────
// FIX[4]: gui_fill_window_bg — gradient عمودي مقيّد صراحةً داخل حدود نافذة
// wx,wy,ww,wh: إحداثيات وأبعاد النافذة (screen-space).
// color_top/color_bot: ألوان أعلى/أسفل الـ gradient.
// تضمن: لا يخرج أي بكسل عن المستطيل [wx, wy, wx+ww-1, wy+wh-1].
// ─────────────────────────────────────────────────────────────────────────
fn gui_fill_window_bg(int wx, int wy, int ww, int wh, int color_top, int color_bot) -> void {
    if (G_DRAW <= 0 || ww <= 0 || wh <= 0) { return; }
    // clip النافذة بحدود الشاشة
    int x0 = wx; if (x0 < 0) { x0 = 0; }
    int y0 = wy; if (y0 < 0) { y0 = 0; }
    int x1 = wx + ww; if (x1 > G_XRES) { x1 = G_XRES; }
    int y1 = wy + wh; if (y1 > G_YRES) { y1 = G_YRES; }
    int cw = x1 - x0;
    int ch2 = y1 - y0;
    if (cw <= 0 || ch2 <= 0) { return; }

    int r0 = color_top / 65536;
    int g0 = (color_top / 256) - r0 * 256;
    int b0 = color_top - (color_top / 256) * 256;
    int r1 = color_bot / 65536;
    int g1 = (color_bot / 256) - r1 * 256;
    int b1 = color_bot - (color_bot / 256) * 256;

    int row = y0;
    while (row < y1) {
        // t: موضع السطر نسبةً إلى الارتفاع الكلي للنافذة (غير المقصوص) للحصول على لون صحيح
        int t = (row - wy) * 255 / wh;
        if (t < 0) { t = 0; }
        if (t > 255) { t = 255; }
        int r = r0 + (r1 - r0) * t / 255;
        int g = g0 + (g1 - g0) * t / 255;
        int b = b0 + (b1 - b0) * t / 255;
        int col = r * 65536 + g * 256 + b;
        // gui_fill_rect مضمونة بـ clip ضمنية — لكن نمرر x0,cw للوضوح
        gui_fill_rect(x0, row, cw, 1, col);
        row = row + 1;
    }

    // FIX[5]: وضع إطار تشخيصي (magenta) عند G_GUI_DEBUG=1
    // تنبيه: نرسم الأضلاع مباشرةً بـ _gui_put_pixel_fast بدل gui_draw_rect
    // لتجنب التكرار اللانهائي (gui_fill_rect → gui_draw_rect → gui_fill_rect)
    if (G_GUI_DEBUG == 1) {
        G_GUI_DEBUG = 0;   // حارس: نعطّل الـ debug مؤقتاً أثناء رسم الإطار
        gui_draw_rect(x0, y0, cw, ch2, gui_rgb(255, 0, 255));
        G_GUI_DEBUG = 1;   // نعيد تفعيله بعد انتهاء رسم الإطار
    }
}

// ─────────────────────────────────────────────────────────────────────────
// FIX[5]: gui_dbg_draw_rect_outline — إطار تشخيصي بلون صارخ
// يستخدم للكشف البصري عن حدود الرسم وكشف overflow.
// color: عادةً magenta = gui_rgb(255,0,255). مجمّدة 2px.
// ─────────────────────────────────────────────────────────────────────────
fn gui_dbg_draw_rect_outline(int x, int y, int w, int h, int color) -> void {
    if (w <= 0 || h <= 0) { return; }
    // الإطار الخارجي
    gui_draw_rect(x, y, w, h, color);
    // إطار داخلي بـ 1px للوضوح على الخلفيات الداكنة
    if (w > 2 && h > 2) {
        int inner = gui_mix_color(color, gui_rgb(255, 255, 255), 100);
        gui_draw_rect(x + 1, y + 1, w - 2, h - 2, inner);
    }
}

fn dsk_open_scifi(int w, int h, string title) -> int {
    DSK_PENDING_SCIFI = 1;
    G_X11_HIDE_DECOR = 1;
    int err = dsk_init_window(w, h, title);
    DSK_PENDING_SCIFI = 0;
    G_X11_HIDE_DECOR = 0;
    if (err != 0) { return 0 - 1; }
    return dsk_root();
}

// Explicit, readable alias for single-window applications.
fn dsk_init_app(int w, int h, string title) -> int {
    return dsk_init_window(w, h, title);
}

fn dsk_root_chrome() -> int { return DSK_ROOT_CHROME; }

// on=0: rely on the OS title bar (no internal bar). on=1: hide OS decorations
// and draw the professional internal title bar instead.
fn dsk_set_root_chrome(int on) -> void {
    if (DSK_APP_MODE != 1) { return; }
    DSK_ROOT_CHROME = on;
    if (gui_is_x11() == 1) {
        if (on == 1) { gui_set_decorated(0); }
        else { gui_set_decorated(1); }
    }
    dsk_on_resize();
}

// Y coordinate where root content begins (0 without internal chrome).
fn dsk_content_top() -> int {
    if (DSK_APP_MODE == 1 && DSK_ROOT >= 0 && DSK_ROOT < win_count) {
        if (dsk_window_is_scifi(DSK_ROOT) == 1) {
            return _sf_header_h(WIN_W[DSK_ROOT], WIN_H[DSK_ROOT]) + 12;
        }
        if (DSK_ROOT_CHROME == 0) { return 0; }
    }
    return DSK_TITLE_H;
}

fn dsk_window_content_top(int id) -> int {
    if (id < 0 || id >= win_count) { return 0; }
    if (dsk_window_is_scifi(id) == 1) {
        return _sf_header_h(WIN_W[id], WIN_H[id]) + 12;
    }
    return DSK_TITLE_H + 4;
}

fn dsk_window_content_left(int id) -> int {
    if (id < 0 || id >= win_count) { return 0; }
    if (dsk_window_is_scifi(id) == 1) {
        return 20;
    }
    return DSK_PAD;
}

fn dsk_window_content_w(int id) -> int {
    if (id < 0 || id >= win_count) { return 0; }
    if (dsk_window_is_scifi(id) == 1) {
        return WIN_W[id] - 40;
    }
    return WIN_W[id] - DSK_PAD * 2;
}

fn dsk_window_content_h(int id) -> int {
    if (id < 0 || id >= win_count) { return 0; }
    int top = dsk_window_content_top(id);
    int bot = 14;
    if (dsk_window_is_scifi(id) == 1) { bot = 20; }
    return WIN_H[id] - top - bot;
}

fn dsk_init_framebuffer() -> int {
    int err = gui_init_framebuffer();
    if (err != 0) { return err; }
    _dsk_reset(0);
    return 0;
}

fn dsk_shutdown() -> void {
    gui_shutdown();
    DSK_READY = 0;
    DSK_RUNNING = 0;
}

fn dsk_stop() -> void { DSK_RUNNING = 0; }
fn dsk_running() -> int { return DSK_RUNNING; }
fn dsk_screen_w() -> int { return G_XRES; }
fn dsk_screen_h() -> int { return G_YRES; }
fn dsk_root() -> int { return DSK_ROOT; }
fn dsk_app_mode() -> int { return DSK_APP_MODE; }

fn dsk_set_app_mode(int on) -> void {
    if (on == 1) { DSK_APP_MODE = 1; DSK_TASKBAR_ON = 0; }
    else { DSK_APP_MODE = 0; }
    dsk_on_resize();
}

fn dsk_set_taskbar(int on) -> void { DSK_TASKBAR_ON = on; }
fn dsk_taskbar_visible() -> int { return DSK_TASKBAR_ON; }

// Reflow windows after the OS window is resized.
fn dsk_on_resize() -> void {
    if (DSK_APP_MODE == 1 && DSK_ROOT >= 0 && DSK_ROOT < win_count) {
        WIN_X[DSK_ROOT] = 0;
        WIN_Y[DSK_ROOT] = 0;
        WIN_W[DSK_ROOT] = G_XRES;
        WIN_H[DSK_ROOT] = G_YRES;
    } else {
        int i = 0;
        while (i < win_count) {
            if (WIN_X[i] + WIN_W[i] > G_XRES) { WIN_X[i] = G_XRES - WIN_W[i]; }
            if (WIN_Y[i] + WIN_H[i] > G_YRES) { WIN_Y[i] = G_YRES - WIN_H[i]; }
            if (WIN_X[i] < 0) { WIN_X[i] = 0; }
            if (WIN_Y[i] < 0) { WIN_Y[i] = 0; }
            i = i + 1;
        }
    }
    dsk_draw_all();
}

fn dsk_add_window(string title, int x, int y, int w, int h) -> int {
    if (win_count >= DSK_MAX_WINDOWS) { return 0 - 1; }
    // In app mode the first added window reuses the full-screen root window.
    if (DSK_APP_MODE == 1 && DSK_ROOT >= 0 && win_count == 1 && WIN_WCOUNT[DSK_ROOT] == 0) {
        WIN_TITLE[DSK_ROOT] = title;
        WIN_X[DSK_ROOT] = 0;
        WIN_Y[DSK_ROOT] = 0;
        WIN_W[DSK_ROOT] = G_XRES;
        WIN_H[DSK_ROOT] = G_YRES;
        dsk_focus_window(DSK_ROOT);
        return DSK_ROOT;
    }
    int id = win_count;
    WIN_X[id] = x;
    WIN_Y[id] = y;
    WIN_W[id] = w;
    WIN_H[id] = h;
    WIN_FLAGS[id] = WINF_VISIBLE;
    WIN_WSTART[id] = w_count;
    WIN_WCOUNT[id] = 0;
    WIN_TITLE[id] = title;
    win_count = win_count + 1;
    DSK_ACTIVE = id;
    if (DSK_APP_MODE == 1 && DSK_ROOT < 0) {
        DSK_ROOT = id;
        WIN_X[id] = 0;
        WIN_Y[id] = 0;
        WIN_W[id] = G_XRES;
        WIN_H[id] = G_YRES;
    }
    return id;
}

// Creates a futuristic sci-fi chamfered window
fn dsk_add_scifi_window(string title, int x, int y, int w, int h) -> int {
    int id = dsk_add_window(title, x, y, w, h);
    if (id >= 0) {
        WIN_FLAGS[id] = WIN_FLAGS[id] + WINF_SCIFI;
    }
    return id;
}

fn dsk_focus_window(int id) -> void {
    if (id < 0 || id >= win_count) { return; }
    int i = 0;
    while (i < win_count) {
        WIN_FLAGS[i] = WIN_FLAGS[i] - (WIN_FLAGS[i] / 2) * 2 + (WIN_FLAGS[i] / 4) * 4;
        i = i + 1;
    }
    WIN_FLAGS[id] = WIN_FLAGS[id] + WINF_FOCUS;
    DSK_ACTIVE = id;
}

fn dsk_window_visible(int id) -> int {
    return WIN_FLAGS[id] - (WIN_FLAGS[id] / 2) * 2;
}

fn dsk_toggle_window(int id) -> void {
    if (dsk_window_visible(id) == 1) {
        WIN_FLAGS[id] = WIN_FLAGS[id] - 1;
    } else {
        WIN_FLAGS[id] = WIN_FLAGS[id] + 1;
        dsk_focus_window(id);
    }
}

fn dsk_maximize_window(int id) -> void {
    if (id < 0 || id >= win_count) { return; }
    if (DSK_APP_MODE == 1 && id == DSK_ROOT) { return; }
    int tbh = 0;
    if (DSK_TASKBAR_ON == 1 && G_YRES >= 360) { tbh = dsk_taskbar_h(); }
    if (WIN_X[id] == 8 && WIN_Y[id] == 8 && WIN_W[id] == G_XRES - 16) {
        WIN_X[id] = 30;
        WIN_Y[id] = 20;
        WIN_W[id] = 740;
        if (WIN_W[id] > G_XRES - 40) { WIN_W[id] = G_XRES - 40; }
        WIN_H[id] = 480;
        if (WIN_H[id] > G_YRES - tbh - 30) { WIN_H[id] = G_YRES - tbh - 30; }
    } else {
        WIN_X[id] = 8;
        WIN_Y[id] = 8;
        WIN_W[id] = G_XRES - 16;
        WIN_H[id] = G_YRES - tbh - 16;
    }
    dsk_draw_all();
}

fn dsk_add_widget(int win, int type, int x, int y, int w, int h, string label, int val, int vmin, int vmax) -> int {
    if (win < 0 || win >= win_count) { return 0 - 1; }
    if (w_count >= DSK_MAX_WIDGETS) { return 0 - 1; }
    int id = w_count;
    W_TYPE[id] = type;
    W_X[id] = x;
    W_Y[id] = y;
    W_W[id] = w;
    W_H[id] = h;
    W_VAL[id] = val;
    W_MIN[id] = vmin;
    W_MAX[id] = vmax;
    W_FLAGS[id] = WF_ENABLED;
    W_WIN[id] = win;
    W_LBL[id] = label;
    W_TXTP[id] = 0;
    W_CARET[id] = 0;
    if (type == WT_INPUT) {
        char* tb = alloc<char>(DSK_INPUT_CAP);
        _zero(tb, DSK_INPUT_CAP);
        _str_copy(tb, label, DSK_INPUT_CAP);
        W_TXTP[id] = cast<int>(tb);
        W_CARET[id] = _str_len(label);
    }
    w_count = w_count + 1;
    WIN_WCOUNT[win] = WIN_WCOUNT[win] + 1;
    return id;
}

fn dsk_widget_val(int id) -> int { if (id < 0) { return 0; } return W_VAL[id]; }
fn dsk_widget_set(int id, int val) -> void {
    if (id < 0) { return; }
    if (val < W_MIN[id] && W_MAX[id] > W_MIN[id]) { val = W_MIN[id]; }
    if (val > W_MAX[id] && W_MAX[id] > W_MIN[id]) { val = W_MAX[id]; }
    W_VAL[id] = val;
}
fn dsk_widget_on(int id) -> int { if (id < 0) { return 0; } return W_VAL[id]; }
fn dsk_widget_toggle(int id) -> void { if (id >= 0) { W_VAL[id] = 1 - W_VAL[id]; } }
fn dsk_widget_label(int id) -> string { if (id < 0) { return ""; } return W_LBL[id]; }
fn dsk_widget_set_label(int id, string s) -> void {
    if (id < 0) { return; }
    W_LBL[id] = s;
    if (W_TYPE[id] == WT_INPUT && W_TXTP[id] != 0) {
        char* tb = cast<char*>(W_TXTP[id]);
        _str_copy(tb, s, DSK_INPUT_CAP);
        W_CARET[id] = _str_len(s);
    }
}
fn dsk_widget_type(int id) -> int { if (id < 0) { return WT_NONE; } return W_TYPE[id]; }

// ─── Editable text helpers ───────────────────────────────
fn dsk_widget_text(int id) -> string {
    if (id < 0) { return ""; }
    if (W_TYPE[id] == WT_INPUT && W_TXTP[id] != 0) { return cast<string>(cast<char*>(W_TXTP[id])); }
    return W_LBL[id];
}
fn dsk_widget_set_text(int id, string s) -> void {
    if (id < 0) { return; }
    if (W_TYPE[id] == WT_INPUT && W_TXTP[id] != 0) {
        char* tb = cast<char*>(W_TXTP[id]);
        _str_copy(tb, s, DSK_INPUT_CAP);
        W_CARET[id] = _str_len(s);
    } else {
        W_LBL[id] = s;
    }
}
fn dsk_widget_clear_text(int id) -> void { dsk_widget_set_text(id, ""); }
fn dsk_widget_caret(int id) -> int { if (id < 0) { return 0; } return W_CARET[id]; }

fn dsk_widget_visible(int id) -> int {
    if (id < 0) { return 0; }
    return 1 - dsk_widget_has_flag(id, WF_HIDDEN);
}
fn dsk_widget_enabled(int id) -> int {
    if (id < 0) { return 0; }
    return dsk_widget_has_flag(id, WF_ENABLED);
}
fn dsk_widget_show(int id) -> void { if (id >= 0) { dsk_set_flag(id, WF_HIDDEN, 0); } }
fn dsk_widget_hide(int id) -> void { if (id >= 0) { dsk_set_flag(id, WF_HIDDEN, 1); } }
fn dsk_widget_set_enabled(int id, int on) -> void { if (id >= 0) { dsk_set_flag(id, WF_ENABLED, on); } }

fn dsk_widget_move(int id, int x, int y) -> void {
    if (id < 0) { return; }
    W_X[id] = x; W_Y[id] = y;
}
fn dsk_widget_resize(int id, int w, int h) -> void {
    if (id < 0) { return; }
    W_W[id] = w; W_H[id] = h;
}
fn dsk_widget_set_range(int id, int vmin, int vmax) -> void {
    if (id < 0) { return; }
    W_MIN[id] = vmin;
    W_MAX[id] = vmax;
}
fn dsk_widget_changed(int id) -> int {
    if (id < 0) { return 0; }
    return dsk_widget_has_flag(id, WF_CHANGED);
}
fn dsk_widget_clear_changed(int id) -> void { if (id >= 0) { dsk_set_flag(id, WF_CHANGED, 0); } }

fn dsk_focus_widget(int id) -> void {
    if (id < 0 || id >= w_count) { return; }
    if (W_TYPE[id] != WT_INPUT) { return; }
    if (DSK_FOCUS_WID >= 0 && DSK_FOCUS_WID != id) { dsk_set_flag(DSK_FOCUS_WID, WF_FOCUS, 0); }
    DSK_FOCUS_WID = id;
    dsk_set_flag(id, WF_FOCUS, 1);
}
fn dsk_focused_widget() -> int { return DSK_FOCUS_WID; }
fn dsk_clear_focus() -> void {
    if (DSK_FOCUS_WID >= 0) { dsk_set_flag(DSK_FOCUS_WID, WF_FOCUS, 0); }
    DSK_FOCUS_WID = 0 - 1;
}

fn dsk_window_x(int id) -> int { return WIN_X[id]; }
fn dsk_window_y(int id) -> int { return WIN_Y[id]; }
fn dsk_window_w(int id) -> int { return WIN_W[id]; }
fn dsk_window_h(int id) -> int { return WIN_H[id]; }
fn dsk_window_widget(int id) -> int { return WIN_WSTART[id]; }
fn dsk_window_widget_count(int id) -> int { return WIN_WCOUNT[id]; }
fn dsk_window_title(int id) -> string { return WIN_TITLE[id]; }
fn dsk_window_focused(int id) -> int {
    if (id < 0) { return 0; }
    return (WIN_FLAGS[id] / 2) - (WIN_FLAGS[id] / 4) * 2;
}
fn dsk_active() -> int { return DSK_ACTIVE; }

fn dsk_window_set_title(int id, string title) -> void {
    if (id < 0 || id >= win_count) { return; }
    WIN_TITLE[id] = title;
}
fn dsk_window_move(int id, int x, int y) -> void {
    if (id < 0 || id >= win_count) { return; }
    WIN_X[id] = x; WIN_Y[id] = y;
}
fn dsk_window_resize(int id, int w, int h) -> void {
    if (id < 0 || id >= win_count) { return; }
    WIN_W[id] = w; WIN_H[id] = h;
}
fn dsk_window_center(int id) -> void {
    if (id < 0 || id >= win_count) { return; }
    WIN_X[id] = (G_XRES - WIN_W[id]) / 2;
    WIN_Y[id] = (G_YRES - WIN_H[id]) / 2;
    if (WIN_Y[id] < 0) { WIN_Y[id] = 0; }
}
fn dsk_window_show(int id) -> void {
    if (id < 0 || id >= win_count) { return; }
    WIN_FLAGS[id] = WIN_FLAGS[id] - (WIN_FLAGS[id] / 2) * 2 + 1;
    dsk_focus_window(id);
}
fn dsk_window_hide(int id) -> void {
    if (id < 0 || id >= win_count) { return; }
    WIN_FLAGS[id] = WIN_FLAGS[id] - (WIN_FLAGS[id] / 2) * 2;
}

// ─── Convenience widget builders ─────────────────────────
fn dsk_label(int win, int x, int y, int w, int h, string text) -> int {
    return dsk_add_widget(win, WT_LABEL, x, y, w, h, text, 0, 0, 0);
}
fn dsk_button(int win, int x, int y, int w, int h, string text) -> int {
    return dsk_add_widget(win, WT_BUTTON, x, y, w, h, text, 0, 0, 0);
}
fn dsk_checkbox(int win, int x, int y, int w, int h, string text, int on) -> int {
    return dsk_add_widget(win, WT_CHECKBOX, x, y, w, h, text, on, 0, 1);
}
fn dsk_switch(int win, int x, int y, string text, int on) -> int {
    return dsk_add_widget(win, WT_SWITCH, x, y, 44, 22, text, on, 0, 1);
}
fn dsk_slider(int win, int x, int y, int w, int h, int val, int vmin, int vmax) -> int {
    return dsk_add_widget(win, WT_SLIDER, x, y, w, h, "", val, vmin, vmax);
}
fn dsk_progress(int win, int x, int y, int w, int h, int val, int vmax) -> int {
    return dsk_add_widget(win, WT_PROGRESS, x, y, w, h, "", val, 0, vmax);
}
fn dsk_textbox(int win, int x, int y, int w, int h, string text) -> int {
    return dsk_add_widget(win, WT_TEXTBOX, x, y, w, h, text, 0, 0, 0);
}
fn dsk_input(int win, int x, int y, int w, int h, string text) -> int {
    return dsk_add_widget(win, WT_INPUT, x, y, w, h, text, 0, 0, 0);
}
fn dsk_listbox(int win, int x, int y, int w, int h) -> int {
    return dsk_add_widget(win, WT_LISTBOX, x, y, w, h, "", 0, 0, 0);
}
fn dsk_badge(int win, int x, int y, int w, int h, string text, int kind) -> int {
    return dsk_add_widget(win, WT_BADGE, x, y, w, h, text, kind, 0, 3);
}
fn dsk_separator(int win, int x, int y, int w) -> int {
    return dsk_add_widget(win, WT_SEPARATOR, x, y, w, 1, "", 0, 0, 0);
}
fn dsk_card(int win, int x, int y, int w, int h) -> int {
    return dsk_add_widget(win, WT_CARD, x, y, w, h, "", 0, 0, 0);
}
fn dsk_spinner(int win, int x, int y, int size) -> int {
    return dsk_add_widget(win, WT_SPINNER, x, y, size, size, "", 0, 0, 0);
}
fn dsk_tabs(int win, int x, int y, int w, int h, string labels, int active) -> int {
    return dsk_add_widget(win, WT_TABS, x, y, w, h, labels, active, 0, 0);
}
fn dsk_scifi_gauge(int win, int x, int y, int w, int h, string label, int val, int vmax) -> int {
    return dsk_add_widget(win, WT_GAUGE, x, y, w, h, label, val, 0, vmax);
}
fn dsk_scifi_panel(int win, int x, int y, int w, int h, string title) -> int {
    return dsk_add_widget(win, WT_CARD, x, y, w, h, title, 0, 0, 0);
}

fn dsk_add_list_item(int box, string text) -> int {
    if (box < 0 || box >= w_count || W_TYPE[box] != WT_LISTBOX) { return 0 - 1; }
    if (lb_count >= DSK_MAX_ITEMS) { return 0 - 1; }
    int id = lb_count;
    LB_TEXT[id] = text;
    LB_OWNER[id] = box;
    lb_count = lb_count + 1;
    return id;
}

fn dsk_list_count(int box) -> int {
    int i = 0;
    int n = 0;
    while (i < lb_count) {
        if (LB_OWNER[i] == box) { n = n + 1; }
        i = i + 1;
    }
    return n;
}

fn dsk_list_item(int box, int index) -> string {
    int i = 0;
    int n = 0;
    while (i < lb_count) {
        if (LB_OWNER[i] == box) {
            if (n == index) { return LB_TEXT[i]; }
            n = n + 1;
        }
        i = i + 1;
    }
    return "";
}

fn dsk_list_clear(int box) -> void {
    int i = 0;
    while (i < lb_count) {
        if (LB_OWNER[i] == box) { LB_OWNER[i] = 0 - 1; }
        i = i + 1;
    }
    W_VAL[box] = 0;
    W_CARET[box] = 0;
}

fn dsk_list_selected(int box) -> int { return W_VAL[box]; }
fn dsk_list_select(int box, int index) -> void {
    if (index >= 0 && index < dsk_list_count(box)) { W_VAL[box] = index; }
}

fn dsk_screen_x(int wid) -> int { return WIN_X[W_WIN[wid]] + W_X[wid]; }
fn dsk_screen_y(int wid) -> int { return WIN_Y[W_WIN[wid]] + W_Y[wid]; }

fn dsk_widget_hit(int wid, int mx, int my) -> int {
    int sx = dsk_screen_x(wid);
    int sy = dsk_screen_y(wid);
    if (mx < sx) { return 0; }
    if (mx >= sx + W_W[wid]) { return 0; }
    if (my < sy) { return 0; }
    if (my >= sy + W_H[wid]) { return 0; }
    return 1;
}

// ─── Modern Widget Renderers ─────────────────────────────
fn _tab_count(string s) -> int {
    char* p = cast<char*>(s);
    int i = 0;
    int n = 1;
    while (_byte_val(*(p + i)) != 0) {
        if (_byte_val(*(p + i)) == 124) { n = n + 1; }
        i = i + 1;
    }
    return n;
}

fn _tab_start(string s, int idx) -> int {
    char* p = cast<char*>(s);
    int i = 0;
    int n = 0;
    while (_byte_val(*(p + i)) != 0) {
        if (n == idx) { return i; }
        if (_byte_val(*(p + i)) == 124) { n = n + 1; }
        i = i + 1;
    }
    return i;
}

fn _tab_len(string s, int idx) -> int {
    char* p = cast<char*>(s);
    int start = _tab_start(s, idx);
    int i = start;
    while (_byte_val(*(p + i)) != 0 && _byte_val(*(p + i)) != 124) { i = i + 1; }
    return i - start;
}

fn _draw_slice(int x, int y, string s, int start, int len, int fg, int bg, int maxw) -> void {
    char* p = cast<char*>(s);
    int i = 0;
    int cx = x;
    while (i < len) {
        int ch = _byte_val(*(p + start + i));
        if (ch < 32 || ch > 126) { ch = 32; }
        if (cx + 8 * G_GUI_SCALE > x + maxw) { return; }
        gui_draw_char(cx, y, ch, fg, bg, G_GUI_SCALE);
        cx = cx + 8 * G_GUI_SCALE;
        i = i + 1;
    }
}

fn _draw_slice_fg(int x, int y, string s, int start, int len, int fg, int maxw) -> void {
    char* p = cast<char*>(s);
    int i = 0;
    int cx = x;
    while (i < len) {
        int ch = _byte_val(*(p + start + i));
        if (ch < 32 || ch > 126) { ch = 32; }
        if (cx + 8 * G_GUI_SCALE > x + maxw) { return; }
        gui_draw_char_fg(cx, y, ch, fg, 255);
        cx = cx + 8 * G_GUI_SCALE;
        i = i + 1;
    }
}

fn dsk_draw_label(int id) -> void {
    int win = W_WIN[id];
    int fg = TH_TEXT;
    if (dsk_widget_has_flag(id, WF_ENABLED) == 0) { fg = TH_DISABLED; }
    if (dsk_window_is_scifi(win) == 1) {
        dsk_text_clip_fg(dsk_screen_x(id), dsk_screen_y(id), W_LBL[id], fg, W_W[id]);
        return;
    }
    dsk_text_clip(dsk_screen_x(id), dsk_screen_y(id), W_LBL[id], fg, TH_PANEL, W_W[id]);
}

fn dsk_draw_button(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int enabled = dsk_widget_has_flag(id, WF_ENABLED);

    if (dsk_window_is_scifi(win) == 1) {
        int ch = 6;
        if (ch * 2 > W_H[id]) { ch = W_H[id] / 3; }
        int bg = SF_INNER;
        int fg = SF_TITLE_FG;
        int border = SF_EDGE_DIM;
        if (enabled == 0) {
            fg = SF_EDGE_DIM;
            bg = SF_BG_TOP;
            border = SF_BG_TOP;
        } else if (dsk_widget_has_flag(id, WF_PRESSED) == 1) {
            bg = SF_EDGE;
            fg = 0x06141d;
            border = 0xffffff;
        } else if (dsk_widget_has_flag(id, WF_HOVER) == 1) {
            bg = SF_HOVER;
            fg = 0xffffff;
            border = SF_EDGE;
        }
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], ch, bg);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], ch, border);
        if (enabled == 1 && W_W[id] >= 40 && W_H[id] >= 18) {
            dsk_line(sx + ch + 3, sy + 2, sx + ch + 9, sy + 2, border);
            dsk_line(sx + W_W[id] - ch - 10, sy + W_H[id] - 3, sx + W_W[id] - ch - 4, sy + W_H[id] - 3, border);
        }
        dsk_text_center_fg(sx, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_W[id], W_LBL[id], fg);
        return;
    }

    int bg = TH_BTN;
    int fg = TH_BTN_FG;
    int border = TH_BORDER;
    if (enabled == 0) {
        fg = TH_DISABLED;
    } else if (dsk_widget_has_flag(id, WF_PRESSED) == 1) {
        bg = TH_ACCENT;
        fg = TH_ACCENT_FG;
        border = TH_ACCENT;
    } else if (dsk_widget_has_flag(id, WF_HOVER) == 1) {
        bg = TH_BTN_HOVER;
        border = TH_ACCENT;
    }
    int shadow_off = 2;
    if (dsk_widget_has_flag(id, WF_PRESSED) == 1) { shadow_off = 0; }
    gui_fill_rounded_rect_alpha(sx, sy + shadow_off, W_W[id], W_H[id], DSK_RADIUS, TH_SHADOW, 45);
    int top = bg;
    if (enabled == 1 && dsk_widget_has_flag(id, WF_PRESSED) == 0) { top = gui_lighten(bg, 16); }
    gui_fill_rounded_gradient_v(sx, sy, W_W[id], W_H[id], DSK_RADIUS, top, bg);
    gui_draw_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, border);
    dsk_text_center_fg(sx, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_W[id], W_LBL[id], fg);
}

fn dsk_draw_checkbox(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int fg = TH_TEXT;
    if (dsk_widget_has_flag(id, WF_ENABLED) == 0) { fg = TH_DISABLED; }

    if (dsk_window_is_scifi(win) == 1) {
        int box_col = SF_INNER;
        int border = SF_EDGE_DIM;
        if (dsk_widget_has_flag(id, WF_HOVER) == 1) { border = SF_EDGE; }
        gui_fill_chamfered_rect(sx, sy + 2, 18, 18, 4, box_col);
        gui_draw_chamfered_rect(sx, sy + 2, 18, 18, 4, border);
        if (W_VAL[id] == 1) {
            gui_fill_chamfered_rect(sx + 3, sy + 5, 12, 12, 3, SF_EDGE);
            dsk_line(sx + 5, sy + 11, sx + 8, sy + 14, 0x06141d);
            dsk_line(sx + 8, sy + 14, sx + 13, sy + 8, 0x06141d);
        }
        dsk_text_clip_fg(sx + 26, sy + 3, W_LBL[id], fg, W_W[id] - 26);
        return;
    }

    gui_fill_rounded_rect(sx, sy + 2, 18, 18, 4, TH_INPUT_BG);
    gui_draw_rounded_rect(sx, sy + 2, 18, 18, 4, TH_BORDER);
    if (W_VAL[id] == 1) {
        gui_fill_rounded_rect(sx + 3, sy + 5, 12, 12, 3, TH_ACCENT);
    }
    dsk_text_clip(sx + 26, sy + 3, W_LBL[id], fg, TH_PANEL, W_W[id] - 26);
}

// Modern toggle switch
fn dsk_draw_switch(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int sw = 44;
    int sh = 22;
    int fg = TH_TEXT;
    if (dsk_widget_has_flag(id, WF_ENABLED) == 0) { fg = TH_DISABLED; }

    if (dsk_window_is_scifi(win) == 1) {
        int sbg = SF_BG_TOP;
        int sborder = SF_EDGE_DIM;
        int sled = SF_EDGE_DIM;
        if (W_VAL[id] == 1) {
            sbg = SF_INNER;
            sborder = SF_EDGE;
            sled = SF_EDGE;
        }
        gui_fill_chamfered_rect(sx, sy, sw, sh, 5, sbg);
        gui_draw_chamfered_rect(sx, sy, sw, sh, 5, sborder);
        int kx = sx + 3;
        if (W_VAL[id] == 1) { kx = sx + sw - 19; }
        gui_fill_chamfered_rect(kx, sy + 3, 16, sh - 6, 3, sled);
        if (_str_len(W_LBL[id]) > 0) {
            dsk_text_clip_fg(sx + sw + 10, sy + 3, W_LBL[id], fg, W_W[id] - sw - 10);
        }
        return;
    }

    int bg = TH_BORDER;
    if (W_VAL[id] == 1) { bg = TH_SUCCESS; }
    gui_fill_rounded_rect(sx, sy, sw, sh, sh / 2, bg);
    gui_draw_rounded_rect(sx, sy, sw, sh, sh / 2, TH_BORDER);
    int kx = sx + 2;
    if (W_VAL[id] == 1) { kx = sx + sw - 20; }
    gui_fill_circle(kx + 9, sy + 11, 7, gui_rgb(255, 255, 255));
    if (_str_len(W_LBL[id]) > 0) {
        dsk_text_clip(sx + sw + 10, sy + 3, W_LBL[id], fg, TH_PANEL, W_W[id] - sw - 10);
    }
}

// Status Badge / Tag (0 info, 1 success, 2 danger, 3 warning)
fn dsk_draw_badge(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];

    if (dsk_window_is_scifi(win) == 1) {
        int bg = SF_BG_TOP;
        int border = SF_EDGE;
        int fg = SF_TITLE_FG;
        if (W_VAL[id] == 1) { border = TH_SUCCESS; fg = TH_SUCCESS; }
        else if (W_VAL[id] == 2) { border = TH_DANGER; fg = TH_DANGER; }
        else if (W_VAL[id] == 3) { border = TH_WARNING; fg = TH_WARNING; }
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], 5, bg);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], 5, border);
        gui_fill_circle(sx + 8, sy + W_H[id] / 2, 3, border);
        dsk_text_clip_fg(sx + 16, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_LBL[id], fg, W_W[id] - 20);
        return;
    }

    int bg = TH_INFO;
    int fg = TH_ACCENT_FG;
    if (W_VAL[id] == 1) { bg = TH_SUCCESS; }
    else if (W_VAL[id] == 2) { bg = TH_DANGER; }
    else if (W_VAL[id] == 3) { bg = TH_WARNING; fg = TH_TEXT; }
    gui_fill_rounded_rect(sx, sy, W_W[id], W_H[id], W_H[id] / 2, bg);
    dsk_text_center(sx, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_W[id], W_LBL[id], fg, bg);
}

// Decorative Horizontal Separator
fn dsk_draw_separator(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    if (dsk_window_is_scifi(win) == 1) {
        int mid = sx + W_W[id] / 2;
        dsk_line(sx, sy, mid - 10, sy, SF_INNER);
        dsk_line(mid + 10, sy, sx + W_W[id], sy, SF_INNER);
        gui_fill_chamfered_rect(mid - 5, sy - 2, 10, 5, 2, SF_EDGE);
        return;
    }
    dsk_hline(sx, sy, W_W[id], TH_DIVIDER);
}

fn dsk_draw_slider(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int track_y = sy + W_H[id] / 2;
    int accent = TH_ACCENT;
    if (dsk_widget_has_flag(id, WF_ENABLED) == 0) { accent = TH_DISABLED; }

    if (dsk_window_is_scifi(win) == 1) {
        int track_bg = SF_BG_TOP;
        int track_border = SF_INNER;
        gui_fill_chamfered_rect(sx, track_y - 4, W_W[id], 8, 2, track_bg);
        gui_draw_chamfered_rect(sx, track_y - 4, W_W[id], 8, 2, track_border);
        int span = W_W[id] - 16;
        int rng = W_MAX[id] - W_MIN[id];
        int knob = 0;
        if (rng > 0) {
            knob = (W_VAL[id] - W_MIN[id]) * span / rng;
            if (knob < 0) { knob = 0; }
            if (knob > span) { knob = span; }
        }
        if (knob > 0) {
            gui_fill_rect(sx + 2, track_y - 2, knob + 6, 4, SF_EDGE);
        }
        int kx = sx + 8 + knob;
        gui_fill_chamfered_rect(kx - 6, track_y - 8, 12, 16, 4, SF_EDGE);
        gui_draw_chamfered_rect(kx - 6, track_y - 8, 12, 16, 4, 0xffffff);
        dsk_line(kx, track_y - 5, kx, track_y + 5, 0x06141d);
        return;
    }

    gui_fill_rounded_rect(sx, track_y - 3, W_W[id], 6, 3, TH_BTN);
    int span = W_W[id] - 16;
    int rng = W_MAX[id] - W_MIN[id];
    int knob = 0;
    if (rng > 0) {
        knob = (W_VAL[id] - W_MIN[id]) * span / rng;
        if (knob < 0) { knob = 0; }
        if (knob > span) { knob = span; }
    }
    gui_fill_rounded_rect(sx, track_y - 3, knob + 8, 6, 3, accent);
    gui_fill_circle(sx + 8 + knob, track_y, 8, TH_TITLE);
    gui_fill_circle(sx + 8 + knob, track_y, 4, gui_rgb(255, 255, 255));
}

fn dsk_draw_progress(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int accent = TH_ACCENT;
    if (dsk_widget_has_flag(id, WF_ENABLED) == 0) { accent = TH_DISABLED; }

    if (dsk_window_is_scifi(win) == 1) {
        int bg = SF_BG_TOP;
        int border = SF_EDGE_DIM;
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, bg);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, border);
        int vmax = W_MAX[id];
        if (vmax <= 0) { vmax = 100; }
        int fill_w = (W_W[id] - 6) * W_VAL[id] / vmax;
        if (fill_w < 0) { fill_w = 0; }
        if (fill_w > W_W[id] - 6) { fill_w = W_W[id] - 6; }
        int cell_w = 6;
        int cell_gap = 2;
        int step = cell_w + cell_gap;
        int cur_x = sx + 3;
        int end_x = cur_x + fill_w;
        while (cur_x + cell_w <= end_x) {
            gui_fill_chamfered_rect(cur_x, sy + 3, cell_w, W_H[id] - 6, 1, SF_EDGE);
            cur_x = cur_x + step;
        }
        if (cur_x < end_x) {
            gui_fill_chamfered_rect(cur_x, sy + 3, end_x - cur_x, W_H[id] - 6, 1, SF_EDGE);
        }
        return;
    }

    gui_fill_rounded_rect(sx, sy, W_W[id], W_H[id], 4, TH_BTN);
    int vmax = W_MAX[id];
    if (vmax <= 0) { vmax = 100; }
    int fill_w = W_W[id] * W_VAL[id] / vmax;
    if (fill_w < 0) { fill_w = 0; }
    if (fill_w > W_W[id]) { fill_w = W_W[id]; }
    if (fill_w > 0) {
        gui_fill_gradient_h(sx, sy, fill_w, W_H[id], accent, accent + 0x152020);
    }
    gui_draw_rounded_rect(sx, sy, W_W[id], W_H[id], 4, TH_BORDER);
}

fn dsk_draw_textbox(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    if (dsk_window_is_scifi(win) == 1) {
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, SF_BG_TOP);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, SF_INNER);
        dsk_text_clip_fg(sx + 8, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_LBL[id], SF_TITLE_FG, W_W[id] - 16);
        return;
    }
    gui_fill_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_INPUT_BG);
    gui_draw_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_BORDER);
    dsk_text_clip(sx + 8, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_LBL[id], TH_TEXT, TH_INPUT_BG, W_W[id] - 16);
}

// Editable text field with caret, focus ring and horizontal clipping.
fn dsk_draw_input(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int focused = dsk_widget_has_flag(id, WF_FOCUS);

    if (dsk_window_is_scifi(win) == 1) {
        int bg = SF_BG_TOP;
        int border = SF_INNER;
        if (focused == 1) { border = SF_EDGE; }
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, bg);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, border);
        if (focused == 1) {
            dsk_line(sx + 6, sy - 1, sx + W_W[id] - 7, sy - 1, SF_SHEEN);
            dsk_line(sx + 6, sy + W_H[id], sx + W_W[id] - 7, sy + W_H[id], SF_EDGE);
        }
        int ty = sy + (W_H[id] - 16 * G_GUI_SCALE) / 2;
        int cap = W_W[id] - 16;
        if (W_TXTP[id] != 0) {
            string txt = cast<string>(cast<char*>(W_TXTP[id]));
            dsk_text_clip_fg(sx + 8, ty, txt, SF_TITLE_FG, cap);
            if (focused == 1 && (DSK_FRAME / 24) - ((DSK_FRAME / 24) / 2) * 2 == 0) {
                int cx = sx + 8 + W_CARET[id] * 8 * G_GUI_SCALE;
                if (cx >= sx + 8 && cx < sx + 8 + cap) {
                    gui_fill_rect(cx, ty, 2, 16 * G_GUI_SCALE, SF_EDGE);
                }
            }
        }
        return;
    }

    int border = TH_BORDER;
    if (focused == 1) { border = TH_FOCUS; }
    gui_fill_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_INPUT_BG);
    gui_draw_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, border);
    if (focused == 1) {
        gui_draw_rounded_rect_ex(sx - 2, sy - 2, W_W[id] + 4, W_H[id] + 4, DSK_RADIUS + 2, 2, TH_FOCUS, 120);
    }
    int ty = sy + (W_H[id] - 16 * G_GUI_SCALE) / 2;
    int cap = W_W[id] - 16;
    if (W_TXTP[id] != 0) {
        string txt = cast<string>(cast<char*>(W_TXTP[id]));
        dsk_text_clip(sx + 8, ty, txt, TH_TEXT, TH_INPUT_BG, cap);
        if (focused == 1 && (DSK_FRAME / 24) - ((DSK_FRAME / 24) / 2) * 2 == 0) {
            int cx = sx + 8 + W_CARET[id] * 8 * G_GUI_SCALE;
            if (cx >= sx + 8 && cx < sx + 8 + cap) {
                gui_fill_rect(cx, ty, 1, 16 * G_GUI_SCALE, TH_CARET);
            }
        }
    }
}

fn dsk_draw_listbox(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];

    if (dsk_window_is_scifi(win) == 1) {
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], 5, SF_BG_TOP);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], 5, SF_INNER);
        int n = dsk_list_count(id);
        int offset = W_CARET[id];
        int maxrows = (W_H[id] - 8) / 20;
        if (offset > n - maxrows) { offset = n - maxrows; }
        if (offset < 0) { offset = 0; }
        int i = 0;
        while (i < maxrows) {
            int row = offset + i;
            if (row >= n) { return; }
            int ry = sy + 4 + i * 20;
            if (W_VAL[id] == row) {
                gui_fill_chamfered_rect(sx + 2, ry - 1, W_W[id] - 4, 18, 3, SF_INNER);
                dsk_line(sx + 3, ry, sx + 3, ry + 16, SF_EDGE);
                dsk_text_clip_fg(sx + 10, ry, dsk_list_item(id, row), SF_TITLE_FG, W_W[id] - 20);
            } else {
                dsk_text_clip_fg(sx + 10, ry, dsk_list_item(id, row), SF_TITLE_DIM, W_W[id] - 20);
            }
            i = i + 1;
        }
        return;
    }

    gui_fill_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_INPUT_BG);
    gui_draw_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_BORDER);
    int n = dsk_list_count(id);
    int offset = W_CARET[id];
    int maxrows = (W_H[id] - 8) / 20;
    if (offset > n - maxrows) { offset = n - maxrows; }
    if (offset < 0) { offset = 0; }
    int i = 0;
    while (i < maxrows) {
        int row = offset + i;
        if (row >= n) { return; }
        int ry = sy + 4 + i * 20;
        int rbg = TH_INPUT_BG;
        if (row - (row / 2) * 2 == 1) {
            rbg = TH_CARD;
            gui_fill_rect(sx + 2, ry - 1, W_W[id] - 4, 18, rbg);
        }
        if (W_VAL[id] == row) {
            gui_fill_rounded_rect(sx + 2, ry - 1, W_W[id] - 4, 18, 3, TH_ACCENT);
            dsk_text_clip(sx + 8, ry, dsk_list_item(id, row), TH_ACCENT_FG, TH_ACCENT, W_W[id] - 16);
        } else {
            dsk_text_clip(sx + 8, ry, dsk_list_item(id, row), TH_TEXT, rbg, W_W[id] - 16);
        }
        i = i + 1;
    }
}

// Tab navigation bar. Labels are separated with '|', W_VAL = active tab.
fn dsk_draw_tabs(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int n = _tab_count(W_LBL[id]);
    if (n <= 0) { return; }

    if (dsk_window_is_scifi(win) == 1) {
        int tw = W_W[id] / n;
        int i = 0;
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, SF_BG_TOP);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], 4, SF_INNER);
        while (i < n) {
            int tx = sx + i * tw;
            int fg = SF_TITLE_DIM;
            if (W_VAL[id] == i) {
                gui_fill_chamfered_rect(tx + 2, sy + 2, tw - 4, W_H[id] - 4, 3, SF_INNER);
                dsk_line(tx + 4, sy + W_H[id] - 2, tx + tw - 4, sy + W_H[id] - 2, SF_EDGE);
                fg = SF_EDGE;
            }
            int slen = _tab_len(W_LBL[id], i);
            int textw = slen * 8 * G_GUI_SCALE;
            int off = (tw - textw) / 2;
            if (off < 4) { off = 4; }
            _draw_slice_fg(tx + off, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_LBL[id], _tab_start(W_LBL[id], i), slen, fg, tw - off - 2);
            i = i + 1;
        }
        return;
    }

    gui_fill_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_BTN);
    int tw = W_W[id] / n;
    int i = 0;
    while (i < n) {
        int tx = sx + i * tw;
        if (W_VAL[id] == i) {
            gui_fill_rounded_rect(tx + 2, sy + 3, tw - 4, W_H[id] - 6, DSK_RADIUS - 2, TH_ACCENT);
        }
        int slen = _tab_len(W_LBL[id], i);
        int textw = slen * 8 * G_GUI_SCALE;
        int off = (tw - textw) / 2;
        if (off < 4) { off = 4; }
        int fg = TH_BTN_FG;
        int tbg = TH_BTN;
        if (W_VAL[id] == i) { fg = TH_ACCENT_FG; tbg = TH_ACCENT; }
        _draw_slice(tx + off, sy + (W_H[id] - 16 * G_GUI_SCALE) / 2, W_LBL[id], _tab_start(W_LBL[id], i), slen, fg, tbg, tw - off - 2);
        i = i + 1;
    }
}

fn dsk_draw_card(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];

    if (dsk_window_is_scifi(win) == 1) {
        int bg = SF_BG_TOP;
        int border = SF_INNER;
        if (dsk_widget_has_flag(id, WF_HOVER) == 1) { border = SF_EDGE_DIM; }
        gui_fill_chamfered_rect(sx, sy, W_W[id], W_H[id], 8, bg);
        gui_draw_chamfered_rect(sx, sy, W_W[id], W_H[id], 8, border);
        dsk_line(sx + 10, sy + 2, sx + 24, sy + 2, SF_EDGE);
        dsk_line(sx + 2, sy + 10, sx + 2, sy + 24, SF_EDGE);
        dsk_line(sx + W_W[id] - 25, sy + W_H[id] - 3, sx + W_W[id] - 11, sy + W_H[id] - 3, SF_EDGE_DIM);
        if (_str_len(W_LBL[id]) > 0) {
            dsk_text_clip_fg(sx + 14, sy + 8, W_LBL[id], SF_TITLE_DIM, W_W[id] - 28);
        }
        return;
    }

    gui_fill_rounded_rect_alpha(sx + 1, sy + 2, W_W[id], W_H[id], DSK_RADIUS + 2, TH_SHADOW, 35);
    gui_fill_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_CARD);
    gui_draw_rounded_rect(sx, sy, W_W[id], W_H[id], DSK_RADIUS, TH_DIVIDER);
    if (_str_len(W_LBL[id]) > 0) {
        dsk_text_clip(sx + 12, sy + 10, W_LBL[id], TH_SUBTEXT, TH_CARD, W_W[id] - 24);
    }
}

// Animated spinner (8 dots rotating with the frame counter).
fn dsk_draw_spinner(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int win = W_WIN[id];
    int cx = sx + W_W[id] / 2;
    int cy = sy + W_H[id] / 2;
    int r = W_W[id] / 2 - 3;
    if (r < 4) { r = 4; }

    if (dsk_window_is_scifi(win) == 1) {
        dsk_line(cx - r - 2, cy, cx + r + 2, cy, SF_INNER);
        dsk_line(cx, cy - r - 2, cx, cy + r + 2, SF_INNER);
        gui_draw_rect(cx - r, cy - r, 2 * r, 2 * r, SF_EDGE_DIM);
        array<int, 8> rx;
        array<int, 8> ry;
        rx[0] = 0;    ry[0] = 0 - r;
        rx[1] = r * 7 / 10;  ry[1] = 0 - r * 7 / 10;
        rx[2] = r;    ry[2] = 0;
        rx[3] = r * 7 / 10;  ry[3] = r * 7 / 10;
        rx[4] = 0;    ry[4] = r;
        rx[5] = 0 - r * 7 / 10; ry[5] = r * 7 / 10;
        rx[6] = 0 - r; ry[6] = 0;
        rx[7] = 0 - r * 7 / 10; ry[7] = 0 - r * 7 / 10;
        int active = (DSK_FRAME / 4) - ((DSK_FRAME / 4) / 8) * 8;
        dsk_line(cx, cy, cx + rx[active], cy + ry[active], SF_EDGE);
        gui_fill_circle(cx + rx[active], cy + ry[active], 2, 0xffffff);
        return;
    }

    array<int, 8> dx;
    array<int, 8> dy;
    dx[0] = 0;    dy[0] = 0 - r;
    dx[1] = r * 7 / 10;  dy[1] = 0 - r * 7 / 10;
    dx[2] = r;    dy[2] = 0;
    dx[3] = r * 7 / 10;  dy[3] = r * 7 / 10;
    dx[4] = 0;    dy[4] = r;
    dx[5] = 0 - r * 7 / 10; dy[5] = r * 7 / 10;
    dx[6] = 0 - r; dy[6] = 0;
    dx[7] = 0 - r * 7 / 10; dy[7] = 0 - r * 7 / 10;
    int active = (DSK_FRAME / 6) - ((DSK_FRAME / 6) / 8) * 8;
    int i = 0;
    while (i < 8) {
        int col = TH_BTN;
        int rad = 2;
        if (i == active) { col = TH_ACCENT; rad = 3; }
        gui_fill_circle(cx + dx[i], cy + dy[i], rad, col);
        i = i + 1;
    }
}

fn dsk_draw_scifi_gauge(int id) -> void {
    int sx = dsk_screen_x(id);
    int sy = dsk_screen_y(id);
    int w = W_W[id];
    int h = W_H[id];
    int val = W_VAL[id];
    int vmax = W_MAX[id];
    if (vmax <= 0) { vmax = 100; }
    if (val < 0) { val = 0; }
    if (val > vmax) { val = vmax; }

    int bg = SF_BG_TOP;
    int border = SF_INNER;
    if (dsk_widget_has_flag(id, WF_HOVER) == 1) { border = SF_EDGE_DIM; }
    gui_fill_chamfered_rect(sx, sy, w, h, 6, bg);
    gui_draw_chamfered_rect(sx, sy, w, h, 6, border);

    int ty = sy + 4;
    if (_str_len(W_LBL[id]) > 0) {
        dsk_text_clip_fg(sx + 8, ty, W_LBL[id], SF_TITLE_DIM, w - 50);
    }
    int pct = val * 100 / vmax;
    string pstr = dsk_itoa(pct);
    dsk_text_clip_fg(sx + w - 36, ty, pstr, SF_TITLE_FG, 28);

    int bar_y = sy + 20;
    int bar_h = h - 26;
    if (bar_h < 6) { bar_h = 6; }
    int bar_w = w - 16;
    int fill_w = bar_w * val / vmax;

    int cell_w = 6;
    int cell_gap = 2;
    int step = cell_w + cell_gap;
    int cur_x = sx + 8;
    int end_x = cur_x + fill_w;

    int cell_col = SF_EDGE;
    if (pct > 80) { cell_col = TH_WARNING; }
    if (pct > 92) { cell_col = TH_DANGER; }

    while (cur_x + cell_w <= end_x) {
        gui_fill_chamfered_rect(cur_x, bar_y, cell_w, bar_h, 1, cell_col);
        cur_x = cur_x + step;
    }
    if (cur_x < end_x) {
        gui_fill_chamfered_rect(cur_x, bar_y, end_x - cur_x, bar_h, 1, cell_col);
    }
}

fn dsk_draw_widget(int id) -> void {
    if (dsk_widget_has_flag(id, WF_HIDDEN) == 1) { return; }
    int t = W_TYPE[id];
    if (t == WT_LABEL) { dsk_draw_label(id); }
    else if (t == WT_BUTTON) { dsk_draw_button(id); }
    else if (t == WT_CHECKBOX) { dsk_draw_checkbox(id); }
    else if (t == WT_SWITCH) { dsk_draw_switch(id); }
    else if (t == WT_BADGE) { dsk_draw_badge(id); }
    else if (t == WT_SEPARATOR) { dsk_draw_separator(id); }
    else if (t == WT_SLIDER) { dsk_draw_slider(id); }
    else if (t == WT_PROGRESS) { dsk_draw_progress(id); }
    else if (t == WT_TEXTBOX) { dsk_draw_textbox(id); }
    else if (t == WT_INPUT) { dsk_draw_input(id); }
    else if (t == WT_LISTBOX) { dsk_draw_listbox(id); }
    else if (t == WT_TABS) { dsk_draw_tabs(id); }
    else if (t == WT_CARD) { dsk_draw_card(id); }
    else if (t == WT_SPINNER) { dsk_draw_spinner(id); }
    else if (t == WT_GAUGE) { dsk_draw_scifi_gauge(id); }
}

// ─── Futuristic Sci-Fi Chamfered Window Frame ──────────────
// The chamfered outline is a closed polygon that acts as the real wall of the
// window. Every pixel of the body, the glow, the title and the widgets is
// clipped to that polygon, and the wall is painted last so nothing can leak
// outside it. Inclusive bounds are x..x+w-1 and y..y+h-1 (never y+h).

fn _sf_begin_mask(int w, int h) -> void {
    int bytes = (w + 7) / 8;
    int stride = ((bytes + 3) / 4) * 4;
    int size = stride * h;
    if (size <= 0) { return; }
    if (size != SF_MASK_SIZE) {
        if (SF_MASK != 0) { free(SF_MASK); }
        SF_MASK = alloc<char>(size);
        SF_MASK_SIZE = size;
    }
    SF_MASK_STRIDE = stride;
    _zero(SF_MASK, size);
}

fn _sf_mark_mask(int px, int py) -> void {
    if (SF_TRANSPARENT == 0 || SF_MASK == 0) { return; }
    int rx = px - SF_X;
    int ry = py - SF_Y;
    if (rx < 0 || ry < 0 || rx >= SF_W || ry >= SF_H) { return; }
    int off = ry * SF_MASK_STRIDE + rx / 8;
    int bit = 7 - (rx - (rx / 8) * 8);
    int v = 1 << bit;
    int old = _byte_val(*(SF_MASK + off));
    if ((old & v) == 0) { *(SF_MASK + off) = old + v; }
}

fn _sf_mark_span(int x0, int x1, int py) -> void {
    if (SF_TRANSPARENT == 0 || SF_MASK == 0) { return; }
    int ry = py - SF_Y;
    if (ry < 0 || ry >= SF_H) { return; }
    int rx0 = x0 - SF_X;
    int rx1 = x1 - SF_X;
    if (rx0 < 0) { rx0 = 0; }
    if (rx1 >= SF_W) { rx1 = SF_W - 1; }
    if (rx0 > rx1) { return; }
    int row_off = ry * SF_MASK_STRIDE;
    int px = rx0;
    while (px <= rx1) {
        int off = row_off + px / 8;
        int bit = 7 - (px - (px / 8) * 8);
        int v = 1 << bit;
        int old = _byte_val(*(SF_MASK + off));
        if ((old & v) == 0) { *(SF_MASK + off) = old + v; }
        px = px + 1;
    }
}

fn _sf_mask_rect(int x, int y, int w, int h) -> void {
    if (SF_TRANSPARENT == 0 || SF_MASK == 0 || w <= 0 || h <= 0) { return; }
    int x0 = x;
    int y0 = y;
    int x1 = x + w - 1;
    int y1 = y + h - 1;
    if (x0 < SF_X) { x0 = SF_X; }
    if (y0 < SF_Y) { y0 = SF_Y; }
    if (x1 > SF_RIGHT) { x1 = SF_RIGHT; }
    if (y1 > SF_BOTTOM) { y1 = SF_BOTTOM; }
    int py = y0;
    while (py <= y1) {
        _sf_mark_span(x0, x1, py);
        py = py + 1;
    }
}

fn _sf_metrics(int x, int y, int w, int h, string title, int focused) -> void {
    if (w < 1) { w = 1; }
    if (h < 1) { h = 1; }
    SF_X = x;
    SF_Y = y;
    SF_W = w;
    SF_H = h;
    SF_RIGHT = x + w - 1;
    SF_BOTTOM = y + h - 1;
    SF_FOCUSED = focused;
    SF_TITLE = title;
    SF_TRANSPARENT = 0;
    if (G_X11_ACTIVE == 1 && G_SHAPE_EXT != 0 && G_SF_MAXIMIZED == 0) {
        SF_TRANSPARENT = 1;
        SF_MASK_WID = G_X11_WID;
        _sf_begin_mask(w, h);
    }
    SF_FS = _sf_title_scale(w, h);
    SF_SIMPLE = 0;
    if (w < 220 || h < 64) { SF_SIMPLE = 1; }

    int head = _sf_header_h(w, h);
    SF_BRIDGE = SF_Y + head;
    SF_CH = 12;
    if (SF_CH > (head - 4) / 2) { SF_CH = (head - 4) / 2; }
    if (SF_CH < 4) { SF_CH = 4; }

    SF_CTRL = 92;
    if (SF_CTRL > w / 3) { SF_CTRL = w / 3; }
    if (SF_CTRL < 60) { SF_CTRL = 60; }

    int tw = gui_text_width(title, SF_FS);
    SF_POD = tw + 20 * SF_FS + 12;
    int maxpod = w - SF_CTRL - 40;
    if (SF_POD > maxpod) { SF_POD = maxpod; }
    if (SF_POD < 60) { SF_POD = 60; }

    SF_OUTSIDE = 0x050508;
    if (DSK_APP_MODE != 1) { SF_OUTSIDE = TH_DESKTOP; }
}

// Horizontal spans of the polygon for one scanline. The recessed bridge
// splits the top rows into a title-pod span and a control-pod span.
fn _sf_row_span(int py) -> void {
    SF_SPLIT = 0;
    SF_A_L = 1;
    SF_A_R = 0;
    SF_B_L = 1;
    SF_B_R = 0;
    if (py < SF_Y || py > SF_BOTTOM) { return; }

    int bot_inset = 0;
    int ch_bot = 6;
    if (py > SF_BOTTOM - ch_bot) {
        bot_inset = py - (SF_BOTTOM - ch_bot);
    }

    int top_l = 0;
    int ch_tl = 6;
    if (py < SF_Y + ch_tl) {
        top_l = SF_Y + ch_tl - py;
    }

    int top_r = 0;
    int ch_tr = SF_CH;
    if (py < SF_Y + ch_tr) {
        top_r = SF_Y + ch_tr - py;
    }

    SF_A_L = SF_X + top_l + bot_inset;
    SF_A_R = SF_RIGHT - top_r - bot_inset;

    if (SF_SIMPLE == 1) { return; }

    // Top recessed bridge: only active for rows py < SF_Y + SF_STEP
    int step_lim = SF_Y + SF_STEP;
    if (py < step_lim) {
        int cut = py - SF_Y;
        int r1 = SF_X + SF_POD + cut;
        int l2 = SF_RIGHT - SF_CTRL - cut;
        if (r1 + 8 < l2) {
            SF_A_R = r1;
            SF_B_L = l2;
            SF_B_R = SF_RIGHT - top_r;
            SF_SPLIT = 1;
        }
    }
}

fn _sf_inside(int px, int py) -> int {
    _sf_row_span(py);
    if (px >= SF_A_L && px <= SF_A_R) { return 1; }
    if (SF_SPLIT == 1 && px >= SF_B_L && px <= SF_B_R) { return 1; }
    return 0;
}

fn _sf_px(int px, int py, int color) -> void {
    if (_sf_inside(px, py) == 0) { return; }
    gui_put_pixel(px, py, color);
    _sf_mark_mask(px, py);
}

fn _sf_blend(int px, int py, int color, int alpha) -> void {
    if (alpha <= 0) { return; }
    if (_sf_inside(px, py) == 0) { return; }
    _gui_blend_px(px, py, color, alpha);
    _sf_mark_mask(px, py);
}

fn _sf_line(int x0, int y0, int x1, int y1, int color) -> void {
    int dx = x1 - x0;
    if (dx < 0) { dx = 0 - dx; }
    int dy = y1 - y0;
    if (dy < 0) { dy = 0 - dy; }
    int sx = 1;
    if (x0 > x1) { sx = 0 - 1; }
    int sy = 1;
    if (y0 > y1) { sy = 0 - 1; }
    int err = dx - dy;
    int px = x0;
    int py = y0;
    int guard = 0;
    while (guard < 8192) {
        _sf_px(px, py, color);
        if (px == x1 && py == y1) { return; }
        int e2 = err * 2;
        if (e2 > (0 - dy)) { err = err - dy; px = px + sx; }
        if (e2 < dx) { err = err + dx; py = py + sy; }
        guard = guard + 1;
    }
}

fn _sf_char(int x, int y, int ch, int fg, int bg, int scale) -> void {
    if (ch < 32 || ch > 126) { return; }
    int ci = ch - 32;
    int ry = 0;
    while (ry < 16) {
        int bv = _font_byte(ci, ry);
        int bx = 0;
        while (bx < 8) {
            int color = bg;
            if (_bit_at(bv, 7 - bx) == 1) { color = fg; }
            int sy = 0;
            while (sy < scale) {
                int sx = 0;
                while (sx < scale) {
                    _sf_px(x + bx * scale + sx, y + ry * scale + sy, color);
                    sx = sx + 1;
                }
                sy = sy + 1;
            }
            bx = bx + 1;
        }
        ry = ry + 1;
    }
}

fn _sf_text(int x, int y, string text, int fg, int bg, int scale) -> void {
    char* t = cast<char*>(text);
    int i = 0;
    int cx = x;
    while (_byte_val(*(t + i)) != 0) {
        _sf_char(cx, y, _byte_val(*(t + i)), fg, bg, scale);
        cx = cx + 8 * scale;
        i = i + 1;
    }
}

// Foreground-only clipped text: never repaints the wall behind the glyphs.
fn _sf_text_fg(int x, int y, string text, int fg, int alpha) -> void {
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
                    if (_bit_at(bv, 7 - bx) == 1) { _sf_blend(cx + bx, y + ry, fg, alpha); }
                    bx = bx + 1;
                }
                ry = ry + 1;
            }
        }
        cx = cx + 8;
        i = i + 1;
    }
}

fn _sf_text_width_ex(string text, int scale, int spacing) -> int {
    int n = _str_len(text);
    if (n <= 0) { return 0; }
    return n * 8 * scale + (n - 1) * spacing;
}

fn _sf_text_fg_ex(int x, int y, string text, int fg, int alpha, int scale, int spacing) -> void {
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
                        while (sy < scale) {
                            int sx = 0;
                            while (sx < scale) {
                                _sf_blend(cx + bx * scale + sx, y + ry * scale + sy, fg, alpha);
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
        cx = cx + 8 * scale + spacing;
        i = i + 1;
    }
}

fn _sf_fill_row(int py, int color) -> void {
    _sf_row_span(py);
    if (SF_A_R >= SF_A_L) {
        gui_fill_rect(SF_A_L, py, SF_A_R - SF_A_L + 1, 1, color);
        if (SF_TRANSPARENT == 1) { _sf_mark_span(SF_A_L, SF_A_R, py); }
    }
    if (SF_SPLIT == 1 && SF_B_R >= SF_B_L) {
        gui_fill_rect(SF_B_L, py, SF_B_R - SF_B_L + 1, 1, color);
        if (SF_TRANSPARENT == 1) { _sf_mark_span(SF_B_L, SF_B_R, py); }
    }
}

fn _sf_fill_box(int x, int y, int w, int h, int color, int alpha) -> void {
    int py = y;
    while (py < y + h) {
        int px = x;
        while (px < x + w) {
            _sf_blend(px, py, color, alpha);
            px = px + 1;
        }
        py = py + 1;
    }
}

// Smoked obsidian glass body. The whole rectangle is filled first (so the
// chamfered corners are glass, never black desktop holes), then the polygon
// gets a slightly brighter inner glass and the clipped sheen.
fn _sf_fill_body() -> void {
    // FIX[3] - المشكلة 1: السبب الجذري للخلفية السوداء/الشفافة.
    // السلوك القديم: إذا SF_TRANSPARENT==1 (X11 Shape extension موجود)
    // ترجع فوراً مما يترك الخلفية سوداء أو شفافة.
    // الإصلاح: نرسم الخلفية دائماً بغض النظر عن SF_TRANSPARENT.
    // نستخدم _sf_fill_row للرسم داخل الـ polygon فقط.
    // SF_TRANSPARENT يتحكم في بناء الـ mask فقط، ليس في رسم الخلفية.
    int span = SF_BOTTOM - SF_Y;
    if (span < 1) { span = 1; }
    int py = SF_Y;
    while (py <= SF_BOTTOM) {
        int t = (py - SF_Y) * 255 / span;
        // FIX[3]: المشكلة 2 — نرسم الخلفية الخارجية (SF_OUT) فقط ضمن عرض النافذة
        // وليس حتى G_XRES، لمنع overflow خارج حدود النافذة.
        gui_fill_rect(SF_X, py, SF_W, 1, gui_mix_color(SF_OUT_TOP, SF_OUT_BOTTOM, t));
        // FIX[3]: نرسم الجزء الداخلي (polygon) فوقه
        _sf_fill_row(py, gui_mix_color(SF_BG_TOP, SF_BG_BOTTOM, t));
        py = py + 1;
    }

    int head = SF_BRIDGE - SF_Y;
    if (head <= 0) { return; }
    py = SF_Y;
    while (py < SF_BRIDGE) {
        int a = 30 - (py - SF_Y) * 30 / head;
        if (a > 0) {
            _sf_row_span(py);
            int px = SF_A_L;
            while (px <= SF_A_R) { _sf_blend(px, py, SF_SHEEN, a); px = px + 1; }
            if (SF_SPLIT == 1) {
                px = SF_B_L;
                while (px <= SF_B_R) { _sf_blend(px, py, SF_SHEEN, a); px = px + 1; }
            }
        }
        py = py + 1;
    }

    if (SF_GRID_ON == 1) {
        int gy = SF_BRIDGE + 16;
        while (gy < SF_BOTTOM - 16) {
            int gx = SF_X + 24;
            while (gx < SF_RIGHT - 24) {
                _sf_blend(gx, gy, SF_EDGE, 32);
                gx = gx + 32;
            }
            gy = gy + 32;
        }
    }

    // FIX[5]: وضع إطار تشخيصي (magenta) حول النافذة عند G_GUI_DEBUG=1
    if (G_GUI_DEBUG == 1) {
        gui_draw_rect(SF_X, SF_Y, SF_W, SF_H, gui_rgb(255, 0, 255));
    }
}

// Clear widget overflow outside the wall with the same glass gradient, so the
// corners stay framed and no black wedge ever appears.
fn _sf_fill_outside() -> void {
    // FIX[3] - المشكلة 2: هذه الدالة كانت ترجع فوراً عند SF_TRANSPARENT==1
    // مما يتسبب في بقاء محتوى الـ widgets خارج حدود الـ polygon مرئياً.
    // الإصلاح: نرسم دائماً الـ "corners gradient" لإخفاء الـ overflow.
    int span = SF_BOTTOM - SF_Y;
    if (span < 1) { span = 1; }
    int py = SF_Y;
    while (py <= SF_BOTTOM) {
        int col = gui_mix_color(SF_OUT_TOP, SF_OUT_BOTTOM, (py - SF_Y) * 255 / span);
        _sf_row_span(py);
        if (SF_A_L > SF_X) { gui_fill_rect(SF_X, py, SF_A_L - SF_X, 1, col); }
        if (SF_SPLIT == 1) {
            if (SF_B_L > SF_A_R + 1) { gui_fill_rect(SF_A_R + 1, py, SF_B_L - SF_A_R - 1, 1, col); }
            if (SF_RIGHT > SF_B_R) { gui_fill_rect(SF_B_R + 1, py, SF_RIGHT - SF_B_R, 1, col); }
        } else if (SF_RIGHT > SF_A_R) {
            gui_fill_rect(SF_A_R + 1, py, SF_RIGHT - SF_A_R, 1, col);
        }
        py = py + 1;
    }
}

fn _sf_outline(int inset, int color) -> void {
    int x = SF_X + inset;
    int y = SF_Y + inset;
    int r = SF_RIGHT - inset;
    int b = SF_BOTTOM - inset;
    int ch_tl = 6;
    int ch_tr = SF_CH - inset;
    int ch_bot = 6;
    if (ch_tr < 2) { ch_tr = 2; }
    if (r - x < 40 || b - y < 30) { return; }

    if (SF_SIMPLE == 1) {
        _sf_line(x, y + ch_tl, x, b - ch_bot, color);
        _sf_line(x, b - ch_bot, x + ch_bot, b, color);
        _sf_line(x + ch_bot, b, r - ch_bot, b, color);
        _sf_line(r - ch_bot, b, r, b - ch_bot, color);
        _sf_line(r, b - ch_bot, r, y + ch_tr, color);
        _sf_line(r, y + ch_tr, r - ch_tr, y, color);
        _sf_line(r - ch_tr, y, x + ch_tl, y, color);
        _sf_line(x + ch_tl, y, x, y + ch_tl, color);
        return;
    }

    int step_h = SF_STEP;
    int pod = SF_POD - inset;
    int ctrl = SF_CTRL - inset;
    if (pod < 40) { pod = 40; }
    if (ctrl < 50) { ctrl = 50; }
    if (pod > r - x - ctrl - 24) { pod = r - x - ctrl - 24; }

    int p1_x = x + pod;
    int p2_x = x + pod + step_h;
    int p3_x = r - ctrl - step_h;
    int p4_x = r - ctrl;
    int step_y = y + step_h;

    // 1. Left vertical edge
    _sf_line(x, y + ch_tl, x, b - ch_bot, color);
    // 2. Bottom-left corner chamfer
    _sf_line(x, b - ch_bot, x + ch_bot, b, color);
    // 3. Bottom edge
    _sf_line(x + ch_bot, b, r - ch_bot, b, color);
    // 4. Bottom-right corner chamfer
    _sf_line(r - ch_bot, b, r, b - ch_bot, color);
    // 5. Right vertical edge
    _sf_line(r, b - ch_bot, r, y + ch_tr, color);
    // 6. Top-right corner chamfer (on control pod)
    _sf_line(r, y + ch_tr, r - ch_tr, y, color);
    // 7. Control pod top horizontal line
    _sf_line(r - ch_tr, y, p4_x, y, color);
    // 8. Slope down from control pod to recessed bridge
    _sf_line(p4_x, y, p3_x, step_y, color);
    // 9. Recessed bridge horizontal line
    _sf_line(p3_x, step_y, p2_x, step_y, color);
    // 10. Slope up from recessed bridge to title pod
    _sf_line(p2_x, step_y, p1_x, y, color);
    // 11. Title pod top horizontal line
    _sf_line(p1_x, y, x + ch_tl, y, color);
    // 12. Top-left corner chamfer
    _sf_line(x + ch_tl, y, x, y + ch_tl, color);
}

// The wall, the glow, the title and the controls. Always drawn last.
fn _sf_draw_chrome() -> void {
    int edge = SF_EDGE;
    int inner = SF_INNER;
    int tcol = SF_TITLE_FG;
    int bcol = SF_BUTTON;
    if (SF_FOCUSED == 0) {
        edge = SF_EDGE_DIM;
        tcol = SF_TITLE_DIM;
        bcol = SF_BUTTON_DIM;
    }

    _sf_outline(0, edge);
    _sf_outline(2, inner);

    // Accent line along top edge of title pod and control pod
    _sf_line(SF_X + 8, SF_Y + 1, SF_X + SF_POD - 2, SF_Y + 1, gui_mix_color(edge, 0xffffff, 90));
    _sf_line(SF_RIGHT - SF_CTRL + 2, SF_Y + 1, SF_RIGHT - SF_CH - 2, SF_Y + 1, gui_mix_color(edge, 0xffffff, 90));

    // Fine blueprint technical grid inside the recessed bridge
    int step_y = SF_Y + SF_STEP;
    int bx0 = SF_X + SF_POD + SF_STEP + 4;
    int bx1 = SF_RIGHT - SF_CTRL - SF_STEP - 4;
    int by0 = step_y + 2;
    int by1 = SF_BRIDGE - 2;
    if (bx1 > bx0 && by1 > by0) {
        int gx = bx0;
        while (gx <= bx1) {
            _sf_line(gx, by0, gx, by1, gui_mix_color(edge, 0x0a1420, 24));
            gx = gx + 6;
        }
        int gy = by0;
        while (gy <= by1) {
            _sf_line(bx0, gy, bx1, gy, gui_mix_color(edge, 0x0a1420, 24));
            gy = gy + 6;
        }
    }

    // Title text inside Title Pod
    int spacing = 1;
    int ty = SF_Y + (SF_BRIDGE - SF_Y - 16 * SF_FS) / 2;
    if (ty < SF_Y + 3) { ty = SF_Y + 3; }
    int tx = SF_X + 16;
    _sf_text_fg_ex(tx + 1, ty + 1, SF_TITLE, 0x000000, 180, SF_FS, spacing);
    _sf_text_fg_ex(tx, ty, SF_TITLE, tcol, 255, SF_FS, spacing);

    // Bottom-left corner bracket accent
    int b = SF_BOTTOM;
    _sf_line(SF_X + 4, b - 14, SF_X + 14, b - 4, edge);
    _sf_line(SF_X + 4, b - 14, SF_X + 4, b - 18, edge);
    _sf_line(SF_X + 10, b - 4, SF_X + 14, b - 4, edge);

    // Bottom-right technical status text
    if (SF_W > 320 && SF_H > 140) {
        _sf_text_fg(SF_RIGHT - 180, b - 20, "SYS_LOGS [Q4] // 45 KB", inner, 180);
    }

    // Control pod buttons (Minimize, Maximize, Close)
    if (SF_SIMPLE == 0 && SF_W >= 220) {
        int head = SF_BRIDGE - SF_Y;
        int cy = SF_Y + head / 2;
        int r = SF_RIGHT;
        int hover_min = 0;
        int hover_max = 0;
        int hover_close = 0;
        if (G_MOUSE_X >= r - 86 && G_MOUSE_X < r - 10 && G_MOUSE_Y >= SF_Y && G_MOUSE_Y <= SF_BRIDGE) {
            if (G_MOUSE_X < r - 60) { hover_min = 1; }
            else if (G_MOUSE_X < r - 36) { hover_max = 1; }
            else { hover_close = 1; }
        }
        if (hover_min == 1) { _sf_fill_box(r - 84, SF_Y + 3, 22, head - 6, SF_HOVER, 100); }
        if (hover_max == 1) { _sf_fill_box(r - 58, SF_Y + 3, 22, head - 6, SF_HOVER, 100); }
        if (hover_close == 1) { _sf_fill_box(r - 34, SF_Y + 3, 22, head - 6, 0xFF8C00, 100); }

        // 1. Minimize: horizontal bar
        _sf_line(r - 74, cy + 2, r - 64, cy + 2, bcol);

        // 2. Maximize: overlapping squares (image style ❐)
        int mcx = r - 48;
        _sf_line(mcx - 4, cy - 3, mcx + 2, cy - 3, bcol);
        _sf_line(mcx + 2, cy - 3, mcx + 2, cy + 3, bcol);
        _sf_line(mcx + 2, cy + 3, mcx - 4, cy + 3, bcol);
        _sf_line(mcx - 4, cy + 3, mcx - 4, cy - 3, bcol);
        _sf_line(mcx - 1, cy - 6, mcx + 5, cy - 6, bcol);
        _sf_line(mcx + 5, cy - 6, mcx + 5, cy);
        _sf_line(mcx + 5, cy, mcx + 2, cy, bcol);

        // 3. Close: amber/orange cross (✕ exactly matching image)
        int ccx = r - 23;
        int close_col = 0xFF8C00;
        if (hover_close == 1) { close_col = 0xFFAA22; }
        _sf_line(ccx - 4, cy - 4, ccx + 4, cy + 4, close_col);
        _sf_line(ccx + 4, cy - 4, ccx - 4, cy + 4, close_col);
    }
}

fn gui_draw_scifi_frame(int x, int y, int w, int h, string title, int focused) -> void {
    if (w < 40 || h < 24) { return; }
    _sf_metrics(x, y, w, h, title, focused);
    _sf_fill_body();
    _sf_draw_chrome();
}

fn dsk_draw_scifi_frame(int x, int y, int w, int h, string title, int focused) -> void {
    gui_draw_scifi_frame(x, y, w, h, title, focused);
}

// ─── Professional Window Renderer ────────────────────────
fn dsk_draw_window(int id) -> void {
    if (dsk_window_visible(id) == 0) { return; }
    int x = WIN_X[id];
    int y = WIN_Y[id];
    int w = WIN_W[id];
    int h = WIN_H[id];
    int is_root = 0;
    if (DSK_APP_MODE == 1 && id == DSK_ROOT) { is_root = 1; }
    int show_chrome = 1;
    if (is_root == 1 && DSK_ROOT_CHROME == 0) { show_chrome = 0; }

    int is_scifi = 0;
    if ((WIN_FLAGS[id] / 4) - ((WIN_FLAGS[id] / 4) / 2) * 2 == 1) {
        is_scifi = 1;
    }

    if (is_scifi == 1) {
        int focused = dsk_window_focused(id);
        _sf_metrics(x, y, w, h, WIN_TITLE[id], focused);
        _sf_fill_body();
        int i = 0;
        int idx = WIN_WSTART[id];
        if (SF_TRANSPARENT == 1) {
            while (i < WIN_WCOUNT[id]) {
                int wid2 = idx + i;
                _sf_mask_rect(x + W_X[wid2], y + W_Y[wid2], W_W[wid2], W_H[wid2]);
                i = i + 1;
            }
            i = 0;
        }
        while (i < WIN_WCOUNT[id]) {
            dsk_draw_widget(idx + i);
            i = i + 1;
        }
        _sf_fill_outside();
        _sf_draw_chrome();
        return;
    }

    if (is_root == 0) { dsk_shadow(x, y, w, h); }

    if (show_chrome == 0) {
        gui_fill_rect(x, y, w, h, TH_PANEL);
    } else {
        gui_fill_rounded_rect(x, y, w, h, DSK_RADIUS, TH_PANEL);

        // Unified gradient title bar, clipped to the rounded top corners.
        int focused = dsk_window_focused(id);
        int tcol = TH_TITLE;
        int tcol2 = TH_TITLE_GRAD;
        if (focused == 0) { tcol2 = tcol; }
        int tr = DSK_RADIUS - 1;
        if (tr < 0) { tr = 0; }
        gui_fill_top_rounded_gradient_v(x + 1, y + 1, w - 2, DSK_TITLE_H - 1, tr, tcol, tcol2);
        dsk_text_clip_fg(x + DSK_PAD, y + (DSK_TITLE_H - 16 * G_GUI_SCALE) / 2, WIN_TITLE[id], TH_TITLE_FG, w - 70);

        // Window controls: close (red), minimize (yellow), maximize (green)
        int btn_y = y + DSK_TITLE_H / 2;
        gui_fill_circle(x + w - 18, btn_y, 5, TH_DANGER);
        gui_fill_circle(x + w - 34, btn_y, 5, TH_WARNING);
        gui_fill_circle(x + w - 50, btn_y, 5, TH_SUCCESS);

        int border = TH_BORDER;
        if (focused == 1) { border = TH_TITLE; }
        gui_draw_rounded_rect(x, y, w, h, DSK_RADIUS, border);
    }

    int i = 0;
    int idx = WIN_WSTART[id];
    while (i < WIN_WCOUNT[id]) {
        dsk_draw_widget(idx + i);
        i = i + 1;
    }
}

fn dsk_draw_desktop() -> void {
    if (DSK_APP_MODE == 1) {
        gui_clear(0x050508);
        return;
    }
    gui_clear(TH_DESKTOP);
    gui_fill_gradient_v(0, 0, G_XRES, G_YRES, TH_DESKTOP, TH_DESKTOP + 0x060810);
    int gx = 0;
    int gy = 0;
    while (gy < G_YRES) {
        gx = 0;
        while (gx < G_XRES) {
            gui_put_pixel(gx, gy, TH_DESKTOP + 0x060810);
            gx = gx + 48;
        }
        gy = gy + 48;
    }
}

fn dsk_taskbar_h() -> int { return DSK_TASKBAR_H; }

fn dsk_draw_taskbar() -> void {
    if (DSK_TASKBAR_ON == 0) { return; }
    if (G_YRES < 240) { return; }
    int th = dsk_taskbar_h();
    int bar_y = G_YRES - th;
    gui_fill_gradient_v(0, bar_y, G_XRES, th, TH_TASKBAR + 0x080808, TH_TASKBAR);
    dsk_hline(0, bar_y, G_XRES, TH_BORDER);

    gui_fill_rounded_rect(DSK_PAD, bar_y + 7, 96, th - 14, 5, TH_ACCENT);
    dsk_text_center(DSK_PAD, bar_y + (th - 16 * G_GUI_SCALE) / 2, 96, "FALCON", TH_ACCENT_FG, TH_ACCENT);

    int i = 0;
    int bx = DSK_PAD + 108;
    while (i < win_count) {
        if (DSK_APP_MODE == 1 && i == DSK_ROOT) { i = i + 1; }
        else {
            int label_w = gui_text_width(WIN_TITLE[i], G_GUI_SCALE) + 28;
            int bg = TH_BTN;
            if (DSK_ACTIVE == i) { bg = TH_ACCENT; }
            gui_fill_rounded_rect(bx, bar_y + 7, label_w, th - 14, 5, bg);
            gui_draw_rounded_rect(bx, bar_y + 7, label_w, th - 14, 5, TH_BORDER);
            dsk_text_center(bx, bar_y + (th - 16 * G_GUI_SCALE) / 2, label_w, WIN_TITLE[i], TH_BTN_FG, bg);
            bx = bx + label_w + 8;
            i = i + 1;
        }
    }
}

fn dsk_draw_toast() -> void {
    if (DSK_TOAST_TTL <= 0 || DSK_TOAST == 0) { return; }
    string text = cast<string>(DSK_TOAST);
    int tw = gui_text_width(text, G_GUI_SCALE);
    if (tw > G_XRES - 80) { tw = G_XRES - 80; }
    int bw = tw + 32;
    int bx = (G_XRES - bw) / 2;
    int by = G_YRES - 76;
    if (DSK_TASKBAR_ON == 1 && G_YRES >= 240) { by = G_YRES - dsk_taskbar_h() - 52; }
    if (DSK_APP_MODE == 1 && DSK_ROOT >= 0 && dsk_window_is_scifi(DSK_ROOT) == 1) {
        gui_fill_chamfered_rect(bx, by, bw, 34, 6, SF_BG_TOP);
        gui_draw_chamfered_rect(bx, by, bw, 34, 6, SF_EDGE);
        dsk_text_clip_fg(bx + 16, by + 9, text, SF_TITLE_FG, bw - 32);
        return;
    }
    gui_fill_rounded_rect(bx, by, bw, 34, 6, TH_TASKBAR);
    gui_draw_rounded_rect(bx, by, bw, 34, 6, TH_ACCENT);
    dsk_text_clip(bx + 16, by + 9, text, TH_TITLE_FG, TH_TASKBAR, bw - 32);
}

fn dsk_draw_all() -> void {
    dsk_draw_desktop();
    int active = DSK_ACTIVE;
    int top = active;
    int is_root_active = 0;
    if (DSK_APP_MODE == 1 && DSK_ROOT >= 0 && DSK_ROOT < win_count) {
        dsk_draw_window(DSK_ROOT);
        if (active == DSK_ROOT) { is_root_active = 1; top = 0 - 1; }
    }
    int i = 0;
    while (i < win_count) {
        if (i != top && !(DSK_APP_MODE == 1 && i == DSK_ROOT)) { dsk_draw_window(i); }
        i = i + 1;
    }
    if (top >= 0 && top < win_count && is_root_active == 0) { dsk_draw_window(top); }
    dsk_draw_taskbar();
    dsk_draw_toast();
}

fn dsk_draw_cursor(int mx, int my) -> void {
    if (G_X11_ACTIVE == 1) { return; }
    dsk_line(mx, my, mx, my + 12, gui_rgb(255, 255, 255));
    dsk_line(mx, my, mx + 8, my + 8, gui_rgb(255, 255, 255));
    dsk_line(mx + 1, my + 1, mx + 1, my + 11, gui_rgb(20, 20, 20));
    dsk_line(mx + 1, my + 1, mx + 7, my + 7, gui_rgb(20, 20, 20));
}

fn dsk_widget_has_flag(int id, int bit) -> int {
    int v = W_FLAGS[id] / bit;
    return v - (v / 2) * 2;
}

fn dsk_set_flag(int id, int bit, int on) -> void {
    int cur = dsk_widget_has_flag(id, bit);
    if (on == 1 && cur == 0) { W_FLAGS[id] = W_FLAGS[id] + bit; }
    if (on == 0 && cur == 1) { W_FLAGS[id] = W_FLAGS[id] - bit; }
}

fn dsk_clear_transient() -> void {
    int i = 0;
    while (i < w_count) {
        dsk_set_flag(i, WF_HOVER, 0);
        dsk_set_flag(i, WF_PRESSED, 0);
        i = i + 1;
    }
}

fn dsk_find_widget_at(int mx, int my, int win) -> int {
    int i = WIN_WCOUNT[win] - 1;
    int idx = WIN_WSTART[win];
    while (i >= 0) {
        if (dsk_widget_hit(idx + i, mx, my) == 1) { return idx + i; }
        i = i - 1;
    }
    return 0 - 1;
}

fn dsk_hit_window(int mx, int my) -> int {
    int i = win_count - 1;
    while (i >= 0) {
        if (dsk_window_visible(i) == 1) {
            if (mx >= WIN_X[i] && mx < WIN_X[i] + WIN_W[i] &&
                my >= WIN_Y[i] && my < WIN_Y[i] + WIN_H[i]) {
                return i;
            }
        }
        i = i - 1;
    }
    return 0 - 1;
}

fn dsk_taskbar_hit(int mx, int my) -> int {
    if (DSK_TASKBAR_ON == 0 || G_YRES < 240) { return 0 - 1; }
    int bar_y = G_YRES - dsk_taskbar_h();
    if (my < bar_y) { return 0 - 1; }
    int i = 0;
    int bx = DSK_PAD + 108;
    while (i < win_count) {
        if (DSK_APP_MODE == 1 && i == DSK_ROOT) { i = i + 1; }
        else {
            int label_w = gui_text_width(WIN_TITLE[i], G_GUI_SCALE) + 28;
            if (mx >= bx && mx < bx + label_w) { return i; }
            bx = bx + label_w + 8;
            i = i + 1;
        }
    }
    return 0 - 1;
}

// ─── Editable input internals ────────────────────────────
fn _dsk_input_insert(int id, int ch) -> void {
    if (W_TXTP[id] == 0) { return; }
    char* tb = cast<char*>(W_TXTP[id]);
    int n = _str_len(cast<string>(tb));
    if (n >= DSK_INPUT_CAP - 1) { return; }
    int c = W_CARET[id];
    if (c < 0) { c = 0; }
    if (c > n) { c = n; }
    int i = n;
    while (i >= c) {
        *(tb + i + 1) = *(tb + i);
        i = i - 1;
    }
    *(tb + c) = ch;
    W_CARET[id] = c + 1;
    dsk_set_flag(id, WF_CHANGED, 1);
}

fn _dsk_input_backspace(int id) -> void {
    if (W_TXTP[id] == 0) { return; }
    char* tb = cast<char*>(W_TXTP[id]);
    int n = _str_len(cast<string>(tb));
    int c = W_CARET[id];
    if (c <= 0) { return; }
    if (c > n) { c = n; }
    int i = c - 1;
    while (i < n) {
        *(tb + i) = *(tb + i + 1);
        i = i + 1;
    }
    W_CARET[id] = c - 1;
    dsk_set_flag(id, WF_CHANGED, 1);
}

fn _dsk_input_delete(int id) -> void {
    if (W_TXTP[id] == 0) { return; }
    char* tb = cast<char*>(W_TXTP[id]);
    int n = _str_len(cast<string>(tb));
    int c = W_CARET[id];
    if (c < 0 || c >= n) { return; }
    int i = c;
    while (i < n) {
        *(tb + i) = *(tb + i + 1);
        i = i + 1;
    }
    dsk_set_flag(id, WF_CHANGED, 1);
}

fn _dsk_cycle_input(int dir) -> void {
    if (w_count <= 0) { return; }
    int start = DSK_FOCUS_WID;
    if (start < 0) { start = 0; }
    else { start = start + dir; }
    int i = 0;
    while (i < w_count) {
        int k = start + dir * i;
        while (k < 0) { k = k + w_count; }
        while (k >= w_count) { k = k - w_count; }
        if (W_TYPE[k] == WT_INPUT && dsk_widget_has_flag(k, WF_ENABLED) == 1 && dsk_widget_has_flag(k, WF_HIDDEN) == 0) {
            dsk_focus_widget(k);
            return;
        }
        i = i + 1;
    }
}

fn _dsk_process_keys() -> int {
    int result = 0 - 1;
    int k = gui_key_poll();
    while (k >= 0) {
        if (k == 9) {
            if (gui_shift_down() == 1) { _dsk_cycle_input(0 - 1); }
            else { _dsk_cycle_input(1); }
        } else if (k == 27) {
            dsk_clear_focus();
        } else if (DSK_FOCUS_WID >= 0) {
            int id = DSK_FOCUS_WID;
            if (k == 10) {
                result = id;
            } else if (k == 8) {
                _dsk_input_backspace(id);
            } else if (k == 127) {
                _dsk_input_delete(id);
            } else if (k == 130) {
                if (W_CARET[id] > 0) { W_CARET[id] = W_CARET[id] - 1; }
            } else if (k == 131) {
                int n = _str_len(dsk_widget_text(id));
                if (W_CARET[id] < n) { W_CARET[id] = W_CARET[id] + 1; }
            } else if (k == 132) {
                W_CARET[id] = 0;
            } else if (k == 133) {
                W_CARET[id] = _str_len(dsk_widget_text(id));
            } else if (k >= 32 && k <= 126) {
                _dsk_input_insert(id, k);
            }
        }
        k = gui_key_poll();
    }
    return result;
}

fn dsk_update() -> int {
    if (DSK_READY == 0) { return 0 - 1; }

    if (G_X11_ACTIVE == 1 && G_X11_CLOSE_REQ == 1) {
        DSK_RUNNING = 0;
        return 0 - 2;
    }

    DSK_FRAME = DSK_FRAME + 1;
    if (DSK_TOAST_TTL > 0) { DSK_TOAST_TTL = DSK_TOAST_TTL - 1; }

    gui_read_mouse();
    int mx = gui_mouse_x();
    int my = gui_mouse_y();
    int btn = gui_mouse_left();
    int click = gui_mouse_clicked();
    DSK_WHEEL = gui_mouse_wheel();

    DSK_CLICKED = 0 - 1;
    if (btn == 0) {
        int i = 0;
        while (i < w_count) {
            dsk_set_flag(i, WF_PRESSED, 0);
            i = i + 1;
        }
    }
    int key_click = _dsk_process_keys();
    if (key_click >= 0) { DSK_CLICKED = key_click; }

    int tb = 0 - 1;
    if (click == 1) { tb = dsk_taskbar_hit(mx, my); }
    if (tb >= 0) {
        dsk_focus_window(tb);
        dsk_draw_all();
        dsk_draw_cursor(mx, my);
        return 0 - 1;
    }

    int hit = dsk_hit_window(mx, my);
    DSK_HOVER_WIN = hit;
    int wid = 0 - 1;
    if (hit >= 0) {
        wid = dsk_find_widget_at(mx, my, hit);
        if (wid >= 0) {
            if (dsk_widget_has_flag(wid, WF_ENABLED) == 0 || dsk_widget_has_flag(wid, WF_HIDDEN) == 1) { wid = 0 - 1; }
        }
    }
    DSK_HOVER = wid;

    DSK_HOVER_EDGE = 0;
    if (hit >= 0 && DSK_RESIZE_EDGE == 0 && wid < 0) {
        int scifi_now = 0;
        if ((WIN_FLAGS[hit] / 4) - ((WIN_FLAGS[hit] / 4) / 2) * 2 == 1) { scifi_now = 1; }
        if (scifi_now == 1) {
            int lx = mx - WIN_X[hit];
            int ly = my - WIN_Y[hit];
            int zone = 6;
            if (lx <= zone) { DSK_HOVER_EDGE = DSK_HOVER_EDGE + 1; }
            if (lx >= WIN_W[hit] - zone - 1) { DSK_HOVER_EDGE = DSK_HOVER_EDGE + 2; }
            if (ly <= zone) { DSK_HOVER_EDGE = DSK_HOVER_EDGE + 4; }
            if (ly >= WIN_H[hit] - zone - 1) { DSK_HOVER_EDGE = DSK_HOVER_EDGE + 8; }
        }
    }

    if (DSK_WHEEL != 0 && wid >= 0 && W_TYPE[wid] == WT_LISTBOX) {
        int n = dsk_list_count(wid);
        int maxrows = (W_H[wid] - 8) / 20;
        int off = W_CARET[wid] + DSK_WHEEL;
        if (off > n - maxrows) { off = n - maxrows; }
        if (off < 0) { off = 0; }
        W_CARET[wid] = off;
    }

    // Hover state (disabled / hidden widgets never light up)
    int i = 0;
    while (i < w_count) {
        if (i == wid) { dsk_set_flag(i, WF_HOVER, 1); }
        else { dsk_set_flag(i, WF_HOVER, 0); }
        i = i + 1;
    }

    if (hit >= 0) {
        int wx = WIN_X[hit];
        int wy = WIN_Y[hit];
        int ww = WIN_W[hit];
        int header_h = DSK_TITLE_H;
        int is_scifi_hit = 0;
        if ((WIN_FLAGS[hit] / 4) - ((WIN_FLAGS[hit] / 4) / 2) * 2 == 1) {
            is_scifi_hit = 1;
            header_h = _sf_header_h(ww, WIN_H[hit]);
        }
        int cy = wy + header_h / 2;
        if (click == 1) {
            dsk_focus_window(hit);
            int title_area = 0;
            if (my >= wy && my < wy + header_h) {
                title_area = 1;
                if (DSK_APP_MODE == 1 && hit == DSK_ROOT && DSK_ROOT_CHROME == 0) { title_area = 0; }
            }
            if (title_area == 1) {

                if (is_scifi_hit == 1 && ww >= 220) {
                    // Sci-Fi Close Button
                    if (mx >= wx + ww - 36 && mx <= wx + ww - 10 && my >= wy && my <= wy + header_h) {
                        if (DSK_APP_MODE == 1 && hit == DSK_ROOT) { dsk_stop(); }
                        else { dsk_toggle_window(hit); }
                        dsk_draw_all();
                        return 0 - 1;
                    }
                    // Sci-Fi Maximize Button
                    if (mx >= wx + ww - 60 && mx <= wx + ww - 36 && my >= wy && my <= wy + header_h) {
                        if (DSK_APP_MODE == 1 && hit == DSK_ROOT && G_X11_ACTIVE == 1) {
                            if (G_SF_MAXIMIZED == 0) {
                                if (WIN_W[hit] != G_X11_WORK_W || WIN_H[hit] != G_X11_WORK_H) {
                                    G_SF_SAVED_X = G_X11_WIN_X;
                                    G_SF_SAVED_Y = G_X11_WIN_Y;
                                    G_SF_SAVED_W = WIN_W[hit];
                                    G_SF_SAVED_H = WIN_H[hit];
                                }
                                G_SF_MAXIMIZED = 1;
                                _x11_clear_shape();
                                _x11_resize_window(G_X11_WID, G_X11_WORK_X, G_X11_WORK_Y, G_X11_WORK_W, G_X11_WORK_H);
                                _x11_handle_resize(G_X11_WORK_W, G_X11_WORK_H);
                            } else {
                                G_SF_MAXIMIZED = 0;
                                int rw = G_SF_SAVED_W;
                                int rh = G_SF_SAVED_H;
                                if (rw <= 0) { rw = 960; }
                                if (rh <= 0) { rh = 680; }
                                _x11_resize_window(G_X11_WID, G_SF_SAVED_X, G_SF_SAVED_Y, rw, rh);
                                _x11_handle_resize(rw, rh);
                            }
                        } else {
                            dsk_maximize_window(hit);
                        }
                        dsk_draw_all();
                        return 0 - 1;
                    }
                    // Sci-Fi Minimize Button
                    if (mx >= wx + ww - 86 && mx <= wx + ww - 60 && my >= wy && my <= wy + header_h) {
                        if (DSK_APP_MODE == 1 && hit == DSK_ROOT && G_X11_ACTIVE == 1) {
                            _x11_iconify(G_X11_WID);
                        } else {
                            dsk_toggle_window(hit);
                        }
                        dsk_draw_all();
                        return 0 - 1;
                    }
                } else {
                    // Close
                    if (mx >= wx + ww - 26 && mx <= wx + ww - 10 && my >= cy - 8 && my <= cy + 8) {
                        if (DSK_APP_MODE == 1 && hit == DSK_ROOT) { dsk_stop(); }
                        else { dsk_toggle_window(hit); }
                        dsk_draw_all();
                        return 0 - 1;
                    }
                    // Minimize
                    if (mx >= wx + ww - 42 && mx <= wx + ww - 26 && my >= cy - 8 && my <= cy + 8) {
                        if (!(DSK_APP_MODE == 1 && hit == DSK_ROOT)) { dsk_toggle_window(hit); }
                        dsk_draw_all();
                        return 0 - 1;
                    }
                    // Maximize
                    if (mx >= wx + ww - 58 && mx <= wx + ww - 42 && my >= cy - 8 && my <= cy + 8) {
                        dsk_maximize_window(hit);
                        dsk_draw_all();
                        return 0 - 1;
                    }
                }
            }

            if (click == 1 && DSK_RESIZE_EDGE == 0 && DSK_HOVER_EDGE != 0 && wid < 0) {
                DSK_RESIZE_EDGE = DSK_HOVER_EDGE;
                DSK_RESIZE_WIN = hit;
                DSK_RESIZE_RX = G_MOUSE_ROOT_X;
                DSK_RESIZE_RY = G_MOUSE_ROOT_Y;
                DSK_RESIZE_W = WIN_W[hit];
                DSK_RESIZE_H = WIN_H[hit];
                DSK_RESIZE_X = WIN_X[hit];
                DSK_RESIZE_Y = WIN_Y[hit];
                if (G_X11_ACTIVE == 1 && DSK_APP_MODE == 1 && hit == DSK_ROOT) {
                    _x11_grab_pointer(G_X11_WID);
                }
                dsk_draw_all();
                return 0 - 1;
            }
        }

        if (wid >= 0) {
            int t = W_TYPE[wid];
            if (click == 1) {
                if (t == WT_BUTTON) {
                    dsk_set_flag(wid, WF_PRESSED, 1);
                    DSK_CLICKED = wid;
                }
                else if (t == WT_CHECKBOX || t == WT_SWITCH) {
                    dsk_widget_toggle(wid);
                    dsk_set_flag(wid, WF_CHANGED, 1);
                    DSK_CLICKED = wid;
                }
                else if (t == WT_SLIDER) {
                    DSK_SLIDER = wid;
                }
                else if (t == WT_INPUT) {
                    dsk_focus_widget(wid);
                    int rel = mx - (dsk_screen_x(wid) + 8);
                    int c = rel / (8 * G_GUI_SCALE);
                    if (c < 0) { c = 0; }
                    int n = _str_len(dsk_widget_text(wid));
                    if (c > n) { c = n; }
                    W_CARET[wid] = c;
                }
                else if (t == WT_LISTBOX) {
                    int offset = W_CARET[wid];
                    int rel = my - (dsk_screen_y(wid)) - 4;
                    int row = offset + rel / 20;
                    if (row >= 0 && row < dsk_list_count(wid)) {
                        W_VAL[wid] = row;
                        dsk_set_flag(wid, WF_CHANGED, 1);
                        DSK_CLICKED = wid;
                    }
                }
                else if (t == WT_TABS) {
                    int n = _tab_count(W_LBL[wid]);
                    int rel = mx - dsk_screen_x(wid);
                    int tw = W_W[wid] / n;
                    if (n > 0 && tw > 0) {
                        int idx = rel / tw;
                        if (idx >= 0 && idx < n) {
                            W_VAL[wid] = idx;
                            dsk_set_flag(wid, WF_CHANGED, 1);
                            DSK_CLICKED = wid;
                        }
                    }
                }
                if (t == WT_INPUT || t == WT_SLIDER || t == WT_LISTBOX || t == WT_TABS || t == WT_BUTTON) {
                    dsk_clear_focus();
                    if (t == WT_INPUT) { dsk_focus_widget(wid); }
                }
                // Drag floating windows by their title bar only
                if (my < wy + header_h && my >= wy) {
                    if (DSK_APP_MODE == 1 && hit == DSK_ROOT) {
                        if (G_X11_ACTIVE == 1) {
                            DSK_DRAG_ROOT_X11 = 1;
                            DSK_ROOT_DRAG_START_X = G_MOUSE_ROOT_X;
                            DSK_ROOT_DRAG_START_Y = G_MOUSE_ROOT_Y;
                            DSK_ROOT_WIN_START_X = G_X11_WIN_X;
                            DSK_ROOT_WIN_START_Y = G_X11_WIN_Y;
                        }
                    } else {
                        DSK_DRAG_WIN = hit;
                        DSK_DRAG_OX = mx - wx;
                        DSK_DRAG_OY = my - wy;
                    }
                }
            }
        } else {
            if (click == 1 && my < wy + header_h && my >= wy) {
                if (DSK_APP_MODE == 1 && hit == DSK_ROOT) {
                    if (G_X11_ACTIVE == 1) {
                        DSK_DRAG_ROOT_X11 = 1;
                        DSK_ROOT_DRAG_START_X = G_MOUSE_ROOT_X;
                        DSK_ROOT_DRAG_START_Y = G_MOUSE_ROOT_Y;
                        DSK_ROOT_WIN_START_X = G_X11_WIN_X;
                        DSK_ROOT_WIN_START_Y = G_X11_WIN_Y;
                    }
                } else {
                    DSK_DRAG_WIN = hit;
                    DSK_DRAG_OX = mx - WIN_X[hit];
                    DSK_DRAG_OY = my - WIN_Y[hit];
                }
            }
        }
    }

    if (DSK_DRAG_WIN >= 0) {
        if (btn == 1) {
            WIN_X[DSK_DRAG_WIN] = mx - DSK_DRAG_OX;
            WIN_Y[DSK_DRAG_WIN] = my - DSK_DRAG_OY;
            if (WIN_Y[DSK_DRAG_WIN] < 0) { WIN_Y[DSK_DRAG_WIN] = 0; }
        } else {
            DSK_DRAG_WIN = 0 - 1;
        }
    }

    if (DSK_DRAG_ROOT_X11 == 1) {
        if (btn == 1) {
            int dx = G_MOUSE_ROOT_X - DSK_ROOT_DRAG_START_X;
            int dy = G_MOUSE_ROOT_Y - DSK_ROOT_DRAG_START_Y;
            _x11_move_window(G_X11_WID, DSK_ROOT_WIN_START_X + dx, DSK_ROOT_WIN_START_Y + dy);
        } else {
            DSK_DRAG_ROOT_X11 = 0;
        }
    }

    if (DSK_RESIZE_EDGE != 0 && DSK_RESIZE_WIN >= 0) {
        if (btn == 1) {
            int dx = G_MOUSE_ROOT_X - DSK_RESIZE_RX;
            int dy = G_MOUSE_ROOT_Y - DSK_RESIZE_RY;
            int e = DSK_RESIZE_EDGE;
            int nx = DSK_RESIZE_X;
            int ny = DSK_RESIZE_Y;
            int nw = DSK_RESIZE_W;
            int nh = DSK_RESIZE_H;
            int minw = 220;
            int minh = 120;
            if (nw < minw) { minw = nw; }
            if (nh < minh) { minh = nh; }
            if ((e & 2) != 0) {
                nw = DSK_RESIZE_W + dx;
                if (nw < minw) { nw = minw; }
            }
            if ((e & 1) != 0) {
                nx = DSK_RESIZE_X + dx;
                nw = DSK_RESIZE_W - (nx - DSK_RESIZE_X);
                if (nw < minw) { nw = minw; nx = DSK_RESIZE_X + DSK_RESIZE_W - minw; }
            }
            if ((e & 8) != 0) {
                nh = DSK_RESIZE_H + dy;
                if (nh < minh) { nh = minh; }
            }
            if ((e & 4) != 0) {
                ny = DSK_RESIZE_Y + dy;
                nh = DSK_RESIZE_H - (ny - DSK_RESIZE_Y);
                if (nh < minh) { nh = minh; ny = DSK_RESIZE_Y + DSK_RESIZE_H - minh; }
            }
            if (G_X11_ACTIVE == 1 && DSK_APP_MODE == 1 && DSK_RESIZE_WIN == DSK_ROOT) {
                _x11_resize_window(G_X11_WID, nx, ny, nw, nh);
                WIN_X[DSK_RESIZE_WIN] = nx;
                WIN_Y[DSK_RESIZE_WIN] = ny;
                _x11_handle_resize(nw, nh);
            } else {
                WIN_X[DSK_RESIZE_WIN] = nx;
                WIN_Y[DSK_RESIZE_WIN] = ny;
            }
            WIN_W[DSK_RESIZE_WIN] = nw;
            WIN_H[DSK_RESIZE_WIN] = nh;
        } else {
            if (G_X11_ACTIVE == 1 && DSK_APP_MODE == 1 && DSK_RESIZE_WIN == DSK_ROOT) {
                _x11_ungrab_pointer();
            }
            DSK_RESIZE_EDGE = 0;
            DSK_RESIZE_WIN = 0 - 1;
        }
    }

    if (DSK_SLIDER >= 0) {
        if (btn == 1) {
            int wid2 = DSK_SLIDER;
            int sx = dsk_screen_x(wid2);
            int rel = mx - sx;
            int span = W_W[wid2] - 16;
            int rng = W_MAX[wid2] - W_MIN[wid2];
            int val = W_MIN[wid2];
            if (span > 0) { val = W_MIN[wid2] + rel * rng / span; }
            if (val < W_MIN[wid2]) { val = W_MIN[wid2]; }
            if (val > W_MAX[wid2]) { val = W_MAX[wid2]; }
            if (val != W_VAL[wid2]) { dsk_set_flag(wid2, WF_CHANGED, 1); }
            W_VAL[wid2] = val;
        } else {
            DSK_SLIDER = 0 - 1;
        }
    }

    dsk_draw_all();
    dsk_draw_cursor(mx, my);
    return DSK_CLICKED;
}

// Convenience frame: update + present + ~60 FPS pacing.
fn dsk_frame() -> int {
    int clicked = dsk_update();
    gui_present();
    sleep_ms(16);
    return clicked;
}

fn dsk_clicked_widget() -> int { return DSK_CLICKED; }
fn dsk_hovered_widget() -> int { return DSK_HOVER; }
fn dsk_hovered_window() -> int { return DSK_HOVER_WIN; }
fn dsk_mouse_wheel() -> int { return DSK_WHEEL; }
fn dsk_frame_count() -> int { return DSK_FRAME; }


fn dsk_msg(string s, int x, int y) -> void {
    gui_draw_text(x, y, s, TH_TEXT, TH_PANEL, G_GUI_SCALE);
}

// ═══════════════════════════════════════════════════════════════════════════
// SCI-FI HUD EXTENSION — merged from lib/gui_scifi_hud.mg
// Requires only the base definitions already present above.
// ═══════════════════════════════════════════════════════════════════════════

// ─────────────────────────────────────────────────────────────────────────
// 1.  SCI-FI COLOR PALETTE  (Neon Cyan / Tactical)
// ─────────────────────────────────────────────────────────────────────────
static const int SCI_CYAN       = 0x00FFDC;   // 0,255,220
static const int SCI_ORANGE     = 0xFF8C00;   // 255,140,0
static const int SCI_RED        = 0xFF283C;   // 255,40,60
static const int SCI_GREEN      = 0x28FF78;   // 40,255,120
static const int SCI_TEXT_PRI   = 0xC8F0FF;   // 200,240,255
static const int SCI_TEXT_SEC   = 0x648CAA;   // 100,140,170
static const int SCI_BORDER     = 0x00B4C8;   // 0,180,200
static const int SCI_GRID       = 0x003C50;   // 0,60,80
static const int SCI_BG         = 0x05080F;   // 5,8,15
static const int SCI_BG2        = 0x0A0F1E;   // 10,15,30
static const int SCI_AMBER      = 0xFFBF00;   // amber accent
static const int SCI_PURPLE     = 0x8A2BE2;   // electric purple
static const int SCI_WHITE      = 0xDCF0FF;   // near-white

// Matrix-rain column state (up to 64 active columns)
static int* RAIN_COL_X;
static int* RAIN_COL_Y;
static int* RAIN_COL_SPD;
static int  RAIN_INIT;

// Toast extended state (severity color)
static int DSK_TOAST_COLOR;
static int DSK_TOAST_SEV;

// Spinner animation tick shared counter (counts rendered frames)
// DSK_FRAME already exists in gui.mg — reuse it.

// ─────────────────────────────────────────────────────────────────────────
// HELPER: integer absolute value
// ─────────────────────────────────────────────────────────────────────────
fn _sci_abs(int v) -> int {
    if (v < 0) { return 0 - v; }
    return v;
}

// ─────────────────────────────────────────────────────────────────────────
// HELPER: integer square root (Newton-Raphson, integer-only)
// ─────────────────────────────────────────────────────────────────────────
fn _sci_isqrt(int n) -> int {
    if (n <= 0) { return 0; }
    int x = n;
    int xn = (x + 1) / 2;
    while (xn < x) {
        x = xn;
        xn = (x + n / x) / 2;
    }
    return x;
}

// ─────────────────────────────────────────────────────────────────────────
// HELPER: blend pixel with alpha (0=transparent, 255=opaque)
// re-exposed so callers don't need to know about _gui_blend_px signature
// ─────────────────────────────────────────────────────────────────────────
fn _sci_px(int x, int y, int color, int alpha) -> void {
    _gui_blend_px(x, y, color, alpha);
}

// ─────────────────────────────────────────────────────────────────────────
// HELPER: Bresenham line with per-pixel alpha
// ─────────────────────────────────────────────────────────────────────────
fn _sci_line_a(int x0, int y0, int x1, int y1, int color, int alpha) -> void {
    int dx = x1 - x0;
    if (dx < 0) { dx = 0 - dx; }
    int dy = y1 - y0;
    if (dy < 0) { dy = 0 - dy; }
    int sx = 1;
    if (x0 > x1) { sx = 0 - 1; }
    int sy = 1;
    if (y0 > y1) { sy = 0 - 1; }
    int err = dx - dy;
    int guard = 0;
    while (guard < 8192) {
        _sci_px(x0, y0, color, alpha);
        if (x0 == x1 && y0 == y1) { return; }
        int e2 = err * 2;
        if (e2 > (0 - dy)) { err = err - dy; x0 = x0 + sx; }
        if (e2 < dx) { err = err + dx; y0 = y0 + sy; }
        guard = guard + 1;
    }
}

// NOTE: lib/gui_scifi_hud.mg also defines gui_fill_chamfered_rect;
// the newer base implementation above is kept (HUD duplicate omitted).


// ─────────────────────────────────────────────────────────────────────────
// 2.  HEXAGON GRID BACKGROUND
//     Draws a tightly-packed flat-top hex grid over (x,y,w,h).
//     cell_size: circumscribed radius of each hex (20-40 px recommended).
//     color / alpha: hex edge color and transparency.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_hex_grid(int x, int y, int w, int h, int cell_size, int color, int alpha) -> void {
    if (w <= 0 || h <= 0 || cell_size <= 2) { return; }
    // Flat-top hex geometry:
    //   horiz distance between centres  = cell_size * 3 / 2
    //   vert  distance between centres  = cell_size * 866 / 1000  (≈ sqrt(3)/2 * cs)
    int hd = cell_size * 3 / 2;
    int vd = cell_size * 866 / 1000;
    int half_v = vd / 2;

    // 6 vertices of a flat-top hexagon (dx,dy) relative to centre.
    // Angles: 0°,60°,120°,180°,240°,300°
    // cos/sin pre-multiplied by cell_size:
    //   0°  : (cs,  0)
    //   60° : (cs/2, vd/2)
    //   120°: (-cs/2, vd/2)
    //   180°: (-cs, 0)
    //   240°: (-cs/2, -vd/2)
    //   300°: (cs/2, -vd/2)
    array<int, 6> vx;
    array<int, 6> vy;
    vx[0] = cell_size;      vy[0] = 0;
    vx[1] = cell_size / 2;  vy[1] = half_v;
    vx[2] = 0 - cell_size / 2; vy[2] = half_v;
    vx[3] = 0 - cell_size;  vy[3] = 0;
    vx[4] = 0 - cell_size / 2; vy[4] = 0 - half_v;
    vx[5] = cell_size / 2;  vy[5] = 0 - half_v;

    int col = 0;
    int cx = x + cell_size;
    while (cx < x + w + hd) {
        // Odd columns are shifted down by half_v
        int cy_off = 0;
        if ((col - col / 2 * 2) == 1) { cy_off = half_v; }
        int cy = y + half_v + cy_off;
        while (cy < y + h + vd) {
            // Draw the 6 edges of this hex
            int vi = 0;
            while (vi < 6) {
                int ni = vi + 1;
                if (ni >= 6) { ni = 0; }
                int ax = cx + vx[vi];
                int ay = cy + vy[vi];
                int bx = cx + vx[ni];
                int by = cy + vy[ni];
                // Clip to bounding box before drawing each edge
                if (!((ax < x && bx < x) || (ax > x + w && bx > x + w) ||
                      (ay < y && by < y) || (ay > y + h && by > y + h))) {
                    _sci_line_a(ax, ay, bx, by, color, alpha);
                }
                vi = vi + 1;
            }
            cy = cy + vd;
        }
        col = col + 1;
        cx = cx + hd;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// 3.  SCAN-LINE OVERLAY  (CRT / Interlaced effect)
//     Draws horizontal semi-transparent stripes every `spacing` pixels.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_scanlines(int x, int y, int w, int h, int spacing, int alpha) -> void {
    if (spacing <= 0) { spacing = 3; }
    if (alpha <= 0) { alpha = 20; }
    int color = gui_rgb(0, 0, 0);
    int sy = y;
    while (sy < y + h) {
        // Use _gui_blend_span_fp for efficiency: lfp/rfp are fixed-point (<<8)
        int lfp = x * 256;
        int rfp = (x + w - 1) * 256;
        _gui_blend_span_fp(lfp, rfp, sy, color, alpha);
        sy = sy + spacing;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// 4.  GLOW RECT  —  concentric rectangles with decreasing alpha
//     intensity: 1-10 (number of outer glow rings)
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_glow_rect(int x, int y, int w, int h, int color, int intensity) -> void {
    if (intensity < 1) { intensity = 1; }
    if (intensity > 8) { intensity = 8; }
    // Draw rings outward, fading alpha
    int i = intensity;
    while (i >= 1) {
        int alpha = 90 / i;    // outermost = weakest
        int ex = x - i;
        int ey = y - i;
        int ew = w + i * 2;
        int eh = h + i * 2;
        gui_draw_rounded_rect_ex(ex, ey, ew, eh, i + 2, 1, color, alpha);
        i = i - 1;
    }
    // Core border at full brightness
    gui_draw_rect(x, y, w, h, color);
}

// ─────────────────────────────────────────────────────────────────────────
// 5.  POWER GAUGE — Sci-Fi segment bar (standalone, not widget-bound)
//     Draws a segmented horizontal bar.  value/max_value: 0–max_value.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_gauge(int x, int y, int w, int h, int value, int max_value, int color) -> void {
    if (max_value <= 0) { max_value = 100; }
    if (value < 0) { value = 0; }
    if (value > max_value) { value = max_value; }

    int pct = value * 100 / max_value;
    int bg = gui_rgb(10, 20, 28);
    int seg_count = 20;
    int seg_gap = 2;
    int seg_w = (w - seg_gap * (seg_count - 1)) / seg_count;
    if (seg_w < 2) { seg_w = 2; }
    int active_segs = pct * seg_count / 100;

    // Background
    gui_fill_rect(x, y, w, h, bg);
    gui_draw_glow_rect(x, y, w, h, color, 2);

    int i = 0;
    while (i < seg_count) {
        int sx = x + i * (seg_w + seg_gap);
        // Pick segment color: gradient cyan->green for normal, orange at >80%, red at >93%
        int seg_col = bg;
        if (i < active_segs) {
            // gradient: mix cyan → green along bar length
            int t = i * 255 / seg_count;
            seg_col = gui_mix_color(color, gui_rgb(40, 255, 120), t);
            if (pct > 92) { seg_col = SCI_RED; }
            else if (pct > 80) { seg_col = SCI_ORANGE; }
        } else {
            seg_col = gui_rgb(15, 30, 38);
        }
        // Draw segment with tiny chamfer
        gui_fill_chamfered_rect(sx, y + 2, seg_w, h - 4, 1, seg_col);
        // Glow on active segments
        if (i < active_segs) {
            gui_fill_rect_alpha(sx, y + 1, seg_w, 2, seg_col, 80);
        }
        i = i + 1;
    }
}

fn gui_draw_gauge_vertical(int x, int y, int w, int h, int value, int max_value, int color) -> void {
    if (max_value <= 0) { max_value = 100; }
    if (value < 0) { value = 0; }
    if (value > max_value) { value = max_value; }

    int pct = value * 100 / max_value;
    int bg = gui_rgb(10, 20, 28);
    int seg_count = 16;
    int seg_gap = 2;
    int seg_h = (h - seg_gap * (seg_count - 1)) / seg_count;
    if (seg_h < 2) { seg_h = 2; }
    int active_segs = pct * seg_count / 100;

    gui_fill_rect(x, y, w, h, bg);
    gui_draw_glow_rect(x, y, w, h, color, 2);

    int i = 0;
    while (i < seg_count) {
        // Draw from bottom upward
        int seg_idx = seg_count - 1 - i;
        int sy = y + i * (seg_h + seg_gap);
        int seg_col = gui_rgb(15, 30, 38);
        if (seg_idx < active_segs) {
            int t = seg_idx * 255 / seg_count;
            seg_col = gui_mix_color(color, SCI_GREEN, t);
            if (pct > 92) { seg_col = SCI_RED; }
            else if (pct > 80) { seg_col = SCI_ORANGE; }
        }
        gui_fill_chamfered_rect(x + 2, sy, w - 4, seg_h, 1, seg_col);
        i = i + 1;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// 6.  RADIAL PROGRESS RING  (Donut / Arc)
//     Draws a filled donut from start_deg to end_deg (0=top, clockwise).
//     Uses 4×4 supersampling for anti-aliased edges.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_radial_ring(int cx, int cy, int outer_r, int inner_r, int start_deg, int end_deg, int color, int bg_color) -> void {
    if (outer_r <= 0 || inner_r < 0) { return; }
    if (inner_r >= outer_r) { inner_r = outer_r - 2; }

    // Convert degrees to scaled sin/cos via lookup (tenths of degree, 0=top/north, CW)
    // We iterate over every pixel in the bounding box and test.
    int bx = cx - outer_r - 1;
    int by = cy - outer_r - 1;
    int bw = (outer_r + 1) * 2 + 2;
    int bh = bw;

    // Normalise angles so start < end
    // We work in 1/10 degree units to avoid floats.
    // sin/cos approximation using Taylor: sin(x)≈x, cos(x)≈1-x²/2 for small x
    // For the angle test we use: atan2 approximation via cross-product sign.

    // Clamp degrees
    if (start_deg < 0) { start_deg = start_deg + 360; }
    if (end_deg < 0) { end_deg = end_deg + 360; }
    start_deg = start_deg - (start_deg / 360) * 360;
    end_deg = end_deg - (end_deg / 360) * 360;

    int px = bx;
    while (px < bx + bw) {
        int py = by;
        while (py < by + bh) {
            // 4×4 supersampling: accumulate coverage count
            int hits = 0;
            int si = 0;
            while (si < 4) {
                int sj = 0;
                while (sj < 4) {
                    // sub-pixel offset in 1/4 pixel steps
                    int spx = px * 4 + si;
                    int spy = py * 4 + sj;
                    int dx = spx - cx * 4;
                    int dy = spy - cy * 4;
                    int dist2 = dx * dx + dy * dy;
                    int out2 = outer_r * outer_r * 16;
                    int in2 = inner_r * inner_r * 16;
                    if (dist2 <= out2 && dist2 >= in2) {
                        // Angle test (atan2 replacement via octant):
                        // Rotate so that 0° = top (North) = (0,-1)
                        // angle in [0,360) CW from North
                        int adx = dx;
                        int ady = dy;
                        // Approximate angle using 8-way + fine interpolation
                        // Use cross product to determine CW placement between vectors
                        // start_vec and end_vec (in screen space: N=up=(0,-1)*r)
                        // We approximate angle in units of 360/1024 = 0.35 deg
                        // via atan2 = atan(adx/ady) with quadrant correction.
                        // Integer atan2: use table of 1024 steps
                        // --- Simplified: check arc using cross-product test ---
                        // Convert start_deg and end_deg to direction vectors (* 1024)
                        int sd = start_deg * 1024 / 360;
                        int ed = end_deg   * 1024 / 360;
                        // sin/cos using 1024-step approximation:
                        // sin(sd) ≈ sin_lut[sd], cos(sd) ≈ cos_lut[sd]
                        // We use the cross-product sign approach:
                        //   p is inside arc [start,end] iff:
                        //   cross(start_vec, p) >= 0  AND  cross(p, end_vec) >= 0
                        //   (for arcs < 180°; handle wrap otherwise)
                        // Direction vector from angle in degrees:
                        //   vx = sin(deg*PI/180), vy = -cos(deg*PI/180) (CW from N)
                        // Integer approx (units of 1024):
                        //   sin(d) ≈ d*1024/360 for d in [0,90] but need actual values
                        // We use a minimal 1D atan approximation:
                        //   angle_of_point = atan2(adx, -ady) mapped to [0,1023]
                        int angle_p = 0;
                        if (adx == 0 && ady == 0) {
                            sj = 4;
                        } else {
                            // Determine octant and approximate angle
                            // atan2(adx, -ady) in degrees * 10
                            // Use integer division and cross products
                            int ax2 = adx;
                            int ay2 = 0 - ady;  // rotate so N=(0,1)
                            if (ax2 < 0) { ax2 = 0 - ax2; }
                            if (ay2 < 0) { ay2 = 0 - ay2; }
                            // atan(ax2/ay2) in units of 90/(1024/4)
                            int ang_part = 0;
                            if (ay2 == 0) {
                                ang_part = 256;  // 90 degrees worth
                            } else {
                                ang_part = ax2 * 256 / ay2;
                                if (ang_part > 256) { ang_part = 256; }
                            }
                            // Map to quadrant
                            int qx = adx;
                            int qy = 0 - ady;
                            if (qx >= 0 && qy >= 0) { angle_p = ang_part; }
                            else if (qx >= 0 && qy < 0) { angle_p = 512 - ang_part; }
                            else if (qx < 0 && qy < 0) { angle_p = 512 + ang_part; }
                            else { angle_p = 1024 - ang_part; }

                            int ang_deg = angle_p * 360 / 1024;
                            // Test if inside arc [start_deg, end_deg] (CW)
                            int inside = 0;
                            if (start_deg <= end_deg) {
                                if (ang_deg >= start_deg && ang_deg < end_deg) {
                                    inside = 1;
                                }
                            } else {
                                // Wraps around 360
                                if (ang_deg >= start_deg || ang_deg < end_deg) {
                                    inside = 1;
                                }
                            }
                            if (inside == 1) { hits = hits + 1; }
                        }
                    }
                    sj = sj + 1;
                }
                si = si + 1;
            }

            if (hits > 0) {
                // Alpha proportional to coverage (0-16)
                int a = hits * 255 / 16;
                _gui_blend_px(px, py, color, a);
            } else {
                // Check if inside donut (bg ring)
                int dx2 = px - cx;
                int dy2 = py - cy;
                int d2 = dx2 * dx2 + dy2 * dy2;
                if (d2 <= outer_r * outer_r && d2 >= inner_r * inner_r) {
                    _gui_blend_px(px, py, bg_color, 60);
                }
            }
            py = py + 1;
        }
        px = px + 1;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// 7.  DATA STREAM / MATRIX RAIN
//     Columns of random ASCII digits raining downward.
//     Call once per frame.  density: 1-10.
//     Maintains static state (RAIN_COL_X/Y/SPD).
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_matrix_rain(int x, int y, int w, int h, int density, int color) -> void {
    if (density < 1) { density = 1; }
    if (density > 10) { density = 10; }

    // Lazy-init column arrays (max 64 columns)
    if (RAIN_INIT == 0) {
        RAIN_COL_X   = alloc<int>(64);
        RAIN_COL_Y   = alloc<int>(64);
        RAIN_COL_SPD = alloc<int>(64);
        int ci = 0;
        while (ci < 64) {
            RAIN_COL_X[ci]   = x + (ci * 11) - ((ci * 11) / w) * w;
            RAIN_COL_Y[ci]   = 0 - (ci * 23 - (ci * 23 / h) * h);
            RAIN_COL_SPD[ci] = 1 + (ci - (ci / 3) * 3);
            ci = ci + 1;
        }
        RAIN_INIT = 1;
    }

    int max_cols = density * 6;
    if (max_cols > 64) { max_cols = 64; }

    int ci = 0;
    while (ci < max_cols) {
        // Move column down each frame
        RAIN_COL_Y[ci] = RAIN_COL_Y[ci] + RAIN_COL_SPD[ci];
        if (RAIN_COL_Y[ci] > y + h + 20) {
            // Restart from top with slight randomness using column index
            RAIN_COL_Y[ci] = y - 20 - (ci * 7 - (ci * 7 / 50) * 50);
            RAIN_COL_X[ci] = x + (ci * 11 + DSK_FRAME * 3) - ((ci * 11 + DSK_FRAME * 3) / (w > 0 ? w : 1)) * (w > 0 ? w : 1);
        }

        // Draw a "tail" of characters (~8 chars tall)
        int tail = 8;
        int ti = 0;
        while (ti < tail) {
            int cy = RAIN_COL_Y[ci] - ti * 10;
            if (cy >= y && cy < y + h) {
                // Fade: head is bright, tail is dim
                int alpha = 220 - ti * 25;
                if (alpha < 20) { alpha = 20; }
                // Pick a "random" character: digit or letter based on position
                int ch_code = 48 + ((ci * 7 + ti * 13 + DSK_FRAME * 3) - ((ci * 7 + ti * 13 + DSK_FRAME * 3) / 10) * 10);
                // Draw character
                int col_draw = color;
                if (ti == 0) { col_draw = SCI_WHITE; }  // bright head
                gui_draw_char_fg(RAIN_COL_X[ci], cy, ch_code, col_draw, alpha);
            }
            ti = ti + 1;
        }
        ci = ci + 1;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// 8.  CROSSHAIR / RETICLE
//     Four line-segments with a gap in the centre.  Optional outer glow.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_crosshair(int cx, int cy, int size, int gap, int color) -> void {
    if (size <= 0) { size = 20; }
    if (gap < 0) { gap = 4; }

    // Top arm
    _sci_line_a(cx, cy - gap, cx, cy - gap - size, color, 220);
    // Bottom arm
    _sci_line_a(cx, cy + gap, cx, cy + gap + size, color, 220);
    // Left arm
    _sci_line_a(cx - gap, cy, cx - gap - size, cy, color, 220);
    // Right arm
    _sci_line_a(cx + gap, cy, cx + gap + size, cy, color, 220);

    // Small diagonal ticks at arm tips (45° corner marks)
    int tip = 4;
    gui_put_pixel(cx - gap - size, cy - 1, color);
    gui_put_pixel(cx - gap - size, cy + 1, color);
    gui_put_pixel(cx + gap + size, cy - 1, color);
    gui_put_pixel(cx + gap + size, cy + 1, color);
    gui_put_pixel(cx - 1, cy - gap - size, color);
    gui_put_pixel(cx + 1, cy - gap - size, color);
    gui_put_pixel(cx - 1, cy + gap + size, color);
    gui_put_pixel(cx + 1, cy + gap + size, color);

    // Glow halo (1-pixel outer ring with half alpha)
    _gui_blend_px(cx, cy - gap - 1, color, 60);
    _gui_blend_px(cx, cy + gap + 1, color, 60);
    _gui_blend_px(cx - gap - 1, cy, color, 60);
    _gui_blend_px(cx + gap + 1, cy, color, 60);
}

// ─────────────────────────────────────────────────────────────────────────
// 9.  TELEMETRY TEXT BAR  (`LABEL: ████████░░░░ 67%`)
//     label: short uppercase name, value/max_value: 0–max_value.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_telemetry(int x, int y, string label, int value, int max_value, int color) -> void {
    if (max_value <= 0) { max_value = 100; }
    if (value < 0) { value = 0; }
    if (value > max_value) { value = max_value; }

    int pct = value * 100 / max_value;
    int label_w = 80;
    int bar_x = x + label_w + 4;
    int bar_w = 100;
    int bar_h = 10;

    // Draw label
    gui_draw_text_fg(x, y, label, SCI_TEXT_SEC, 200);

    // Draw filled bar
    int filled = bar_w * pct / 100;
    int bar_col = color;
    if (pct > 90) { bar_col = SCI_RED; }
    else if (pct > 75) { bar_col = SCI_ORANGE; }

    gui_fill_rect(bar_x, y + 2, bar_w, bar_h, gui_rgb(10, 20, 28));
    gui_fill_rect(bar_x, y + 2, filled, bar_h, bar_col);
    gui_fill_rect_alpha(bar_x, y + 2, filled, 2, SCI_WHITE, 60);  // top shine
    gui_draw_rect(bar_x, y + 2, bar_w, bar_h, gui_rgb(0, 60, 80));

    // Draw percentage
    string pstr = dsk_itoa(pct);
    gui_draw_text_fg(bar_x + bar_w + 6, y, pstr, color, 220);
    gui_draw_text_fg(bar_x + bar_w + 24, y, "%", SCI_TEXT_SEC, 160);
}

// ─────────────────────────────────────────────────────────────────────────
// 10. SPINNER (standalone — WT_SPINNER widget draw already in gui.mg)
//     This is a free-standing version for HUD use without widget system.
//     8 dots orbit centre; active dot = cyan, dim dots = dark.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_spinner(int cx, int cy, int r, int frame) -> void {
    array<int, 8> ox;
    array<int, 8> oy;
    ox[0] = 0;        oy[0] = 0 - r;
    ox[1] = r * 7/10; oy[1] = 0 - r * 7/10;
    ox[2] = r;        oy[2] = 0;
    ox[3] = r * 7/10; oy[3] = r * 7/10;
    ox[4] = 0;        oy[4] = r;
    ox[5] = 0 - r * 7/10; oy[5] = r * 7/10;
    ox[6] = 0 - r;    oy[6] = 0;
    ox[7] = 0 - r * 7/10; oy[7] = 0 - r * 7/10;

    int active = (frame / 4) - (frame / 4 / 8) * 8;
    int i = 0;
    while (i < 8) {
        int dist = i - active;
        if (dist < 0) { dist = 0 - dist; }
        if (dist > 4) { dist = 8 - dist; }
        // brightness: active=255, fades with distance
        int bright = 255 - dist * 45;
        if (bright < 30) { bright = 30; }
        int dot_col = gui_mix_color(gui_rgb(10, 30, 40), SCI_CYAN, bright);
        int dot_r = 2;
        if (i == active) { dot_r = 3; }
        gui_fill_circle(cx + ox[i], cy + oy[i], dot_r, dot_col);
        i = i + 1;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// 11. TOAST NOTIFICATIONS (Sci-Fi style with severity)
//     severity: 0=info(cyan), 1=warning(orange), 2=error(red), 3=success(green)
//     TTL = 180 frames (~3 sec @ 60fps). Fade-out in last 60 frames.
// ─────────────────────────────────────────────────────────────────────────
fn dsk_toast_scifi(string msg, int severity) -> void {
    if (DSK_TOAST == 0) { return; }
    _str_copy(DSK_TOAST, msg, 120);
    DSK_TOAST_TTL = 180;
    DSK_TOAST_SEV = severity;
    if (severity == 0) { DSK_TOAST_COLOR = SCI_CYAN; }
    else if (severity == 1) { DSK_TOAST_COLOR = SCI_ORANGE; }
    else if (severity == 2) { DSK_TOAST_COLOR = SCI_RED; }
    else { DSK_TOAST_COLOR = SCI_GREEN; }
}

fn dsk_draw_toast_scifi() -> void {
    if (DSK_TOAST_TTL <= 0 || DSK_TOAST == 0) { return; }
    string text = cast<string>(DSK_TOAST);
    int tw = gui_text_width(text, G_GUI_SCALE);
    if (tw > G_XRES - 80) { tw = G_XRES - 80; }
    int bw = tw + 60;
    int bx = (G_XRES - bw) / 2;
    int by = G_YRES - 80;
    int bh = 40;

    // Fade-out alpha in last 60 frames
    int alpha = 240;
    if (DSK_TOAST_TTL < 60) { alpha = DSK_TOAST_TTL * 4; }
    if (alpha > 240) { alpha = 240; }

    int tcol = DSK_TOAST_COLOR;
    if (tcol == 0) { tcol = SCI_CYAN; }

    // Background panel
    gui_fill_rounded_rect_alpha(bx, by, bw, bh, 4, gui_rgb(5, 12, 20), alpha);
    // Glowing border
    gui_draw_rounded_rect_ex(bx, by, bw, bh, 4, 1, tcol, alpha);
    gui_draw_rounded_rect_ex(bx - 1, by - 1, bw + 2, bh + 2, 5, 1, tcol, alpha / 3);
    gui_draw_rounded_rect_ex(bx - 2, by - 2, bw + 4, bh + 4, 6, 1, tcol, alpha / 6);

    // Severity icon dot
    gui_fill_circle(bx + 18, by + bh / 2, 5, tcol);
    _gui_blend_px(bx + 18, by + bh / 2, SCI_WHITE, 180);

    // Message text
    gui_draw_text_fg(bx + 32, by + (bh - 14) / 2, text, tcol, alpha);
}

// ─────────────────────────────────────────────────────────────────────────
// 12. HEADER BAR (Sci-Fi HUD top strip)
//     title: centred. status: left with pulsing neon dot. Glow separator below.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_header_bar(int x, int y, int w, string title, string status) -> void {
    int h = 36;

    // Gradient background: black → dim cyan (left to right)
    gui_fill_gradient_h(x, y, w, h, gui_rgb(2, 4, 8), gui_rgb(0, 20, 30));

    // Bottom glow line
    gui_fill_rect(x, y + h - 1, w, 1, SCI_CYAN);
    gui_fill_rect_alpha(x, y + h - 2, w, 1, SCI_CYAN, 80);
    gui_fill_rect_alpha(x, y + h - 3, w, 1, SCI_CYAN, 30);

    // Corner bracket decorations (HUD aircraft style)
    gui_draw_corner_brackets(x, y, w, h, 10, SCI_CYAN);

    // Title (centred, scale 2)
    int tw = gui_text_width(title, 2);
    int tx = x + (w - tw) / 2;
    gui_draw_text(tx, y + (h - 16) / 2, title, SCI_CYAN, gui_rgb(0, 0, 0), 2);

    // Status dot + text (left side)
    // Pulsing dot: brightness oscillates using DSK_FRAME
    int pulse = (DSK_FRAME * 4 - (DSK_FRAME * 4 / 255) * 255);
    if (pulse > 127) { pulse = 255 - pulse; }
    int dot_bright = 150 + pulse;
    if (dot_bright > 255) { dot_bright = 255; }
    int dot_col = gui_mix_color(SCI_GREEN, gui_rgb(0, 80, 40), 255 - dot_bright);
    gui_fill_circle(x + 20, y + h / 2, 4, dot_col);
    _gui_blend_px(x + 20, y + h / 2, SCI_WHITE, dot_bright / 2);

    gui_draw_text_fg(x + 30, y + (h - 14) / 2, status, SCI_TEXT_SEC, 200);
}

// ─────────────────────────────────────────────────────────────────────────
// 13. CORNER BRACKETS (Viewfinder / HUD Frame)
//     L-shaped marks at all 4 corners, 2px thick.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_corner_brackets(int x, int y, int w, int h, int size, int color) -> void {
    if (size <= 0) { size = 12; }
    int r = x + w - 1;
    int b = y + h - 1;

    // Top-left
    gui_fill_rect(x, y, size, 2, color);
    gui_fill_rect(x, y, 2, size, color);
    // Top-right
    gui_fill_rect(r - size + 1, y, size, 2, color);
    gui_fill_rect(r - 1, y, 2, size, color);
    // Bottom-left
    gui_fill_rect(x, b - 1, size, 2, color);
    gui_fill_rect(x, b - size + 1, 2, size, color);
    // Bottom-right
    gui_fill_rect(r - size + 1, b - 1, size, 2, color);
    gui_fill_rect(r - 1, b - size + 1, 2, size, color);
}

// ─────────────────────────────────────────────────────────────────────────
// 14. DIGITAL CLOCK — 7-segment style
//     Each digit is 7 rectangles (a–g segments, standard layout).
//     seg_h: total digit height in pixels (40-60 recommended).
// ─────────────────────────────────────────────────────────────────────────

// Segment bitmask for digits 0-9: bits a=1,b=2,c=4,d=8,e=16,f=32,g=64
//   a
//  f b
//   g
//  e c
//   d
// 0=abc def, 1=bc, 2=abdeg, 3=abcdg, 4=bcfg, 5=acdfg, 6=acdefg, 7=abc
// 8=all, 9=abcdfg
fn _sci_seg_mask(int digit) -> int {
    if (digit == 0) { return 63; }   // a+b+c+d+e+f = 0b00111111
    if (digit == 1) { return 6; }    // b+c
    if (digit == 2) { return 91; }   // a+b+d+e+g   = 0b01011011
    if (digit == 3) { return 79; }   // a+b+c+d+g   = 0b01001111
    if (digit == 4) { return 102; }  // b+c+f+g     = 0b01100110
    if (digit == 5) { return 109; }  // a+c+d+f+g   = 0b01101101
    if (digit == 6) { return 125; }  // a+c+d+e+f+g = 0b01111101
    if (digit == 7) { return 7; }    // a+b+c
    if (digit == 8) { return 127; }  // all
    if (digit == 9) { return 111; }  // a+b+c+d+f+g = 0b01101111
    return 0;
}

fn gui_draw_7seg_digit(int x, int y, int digit, int seg_h, int color, int glow) -> void {
    int sw = seg_h / 2;         // segment length
    int st = 3;                 // segment thickness
    int mask = _sci_seg_mask(digit);
    int dim = gui_rgb(10, 25, 30);

    // Helper: draw or dim each segment
    // Segment layout (segments a..g):
    //   a = top horiz         (x+st, y,         sw, st)
    //   b = top-right vert    (x+sw, y+st,       st, sw)
    //   c = bot-right vert    (x+sw, y+sw+st,    st, sw)
    //   d = bot horiz         (x+st, y+sw*2,     sw, st)
    //   e = bot-left vert     (x,    y+sw+st,    st, sw)
    //   f = top-left vert     (x,    y+st,       st, sw)
    //   g = mid horiz         (x+st, y+sw,       sw, st)

    int col_a = dim; if ((mask - (mask / 1 * 0)) / 1 - ((mask - (mask / 1 * 0)) / 1 / 2) * 2 == 1) { col_a = color; }
    // Re-derive each bit cleanly
    int ba = mask - (mask / 2) * 2;
    int bb = (mask / 2) - (mask / 4) * 2;
    int bc = (mask / 4) - (mask / 8) * 2;
    int bd = (mask / 8) - (mask / 16) * 2;
    int be = (mask / 16) - (mask / 32) * 2;
    int bf = (mask / 32) - (mask / 64) * 2;
    int bg_bit = (mask / 64) - (mask / 128) * 2;

    // Draw all 7 segments (always; dim if off)
    int ca = dim; if (ba == 1) { ca = color; }
    int cb = dim; if (bb == 1) { cb = color; }
    int cc = dim; if (bc == 1) { cc = color; }
    int cd = dim; if (bd == 1) { cd = color; }
    int ce = dim; if (be == 1) { ce = color; }
    int cf = dim; if (bf == 1) { cf = color; }
    int cg = dim; if (bg_bit == 1) { cg = color; }

    // a: top horizontal
    gui_fill_chamfered_rect(x + st, y, sw, st, 1, ca);
    // b: top-right vertical
    gui_fill_chamfered_rect(x + sw, y + st, st, sw, 1, cb);
    // c: bottom-right vertical
    gui_fill_chamfered_rect(x + sw, y + sw + st * 2, st, sw, 1, cc);
    // d: bottom horizontal
    gui_fill_chamfered_rect(x + st, y + sw * 2 + st * 2, sw, st, 1, cd);
    // e: bottom-left vertical
    gui_fill_chamfered_rect(x, y + sw + st * 2, st, sw, 1, ce);
    // f: top-left vertical
    gui_fill_chamfered_rect(x, y + st, st, sw, 1, cf);
    // g: middle horizontal
    gui_fill_chamfered_rect(x + st, y + sw + st, sw, st, 1, cg);

    // Glow on active segments
    if (glow == 1) {
        if (ba == 1) { gui_fill_rect_alpha(x + st, y - 1, sw, 2, color, 60); }
        if (bg_bit == 1) { gui_fill_rect_alpha(x + st, y + sw + st - 1, sw, 2, color, 60); }
        if (bd == 1) { gui_fill_rect_alpha(x + st, y + sw * 2 + st * 2 + 1, sw, 2, color, 60); }
    }
}

fn gui_draw_digital_clock(int x, int y, int hh, int mm, int ss, int color) -> void {
    // Format: HH:MM:SS
    // Each digit cell = seg_h/2 wide + seg_h/2 tall approximation
    // seg_h = 40 gives a ~20px wide digit
    int seg_h = 40;
    int seg_w = seg_h / 2 + 6;  // effective digit column width
    int colon_w = 8;
    int gap = 4;

    int dx = x;
    // HH
    gui_draw_7seg_digit(dx,           y, hh / 10, seg_h, color, 1);
    gui_draw_7seg_digit(dx + seg_w,   y, hh - (hh / 10) * 10, seg_h, color, 1);
    dx = dx + seg_w * 2;
    // Colon
    int col_y1 = y + seg_h / 3;
    int col_y2 = y + seg_h * 2 / 3;
    gui_fill_circle(dx + colon_w / 2, col_y1, 2, color);
    gui_fill_circle(dx + colon_w / 2, col_y2, 2, color);
    dx = dx + colon_w + gap;
    // MM
    gui_draw_7seg_digit(dx,           y, mm / 10, seg_h, color, 1);
    gui_draw_7seg_digit(dx + seg_w,   y, mm - (mm / 10) * 10, seg_h, color, 1);
    dx = dx + seg_w * 2;
    // Colon
    gui_fill_circle(dx + colon_w / 2, col_y1, 2, color);
    gui_fill_circle(dx + colon_w / 2, col_y2, 2, color);
    dx = dx + colon_w + gap;
    // SS
    gui_draw_7seg_digit(dx,           y, ss / 10, seg_h, color, 1);
    gui_draw_7seg_digit(dx + seg_w,   y, ss - (ss / 10) * 10, seg_h, color, 1);
}

// ─────────────────────────────────────────────────────────────────────────
// 15. WAVEFORM / OSCILLOSCOPE
//     Draws a line chart of data[0..n-1] inside (x,y,w,h).
//     Fills between adjacent samples with vertical lines.
//     Faint grid in background.
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_waveform(int x, int y, int w, int h, int* data, int n, int color) -> void {
    if (n <= 0 || w <= 0 || h <= 0) { return; }

    // Background
    gui_fill_rect(x, y, w, h, gui_rgb(3, 7, 12));
    gui_draw_rect(x, y, w, h, SCI_GRID);

    // Grid lines (4 horizontal, 4 vertical)
    int gi = 1;
    while (gi < 4) {
        int gx = x + w * gi / 4;
        int gy = y + h * gi / 4;
        int gal = 40;
        _gui_blend_span_fp(x * 256, (x + w - 1) * 256, gy, SCI_GRID, gal);
        int gy2 = y;
        while (gy2 < y + h) {
            _gui_blend_px(gx, gy2, SCI_GRID, gal);
            gy2 = gy2 + 1;
        }
        gi = gi + 1;
    }

    // Find min/max of data for auto-scaling
    int dmin = data[0];
    int dmax = data[0];
    int di = 1;
    while (di < n) {
        if (data[di] < dmin) { dmin = data[di]; }
        if (data[di] > dmax) { dmax = data[di]; }
        di = di + 1;
    }
    int drange = dmax - dmin;
    if (drange <= 0) { drange = 1; }

    // Map data to pixel Y (top = max):  py = y + h - 1 - (v - dmin) * (h-2) / drange

    // Draw waveform using vertical fill between adjacent samples
    int prev_py = y + h - 1 - (data[0] - dmin) * (h - 2) / drange;
    int i = 1;
    while (i < n) {
        int px = x + (i - 1) * (w - 1) / (n - 1);
        int nx = x + i * (w - 1) / (n - 1);
        int py = y + h - 1 - (data[i] - dmin) * (h - 2) / drange;

        // Draw vertical column to fill between prev and cur y
        int col_top = prev_py;
        int col_bot = py;
        if (col_top > col_bot) {
            int tmp = col_top;
            col_top = col_bot;
            col_bot = tmp;
        }
        int col_x = (px + nx) / 2;
        int coly = col_top;
        while (coly <= col_bot) {
            _gui_blend_px(col_x, coly, color, 220);
            coly = coly + 1;
        }
        // Anti-aliased connecting line segment
        _sci_line_a(px, prev_py, nx, py, color, 200);

        // Glow pixel at top of line
        _gui_blend_px(col_x, col_top, SCI_WHITE, 80);

        prev_py = py;
        i = i + 1;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// BONUS: Blinking Dot / Status LED indicator
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_status_led(int cx, int cy, int r, int color, int frame) -> void {
    int pulse = (frame * 3) - ((frame * 3) / 256) * 256;
    if (pulse > 127) { pulse = 255 - pulse; }
    int a = 120 + pulse;
    if (a > 255) { a = 255; }
    gui_fill_circle(cx, cy, r, gui_darken(color, 180));
    _gui_blend_px(cx, cy, color, a);
    int outer = r + 3;
    int i = 0;
    while (i < 360) {
        int ix = cx + outer * (i < 90 ? i * 10 / 90 : (i < 180 ? (180 - i) * 10 / 90 : (i < 270 ? (0 - (i - 180) * 10 / 90) : (0 - (360 - i) * 10 / 90)))) / 10;
        int iy = cy + outer * (i < 90 ? (90 - i) * 10 / 90 : (i < 180 ? (0 - (i - 90) * 10 / 90) : (i < 270 ? (0 - (270 - i) * 10 / 90) : (i - 270) * 10 / 90))) / 10;
        _gui_blend_px(ix, iy, color, a / 4);
        i = i + 45;
    }
}

// ─────────────────────────────────────────────────────────────────────────
// BONUS: Radar sweep indicator (arc sweep animation)
// ─────────────────────────────────────────────────────────────────────────
fn gui_draw_radar_sweep(int cx, int cy, int r, int frame, int color) -> void {
    // Green scan line rotating CW
    int angle = (frame * 3) - ((frame * 3) / 360) * 360;
    // Draw background circle dim
    int ba = 0;
    while (ba < 360) {
        int ex = cx + r * (ba < 90 ? ba * 10 / 90 : (ba < 180 ? (180 - ba) * 10 / 90 : (ba < 270 ? (0 - (ba - 180) * 10 / 90) : (0 - (360 - ba) * 10 / 90)))) / 10;
        int ey = cy - r * (ba < 90 ? (90 - ba) * 10 / 90 : (ba < 180 ? (0 - (ba - 90) * 10 / 90) : (ba < 270 ? (0 - (270 - ba) * 10 / 90) : (ba - 270) * 10 / 90))) / 10;
        _gui_blend_px(ex, ey, SCI_GRID, 180);
        ba = ba + 2;
    }
    // Scan arm
    int sx = cx + r * (angle < 90 ? angle * 10 / 90 : (angle < 180 ? (180 - angle) * 10 / 90 : (angle < 270 ? (0 - (angle - 180) * 10 / 90) : (0 - (360 - angle) * 10 / 90)))) / 10;
    int sy = cy - r * (angle < 90 ? (90 - angle) * 10 / 90 : (angle < 180 ? (0 - (angle - 90) * 10 / 90) : (angle < 270 ? (0 - (270 - angle) * 10 / 90) : (angle - 270) * 10 / 90))) / 10;
    _sci_line_a(cx, cy, sx, sy, color, 200);
    // Fade trail
    _sci_line_a(cx, cy, (cx + sx) / 2, (cy + sy) / 2, color, 60);
}
