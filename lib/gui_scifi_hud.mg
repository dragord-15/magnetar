// ═══════════════════════════════════════════════════════════════════════════
// gui_scifi_hud.mg  —  SCI-FI HUD Extension for gui.mg (Magnetar / Falcon)
// ═══════════════════════════════════════════════════════════════════════════
// Tactical / Cyberpunk / Alien-aesthetic primitives drawn entirely in
// software with direct pixel writes, alpha-blending and Bresenham geometry.
// No external libraries.  Works in X11 and framebuffer modes.
//
// Include AFTER lib/gui.mg:
//     include "lib/gui.mg"
//     include "lib/gui_scifi_hud.mg"
// ═══════════════════════════════════════════════════════════════════════════

use "gui.mg";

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

// ─────────────────────────────────────────────────────────────────────────
// HELPER: Chamfered (diagonal-corner) filled rectangle
//   c = corner cut size in pixels (1 = tiny chamfer, 4 = visible diagonal)
// Standalone HUD layer: pair with gui.mg. gui_all.mg is the unified alternative;
// do not include both libraries in the same compilation unit.
// ─────────────────────────────────────────────────────────────────────────
fn gui_fill_chamfered_rect(int x, int y, int w, int h, int c, int color) -> void {
    if (w <= 0 || h <= 0) { return; }
    if (c < 0) { c = 0; }
    if (c > w / 2) { c = w / 2; }
    if (c > h / 2) { c = h / 2; }
    if (c == 0) { gui_fill_rect(x, y, w, h, color); return; }
    // Middle band (full width)
    gui_fill_rect(x, y + c, w, h - c * 2, color);
    int row = 0;
    while (row < c) {
        int top_indent = c - row;
        int bottom_indent = row + 1;
        gui_fill_rect(x + top_indent, y + row, w - top_indent * 2, 1, color);
        gui_fill_rect(x + bottom_indent, y + h - c + row,
                      w - bottom_indent * 2, 1, color);
        row = row + 1;
    }
}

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
