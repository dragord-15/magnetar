// ============================================================================
// Magnetar GLB Hardware-Accelerated OpenGL Renderer (60 FPS Raylib-style)
// ============================================================================
// Pure Magnetar frontend communicating with lib/glb_gl_server (OpenGL + GLX).
// Build any game/viewer normally with:
//   ./magc examples/glb_viewer_gpu.mg -o /tmp/glb_viewer_gpu

use "glb_parser.mg";

extern fn sys_pipe(char* fds) -> int;
extern fn sys_fork() -> int;
extern fn sys_dup2(int oldfd, int newfd) -> int;
extern fn sys_execve(string path, char** argv, char** envp) -> int;
extern fn sys_wait4(int pid, int* wstatus, int options, char* rusage) -> int;

const int GLB_GPU_CMD_INIT         = 1;
const int GLB_GPU_CMD_UPLOAD_TEX   = 2;
const int GLB_GPU_CMD_UPLOAD_PRIM  = 3;
const int GLB_GPU_CMD_RENDER_FRAME = 4;
const int GLB_GPU_CMD_SAVE_PPM     = 5;
const int GLB_GPU_CMD_POLL_KEY     = 6;
const int GLB_GPU_CMD_QUIT         = 7;
const int GLB_GPU_CMD_ALIAS_TEX    = 8;

fn glb_gpu_texture_needed(GlbDocument* document, int texture_index) -> bool {
    if (document == null || document.materials == null) { return false; }
    for (int i = 0; i < document.material_count; i = i + 1) {
        GlbMaterial* material = document.materials + i * sizeof(GlbMaterial);
        if (material.base_color_texture == texture_index
            || material.normal_texture == texture_index) {
            return true;
        }
    }
    return false;
}

fn glb_gpu_pipe_fd(char* buf, int idx) -> int {
    int off = idx * 4;
    int b0 = cast<int>(*(buf + off + 0)) & 255;
    int b1 = cast<int>(*(buf + off + 1)) & 255;
    int b2 = cast<int>(*(buf + off + 2)) & 255;
    int b3 = cast<int>(*(buf + off + 3)) & 255;
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn glb_gpu_write_exact(int fd, char* buf, int count) -> bool {
    int sent = 0;
    while (sent < count) {
        int w = sys_write(fd, buf + sent, count - sent);
        if (w <= 0) { return false; }
        sent = sent + w;
    }
    return true;
}

fn glb_gpu_read_exact(int fd, char* buf, int count) -> bool {
    int got = 0;
    while (got < count) {
        int r = sys_read(fd, buf + got, count - got);
        if (r <= 0) { return false; }
        got = got + r;
    }
    return true;
}

fn glb_gpu_write_i32(int fd, int val) -> bool {
    char* b = alloc<char>(4);
    if (b == null) { return false; }
    *(b + 0) = cast<char>(val & 255);
    *(b + 1) = cast<char>((val >> 8) & 255);
    *(b + 2) = cast<char>((val >> 16) & 255);
    *(b + 3) = cast<char>((val >> 24) & 255);
    bool ok = glb_gpu_write_exact(fd, b, 4);
    free(b);
    return ok;
}

fn glb_gpu_read_i32(int fd, int* out_val) -> bool {
    char* b = alloc<char>(4);
    if (b == null) { return false; }
    bool ok = glb_gpu_read_exact(fd, b, 4);
    if (ok) {
        int v0 = cast<int>(*(b + 0)) & 255;
        int v1 = cast<int>(*(b + 1)) & 255;
        int v2 = cast<int>(*(b + 2)) & 255;
        int v3 = cast<int>(*(b + 3)) & 255;
        int v = v0 | (v1 << 8) | (v2 << 16) | (v3 << 24);
        if (v3 >= 128) { v = v - 4294967296; }
        *out_val = v;
    }
    free(b);
    return ok;
}

fn glb_gpu_upload_textures(int wfd, GlbDocument* document, int tex_dir_addr) -> void {
    if (document == null || document.texture_count <= 0) { return; }
    int* image_slot = alloc<int>(document.image_count);
    if (image_slot == null) { return; }
    for (int i = 0; i < document.image_count; i = i + 1) { image_slot[i] = -1; }
    for (int i = 0; i < document.texture_count; i = i + 1) {
        if (!glb_gpu_texture_needed(document, i)) { continue; }
        GlbTexture* tex = document.textures + i * sizeof(GlbTexture);
        if (tex.source < 0 || tex.source >= document.image_count) { continue; }
        if (image_slot[tex.source] >= 0) {
            glb_gpu_write_i32(wfd, GLB_GPU_CMD_ALIAS_TEX);
            glb_gpu_write_i32(wfd, i);
            glb_gpu_write_i32(wfd, image_slot[tex.source]);
            continue;
        }
        Image* img = null;
        if (tex_dir_addr != 0) {
            GlbViewer tmp_v;
            tmp_v.texture_root_addr = tex_dir_addr;
            img = glb_r_load_external_texture(&tmp_v, tex.source);
        } else {
            img = glb_r_decode_png(document, tex.source);
        }
        if (img != null && image_is_valid(img)) {
            glb_gpu_write_i32(wfd, GLB_GPU_CMD_UPLOAD_TEX);
            glb_gpu_write_i32(wfd, i);
            glb_gpu_write_i32(wfd, img.width);
            glb_gpu_write_i32(wfd, img.height);
            glb_gpu_write_exact(wfd, img.data, img.width * img.height * 4);
            image_slot[tex.source] = i;
        }
        if (img != null) { image_destroy(img); }
    }
    free(image_slot);
}

fn glb_gpu_upload_scene(int wfd, GlbDocument* document) -> int {
    int total_tris = 0;
    float* pbr = alloc<float>(12);
    if (document.node_count > 0 && document.nodes != null) {
        for (int n = 0; n < document.node_count; n = n + 1) {
            GlbNode* node = document.nodes + n * sizeof(GlbNode);
            if (node.mesh < 0 || node.mesh >= document.mesh_count) { continue; }
            GlbMesh* mesh = document.meshes + node.mesh * sizeof(GlbMesh);
            int has_mat = 0;
            if (node.has_world_matrix && node.world_matrix != null) { has_mat = 1; }
            for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
                if (!prim.decoded) {
                    if (!glb_decode_primitive(document, prim)) { continue; }
                }
                if (prim.vertices == null || prim.indices == null || prim.index_count < 3) {
                    continue;
                }
                float r = 0.85; float g = 0.85; float b = 0.85; float a = 1.0;
                float rough = 0.65; float metal = 0.0;
                int tex_slot = -1;
                int norm_slot = -1;
                int is_blend = 0;
                if (prim.material >= 0 && prim.material < document.material_count && document.materials != null) {
                    GlbMaterial* mat = document.materials + prim.material * sizeof(GlbMaterial);
                    r = mat.base_color_r;
                    g = mat.base_color_g;
                    b = mat.base_color_b;
                    a = mat.base_color_a;
                    rough = mat.roughness_factor;
                    metal = mat.metallic_factor;
                    if (cast<char*>(mat.alpha_mode) != null && str_equals(mat.alpha_mode, "BLEND")) {
                        is_blend = 1;
                    }
                    if (mat.base_color_texture >= 0 && mat.base_color_texture < document.texture_count) {
                        tex_slot = mat.base_color_texture;
                    }
                    if (mat.normal_texture >= 0 && mat.normal_texture < document.texture_count) {
                        norm_slot = mat.normal_texture;
                    }
                }
                pbr[0] = r; pbr[1] = g; pbr[2] = b; pbr[3] = a;
                pbr[4] = rough; pbr[5] = metal;
                glb_gpu_write_i32(wfd, GLB_GPU_CMD_UPLOAD_PRIM);
                glb_gpu_write_i32(wfd, has_mat);
                if (has_mat == 1) {
                    glb_gpu_write_exact(wfd, cast<char*>(node.world_matrix), 64);
                }
                glb_gpu_write_i32(wfd, prim.vertex_count);
                glb_gpu_write_i32(wfd, prim.index_count);
                glb_gpu_write_i32(wfd, tex_slot);
                glb_gpu_write_i32(wfd, norm_slot);
                glb_gpu_write_i32(wfd, is_blend);
                glb_gpu_write_exact(wfd, cast<char*>(pbr), 48);
                glb_gpu_write_exact(wfd, cast<char*>(prim.vertices), prim.vertex_count * sizeof(GlbVertex));
                glb_gpu_write_exact(wfd, cast<char*>(prim.indices), prim.index_count * 8);
                total_tris = total_tris + prim.index_count / 3;
            }
        }
    }
    if (pbr != null) { free(pbr); }
    return total_tris;
}

fn glb_gpu_run_args(string default_path, int argc, char** argv) -> int {
    string path = default_path;
    int single_frame = 0;
    int tex_dir_addr = 0;
    if (argc > 1) { path = argv[1]; }
    if (argc > 2) {
        if (str_equals(argv[2], "--once")) {
            single_frame = 1;
        } else {
            tex_dir_addr = cast<int>(argv[2]);
        }
    }
    if (argc > 3 && str_equals(argv[3], "--once")) { single_frame = 1; }

    int path_len = len(path);
    if (path_len >= 4) {
        char* suffix = cast<char*>(path) + path_len - 4;
        if ((suffix[0] == cast<char>(46))
            && ((suffix[1] == cast<char>(102) || suffix[1] == cast<char>(70)))
            && ((suffix[2] == cast<char>(98) || suffix[2] == cast<char>(66)))
            && ((suffix[3] == cast<char>(120) || suffix[3] == cast<char>(88)))) {
            char** fbx_argv = alloc<char*>(3);
            if (fbx_argv == null) { return 1; }
            fbx_argv[0] = cast<char*>("lib/glb_gl_server");
            fbx_argv[1] = cast<char*>(path);
            fbx_argv[2] = null;
            sys_execve("lib/glb_gl_server", fbx_argv, null);
            print("ERROR: failed to start native FBX viewer\n");
            free(fbx_argv);
            return 1;
        }
    }

    char* p_c2s = alloc<char>(8);
    char* p_s2c = alloc<char>(8);
    if (sys_pipe(p_c2s) != 0 || sys_pipe(p_s2c) != 0) {
        print("ERROR: pipe failed\n");
        return 1;
    }
    int c2s_r = glb_gpu_pipe_fd(p_c2s, 0);
    int c2s_w = glb_gpu_pipe_fd(p_c2s, 1);
    int s2c_r = glb_gpu_pipe_fd(p_s2c, 0);
    int s2c_w = glb_gpu_pipe_fd(p_s2c, 1);
    free(p_c2s);
    free(p_s2c);

    int pid = sys_fork();
    if (pid < 0) {
        print("ERROR: fork failed\n");
        return 1;
    }
    if (pid == 0) {
        sys_dup2(c2s_r, 0);
        sys_dup2(s2c_w, 1);
        sys_close(c2s_r); sys_close(c2s_w);
        sys_close(s2c_r); sys_close(s2c_w);
        char** child_argv = alloc<char*>(2);
        child_argv[0] = cast<char*>("lib/glb_gl_server");
        child_argv[1] = null;
        sys_execve("lib/glb_gl_server", child_argv, null);
        return 127;
    }
    sys_close(c2s_r);
    sys_close(s2c_w);

    string title = "Magnetar GLB GPU Viewer (OpenGL)";
    glb_gpu_write_i32(c2s_w, GLB_GPU_CMD_INIT);
    glb_gpu_write_i32(c2s_w, 1280);
    glb_gpu_write_i32(c2s_w, 720);
    glb_gpu_write_i32(c2s_w, len(title));
    glb_gpu_write_exact(c2s_w, cast<char*>(title), len(title));

    int init_ok = -1;
    if (!glb_gpu_read_i32(s2c_r, &init_ok) || init_ok != 0) {
        print("ERROR: OpenGL GPU server init failed\n");
        sys_close(c2s_w); sys_close(s2c_r);
        int st = 0; sys_wait4(pid, &st, 0, null);
        return 1;
    }

    GlbDocument* document = glb_load(path);
    if (document == null || !document.valid) {
        print("ERROR: cannot load GLB\n");
        if (document != null) { glb_free(document); }
        glb_gpu_write_i32(c2s_w, GLB_GPU_CMD_QUIT);
        sys_close(c2s_w); sys_close(s2c_r);
        int st = 0; sys_wait4(pid, &st, 0, null);
        return 1;
    }
    if (document.node_count > 0) { glb_compute_world_matrices(document); }
    if (!glb_compute_bounds(document)) {
        print("ERROR: GLB has no bounds\n");
        glb_free(document);
        glb_gpu_write_i32(c2s_w, GLB_GPU_CMD_QUIT);
        sys_close(c2s_w); sys_close(s2c_r);
        int st = 0; sys_wait4(pid, &st, 0, null);
        return 1;
    }

    glb_gpu_upload_textures(c2s_w, document, tex_dir_addr);
    int total_tris = glb_gpu_upload_scene(c2s_w, document);
    print("GPU uploaded triangles="); print(total_tris); print("\n");

    float min_x = document.bounds_min_x; float min_y = document.bounds_min_y;
    float min_z = document.bounds_min_z; float max_x = document.bounds_max_x;
    float max_y = document.bounds_max_y; float max_z = document.bounds_max_z;
    float cx = (min_x + max_x) * 0.5;
    float cy = (min_y + max_y) * 0.5;
    float cz = (min_z + max_z) * 0.5;
    float span = glb_r_maxf(max_x - min_x, glb_r_maxf(max_y - min_y, max_z - min_z));
    if (span < 0.001) { span = 1.0; }
    float scale = 8.5 / span;
    float dist = span * 0.8660254 * 0.55 * scale;
    float yaw = 2.35;
    float pitch = -0.26;
    float lx = 0.55; float ly = 0.72; float lz = 0.42;

    float* cam_params = alloc<float>(16);
    float* light_params = alloc<float>(10);

    int frame = 0;
    int running = 1;
    while (running == 1) {
        int ev_status = 1;
        while (ev_status > 0) {
            int key = 0;
            glb_gpu_write_i32(c2s_w, GLB_GPU_CMD_POLL_KEY);
            if (!glb_gpu_read_i32(s2c_r, &ev_status) || !glb_gpu_read_i32(s2c_r, &key)) {
                running = 0; break;
            }
            if (ev_status < 0) { running = 0; break; }
            if (ev_status > 0) {
                if (key == 130) { yaw = yaw - 0.08; }
                if (key == 131) { yaw = yaw + 0.08; }
                if (key == 128) { pitch = glb_r_clampf(pitch - 0.04, -1.20, 0.25); }
                if (key == 129) { pitch = glb_r_clampf(pitch + 0.04, -1.20, 0.25); }
                if (key == 119) { cz = cz + 0.5; }
                if (key == 115) { cz = cz - 0.5; }
                if (key == 97)  { cx = cx - 0.5; }
                if (key == 100) { cx = cx + 0.5; }
                if (key == 113) { cy = cy + 0.3; }
                if (key == 101) { cy = cy - 0.3; }
                if (key == 106) {
                    float nlx = lx * 0.98 - lz * 0.199;
                    float nlz = lx * 0.199 + lz * 0.98;
                    lx = nlx; lz = nlz;
                }
                if (key == 108) {
                    float nlx = lx * 0.98 + lz * 0.199;
                    float nlz = 0.0 - lx * 0.199 + lz * 0.98;
                    lx = nlx; lz = nlz;
                }
            }
        }
        if (running == 0) { break; }

        cam_params[0] = cx; cam_params[1] = cy; cam_params[2] = cz;
        cam_params[3] = scale; cam_params[4] = dist;
        cam_params[5] = yaw; cam_params[6] = pitch; cam_params[7] = 45.0;

        light_params[0] = lx; light_params[1] = ly; light_params[2] = lz;
        light_params[3] = 1.05; light_params[4] = 0.35;

        glb_gpu_write_i32(c2s_w, GLB_GPU_CMD_RENDER_FRAME);
        glb_gpu_write_exact(c2s_w, cast<char*>(cam_params), 64);
        glb_gpu_write_exact(c2s_w, cast<char*>(light_params), 40);
        int done = 0;
        glb_gpu_read_i32(s2c_r, &done);

        if (frame == 0) {
            string ppm_path = "/tmp/glb_gpu_frame.ppm";
            glb_gpu_write_i32(c2s_w, GLB_GPU_CMD_SAVE_PPM);
            glb_gpu_write_i32(c2s_w, len(ppm_path));
            glb_gpu_write_exact(c2s_w, cast<char*>(ppm_path), len(ppm_path));
            int save_ok = -1;
            glb_gpu_read_i32(s2c_r, &save_ok);
            if (save_ok == 0) {
                print("GPU frame dumped: /tmp/glb_gpu_frame.ppm\n");
            }
        }
        frame = frame + 1;
        if (single_frame == 1) { break; }
        sleep_ms(16);
    }

    if (cam_params != null) { free(cam_params); }
    if (light_params != null) { free(light_params); }
    glb_gpu_write_i32(c2s_w, GLB_GPU_CMD_QUIT);
    sys_close(c2s_w);
    sys_close(s2c_r);
    int st = 0; sys_wait4(pid, &st, 0, null);
    glb_free(document);
    return 0;
}
