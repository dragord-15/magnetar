use "gui.mg";
use "gui_scifi_hud.mg";

fn main() -> void {
    dsk_init_window(1200, 800, "HUD");
    dsk_set_root_chrome(1);          // إزالة إطار OS
    int win = dsk_root();

    while (dsk_running() == 1) {
        gui_clear(SCI_BG);           // خلفية سوداء-زرقاء

        // 1. رسم شبكة سداسية في الخلفية
        gui_draw_hex_grid(0, 0, 1200, 800, 30, SCI_GRID, 40);

        // 2. تأثير CRT scanlines
        gui_draw_scanlines(0, 0, 1200, 800, 3, 25);

        // 3. شريط رأس HUD
        gui_draw_header_bar(10, 10, 1180, "SYSTEM CONTROL", "ONLINE");

        // 4. إطار HUD بزوايا مضيئة بدلاً من حدود عادية
        gui_draw_glow_rect(10, 50, 400, 300, SCI_CYAN, 5);
        gui_draw_corner_brackets(10, 50, 400, 300, 16, SCI_CYAN);

        // 5. شريط قياس (Gauge)
        gui_draw_gauge(30, 80, 360, 20, 75, 100, SCI_GREEN);

        // 6. Toast إشعار Sci-Fi
        dsk_draw_toast_scifi();

        dsk_draw_all();
        gui_flip();
    }
}
