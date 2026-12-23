// Shim state defaults, matrix stack operations, and state packet emit
// helpers.

#include "gpu_gl.h"

#include <string.h>

gpu_state g_gpu_state;
gpu_imm_state g_gpu_imm;
gpu_tri_buffer g_gpu_tri;

static void put_float(uint32_t *out, float v)
{
  memcpy(out, &v, 4);
}

static void touch(void)
{
  g_gpu_state.serial++;
}

void gpu_mat_identity(float *m)
{
  int i;
  for (i = 0; i < 16; i++) {
    m[i] = 0.0f;
  }
  m[0] = 1.0f;
  m[5] = 1.0f;
  m[10] = 1.0f;
  m[15] = 1.0f;
}

void gpu_mat_mul(float *out, const float *a, const float *b)
{
  float tmp[16];
  int c;
  int r;
  int k;
  for (c = 0; c < 4; c++) {
    for (r = 0; r < 4; r++) {
      float sum = 0.0f;
      for (k = 0; k < 4; k++) {
        sum += a[k * 4 + r] * b[c * 4 + k];
      }
      tmp[c * 4 + r] = sum;
    }
  }
  memcpy(out, tmp, sizeof(tmp));
}

void gpu_mat_mvp(float *out)
{
  gpu_mat_mul(out, g_gpu_state.proj, g_gpu_state.mv);
}

static float *cur_matrix(void)
{
  if (g_gpu_state.matrix_mode == GL_PROJECTION) {
    return g_gpu_state.proj;
  }
  if (g_gpu_state.matrix_mode == GL_TEXTURE) {
    return g_gpu_state.texmat[g_gpu_state.active_unit & 1];
  }
  return g_gpu_state.mv;
}

static int *cur_depth(void)
{
  if (g_gpu_state.matrix_mode == GL_PROJECTION) {
    return &g_gpu_state.proj_depth;
  }
  if (g_gpu_state.matrix_mode == GL_TEXTURE) {
    return &g_gpu_state.tex_depth[g_gpu_state.active_unit & 1];
  }
  return &g_gpu_state.mv_depth;
}

static float *cur_stack(void)
{
  if (g_gpu_state.matrix_mode == GL_PROJECTION) {
    return &g_gpu_state.proj_stack[0][0];
  }
  if (g_gpu_state.matrix_mode == GL_TEXTURE) {
    return &g_gpu_state.tex_stack[g_gpu_state.active_unit & 1][0][0];
  }
  return &g_gpu_state.mv_stack[0][0];
}

static void mark_mode(void)
{
  if (g_gpu_state.matrix_mode == GL_PROJECTION) {
    g_gpu_state.mat_dirty |= 1u;
  } else if (g_gpu_state.matrix_mode == GL_TEXTURE) {
    g_gpu_state.texmat_dirty |= (uint8_t)(1u << (g_gpu_state.active_unit & 1));
  } else {
    g_gpu_state.mat_dirty |= 1u;
  }
  touch();
}

void gpu_state_init(void)
{
  gpu_state *s = &g_gpu_state;
  memset(s, 0, sizeof(*s));
  s->depth_test = GL_TRUE;
  s->depth_mask = GL_TRUE;
  s->depth_func = GL_LEQUAL;
  s->blend_src = GL_ONE;
  s->blend_dst = GL_ZERO;
  s->cull_mode = GL_BACK;
  s->front_face = GL_CCW;
  s->alpha_func = GL_ALWAYS;
  s->alpha_ref = 0.0f;
  s->shade_model = GL_SMOOTH;
  s->stencil_func = GL_ALWAYS;
  s->stencil_ref = 0;
  s->stencil_fail = GL_KEEP;
  s->stencil_zfail = GL_KEEP;
  s->stencil_zpass = GL_KEEP;
  s->stencil_mask = 0xFFFFFFFFu;
  s->stencil_wmask = 0xFFFFFFFFu;
  s->fog_mode = GL_LINEAR;
  s->fog_density = 1.0f;
  s->fog_start = 0.0f;
  s->fog_end = 1.0f;
  s->depth_range[0] = 0.0f;
  s->depth_range[1] = 1.0f;
  s->color_mask[0] = GL_TRUE;
  s->color_mask[1] = GL_TRUE;
  s->color_mask[2] = GL_TRUE;
  s->color_mask[3] = GL_TRUE;
  s->clear_color[0] = 0.0f;
  s->clear_color[1] = 0.0f;
  s->clear_color[2] = 0.0f;
  s->clear_color[3] = 0.0f;
  s->clear_depth = 1.0f;
  s->matrix_mode = GL_MODELVIEW;
  s->active_unit = 0;
  s->client_unit = 0;
  s->unpack_alignment = 4;
  gpu_mat_identity(s->mv);
  gpu_mat_identity(s->proj);
  gpu_mat_identity(s->texmat[0]);
  gpu_mat_identity(s->texmat[1]);
  gpu_mat_identity(s->mv_stack[0]);
  gpu_mat_identity(s->proj_stack[0]);
  gpu_mat_identity(s->tex_stack[0][0]);
  gpu_mat_identity(s->tex_stack[1][0]);
  s->texenv_mode[0] = GL_MODULATE;
  s->texenv_mode[1] = GL_MODULATE;
  s->texgen_mode = GL_SPHERE_MAP;
  memset(&g_gpu_imm, 0, sizeof(g_gpu_imm));
  memset(&g_gpu_tri, 0, sizeof(g_gpu_tri));
}

void gpu_state_mark(uint16_t field)
{
  (void)field;
  touch();
}

void gpu_state_mark_matrix(unsigned char slot)
{
  if (slot == 0) {
    g_gpu_state.mat_dirty |= 1u;
  } else {
    g_gpu_state.texmat_dirty |= (uint8_t)(1u << (slot - 1u));
  }
  touch();
}

static void state_bool(uint16_t field, int on)
{
  gpu_cmd_state(field, on ? 1u : 0u);
  touch();
}

void gpu_state_enable(GLenum cap, int on)
{
  gpu_state *s = &g_gpu_state;
  switch (cap) {
  case GL_BLEND:
    s->blend = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_BLEND, on);
    break;
  case GL_DEPTH_TEST:
    s->depth_test = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_DEPTH_TEST, on);
    break;
  case GL_CULL_FACE:
    s->cull = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_CULL_FACE, on);
    break;
  case GL_ALPHA_TEST:
    s->alpha_test = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_ALPHA_TEST, on);
    break;
  case GL_SCISSOR_TEST:
    s->scissor_test = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_SCISSOR_TEST, on);
    break;
  case GL_STENCIL_TEST:
    s->stencil_test = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_STENCIL_TEST, on);
    break;
  case GL_FOG:
    s->fog = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_FOG, on);
    break;
  case GL_POLYGON_OFFSET_FILL:
    s->poly_offset = on ? GL_TRUE : GL_FALSE;
    state_bool(GPU_ST_POLY_OFFSET, on);
    break;
  case GL_TEXTURE_2D:
    s->tex2d[s->active_unit & 1] = on ? GL_TRUE : GL_FALSE;
    state_bool((uint16_t)(GPU_ST_TEX2D_0 + (s->active_unit & 1)), on);
    break;
  default:
    s->error = GL_INVALID_ENUM;
    break;
  }
}

void gpu_emit_pending(void)
{
  gpu_state *s = &g_gpu_state;
  // Flush dirty matrices, texture bindings, and state before any draw or
  // present so the command stream sees one consistent snapshot.
  if (s->mat_dirty & 1u) {
    float mvp[16];
    gpu_mat_mvp(mvp);
    gpu_cmd_matrix(GPU_MAT_MVP, mvp);
    s->mat_dirty &= (uint8_t)~1u;
  }
  if (s->texmat_dirty & 1u) {
    gpu_cmd_matrix(GPU_MAT_TEX0, s->texmat[0]);
  }
  if (s->texmat_dirty & 2u) {
    gpu_cmd_matrix(GPU_MAT_TEX1, s->texmat[1]);
  }
  s->texmat_dirty = 0;
  gpu_tex_emit_bindings();
  gpu_cmd_state_flush();
}

float *gpu_matrix_current(void)
{
  return cur_matrix();
}

int *gpu_matrix_depth(void)
{
  return cur_depth();
}

float *gpu_matrix_stack(void)
{
  return cur_stack();
}

void gpu_matrix_touch(void)
{
  mark_mode();
}

void gpu_matrix_set(float *dst, const float *src)
{
  memcpy(dst, src, 16u * sizeof(float));
}

void gpu_matrix_translate(float x, float y, float z)
{
  float t[16];
  gpu_mat_identity(t);
  t[12] = x;
  t[13] = y;
  t[14] = z;
  gpu_mat_mul(cur_matrix(), cur_matrix(), t);
  mark_mode();
}

void gpu_matrix_scale(float x, float y, float z)
{
  float t[16];
  gpu_mat_identity(t);
  t[0] = x;
  t[5] = y;
  t[10] = z;
  gpu_mat_mul(cur_matrix(), cur_matrix(), t);
  mark_mode();
}

void gpu_stack_push(void)
{
  float *m = cur_matrix();
  int *d = cur_depth();
  float *st = cur_stack();
  if (*d + 1 >= GPU_MAT_STACK_DEPTH) {
    g_gpu_state.error = GL_STACK_OVERFLOW;
    return;
  }
  memcpy(st + (*d + 1) * 16, m, 16u * sizeof(float));
  *d = *d + 1;
}

void gpu_stack_pop(void)
{
  float *m = cur_matrix();
  int *d = cur_depth();
  float *st = cur_stack();
  if (*d <= 0) {
    g_gpu_state.error = GL_STACK_UNDERFLOW;
    return;
  }
  *d = *d - 1;
  memcpy(m, st + (*d) * 16, 16u * sizeof(float));
  mark_mode();
}

static void put_float_local(uint32_t *out, float v)
{
  put_float(out, v);
}

void gpu_state_float(uint16_t field, float value)
{
  uint32_t bits;
  put_float_local(&bits, value);
  gpu_cmd_state(field, bits);
  touch();
}

void gpu_state_float2(uint16_t field, float a, float b)
{
  uint32_t v[2];
  put_float_local(&v[0], a);
  put_float_local(&v[1], b);
  gpu_cmd_state_n(field, v, 2u);
  touch();
}

void gpu_state_float4(uint16_t field, const float *f)
{
  uint32_t v[4];
  int i;
  for (i = 0; i < 4; i++) {
    put_float_local(&v[i], f[i]);
  }
  gpu_cmd_state_n(field, v, 4u);
  touch();
}

void gpu_state_int4(uint16_t field, const GLint *iv)
{
  uint32_t v[4];
  int i;
  for (i = 0; i < 4; i++) {
    v[i] = (uint32_t)iv[i];
  }
  gpu_cmd_state_n(field, v, 4u);
  touch();
}

void gpu_state_uint(uint16_t field, GLuint value)
{
  gpu_cmd_state(field, value);
  touch();
}

void gpu_state_enum3(uint16_t field, GLenum a, GLenum b, GLenum c)
{
  uint32_t v[3];
  v[0] = (uint32_t)a;
  v[1] = (uint32_t)b;
  v[2] = (uint32_t)c;
  gpu_cmd_state_n(field, v, 3u);
  touch();
}
