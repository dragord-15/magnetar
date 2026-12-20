// Magnetar built-in runtime for Phase 3 real builtins.
// Freestanding: no libc, no external crypto/regex dependency.


fn mag_add32(int a, int b) -> int { return (a + b) & 4294967295; }
fn mag_rotr32(int x, int n) -> int {
    x = x & 4294967295;
    return ((x >> n) | (x << (32 - n))) & 4294967295;
}

fn crypto_hash_sha256(string data) -> string {
    int n = 0;
    if (data != null) { n = len(data); }
    int total = ((n + 9 + 63) / 64) * 64;

    char* msg = alloc<char>(total + 1);
    int i = 0;
    while (i < total) { msg[i] = 0; i = i + 1; }
    i = 0;
    while (i < n) { msg[i] = data[i]; i = i + 1; }
    msg[n] = 0x80;

    int bitlen = n * 8;
    msg[total - 8] = 0;
    msg[total - 7] = 0;
    msg[total - 6] = 0;
    msg[total - 5] = 0;
    msg[total - 4] = (bitlen >> 24) & 255;
    msg[total - 3] = (bitlen >> 16) & 255;
    msg[total - 2] = (bitlen >> 8) & 255;
    msg[total - 1] = bitlen & 255;

    fixed<int, 8> h = {
        1779033703, 3144134277, 1013904242, 2773480762,
        1359893119, 2600822924, 528734635, 1541459225
    };
    fixed<int, 64> k = {
        1116352408, 1899447441, 3049323471, 3921009573, 961987163, 1508970993, 2453635748, 2870763221,
        3624381080, 310598401, 607225278, 1426881987, 1925078388, 2162078206, 2614888103, 3248222580,
        3835390401, 4022224774, 264347078, 604807628, 770255983, 1249150122, 1555081692, 1996064986,
        2554220882, 2821834349, 2952996808, 3210313671, 3336571891, 3584528711, 113926993, 338241895,
        666307205, 773529912, 1294757372, 1396182291, 1695183700, 1986661051, 2177026350, 2456956037,
        2730485921, 2820302411, 3259730800, 3345764771, 3516065817, 3600352804, 4094571909, 275423344,
        430227734, 506948616, 659060556, 883997877, 958139571, 1322822218, 1537002063, 1747873779,
        1955562222, 2024104815, 2227730452, 2361852424, 2428436474, 2756734187, 3204031479, 3329325298
    };

    int* w = alloc<int>(64);
    int off = 0;
    while (off < total) {
        i = 0;
        while (i < 16) {
            int b0 = msg[off + 4 * i] & 255;
            int b1 = msg[off + 4 * i + 1] & 255;
            int b2 = msg[off + 4 * i + 2] & 255;
            int b3 = msg[off + 4 * i + 3] & 255;
            w[i] = ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3) & 4294967295;
            i = i + 1;
        }
        i = 16;
        while (i < 64) {
            int s0 = mag_rotr32(w[i-15], 7) ^ mag_rotr32(w[i-15], 18) ^ (w[i-15] >> 3);
            int s1 = mag_rotr32(w[i-2], 17) ^ mag_rotr32(w[i-2], 19) ^ (w[i-2] >> 10);
            w[i] = (w[i-16] + s0 + w[i-7] + s1) & 4294967295;
            i = i + 1;
        }

        int a = h[0]; int b = h[1]; int c = h[2]; int d = h[3];
        int e = h[4]; int f = h[5]; int g = h[6]; int hh = h[7];
        i = 0;
        while (i < 64) {
            int S1 = mag_rotr32(e, 6) ^ mag_rotr32(e, 11) ^ mag_rotr32(e, 25);
            int ch = (e & f) ^ ((~e & 4294967295) & g);
            int temp1 = (hh + S1 + ch + k[i] + w[i]) & 4294967295;
            int S0 = mag_rotr32(a, 2) ^ mag_rotr32(a, 13) ^ mag_rotr32(a, 22);
            int maj = (a & b) ^ (a & c) ^ (b & c);
            int temp2 = (S0 + maj) & 4294967295;
            hh = g; g = f; f = e; e = (d + temp1) & 4294967295;
            d = c; c = b; b = a; a = (temp1 + temp2) & 4294967295;
            i = i + 1;
        }
        h[0] = mag_add32(h[0], a); h[1] = mag_add32(h[1], b);
        h[2] = mag_add32(h[2], c); h[3] = mag_add32(h[3], d);
        h[4] = mag_add32(h[4], e); h[5] = mag_add32(h[5], f);
        h[6] = mag_add32(h[6], g); h[7] = mag_add32(h[7], hh);
        off = off + 64;
    }

    string hex = "0123456789abcdef";
    char* out = alloc<char>(65);
    i = 0;
    while (i < 8) {
        int v = h[i] & 4294967295;
        int j = 0;
        while (j < 4) {
            int bytev = (v >> (24 - 8 * j)) & 255;
            out[i * 8 + j * 2] = hex[(bytev >> 4) & 15];
            out[i * 8 + j * 2 + 1] = hex[bytev & 15];
            j = j + 1;
        }
        i = i + 1;
    }
    out[64] = 0;
    free(msg);
    free(w);
    return cast<string>(out);
}

// ---------------- small backtracking regex ----------------
// Supports literals, ., *, +, ?, ^, $, [], (), |, escapes, [^...], ranges, \d\D\w\W\s\S.

fn mag_re_matching_close(string p, int open, int end) -> int {
    int depth = 0; int i = open;
    while (i < end) {
        if (p[i] == '\\') { i = i + 2; continue; }
        if (p[i] == '(') { depth = depth + 1; }
        if (p[i] == ')') { depth = depth - 1; if (depth == 0) { return i; } }
        i = i + 1;
    }
    return end;
}

fn mag_re_class_end(string p, int i, int end) -> int {
    int j = i + 1;
    if (j < end && p[j] == '^') { j = j + 1; }
    if (j < end && p[j] == ']') { j = j + 1; }
    while (j < end && p[j] != ']') { if (p[j] == '\\') { j = j + 1; } j = j + 1; }
    return j;
}

fn mag_re_skip_atom(string p, int i, int end) -> int {
    if (i >= end) { return i; }
    if (p[i] == '(') { return mag_re_matching_close(p, i, end) + 1; }
    if (p[i] == '[') { int e = mag_re_class_end(p, i, end); return e < end ? e + 1 : end; }
    if (p[i] == '\\') { return i + 2 < end ? i + 2 : end; }
    return i + 1;
}

fn mag_re_find_alt(string p, int start, int end) -> int {
    int depth = 0; int i = start;
    while (i < end) {
        if (p[i] == '\\') { i = i + 2; continue; }
        if (p[i] == '(') { depth = depth + 1; }
        if (p[i] == ')') { depth = depth - 1; }
        if (p[i] == '|' && depth == 0) { return i; }
        i = i + 1;
    }
    return -1;
}

fn mag_re_escaped(char c, char e) -> int {
    if (e == 'n') { return c == '\n'; }
    if (e == 'r') { return c == '\r'; }
    if (e == 't') { return c == '\t'; }
    if (e == 'f') { return c == '\f'; }
    if (e == 'v') { return c == '\v'; }
    if (e == 'd') { return c >= '0' && c <= '9'; }
    if (e == 'D') { return !(c >= '0' && c <= '9'); }
    if (e == 'w') { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'; }
    if (e == 'W') { return !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'); }
    if (e == 's') { return c == ' ' || c == '\n' || c == '\r' || c == '\t' || c == '\f' || c == '\v'; }
    if (e == 'S') { return !(c == ' ' || c == '\n' || c == '\r' || c == '\t' || c == '\f' || c == '\v'); }
    return c == e;
}

fn mag_re_class_match(string p, int i, int end, char c) -> int {
    int j = i + 1; int neg = 0; int matched = 0;
    if (j < end && p[j] == '^') { neg = 1; j = j + 1; }
    if (j < end && p[j] == ']') { if (c == ']') { matched = 1; } j = j + 1; }
    while (j < end && p[j] != ']') {
        char lo = p[j]; char hi = lo;
        if (p[j] == '\\' && j + 1 < end) { j = j + 1; lo = mag_re_escaped_char(p[j]); hi = lo; }
        if (j + 2 < end && p[j+1] == '-' && p[j+2] != ']') {
            j = j + 2;
            hi = p[j];
            if (p[j] == '\\' && j + 1 < end) { j = j + 1; hi = mag_re_escaped_char(p[j]); }
        }
        if (c >= lo && c <= hi) { matched = 1; }
        j = j + 1;
    }
    if (neg) { return !matched; }
    return matched;
}

fn mag_re_escaped_char(char e) -> char {
    if (e == 'n') { return '\n'; }
    if (e == 'r') { return '\r'; }
    if (e == 't') { return '\t'; }
    if (e == 'f') { return '\f'; }
    if (e == 'v') { return '\v'; }
    return e;
}

fn mag_re_atom_match(string p, int as_, int ae, string t, int ti, int* next) -> int {
    int n = len(t);
    char pc = p[as_];
    if (pc == '(') {
        int close = mag_re_matching_close(p, as_, ae);
        int r = mag_re_match_seq(p, t, as_ + 1, close, ti);
        if (r < 0) { return 0; }
        next[0] = r; return 1;
    }
    if (ti >= n) { return 0; }
    char c = t[ti];
    int ok = 0;
    if (pc == '.') { ok = 1; }
    else if (pc == '[') { int e = mag_re_class_end(p, as_, ae); ok = mag_re_class_match(p, as_, e, c); }
    else if (pc == '\\' && as_ + 1 < ae) { ok = mag_re_escaped(c, p[as_+1]); }
    else { ok = (c == pc); }
    if (!ok) { return 0; }
    next[0] = ti + 1; return 1;
}

fn mag_re_match_repeat(string p, string t, int as_, int ae, int rest, int end, int ti, int min, int max, int count) -> int {
    if (count >= min) {
        int r = mag_re_match_seq(p, t, rest, end, ti);
        if (r >= 0) { return r; }
    }
    if (max >= 0 && count >= max) { return -1; }
    int next = -1;
    if (mag_re_atom_match(p, as_, ae, t, ti, &next)) {
        if (next <= ti && count >= min) { return -1; } // empty repeat guard
        int r = mag_re_match_repeat(p, t, as_, ae, rest, end, next, min, max, count + 1);
        if (r >= 0) { return r; }
    }
    return -1;
}

fn mag_re_match_seq(string p, string t, int pi, int end, int ti) -> int {
    int alt = mag_re_find_alt(p, pi, end);
    if (alt >= 0) {
        int r = mag_re_match_seq(p, t, pi, alt, ti);
        if (r >= 0) { return r; }
        return mag_re_match_seq(p, t, alt + 1, end, ti);
    }
    if (pi >= end) { return ti; }
    if (p[pi] == '^') {
        if (ti != 0) { return -1; }
        return mag_re_match_seq(p, t, pi + 1, end, ti);
    }
    if (p[pi] == '$' && pi + 1 >= end) {
        if (ti == len(t)) { return ti; }
        return -1;
    }
    int as_ = pi; int ae = mag_re_skip_atom(p, pi, end);
    int quant = ae < end ? p[ae] : 0;
    int rest = ae;
    int min = 1; int max = 1;
    if (quant == '*') { min = 0; max = -1; rest = ae + 1; }
    if (quant == '+') { min = 1; max = -1; rest = ae + 1; }
    if (quant == '?') { min = 0; max = 1; rest = ae + 1; }
    if (min != 1 || max != 1) { return mag_re_match_repeat(p, t, as_, ae, rest, end, ti, min, max, 0); }
    int next = -1;
    if (!mag_re_atom_match(p, as_, ae, t, ti, &next)) { return -1; }
    return mag_re_match_seq(p, t, rest, end, next);
}

fn regex_match(string pattern, string text) -> int {
    string p = pattern; string t = text;
    if (p == null) { p = ""; }
    if (t == null) { t = ""; }
    int plen = len(p); int n = len(t);
    if (plen > 0 && p[0] == '^') { return mag_re_match_seq(p, t, 0, plen, 0) >= 0; }
    int start = 0;
    while (start <= n) {
        if (mag_re_match_seq(p, t, 0, plen, start) >= 0) { return 1; }
        start = start + 1;
    }
    return 0;
}
