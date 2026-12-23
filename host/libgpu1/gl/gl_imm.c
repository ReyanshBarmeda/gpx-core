// Immediate-mode vertex capture. Collects attributes between glBegin
// and glEnd, expands strips/fans/quads/polygons to triangles, uploads
// them as VBO arrays, and emits a draw packet.

#include "gpu_gl.h"

#include <string.h>

static float cur_color[4] = {1.0f, 1.0f, 1.0f, 1.0f};
static float cur_uv[2][2] = {{0.0f, 0.0f}, {0.0f, 0.0f}};
static float cur_normal[3] = {0.0f, 0.0f, 1.0f};

static void out_vert(unsigned src)
{
  gpu_tri_buffer *t = &g_gpu_tri;
  unsigned d;
  if (t->count >= GPU_IMM_MAX_OUT) {
    g_gpu_state.error = GL_OUT_OF_MEMORY;
    return;
  }
  d = t->count++;
  memcpy(t->pos[d], g_gpu_imm.pos[src], sizeof(t->pos[d]));
  memcpy(t->col[d], g_gpu_imm.col[src], sizeof(t->col[d]));
  memcpy(t->uv0[d], g_gpu_imm.uv0[src], sizeof(t->uv0[d]));
  memcpy(t->uv1[d], g_gpu_imm.uv1[src], sizeof(t->uv1[d]));
  memcpy(t->nrm[d], g_gpu_imm.nrm[src], sizeof(t->nrm[d]));
}

static void tri(unsigned a, unsigned b, unsigned c)
{
  out_vert(a);
  out_vert(b);
  out_vert(c);
}

static void convert(unsigned *prim_out, unsigned *count_out)
{
  unsigned n = g_gpu_imm.count;
  unsigned i;
  g_gpu_tri.count = 0;
  // The GPU only draws triangles (plus simple point/line prims), so quads,
  // fans, strips, and polygons are split here on the host.

  switch (g_gpu_imm.prim) {
  case GL_QUADS:
    for (i = 0; i + 3u < n; i += 4u) {
      tri(i, i + 1u, i + 2u);
      tri(i, i + 2u, i + 3u);
    }
    *prim_out = GL_TRIANGLES;
    break;
  case GL_QUAD_STRIP:
    for (i = 0; i + 3u < n; i += 2u) {
      tri(i, i + 1u, i + 2u);
      tri(i + 1u, i + 3u, i + 2u);
    }
    *prim_out = GL_TRIANGLES;
    break;
  case GL_TRIANGLE_STRIP:
    for (i = 0; i + 2u < n; i++) {
      if ((i & 1u) == 0u) {
        tri(i, i + 1u, i + 2u);
      } else {
        tri(i + 1u, i, i + 2u);
      }
    }
    *prim_out = GL_TRIANGLES;
    break;
  case GL_TRIANGLE_FAN:
  case GL_POLYGON:
    for (i = 1; i + 1u < n; i++) {
      tri(0, i, i + 1u);
    }
    *prim_out = GL_TRIANGLES;
    break;
  case GL_TRIANGLES:
    for (i = 0; i + 2u < n; i += 3u) {
      tri(i, i + 1u, i + 2u);
    }
    *prim_out = GL_TRIANGLES;
    break;
  case GL_LINES:
  case GL_LINE_STRIP:
  case GL_LINE_LOOP:
  case GL_POINTS:
    for (i = 0; i < n; i++) {
      out_vert(i);
    }
    *prim_out = (unsigned)g_gpu_imm.prim;
    break;
  default:
    *prim_out = GL_TRIANGLES;
    break;
  }
  *count_out = g_gpu_tri.count;
}

void gpu_imm_reset(void)
{
  g_gpu_imm.active = 0;
  g_gpu_imm.count = 0;
  g_gpu_imm.has_color = 0;
  g_gpu_imm.has_tex0 = 0;
  g_gpu_imm.has_tex1 = 0;
  g_gpu_imm.has_normal = 0;
  cur_color[0] = 1.0f;
  cur_color[1] = 1.0f;
  cur_color[2] = 1.0f;
  cur_color[3] = 1.0f;
  cur_uv[0][0] = 0.0f;
  cur_uv[0][1] = 0.0f;
  cur_uv[1][0] = 0.0f;
  cur_uv[1][1] = 0.0f;
  cur_normal[0] = 0.0f;
  cur_normal[1] = 0.0f;
  cur_normal[2] = 1.0f;
}

void gpu_imm_begin(GLenum mode)
{
  if (g_gpu_imm.active) {
    g_gpu_state.error = GL_INVALID_OPERATION;
    return;
  }
  g_gpu_imm.prim = mode;
  g_gpu_imm.count = 0;
  g_gpu_imm.has_color = 0;
  g_gpu_imm.active = 1;
}

void gpu_imm_color(float r, float g, float b, float a)
{
  cur_color[0] = r;
  cur_color[1] = g;
  cur_color[2] = b;
  cur_color[3] = a;
  g_gpu_imm.has_color = 1;
}

void gpu_imm_color_ub(unsigned char r, unsigned char g, unsigned char b, unsigned char a)
{
  gpu_imm_color((float)r / 255.0f, (float)g / 255.0f, (float)b / 255.0f, (float)a / 255.0f);
}

void gpu_imm_texcoord(int unit, float s, float t)
{
  int u = unit & 1;
  cur_uv[u][0] = s;
  cur_uv[u][1] = t;
  if (u == 0) {
    g_gpu_imm.has_tex0 = 1;
  } else {
    g_gpu_imm.has_tex1 = 1;
  }
}

void gpu_imm_normal(float x, float y, float z)
{
  cur_normal[0] = x;
  cur_normal[1] = y;
  cur_normal[2] = z;
  g_gpu_imm.has_normal = 1;
}

void gpu_imm_vertex(float x, float y, float z)
{
  unsigned i;
  if (!g_gpu_imm.active) {
    g_gpu_state.error = GL_INVALID_OPERATION;
    return;
  }
  if (g_gpu_imm.count >= GPU_IMM_MAX_VERTS) {
    g_gpu_state.error = GL_OUT_OF_MEMORY;
    return;
  }
  i = g_gpu_imm.count++;
  g_gpu_imm.pos[i][0] = x;
  g_gpu_imm.pos[i][1] = y;
  g_gpu_imm.pos[i][2] = z;
  g_gpu_imm.col[i][0] = (unsigned char)(cur_color[0] * 255.0f + 0.5f);
  g_gpu_imm.col[i][1] = (unsigned char)(cur_color[1] * 255.0f + 0.5f);
  g_gpu_imm.col[i][2] = (unsigned char)(cur_color[2] * 255.0f + 0.5f);
  g_gpu_imm.col[i][3] = (unsigned char)(cur_color[3] * 255.0f + 0.5f);
  g_gpu_imm.uv0[i][0] = cur_uv[0][0];
  g_gpu_imm.uv0[i][1] = cur_uv[0][1];
  g_gpu_imm.uv1[i][0] = cur_uv[1][0];
  g_gpu_imm.uv1[i][1] = cur_uv[1][1];
  g_gpu_imm.nrm[i][0] = cur_normal[0];
  g_gpu_imm.nrm[i][1] = cur_normal[1];
  g_gpu_imm.nrm[i][2] = cur_normal[2];
}

void gpu_emit_batch(unsigned prim, unsigned count, int has_tex0, int has_tex1, int has_normal)
{
  unsigned bytes_pos = count * 12u;
  unsigned bytes_col = count * 4u;
  unsigned bytes_uv = count * 8u;
  unsigned bytes_nrm = count * 12u;
  unsigned total = bytes_pos + bytes_col + bytes_uv + bytes_uv + bytes_nrm;
  // Every batch goes into its own VBO allocation. Arrays are laid out back
  // to back and described by one VTEX packet before the draw.
  uint32_t base = gpu_cmd_vbo_alloc(total, 1u);
  uint32_t off = 0;
  gpu_vtex vt;
  memset(&vt, 0, sizeof(vt));
  vt.mask = 1u << GPU_ATTR_POS;
  vt.vaddr[GPU_ATTR_POS] = base + off;
  vt.info[GPU_ATTR_POS] = 12u | (GPU_TYPE_F32 << 16) | (3u << 20);
  gpu_cmd_vbo_write(base, off, g_gpu_tri.pos, bytes_pos);
  off += bytes_pos;
  vt.mask |= 1u << GPU_ATTR_COLOR;
  vt.vaddr[GPU_ATTR_COLOR] = base + off;
  vt.info[GPU_ATTR_COLOR] = 4u | (GPU_TYPE_U8 << 16) | (4u << 20);
  gpu_cmd_vbo_write(base, off, g_gpu_tri.col, bytes_col);
  off += bytes_col;
  if (has_tex0) {
    vt.mask |= 1u << GPU_ATTR_TEX0;
    vt.vaddr[GPU_ATTR_TEX0] = base + off;
    vt.info[GPU_ATTR_TEX0] = 8u | (GPU_TYPE_F32 << 16) | (2u << 20);
    gpu_cmd_vbo_write(base, off, g_gpu_tri.uv0, bytes_uv);
  }
  off += bytes_uv;
  if (has_tex1) {
    vt.mask |= 1u << GPU_ATTR_TEX1;
    vt.vaddr[GPU_ATTR_TEX1] = base + off;
    vt.info[GPU_ATTR_TEX1] = 8u | (GPU_TYPE_F32 << 16) | (2u << 20);
    gpu_cmd_vbo_write(base, off, g_gpu_tri.uv1, bytes_uv);
  }
  off += bytes_uv;
  if (has_normal) {
    vt.mask |= 1u << GPU_ATTR_NORMAL;
    vt.vaddr[GPU_ATTR_NORMAL] = base + off;
    vt.info[GPU_ATTR_NORMAL] = 12u | (GPU_TYPE_F32 << 16) | (3u << 20);
    gpu_cmd_vbo_write(base, off, g_gpu_tri.nrm, bytes_nrm);
  }
  gpu_emit_pending();
  gpu_cmd_vtex(&vt);
  gpu_cmd_draw(0, count, prim, (uint16_t)(g_gpu_state.serial & 0xFFFFu));
}

void gpu_imm_end(void)
{
  unsigned prim = 0;
  unsigned count = 0;
  if (!g_gpu_imm.active) {
    g_gpu_state.error = GL_INVALID_OPERATION;
    return;
  }
  g_gpu_imm.active = 0;
  if (g_gpu_imm.count < 2u) {
    g_gpu_imm.count = 0;
    return;
  }
  convert(&prim, &count);
  if (count == 0u || prim == GL_TRIANGLES) {
    if (count >= 3u) {
      gpu_emit_batch(prim, count, g_gpu_imm.has_tex0, g_gpu_imm.has_tex1, g_gpu_imm.has_normal);
    }
  } else {
    gpu_emit_batch(prim, count, g_gpu_imm.has_tex0, g_gpu_imm.has_tex1, g_gpu_imm.has_normal);
  }
  g_gpu_imm.count = 0;
}
