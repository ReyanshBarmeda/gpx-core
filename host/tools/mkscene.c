// Generates the synthetic benchmark scene stream through the real
// shim (no hand-built packets) into host/build/scene.bin.

#include "../libgpx/gl/gpu_gl.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int scene_w = 320;
static int scene_h = 200;

static GLuint tex_floor;
static GLuint tex_wall;
static GLuint tex_crate;

static int fail(const char *what, GLenum e)
{
  fprintf(stderr, "%s: gl error 0x%04x\n", what, (unsigned)e);
  return 1;
}

static int check_gl(const char *what)
{
  GLenum e = glGetError();
  if (e != GL_NO_ERROR) {
    return fail(what, e);
  }
  return 0;
}

static void tex_floor_pixels(unsigned char *p)
{
  int x;
  int y;
  for (y = 0; y < 64; y++) {
    for (x = 0; x < 64; x++) {
      unsigned v;
      int checker = ((x >> 4) ^ (y >> 4)) & 1;
      v = checker ? 120u : 88u;
      if ((x & 15) == 0 || (y & 15) == 0) {
        v = 62u;
      } else if (((x * 7 + y * 13) & 31) == 0) {
        v -= 12u;
      }
      p[(y * 64 + x) * 4 + 0] = (unsigned char)v;
      p[(y * 64 + x) * 4 + 1] = (unsigned char)v;
      p[(y * 64 + x) * 4 + 2] = (unsigned char)v;
      p[(y * 64 + x) * 4 + 3] = 255u;
    }
  }
}

static void tex_wall_pixels(unsigned char *p)
{
  int x;
  int y;
  for (y = 0; y < 64; y++) {
    for (x = 0; x < 64; x++) {
      int row = y >> 4;
      int offset = (row & 1) ? 16 : 0;
      int bx = (x + offset) & 31;
      int mortar = ((y & 15) < 2) || (bx < 2);
      unsigned char r;
      unsigned char g;
      unsigned char b;
      if (mortar) {
        r = 152u;
        g = 146u;
        b = 132u;
      } else {
        r = (unsigned char)(132u + (unsigned)((x * 3 + y * 5) & 15));
        g = (unsigned char)(58u + (unsigned)((x + y * 3) & 15));
        b = (unsigned char)(44u + (unsigned)((x * 2 + y) & 7));
      }
      p[(y * 64 + x) * 4 + 0] = r;
      p[(y * 64 + x) * 4 + 1] = g;
      p[(y * 64 + x) * 4 + 2] = b;
      p[(y * 64 + x) * 4 + 3] = 255u;
    }
  }
}

static void tex_crate_pixels(unsigned char *p)
{
  int x;
  int y;
  for (y = 0; y < 64; y++) {
    for (x = 0; x < 64; x++) {
      int border = (x < 5) || (x >= 59) || (y < 5) || (y >= 59);
      int d0 = x - y;
      int d1 = x + y - 63;
      int brace = (d0 > -4 && d0 < 4) || (d1 > -4 && d1 < 4);
      unsigned char r;
      unsigned char g;
      unsigned char b;
      if (border) {
        r = 46u;
        g = 54u;
        b = 36u;
      } else if (brace) {
        r = 96u;
        g = 108u;
        b = 62u;
      } else {
        r = (unsigned char)(62u + (unsigned)((x * 5 + y * 3) & 15));
        g = (unsigned char)(80u + (unsigned)((x * 2 + y * 5) & 15));
        b = (unsigned char)(44u + (unsigned)((x + y) & 7));
      }
      p[(y * 64 + x) * 4 + 0] = r;
      p[(y * 64 + x) * 4 + 1] = g;
      p[(y * 64 + x) * 4 + 2] = b;
      p[(y * 64 + x) * 4 + 3] = 255u;
    }
  }
}

static GLuint make_texture(void (*fill)(unsigned char *), GLint wrap)
{
  static unsigned char p[64 * 64 * 4];
  GLuint name = 0;
  fill(p);
  glGenTextures(1, &name);
  glBindTexture(GL_TEXTURE_2D, name);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 64, 64, 0, GL_RGBA, GL_UNSIGNED_BYTE, p);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap);
  return name;
}

static void rect_uv(float ax, float ay, float az,
                    float ux, float uy, float uz,
                    float vx, float vy, float vz,
                    float s0, float t0, float s1, float t1)
{
  glBegin(GL_QUADS);
  glTexCoord2f(s0, t0);
  glVertex3f(ax, ay, az);
  glTexCoord2f(s1, t0);
  glVertex3f(ax + ux, ay + uy, az + uz);
  glTexCoord2f(s1, t1);
  glVertex3f(ax + ux + vx, ay + uy + vy, az + uz + vz);
  glTexCoord2f(s0, t1);
  glVertex3f(ax + vx, ay + vy, az + vz);
  glEnd();
}

static void rect_solid(float x0, float y0, float x1, float y1,
                       float r, float g, float b, float a)
{
  glColor4f(r, g, b, a);
  glBegin(GL_QUADS);
  glVertex3f(x0, y0, 0.0f);
  glVertex3f(x1, y0, 0.0f);
  glVertex3f(x1, y1, 0.0f);
  glVertex3f(x0, y1, 0.0f);
  glEnd();
}

static void box_face(float ax, float ay, float az,
                     float ux, float uy, float uz,
                     float vx, float vy, float vz)
{
  glBegin(GL_QUADS);
  glVertex3f(ax, ay, az);
  glVertex3f(ax + ux, ay + uy, az + uz);
  glVertex3f(ax + ux + vx, ay + uy + vy, az + uz + vz);
  glVertex3f(ax + vx, ay + vy, az + vz);
  glEnd();
}

static void solid_box(float cx, float cy, float cz,
                      float sx, float sy, float sz,
                      float r, float g, float b)
{
  float hx = sx * 0.5f;
  float hy = sy * 0.5f;
  float hz = sz * 0.5f;
  glColor4f(r, g, b, 1.0f);
  box_face(cx - hx, cy - hy, cz + hz, sx, 0.0f, 0.0f, 0.0f, sy, 0.0f);
  box_face(cx - hx, cy - hy, cz - hz, sx, 0.0f, 0.0f, 0.0f, sy, 0.0f);
  box_face(cx - hx, cy + hy, cz - hz, sx, 0.0f, 0.0f, 0.0f, 0.0f, sz);
  box_face(cx - hx, cy - hy, cz + hz, 0.0f, 0.0f, -sz, 0.0f, sy, 0.0f);
  box_face(cx + hx, cy - hy, cz - hz, 0.0f, 0.0f, sz, 0.0f, sy, 0.0f);
}

static void crate(float cx, float cy, float cz, float s)
{
  float h = s * 0.5f;
  rect_uv(cx - h, cy - h, cz + h, s, 0.0f, 0.0f, 0.0f, s, 0.0f, 0.0f, 0.0f, 1.0f, 1.0f);
  rect_uv(cx - h, cy + h, cz + h, s, 0.0f, 0.0f, 0.0f, 0.0f, -s, 0.0f, 0.0f, 1.0f, 1.0f);
  rect_uv(cx + h, cy - h, cz + h, 0.0f, 0.0f, -s, 0.0f, s, 0.0f, 0.0f, 0.0f, 1.0f, 1.0f);
}

static void world(void)
{
  glEnable(GL_TEXTURE_2D);
  glBindTexture(GL_TEXTURE_2D, tex_floor);
  rect_uv(-14.0f, -1.6f, -1.5f, 28.0f, 0.0f, 0.0f, 0.0f, 0.0f, -31.0f,
          0.0f, 0.0f, 8.0f, 16.0f);
  glBindTexture(GL_TEXTURE_2D, tex_wall);
  rect_uv(-14.0f, -1.6f, -26.0f, 28.0f, 0.0f, 0.0f, 0.0f, 10.6f, 0.0f,
          0.0f, 0.0f, 7.0f, 3.2f);
  rect_uv(-9.0f, -1.6f, -2.0f, 0.0f, 0.0f, -24.0f, 0.0f, 10.6f, 0.0f,
          0.0f, 0.0f, 7.0f, 3.2f);
  rect_uv(9.0f, -1.6f, -2.0f, 0.0f, 0.0f, -24.0f, 0.0f, 10.6f, 0.0f,
          0.0f, 0.0f, 7.0f, 3.2f);
  glBindTexture(GL_TEXTURE_2D, tex_crate);
  crate(3.2f, -0.6f, -8.5f, 2.0f);
  crate(3.8f, -1.0f, -13.0f, 1.2f);
  glDisable(GL_TEXTURE_2D);
  solid_box(-2.62f, -1.15f, -10.5f, 0.28f, 0.9f, 0.35f, 0.15f, 0.16f, 0.22f);
  solid_box(-2.18f, -1.15f, -10.5f, 0.28f, 0.9f, 0.35f, 0.15f, 0.16f, 0.22f);
  solid_box(-2.40f, -0.25f, -10.5f, 0.85f, 0.95f, 0.45f, 0.22f, 0.34f, 0.55f);
  solid_box(-2.95f, -0.20f, -10.5f, 0.22f, 0.80f, 0.35f, 0.22f, 0.34f, 0.55f);
  solid_box(-1.85f, -0.20f, -10.5f, 0.22f, 0.80f, 0.35f, 0.22f, 0.34f, 0.55f);
  solid_box(-2.40f, 0.38f, -10.5f, 0.40f, 0.40f, 0.40f, 0.70f, 0.56f, 0.42f);
  solid_box(-1.98f, -0.48f, -10.15f, 0.60f, 0.12f, 0.12f, 0.09f, 0.09f, 0.10f);
}

static void hud(void);
static void combine_texgen_demo(void)
{
  /* Unit 0: GL_COMBINE, GL_MODULATE, source0=TEXTURE, source1=PRIMARY_COLOR,
   * scale 2.0. Draws a bright textured quad in the lower-left. */
  glActiveTexture(GL_TEXTURE0);
  glEnable(GL_TEXTURE_2D);
  glBindTexture(GL_TEXTURE_2D, tex_floor);
  glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_COMBINE);
  glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_MODULATE);
  glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_ALPHA, GL_REPLACE);
  {
    GLint srcs[3] = {GL_TEXTURE, GL_PRIMARY_COLOR, GL_CONSTANT};
    glTexEnviv(GL_TEXTURE_ENV, GL_SOURCE0_RGB, srcs);
  }
  {
    GLint srcs[3] = {GL_TEXTURE, GL_PRIMARY_COLOR, GL_CONSTANT};
    glTexEnviv(GL_TEXTURE_ENV, GL_SOURCE0_ALPHA, srcs);
  }
  glTexEnvf(GL_TEXTURE_ENV, GL_RGB_SCALE, 2.0f);
  glColor4f(0.8f, 0.4f, 0.2f, 1.0f);
  rect_uv(-0.85f, -0.85f, 0.0f, 0.4f, 0.0f, 0.0f, 0.0f, 0.4f, 0.0f,
          0.0f, 0.0f, 1.0f, 1.0f);

  /* Unit 1: sphere texgen with REPLACE. Draws in lower-right. */
  glActiveTexture(GL_TEXTURE1);
  glEnable(GL_TEXTURE_2D);
  glBindTexture(GL_TEXTURE_2D, tex_wall);
  glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
  glEnable(GL_TEXTURE_GEN_S);
  glEnable(GL_TEXTURE_GEN_T);
  glTexGeni(GL_TEXTURE_GEN_S, GL_TEXTURE_GEN_MODE, GL_SPHERE_MAP);
  glTexGeni(GL_TEXTURE_GEN_T, GL_TEXTURE_GEN_MODE, GL_SPHERE_MAP);
  rect_uv(0.45f, -0.85f, 0.0f, 0.4f, 0.0f, 0.0f, 0.0f, 0.4f, 0.0f,
          0.0f, 0.0f, 1.0f, 1.0f);
  glDisable(GL_TEXTURE_GEN_S);
  glDisable(GL_TEXTURE_GEN_T);
  glActiveTexture(GL_TEXTURE0);
  glDisable(GL_TEXTURE_2D);
}

static void hud(void) {
  glDisable(GL_DEPTH_TEST);
  glDisable(GL_FOG);
  glDisable(GL_TEXTURE_2D);
  glDisable(GL_BLEND);
  rect_solid(-0.94f, -0.93f, -0.42f, -0.81f, 0.04f, 0.04f, 0.04f, 1.0f);
  rect_solid(-0.92f, -0.91f, -0.62f, -0.83f, 0.18f, 0.85f, 0.25f, 1.0f);
  rect_solid(0.42f, -0.93f, 0.94f, -0.81f, 0.04f, 0.04f, 0.04f, 1.0f);
  rect_solid(0.44f, -0.91f, 0.72f, -0.83f, 0.25f, 0.55f, 0.95f, 1.0f);
  glColor4f(1.0f, 1.0f, 1.0f, 1.0f);
  rect_solid(-0.008f, -0.012f, 0.008f, 0.012f, 1.0f, 1.0f, 1.0f, 1.0f);
  rect_solid(-0.062f, -0.012f, -0.018f, 0.012f, 1.0f, 1.0f, 1.0f, 1.0f);
  rect_solid(0.018f, -0.012f, 0.062f, 0.012f, 1.0f, 1.0f, 1.0f, 1.0f);
  rect_solid(-0.012f, 0.018f, 0.012f, 0.062f, 1.0f, 1.0f, 1.0f, 1.0f);
  rect_solid(-0.012f, -0.062f, 0.012f, -0.018f, 1.0f, 1.0f, 1.0f, 1.0f);
}

int main(int argc, char **argv)
{
  static const float proj[16] = {
    0.89259255f, 0.0f, 0.0f, 0.0f,
    0.0f, 1.42814803f, 0.0f, 0.0f,
    0.0f, 0.0f, -1.01574803f, -1.0f,
    0.0f, 0.0f, -1.00787402f, 0.0f,
  };
  static const float fog_color[4] = {0.52f, 0.62f, 0.72f, 1.0f};
  const char *path = (argc > 1) ? argv[1] : "scene.bin";
  unsigned words;
  unsigned packets;

  if (argc > 2) {
    scene_w = atoi(argv[2]);
  }
  if (argc > 3) {
    scene_h = atoi(argv[3]);
  }
  if (scene_w <= 0 || scene_h <= 0 || scene_w > 1024 || scene_h > 1024) {
    fprintf(stderr, "bad scene size %dx%d\n", scene_w, scene_h);
    return 1;
  }

  gpx_gl_init();
  if (gpu_cmd_open_file(path) != 0) {
    fprintf(stderr, "cannot open %s\n", path);
    return 1;
  }

  glViewport(0, 0, scene_w, scene_h);
  glScissor(0, 0, scene_w, scene_h);
  glDisable(GL_SCISSOR_TEST);
  glDisable(GL_CULL_FACE);
  glEnable(GL_DEPTH_TEST);
  glDepthFunc(GL_LESS);
  glDepthMask(GL_TRUE);
  glDisable(GL_BLEND);
  glDisable(GL_ALPHA_TEST);
  glEnable(GL_FOG);
  glFogi(GL_FOG_MODE, GL_LINEAR);
  glFogf(GL_FOG_START, 12.0f);
  glFogf(GL_FOG_END, 42.0f);
  glFogfv(GL_FOG_COLOR, fog_color);
  glClearColor(0.52f, 0.62f, 0.72f, 1.0f);
  glClearDepth(1.0);
  glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

  glMatrixMode(GL_PROJECTION);
  glLoadMatrixf(proj);
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();

  tex_floor = make_texture(tex_floor_pixels, GL_REPEAT);
  tex_wall = make_texture(tex_wall_pixels, GL_REPEAT);
  tex_crate = make_texture(tex_crate_pixels, GL_CLAMP_TO_EDGE);
  if (check_gl("textures") != 0) {
    return 1;
  }

  world();
  if (check_gl("world") != 0) {
    return 1;
  }

  glMatrixMode(GL_PROJECTION);
  glLoadIdentity();
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();
  hud();
  if (check_gl("hud") != 0) {
    return 1;
  }

  combine_texgen_demo();
  if (check_gl("combine_texgen_demo") != 0) {
    return 1;
  }

  gpx_present();
  words = gpu_cmd_words();
  packets = gpu_cmd_packets();
  gpu_cmd_close();
  printf("%s: %u words, %u packets\n", path, words, packets);
  return 0;
}
