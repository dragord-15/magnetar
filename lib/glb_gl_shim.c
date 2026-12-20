#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <GL/gl.h>
#include <GL/glx.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static Display* g_dpy = NULL;
static Window g_win = 0;
static GLXContext g_ctx = NULL;
static Atom g_wm_delete = 0;
static int g_w = 1280;
static int g_h = 720;

#define MAX_GL_TEX 512
static GLuint g_textures[MAX_GL_TEX];
static int g_tex_valid[MAX_GL_TEX];

int glb_gl_init(int width, int height, const char* title) {
    if (width <= 0) width = 1280;
    if (height <= 0) height = 720;
    g_w = width;
    g_h = height;

    g_dpy = XOpenDisplay(NULL);
    if (!g_dpy) {
        fprintf(stderr, "XOpenDisplay failed\n");
        return -1;
    }

    int screen = DefaultScreen(g_dpy);
    int attr_msaa[] = {
        GLX_RGBA,
        GLX_DOUBLEBUFFER,
        GLX_DEPTH_SIZE, 24,
        GLX_SAMPLE_BUFFERS, 1,
        GLX_SAMPLES, 4,
        None
    };
    int attr_basic[] = {
        GLX_RGBA,
        GLX_DOUBLEBUFFER,
        GLX_DEPTH_SIZE, 24,
        None
    };

    XVisualInfo* vi = glXChooseVisual(g_dpy, screen, attr_msaa);
    if (!vi) vi = glXChooseVisual(g_dpy, screen, attr_basic);
    if (!vi) {
        fprintf(stderr, "glXChooseVisual failed\n");
        XCloseDisplay(g_dpy);
        g_dpy = NULL;
        return -1;
    }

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
    XStoreName(g_dpy, g_win, title ? title : "Magnetar GLB GPU Viewer");
    g_wm_delete = XInternAtom(g_dpy, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(g_dpy, g_win, &g_wm_delete, 1);
    XMapWindow(g_dpy, g_win);

    g_ctx = glXCreateContext(g_dpy, vi, NULL, GL_TRUE);
    XFree(vi);
    if (!g_ctx) {
        fprintf(stderr, "glXCreateContext failed\n");
        XDestroyWindow(g_dpy, g_win);
        XCloseDisplay(g_dpy);
        g_dpy = NULL;
        g_win = 0;
        return -1;
    }
    glXMakeCurrent(g_dpy, g_win, g_ctx);

    glViewport(0, 0, width, height);
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LEQUAL);
    glEnable(GL_NORMALIZE);
    glEnable(GL_LIGHTING);
    glEnable(GL_LIGHT0);
    glLightModeli(GL_LIGHT_MODEL_TWO_SIDE, GL_TRUE);
    glEnable(GL_COLOR_MATERIAL);
    glColorMaterial(GL_FRONT_AND_BACK, GL_AMBIENT_AND_DIFFUSE);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glShadeModel(GL_SMOOTH);

    memset(g_tex_valid, 0, sizeof(g_tex_valid));
    return 0;
}

void glb_gl_begin_frame(const float* cam_params, const float* light_params) {
    if (!g_dpy || !g_win) return;
    XWindowAttributes wa;
    if (XGetWindowAttributes(g_dpy, g_win, &wa)) {
        if (wa.width > 0 && wa.height > 0) {
            g_w = wa.width;
            g_h = wa.height;
        }
    }

    glViewport(0, 0, g_w, g_h);
    glClearColor(0.06f, 0.10f, 0.17f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

    float cx = *(const float*)((const char*)cam_params + 0);
    float cy = *(const float*)((const char*)cam_params + 8);
    float cz = *(const float*)((const char*)cam_params + 16);
    float scale = *(const float*)((const char*)cam_params + 24);
    float dist = *(const float*)((const char*)cam_params + 32);
    float yaw_rad = *(const float*)((const char*)cam_params + 40);
    float pitch_rad = *(const float*)((const char*)cam_params + 48);
    float fov_deg = *(const float*)((const char*)cam_params + 56);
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

    float lx = *(const float*)((const char*)light_params + 0);
    float ly = *(const float*)((const char*)light_params + 8);
    float lz = *(const float*)((const char*)light_params + 16);
    float lint = *(const float*)((const char*)light_params + 24);
    float amb = *(const float*)((const char*)light_params + 32);

    glTranslatef(0.0f, 0.0f, -dist);
    glRotatef(-pitch_rad * 180.0f / 3.14159265f, 1.0f, 0.0f, 0.0f);
    glRotatef(-yaw_rad * 180.0f / 3.14159265f, 0.0f, 1.0f, 0.0f);

    GLfloat lpos[4] = { lx, ly, lz, 0.0f };
    GLfloat ldiff[4] = { lint * 1.05f, lint * 1.00f, lint * 0.92f, 1.0f };
    GLfloat lamb[4] = { amb * 0.92f, amb * 0.97f, amb * 1.08f, 1.0f };
    GLfloat global_amb[4] = { 0.25f, 0.27f, 0.30f, 1.0f };
    glLightfv(GL_LIGHT0, GL_POSITION, lpos);
    glLightfv(GL_LIGHT0, GL_DIFFUSE, ldiff);
    glLightfv(GL_LIGHT0, GL_AMBIENT, lamb);
    glLightModelfv(GL_LIGHT_MODEL_AMBIENT, global_amb);

    glScalef(scale, scale, scale);
    glTranslatef(-cx, -cy, -cz);
}

int glb_gl_upload_texture(int slot, int w, int h, const unsigned char* rgba) {
    if (slot < 0 || slot >= MAX_GL_TEX || !rgba || w <= 0 || h <= 0) return 0;
    if (!g_tex_valid[slot]) {
        glGenTextures(1, &g_textures[slot]);
        g_tex_valid[slot] = 1;
    }
    glBindTexture(GL_TEXTURE_2D, g_textures[slot]);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_GENERATE_MIPMAP, GL_TRUE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    glBindTexture(GL_TEXTURE_2D, 0);
    return (int)g_textures[slot];
}

void glb_gl_draw_primitive(const float* world_mat16,
                           const char* vertices, int vertex_count,
                           const int64_t* indices, int index_count,
                           const float* mat_info) {
    if (!vertices || !indices || index_count < 3) return;

    float r = *(const float*)((const char*)mat_info + 0);
    float g = *(const float*)((const char*)mat_info + 8);
    float b = *(const float*)((const char*)mat_info + 16);
    float a = *(const float*)((const char*)mat_info + 24);
    int tex_id = (int)(*(const float*)((const char*)mat_info + 32));
    int is_blend = (int)(*(const float*)((const char*)mat_info + 40));

    glPushMatrix();
    if (world_mat16) {
        float m[16];
        const char* mp = (const char*)world_mat16;
        for (int mi = 0; mi < 16; mi++) {
            m[mi] = *(const float*)(mp + mi * 8);
        }
        glMultMatrixf(m);
    }

    if (tex_id > 0) {
        glEnable(GL_TEXTURE_2D);
        glBindTexture(GL_TEXTURE_2D, (GLuint)tex_id);
    } else {
        glDisable(GL_TEXTURE_2D);
    }

    if (is_blend) {
        glDepthMask(GL_FALSE);
    } else {
        glEnable(GL_ALPHA_TEST);
        glAlphaFunc(GL_GREATER, 0.45f);
    }

    glColor4f(r, g, b, a);
    glBegin(GL_TRIANGLES);
    for (int i = 0; i + 2 < index_count; i += 3) {
        int64_t ia = indices[i];
        int64_t ib = indices[i + 1];
        int64_t ic = indices[i + 2];
        if (ia < 0 || ib < 0 || ic < 0 || ia >= vertex_count || ib >= vertex_count || ic >= vertex_count) {
            continue;
        }
        const char* va = vertices + ia * 64;
        const char* vb = vertices + ib * 64;
        const char* vc = vertices + ic * 64;

        float ax = *(const float*)(va + 0);  float ay = *(const float*)(va + 8);  float az = *(const float*)(va + 16);
        float anx = *(const float*)(va + 24); float any = *(const float*)(va + 32); float anz = *(const float*)(va + 40);
        float au = *(const float*)(va + 48); float av = *(const float*)(va + 56);

        float bx = *(const float*)(vb + 0);  float by = *(const float*)(vb + 8);  float bz = *(const float*)(vb + 16);
        float bnx = *(const float*)(vb + 24); float bny = *(const float*)(vb + 32); float bnz = *(const float*)(vb + 40);
        float bu = *(const float*)(vb + 48); float bv = *(const float*)(vb + 56);

        float cx = *(const float*)(vc + 0);  float cy = *(const float*)(vc + 8);  float cz = *(const float*)(vc + 16);
        float cnx = *(const float*)(vc + 24); float cny = *(const float*)(vc + 32); float cnz = *(const float*)(vc + 40);
        float cu = *(const float*)(vc + 48); float cv = *(const float*)(vc + 56);

        glNormal3f(anx, any, anz); glTexCoord2f(au, av); glVertex3f(ax, ay, az);
        glNormal3f(bnx, bny, bnz); glTexCoord2f(bu, bv); glVertex3f(bx, by, bz);
        glNormal3f(cnx, cny, cnz); glTexCoord2f(cu, cv); glVertex3f(cx, cy, cz);
    }
    glEnd();

    if (is_blend) {
        glDepthMask(GL_TRUE);
    } else {
        glDisable(GL_ALPHA_TEST);
    }
    if (tex_id > 0) {
        glBindTexture(GL_TEXTURE_2D, 0);
        glDisable(GL_TEXTURE_2D);
    }
    glPopMatrix();
}

void glb_gl_end_frame(void) {
    if (g_dpy && g_win) glXSwapBuffers(g_dpy, g_win);
}

int glb_gl_poll_key(int* out_key) {
    if (!g_dpy) return 0;
    while (XPending(g_dpy) > 0) {
        XEvent ev;
        XNextEvent(g_dpy, &ev);
        if (ev.type == ClientMessage && (Atom)ev.xclient.data.l[0] == g_wm_delete) {
            return -1;
        }
        if (ev.type == KeyPress) {
            KeySym ks = XLookupKeysym(&ev.xkey, 0);
            if (ks == XK_Escape) return -1;
            if (ks == XK_Left)  { *out_key = 130; return 1; }
            if (ks == XK_Right) { *out_key = 131; return 1; }
            if (ks == XK_Up)    { *out_key = 128; return 1; }
            if (ks == XK_Down)  { *out_key = 129; return 1; }
            if (ks >= 32 && ks < 127) { *out_key = (int)ks; return 1; }
        }
    }
    return 0;
}

int glb_gl_save_ppm(const char* path) {
    if (!g_dpy || !g_win || !path) return -1;
    unsigned char* buf = (unsigned char*)malloc((size_t)g_w * (size_t)g_h * 3);
    if (!buf) return -1;
    glReadPixels(0, 0, g_w, g_h, GL_RGB, GL_UNSIGNED_BYTE, buf);
    FILE* f = fopen(path, "wb");
    if (!f) { free(buf); return -1; }
    fprintf(f, "P6\n%d %d\n255\n", g_w, g_h);
    for (int y = g_h - 1; y >= 0; y--) {
        fwrite(buf + (size_t)y * (size_t)g_w * 3, 1, (size_t)g_w * 3, f);
    }
    fclose(f);
    free(buf);
    return 0;
}

void glb_gl_shutdown(void) {
    if (g_dpy) {
        for (int i = 0; i < MAX_GL_TEX; i++) {
            if (g_tex_valid[i]) {
                glDeleteTextures(1, &g_textures[i]);
                g_tex_valid[i] = 0;
            }
        }
        if (g_ctx) {
            glXMakeCurrent(g_dpy, None, NULL);
            glXDestroyContext(g_dpy, g_ctx);
            g_ctx = NULL;
        }
        if (g_win) {
            XDestroyWindow(g_dpy, g_win);
            g_win = 0;
        }
        XCloseDisplay(g_dpy);
        g_dpy = NULL;
    }
}
