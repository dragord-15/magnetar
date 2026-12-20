// camera_ai_app.mg — Live GUI Computer Vision AI App for Magnetar (Desktop)
// Features:
//   - Continuous live loop (runs until window is closed)
//   - Graphical X11/Framebuffer window with live camera feed (2x scaled 640x480)
//   - Real-time Face Detection & Face Recognition (VisionFaceDB)
//   - Human vs Inanimate vs Vehicle vs Moving Object Classification
//   - Multi-frame Object Tracking (VisionTracker) + Side AI Telemetry Panel
//
// Build: ./magc examples/camera_ai_app.mg -o /tmp/camera_ai_app
// Run:   /tmp/camera_ai_app [/dev/video0]

use "lib/image.mg";
use "lib/vision.mg";
use "lib/gui.mg";

extern fn print_str(string s) -> void;

fn app_rgb(int r, int g, int b) -> int {
    return ((r & 255) << 16) | ((g & 255) << 8) | (b & 255);
}

fn app_draw_box(Image* img, int x0, int y0, int w, int h, int r, int g, int b) -> void {
    int y = y0;
    while (y < y0 + h) {
        int x = x0;
        while (x < x0 + w) {
            image_set_pixel(img, x, y, r, g, b, 255);
            x = x + 1;
        }
        y = y + 1;
    }
}

fn app_draw_sim_face(Image* img, int fx, int fy, int fw, int fh) -> void {
    app_draw_box(img, fx, fy, fw, fh, 210, 155, 120);
    app_draw_box(img, fx + (fw * 20) / 100, fy + (fh * 28) / 100, (fw * 20) / 100, (fh * 12) / 100, 90, 60, 48);
    app_draw_box(img, fx + (fw * 60) / 100, fy + (fh * 28) / 100, (fw * 20) / 100, (fh * 12) / 100, 90, 60, 48);
    app_draw_box(img, fx + (fw * 32) / 100, fy + (fh * 72) / 100, (fw * 36) / 100, (fh * 10) / 100, 130, 70, 65);
}

fn app_render_sim_frame(Image* img, int step) -> void {
    app_draw_box(img, 0, 0, img.width, img.height, 24, 28, 38);
    // Static inanimate desk/monitor object
    app_draw_box(img, 210, 130, 65, 60, 175, 180, 195);
    // Moving human walking across the scene
    int hx = 20 + ((step * 6) % 210);
    app_draw_sim_face(img, hx + 6, 32, 32, 36);
    app_draw_box(img, hx, 70, 44, 64, 45, 95, 170);
    // Moving non-human object (e.g. rolling ball)
    int bx = 260 - ((step * 5) % 240);
    app_draw_box(img, bx, 175, 24, 24, 40, 200, 80);
}

// Blit 320x240 Image* to GUI window at (ox, oy) scaled 2x (640x480)
fn app_blit_camera_2x(Image* img, int ox, int oy) -> void {
    if (img == null || img.data == null) { return; }
    int w = img.width;
    int h = img.height;
    int y = 0;
    while (y < h) {
        int dy = oy + y * 2;
        int row_off = y * img.stride;
        int x = 0;
        while (x < w) {
            int off = row_off + x * 4;
            int r = v_byte(img.data, off);
            int g = v_byte(img.data, off + 1);
            int b = v_byte(img.data, off + 2);
            int col = app_rgb(r, g, b);
            int dx = ox + x * 2;
            gui_put_pixel(dx, dy, col);
            gui_put_pixel(dx + 1, dy, col);
            gui_put_pixel(dx, dy + 1, col);
            gui_put_pixel(dx + 1, dy + 1, col);
            x = x + 1;
        }
        y = y + 1;
    }
}

fn app_label_color(int label) -> int {
    if (label == VISION_LABEL_FACE) { return 0x00F5D4; }
    if (label == VISION_LABEL_HUMAN) { return 0x38E54D; }
    if (label == VISION_LABEL_VEHICLE) { return 0xFF9F1C; }
    if (label == VISION_LABEL_INANIMATE) { return 0x6C9BFF; }
    return 0xFFE66D;
}

fn main(int argc, char** argv) -> int {
    string dev = "/dev/video0";
    if (argc > 1) { dev = cast<string>(argv[1]); }

    int cam_w = 320;
    int cam_h = 240;

    int err = dsk_init_window(920, 560, "Magnetar Vision AI - Live Camera");
    if (err != 0) {
        print_str("Failed to initialize GUI window\n");
        return err;
    }
    dsk_set_theme(1); // Dark theme

    int use_camera = 0;
    VisionStream stream;
    vision_stream_init(&stream);

    if (vision_camera_available(dev) && vision_ffmpeg_available()) {
        if (vision_stream_open(&stream, dev, cam_w, cam_h)) {
            use_camera = 1;
        }
    }

    Image* frame = image_new(cam_w, cam_h);
    VisionMotion motion;
    vision_motion_init(&motion, cam_w, cam_h, 45);

    VisionResult scene;
    vision_result_init(&scene, 32);

    VisionResult faces;
    vision_result_init(&faces, 16);

    VisionFaceDB facedb;
    vision_facedb_init(&facedb, 16);
    int enrolled = 0;
    int* enc_buf = alloc<int>(16);
    string last_face_name = "None";

    VisionTracker tracker;
    vision_tracker_init(&tracker, 60);

    int frame_num = 0;
    int vx = 16;
    int vy = 54;

    // Continuous live loop until user closes the window
    while (dsk_running() == 1) {
        dsk_frame();

        if (use_camera == 1) {
            if (!vision_stream_read(&stream, frame)) {
                app_render_sim_frame(frame, frame_num);
            }
        } else {
            app_render_sim_frame(frame, frame_num);
        }

        int total = vision_analyze_scene(&motion, frame, 140, &scene);
        vision_tracker_update(&tracker, &scene);
        int face_cnt = vision_detect_faces(frame, 100, &faces);

        int n_human = 0;
        int n_inan = 0;
        int n_other = 0;
        int ci = 0;
        while (ci < scene.count) {
            VisionObject co = vision_get_object(&scene, ci);
            if (co.label == VISION_LABEL_HUMAN) { n_human = n_human + 1; }
            else if (co.label == VISION_LABEL_INANIMATE) { n_inan = n_inan + 1; }
            else if (co.label != VISION_LABEL_FACE) { n_other = n_other + 1; }
            ci = ci + 1;
        }

        // Face enrollment & recognition
        int fi = 0;
        while (fi < face_cnt) {
            VisionObject fo = vision_get_object(&faces, fi);
            if (vision_face_encode(frame, fo, enc_buf)) {
                if (enrolled == 0) {
                    vision_facedb_add(&facedb, "Authorized_User", enc_buf);
                    enrolled = 1;
                    last_face_name = "Authorized_User";
                } else {
                    last_face_name = vision_facedb_identify(&facedb, enc_buf, 1600);
                }
            }
            fi = fi + 1;
        }

        // ─── Render GUI ───
        gui_clear(0x11131A);

        // Header bar
        gui_fill_rect(0, 0, 920, 40, 0x1A1E29);
        gui_draw_text(16, 12, "MAGNETAR VISION AI  |  LIVE CAMERA & OBJECT CLASSIFIER", 0x00F5D4, 0x1A1E29, 1);
        if (use_camera == 1) {
            gui_draw_text(740, 12, "STATUS: LIVE CAM", 0x38E54D, 0x1A1E29, 1);
        } else {
            gui_draw_text(740, 12, "STATUS: SIM MODE", 0xFFE66D, 0x1A1E29, 1);
        }

        // Live video viewport (640x480)
        gui_draw_rect(vx - 2, vy - 2, 644, 484, 0x2E3446);
        app_blit_camera_2x(frame, vx, vy);

        // Draw detection overlays onto GUI viewport (2x scaled)
        int di = 0;
        while (di < scene.count) {
            VisionObject o = vision_get_object(&scene, di);
            int bx = vx + o.x * 2;
            int by = vy + o.y * 2;
            int bw = o.w * 2;
            int bh = o.h * 2;
            int col = app_label_color(o.label);
            gui_draw_rect(bx, by, bw, bh, col);
            gui_draw_rect(bx + 1, by + 1, bw - 2, bh - 2, col);
            string tag = vision_label_name(o.label);
            if (o.label == VISION_LABEL_FACE && enrolled == 1) { tag = last_face_name; }
            gui_draw_text(bx + 2, by > 16 ? by - 14 : by + 2, tag, col, 0x11131A, 1);
            di = di + 1;
        }

        // Right telemetry sidebar
        int sx = 674;
        gui_fill_rect(sx, vy, 230, 480, 0x181B24);
        gui_draw_rect(sx, vy, 230, 480, 0x2E3446);
        gui_draw_text(sx + 12, vy + 12, "AI TELEMETRY", 0x00F5D4, 0x181B24, 1);

        gui_draw_text(sx + 12, vy + 42, "Frame:", 0x9AA4BF, 0x181B24, 1);
        gui_draw_text(sx + 110, vy + 42, dsk_itoa(frame_num), 0xFFFFFF, 0x181B24, 1);

        gui_draw_text(sx + 12, vy + 66, "Humans:", 0x38E54D, 0x181B24, 1);
        gui_draw_text(sx + 110, vy + 66, dsk_itoa(n_human), 0xFFFFFF, 0x181B24, 1);

        gui_draw_text(sx + 12, vy + 90, "Faces:", 0x00F5D4, 0x181B24, 1);
        gui_draw_text(sx + 110, vy + 90, dsk_itoa(face_cnt), 0xFFFFFF, 0x181B24, 1);

        gui_draw_text(sx + 12, vy + 114, "Inanimate:", 0x6C9BFF, 0x181B24, 1);
        gui_draw_text(sx + 110, vy + 114, dsk_itoa(n_inan), 0xFFFFFF, 0x181B24, 1);

        gui_draw_text(sx + 12, vy + 138, "Moving:", 0xFFE66D, 0x181B24, 1);
        gui_draw_text(sx + 110, vy + 138, dsk_itoa(n_other), 0xFFFFFF, 0x181B24, 1);

        gui_draw_text(sx + 12, vy + 170, "Face ID:", 0x9AA4BF, 0x181B24, 1);
        gui_draw_text(sx + 12, vy + 188, last_face_name, 0x00F5D4, 0x181B24, 1);

        gui_draw_text(sx + 12, vy + 224, "ACTIVE TRACKS:", 0x9AA4BF, 0x181B24, 1);
        int li = 0;
        int max_list = total;
        if (max_list > 10) { max_list = 10; }
        while (li < max_list) {
            VisionObject to = vision_get_object(&scene, li);
            int ly = vy + 246 + li * 20;
            gui_draw_text(sx + 12, ly, dsk_itoa(to.id), 0x9AA4BF, 0x181B24, 1);
            gui_draw_text(sx + 38, ly, vision_label_name(to.label), app_label_color(to.label), 0x181B24, 1);
            li = li + 1;
        }

        frame_num = frame_num + 1;
    }

    free(enc_buf);
    vision_tracker_free(&tracker);
    vision_facedb_free(&facedb);
    vision_result_free(&faces);
    vision_result_free(&scene);
    vision_motion_free(&motion);
    vision_stream_close(&stream);
    image_destroy(frame);
    dsk_shutdown();
    return 0;
}
