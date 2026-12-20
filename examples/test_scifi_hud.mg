// test_scifi_hud.mg — اختبار شامل لمكتبة gui_scifi_hud.mg
// يعرض: HUD header, hex grid, scanlines, glow rect, corner brackets,
//        radial ring, crosshair, telemetry, spinner, radar, waveform
use "gui.mg";
use "gui_scifi_hud.mg";

extern fn sleep_ms(int ms) -> void;

fn main() -> int {
    int err = dsk_init_window(1100, 720, "SCI-FI HUD TEST");
    if (err != 0) { return err; }

    // إخفاء إطار OS ورسم كروم مخصص
    dsk_set_root_chrome(1);

    // بيانات موجة وهمية
    int* wave = alloc<int>(64);
    int wi = 0;
    while (wi < 64) {
        int v = 50 + wi * 2;
        if (wi > 32) { v = 50 + (64 - wi) * 2; }
        wave[wi] = v;
        wi = wi + 1;
    }

    int frame = 0;

    while (dsk_running() == 1) {
        int clicked = dsk_frame();

        // ─── خلفية ───────────────────────────────────────────
        gui_clear(SCI_BG);

        // شبكة سداسية في الخلفية
        gui_draw_hex_grid(0, 0, 1100, 720, 28, SCI_GRID, 35);

        // تأثير CRT scanlines
        gui_draw_scanlines(0, 0, 1100, 720, 3, 20);

        // ─── شريط الرأس ───────────────────────────────────────
        gui_draw_header_bar(0, 0, 1100, "MAGNETAR SCI-FI HUD v1.0", "SYSTEM ONLINE");

        // ─── لوحة يسرى: telemetry ────────────────────────────
        gui_draw_glow_rect(10, 46, 340, 320, SCI_CYAN, 4);
        gui_draw_corner_brackets(10, 46, 340, 320, 14, SCI_CYAN);
        gui_draw_text(20, 56, "TELEMETRY", SCI_CYAN, SCI_BG, 1);

        gui_draw_telemetry(20, 90,  "CPU  ", 67, 100, SCI_CYAN);
        gui_draw_telemetry(20, 120, "MEM  ", 42, 100, SCI_GREEN);
        gui_draw_telemetry(20, 150, "NET  ", 88, 100, SCI_ORANGE);
        gui_draw_telemetry(20, 180, "DSK  ", 23, 100, SCI_AMBER);
        gui_draw_telemetry(20, 210, "HEAT ", 72, 100, SCI_RED);
        gui_draw_telemetry(20, 240, "POWER", 55, 100, SCI_PURPLE);

        // ─── لوحة وسطى: دوائر + رادار ────────────────────────
        gui_draw_glow_rect(360, 46, 380, 320, SCI_BORDER, 3);
        gui_draw_corner_brackets(360, 46, 380, 320, 14, SCI_BORDER);
        gui_draw_text(370, 56, "TACTICAL DISPLAY", SCI_BORDER, SCI_BG, 1);

        int rcx = 550;
        int rcy = 230;
        gui_draw_radial_ring(rcx, rcy, 110, 90, 0, 360, SCI_CYAN, SCI_BG);
        gui_draw_radial_ring(rcx, rcy, 86, 72, 0, 360, SCI_BORDER, SCI_BG);
        gui_draw_radar_sweep(rcx, rcy, 108, frame, SCI_GREEN);
        gui_draw_crosshair(rcx, rcy, 16, 5, SCI_CYAN);
        gui_draw_spinner(rcx + 90, rcy - 90, 14, frame);

        // ─── لوحة يمنى: موجات ────────────────────────────────
        gui_draw_glow_rect(750, 46, 340, 320, SCI_AMBER, 3);
        gui_draw_corner_brackets(750, 46, 340, 320, 14, SCI_AMBER);
        gui_draw_text(760, 56, "WAVEFORM", SCI_AMBER, SCI_BG, 1);

        gui_draw_waveform(760, 90,  320, 100, wave, 64, SCI_CYAN);
        gui_draw_waveform(760, 210, 320, 80,  wave, 64, SCI_AMBER);

        gui_draw_status_led(770, 320, 7, SCI_GREEN,  frame);
        gui_draw_text(788, 314, "SIGNAL OK", SCI_GREEN, SCI_BG, 1);
        gui_draw_status_led(900, 320, 7, SCI_ORANGE, frame + 30);
        gui_draw_text(918, 314, "ALERT", SCI_ORANGE, SCI_BG, 1);

        // ─── الصف السفلي ─────────────────────────────────────
        gui_draw_glow_rect(10, 376, 480, 100, SCI_PURPLE, 3);
        gui_draw_corner_brackets(10, 376, 480, 100, 12, SCI_PURPLE);
        gui_draw_text(20, 384, "MISSION CLOCK", SCI_PURPLE, SCI_BG, 1);

        gui_draw_glow_rect(500, 376, 590, 100, SCI_CYAN, 3);
        gui_draw_corner_brackets(500, 376, 590, 100, 12, SCI_CYAN);
        gui_draw_text(510, 384, "SYSTEM STATUS", SCI_CYAN, SCI_BG, 1);
        gui_draw_telemetry(510, 410, "CORE0", 72, 100, SCI_GREEN);
        gui_draw_telemetry(510, 435, "CORE1", 55, 100, SCI_CYAN);

        // ─── Toast ────────────────────────────────────────────
        if (frame == 60) {
            dsk_toast_scifi("SCI-FI HUD مكتبة تعمل بنجاح!", 3);
        }
        if (frame == 200) {
            dsk_toast_scifi("تحذير: مستوى الطاقة مرتفع!", 1);
        }
        dsk_draw_toast_scifi();

        // ─── إطار خارجي بالزوايا ─────────────────────────────
        gui_draw_corner_brackets(2, 2, 1096, 716, 20, SCI_CYAN);

        // frame = frame + 1;
        // if (frame > 10000) { frame = 0; }

        // if (clicked == -1) { dsk_stop(); }

        //sleep_ms(16);
    }

    free(wave);
    //dsk_shutdown();
    return 0;
}
