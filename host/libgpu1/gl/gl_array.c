// Client vertex array support. Reads host arrays, converts vertex
// attributes to the GPU array layout, stages them in VBO memory, and
// emits draws for glDrawArrays/glDrawElements.

#include "gpu_gl.h"

#include <string.h>

typedef struct {
  GLint size;
  GLenum type;
  GLsizei stride;
  const unsigned char *ptr;
} client_ptr;

static client_ptr vertex_ptr;
static client_ptr color_ptr;
static client_ptr tex_ptr[2];
static client_ptr normal_ptr;
static int vertex_on;
static int color_on;
static int tex_on[2];
static int normal_on;

static unsigned expand_index(unsigned *dst, unsigned cap, unsigned pos, unsigned a)
{
  if (pos < cap) {
    dst[pos] = a;
    return pos + 1u;
  }
  return pos;
}

static unsigned expand_tri(unsigned *dst, unsigned cap, unsigned pos, unsigned a, unsigned b, unsigned c)
{
  pos = expand_index(dst, cap, pos, a);
  pos = expand_index(dst, cap, pos, b);
  pos = expand_index(dst, cap, pos, c);
  return pos;
}

static unsigned expand_prim(GLenum mode, const unsigned *src, unsigned n,
                            unsigned *dst, unsigned cap, GLenum *prim)
{
  unsigned i;
  unsigned pos = 0;
  if (n < 2u) {
    *prim = GL_TRIANGLES;
    return 0;
  }
  switch (mode) {
  case GL_QUADS:
    for (i = 0; i + 3u < n; i += 4u) {
      pos = expand_tri(dst, cap, pos, src[i], src[i + 1u], src[i + 2u]);
      pos = expand_tri(dst, cap, pos, src[i], src[i + 2u], src[i + 3u]);
    }
    *prim = GL_TRIANGLES;
    break;
  case GL_QUAD_STRIP:
    for (i = 0; i + 3u < n; i += 2u) {
      pos = expand_tri(dst, cap, pos, src[i], src[i + 1u], src[i + 2u]);
      pos = expand_tri(dst, cap, pos, src[i + 1u], src[i + 3u], src[i + 2u]);
    }
    *prim = GL_TRIANGLES;
    break;
  case GL_TRIANGLE_STRIP:
    for (i = 0; i + 2u < n; i++) {
      if ((i & 1u) == 0u) {
        pos = expand_tri(dst, cap, pos, src[i], src[i + 1u], src[i + 2u]);
      } else {
        pos = expand_tri(dst, cap, pos, src[i + 1u], src[i], src[i + 2u]);
      }
    }
    *prim = GL_TRIANGLES;
    break;
  case GL_TRIANGLE_FAN:
  case GL_POLYGON:
    for (i = 1; i + 1u < n; i++) {
      pos = expand_tri(dst, cap, pos, src[0], src[i], src[i + 1u]);
    }
    *prim = GL_TRIANGLES;
    break;
  case GL_TRIANGLES:
    for (i = 0; i + 2u < n; i += 3u) {
      pos = expand_tri(dst, cap, pos, src[i], src[i + 1u], src[i + 2u]);
    }
    *prim = GL_TRIANGLES;
    break;
  case GL_LINES:
    for (i = 0; i + 1u < n; i += 2u) {
      pos = expand_index(dst, cap, pos, src[i]);
      pos = expand_index(dst, cap, pos, src[i + 1u]);
    }
    *prim = GL_LINES;
    break;
  case GL_LINE_STRIP:
    for (i = 0; i + 1u < n; i++) {
      pos = expand_index(dst, cap, pos, src[i]);
      pos = expand_index(dst, cap, pos, src[i + 1u]);
    }
    *prim = GL_LINES;
    break;
  case GL_LINE_LOOP:
    for (i = 0; i < n; i++) {
      pos = expand_index(dst, cap, pos, src[i]);
      pos = expand_index(dst, cap, pos, src[(i + 1u) % n]);
    }
    *prim = GL_LINES;
    break;
  case GL_POINTS:
    for (i = 0; i < n; i++) {
      pos = expand_index(dst, cap, pos, src[i]);
    }
    *prim = GL_POINTS;
    break;
  default:
    *prim = GL_TRIANGLES;
    pos = 0;
    break;
  }
  return pos;
}

static size_t type_size(GLenum type)
{
  switch (type) {
  case GL_UNSIGNED_BYTE:
    return 1;
  case GL_SHORT:
  case GL_UNSIGNED_SHORT:
    return 2;
  case GL_INT:
  case GL_UNSIGNED_INT:
  case GL_FLOAT:
    return 4;
  case GL_DOUBLE:
    return 8;
  default:
    return 0;
  }
}

static float read_num(const unsigned char *p, GLenum type)
{
  switch (type) {
  case GL_UNSIGNED_BYTE:
    return (float)p[0];
  case GL_SHORT: {
    int16_t v;
    memcpy(&v, p, 2);
    return (float)v;
  }
  case GL_UNSIGNED_SHORT: {
    uint16_t v;
    memcpy(&v, p, 2);
    return (float)v;
  }
  case GL_INT: {
    int32_t v;
    memcpy(&v, p, 4);
    return (float)v;
  }
  case GL_UNSIGNED_INT: {
    uint32_t v;
    memcpy(&v, p, 4);
    return (float)v;
  }
  case GL_FLOAT: {
    float v;
    memcpy(&v, p, 4);
    return v;
  }
  case GL_DOUBLE: {
    double v;
    memcpy(&v, p, 8);
    return (float)v;
  }
  default:
    return 0.0f;
  }
}

static float read_norm(const unsigned char *p, GLenum type)
{
  switch (type) {
  case GL_UNSIGNED_BYTE:
    return (float)p[0] / 255.0f;
  case GL_UNSIGNED_SHORT: {
    uint16_t v;
    memcpy(&v, p, 2);
    return (float)v / 65535.0f;
  }
  case GL_FLOAT: {
    float v;
    memcpy(&v, p, 4);
    return v;
  }
  default:
    return read_num(p, type);
  }
}

static unsigned char to_u8(float v)
{
  if (v <= 0.0f) {
    return 0;
  }
  if (v >= 1.0f) {
    return 255;
  }
  return (unsigned char)(v * 255.0f + 0.5f);
}

void gpu_array_init(void)
{
  memset(&vertex_ptr, 0, sizeof(vertex_ptr));
  memset(&color_ptr, 0, sizeof(color_ptr));
  memset(&tex_ptr, 0, sizeof(tex_ptr));
  memset(&normal_ptr, 0, sizeof(normal_ptr));
  vertex_on = 0;
  color_on = 0;
  tex_on[0] = 0;
  tex_on[1] = 0;
  normal_on = 0;
  g_gpu_state.client_state = 0;
  g_gpu_state.client_unit = 0;
}

void glEnableClientState(GLenum array)
{
  switch (array) {
  case GL_VERTEX_ARRAY:
    vertex_on = 1;
    g_gpu_state.client_state |= GL_VERTEX_ARRAY;
    break;
  case GL_COLOR_ARRAY:
    color_on = 1;
    g_gpu_state.client_state |= GL_COLOR_ARRAY;
    break;
  case GL_NORMAL_ARRAY:
    normal_on = 1;
    g_gpu_state.client_state |= GL_NORMAL_ARRAY;
    break;
  case GL_TEXTURE_COORD_ARRAY: {
    int u = g_gpu_state.client_unit & 1;
    tex_on[u] = 1;
    g_gpu_state.client_state |= GL_TEXTURE_COORD_ARRAY;
    break;
  }
  default:
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  }
}

void glDisableClientState(GLenum array)
{
  switch (array) {
  case GL_VERTEX_ARRAY:
    vertex_on = 0;
    g_gpu_state.client_state &= ~GL_VERTEX_ARRAY;
    break;
  case GL_COLOR_ARRAY:
    color_on = 0;
    g_gpu_state.client_state &= ~GL_COLOR_ARRAY;
    break;
  case GL_NORMAL_ARRAY:
    normal_on = 0;
    g_gpu_state.client_state &= ~GL_NORMAL_ARRAY;
    break;
  case GL_TEXTURE_COORD_ARRAY:
    tex_on[g_gpu_state.client_unit & 1] = 0;
    g_gpu_state.client_state &= ~GL_TEXTURE_COORD_ARRAY;
    break;
  default:
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  }
}

void glVertexPointer(GLint size, GLenum type, GLsizei stride, const GLvoid *pointer)
{
  size_t ts = type_size(type);
  if (size < 2 || size > 4 || ts == 0 || stride < 0) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  vertex_ptr.size = size;
  vertex_ptr.type = type;
  vertex_ptr.stride = stride != 0 ? stride : (GLsizei)(ts * (size_t)size);
  vertex_ptr.ptr = (const unsigned char *)pointer;
}

void glColorPointer(GLint size, GLenum type, GLsizei stride, const GLvoid *pointer)
{
  size_t ts = type_size(type);
  if ((size != 3 && size != 4) || ts == 0 || stride < 0) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  color_ptr.size = size;
  color_ptr.type = type;
  color_ptr.stride = stride != 0 ? stride : (GLsizei)(ts * (size_t)size);
  color_ptr.ptr = (const unsigned char *)pointer;
}

void glTexCoordPointer(GLint size, GLenum type, GLsizei stride, const GLvoid *pointer)
{
  size_t ts = type_size(type);
  int u = g_gpu_state.client_unit & 1;
  if (size < 1 || size > 4 || ts == 0 || stride < 0) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  tex_ptr[u].size = size;
  tex_ptr[u].type = type;
  tex_ptr[u].stride = stride != 0 ? stride : (GLsizei)(ts * (size_t)size);
  tex_ptr[u].ptr = (const unsigned char *)pointer;
}

void glNormalPointer(GLenum type, GLsizei stride, const GLvoid *pointer)
{
  size_t ts = type_size(type);
  if (ts == 0 || stride < 0) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  normal_ptr.size = 3;
  normal_ptr.type = type;
  normal_ptr.stride = stride != 0 ? stride : (GLsizei)(ts * 3u);
  normal_ptr.ptr = (const unsigned char *)pointer;
}

static void fetch_vertex(unsigned index)
{
  gpu_tri_buffer *t = &g_gpu_tri;
  unsigned d = t->count;
  const unsigned char *p;
  int u;
  if (d >= GPU_IMM_MAX_OUT) {
    g_gpu_state.error = GL_OUT_OF_MEMORY;
    return;
  }
  p = vertex_ptr.ptr + (size_t)index * (size_t)vertex_ptr.stride;
  t->pos[d][0] = read_num(p, vertex_ptr.type);
  t->pos[d][1] = vertex_ptr.size >= 2 ? read_num(p + type_size(vertex_ptr.type), vertex_ptr.type) : 0.0f;
  t->pos[d][2] = vertex_ptr.size >= 3 ? read_num(p + type_size(vertex_ptr.type) * 2u, vertex_ptr.type) : 0.0f;
  if (color_on && color_ptr.ptr != NULL) {
    const unsigned char *c = color_ptr.ptr + (size_t)index * (size_t)color_ptr.stride;
    size_t ts = type_size(color_ptr.type);
    t->col[d][0] = to_u8(read_norm(c, color_ptr.type));
    t->col[d][1] = to_u8(read_norm(c + ts, color_ptr.type));
    t->col[d][2] = to_u8(read_norm(c + ts * 2u, color_ptr.type));
    t->col[d][3] = color_ptr.size >= 4 ? to_u8(read_norm(c + ts * 3u, color_ptr.type)) : 255;
  } else {
    t->col[d][0] = 255;
    t->col[d][1] = 255;
    t->col[d][2] = 255;
    t->col[d][3] = 255;
  }
  for (u = 0; u < 2; u++) {
    float *uv = u == 0 ? t->uv0[d] : t->uv1[d];
    if (tex_on[u] && tex_ptr[u].ptr != NULL) {
      const unsigned char *c = tex_ptr[u].ptr + (size_t)index * (size_t)tex_ptr[u].stride;
      size_t ts = type_size(tex_ptr[u].type);
      uv[0] = read_num(c, tex_ptr[u].type);
      uv[1] = tex_ptr[u].size >= 2 ? read_num(c + ts, tex_ptr[u].type) : 0.0f;
    } else {
      uv[0] = 0.0f;
      uv[1] = 0.0f;
    }
  }
  if (normal_on && normal_ptr.ptr != NULL) {
    const unsigned char *n = normal_ptr.ptr + (size_t)index * (size_t)normal_ptr.stride;
    size_t ts = type_size(normal_ptr.type);
    t->nrm[d][0] = read_num(n, normal_ptr.type);
    t->nrm[d][1] = read_num(n + ts, normal_ptr.type);
    t->nrm[d][2] = read_num(n + ts * 2u, normal_ptr.type);
  } else {
    t->nrm[d][0] = 0.0f;
    t->nrm[d][1] = 0.0f;
    t->nrm[d][2] = 1.0f;
  }
  t->count = d + 1u;
}

static void draw_indices(GLenum mode, const unsigned *src, unsigned n)
{
  unsigned idx[GPU_IMM_MAX_OUT];
  GLenum prim;
  unsigned total;
  unsigned i;
  if (!vertex_on || vertex_ptr.ptr == NULL) {
    g_gpu_state.error = GL_INVALID_OPERATION;
    return;
  }
  if (n == 0u) {
    return;
  }
  // Expand strips/fans/quads through the same helper as immediate mode so
  // both paths emit the same triangle list.
  total = expand_prim(mode, src, n, idx, GPU_IMM_MAX_OUT, &prim);
  if (total == 0u) {
    return;
  }
  g_gpu_tri.count = 0;
  for (i = 0; i < total; i++) {
    fetch_vertex(idx[i]);
  }
  gpu_emit_batch(prim, g_gpu_tri.count, tex_on[0], tex_on[1], normal_on);
}

void glDrawArrays(GLenum mode, GLint first, GLsizei count)
{
  unsigned src[GPU_IMM_MAX_OUT];
  unsigned n;
  unsigned i;
  if (first < 0 || count < 0) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  n = (unsigned)count;
  if (n > GPU_IMM_MAX_OUT) {
    g_gpu_state.error = GL_OUT_OF_MEMORY;
    return;
  }
  for (i = 0; i < n; i++) {
    src[i] = (unsigned)first + i;
  }
  draw_indices(mode, src, n);
}

void glDrawElements(GLenum mode, GLsizei count, GLenum type, const GLvoid *indices)
{
  unsigned src[GPU_IMM_MAX_OUT];
  unsigned n;
  unsigned i;
  const unsigned char *p = (const unsigned char *)indices;
  if (count < 0 || indices == NULL) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  n = (unsigned)count;
  if (n > GPU_IMM_MAX_OUT) {
    g_gpu_state.error = GL_OUT_OF_MEMORY;
    return;
  }
  for (i = 0; i < n; i++) {
    if (type == GL_UNSIGNED_INT) {
      uint32_t v;
      memcpy(&v, p + (size_t)i * 4u, 4);
      src[i] = v;
    } else if (type == GL_UNSIGNED_SHORT) {
      uint16_t v;
      memcpy(&v, p + (size_t)i * 2u, 2);
      src[i] = v;
    } else if (type == GL_UNSIGNED_BYTE) {
      src[i] = p[i];
    } else {
      g_gpu_state.error = GL_INVALID_ENUM;
      return;
    }
  }
  draw_indices(mode, src, n);
}
