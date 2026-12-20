// minimal2.mg — Minimal test
use "lib/image.mg";
use "lib/gui.mg";

extern fn print_str(string s) -> void;

fn main(int argc, char** argv) -> int {
    int w = 400;
    int h = 200;

    int err = dsk_init_window(w, h, "Minimal Test");
    if (err != 0) {
        print_str("Failed to initialize window\n");
        return err;
    }
    dsk_set_theme(1);

    int running = 1;
    int i = 0;
    while (dsk_running() == 1 && running == 1) {
        dsk_frame();
        i = i + 1;
        if (i > 100) { running = 0; }
    }

    print_str("Done\n");
    return 0;
}