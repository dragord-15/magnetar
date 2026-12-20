#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <GL/gl.h>
#include <GL/glext.h>
#include <GL/glx.h>
#include <dirent.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <png.h>
#include "ufbx.h"

#define CMD_INIT         1
#define CMD_UPLOAD_TEX   2
#define CMD_UPLOAD_PRIM  3
#define CMD_RENDER_FRAME 4
#define CMD_SAVE_PPM     5
#define CMD_POLL_KEY     6
#define CMD_QUIT         7
#define CMD_ALIAS_TEX    8

#define MAX_GL_TEX  512
#define MAX_GL_PRIM 4096

#ifndef GL_TEXTURE_MAX_ANISOTROPY_EXT
#define GL_TEXTURE_MAX_ANISOTROPY_EXT 0x84FE
#endif
#ifndef GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT
#define GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT 0x84FF
#endif

typedef struct {
    GLuint list_id;
    int is_blend;
    int tex_slot;
    int norm_slot;
    float rgba[4];
    float roughness;
    float metallic;
} GpuPrim;

static Display* g_dpy = NULL;
static Window g_win = 0;
static GLXContext g_ctx = NULL;
static Atom g_wm_delete = 0;
static int g_w = 1280;
static int g_h = 720;

static GLuint g_textures[MAX_GL_TEX];
static int g_tex_valid[MAX_GL_TEX];
static GpuPrim g_prims[MAX_GL_PRIM];
static int g_prim_count = 0;
static float g_max_aniso = 1.0f;

static char* fbx_model_dir(const char* path) {
    const char* slash = strrchr(path, '/');
    size_t len = slash ? (size_t)(slash - path) : 1;
    char* dir = (char*)malloc(len + 1);
    if (!dir) return NULL;
    if (slash) memcpy(dir, path, len);
    else dir[0] = '.';
    dir[len] = '\0';
    return dir;
}

static PFNGLGENERATEMIPMAPPROC p_glGenerateMipmap = NULL;

static int fbx_try_png_path(const char* path, int slot) {
    png_image image;
    memset(&image, 0, sizeof(image));
    image.version = PNG_IMAGE_VERSION;
    if (!png_image_begin_read_from_file(&image, path)) return 0;
    image.format = PNG_FORMAT_RGBA;
    png_bytep pixels = (png_bytep)malloc(PNG_IMAGE_SIZE(image));
    if (!pixels || !png_image_finish_read(&image, NULL, pixels, 0, NULL)) {
        free(pixels);
        png_image_free(&image);
        return 0;
    }
    if (slot < 0 || slot >= MAX_GL_TEX) {
        free(pixels);
        png_image_free(&image);
        return 0;
    }
    glGenTextures(1, &g_textures[slot]);
    glBindTexture(GL_TEXTURE_2D, g_textures[slot]);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    if (g_max_aniso > 1.0f) glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT, g_max_aniso);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, (GLsizei)image.width, (GLsizei)image.height,
                 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    if (p_glGenerateMipmap) p_glGenerateMipmap(GL_TEXTURE_2D);
    glBindTexture(GL_TEXTURE_2D, 0);
    g_tex_valid[slot] = 1;
    free(pixels);
    png_image_free(&image);
    return 1;
}

static int fbx_load_texture(const ufbx_texture* texture, const char* model_path, int slot) {
    if (!texture || slot < 0 || slot >= MAX_GL_TEX) return -1;
    if (texture->content.data && texture->content.size > 0) {
        png_image image;
        memset(&image, 0, sizeof(image));
        image.version = PNG_IMAGE_VERSION;
        if (!png_image_begin_read_from_memory(&image, texture->content.data, texture->content.size)) return -1;
        image.format = PNG_FORMAT_RGBA;
        png_bytep pixels = (png_bytep)malloc(PNG_IMAGE_SIZE(image));
        if (!pixels || !png_image_finish_read(&image, NULL, pixels, 0, NULL)) {
            free(pixels);
            png_image_free(&image);
            return -1;
        }
        glGenTextures(1, &g_textures[slot]);
        glBindTexture(GL_TEXTURE_2D, g_textures[slot]);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        if (g_max_aniso > 1.0f) glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT, g_max_aniso);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, (GLsizei)image.width, (GLsizei)image.height,
                     0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        if (p_glGenerateMipmap) p_glGenerateMipmap(GL_TEXTURE_2D);
        glBindTexture(GL_TEXTURE_2D, 0);
        g_tex_valid[slot] = 1;
        free(pixels);
        png_image_free(&image);
        return slot;
    }

    char* dir = fbx_model_dir(model_path);
    if (!dir) return -1;
    const char* raw = texture->filename.data;
    if (!raw || !*raw) raw = texture->relative_filename.data;
    if (!raw || !*raw) { free(dir); return -1; }
    char candidate[4096];
    if (raw[0] == '/') {
        if (fbx_try_png_path(raw, slot)) { free(dir); return slot; }
    } else {
        if (fbx_try_png_path(raw, slot)) { free(dir); return slot; }
        snprintf(candidate, sizeof(candidate), "%s/%s", dir, raw);
        if (fbx_try_png_path(candidate, slot)) { free(dir); return slot; }
        const char* base = strrchr(raw, '/');
        base = base ? base + 1 : raw;
        snprintf(candidate, sizeof(candidate), "%s/Textures/%s", dir, base);
        if (fbx_try_png_path(candidate, slot)) { free(dir); return slot; }
    }
    free(dir);
    return -1;
}

// GLSL function pointers
static PFNGLCREATESHADERPROC p_glCreateShader = NULL;
static PFNGLSHADERSOURCEPROC p_glShaderSource = NULL;
static PFNGLCOMPILESHADERPROC p_glCompileShader = NULL;
static PFNGLGETSHADERIVPROC p_glGetShaderiv = NULL;
static PFNGLGETSHADERINFOLOGPROC p_glGetShaderInfoLog = NULL;
static PFNGLCREATEPROGRAMPROC p_glCreateProgram = NULL;
static PFNGLATTACHSHADERPROC p_glAttachShader = NULL;
static PFNGLLINKPROGRAMPROC p_glLinkProgram = NULL;
static PFNGLGETPROGRAMIVPROC p_glGetProgramiv = NULL;
static PFNGLUSEPROGRAMPROC p_glUseProgram = NULL;
static PFNGLGETUNIFORMLOCATIONPROC p_glGetUniformLocation = NULL;
static PFNGLUNIFORM1IPROC p_glUniform1i = NULL;
static PFNGLUNIFORM1FPROC p_glUniform1f = NULL;
static PFNGLUNIFORM3FPROC p_glUniform3f = NULL;
static PFNGLUNIFORM4FPROC p_glUniform4f = NULL;
static PFNGLACTIVETEXTUREPROC p_glActiveTexture = NULL;

static GLuint g_prog = 0;
static GLint u_base_tex = -1;
static GLint u_norm_tex = -1;
static GLint u_has_base_tex = -1;
static GLint u_has_norm_tex = -1;
static GLint u_is_blend = -1;
static GLint u_base_color = -1;
static GLint u_roughness = -1;
static GLint u_metallic = -1;
static GLint u_light_dir = -1;
static GLint u_light_int = -1;
static GLint u_ambient = -1;
static GLint u_cam_pos = -1;

static const char* VS_SRC =
    "#version 120\n"
    "varying vec3 v_pos_view;\n"
    "varying vec3 v_norm_view;\n"
    "varying vec3 v_norm_world;\n"
    "varying vec2 v_uv;\n"
    "void main() {\n"
    "    vec4 vp = gl_ModelViewMatrix * gl_Vertex;\n"
    "    v_pos_view = vp.xyz;\n"
    "    v_norm_view = normalize(gl_NormalMatrix * gl_Normal);\n"
    "    v_norm_world = normalize(gl_Normal);\n"
    "    v_uv = gl_MultiTexCoord0.xy;\n"
    "    gl_Position = gl_ProjectionMatrix * vp;\n"
    "}\n";

static const char* FS_SRC =
    "#version 120\n"
    "uniform sampler2D u_base_tex;\n"
    "uniform sampler2D u_norm_tex;\n"
    "uniform int u_has_base_tex;\n"
    "uniform int u_has_norm_tex;\n"
    "uniform int u_is_blend;\n"
    "uniform vec4 u_base_color;\n"
    "uniform float u_roughness;\n"
    "uniform float u_metallic;\n"
    "uniform vec3 u_light_dir;\n"
    "uniform float u_light_int;\n"
    "uniform float u_ambient;\n"
    "varying vec3 v_pos_view;\n"
    "varying vec3 v_norm_view;\n"
    "varying vec3 v_norm_world;\n"
    "varying vec2 v_uv;\n"
    "\n"
    "vec3 perturb_normal(vec3 N, vec3 p, vec2 uv) {\n"
    "    vec3 mapN = texture2D(u_norm_tex, uv).xyz * 2.0 - 1.0;\n"
    "    vec3 dp1 = dFdx(p);\n"
    "    vec3 dp2 = dFdy(p);\n"
    "    vec2 duv1 = dFdx(uv);\n"
    "    vec2 duv2 = dFdy(uv);\n"
    "    vec3 dp2perp = cross(dp2, N);\n"
    "    vec3 dp1perp = cross(N, dp1);\n"
    "    vec3 T = dp2perp * duv1.x + dp1perp * duv2.x;\n"
    "    vec3 B = dp2perp * duv1.y + dp1perp * duv2.y;\n"
    "    float invmax = inversesqrt(max(dot(T, T), dot(B, B)) + 1e-8);\n"
    "    mat3 TBN = mat3(T * invmax, B * invmax, N);\n"
    "    return normalize(TBN * mapN);\n"
    "}\n"
    "\n"
    "vec3 aces_tonemap(vec3 x) {\n"
    "    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);\n"
    "}\n"
    "\n"
    "void main() {\n"
    "    vec4 tex = vec4(1.0);\n"
    "    if (u_has_base_tex == 1) {\n"
    "        tex = texture2D(u_base_tex, v_uv);\n"
    "    }\n"
    "    float alpha = tex.a * u_base_color.a;\n"
    "    if (u_is_blend == 0 && alpha < 0.45) discard;\n"
    "\n"
    "    // Convert sRGB albedo to linear space\n"
    "    vec3 albedo = pow(max(tex.rgb, vec3(0.0)), vec3(2.2)) * pow(max(u_base_color.rgb, vec3(0.0)), vec3(2.2));\n"
    "\n"
    "    vec3 N = normalize(v_norm_view);\n"
    "    if (!gl_FrontFacing) N = -N;\n"
    "    if (u_has_norm_tex == 1) {\n"
    "        N = perturb_normal(N, v_pos_view, v_uv);\n"
    "    }\n"
    "\n"
    "    vec3 V = normalize(-v_pos_view);\n"
    "    vec3 L = normalize(u_light_dir);\n"
    "    vec3 H = normalize(L + V);\n"
    "\n"
    "    float ndotl = max(dot(N, L), 0.0);\n"
    "    float ndotv = max(dot(N, V), 0.0);\n"
    "    float ndoth = max(dot(N, H), 0.0);\n"
    "\n"
    "    // Hemisphere ambient (sky blue-white vs warm ground bounce)\n"
    "    float hemi = 0.5 + 0.5 * N.y;\n"
    "    vec3 sky_col = vec3(0.32, 0.40, 0.54);\n"
    "    vec3 gnd_col = vec3(0.14, 0.12, 0.10);\n"
    "    vec3 amb_col = mix(gnd_col, sky_col, hemi) * (u_ambient * 0.95);\n"
    "\n"
    "    // Direct sun diffuse + subtle fill light from opposite side\n"
    "    vec3 sun_col = vec3(1.18, 1.10, 0.96) * (u_light_int * 1.25);\n"
    "    vec3 L_fill = normalize(vec3(-L.x, 0.35, -L.z));\n"
    "    float fill_diff = max(dot(N, L_fill), 0.0) * 0.16;\n"
    "\n"
    "    // Specular highlight (PBR roughness-based)\n"
    "    float rough = clamp(u_roughness, 0.08, 1.0);\n"
    "    float shininess = mix(96.0, 8.0, rough);\n"
    "    float fresnel = 0.04 + 0.96 * pow(1.0 - ndotv, 4.0);\n"
    "    float spec_pow = pow(ndoth, shininess) * (0.25 + 0.75 * u_metallic) * (1.0 - rough * 0.75);\n"
    "    vec3 spec = sun_col * spec_pow * mix(vec3(fresnel), albedo, u_metallic);\n"
    "\n"
    "    vec3 lit = albedo * (amb_col + sun_col * ndotl + vec3(0.75, 0.85, 1.0) * fill_diff) + spec;\n"
    "\n"
    "    // Subtle aerial perspective at very far distances\n"
    "    float dist = length(v_pos_view);\n"
    "    float fog = clamp((dist - 16.0) / 36.0, 0.0, 0.30);\n"
    "    vec3 fog_col = vec3(0.08, 0.12, 0.19);\n"
    "    lit = mix(lit, fog_col, fog);\n"
    "\n"
    "    vec3 mapped = aces_tonemap(lit);\n"
    "    vec3 srgb = pow(mapped, vec3(1.0 / 2.2));\n"
    "    gl_FragColor = vec4(srgb, alpha);\n"
    "}\n";

static int load_gl_procs(void) {
    p_glCreateShader = (PFNGLCREATESHADERPROC)glXGetProcAddress((const GLubyte*)"glCreateShader");
    p_glShaderSource = (PFNGLSHADERSOURCEPROC)glXGetProcAddress((const GLubyte*)"glShaderSource");
    p_glCompileShader = (PFNGLCOMPILESHADERPROC)glXGetProcAddress((const GLubyte*)"glCompileShader");
    p_glGetShaderiv = (PFNGLGETSHADERIVPROC)glXGetProcAddress((const GLubyte*)"glGetShaderiv");
    p_glGetShaderInfoLog = (PFNGLGETSHADERINFOLOGPROC)glXGetProcAddress((const GLubyte*)"glGetShaderInfoLog");
    p_glCreateProgram = (PFNGLCREATEPROGRAMPROC)glXGetProcAddress((const GLubyte*)"glCreateProgram");
    p_glAttachShader = (PFNGLATTACHSHADERPROC)glXGetProcAddress((const GLubyte*)"glAttachShader");
    p_glLinkProgram = (PFNGLLINKPROGRAMPROC)glXGetProcAddress((const GLubyte*)"glLinkProgram");
    p_glGetProgramiv = (PFNGLGETPROGRAMIVPROC)glXGetProcAddress((const GLubyte*)"glGetProgramiv");
    p_glUseProgram = (PFNGLUSEPROGRAMPROC)glXGetProcAddress((const GLubyte*)"glUseProgram");
    p_glGetUniformLocation = (PFNGLGETUNIFORMLOCATIONPROC)glXGetProcAddress((const GLubyte*)"glGetUniformLocation");
    p_glUniform1i = (PFNGLUNIFORM1IPROC)glXGetProcAddress((const GLubyte*)"glUniform1i");
    p_glUniform1f = (PFNGLUNIFORM1FPROC)glXGetProcAddress((const GLubyte*)"glUniform1f");
    p_glUniform3f = (PFNGLUNIFORM3FPROC)glXGetProcAddress((const GLubyte*)"glUniform3f");
    p_glUniform4f = (PFNGLUNIFORM4FPROC)glXGetProcAddress((const GLubyte*)"glUniform4f");
    p_glActiveTexture = (PFNGLACTIVETEXTUREPROC)glXGetProcAddress((const GLubyte*)"glActiveTexture");
    p_glGenerateMipmap = (PFNGLGENERATEMIPMAPPROC)glXGetProcAddress((const GLubyte*)"glGenerateMipmap");
    return (p_glCreateShader && p_glCreateProgram && p_glUseProgram) ? 1 : 0;
}

static GLuint compile_shader(GLenum type, const char* src) {
    GLuint s = p_glCreateShader(type);
    p_glShaderSource(s, 1, &src, NULL);
    p_glCompileShader(s);
    GLint ok = 0;
    p_glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[1024];
        p_glGetShaderInfoLog(s, sizeof(log), NULL, log);
        fprintf(stderr, "[glb_gl_server] Shader compile error: %s\n", log);
        return 0;
    }
    return s;
}

static void init_pbr_shader(void) {
    if (!load_gl_procs()) return;
    GLuint vs = compile_shader(GL_VERTEX_SHADER, VS_SRC);
    GLuint fs = compile_shader(GL_FRAGMENT_SHADER, FS_SRC);
    if (!vs || !fs) return;
    g_prog = p_glCreateProgram();
    p_glAttachShader(g_prog, vs);
    p_glAttachShader(g_prog, fs);
    p_glLinkProgram(g_prog);
    GLint ok = 0;
    p_glGetProgramiv(g_prog, GL_LINK_STATUS, &ok);
    if (!ok) { g_prog = 0; return; }
    u_base_tex = p_glGetUniformLocation(g_prog, "u_base_tex");
    u_norm_tex = p_glGetUniformLocation(g_prog, "u_norm_tex");
    u_has_base_tex = p_glGetUniformLocation(g_prog, "u_has_base_tex");
    u_has_norm_tex = p_glGetUniformLocation(g_prog, "u_has_norm_tex");
    u_is_blend = p_glGetUniformLocation(g_prog, "u_is_blend");
    u_base_color = p_glGetUniformLocation(g_prog, "u_base_color");
    u_roughness = p_glGetUniformLocation(g_prog, "u_roughness");
    u_metallic = p_glGetUniformLocation(g_prog, "u_metallic");
    u_light_dir = p_glGetUniformLocation(g_prog, "u_light_dir");
    u_light_int = p_glGetUniformLocation(g_prog, "u_light_int");
    u_ambient = p_glGetUniformLocation(g_prog, "u_ambient");
}

static int read_exact(int fd, void* buf, size_t n) {
    char* p = (char*)buf;
    size_t got = 0;
    while (got < n) {
        ssize_t r = read(fd, p + got, n - got);
        if (r <= 0) return 0;
        got += (size_t)r;
    }
    return 1;
}

static int write_exact(int fd, const void* buf, size_t n) {
    const char* p = (const char*)buf;
    size_t sent = 0;
    while (sent < n) {
        ssize_t w = write(fd, p + sent, n - sent);
        if (w <= 0) return 0;
        sent += (size_t)w;
    }
    return 1;
}

static Display* open_any_display(void) {
    const char* env_dpy = getenv("DISPLAY");
    if (env_dpy && env_dpy[0]) {
        Display* d = XOpenDisplay(env_dpy);
        if (d) return d;
    }
    char proc_path[64];
    snprintf(proc_path, sizeof(proc_path), "/proc/%d/environ", (int)getppid());
    FILE* f = fopen(proc_path, "rb");
    if (f) {
        char buf[16384];
        size_t n = fread(buf, 1, sizeof(buf) - 1, f);
        fclose(f);
        buf[n] = '\0';
        size_t i = 0;
        const char* p_dpy = NULL;
        while (i < n) {
            if (strncmp(buf + i, "XAUTHORITY=", 11) == 0) {
                setenv("XAUTHORITY", buf + i + 11, 1);
            } else if (strncmp(buf + i, "DISPLAY=", 8) == 0) {
                p_dpy = buf + i + 8;
                setenv("DISPLAY", p_dpy, 1);
            }
            i += strlen(buf + i) + 1;
        }
        if (p_dpy) {
            Display* d = XOpenDisplay(p_dpy);
            if (d) return d;
        }
    }
    DIR* dir = opendir("/tmp/.X11-unix");
    if (dir) {
        struct dirent* ent;
        while ((ent = readdir(dir)) != NULL) {
            if (ent->d_name[0] == 'X') {
                char dname[32];
                snprintf(dname, sizeof(dname), ":%s", ent->d_name + 1);
                Display* d = XOpenDisplay(dname);
                if (d) { closedir(dir); return d; }
            }
        }
        closedir(dir);
    }
    return XOpenDisplay(":0");
}

static int init_gl_window(int width, int height, const char* title) {
    if (width <= 0) width = 1280;
    if (height <= 0) height = 720;
    g_w = width;
    g_h = height;

    g_dpy = open_any_display();
    if (!g_dpy) return -1;

    int screen = DefaultScreen(g_dpy);
    int attr_msaa[] = {
        GLX_RGBA, GLX_DOUBLEBUFFER, GLX_DEPTH_SIZE, 24,
        GLX_SAMPLE_BUFFERS, 1, GLX_SAMPLES, 4, None
    };
    int attr_basic[] = {
        GLX_RGBA, GLX_DOUBLEBUFFER, GLX_DEPTH_SIZE, 24, None
    };

    XVisualInfo* vi = glXChooseVisual(g_dpy, screen, attr_msaa);
    if (!vi) vi = glXChooseVisual(g_dpy, screen, attr_basic);
    if (!vi) return -1;

    Window root = RootWindow(g_dpy, vi->screen);
    XSetWindowAttributes swa;
    swa.colormap = XCreateColormap(g_dpy, root, vi->visual, AllocNone);
    swa.border_pixel = 0;
    swa.event_mask = ExposureMask | KeyPressMask | StructureNotifyMask;

    g_win = XCreateWindow(
        g_dpy, root, 0, 0, (unsigned int)width, (unsigned int)height,
        0, vi->depth, InputOutput, vi->visual,
        CWBorderPixel | CWColormap | CWEventMask, &swa
    );
    XStoreName(g_dpy, g_win, title ? title : "Magnetar GLB PBR Viewer");
    g_wm_delete = XInternAtom(g_dpy, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(g_dpy, g_win, &g_wm_delete, 1);
    XMapWindow(g_dpy, g_win);

    g_ctx = glXCreateContext(g_dpy, vi, NULL, GL_TRUE);
    XFree(vi);
    if (!g_ctx) return -1;
    glXMakeCurrent(g_dpy, g_win, g_ctx);

    glViewport(0, 0, width, height);
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LEQUAL);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    const char* exts = (const char*)glGetString(GL_EXTENSIONS);
    if (exts && strstr(exts, "GL_EXT_texture_filter_anisotropic")) {
        glGetFloatv(GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT, &g_max_aniso);
        if (g_max_aniso > 16.0f) g_max_aniso = 16.0f;
    }

    init_pbr_shader();
    memset(g_tex_valid, 0, sizeof(g_tex_valid));
    return 0;
}

static void draw_sky_backdrop(void) {
    glMatrixMode(GL_PROJECTION);
    glPushMatrix();
    glLoadIdentity();
    glMatrixMode(GL_MODELVIEW);
    glPushMatrix();
    glLoadIdentity();
    glDisable(GL_DEPTH_TEST);
    if (g_prog && p_glUseProgram) p_glUseProgram(0);
    glBegin(GL_QUADS);
    glColor3f(0.16f, 0.24f, 0.36f); glVertex2f(-1.0f, -1.0f);
    glColor3f(0.16f, 0.24f, 0.36f); glVertex2f( 1.0f, -1.0f);
    glColor3f(0.05f, 0.09f, 0.16f); glVertex2f( 1.0f,  1.0f);
    glColor3f(0.05f, 0.09f, 0.16f); glVertex2f(-1.0f,  1.0f);
    glEnd();
    glEnable(GL_DEPTH_TEST);
    glPopMatrix();
    glMatrixMode(GL_PROJECTION);
    glPopMatrix();
    glMatrixMode(GL_MODELVIEW);
}

static void draw_prim_list(const GpuPrim* p, const float* view_light_dir, float lint, float amb) {
    if (g_prog && p_glUseProgram) {
        p_glUniform1i(u_is_blend, p->is_blend);
        p_glUniform4f(u_base_color, p->rgba[0], p->rgba[1], p->rgba[2], p->rgba[3]);
        p_glUniform1f(u_roughness, p->roughness);
        p_glUniform1f(u_metallic, p->metallic);
        p_glUniform3f(u_light_dir, view_light_dir[0], view_light_dir[1], view_light_dir[2]);
        p_glUniform1f(u_light_int, lint);
        p_glUniform1f(u_ambient, amb);

        if (p->tex_slot >= 0 && p->tex_slot < MAX_GL_TEX && g_tex_valid[p->tex_slot]) {
            p_glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, g_textures[p->tex_slot]);
            p_glUniform1i(u_base_tex, 0);
            p_glUniform1i(u_has_base_tex, 1);
        } else {
            p_glUniform1i(u_has_base_tex, 0);
        }

        if (p->norm_slot >= 0 && p->norm_slot < MAX_GL_TEX && g_tex_valid[p->norm_slot]) {
            p_glActiveTexture(GL_TEXTURE1);
            glBindTexture(GL_TEXTURE_2D, g_textures[p->norm_slot]);
            p_glUniform1i(u_norm_tex, 1);
            p_glUniform1i(u_has_norm_tex, 1);
        } else {
            p_glUniform1i(u_has_norm_tex, 0);
        }
        p_glActiveTexture(GL_TEXTURE0);
    }
    glCallList(p->list_id);
}

static void render_frame(const float* cam_params, const float* light_params) {
    if (!g_dpy || !g_win) return;
    XWindowAttributes wa;
    if (XGetWindowAttributes(g_dpy, g_win, &wa)) {
        if (wa.width > 0 && wa.height > 0) {
            g_w = wa.width;
            g_h = wa.height;
        }
    }

    glViewport(0, 0, g_w, g_h);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    draw_sky_backdrop();

    float cx = cam_params[0];
    float cy = cam_params[1];
    float cz = cam_params[2];
    float scale = cam_params[3];
    float dist = cam_params[4];
    float yaw_rad = cam_params[5];
    float pitch_rad = cam_params[6];
    float fov_deg = cam_params[7];
    if (fov_deg < 10.0f) fov_deg = 45.0f;

    float aspect = (float)g_w / (float)g_h;
    float znear = 0.15f;
    float zfar = 500.0f;
    float top = znear * tanf(fov_deg * 3.14159265f / 360.0f);
    float right = top * aspect;

    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glFrustum(-right, right, -top, top, znear, zfar);

    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glTranslatef(0.0f, 0.0f, -dist);
    glRotatef(-pitch_rad * 180.0f / 3.14159265f, 1.0f, 0.0f, 0.0f);
    glRotatef(-yaw_rad * 180.0f / 3.14159265f, 0.0f, 1.0f, 0.0f);

    // Transform world-space light direction into view space using current rotation
    float mv[16];
    glGetFloatv(GL_MODELVIEW_MATRIX, mv);
    float lx = light_params[0], ly = light_params[1], lz = light_params[2];
    float v_light[3] = {
        mv[0]*lx + mv[4]*ly + mv[8]*lz,
        mv[1]*lx + mv[5]*ly + mv[9]*lz,
        mv[2]*lx + mv[6]*ly + mv[10]*lz
    };
    float lint = light_params[3];
    float amb = light_params[4];

    glScalef(scale, scale, scale);
    glTranslatef(-cx, -cy, -cz);

    if (g_prog && p_glUseProgram) p_glUseProgram(g_prog);

    for (int i = 0; i < g_prim_count; i++) {
        if (!g_prims[i].is_blend) draw_prim_list(&g_prims[i], v_light, lint, amb);
    }
    glDepthMask(GL_FALSE);
    for (int i = 0; i < g_prim_count; i++) {
        if (g_prims[i].is_blend) draw_prim_list(&g_prims[i], v_light, lint, amb);
    }
    glDepthMask(GL_TRUE);

    if (g_prog && p_glUseProgram) p_glUseProgram(0);
    glXSwapBuffers(g_dpy, g_win);
}

int main(void) {
    int in_fd = 0;
    int out_fd = 1;
    int32_t cmd = 0;

    while (read_exact(in_fd, &cmd, 4)) {
        if (cmd == CMD_INIT) {
            int32_t w = 1280, h = 720, tlen = 0;
            if (!read_exact(in_fd, &w, 4) || !read_exact(in_fd, &h, 4) || !read_exact(in_fd, &tlen, 4)) break;
            char title[256] = "Magnetar GLB PBR Viewer";
            if (tlen > 0 && tlen < 255) {
                read_exact(in_fd, title, (size_t)tlen);
                title[tlen] = '\0';
            }
            int32_t ok = init_gl_window(w, h, title);
            write_exact(out_fd, &ok, 4);
        } else if (cmd == CMD_UPLOAD_TEX) {
            int32_t slot = 0, w = 0, h = 0;
            if (!read_exact(in_fd, &slot, 4) || !read_exact(in_fd, &w, 4) || !read_exact(in_fd, &h, 4)) break;
            size_t sz = (size_t)w * (size_t)h * 4;
            unsigned char* rgba = (unsigned char*)malloc(sz);
            if (!rgba || !read_exact(in_fd, rgba, sz)) { free(rgba); break; }
            if (slot >= 0 && slot < MAX_GL_TEX) {
                if (!g_tex_valid[slot]) {
                    glGenTextures(1, &g_textures[slot]);
                    g_tex_valid[slot] = 1;
                }
                glBindTexture(GL_TEXTURE_2D, g_textures[slot]);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
                if (g_max_aniso > 1.0f) {
                    glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT, g_max_aniso);
                }
                glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
                if (p_glGenerateMipmap) p_glGenerateMipmap(GL_TEXTURE_2D);
                glBindTexture(GL_TEXTURE_2D, 0);
            }
            free(rgba);
        } else if (cmd == CMD_ALIAS_TEX) {
            int32_t slot = -1, source = -1;
            if (!read_exact(in_fd, &slot, 4) || !read_exact(in_fd, &source, 4)) break;
            if (slot >= 0 && slot < MAX_GL_TEX && source >= 0 && source < MAX_GL_TEX
                && g_tex_valid[source]) {
                g_textures[slot] = g_textures[source];
                g_tex_valid[slot] = 1;
            }
        } else if (cmd == CMD_UPLOAD_PRIM) {
            int32_t has_mat = 0, vcount = 0, icount = 0, tex_slot = -1, norm_slot = -1, is_blend = 0;
            float mat[16];
            float pbr[6]; // r, g, b, a, roughness, metallic
            if (!read_exact(in_fd, &has_mat, 4)) break;
            if (has_mat) {
                if (!read_exact(in_fd, mat, 64)) break;
            }
            char pbuf[48];
            if (!read_exact(in_fd, &vcount, 4) || !read_exact(in_fd, &icount, 4)
                || !read_exact(in_fd, &tex_slot, 4) || !read_exact(in_fd, &norm_slot, 4)
                || !read_exact(in_fd, &is_blend, 4)
                || !read_exact(in_fd, pbuf, 48)) break;
            for (int ri = 0; ri < 6; ri++) pbr[ri] = *(const float*)(pbuf + ri * 8);

            size_t vsz = (size_t)vcount * 64;
            size_t isz = (size_t)icount * 8;
            char* verts = (char*)malloc(vsz);
            int64_t* indices = (int64_t*)malloc(isz);
            if (!verts || !indices || !read_exact(in_fd, verts, vsz) || !read_exact(in_fd, indices, isz)) {
                free(verts); free(indices); break;
            }

            if (g_prim_count < MAX_GL_PRIM) {
                GLuint list_id = glGenLists(1);
                glNewList(list_id, GL_COMPILE);
                glPushMatrix();
                if (has_mat) glMultMatrixf(mat);
                glBegin(GL_TRIANGLES);
                for (int i = 0; i + 2 < icount; i += 3) {
                    int64_t ia = indices[i], ib = indices[i + 1], ic = indices[i + 2];
                    if (ia < 0 || ib < 0 || ic < 0 || ia >= vcount || ib >= vcount || ic >= vcount) continue;
                    const char* va = verts + ia * 64;
                    const char* vb = verts + ib * 64;
                    const char* vc = verts + ic * 64;
                    glNormal3f(*(const float*)(va + 24), *(const float*)(va + 32), *(const float*)(va + 40));
                    glTexCoord2f(*(const float*)(va + 48), *(const float*)(va + 56));
                    glVertex3f(*(const float*)(va + 0), *(const float*)(va + 8), *(const float*)(va + 16));

                    glNormal3f(*(const float*)(vb + 24), *(const float*)(vb + 32), *(const float*)(vb + 40));
                    glTexCoord2f(*(const float*)(vb + 48), *(const float*)(vb + 56));
                    glVertex3f(*(const float*)(vb + 0), *(const float*)(vb + 8), *(const float*)(vb + 16));

                    glNormal3f(*(const float*)(vc + 24), *(const float*)(vc + 32), *(const float*)(vc + 40));
                    glTexCoord2f(*(const float*)(vc + 48), *(const float*)(vc + 56));
                    glVertex3f(*(const float*)(vc + 0), *(const float*)(vc + 8), *(const float*)(vc + 16));
                }
                glEnd();
                glPopMatrix();
                glEndList();

                GpuPrim* gp = &g_prims[g_prim_count];
                gp->list_id = list_id;
                gp->is_blend = is_blend;
                gp->tex_slot = tex_slot;
                gp->norm_slot = norm_slot;
                gp->rgba[0] = pbr[0]; gp->rgba[1] = pbr[1];
                gp->rgba[2] = pbr[2]; gp->rgba[3] = pbr[3];
                gp->roughness = pbr[4];
                gp->metallic = pbr[5];
                g_prim_count++;
            }
            free(verts);
            free(indices);
        } else if (cmd == CMD_RENDER_FRAME) {
            char cbuf[64], lbuf[40];
            float cam[8], light[5];
            if (!read_exact(in_fd, cbuf, 64) || !read_exact(in_fd, lbuf, 40)) break;
            for (int ci = 0; ci < 8; ci++) cam[ci] = *(const float*)(cbuf + ci * 8);
            for (int li = 0; li < 5; li++) light[li] = *(const float*)(lbuf + li * 8);
            render_frame(cam, light);
            int32_t done = 1;
            write_exact(out_fd, &done, 4);
        } else if (cmd == CMD_SAVE_PPM) {
            int32_t plen = 0;
            if (!read_exact(in_fd, &plen, 4)) break;
            char path[512] = "/tmp/glb_gpu_frame.ppm";
            if (plen > 0 && plen < 511) {
                read_exact(in_fd, path, (size_t)plen);
                path[plen] = '\0';
            }
            unsigned char* buf = (unsigned char*)malloc((size_t)g_w * (size_t)g_h * 3);
            int32_t ok = -1;
            if (buf && g_dpy && g_win) {
                glReadPixels(0, 0, g_w, g_h, GL_RGB, GL_UNSIGNED_BYTE, buf);
                FILE* f = fopen(path, "wb");
                if (f) {
                    fprintf(f, "P6\n%d %d\n255\n", g_w, g_h);
                    for (int y = g_h - 1; y >= 0; y--) {
                        fwrite(buf + (size_t)y * (size_t)g_w * 3, 1, (size_t)g_w * 3, f);
                    }
                    fclose(f);
                    ok = 0;
                }
            }
            free(buf);
            write_exact(out_fd, &ok, 4);
        } else if (cmd == CMD_POLL_KEY) {
            int32_t status = 0, key = 0;
            if (g_dpy && XPending(g_dpy) > 0) {
                XEvent ev;
                XNextEvent(g_dpy, &ev);
                if (ev.type == ClientMessage && (Atom)ev.xclient.data.l[0] == g_wm_delete) {
                    status = -1;
                } else if (ev.type == KeyPress) {
                    KeySym ks = XLookupKeysym(&ev.xkey, 0);
                    if (ks == XK_Escape) { status = -1; }
                    else if (ks == XK_Left)  { status = 1; key = 130; }
                    else if (ks == XK_Right) { status = 1; key = 131; }
                    else if (ks == XK_Up)    { status = 1; key = 128; }
                    else if (ks == XK_Down)  { status = 1; key = 129; }
                    else if (ks >= 32 && ks < 127) { status = 1; key = (int32_t)ks; }
                }
            }
            write_exact(out_fd, &status, 4);
            write_exact(out_fd, &key, 4);
        } else if (cmd == CMD_QUIT) {
            break;
        }
    }

    for (int i = 0; i < g_prim_count; i++) glDeleteLists(g_prims[i].list_id, 1);
    for (int i = 0; i < MAX_GL_TEX; i++) {
        if (g_tex_valid[i]) glDeleteTextures(1, &g_textures[i]);
    }
    if (g_dpy) {
        if (g_ctx) { glXMakeCurrent(g_dpy, None, NULL); glXDestroyContext(g_dpy, g_ctx); }
        if (g_win) XDestroyWindow(g_dpy, g_win);
        XCloseDisplay(g_dpy);
    }
    return 0;
}
