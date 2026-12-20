// demo_notification.mg — Showcase for lib/notification.mg
// Build: ./magc examples/demo_notification.mg -o /tmp/demo_notification
// Run:   /tmp/demo_notification
//
// Optional LAN broadcast to the Android companion app: call
//   notify_lan_enable(8765, "your-long-shared-secret");
// right after notify_init(). notify_update() then polls the sink each frame.
// See examples/lan_notify_demo.mg for a complete headless sender.

use "gui.mg";
use "notification.mg";

extern fn sleep_ms(int ms) -> void;

fn dn_btn(int x, int y, int w, int h, string label, int col) -> void {
    gui_fill_rounded_rect(x, y, w, h, 10, 0x161D2B);
    gui_draw_rounded_rect_ex(x, y, w, h, 10, 1, col, 170);
    gui_draw_text_fg(x + 14, y + 11, label, col, 255);
}

fn main() -> int {
    int W = 900;
    int H = 560;
    int err = dsk_init_window(W, H, "Magnetar Notifications Demo");
    if (err != 0) { return err; }

    notify_init(W, H);
    notify_set_app_name("Magnetar");

    int gnome_ok = 0;
    if (notify_listen_open()) {
        gnome_ok = 1;
        notify_success("GNOME Listener", "Listening for WhatsApp, YouTube & OS alerts.");
    } else {
        notify_warn("GNOME Listener", "dbus-monitor not available in this session.");
    }

    int pos = 0;

    while (dsk_running() == 1) {
        dsk_update();

        int mx = gui_mouse_x();
        int my = gui_mouse_y();
        if (gui_mouse_clicked() == 1 && my >= 170 && my <= 208) {
            if (mx >= 36 && mx <= 156) {
                notify_info("System Info", "CPU temperature is normal (44 C).");
            } else if (mx >= 170 && mx <= 310) {
                notify_success("Task Complete", "File exported successfully.");
            } else if (mx >= 324 && mx <= 454) {
                notify_warn("Low Storage", "Less than 15% disk space left.");
            } else if (mx >= 468 && mx <= 588) {
                notify_error("Connection Lost", "Failed to reach remote host.");
            } else if (mx >= 602 && mx <= 732) {
                notify_alarm("Study Timer", "25-minute focus session ended!");
            }
        }
        if (gui_mouse_clicked() == 1 && my >= 226 && my <= 264) {
            if (mx >= 36 && mx <= 236) {
                pos = (pos + 1) % 3;
                notify_set_position(pos);
                notify_info("Position Updated", "Notification anchor changed.");
            } else if (mx >= 250 && mx <= 460) {
                notify_system("Magnetar", "Hello from native GNOME notification!", NOTIFY_SUCCESS);
                notify_success("OS Notify", "Sent to desktop notification daemon.");
            } else if (mx >= 474 && mx <= 704) {
                notify("Magnetar Update", "GUI + GNOME notification sent together.", NOTIFY_INFO);
            }
        }

        if (gnome_ok == 1) { notify_listen_poll(); }
        notify_update(32);

        gui_fill_gradient_v(0, 0, W, H, 0x0F1115, 0x1A1F28);

        // Mock GNOME-like top bar
        gui_fill_rect_alpha(0, 0, W, 34, 0x000000, 170);
        gui_draw_text_fg(18, 9, "Activities", 0xE6E8EB, 220);
        gui_draw_text_fg(W / 2 - 28, 9, "Dec 18  12:00", 0xF2F4F7, 235);
        gui_draw_text_fg(W - 120, 9, "Wi-Fi  Vol  Bat", 0xD8DCE2, 210);

        gui_draw_text_fg(36, 72, "MAGNETAR NOTIFICATIONS", 0xF5F7FA, 255);
        gui_draw_text_fg(36, 98, "GNOME-style toasts + native notify-send integration", 0xAEB7C2, 255);
        gui_draw_text_fg(36, 126, "Click a toast or its X to dismiss. Position: top-right / bottom-right / top-center.", 0x8D98A5, 255);

        dn_btn(36,  170, 120, 38, "INFO",    0x38BDF8);
        dn_btn(170, 170, 140, 38, "SUCCESS", 0x4ADE80);
        dn_btn(324, 170, 130, 38, "WARNING", 0xFBBF24);
        dn_btn(468, 170, 120, 38, "ERROR",   0xF87171);
        dn_btn(602, 170, 130, 38, "ALARM",   0xC084FC);

        dn_btn(36,  226, 200, 38, "SWITCH POSITION", 0xD6DCE5);
        dn_btn(250, 226, 210, 38, "SEND OS NOTIFY",  0x4ADE80);
        dn_btn(474, 226, 230, 38, "GUI + OS TOGETHER", 0x38BDF8);

        notify_render();

        gui_present();
        sleep_ms(32);
    }

    notify_shutdown();
    dsk_shutdown();
    return 0;
}
