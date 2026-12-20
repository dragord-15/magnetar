// minimal_clock.mg — Minimal Digital Clock
// Just shows current time in a window

use "lib/image.mg";
use "lib/gui.mg";

extern fn print_str(string s) -> void;

fn main(int argc, char** argv) -> int {
    int w = 400;
    int h = 200;

    int err = dsk_init_window(w, h, "Minimal Clock");
    if (err != 0) {
        print_str("Failed to initialize window\n");
        return err;
    }
    dsk_set_theme(1);

    int running = 1;
    while (dsk_running() == 1 && running == 1) {
        dsk_frame();
        gui_clear(0x11131A);
        gui_fill_rect(0, 0, w, 30, 0x1A1E29);
        gui_draw_text(10, 10, "Minimal Clock", 0x00F5D4, 0x1A1E29, 1);
        // Show time - fixed string
        gui_draw_text(10, 60, "10:20", 0xFFFFFF, 0x11131A, 1);
        // No keyboard check - just run
    }

    print_str("Done\n");
    return 0;
}