// Host-side unit tests for the shim: packet framing, state emission,
// matrix math, textures, arrays, stencil, clear, and present/fence.

#include "../libgpx/gl/gpu_gl.h"

#ifdef __linux__
#include "../libgpx/gl/gpu_glx.h"
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  unsigned op;
  unsigned words;
  const uint32_t *body;
} packet;

static int failures;

#define CHECK(cond) do { \
  if (!(cond)) { \
    printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond); \
    failures++; \
  } \
} while (0)

static unsigned walk(packet *out, unsigned cap)
{
  unsigned len = 0;
  const unsigned char *data = gpu_cmd_data(&len);
  unsigned off = 0;
  unsigned n = 0;
  while (off + 4u <= len && n < cap) {
    uint32_t header;
    memcpy(&header, data + off, 4);
    off += 4;
    out[n].op = header & 0xFFu;
    out[n].words = (header >> 8) & 0xFFu;
    if (off + out[n].words * 4u > len) {
      break;
    }
    out[n].body = (const uint32_t *)(data + off);
    off += out[n].words * 4u;
    n++;
  }
  return n;
}

static int find(const packet *p, unsigned n, unsigned op)
{
  unsigned i;
  for (i = 0; i < n; i++) {
    if (p[i].op == op) {
      return (int)i;
    }
  }
  return -1;
}

static int find_last(const packet *p, unsigned n, unsigned op)
{
  unsigned i;
  for (i = n; i > 0; i--) {
    if (p[i - 1u].op == op) {
      return (int)(i - 1u);
    }
  }
  return -1;
}

static int state_value(const packet *p, unsigned n, unsigned field, uint32_t *out)
{
  unsigned i;
  for (i = 0; i < n; i++) {
    unsigned off = 0;
    if (p[i].op != GPU_PKT_STATE) {
      continue;
    }
    while (off + 2u <= p[i].words) {
      unsigned f = p[i].body[off];
      unsigned count = p[i].body[off + 1u];
      if (off + 2u + count > p[i].words) {
        break;
      }
      if (f == field && count >= 1u) {
        *out = p[i].body[off + 2u];
        return 1;
      }
      off += 2u + count;
    }
  }
  return 0;
}

static unsigned state_words(const packet *p, unsigned n, unsigned field,
                            uint32_t *out, unsigned cap)
{
  unsigned i;
  unsigned found = 0;
  for (i = 0; i < n; i++) {
    unsigned off = 0;
    if (p[i].op != GPU_PKT_STATE) {
      continue;
    }
    while (off + 2u <= p[i].words) {
      unsigned f = p[i].body[off];
      unsigned count = p[i].body[off + 1u];
      unsigned k;
      if (off + 2u + count > p[i].words) {
        break;
      }
      if (f == field && count >= 1u) {
        for (k = 0; k < count && k < cap; k++) {
          out[k] = p[i].body[off + 2u + k];
        }
        found = count;
      }
      off += 2u + count;
    }
  }
  return found;
}

static float as_float(uint32_t bits)
{
  float f;
  memcpy(&f, &bits, 4);
  return f;
}

static void reset_all(void)
{
  gpx_gl_init();
  gpu_cmd_use_memory();
}

static void test_strings(void)
{
  reset_all();
  CHECK(strcmp((const char *)glGetString(GL_VERSION), "1.5.0") == 0);
  CHECK(strstr((const char *)glGetString(GL_EXTENSIONS), "GL_ARB_multitexture") != NULL);
  CHECK(glGetError() == GL_NO_ERROR);
  glEnable(0xFFFF);
  CHECK(glGetError() == GL_INVALID_ENUM);
}

static void test_matrix_math(void)
{
  float a[16];
  float b[16];
  float out[16];
  reset_all();
  gpu_mat_identity(a);
  a[12] = 2.0f;
  gpu_mat_identity(b);
  b[13] = 3.0f;
  gpu_mat_mul(out, a, b);
  CHECK(out[12] == 2.0f);
  CHECK(out[13] == 3.0f);
  CHECK(out[0] == 1.0f);
}

static void test_stack(void)
{
  reset_all();
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();
  glPushMatrix();
  glTranslatef(5.0f, 0.0f, 0.0f);
  CHECK(g_gpu_state.mv[12] == 5.0f);
  glPopMatrix();
  CHECK(g_gpu_state.mv[12] == 0.0f);
  CHECK(g_gpu_state.mv[0] == 1.0f);
}

static void test_quad(void)
{
  packet p[64];
  unsigned n;
  int draw;
  reset_all();
  glMatrixMode(GL_PROJECTION);
  glLoadIdentity();
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();
  glBegin(GL_QUADS);
  glColor3f(1.0f, 0.0f, 0.0f);
  glVertex3f(0.0f, 0.0f, 0.0f);
  glVertex3f(1.0f, 0.0f, 0.0f);
  glVertex3f(1.0f, 1.0f, 0.0f);
  glVertex3f(0.0f, 1.0f, 0.0f);
  glEnd();
  n = walk(p, 64);
  draw = find(p, n, GPU_PKT_DRAW);
  CHECK(draw >= 0);
  if (draw >= 0) {
    CHECK(p[draw].words == GPU_PKT_DRAW_WORDS);
    CHECK(p[draw].body[1] == 6u);
    CHECK(p[draw].body[2] == GL_TRIANGLES);
  }
  CHECK(find(p, n, GPU_PKT_VTEX) >= 0);
  CHECK(find(p, n, GPU_PKT_MATRIX) >= 0);
  {
    uint32_t bind = 0xFFFFFFFFu;
    CHECK(state_value(p, n, GPU_ST_TEXBIND_0, &bind));
    CHECK(bind == 0u);
  }
}

static void test_matrix_packet(void)
{
  packet p[64];
  unsigned n;
  int m;
  reset_all();
  glMatrixMode(GL_PROJECTION);
  glLoadIdentity();
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();
  glTranslatef(1.0f, 2.0f, 3.0f);
  glBegin(GL_TRIANGLES);
  glVertex3f(0.0f, 0.0f, 0.0f);
  glVertex3f(1.0f, 0.0f, 0.0f);
  glVertex3f(0.0f, 1.0f, 0.0f);
  glEnd();
  n = walk(p, 64);
  m = find(p, n, GPU_PKT_MATRIX);
  CHECK(m >= 0);
  if (m >= 0) {
    CHECK(p[m].words == GPU_PKT_MATRIX_WORDS);
    CHECK(p[m].body[0] == GPU_MAT_MVP);
    CHECK(as_float(p[m].body[1 + 12]) == 1.0f);
    CHECK(as_float(p[m].body[1 + 13]) == 2.0f);
    CHECK(as_float(p[m].body[1 + 14]) == 3.0f);
  }
}

static void test_fog_state(void)
{
  packet p[64];
  unsigned n;
  uint32_t v[4];
  static const GLfloat fc[4] = {0.25f, 0.5f, 0.75f, 1.0f};
  reset_all();
  glEnable(GL_FOG);
  glFogi(GL_FOG_MODE, GL_EXP);
  glFogf(GL_FOG_MODE, (GLfloat)GL_LINEAR);
  glFogf(GL_FOG_START, 2.0f);
  glFogf(GL_FOG_END, 8.0f);
  glFogfv(GL_FOG_COLOR, fc);
  glFogf(GL_FOG_DENSITY, 0.25f);
  n = walk(p, 64);
  CHECK(state_words(p, n, GPU_ST_FOG, v, 1) == 1u);
  CHECK(v[0] == 1u);
  CHECK(state_words(p, n, GPU_ST_FOG_MODE, v, 1) == 1u);
  CHECK(v[0] == GL_LINEAR);
  CHECK(state_words(p, n, GPU_ST_FOG_RANGE, v, 4) == 2u);
  CHECK(as_float(v[0]) == 2.0f);
  CHECK(as_float(v[1]) == 8.0f);
  CHECK(state_words(p, n, GPU_ST_FOG_COLOR, v, 4) == 4u);
  CHECK(as_float(v[0]) == 0.25f);
  CHECK(as_float(v[1]) == 0.5f);
  CHECK(as_float(v[2]) == 0.75f);
  CHECK(as_float(v[3]) == 1.0f);
  CHECK(state_words(p, n, GPU_ST_FOG_DENSITY, v, 1) == 1u);
  CHECK(as_float(v[0]) == 0.25f);
  CHECK(g_gpu_state.fog_mode == GL_LINEAR);
  CHECK(g_gpu_state.fog_start == 2.0f);
  CHECK(g_gpu_state.fog_end == 8.0f);
  glFogi(GL_FOG_MODE, GL_EXP);
  CHECK(g_gpu_state.fog_mode == GL_EXP);
}

static void test_state_order(void)
{
  packet p[64];
  unsigned n;
  int st;
  int draw;
  reset_all();
  glEnable(GL_BLEND);
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
  glDepthFunc(GL_LESS);
  glBegin(GL_TRIANGLES);
  glVertex3f(0.0f, 0.0f, 0.0f);
  glVertex3f(1.0f, 0.0f, 0.0f);
  glVertex3f(0.0f, 1.0f, 0.0f);
  glEnd();
  n = walk(p, 64);
  st = find(p, n, GPU_PKT_STATE);
  draw = find(p, n, GPU_PKT_DRAW);
  CHECK(st >= 0);
  CHECK(draw >= 0);
  if (st >= 0 && draw >= 0) {
    CHECK(st < draw);
    CHECK(g_gpu_state.blend == GL_TRUE);
    CHECK(g_gpu_state.blend_src == GL_SRC_ALPHA);
    CHECK(g_gpu_state.depth_func == GL_LESS);
  }
}

static void test_state_coalesce(void)
{
  packet p[64];
  unsigned n;
  int st;
  reset_all();
  glEnable(GL_BLEND);
  glDepthFunc(GL_LESS);
  gpu_cmd_state_flush();
  n = walk(p, 64);
  st = find(p, n, GPU_PKT_STATE);
  CHECK(st >= 0);
  if (st >= 0) {
    CHECK(p[st].body[0] == GPU_ST_BLEND);
    CHECK(p[st].body[1] == 1u);
    CHECK(p[st].words == 6u);
  }
  CHECK(gpu_cmd_packets() == 1u);
}

static void test_lines(void)
{
  packet p[64];
  unsigned n;
  int draw;
  reset_all();
  glBegin(GL_LINES);
  glVertex3f(0.0f, 0.0f, 0.0f);
  glVertex3f(1.0f, 1.0f, 0.0f);
  glEnd();
  n = walk(p, 64);
  draw = find(p, n, GPU_PKT_DRAW);
  CHECK(draw >= 0);
  if (draw >= 0) {
    CHECK(p[draw].body[1] == 2u);
    CHECK(p[draw].body[2] == GL_LINES);
  }
}

static void test_determinism(void)
{
  unsigned len_a = 0;
  unsigned len_b = 0;
  unsigned char *a;
  const unsigned char *b;
  packet p[32];
  unsigned i;
  reset_all();
  glClearColor(0.1f, 0.2f, 0.3f, 1.0f);
  glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
  glEnable(GL_DEPTH_TEST);
  glBegin(GL_TRIANGLES);
  for (i = 0; i < 3u; i++) {
    glVertex3f((float)i, 0.0f, 0.5f);
  }
  glEnd();
  gpx_present();
  a = (unsigned char *)malloc(1u << 16);
  {
    const unsigned char *first = gpu_cmd_data(&len_a);
    memcpy(a, first, len_a);
  }
  (void)walk(p, 32);
  reset_all();
  glClearColor(0.1f, 0.2f, 0.3f, 1.0f);
  glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
  glEnable(GL_DEPTH_TEST);
  glBegin(GL_TRIANGLES);
  for (i = 0; i < 3u; i++) {
    glVertex3f((float)i, 0.0f, 0.5f);
  }
  glEnd();
  gpx_present();
  b = gpu_cmd_data(&len_b);
  CHECK(len_a == len_b);
  CHECK(len_a > 0u);
  CHECK(memcmp(a, b, len_a) == 0);
  free(a);
}

static void test_present(void)
{
  packet p[16];
  unsigned n;
  reset_all();
  gpx_present();
  n = walk(p, 16);
  CHECK(n >= 2u);
  CHECK(find(p, n, GPU_PKT_FENCE) >= 0);
  CHECK(find(p, n, GPU_PKT_PRESENT) >= 0);
}

static void test_texture_upload(void)
{
  packet p[128];
  unsigned n;
  int texdef;
  GLuint names[2];
  static const unsigned char px[4u * 4u * 4u] = {
    255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255,
    255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255,
    255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255,
    255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255,
  };
  reset_all();
  glGenTextures(2, names);
  CHECK(names[0] != 0u);
  CHECK(names[0] != names[1]);
  glBindTexture(GL_TEXTURE_2D, names[0]);
  CHECK(g_gpu_state.tex_bound[0] == names[0]);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, px);
  CHECK(glGetError() == GL_NO_ERROR);
  gpu_emit_pending();
  n = walk(p, 128);
  texdef = find(p, n, GPU_PKT_TEXDEF);
  CHECK(texdef >= 0);
  if (texdef >= 0) {
    uint32_t bind = 0xFFFFFFFFu;
    CHECK(p[texdef].words == GPU_PKT_TEXDEF_WORDS);
    CHECK(p[texdef].body[0] == p[texdef].body[1]);
    CHECK((p[texdef].body[2] & 0xFFFFu) == 4u);
    CHECK((p[texdef].body[2] >> 16) == 4u);
    CHECK((p[texdef].body[3] & 0xFFu) == 3u);
    CHECK(state_value(p, n, GPU_ST_TEXBIND_0, &bind));
    CHECK(bind == p[texdef].body[0]);
  }
  CHECK(find(p, n, GPU_PKT_VBO_WRITE) >= 0);
}

static void test_texture_params(void)
{
  packet p[128];
  unsigned n;
  int texdef;
  static const unsigned char px[8u * 8u * 4u] = {0};
  reset_all();
  glBindTexture(GL_TEXTURE_2D, 7);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 8, 8, 0, GL_RGBA, GL_UNSIGNED_BYTE, px);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP);
  n = walk(p, 128);
  texdef = find_last(p, n, GPU_PKT_TEXDEF);
  CHECK(texdef >= 0);
  if (texdef >= 0) {
    uint32_t sampler = p[texdef].body[4];
    CHECK(((sampler >> GPU_SAMP_MIN_SHIFT) & GPU_SAMP_MIN_MASK) == GPU_FILTER_LINEAR);
    CHECK(((sampler >> GPU_SAMP_MAG_SHIFT) & GPU_SAMP_MAG_MASK) == GPU_FILTER_NEAREST);
    CHECK(((sampler >> GPU_SAMP_WS_SHIFT) & GPU_SAMP_WS_MASK) == GPU_WRAP_CLAMP_TO_EDGE);
    CHECK(((sampler >> GPU_SAMP_WT_SHIFT) & GPU_SAMP_WT_MASK) == GPU_WRAP_CLAMP);
  }
}

static void test_texture_subimage(void)
{
  packet p[128];
  unsigned n;
  unsigned i;
  unsigned writes = 0;
  static const unsigned char px[4u * 4u * 4u] = {0};
  static const unsigned char sub[2u * 2u * 4u] = {
    1, 2, 3, 4, 5, 6, 7, 8,
    9, 10, 11, 12, 13, 14, 15, 16,
  };
  reset_all();
  glBindTexture(GL_TEXTURE_2D, 9);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, px);
  glTexSubImage2D(GL_TEXTURE_2D, 0, 1, 1, 2, 2, GL_RGBA, GL_UNSIGNED_BYTE, sub);
  CHECK(glGetError() == GL_NO_ERROR);
  n = walk(p, 128);
  for (i = 0; i < n; i++) {
    if (p[i].op == GPU_PKT_VBO_WRITE) {
      writes++;
    }
  }
  CHECK(writes >= 3u);
}

static void test_texture_units(void)
{
  packet p[128];
  unsigned n;
  GLuint names[2];
  uint32_t bind0 = 0;
  uint32_t bind1 = 0;
  static const unsigned char px[4u * 4u * 4u] = {0};
  reset_all();
  glGenTextures(2, names);
  glActiveTexture(GL_TEXTURE0);
  glBindTexture(GL_TEXTURE_2D, names[0]);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, px);
  glActiveTexture(GL_TEXTURE1);
  glBindTexture(GL_TEXTURE_2D, names[1]);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, px);
  CHECK(g_gpu_state.tex_bound[0] == names[0]);
  CHECK(g_gpu_state.tex_bound[1] == names[1]);
  gpx_present();
  n = walk(p, 128);
  CHECK(state_value(p, n, GPU_ST_TEXBIND_0, &bind0));
  CHECK(state_value(p, n, GPU_ST_TEXBIND_1, &bind1));
  CHECK(bind0 != 0u);
  CHECK(bind1 != 0u);
  CHECK(bind0 != bind1);
}

static void test_draw_arrays(void)
{
  packet p[64];
  unsigned n;
  int draw;
  int vtex;
  static const float pos[3][3] = {
    {0.0f, 0.0f, 0.0f},
    {1.0f, 0.0f, 0.0f},
    {0.0f, 1.0f, 0.0f},
  };
  static const unsigned char col[3][4] = {
    {255, 0, 0, 255},
    {0, 255, 0, 255},
    {0, 0, 255, 255},
  };
  reset_all();
  glEnableClientState(GL_VERTEX_ARRAY);
  glVertexPointer(3, GL_FLOAT, 0, pos);
  glEnableClientState(GL_COLOR_ARRAY);
  glColorPointer(4, GL_UNSIGNED_BYTE, 0, col);
  glDrawArrays(GL_TRIANGLES, 0, 3);
  CHECK(glGetError() == GL_NO_ERROR);
  n = walk(p, 64);
  draw = find(p, n, GPU_PKT_DRAW);
  vtex = find(p, n, GPU_PKT_VTEX);
  CHECK(draw >= 0);
  CHECK(vtex >= 0);
  if (draw >= 0) {
    CHECK(p[draw].body[1] == 3u);
    CHECK(p[draw].body[2] == GL_TRIANGLES);
  }
  if (vtex >= 0) {
    uint32_t mask = p[vtex].body[0];
    CHECK((mask & (1u << GPU_ATTR_POS)) != 0u);
    CHECK((mask & (1u << GPU_ATTR_COLOR)) != 0u);
  }
}

static void test_draw_elements(void)
{
  packet p[64];
  unsigned n;
  int draw;
  static const float pos[4][3] = {
    {0.0f, 0.0f, 0.0f},
    {1.0f, 0.0f, 0.0f},
    {1.0f, 1.0f, 0.0f},
    {0.0f, 1.0f, 0.0f},
  };
  static const unsigned short idx[6] = {0, 1, 2, 0, 2, 3};
  static const unsigned short quad[4] = {0, 1, 2, 3};
  reset_all();
  glEnableClientState(GL_VERTEX_ARRAY);
  glVertexPointer(3, GL_FLOAT, 0, pos);
  glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, idx);
  CHECK(glGetError() == GL_NO_ERROR);
  n = walk(p, 64);
  draw = find_last(p, n, GPU_PKT_DRAW);
  CHECK(draw >= 0);
  if (draw >= 0) {
    CHECK(p[draw].body[1] == 6u);
    CHECK(p[draw].body[2] == GL_TRIANGLES);
  }
  glDrawElements(GL_QUADS, 4, GL_UNSIGNED_SHORT, quad);
  n = walk(p, 64);
  draw = find_last(p, n, GPU_PKT_DRAW);
  CHECK(draw >= 0);
  if (draw >= 0) {
    CHECK(p[draw].body[1] == 6u);
    CHECK(p[draw].body[2] == GL_TRIANGLES);
  }
}

static void test_multitex_immediate(void)
{
  packet p[64];
  unsigned n;
  int vtex;
  reset_all();
  glActiveTextureARB(GL_TEXTURE0_ARB);
  glEnable(GL_TEXTURE_2D);
  glMultiTexCoord2fARB(GL_TEXTURE0_ARB, 0.25f, 0.5f);
  glMultiTexCoord2fARB(GL_TEXTURE1_ARB, 0.75f, 1.0f);
  glBegin(GL_TRIANGLES);
  glVertex3f(0.0f, 0.0f, 0.0f);
  glVertex3f(1.0f, 0.0f, 0.0f);
  glVertex3f(0.0f, 1.0f, 0.0f);
  glEnd();
  CHECK(glGetError() == GL_NO_ERROR);
  n = walk(p, 64);
  vtex = find(p, n, GPU_PKT_VTEX);
  CHECK(vtex >= 0);
  if (vtex >= 0) {
    uint32_t mask = p[vtex].body[0];
    CHECK((mask & (1u << GPU_ATTR_TEX0)) != 0u);
    CHECK((mask & (1u << GPU_ATTR_TEX1)) != 0u);
  }
}

static void test_stencil_state(void)
{
  packet p[64];
  unsigned n;
  uint32_t v[4];
  GLint iv = 0;
  int c;
  reset_all();
  glGetIntegerv(GL_STENCIL_FUNC, &iv);
  CHECK(iv == GL_ALWAYS);
  glGetIntegerv(GL_STENCIL_REF, &iv);
  CHECK(iv == 0);
  glGetIntegerv(GL_STENCIL_VALUE_MASK, &iv);
  CHECK((uint32_t)iv == 0xFFFFFFFFu);
  glGetIntegerv(GL_STENCIL_FAIL, &iv);
  CHECK(iv == GL_KEEP);
  glGetIntegerv(GL_STENCIL_PASS_DEPTH_FAIL, &iv);
  CHECK(iv == GL_KEEP);
  glGetIntegerv(GL_STENCIL_PASS_DEPTH_PASS, &iv);
  CHECK(iv == GL_KEEP);
  glGetIntegerv(GL_STENCIL_WRITEMASK, &iv);
  CHECK((uint32_t)iv == 0xFFFFFFFFu);
  glGetIntegerv(GL_STENCIL_CLEAR_VALUE, &iv);
  CHECK(iv == 0);
  glEnable(GL_STENCIL_TEST);
  glStencilFunc(GL_EQUAL, 300, 0xF0u);
  glStencilOp(GL_KEEP, GL_INCR, GL_REPLACE);
  glStencilMask(0x3Cu);
  glClearStencil(0x5A);
  glGetIntegerv(GL_STENCIL_FUNC, &iv);
  CHECK(iv == GL_EQUAL);
  glGetIntegerv(GL_STENCIL_REF, &iv);
  CHECK(iv == 255);
  glGetIntegerv(GL_STENCIL_VALUE_MASK, &iv);
  CHECK(iv == 0xF0);
  glGetIntegerv(GL_STENCIL_WRITEMASK, &iv);
  CHECK(iv == 0x3C);
  glGetIntegerv(GL_STENCIL_CLEAR_VALUE, &iv);
  CHECK(iv == 0x5A);
  n = walk(p, 64);
  CHECK(state_words(p, n, GPU_ST_STENCIL_TEST, v, 1) == 1u);
  CHECK(v[0] == 1u);
  CHECK(state_words(p, n, GPU_ST_STENCIL_FUNC, v, 1) == 1u);
  CHECK(v[0] == GL_EQUAL);
  CHECK(state_words(p, n, GPU_ST_STENCIL_REF, v, 1) == 1u);
  CHECK(v[0] == 255u);
  CHECK(state_words(p, n, GPU_ST_STENCIL_MASK, v, 1) == 1u);
  CHECK(v[0] == 0xF0u);
  CHECK(state_words(p, n, GPU_ST_STENCIL_OPS, v, 3) == 3u);
  CHECK(v[0] == GL_KEEP && v[1] == GL_INCR && v[2] == GL_REPLACE);
  CHECK(state_words(p, n, GPU_ST_STENCIL_WMASK, v, 1) == 1u);
  CHECK(v[0] == 0x3Cu);
  glClear(GL_STENCIL_BUFFER_BIT);
  n = walk(p, 64);
  c = find_last(p, n, GPU_PKT_CLEAR);
  CHECK(c >= 0);
  if (c >= 0) {
    CHECK(p[c].words == GPU_PKT_CLEAR_WORDS);
    CHECK(p[c].body[0] == GL_STENCIL_BUFFER_BIT);
    CHECK(p[c].body[2] == 0x5Au);
  }
  glStencilFunc(GL_LEQUAL, -4, 0xFFu);
  CHECK(g_gpu_state.stencil_ref == 0u);
  glGetIntegerv(GL_STENCIL_REF, &iv);
  CHECK(iv == 0);
}

static void test_combine_texgen_state(void)
{
  packet p[128];
  unsigned n;
  uint32_t v;
  float fv;
  GLint iv;

  reset_all();
  /* Unit 0: combine MODULATE with TEXTURE * PREVIOUS, scale 2.0. */
  glActiveTexture(GL_TEXTURE0);
  glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_COMBINE);
  glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_MODULATE);
  glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_ALPHA, GL_REPLACE);
  {
    GLint srcs[3] = {GL_TEXTURE, GL_PREVIOUS, GL_CONSTANT};
    glTexEnviv(GL_TEXTURE_ENV, GL_SOURCE0_RGB, srcs);
  }
  {
    GLint srcs[3] = {GL_TEXTURE, GL_PREVIOUS, GL_CONSTANT};
    glTexEnviv(GL_TEXTURE_ENV, GL_SOURCE0_ALPHA, srcs);
  }
  glTexEnvf(GL_TEXTURE_ENV, GL_RGB_SCALE, 2.0f);
  glGetFloatv(GL_RGB_SCALE, &fv);
  CHECK(fv == 2.0f);
  glGetIntegerv(GL_COMBINE_RGB, &iv);
  CHECK(iv == GL_MODULATE);

  /* Unit 1: combine ADD with TEXTURE + CONSTANT. */
  glActiveTexture(GL_TEXTURE1);
  glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_COMBINE);
  glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_ADD);
  {
    GLint srcs[3] = {GL_TEXTURE, GL_CONSTANT, GL_PRIMARY_COLOR};
    glTexEnviv(GL_TEXTURE_ENV, GL_SOURCE0_RGB, srcs);
  }
  glGetIntegerv(GL_COMBINE_ALPHA, &iv);
  CHECK(iv == GL_REPLACE);

  /* Texgen: enable sphere map on unit 0. */
  glActiveTexture(GL_TEXTURE0);
  glEnable(GL_TEXTURE_GEN_S);
  glTexGeni(GL_TEXTURE_GEN_S, GL_TEXTURE_GEN_MODE, GL_SPHERE_MAP);
  glGetIntegerv(GL_TEXTURE_GEN_MODE, &iv);
  CHECK(iv == GL_SPHERE_MAP);
  CHECK(glIsEnabled(GL_TEXTURE_GEN_S) == GL_TRUE);

  gpx_present();
  n = walk(p, 128);

  /* Check combine state was emitted for both units. */
  CHECK(state_value(p, n, GPU_ST_COMBINE_MODE_0, &v));
  CHECK((v & 0xFFu) == ((uint32_t)GL_MODULATE & 0xFFu));
  CHECK(((v >> 8) & 0xFFu) == ((uint32_t)GL_REPLACE & 0xFFu));
  CHECK(state_value(p, n, GPU_ST_COMBINE_MODE_1, &v));
  CHECK((v & 0xFFu) == ((uint32_t)GL_ADD & 0xFFu));

  /* Check texgen state. */
  CHECK(state_value(p, n, GPU_ST_TEXGEN_ENABLE_0, &v));
  CHECK((v & 3u) == 1u);
  CHECK(state_value(p, n, GPU_ST_TEXGEN_MODE_0, &v));
  CHECK((v & 0xFFu) == ((uint32_t)GL_SPHERE_MAP & 0xFFu));
}

#ifdef __linux__
static void test_glx_lookup(void){
  int major = 0;
  int minor = 0;
  CHECK(glXQueryVersion(NULL, &major, &minor) != 0);
  CHECK(major == 1 && minor == 4);
  CHECK(glXGetProcAddressARB((const GLubyte *)"glBegin") != NULL);
  CHECK(glXGetProcAddressARB((const GLubyte *)"glTexImage2D") != NULL);
  CHECK(glXGetProcAddressARB((const GLubyte *)"glNotAThing") == NULL);
}
#endif

typedef struct {
  const char *name;
  void (*fn)(void);
} test_case;

static const test_case cases[] = {
  {"strings", test_strings},
  {"matrix_math", test_matrix_math},
  {"stack", test_stack},
  {"quad", test_quad},
  {"matrix_packet", test_matrix_packet},
  {"state_order", test_state_order},
  {"fog_state", test_fog_state},
  {"state_coalesce", test_state_coalesce},
  {"lines", test_lines},
  {"determinism", test_determinism},
  {"present", test_present},
  {"texture_upload", test_texture_upload},
  {"texture_params", test_texture_params},
  {"texture_subimage", test_texture_subimage},
  {"texture_units", test_texture_units},
  {"draw_arrays", test_draw_arrays},
  {"draw_elements", test_draw_elements},
  {"multitex_immediate", test_multitex_immediate},
  {"stencil_state", test_stencil_state},
  {"combine_texgen_state", test_combine_texgen_state},
#ifdef __linux__
  {"glx_lookup", test_glx_lookup},
#endif
};

int main(int argc, char **argv)
{
  unsigned i;
  unsigned total = (unsigned)(sizeof(cases) / sizeof(cases[0]));
  for (i = 0; i < total; i++) {
    if (argc > 1 && strcmp(argv[1], cases[i].name) != 0) {
      continue;
    }
    printf("%s\n", cases[i].name);
    fflush(stdout);
    cases[i].fn();
  }
  if (failures != 0) {
    printf("%d failing checks\n", failures);
    return 1;
  }
  printf("shim tests passed\n");
  return 0;
}
