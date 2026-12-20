// =============================================================================
// net_sink.mg — LAN Network Sink for the Magnetar notification library
// =============================================================================
// A tiny, dependency-free, non-blocking TCP server. It accepts authenticated
// phone clients and broadcasts every notification as one JSON line (NDJSON):
//
//   {"id":"...","app":"...","title":"...","body":"...","urgency":"low | normal | critical","timestamp":1234567890}\n
//
// Handshake (plain text, before any JSON):
//   phone -> linux:  AUTH <shared-token>\n
//   linux -> phone:  AUTH_OK\n   or   AUTH_ERR\n (then the socket is closed)
//
// Design rules:
//   * listening socket + client sockets are O_NONBLOCK;
//   * sys_poll(..., timeout=0) means net_sink_poll() never blocks;
//   * SO_SNDTIMEO/SO_RCVTIMEO = 100 ms as a second safety net;
//   * MSG_NOSIGNAL avoids killing the host process if the phone disappears;
//   * a dead or slow client is dropped instead of delaying local notifications.
//
// Typical use:
//   net_sink_init(8765, "long-random-secret");
//   ... in the main loop: net_sink_poll();
//   ... on a notification: net_sink_publish(id, app, title, body, urgency, ts);
// =============================================================================

extern fn sys_socket(int domain, int type, int protocol) -> int;
extern fn sys_bind(int fd, char* addr, int addrlen) -> int;
extern fn sys_listen(int fd, int backlog) -> int;
extern fn sys_accept(int fd, char* addr, int* addrlen) -> int;
extern fn sys_send(int fd, char* buf, int count, int flags) -> int;
extern fn sys_recv(int fd, char* buf, int count, int flags) -> int;
extern fn sys_setsockopt(int fd, int level, int optname, char* optval, int optlen) -> int;
extern fn sys_fcntl(int fd, int cmd, int arg) -> int;
extern fn sys_poll(char* fds, int nfds, int timeout) -> int;
extern fn sys_rt_sigaction(int sig, char* act, char* oldact, int sz) -> int;
extern fn sys_shutdown(int fd, int how) -> int;
extern fn sys_close(int fd) -> int;

const int NKS_AF_INET       = 2;
const int NKS_SOCK_STREAM   = 1;
const int NKS_SOL_SOCKET    = 1;
const int NKS_SO_REUSEADDR  = 2;
const int NKS_SO_RCVTIMEO   = 20;
const int NKS_SO_SNDTIMEO   = 21;
const int NKS_F_GETFL       = 3;
const int NKS_F_SETFL       = 4;
const int NKS_O_NONBLOCK    = 2048;
const int NKS_POLLIN        = 1;
const int NKS_POLLERR       = 8;
const int NKS_POLLHUP       = 16;
const int NKS_MSG_NOSIGNAL  = 16384;
const int NKS_SHUT_RDWR     = 2;
const int NKS_SIGPIPE       = 13;

const int NKS_DEFAULT_PORT  = 8765;
const int NKS_MAX_CLIENTS   = 8;
const int NKS_LINE_CAP      = 1024;
const int NKS_FRAME_CAP     = 4096;

static int   NKS_INIT       = 0;
static int   NKS_SERVER_FD  = -1;
static int   NKS_PORT       = 0;
static int*  NKS_FDS;
static int*  NKS_AUTH;
static int*  NKS_BUFLEN;
static char** NKS_BUFS;
static char* NKS_TOKEN;
static int   NKS_TOKEN_LEN  = 0;
static char* NKS_POLLFDS;
static char* NKS_FRAME;
static int   NKS_ACCEPTED   = 0;
static int   NKS_REJECTED   = 0;
static int   NKS_DROPPED    = 0;

// -----------------------------------------------------------------------------
// Byte-level helpers (struct pollfd = { int fd; short events; short revents; })
// -----------------------------------------------------------------------------

fn _nks_put16(char* p, int off, int v) -> void {
    *(p + off)     = cast<char>(v & 255);
    *(p + off + 1) = cast<char>((v >> 8) & 255);
}

fn _nks_get16(char* p, int off) -> int {
    int lo = cast<int>(*(p + off)) & 255;
    int hi = cast<int>(*(p + off + 1)) & 255;
    return lo | (hi << 8);
}

fn _nks_put32(char* p, int off, int v) -> void {
    *(p + off)     = cast<char>(v & 255);
    *(p + off + 1) = cast<char>((v >> 8) & 255);
    *(p + off + 2) = cast<char>((v >> 16) & 255);
    *(p + off + 3) = cast<char>((v >> 24) & 255);
}

fn _nks_addr(int port) -> char* {
    char* a = alloc<char>(16);
    int i = 0;
    while (i < 16) { *(a + i) = 0; i = i + 1; }
    *(a + 0) = 2;              // AF_INET
    *(a + 1) = 0;
    *(a + 2) = cast<char>((port >> 8) & 255);
    *(a + 3) = cast<char>(port & 255);
    // 0.0.0.0: listen on every LAN interface
    return a;
}

fn _nks_nonblocking(int fd) -> void {
    int flags = sys_fcntl(fd, NKS_F_GETFL, 0);
    if (flags >= 0) {
        sys_fcntl(fd, NKS_F_SETFL, flags | NKS_O_NONBLOCK);
    }
}

// This compiler's sys_send stub drops the flags argument, so MSG_NOSIGNAL
// cannot be passed through. Ignoring SIGPIPE process-wide gives the same
// protection: a vanished phone never kills the Linux notification loop.
fn _nks_ignore_sigpipe() -> void {
    char* act = alloc<char>(32);
    int i = 0;
    while (i < 32) { *(act + i) = 0; i = i + 1; }
    _nks_put32(act, 0, 1); // SIG_IGN
    sys_rt_sigaction(NKS_SIGPIPE, act, null, 8);
    free(act);
}

fn _nks_short_timeouts(int fd) -> void {
    char* tv = alloc<char>(16);
    int i = 0;
    while (i < 16) { *(tv + i) = 0; i = i + 1; }
    // struct timeval { long tv_sec = 0; long tv_usec = 100000; }
    *(tv + 8) = cast<char>(100000 & 255);
    *(tv + 9) = cast<char>((100000 >> 8) & 255);
    sys_setsockopt(fd, NKS_SOL_SOCKET, NKS_SO_RCVTIMEO, tv, 16);
    sys_setsockopt(fd, NKS_SOL_SOCKET, NKS_SO_SNDTIMEO, tv, 16);
    free(tv);
}

// -----------------------------------------------------------------------------
// Frame builder
// -----------------------------------------------------------------------------

fn _nks_put_char(char* buf, int* pos, int cap, int c) -> void {
    if (*pos >= cap - 1) { return; }
    *(buf + *pos) = cast<char>(c);
    *pos = *pos + 1;
}

fn _nks_put_text(char* buf, int* pos, int cap, string s) -> void {
    if (s == null) { return; }
    char* p = cast<char*>(s);
    int i = 0;
    int n = len(s);
    while (i < n && *pos < cap - 1) {
        *(buf + *pos) = *(p + i);
        *pos = *pos + 1;
        i = i + 1;
    }
}

fn _nks_hex_digit(int v) -> int {
    if (v < 10) { return 48 + v; }
    return 87 + v; // 'a' .. 'f'
}

fn _nks_put_json_string(char* buf, int* pos, int cap, string s) -> void {
    if (s == null) { return; }
    char* p = cast<char*>(s);
    int n = len(s);
    _nks_put_char(buf, pos, cap, 34);
    int i = 0;
    while (i < n && *pos < cap - 8) {
        int c = cast<int>(*(p + i)) & 255;
        if (c == 34) {
            _nks_put_text(buf, pos, cap, "\\\"");
        } else if (c == 92) {
            _nks_put_text(buf, pos, cap, "\\\\");
        } else if (c == 10) {
            _nks_put_text(buf, pos, cap, "\\n");
        } else if (c == 13) {
            _nks_put_text(buf, pos, cap, "\\r");
        } else if (c == 9) {
            _nks_put_text(buf, pos, cap, "\\t");
        } else if (c < 32) {
            _nks_put_text(buf, pos, cap, "\\u00");
            _nks_put_char(buf, pos, cap, _nks_hex_digit(c >> 4));
            _nks_put_char(buf, pos, cap, _nks_hex_digit(c & 15));
        } else {
            _nks_put_char(buf, pos, cap, c);
        }
        i = i + 1;
    }
    _nks_put_char(buf, pos, cap, 34);
}

fn _nks_put_int(char* buf, int* pos, int cap, int value) -> void {
    int v = value;
    bool neg = false;
    if (v < 0) { neg = true; v = 0 - v; }
    char* tmp = alloc<char>(24);
    int k = 0;
    if (v == 0) {
        *(tmp + 0) = '0';
        k = 1;
    }
    while (v > 0 && k < 20) {
        *(tmp + k) = cast<char>(48 + (v % 10));
        k = k + 1;
        v = v / 10;
    }
    if (neg) { _nks_put_char(buf, pos, cap, 45); }
    k = k - 1;
    while (k >= 0) {
        _nks_put_char(buf, pos, cap, cast<int>(*(tmp + k)));
        k = k - 1;
    }
    free(tmp);
}

fn _nks_send_all(int fd, char* data, int length) -> bool {
    if (fd < 0 || data == null || length <= 0) { return false; }
    int sent = 0;
    while (sent < length) {
        int n = sys_send(fd, data + sent, length - sent, NKS_MSG_NOSIGNAL);
        if (n <= 0) { return false; }
        sent = sent + n;
    }
    return true;
}

// -----------------------------------------------------------------------------
// Client bookkeeping
// -----------------------------------------------------------------------------

fn _nks_drop(int idx) -> void {
    if (idx < 0 || idx >= NKS_MAX_CLIENTS) { return; }
    int fd = NKS_FDS[idx];
    if (fd >= 0) {
        sys_shutdown(fd, NKS_SHUT_RDWR);
        sys_close(fd);
        NKS_DROPPED = NKS_DROPPED + 1;
    }
    NKS_FDS[idx] = -1;
    NKS_AUTH[idx] = 0;
    NKS_BUFLEN[idx] = 0;
}

fn _nks_find_slot() -> int {
    int i = 0;
    while (i < NKS_MAX_CLIENTS) {
        if (NKS_FDS[i] < 0) { return i; }
        i = i + 1;
    }
    return -1;
}

fn _nks_auth_matches(char* line, int n) -> bool {
    char* prefix = cast<char*>("AUTH ");
    int p = 0;
    while (p < 5) {
        if (n <= p || cast<int>(*(line + p)) != cast<int>(*(prefix + p))) { return false; }
        p = p + 1;
    }
    if (n != 5 + NKS_TOKEN_LEN) { return false; }
    int diff = 0;
    int i = 0;
    while (i < NKS_TOKEN_LEN) {
        int a = cast<int>(*(line + 5 + i)) & 255;
        int b = cast<int>(*(NKS_TOKEN + i)) & 255;
        if (a != b) { diff = 1; }
        i = i + 1;
    }
    return diff == 0;
}

fn _nks_line(int idx) -> void {
    int n = NKS_BUFLEN[idx];
    char* line = NKS_BUFS[idx];
    if (n > 0 && *(line + n - 1) == 13) { n = n - 1; }
    *(line + n) = 0;

    if (NKS_AUTH[idx] == 0) {
        if (_nks_auth_matches(line, n)) {
            NKS_AUTH[idx] = 1;
            _nks_send_all(NKS_FDS[idx], cast<char*>("AUTH_OK\n"), 8);
        } else {
            NKS_REJECTED = NKS_REJECTED + 1;
            _nks_send_all(NKS_FDS[idx], cast<char*>("AUTH_ERR\n"), 9);
            _nks_drop(idx);
        }
    }
    NKS_BUFLEN[idx] = 0;
}

// -----------------------------------------------------------------------------
// Public API
// -----------------------------------------------------------------------------

fn net_sink_init(int port, string token) -> bool {
    if (NKS_INIT != 0) { net_sink_shutdown(); }
    if (token == null || len(token) < 8) { return false; }
    if (port <= 0 || port > 65535) { port = NKS_DEFAULT_PORT; }
    _nks_ignore_sigpipe();

    NKS_FDS    = alloc<int>(NKS_MAX_CLIENTS);
    NKS_AUTH   = alloc<int>(NKS_MAX_CLIENTS);
    NKS_BUFLEN = alloc<int>(NKS_MAX_CLIENTS);
    NKS_BUFS   = alloc<char*>(NKS_MAX_CLIENTS);
    NKS_POLLFDS = alloc<char>(8 * (NKS_MAX_CLIENTS + 1));
    NKS_FRAME  = alloc<char>(NKS_FRAME_CAP);
    NKS_TOKEN_LEN = len(token);
    NKS_TOKEN = alloc<char>(NKS_TOKEN_LEN + 1);
    int i = 0;
    while (i < NKS_MAX_CLIENTS) {
        NKS_FDS[i] = -1;
        NKS_AUTH[i] = 0;
        NKS_BUFLEN[i] = 0;
        NKS_BUFS[i] = alloc<char>(NKS_LINE_CAP + 1);
        i = i + 1;
    }
    char* tp = cast<char*>(token);
    i = 0;
    while (i < NKS_TOKEN_LEN) { *(NKS_TOKEN + i) = *(tp + i); i = i + 1; }
    *(NKS_TOKEN + NKS_TOKEN_LEN) = 0;

    int fd = sys_socket(NKS_AF_INET, NKS_SOCK_STREAM, 0);
    if (fd < 0) { net_sink_shutdown(); return false; }
    char* opt = alloc<char>(4);
    *(opt + 0) = 1;
    *(opt + 1) = 0;
    *(opt + 2) = 0;
    *(opt + 3) = 0;
    sys_setsockopt(fd, NKS_SOL_SOCKET, NKS_SO_REUSEADDR, opt, 4);
    free(opt);

    char* addr = _nks_addr(port);
    int bound = sys_bind(fd, addr, 16);
    free(addr);
    if (bound != 0) {
        sys_close(fd);
        NKS_SERVER_FD = -1;
        NKS_INIT = 1;
        return false;
    }
    if (sys_listen(fd, 16) != 0) {
        sys_close(fd);
        NKS_SERVER_FD = -1;
        NKS_INIT = 1;
        return false;
    }
    _nks_nonblocking(fd);
    _nks_short_timeouts(fd);
    NKS_SERVER_FD = fd;
    NKS_PORT = port;
    NKS_INIT = 1;
    return true;
}

// Never blocks: poll timeout is 0 and every socket is non-blocking.
fn net_sink_poll() -> void {
    if (NKS_INIT == 0 || NKS_SERVER_FD < 0) { return; }

    // pollfd entry 0 is the listening socket. Client entries start at +8.
    // Pointer walking is deliberate: multiplying a changing nfds inside the
    // loop confuses this compiler's local-value tracking.
    char* pc = NKS_POLLFDS;
    _nks_put32(pc, 0, NKS_SERVER_FD);
    _nks_put16(pc, 4, NKS_POLLIN);
    _nks_put16(pc, 6, 0);
    pc = pc + 8;
    int nfds = 1;

    int i = 0;
    while (i < NKS_MAX_CLIENTS) {
        if (NKS_FDS[i] >= 0) {
            _nks_put32(pc, 0, NKS_FDS[i]);
            _nks_put16(pc, 4, NKS_POLLIN);
            _nks_put16(pc, 6, 0);
            pc = pc + 8;
            nfds = nfds + 1;
        }
        i = i + 1;
    }

    if (sys_poll(NKS_POLLFDS, nfds, 0) <= 0) { return; }

    // Accept all pending connections without waiting.
    int server_events = _nks_get16(NKS_POLLFDS, 6);
    if ((server_events & (NKS_POLLIN | NKS_POLLERR | NKS_POLLHUP)) != 0) {
        while (true) {
            int cfd = sys_accept(NKS_SERVER_FD, null, null);
            if (cfd < 0) { break; }
            int slot = _nks_find_slot();
            if (slot < 0) {
                sys_shutdown(cfd, NKS_SHUT_RDWR);
                sys_close(cfd);
            } else {
                _nks_nonblocking(cfd);
                _nks_short_timeouts(cfd);
                NKS_FDS[slot] = cfd;
                NKS_AUTH[slot] = 0;
                NKS_BUFLEN[slot] = 0;
                NKS_ACCEPTED = NKS_ACCEPTED + 1;
            }
        }
    }

    // Read auth lines / detect disconnects.
    char* tmp = alloc<char>(256);
    char* pr = NKS_POLLFDS + 8;
    i = 0;
    while (i < NKS_MAX_CLIENTS) {
        if (NKS_FDS[i] >= 0) {
            int rev = _nks_get16(pr, 6);
            if ((rev & (NKS_POLLIN | NKS_POLLERR | NKS_POLLHUP)) != 0) {
                int n = sys_recv(NKS_FDS[i], tmp, 255, 0);
                if (n <= 0) {
                    _nks_drop(i);
                } else {
                    int j = 0;
                    while (j < n) {
                        int ch = cast<int>(*(tmp + j)) & 255;
                        if (ch == 10) {
                            _nks_line(i);
                        } else if (NKS_BUFLEN[i] < NKS_LINE_CAP && NKS_FDS[i] >= 0) {
                            *(NKS_BUFS[i] + NKS_BUFLEN[i]) = cast<char>(ch);
                            NKS_BUFLEN[i] = NKS_BUFLEN[i] + 1;
                        } else {
                            _nks_drop(i);
                            break;
                        }
                        j = j + 1;
                    }
                }
            }
            pr = pr + 8;
        }
        i = i + 1;
    }
    free(tmp);
}

// Broadcast one JSON line to every authenticated client. Returns how many
// clients received it; never waits for a phone that is slow or offline.
fn net_sink_publish(string id, string app, string title, string body, string urgency, int timestamp) -> int {
    if (NKS_INIT == 0) { return 0; }
    int auth_count = 0;
    int i = 0;
    while (i < NKS_MAX_CLIENTS) {
        if (NKS_AUTH[i] == 1 && NKS_FDS[i] >= 0) { auth_count = auth_count + 1; }
        i = i + 1;
    }
    if (auth_count == 0) { return 0; }

    int pos = 0;
    _nks_put_text(NKS_FRAME, &pos, NKS_FRAME_CAP, "{\"id\":");
    _nks_put_json_string(NKS_FRAME, &pos, NKS_FRAME_CAP, id);
    _nks_put_text(NKS_FRAME, &pos, NKS_FRAME_CAP, ",\"app\":");
    _nks_put_json_string(NKS_FRAME, &pos, NKS_FRAME_CAP, app);
    _nks_put_text(NKS_FRAME, &pos, NKS_FRAME_CAP, ",\"title\":");
    _nks_put_json_string(NKS_FRAME, &pos, NKS_FRAME_CAP, title);
    _nks_put_text(NKS_FRAME, &pos, NKS_FRAME_CAP, ",\"body\":");
    _nks_put_json_string(NKS_FRAME, &pos, NKS_FRAME_CAP, body);
    _nks_put_text(NKS_FRAME, &pos, NKS_FRAME_CAP, ",\"urgency\":");
    _nks_put_json_string(NKS_FRAME, &pos, NKS_FRAME_CAP, urgency);
    _nks_put_text(NKS_FRAME, &pos, NKS_FRAME_CAP, ",\"timestamp\":");
    _nks_put_int(NKS_FRAME, &pos, NKS_FRAME_CAP, timestamp);
    _nks_put_text(NKS_FRAME, &pos, NKS_FRAME_CAP, "}\n");

    int delivered = 0;
    i = 0;
    while (i < NKS_MAX_CLIENTS) {
        if (NKS_AUTH[i] == 1 && NKS_FDS[i] >= 0) {
            if (_nks_send_all(NKS_FDS[i], NKS_FRAME, pos)) {
                delivered = delivered + 1;
            } else {
                _nks_drop(i);
            }
        }
        i = i + 1;
    }
    return delivered;
}

fn net_sink_client_count() -> int {
    if (NKS_INIT == 0) { return 0; }
    int n = 0;
    int i = 0;
    while (i < NKS_MAX_CLIENTS) {
        if (NKS_AUTH[i] == 1 && NKS_FDS[i] >= 0) { n = n + 1; }
        i = i + 1;
    }
    return n;
}

fn net_sink_port() -> int { return NKS_PORT; }

fn net_sink_stats(int* accepted, int* rejected, int* dropped) -> void {
    *accepted = NKS_ACCEPTED;
    *rejected = NKS_REJECTED;
    *dropped = NKS_DROPPED;
}

fn net_sink_shutdown() -> void {
    if (NKS_INIT == 0) { return; }
    int i = 0;
    while (i < NKS_MAX_CLIENTS) {
        _nks_drop(i);
        if (NKS_BUFS[i] != null) { free(NKS_BUFS[i]); NKS_BUFS[i] = null; }
        i = i + 1;
    }
    if (NKS_SERVER_FD >= 0) {
        sys_shutdown(NKS_SERVER_FD, NKS_SHUT_RDWR);
        sys_close(NKS_SERVER_FD);
        NKS_SERVER_FD = -1;
    }
    if (NKS_FDS != null)     { free(NKS_FDS); NKS_FDS = null; }
    if (NKS_AUTH != null)    { free(NKS_AUTH); NKS_AUTH = null; }
    if (NKS_BUFLEN != null)  { free(NKS_BUFLEN); NKS_BUFLEN = null; }
    if (NKS_BUFS != null)    { free(NKS_BUFS); NKS_BUFS = null; }
    if (NKS_TOKEN != null)   { free(NKS_TOKEN); NKS_TOKEN = null; }
    if (NKS_POLLFDS != null) { free(NKS_POLLFDS); NKS_POLLFDS = null; }
    if (NKS_FRAME != null)   { free(NKS_FRAME); NKS_FRAME = null; }
    NKS_TOKEN_LEN = 0;
    NKS_PORT = 0;
    NKS_INIT = 0;
}
