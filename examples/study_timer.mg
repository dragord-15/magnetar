// study_timer.mg — Simple study timer
use "lib/image.mg";
use "lib/gui.mg";

extern fn print_str(string s) -> void;

fn main(int argc, char** argv) -> int {
    int w = 400;
    int h = 250;

    int err = dsk_init_window(w, h, "Study Timer");
    if (err != 0) {
        print_str("Failed to initialize window\n");
        return err;
    }
    dsk_set_theme(1);

    int study_mode = 0; // 0=initial, 1=study up, 2=countdown
    int total_hours = 0;
    int countdown_remaining = 6;
    int minutes_elapsed = 0;
    int running = 1;

    while (dsk_running() == 1 && running == 1) {
        dsk_frame();

        minutes_elapsed = minutes_elapsed + 1;

        gui_clear(0x11131A);
        gui_fill_rect(0, 0, w, 30, 0x1A1E29);
        gui_draw_text(10, 10, "Study Timer", 0x00F5D4, 0x1A1E29, 1);

        if (study_mode == 1) {
            total_hours = minutes_elapsed / 60;
            string study_str = "Hours studied: " + dsk_itoa(total_hours);
            gui_draw_text(10, 50, study_str, 0x00F5D4, 0x11131A, 1);
            if (minutes_elapsed >= 60 * 6) {
                study_mode = 0;
                gui_draw_text(10, 80, "6 hours complete!", 0xFFE66D, 0x11131A, 1);
            }
        } else if (study_mode == 2) {
            string cd_str = "Countdown: " + dsk_itoa(countdown_remaining) + "h";
            gui_draw_text(10, 50, cd_str, 0xFF9F1C, 0x11131A, 1);
            if (countdown_remaining <= 0) {
                countdown_remaining = 0;
                gui_draw_text(10, 80, "Time's up!", 0xFFE66D, 0x11131A, 1);
                study_mode = 0;
            }
        } else {
            gui_draw_text(10, 50, "Press 1=Study  2=Countdown", 0x9AA4BF, 0x11131A, 1);
            if (minutes_elapsed >= 2) { study_mode = 1; }
        }

        gui_present();
    }

    print_str("Done\n");
    return 0;
}