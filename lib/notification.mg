// =============================================================================
// notification.mg — Beautiful System & GUI Notification Library for Magnetar
// =============================================================================
// Provides:
//   1) Sleek, animated GNOME-style GUI toast notifications (stackable,
//      slide-in, fade-out, progress bar, icon badge, click-to-dismiss).
//   2) Native Linux Desktop OS notifications via notify-send (GNOME/DBus),
//      with proper icons, urgency, app-name and hints.
//   3) Optional live GNOME notification listener via dbus-monitor.
//   4) Optional LAN sink: every notification is broadcast as one JSON line to
//      authenticated Android clients (see lib/net_sink.mg).
//
// Usage:
//   use "gui.mg";
//   use "notification.mg";
//
//   notify_init(860, 480);
//   notify_set_app_name("My App");
//   notify_success("Saved", "Project compiled successfully.");
//   notify_system("Download complete", "image.png saved", NOTIFY_SUCCESS);
//   // Inside render loop:
//   notify_update(16);
//   notify_render();
// =============================================================================

use "gui.mg";
use "net_sink.mg";

extern fn get_timestamp() -> int;
extern fn sys_fork() -> int;
extern fn sys_execve(string path, char** argv, char** envp) -> int;
extern fn sys_access(string path, int mode) -> int;
extern fn sys_wait4(int pid, int* wstatus, int options, char* rusage) -> int;
extern fn sys_exit(int code) -> void;
extern fn sys_open(string path, int flags, int mode) -> int;
extern fn sys_close(int fd) -> int;
extern fn sys_read(int fd, char* buf, int count) -> int;
extern fn sys_pipe(char* fds) -> int;
extern fn sys_dup2(int oldfd, int newfd) -> int;
extern fn sys_fcntl(int fd, int cmd, int arg) -> int;
extern fn sys_kill(int pid, int sig) -> int;

const int NOTIFY_INFO    = 0;
const int NOTIFY_SUCCESS = 1;
const int NOTIFY_WARNING = 2;
const int NOTIFY_ERROR   = 3;
const int NOTIFY_ALARM   = 4;

const int NOTIFY_POS_TOP_RIGHT    = 0;
const int NOTIFY_POS_BOTTOM_RIGHT = 1;
const int NOTIFY_POS_TOP_CENTER   = 2;

const int NOTIFY_MAX_ITEMS = 6;

static int NTF_SCREEN_W = 860;
static int NTF_SCREEN_H = 520;
static int NTF_POSITION = 0; // NOTIFY_POS_TOP_RIGHT
static int NTF_INITIALIZED = 0;

static int* NTF_ACTIVE;
static int* NTF_KIND;
static int* NTF_ELAPSED;
static int* NTF_DURATION;
static char** NTF_TITLES;
static char** NTF_MSGS;
static char** NTF_ENVP;
static char*  NTF_ENV_BLOB;
static char*  NTF_APP_NAME_STR;
static char*  NTF_ID_BUF;
static int    NTF_SEQ = 0;

// Live GNOME / D-Bus listener state
static int   NTF_LISTEN_PID = -1;
static int   NTF_LISTEN_FD  = -1;
static int   NTF_IN_NOTIFY  = 0;
static int   NTF_STR_IDX    = 0;
static char* NTF_LBUF;
static int   NTF_LBUF_LEN   = 0;
static char* NTF_APP_NAME;
static char* NTF_SUMMARY;

fn _ntf_clamp(int v, int lo, int hi) -> int {
    if (v < lo) { return lo; }
    if (v > hi) { return hi; }
    return v;
}

fn _ntf_accent(int kind) -> int {
    if (kind == NOTIFY_SUCCESS) { return 0x4ADE80; }
    if (kind == NOTIFY_WARNING) { return 0xFBBF24; }
    if (kind == NOTIFY_ERROR)   { return 0xF87171; }
    if (kind == NOTIFY_ALARM)   { return 0xC084FC; }
    return 0x38BDF8; // NOTIFY_INFO
}

fn _ntf_accent_soft(int kind) -> int {
    if (kind == NOTIFY_SUCCESS) { return 0x163A2A; }
    if (kind == NOTIFY_WARNING) { return 0x3A2F12; }
    if (kind == NOTIFY_ERROR)   { return 0x3A171A; }
    if (kind == NOTIFY_ALARM)   { return 0x2D1A3A; }
    return 0x12283A;
}

fn _ntf_kind_label(int kind) -> string {
    if (kind == NOTIFY_SUCCESS) { return "SUCCESS"; }
    if (kind == NOTIFY_WARNING) { return "WARNING"; }
    if (kind == NOTIFY_ERROR)   { return "ERROR"; }
    if (kind == NOTIFY_ALARM)   { return "ALARM"; }
    return "INFO";
}

fn _ntf_icon_char(int kind) -> string {
    if (kind == NOTIFY_SUCCESS) { return "v"; }
    if (kind == NOTIFY_WARNING) { return "!"; }
    if (kind == NOTIFY_ERROR)   { return "x"; }
    if (kind == NOTIFY_ALARM)   { return "@"; }
    return "i";
}

fn _ntf_icon_name(int kind) -> string {
    if (kind == NOTIFY_SUCCESS) { return "emblem-ok-symbolic"; }
    if (kind == NOTIFY_WARNING) { return "dialog-warning-symbolic"; }
    if (kind == NOTIFY_ERROR)   { return "dialog-error-symbolic"; }
    if (kind == NOTIFY_ALARM)   { return "alarm-symbolic"; }
    return "dialog-information-symbolic";
}

fn _ntf_urgency(int kind) -> string {
    if (kind == NOTIFY_ERROR || kind == NOTIFY_ALARM) { return "critical"; }
    if (kind == NOTIFY_WARNING) { return "normal"; }
    return "normal";
}

// Android-side levels: low | normal | critical
fn _ntf_lan_urgency(int kind) -> string {
    if (kind == NOTIFY_ERROR || kind == NOTIFY_ALARM) { return "critical"; }
    if (kind == NOTIFY_INFO) { return "low"; }
    return "normal";
}

fn _ntf_make_id(int seq) -> string {
    char* b = NTF_ID_BUF;
    *(b + 0) = 'n';
    *(b + 1) = 't';
    *(b + 2) = 'f';
    *(b + 3) = '-';
    char* tmp = alloc<char>(24);
    int k = 0;
    int v = seq;
    while (v > 0 && k < 20) {
        *(tmp + k) = cast<char>(48 + (v % 10));
        k = k + 1;
        v = v / 10;
    }
    int pos = 4;
    k = k - 1;
    while (k >= 0) {
        *(b + pos) = *(tmp + k);
        pos = pos + 1;
        k = k - 1;
    }
    *(b + pos) = 0;
    free(tmp);
    return cast<string>(b);
}

// Publish to the LAN sink. Pure fire-and-forget: the sink never blocks.
fn _ntf_publish(int kind, string title, string message) -> void {
    if (NTF_INITIALIZED == 0) { return; }
    NTF_SEQ = NTF_SEQ + 1;
    net_sink_publish(_ntf_make_id(NTF_SEQ), cast<string>(NTF_APP_NAME_STR),
                     title, message, _ntf_lan_urgency(kind), get_timestamp());
}

// LAN control surface -------------------------------------------------------

fn notify_lan_enable(int port, string token) -> bool {
    if (NTF_INITIALIZED == 0) { notify_init(860, 520); }
    return net_sink_init(port, token);
}

fn notify_lan_disable() -> void {
    net_sink_shutdown();
}

fn notify_lan_poll() -> void {
    net_sink_poll();
}

fn notify_lan_clients() -> int {
    return net_sink_client_count();
}

fn _ntf_strdup(string s) -> char* {
    if (s == null) {
        char* empty = alloc<char>(1);
        empty[0] = 0;
        return empty;
    }
    char* src = cast<char*>(s);
    int n = 0;
    while (*(src + n) != 0 && n < 300) { n = n + 1; }
    char* out = alloc<char>(n + 1);
    int i = 0;
    while (i < n) {
        *(out + i) = *(src + i);
        i = i + 1;
    }
    *(out + n) = 0;
    return out;
}

fn _ntf_copy_str(char* dst, string src, int maxn) -> void {
    if (dst == null) { return; }
    if (src == null) { *dst = 0; return; }
    char* s = cast<char*>(src);
    int i = 0;
    while (*(s + i) != 0 && i < maxn - 1) {
        *(dst + i) = *(s + i);
        i = i + 1;
    }
    *(dst + i) = 0;
}

fn notify_set_app_name(string name) -> void {
    if (NTF_INITIALIZED == 0) { notify_init(860, 520); }
    _ntf_copy_str(NTF_APP_NAME_STR, name, 64);
}

fn notify_init(int screen_w, int screen_h) -> void {
    NTF_SCREEN_W = screen_w > 0 ? screen_w : 860;
    NTF_SCREEN_H = screen_h > 0 ? screen_h : 520;
    if (NTF_INITIALIZED == 0) {
        NTF_ACTIVE   = alloc<int>(NOTIFY_MAX_ITEMS);
        NTF_KIND     = alloc<int>(NOTIFY_MAX_ITEMS);
        NTF_ELAPSED  = alloc<int>(NOTIFY_MAX_ITEMS);
        NTF_DURATION = alloc<int>(NOTIFY_MAX_ITEMS);
        NTF_TITLES   = alloc<char*>(NOTIFY_MAX_ITEMS);
        NTF_MSGS     = alloc<char*>(NOTIFY_MAX_ITEMS);
        int i = 0;
        while (i < NOTIFY_MAX_ITEMS) {
            NTF_ACTIVE[i] = 0;
            NTF_KIND[i] = 0;
            NTF_ELAPSED[i] = 0;
            NTF_DURATION[i] = 0;
            NTF_TITLES[i] = null;
            NTF_MSGS[i] = null;
            i = i + 1;
        }
        NTF_APP_NAME_STR = alloc<char>(64);
        _ntf_copy_str(NTF_APP_NAME_STR, "Magnetar", 64);
        NTF_ID_BUF = alloc<char>(32);
        NTF_SEQ = 0;
        NTF_ENVP = alloc<char*>(128);
        NTF_ENV_BLOB = null;
        int e_cnt = 0;
        int efd = sys_open("/proc/self/environ", 0, 0);
        if (efd >= 0) {
            NTF_ENV_BLOB = alloc<char>(16384);
            int n = sys_read(efd, NTF_ENV_BLOB, 16383);
            sys_close(efd);
            if (n > 0) {
                *(NTF_ENV_BLOB + n) = 0;
                int p = 0;
                while (p < n && e_cnt < 126) {
                    NTF_ENVP[e_cnt] = NTF_ENV_BLOB + p;
                    e_cnt = e_cnt + 1;
                    while (p < n && *(NTF_ENV_BLOB + p) != 0) { p = p + 1; }
                    p = p + 1;
                }
            }
        }
        if (e_cnt == 0) {
            NTF_ENVP[0] = cast<char*>("PATH=/usr/local/bin:/usr/bin:/bin");
            NTF_ENVP[1] = cast<char*>("DISPLAY=:0");
            NTF_ENVP[2] = cast<char*>("HOME=/tmp");
            e_cnt = 3;
        }
        NTF_ENVP[e_cnt] = null;
        NTF_LBUF = alloc<char>(4096);
        NTF_LBUF_LEN = 0;
        NTF_APP_NAME = alloc<char>(128);
        NTF_SUMMARY  = alloc<char>(256);
        NTF_APP_NAME[0] = 0;
        NTF_SUMMARY[0] = 0;
        NTF_INITIALIZED = 1;
    }
}

fn notify_set_screen(int screen_w, int screen_h) -> void {
    if (screen_w > 0) { NTF_SCREEN_W = screen_w; }
    if (screen_h > 0) { NTF_SCREEN_H = screen_h; }
}

fn notify_set_position(int pos) -> void {
    NTF_POSITION = pos;
}

fn _ntf_dismiss_slot(int idx) -> void {
    if (idx < 0 || idx >= NOTIFY_MAX_ITEMS) { return; }
    NTF_ACTIVE[idx] = 0;
    if (NTF_TITLES[idx] != null) { free(NTF_TITLES[idx]); NTF_TITLES[idx] = null; }
    if (NTF_MSGS[idx] != null)   { free(NTF_MSGS[idx]);   NTF_MSGS[idx] = null; }
}

fn notify_clear_all() -> void {
    if (NTF_INITIALIZED == 0) { return; }
    int i = 0;
    while (i < NOTIFY_MAX_ITEMS) {
        _ntf_dismiss_slot(i);
        i = i + 1;
    }
}

fn notify_push(int kind, string title, string message, int duration_ms) -> int {
    if (NTF_INITIALIZED == 0) { notify_init(860, 520); }
    if (duration_ms < 1200) { duration_ms = 1200; }
    _ntf_publish(kind, title, message);

    // Find free slot; if full, evict oldest (slot 0) and shift
    int slot = -1;
    int i = 0;
    while (i < NOTIFY_MAX_ITEMS) {
        if (NTF_ACTIVE[i] == 0) { slot = i; break; }
        i = i + 1;
    }
    if (slot < 0) {
        _ntf_dismiss_slot(0);
        int k = 1;
        while (k < NOTIFY_MAX_ITEMS) {
            NTF_ACTIVE[k - 1]   = NTF_ACTIVE[k];
            NTF_KIND[k - 1]     = NTF_KIND[k];
            NTF_ELAPSED[k - 1]  = NTF_ELAPSED[k];
            NTF_DURATION[k - 1] = NTF_DURATION[k];
            NTF_TITLES[k - 1]   = NTF_TITLES[k];
            NTF_MSGS[k - 1]     = NTF_MSGS[k];
            k = k + 1;
        }
        slot = NOTIFY_MAX_ITEMS - 1;
        NTF_ACTIVE[slot] = 0;
        NTF_TITLES[slot] = null;
        NTF_MSGS[slot]   = null;
    }

    NTF_ACTIVE[slot]   = 1;
    NTF_KIND[slot]     = kind;
    NTF_ELAPSED[slot]  = 0;
    NTF_DURATION[slot] = duration_ms;
    NTF_TITLES[slot]   = _ntf_strdup(title);
    NTF_MSGS[slot]     = _ntf_strdup(message);
    return slot;
}

fn notify_info(string title, string message) -> int {
    return notify_push(NOTIFY_INFO, title, message, 3800);
}

fn notify_success(string title, string message) -> int {
    return notify_push(NOTIFY_SUCCESS, title, message, 3600);
}

fn notify_warn(string title, string message) -> int {
    return notify_push(NOTIFY_WARNING, title, message, 4600);
}

fn notify_error(string title, string message) -> int {
    return notify_push(NOTIFY_ERROR, title, message, 5600);
}

fn notify_alarm(string title, string message) -> int {
    return notify_push(NOTIFY_ALARM, title, message, 6500);
}

// Send a native OS desktop notification via /usr/bin/notify-send (non-blocking).
// Shows in GNOME notification center with proper icon, urgency and app name.
fn _ntf_system_impl(string title, string message, int kind) -> bool {
    if (NTF_INITIALIZED == 0) { notify_init(860, 520); }
    string bin = "/usr/bin/notify-send";
    if (sys_access(bin, 1) != 0) { return false; }

    string urgency = _ntf_urgency(kind);
    string icon = _ntf_icon_name(kind);
    char* hint = alloc<char>(64);
    _ntf_copy_str(hint, "string:desktop-entry:magnetar", 64);
    if (kind == NOTIFY_ALARM) {
        _ntf_copy_str(hint, "string:category:alarm", 64);
    } else if (kind == NOTIFY_SUCCESS) {
        _ntf_copy_str(hint, "string:category:transfer.complete", 64);
    }

    int pid = sys_fork();
    if (pid == 0) {
        char** argv = alloc<char*>(14);
        argv[0]  = cast<char*>(bin);
        argv[1]  = cast<char*>("-u");
        argv[2]  = cast<char*>(urgency);
        argv[3]  = cast<char*>("-a");
        argv[4]  = NTF_APP_NAME_STR;
        argv[5]  = cast<char*>("-i");
        argv[6]  = cast<char*>(icon);
        argv[7]  = cast<char*>("-h");
        argv[8]  = hint;
        argv[9]  = cast<char*>("--");
        argv[10] = cast<char*>(title);
        argv[11] = cast<char*>(message);
        argv[12] = null;
        sys_execve(bin, argv, NTF_ENVP);
        sys_exit(127);
    }
    free(hint);
    if (pid < 0) { return false; }
    // Reap asynchronously without blocking if already exited
    int status = 0;
    sys_wait4(pid, &status, 1, null); // WNOHANG = 1
    return true;
}

fn notify_system(string title, string message, int kind) -> bool {
    bool ok = _ntf_system_impl(title, message, kind);
    if (ok) { _ntf_publish(kind, title, message); }
    return ok;
}

// Convenience: push GUI toast AND native GNOME notification at once.
// notify_push() performs the single LAN publish so nothing is duplicated.
fn notify(string title, string message, int kind) -> int {
    _ntf_system_impl(title, message, kind);
    return notify_push(kind, title, message, 4200);
}

// =============================================================================
// Live GNOME / D-Bus Desktop Notification Listener
// =============================================================================

fn _ntf_contains_ci(char* hay, string needle) -> bool {
    if (hay == null || needle == null) { return false; }
    char* np = cast<char*>(needle);
    int i = 0;
    while (*(hay + i) != 0) {
        int j = 0;
        while (*(np + j) != 0 && *(hay + i + j) != 0) {
            int c1 = cast<int>(*(hay + i + j));
            int c2 = cast<int>(*(np + j));
            if (c1 >= 65 && c1 <= 90) { c1 = c1 + 32; }
            if (c2 >= 65 && c2 <= 90) { c2 = c2 + 32; }
            if (c1 != c2) { break; }
            j = j + 1;
        }
        if (*(np + j) == 0) { return true; }
        i = i + 1;
    }
    return false;
}

fn _ntf_extract_quoted(char* line, char* out, int max_out) -> bool {
    int i = 0;
    while (*(line + i) != 0 && *(line + i) != 34) { i = i + 1; } // '"'
    if (*(line + i) != 34) { return false; }
    i = i + 1;
    int k = 0;
    while (*(line + i) != 0 && k < max_out - 1) {
        int ch = cast<int>(*(line + i));
        if (ch == 92 && *(line + i + 1) != 0) { // '\\'
            int nxt = cast<int>(*(line + i + 1));
            if (nxt == 110) { *(out + k) = 32; } // \n -> space
            else { *(out + k) = *(line + i + 1); }
            k = k + 1;
            i = i + 2;
            continue;
        }
        if (ch == 34) { break; }
        *(out + k) = *(line + i);
        k = k + 1;
        i = i + 1;
    }
    *(out + k) = 0;
    return true;
}

fn _ntf_process_dbus_line(char* line) -> void {
    if (_ntf_contains_ci(line, "member=notify")) {
        NTF_IN_NOTIFY = 1;
        NTF_STR_IDX = 0;
        NTF_APP_NAME[0] = 0;
        NTF_SUMMARY[0] = 0;
        return;
    }
    if (NTF_IN_NOTIFY == 0) { return; }

    // Look for `   string "..."` lines
    int i = 0;
    while (*(line + i) == 32 || *(line + i) == 9) { i = i + 1; }
    if (_ntf_contains_ci(line + i, "string \"") == false) { return; }

    char* val = alloc<char>(256);
    if (_ntf_extract_quoted(line + i, val, 256)) {
        if (NTF_STR_IDX == 0) {
            int k = 0;
            while (*(val + k) != 0 && k < 127) { *(NTF_APP_NAME + k) = *(val + k); k = k + 1; }
            *(NTF_APP_NAME + k) = 0;
        } else if (NTF_STR_IDX == 2) {
            int k = 0;
            while (*(val + k) != 0 && k < 255) { *(NTF_SUMMARY + k) = *(val + k); k = k + 1; }
            *(NTF_SUMMARY + k) = 0;
        } else if (NTF_STR_IDX == 3) {
            int kind = NOTIFY_INFO;
            if (_ntf_contains_ci(NTF_APP_NAME, "whatsapp") || _ntf_contains_ci(NTF_SUMMARY, "whatsapp")) {
                kind = NOTIFY_SUCCESS;
            } else if (_ntf_contains_ci(NTF_APP_NAME, "youtube") || _ntf_contains_ci(NTF_SUMMARY, "youtube")) {
                kind = NOTIFY_ERROR;
            } else if (_ntf_contains_ci(NTF_APP_NAME, "telegram") || _ntf_contains_ci(NTF_SUMMARY, "telegram")) {
                kind = NOTIFY_INFO;
            } else if (_ntf_contains_ci(NTF_APP_NAME, "clock") || _ntf_contains_ci(NTF_APP_NAME, "alarm")) {
                kind = NOTIFY_ALARM;
            } else if (_ntf_contains_ci(NTF_APP_NAME, "warn")) {
                kind = NOTIFY_WARNING;
            } else if (_ntf_contains_ci(NTF_APP_NAME, "error") || _ntf_contains_ci(NTF_APP_NAME, "fail")) {
                kind = NOTIFY_ERROR;
            }

            char* full_title = alloc<char>(256);
            int p = 0;
            if (NTF_APP_NAME[0] != 0) {
                int j = 0;
                while (*(NTF_APP_NAME + j) != 0 && p < 60) { *(full_title + p) = *(NTF_APP_NAME + j); p = p + 1; j = j + 1; }
                *(full_title + p) = 58; p = p + 1; // ':'
                *(full_title + p) = 32; p = p + 1; // ' '
            }
            int s = 0;
            while (*(NTF_SUMMARY + s) != 0 && p < 254) { *(full_title + p) = *(NTF_SUMMARY + s); p = p + 1; s = s + 1; }
            *(full_title + p) = 0;

            notify_push(kind, cast<string>(full_title), cast<string>(val), 5500);
            free(full_title);
            NTF_IN_NOTIFY = 0;
        }
        NTF_STR_IDX = NTF_STR_IDX + 1;
    }
    free(val);
}

fn notify_listen_open() -> bool {
    if (NTF_INITIALIZED == 0) { notify_init(860, 520); }
    if (NTF_LISTEN_FD >= 0) { return true; }
    string bin = "/usr/bin/dbus-monitor";
    if (sys_access(bin, 1) != 0) { return false; }

    char* pfds = alloc<char>(8);
    if (sys_pipe(pfds) != 0) { free(pfds); return false; }
    int rfd = *(cast<int*>(pfds));
    int wfd = *(cast<int*>(pfds) + 1);
    free(pfds);

    int pid = sys_fork();
    if (pid == 0) {
        sys_close(rfd);
        sys_dup2(wfd, 1);
        sys_close(wfd);
        char** argv = alloc<char*>(4);
        argv[0] = cast<char*>(bin);
        argv[1] = cast<char*>("--session");
        argv[2] = cast<char*>("interface='org.freedesktop.Notifications',member='Notify'");
        argv[3] = null;
        sys_execve(bin, argv, NTF_ENVP);
        sys_exit(127);
    }
    sys_close(wfd);
    if (pid < 0) { sys_close(rfd); return false; }

    // Set read end to O_NONBLOCK (2048)
    int flags = sys_fcntl(rfd, 3, 0); // F_GETFL = 3
    if (flags >= 0) { sys_fcntl(rfd, 4, flags + 2048); } // F_SETFL = 4

    NTF_LISTEN_PID = pid;
    NTF_LISTEN_FD  = rfd;
    NTF_LBUF_LEN   = 0;
    NTF_IN_NOTIFY  = 0;
    return true;
}

fn notify_listen_poll() -> void {
    if (NTF_LISTEN_FD < 0) { return; }
    char* tmp = alloc<char>(1024);
    int n = sys_read(NTF_LISTEN_FD, tmp, 1024);
    while (n > 0) {
        int i = 0;
        while (i < n) {
            int ch = cast<int>(*(tmp + i));
            if (ch == 10) { // '\n'
                *(NTF_LBUF + NTF_LBUF_LEN) = 0;
                _ntf_process_dbus_line(NTF_LBUF);
                NTF_LBUF_LEN = 0;
            } else if (NTF_LBUF_LEN < 4094) {
                *(NTF_LBUF + NTF_LBUF_LEN) = *(tmp + i);
                NTF_LBUF_LEN = NTF_LBUF_LEN + 1;
            }
            i = i + 1;
        }
        n = sys_read(NTF_LISTEN_FD, tmp, 1024);
    }
    free(tmp);
}

fn notify_listen_close() -> void {
    if (NTF_LISTEN_FD >= 0) {
        sys_close(NTF_LISTEN_FD);
        NTF_LISTEN_FD = -1;
    }
    if (NTF_LISTEN_PID > 0) {
        sys_kill(NTF_LISTEN_PID, 15);
        int st = 0;
        sys_wait4(NTF_LISTEN_PID, &st, 0, null);
        NTF_LISTEN_PID = -1;
    }
}

fn _ntf_card_w() -> int {
    int w = NTF_SCREEN_W - 36;
    if (w > 360) { w = 360; }
    if (w < 280) { w = 280; }
    return w;
}

fn _ntf_card_h() -> int { return 86; }

fn _ntf_card_x(int card_w, int elapsed) -> int {
    int base_x = NTF_SCREEN_W - card_w - 18;
    if (NTF_POSITION == NOTIFY_POS_TOP_CENTER) {
        base_x = (NTF_SCREEN_W - card_w) / 2;
        return base_x;
    }
    // Smooth slide-in during first 260ms (ease-out)
    if (elapsed < 260) {
        int rem = 260 - elapsed;
        int offset = (rem * rem * 260) / (260 * 260);
        return base_x + offset;
    }
    return base_x;
}

fn _ntf_card_y(int stack_idx, int card_h, int elapsed) -> int {
    int gap = 10;
    int target = 18 + stack_idx * (card_h + gap);
    if (NTF_POSITION == NOTIFY_POS_BOTTOM_RIGHT) {
        target = NTF_SCREEN_H - 22 - (stack_idx + 1) * card_h - stack_idx * gap;
    }
    // slight drop-in on first frame for top positions
    if (elapsed < 220 && NTF_POSITION != NOTIFY_POS_BOTTOM_RIGHT) {
        int rem = 220 - elapsed;
        int lift = (rem * rem * 18) / (220 * 220);
        return target - lift;
    }
    return target;
}

fn notify_update(int dt_ms) -> void {
    if (NTF_INITIALIZED == 0) { return; }
    if (dt_ms < 1) { dt_ms = 16; }
    net_sink_poll();

    int mx = gui_mouse_x();
    int my = gui_mouse_y();
    int clicked = gui_mouse_clicked();

    int card_w = _ntf_card_w();
    int card_h = _ntf_card_h();
    int vis = 0;

    int i = 0;
    while (i < NOTIFY_MAX_ITEMS) {
        if (NTF_ACTIVE[i] == 1) {
            NTF_ELAPSED[i] = NTF_ELAPSED[i] + dt_ms;
            if (NTF_ELAPSED[i] >= NTF_DURATION[i]) {
                _ntf_dismiss_slot(i);
            } else {
                if (clicked == 1) {
                    int cx = _ntf_card_x(card_w, NTF_ELAPSED[i]);
                    int cy = _ntf_card_y(vis, card_h, NTF_ELAPSED[i]);
                    // Close button hit (top-right of card)
                    int bx = cx + card_w - 28;
                    int by = cy + 8;
                    if (mx >= bx && mx <= bx + 20 && my >= by && my <= by + 20) {
                        _ntf_dismiss_slot(i);
                        i = i + 1;
                        continue;
                    }
                    // Click anywhere on card dismisses too
                    if (mx >= cx && mx <= cx + card_w && my >= cy && my <= cy + card_h) {
                        _ntf_dismiss_slot(i);
                        i = i + 1;
                        continue;
                    }
                }
                vis = vis + 1;
            }
        }
        i = i + 1;
    }
}

fn notify_render() -> void {
    if (NTF_INITIALIZED == 0) { return; }

    int card_w = _ntf_card_w();
    int card_h = _ntf_card_h();
    int vis = 0;

    int i = 0;
    while (i < NOTIFY_MAX_ITEMS) {
        if (NTF_ACTIVE[i] == 1) {
            int el  = NTF_ELAPSED[i];
            int dur = NTF_DURATION[i];
            int kind = NTF_KIND[i];
            int accent = _ntf_accent(kind);
            int accent_soft = _ntf_accent_soft(kind);

            // Alpha fade-in (0..200ms) and fade-out (last 380ms)
            int alpha = 245;
            if (el < 200) {
                alpha = (el * 245) / 200;
            } else if (dur - el < 380) {
                int rem = dur - el;
                alpha = (rem * 245) / 380;
            }
            alpha = _ntf_clamp(alpha, 0, 245);

            int cx = _ntf_card_x(card_w, el);
            int cy = _ntf_card_y(vis, card_h, el);

            // Hover highlight
            int mx = gui_mouse_x();
            int my = gui_mouse_y();
            int hovered = 0;
            if (mx >= cx && mx <= cx + card_w && my >= cy && my <= cy + card_h) { hovered = 1; }

            // 1. Soft layered shadow (GNOME-like floating card)
            gui_fill_rounded_rect_alpha(cx + 2, cy + 6, card_w, card_h, 16, 0x000000, (alpha * 55) / 255);
            gui_fill_rounded_rect_alpha(cx + 4, cy + 10, card_w, card_h, 18, 0x000000, (alpha * 35) / 255);

            // 2. Card body (dark glassy surface)
            int bg = 0x1E2430;
            if (hovered == 1) { bg = 0x252C3A; }
            gui_fill_rounded_rect_alpha(cx, cy, card_w, card_h, 14, bg, alpha);
            // subtle top highlight
            gui_fill_rounded_rect_alpha(cx + 1, cy + 1, card_w - 2, 20, 13, 0xFFFFFF, (alpha * 10) / 255);
            // border
            gui_draw_rounded_rect_ex(cx, cy, card_w, card_h, 14, 1, 0x3A4252, (alpha * 180) / 255);
            // accent top hairline
            gui_fill_rounded_rect_alpha(cx + 16, cy + 1, card_w - 32, 2, 1, accent, (alpha * 120) / 255);

            // 3. Icon badge (circular, colored)
            int icx = cx + 30;
            int icy = cy + 34;
            gui_fill_circle(icx, icy, 18, accent);
            gui_fill_circle(icx, icy, 16, accent_soft);
            string icon = _ntf_icon_char(kind);
            int ioff = -4;
            if (kind == NOTIFY_SUCCESS) { ioff = -4; }
            if (kind == NOTIFY_ALARM) { ioff = -4; }
            gui_draw_text_fg(icx + ioff, icy - 7, icon, accent, alpha);

            // 4. App name + kind label (small, GNOME-like header)
            string appn = cast<string>(NTF_APP_NAME_STR);
            gui_draw_text_fg(cx + 58, cy + 10, appn, 0xD7DDE5, (alpha * 210) / 255);
            string kind_lbl = _ntf_kind_label(kind);
            gui_draw_text_fg(cx + 58 + 72, cy + 10, kind_lbl, accent, (alpha * 190) / 255);

            // 5. Title
            string ttl = cast<string>(NTF_TITLES[i]);
            gui_draw_text_fg(cx + 58, cy + 28, ttl, 0xF5F7FA, alpha);

            // 6. Message
            string msg = cast<string>(NTF_MSGS[i]);
            dsk_text_clip_fg(cx + 58, cy + 48, msg, 0xB8C2CC, card_w - 96);

            // 7. Close button (round) on hover or always faint
            int close_alpha = (alpha * 70) / 255;
            int close_fg = 0x9AA4B2;
            int bx = cx + card_w - 28;
            int by = cy + 10;
            if (mx >= bx - 2 && mx <= bx + 20 && my >= by - 2 && my <= by + 20) {
                gui_fill_circle(bx + 8, by + 8, 10, 0x3A4252);
                close_alpha = alpha;
                close_fg = 0xFFFFFF;
            }
            gui_draw_text_fg(bx + 4, by + 2, "x", close_fg, close_alpha);

            // 8. Time progress rail along bottom
            int rem = dur - el;
            if (rem < 0) { rem = 0; }
            int track_w = card_w - 28;
            int pw = (track_w * rem) / dur;
            if (pw < 0) { pw = 0; }
            int rail_y = cy + card_h - 8;
            gui_fill_rounded_rect_alpha(cx + 14, rail_y, track_w, 3, 2, 0x343B48, (alpha * 180) / 255);
            if (pw > 0) {
                gui_fill_rounded_rect_alpha(cx + 14, rail_y, pw, 3, 2, accent, (alpha * 220) / 255);
            }

            // 9. Subtle left accent glow strip
            gui_fill_rounded_rect_alpha(cx + 4, cy + 16, 3, card_h - 32, 2, accent, (alpha * 140) / 255);

            vis = vis + 1;
        }
        i = i + 1;
    }
}

fn notify_count_active() -> int {
    if (NTF_INITIALIZED == 0) { return 0; }
    int n = 0;
    int i = 0;
    while (i < NOTIFY_MAX_ITEMS) {
        if (NTF_ACTIVE[i] == 1) { n = n + 1; }
        i = i + 1;
    }
    return n;
}

fn notify_shutdown() -> void {
    if (NTF_INITIALIZED == 0) { return; }
    net_sink_shutdown();
    notify_listen_close();
    notify_clear_all();
    free(NTF_ACTIVE);
    free(NTF_KIND);
    free(NTF_ELAPSED);
    free(NTF_DURATION);
    free(NTF_TITLES);
    free(NTF_MSGS);
    free(NTF_ENVP);
    if (NTF_APP_NAME_STR != null) { free(NTF_APP_NAME_STR); NTF_APP_NAME_STR = null; }
    if (NTF_ID_BUF != null) { free(NTF_ID_BUF); NTF_ID_BUF = null; }
    if (NTF_ENV_BLOB != null) { free(NTF_ENV_BLOB); NTF_ENV_BLOB = null; }
    if (NTF_LBUF != null) { free(NTF_LBUF); NTF_LBUF = null; }
    if (NTF_APP_NAME != null) { free(NTF_APP_NAME); NTF_APP_NAME = null; }
    if (NTF_SUMMARY != null) { free(NTF_SUMMARY); NTF_SUMMARY = null; }
    NTF_INITIALIZED = 0;
}
