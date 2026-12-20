// beautiful_clock.mg — Classic Neon LED Digital Clock & Study Timer
// Features:
//   - Classic 45-degree pointed hexagonal 7-segment LED digits with neon glow
//   - Pure black background for maximum contrast
//   - 3 Modes: CLOCK, STUDY UP (Stopwatch), STUDY DOWN (Countdown)
//
// Build: ./magc examples/beautiful_clock.mg -o /tmp/beautiful_clock
// Run:   /tmp/beautiful_clock

use "gui.mg";

extern fn get_timestamp() -> int;
extern fn sleep_ms(int ms) -> void;

static char* CLK_DATE_BUF;

fn clk_copy_str(char* dst, int di, string src) -> int {
    char* p = cast<char*>(src);
    int j = 0;
    while (*(p + j) != 0) {
        *(dst + di) = *(p + j);
        di = di + 1;
        j = j + 1;
    }
    return di;
}

fn clk_format_date(int z) -> string {
    int zz = z + 719468;
    int era = zz / 146097;
    int doe = zz - era * 146097;
    int yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int y = yoe + era * 400;
    int doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    int mp = (5 * doy + 2) / 153;
    int d = doy - (153 * mp + 2) / 5 + 1;
    int m = mp + 3;
    if (mp >= 10) { m = mp - 9; }
    if (m <= 2) { y = y + 1; }
    int i = 0;
    i = clk_copy_str(CLK_DATE_BUF, i, dsk_itoa(y));
    *(CLK_DATE_BUF + i) = 45; i = i + 1;
    i = clk_copy_str(CLK_DATE_BUF, i, dsk_itoa_pad(m, 2));
    *(CLK_DATE_BUF + i) = 45; i = i + 1;
    i = clk_copy_str(CLK_DATE_BUF, i, dsk_itoa_pad(d, 2));
    *(CLK_DATE_BUF + i) = 0;
    return cast<string>(CLK_DATE_BUF);
}

fn clk_dim_color(int c, int div) -> int {
    int r = ((c >> 16) & 255) / div;
    int g = ((c >> 8) & 255) / div;
    int b = (c & 255) / div;
    return (r << 16) | (g << 8) | b;
}

// Pointed 45-degree hexagonal horizontal segment
fn clk_draw_hseg(int x, int y, int len, int t, int col) -> void {
    int ht = t / 2;
    int dy = 0;
    while (dy < t) {
        int inset = (dy < ht) ? (ht - 1 - dy) : (dy - ht);
        int w = len - inset * 2;
        if (w > 0) {
            gui_fill_rect(x + inset, y + dy, w, 1, col);
        }
        dy = dy + 1;
    }
}

// Pointed 45-degree hexagonal vertical segment
fn clk_draw_vseg(int x, int y, int len, int t, int col) -> void {
    int ht = t / 2;
    int dx = 0;
    while (dx < t) {
        int inset = (dx < ht) ? (ht - 1 - dx) : (dx - ht);
        int h = len - inset * 2;
        if (h > 0) {
            gui_fill_rect(x + dx, y + inset, 1, h, col);
        }
        dx = dx + 1;
    }
}

fn clk_draw_hseg_glow(int x, int y, int len, int t, int col, int glow) -> void {
    clk_draw_hseg(x - 3, y - 3, len + 6, t + 6, glow);
    clk_draw_hseg(x, y, len, t, col);
}

fn clk_draw_vseg_glow(int x, int y, int len, int t, int col, int glow) -> void {
    clk_draw_vseg(x - 3, y - 3, len + 6, t + 6, glow);
    clk_draw_vseg(x, y, len, t, col);
}

// Segment bitmask: a=1, b=2, c=4, d=8, e=16, f=32, g=64
fn clk_seg_mask(int d) -> int {
    if (d == 0) { return 63; }
    if (d == 1) { return 6; }
    if (d == 2) { return 91; }
    if (d == 3) { return 79; }
    if (d == 4) { return 102; }
    if (d == 5) { return 109; }
    if (d == 6) { return 125; }
    if (d == 7) { return 7; }
    if (d == 8) { return 127; }
    if (d == 9) { return 111; }
    return 0;
}

// Draw classic pointed hexagonal 7-segment LED digit
fn clk_draw_led_digit(int x, int y, int digit, int w, int h, int t, int color) -> void {
    int mask = clk_seg_mask(digit);
    int glow = clk_dim_color(color, 4);
    int ht = t / 2;
    int half_h = h / 2;
    int gap = 3;

    int h_len = w - t - gap * 2;
    int h_x = x + ht + gap;

    int v_len = half_h - t - gap;
    int v_top_y = y + ht + gap;
    int v_bot_y = y + half_h + ht + gap - 1;
    int r_x = x + w - t;

    if ((mask & 1)  != 0) { clk_draw_hseg_glow(h_x, y, h_len, t, color, glow); }
    if ((mask & 2)  != 0) { clk_draw_vseg_glow(r_x, v_top_y, v_len, t, color, glow); }
    if ((mask & 4)  != 0) { clk_draw_vseg_glow(r_x, v_bot_y, v_len, t, color, glow); }
    if ((mask & 8)  != 0) { clk_draw_hseg_glow(h_x, y + h - t, h_len, t, color, glow); }
    if ((mask & 16) != 0) { clk_draw_vseg_glow(x, v_bot_y, v_len, t, color, glow); }
    if ((mask & 32) != 0) { clk_draw_vseg_glow(x, v_top_y, v_len, t, color, glow); }
    if ((mask & 64) != 0) { clk_draw_hseg_glow(h_x, y + half_h - ht, h_len, t, color, glow); }
}

fn clk_draw_colon(int cx, int y, int h, int color, int lit) -> void {
    int y1 = y + (h * 34) / 100;
    int y2 = y + (h * 66) / 100;
    int glow = clk_dim_color(color, 4);
    if (lit == 1) {
        gui_fill_circle(cx, y1, 13, glow);
        gui_fill_circle(cx, y2, 13, glow);
        gui_fill_circle(cx, y1, 9, color);
        gui_fill_circle(cx, y2, 9, color);
    } else {
        gui_fill_circle(cx, y1, 8, 0x08100A);
        gui_fill_circle(cx, y2, 8, 0x08100A);
    }
}

fn clk_draw_btn(int x, int y, int w, int h, string label, int active, int accent) -> void {
    if (active == 1) {
        gui_fill_rounded_rect(x, y, w, h, 8, accent);
        gui_draw_text_fg(x + 14, y + 10, label, 0x000000, 255);
    } else {
        gui_fill_rounded_rect(x, y, w, h, 8, 0x0C1014);
        gui_draw_rounded_rect_ex(x, y, w, h, 8, 1, accent, 120);
        gui_draw_text_fg(x + 14, y + 10, label, 0xCBD5E1, 255);
    }
}

fn clk_theme_color(int t) -> int {
    if (t == 0) { return 0x10FF20; } // Classic Neon Green
    if (t == 1) { return 0x00F5D4; } // Cyan
    if (t == 2) { return 0xFFB703; } // Amber Gold
    return 0xFF3355;                 // Crimson Red
}

fn main() -> int {
    int W = 860;
    int H = 420;
    int err = dsk_init_window(W, H, "Magnetar Digital Clock");
    if (err != 0) { return err; }

    CLK_DATE_BUF = alloc<char>(32);

    // mode: 0 = CLOCK, 1 = STUDY UP, 2 = STUDY DOWN
    int mode = 0;
    int theme = 0;
    int use_24h = 1;

    int study_running = 0;
    int study_up_secs = 0;
    int target_mins = 25;
    int study_down_secs = 25 * 60;
    int last_ts = get_timestamp();
    int finished_flash = 0;

    while (dsk_running() == 1) {
        dsk_update();

        int ts = get_timestamp();
        int dt = ts - last_ts;
        if (dt > 0) {
            last_ts = ts;
            if (study_running == 1) {
                if (mode == 1) {
                    study_up_secs = study_up_secs + dt;
                } else if (mode == 2) {
                    study_down_secs = study_down_secs - dt;
                    if (study_down_secs <= 0) {
                        study_down_secs = 0;
                        study_running = 0;
                        finished_flash = 1;
                    }
                }
            }
        }

        int mx = gui_mouse_x();
        int my = gui_mouse_y();
        int clicked = gui_mouse_clicked();

        if (clicked == 1) {
            if (my >= 18 && my <= 52) {
                if (mx >= 28 && mx <= 128) { mode = 0; study_running = 0; finished_flash = 0; }
                if (mx >= 140 && mx <= 264) { mode = 1; study_running = 0; finished_flash = 0; }
                if (mx >= 276 && mx <= 420) { mode = 2; study_running = 0; finished_flash = 0; }
                if (mx >= W - 116 && mx <= W - 28) { theme = (theme + 1) % 4; }
            }

            if (my >= 362 && my <= 398) {
                if (mode == 0) {
                    if (mx >= 28 && mx <= 148) { use_24h = 1 - use_24h; }
                } else {
                    if (mx >= 28 && mx <= 158) {
                        study_running = 1 - study_running;
                        finished_flash = 0;
                        last_ts = get_timestamp();
                    }
                    if (mx >= 172 && mx <= 272) {
                        study_running = 0;
                        finished_flash = 0;
                        if (mode == 1) { study_up_secs = 0; }
                        else { study_down_secs = target_mins * 60; }
                    }
                    if (mode == 2 && study_running == 0) {
                        if (mx >= 306 && mx <= 372) {
                            target_mins = target_mins - 5;
                            if (target_mins < 1) { target_mins = 1; }
                            study_down_secs = target_mins * 60;
                        }
                        if (mx >= 384 && mx <= 450) {
                            target_mins = target_mins - 1;
                            if (target_mins < 1) { target_mins = 1; }
                            study_down_secs = target_mins * 60;
                        }
                        if (mx >= 462 && mx <= 528) {
                            target_mins = target_mins + 1;
                            if (target_mins > 180) { target_mins = 180; }
                            study_down_secs = target_mins * 60;
                        }
                        if (mx >= 540 && mx <= 606) {
                            target_mins = target_mins + 5;
                            if (target_mins > 180) { target_mins = 180; }
                            study_down_secs = target_mins * 60;
                        }
                    }
                }
            }
        }

        int accent = clk_theme_color(theme);
        if (finished_flash == 1 && (ts % 2 == 0)) { accent = 0xFF3355; }

        // Pure pitch-black background for classic LED look
        gui_clear(0x000000);

        // Top minimal controls
        clk_draw_btn(28,  18, 100, 34, "CLOCK",      mode == 0 ? 1 : 0, accent);
        clk_draw_btn(140, 18, 124, 34, "STUDY UP",   mode == 1 ? 1 : 0, accent);
        clk_draw_btn(276, 18, 144, 34, "STUDY DOWN", mode == 2 ? 1 : 0, accent);

        int day = ts / 86400;
        gui_draw_text_fg(W - 246, 28, clk_format_date(day), 0x94A3B8, 255);
        clk_draw_btn(W - 116, 18, 88, 34, "COLOR", 0, accent);

        int d_left = 0;
        int d_mid  = 0;
        int d_sec  = 0;
        int lit    = 1;

        if (mode == 0) {
            int secs = ts - day * 86400;
            int h24 = secs / 3600;
            int m = (secs - h24 * 3600) / 60;
            int s = secs - h24 * 3600 - m * 60;
            d_left = h24;
            if (use_24h == 0) {
                d_left = h24 % 12;
                if (d_left == 0) { d_left = 12; }
            }
            d_mid = m;
            d_sec = s;
            lit = (s % 2 == 0) ? 1 : 0;
        } else {
            int total_s = (mode == 1) ? study_up_secs : study_down_secs;
            int hrs = total_s / 3600;
            int mins = (total_s - hrs * 3600) / 60;
            int secs = total_s - hrs * 3600 - mins * 60;
            if (hrs > 0) {
                d_left = hrs;
                d_mid  = mins;
                d_sec  = secs;
            } else {
                d_left = mins;
                d_mid  = secs;
                d_sec  = 0;
            }
            lit = (study_running == 0 || (total_s % 2 == 0)) ? 1 : 0;
        }

        // Large centered classic LED digits
        int dw = 124;
        int dh = 216;
        int dt_thick = 22;
        int dy = 96;
        int x0 = 56;

        clk_draw_led_digit(x0,           dy, d_left / 10, dw, dh, dt_thick, accent);
        clk_draw_led_digit(x0 + dw + 22, dy, d_left % 10, dw, dh, dt_thick, accent);

        clk_draw_colon(x0 + dw * 2 + 54, dy, dh, accent, lit);

        int x2 = x0 + dw * 2 + 86;
        clk_draw_led_digit(x2,           dy, d_mid / 10, dw, dh, dt_thick, accent);
        clk_draw_led_digit(x2 + dw + 22, dy, d_mid % 10, dw, dh, dt_thick, accent);

        // Small seconds / study status on right
        int sx = x2 + dw * 2 + 44;
        if (mode == 0 || ((mode == 1 ? study_up_secs : study_down_secs) >= 3600)) {
            clk_draw_led_digit(sx,      dy + 116, d_sec / 10, 52, 96, 10, accent);
            clk_draw_led_digit(sx + 62, dy + 116, d_sec % 10, 52, 96, 10, accent);
        } else {
            string st_txt = "READY";
            int st_col = 0x94A3B8;
            if (finished_flash == 1) { st_txt = "DONE!"; st_col = 0xFF3355; }
            else if (study_running == 1) { st_txt = "STUDY"; st_col = accent; }
            else { st_txt = "PAUSED"; st_col = 0xFFB703; }
            gui_draw_text_fg(sx + 16, dy + 120, st_txt, st_col, 255);
            if (mode == 2) {
                gui_draw_text_fg(sx + 16, dy + 150, dsk_itoa(target_mins), 0xCBD5E1, 255);
                gui_draw_text_fg(sx + 48, dy + 150, "MIN", 0x64748B, 255);
            }
        }

        // Bottom Controls
        int by = 362;
        if (mode == 0) {
            clk_draw_btn(28, by, 120, 36, use_24h == 1 ? "MODE: 24H" : "MODE: 12H", 0, accent);
        } else {
            clk_draw_btn(28, by, 130, 36, study_running == 1 ? "PAUSE" : "START", study_running == 1 ? 1 : 0, accent);
            clk_draw_btn(172, by, 100, 36, "RESET", 0, accent);
            if (mode == 2 && study_running == 0) {
                clk_draw_btn(306, by, 66, 36, "-5m", 0, accent);
                clk_draw_btn(384, by, 66, 36, "-1m", 0, accent);
                clk_draw_btn(462, by, 66, 36, "+1m", 0, accent);
                clk_draw_btn(540, by, 66, 36, "+5m", 0, accent);
            }
        }

        gui_present();
        sleep_ms(50);
    }

    free(CLK_DATE_BUF);
    dsk_shutdown();
    return 0;
}
