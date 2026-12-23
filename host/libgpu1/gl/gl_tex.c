// Texture object table, pixel format conversion, VBO-backed texture
// storage, sampler encoding, and texture binding state emission.

#include "gpu_gl.h"

#include <stdlib.h>
#include <string.h>

typedef struct {
  int used;
  GLuint name;
  uint32_t vaddr;
  uint32_t size;
  GLsizei w;
  GLsizei h;
  int levels;
  GLenum format;
  GLint min_filter;
  GLint mag_filter;
  GLint wrap_s;
  GLint wrap_t;
  uint32_t level_off[16];
} gpu_texture;

static gpu_texture textures[GPU_MAX_TEXTURES];
static GLuint next_name = 1;
static int bind_dirty = 1;

static void tex_defaults(gpu_texture *t, GLuint name)
{
  memset(t, 0, sizeof(*t));
  t->used = 1;
  t->name = name;
  t->min_filter = GL_NEAREST_MIPMAP_LINEAR;
  t->mag_filter = GL_LINEAR;
  t->wrap_s = GL_REPEAT;
  t->wrap_t = GL_REPEAT;
  t->format = GPU_TEXFMT_RGBA8;
}

void gpu_tex_init(void)
{
  memset(textures, 0, sizeof(textures));
  tex_defaults(&textures[0], 0);
  next_name = 1;
  bind_dirty = 1;
}

static gpu_texture *tex_find(GLuint name)
{
  int i;
  if (name == 0u) {
    return &textures[0];
  }
  for (i = 1; i < GPU_MAX_TEXTURES; i++) {
    if (textures[i].used && textures[i].name == name) {
      return &textures[i];
    }
  }
  return NULL;
}

static gpu_texture *tex_lookup(GLuint name)
{
  gpu_texture *t = tex_find(name);
  int i;
  if (t != NULL) {
    return t;
  }
  for (i = 1; i < GPU_MAX_TEXTURES; i++) {
    if (!textures[i].used) {
      tex_defaults(&textures[i], name);
      return &textures[i];
    }
  }
  g_gpu_state.error = GL_OUT_OF_MEMORY;
  return &textures[0];
}

static int filter_code(GLint f)
{
  switch (f) {
  case GL_NEAREST:
    return (int)GPU_FILTER_NEAREST;
  case GL_LINEAR:
    return (int)GPU_FILTER_LINEAR;
  case GL_NEAREST_MIPMAP_NEAREST:
    return (int)GPU_FILTER_NEAREST_MIPMAP_NEAREST;
  case GL_LINEAR_MIPMAP_NEAREST:
    return (int)GPU_FILTER_LINEAR_MIPMAP_NEAREST;
  case GL_NEAREST_MIPMAP_LINEAR:
    return (int)GPU_FILTER_NEAREST_MIPMAP_LINEAR;
  case GL_LINEAR_MIPMAP_LINEAR:
    return (int)GPU_FILTER_LINEAR_MIPMAP_LINEAR;
  default:
    return (int)GPU_FILTER_NEAREST;
  }
}

static int wrap_code(GLint w)
{
  switch (w) {
  case GL_CLAMP:
    return (int)GPU_WRAP_CLAMP;
  case GL_CLAMP_TO_EDGE:
    return (int)GPU_WRAP_CLAMP_TO_EDGE;
  default:
    return (int)GPU_WRAP_REPEAT;
  }
}

static uint32_t tex_sampler(const gpu_texture *t)
{
  uint32_t v = 0;
  // Pack filters into nibbles and wrap modes into two-bit fields, matching
  // the shifts in gpu_pkg.sv.
  v |= ((uint32_t)filter_code(t->min_filter) & GPU_SAMP_MIN_MASK) << GPU_SAMP_MIN_SHIFT;
  v |= ((uint32_t)filter_code(t->mag_filter) & GPU_SAMP_MAG_MASK) << GPU_SAMP_MAG_SHIFT;
  v |= ((uint32_t)wrap_code(t->wrap_s) & GPU_SAMP_WS_MASK) << GPU_SAMP_WS_SHIFT;
  v |= ((uint32_t)wrap_code(t->wrap_t) & GPU_SAMP_WT_MASK) << GPU_SAMP_WT_SHIFT;
  return v;
}

static void tex_emit(const gpu_texture *t)
{
  if (t->vaddr == 0u) {
    return;
  }
  gpu_cmd_texdef(t->vaddr, t->vaddr, (uint32_t)t->w, (uint32_t)t->h,
                 (uint32_t)t->levels, GPU_TEXFMT_RGBA8, tex_sampler(t));
}

void gpu_tex_emit_bindings(void)
{
  int unit;
  if (!bind_dirty) {
    return;
  }
  for (unit = 0; unit < 2; unit++) {
    GLuint name = g_gpu_state.tex_bound[unit];
    uint32_t vaddr = 0;
    if (name != 0u) {
      gpu_texture *t = tex_find(name);
      if (t != NULL) {
        vaddr = t->vaddr;
      }
    }
    gpu_cmd_state((uint16_t)(GPU_ST_TEXBIND_0 + unit), vaddr);
  }
  bind_dirty = 0;
}

static int level_count(GLsizei w, GLsizei h)
{
  GLsizei m = w > h ? w : h;
  int n = 1;
  while (m > 1) {
    m >>= 1;
    n++;
  }
  if (n > 16) {
    n = 16;
  }
  return n;
}

static uint32_t chain_bytes(GLsizei w, GLsizei h, int levels)
{
  uint32_t total = 0;
  int i;
  for (i = 0; i < levels; i++) {
    GLsizei wl = w >> i;
    GLsizei hl = h >> i;
    if (wl < 1) {
      wl = 1;
    }
    if (hl < 1) {
      hl = 1;
    }
    total += (uint32_t)wl * (uint32_t)hl * 4u;
  }
  return total;
}

static int is_pot(GLsizei v)
{
  return v > 0 && (v & (v - 1)) == 0;
}

static int src_bpp(GLenum format, GLenum type)
{
  if (type == GL_UNSIGNED_BYTE) {
    switch (format) {
    case GL_RGBA:
    case GL_BGRA:
      return 4;
    case GL_RGB:
    case GL_BGR:
      return 3;
    case GL_LUMINANCE_ALPHA:
      return 2;
    case GL_LUMINANCE:
    case GL_ALPHA:
      return 1;
    default:
      return -1;
    }
  }
  if (type == GL_UNSIGNED_SHORT_5_6_5 || type == GL_UNSIGNED_SHORT_4_4_4_4 ||
      type == GL_UNSIGNED_SHORT_5_5_5_1) {
    if (format == GL_RGB || format == GL_RGBA || format == GL_BGRA) {
      return 2;
    }
  }
  return -1;
}

static unsigned expand5(unsigned v)
{
  return (v << 3) | (v >> 2);
}

static unsigned expand6(unsigned v)
{
  return (v << 2) | (v >> 4);
}

static void pix_ubyte(unsigned char *d, const unsigned char *s, GLenum format)
{
  switch (format) {
  case GL_RGBA:
    d[0] = s[0];
    d[1] = s[1];
    d[2] = s[2];
    d[3] = s[3];
    break;
  case GL_BGRA:
    d[0] = s[2];
    d[1] = s[1];
    d[2] = s[0];
    d[3] = s[3];
    break;
  case GL_RGB:
    d[0] = s[0];
    d[1] = s[1];
    d[2] = s[2];
    d[3] = 255;
    break;
  case GL_BGR:
    d[0] = s[2];
    d[1] = s[1];
    d[2] = s[0];
    d[3] = 255;
    break;
  case GL_LUMINANCE:
    d[0] = s[0];
    d[1] = s[0];
    d[2] = s[0];
    d[3] = 255;
    break;
  case GL_ALPHA:
    d[0] = 0;
    d[1] = 0;
    d[2] = 0;
    d[3] = s[0];
    break;
  case GL_LUMINANCE_ALPHA:
    d[0] = s[0];
    d[1] = s[0];
    d[2] = s[0];
    d[3] = s[1];
    break;
  default:
    break;
  }
}

static void pix_packed16(unsigned char *d, const unsigned char *s, GLenum format, GLenum type)
{
  uint16_t v;
  unsigned r;
  unsigned g;
  unsigned b;
  unsigned a;
  memcpy(&v, s, 2);
  if (type == GL_UNSIGNED_SHORT_5_6_5) {
    r = expand5((v >> 11) & 0x1Fu);
    g = expand6((v >> 5) & 0x3Fu);
    b = expand5(v & 0x1Fu);
    a = 255u;
  } else if (type == GL_UNSIGNED_SHORT_4_4_4_4) {
    r = ((v >> 12) & 0xFu) * 17u;
    g = ((v >> 8) & 0xFu) * 17u;
    b = ((v >> 4) & 0xFu) * 17u;
    a = (v & 0xFu) * 17u;
  } else {
    r = expand5((v >> 11) & 0x1Fu);
    g = expand6((v >> 6) & 0x1Fu);
    b = expand5((v >> 1) & 0x1Fu);
    a = (v & 1u) ? 255u : 0u;
  }
  if (format == GL_BGRA) {
    d[0] = (unsigned char)b;
    d[1] = (unsigned char)g;
    d[2] = (unsigned char)r;
  } else {
    d[0] = (unsigned char)r;
    d[1] = (unsigned char)g;
    d[2] = (unsigned char)b;
  }
  d[3] = (unsigned char)a;
}

static int decode_rows(unsigned char *dst, const unsigned char *src, GLsizei w, GLsizei h,
                       GLenum format, GLenum type, GLint align)
{
  int bpp = src_bpp(format, type);
  size_t row;
  GLsizei x;
  GLsizei y;
  if (bpp <= 0) {
    return -1;
  }
  row = (size_t)w * (size_t)bpp;
  row = (row + (size_t)align - 1u) & ~((size_t)align - 1u);
  for (y = 0; y < h; y++) {
    const unsigned char *line = src + (size_t)y * row;
    unsigned char *out = dst + (size_t)y * (size_t)w * 4u;
    for (x = 0; x < w; x++) {
      if (type == GL_UNSIGNED_BYTE) {
        pix_ubyte(out + (size_t)x * 4u, line + (size_t)x * (size_t)bpp, format);
      } else {
        pix_packed16(out + (size_t)x * 4u, line + (size_t)x * 2u, format, type);
      }
    }
  }
  return 0;
}

void glGenTextures(GLsizei n, GLuint *names)
{
  GLsizei i;
  if (n < 0 || names == NULL) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  for (i = 0; i < n; i++) {
    names[i] = next_name++;
  }
}

void glDeleteTextures(GLsizei n, const GLuint *names)
{
  GLsizei i;
  int u;
  if (n < 0 || names == NULL) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  for (i = 0; i < n; i++) {
    gpu_texture *t;
    if (names[i] == 0u) {
      continue;
    }
    t = tex_find(names[i]);
    if (t != NULL && t != &textures[0]) {
      t->used = 0;
    }
    for (u = 0; u < 2; u++) {
      if (g_gpu_state.tex_bound[u] == names[i]) {
        g_gpu_state.tex_bound[u] = 0;
        bind_dirty = 1;
      }
    }
  }
}

void glBindTexture(GLenum target, GLuint name)
{
  int unit;
  if (target != GL_TEXTURE_2D) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  tex_lookup(name);
  unit = g_gpu_state.active_unit & 1;
  g_gpu_state.tex_bound[unit] = name;
  bind_dirty = 1;
}

void glTexParameteri(GLenum target, GLenum pname, GLint param)
{
  int unit;
  gpu_texture *t;
  if (target != GL_TEXTURE_2D) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  unit = g_gpu_state.active_unit & 1;
  t = tex_find(g_gpu_state.tex_bound[unit]);
  if (t == NULL) {
    return;
  }
  switch (pname) {
  case GL_TEXTURE_MIN_FILTER:
    t->min_filter = param;
    break;
  case GL_TEXTURE_MAG_FILTER:
    t->mag_filter = param;
    break;
  case GL_TEXTURE_WRAP_S:
    t->wrap_s = param;
    break;
  case GL_TEXTURE_WRAP_T:
    t->wrap_t = param;
    break;
  default:
    return;
  }
  tex_emit(t);
}

void glTexParameterf(GLenum target, GLenum pname, GLfloat param)
{
  glTexParameteri(target, pname, (GLint)param);
}

void glTexImage2D(GLenum target, GLint level, GLint internalformat, GLsizei width,
                  GLsizei height, GLint border, GLenum format, GLenum type,
                  const GLvoid *pixels)
{
  int unit;
  gpu_texture *t;
  GLsizei wl;
  GLsizei hl;
  unsigned char *rgba;
  uint32_t bytes;
  (void)internalformat;
  if (target != GL_TEXTURE_2D) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  if (width <= 0 || height <= 0 || border != 0 || level < 0 || level >= 16) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  if (!is_pot(width) || !is_pot(height) || width > 1024 || height > 1024) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  unit = g_gpu_state.active_unit & 1;
  t = tex_find(g_gpu_state.tex_bound[unit]);
  if (t == NULL) {
    return;
  }
  if (level == 0) {
    int levels = level_count(width, height);
    uint32_t size = chain_bytes(width, height, levels);
    uint32_t off = 0;
    int i;
    t->vaddr = gpu_cmd_vbo_alloc(size, 2u);
    t->size = size;
    t->w = width;
    t->h = height;
    t->levels = levels;
    t->format = GPU_TEXFMT_RGBA8;
    for (i = 0; i < levels; i++) {
      GLsizei wi = width >> i;
      GLsizei hi = height >> i;
      if (wi < 1) {
        wi = 1;
      }
      if (hi < 1) {
        hi = 1;
      }
      t->level_off[i] = off;
      off += (uint32_t)wi * (uint32_t)hi * 4u;
    }
    bind_dirty = 1;
    tex_emit(t);
  } else if (t->vaddr == 0u) {
    g_gpu_state.error = GL_INVALID_OPERATION;
    return;
  }
  if (level >= t->levels) {
    return;
  }
  if (pixels == NULL) {
    return;
  }
  wl = width >> level;
  hl = height >> level;
  if (wl < 1) {
    wl = 1;
  }
  if (hl < 1) {
    hl = 1;
  }
  bytes = (uint32_t)wl * (uint32_t)hl * 4u;
  rgba = (unsigned char *)malloc(bytes);
  if (rgba == NULL) {
    g_gpu_state.error = GL_OUT_OF_MEMORY;
    return;
  }
  if (decode_rows(rgba, (const unsigned char *)pixels, wl, hl, format, type,
                  g_gpu_state.unpack_alignment) != 0) {
    free(rgba);
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  gpu_cmd_vbo_write(t->vaddr, t->level_off[level], rgba, bytes);
  free(rgba);
}

void glTexSubImage2D(GLenum target, GLint level, GLint xoffset, GLint yoffset,
                     GLsizei width, GLsizei height, GLenum format, GLenum type,
                     const GLvoid *pixels)
{
  int unit;
  gpu_texture *t;
  GLsizei wl;
  GLsizei hl;
  GLint bpp;
  size_t stride;
  unsigned char *row;
  GLsizei y;
  if (target != GL_TEXTURE_2D) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  if (width <= 0 || height <= 0 || level < 0 || level >= 16 || pixels == NULL) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  unit = g_gpu_state.active_unit & 1;
  t = tex_find(g_gpu_state.tex_bound[unit]);
  if (t == NULL || t->vaddr == 0u || level >= t->levels) {
    g_gpu_state.error = GL_INVALID_OPERATION;
    return;
  }
  wl = t->w >> level;
  hl = t->h >> level;
  if (wl < 1) {
    wl = 1;
  }
  if (hl < 1) {
    hl = 1;
  }
  if (xoffset < 0 || yoffset < 0 || xoffset + width > wl || yoffset + height > hl) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  bpp = src_bpp(format, type);
  if (bpp <= 0) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  stride = (size_t)width * (size_t)bpp;
  stride = (stride + (size_t)g_gpu_state.unpack_alignment - 1u) &
           ~((size_t)g_gpu_state.unpack_alignment - 1u);
  row = (unsigned char *)malloc((size_t)width * 4u);
  if (row == NULL) {
    g_gpu_state.error = GL_OUT_OF_MEMORY;
    return;
  }
  for (y = 0; y < height; y++) {
    const unsigned char *src = (const unsigned char *)pixels + (size_t)y * stride;
    uint32_t dst_off = t->level_off[level] +
                       ((uint32_t)(yoffset + y) * (uint32_t)wl + (uint32_t)xoffset) * 4u;
    if (decode_rows(row, src, width, 1, format, type, g_gpu_state.unpack_alignment) != 0) {
      g_gpu_state.error = GL_INVALID_ENUM;
      break;
    }
    gpu_cmd_vbo_write(t->vaddr, dst_off, row, (uint32_t)width * 4u);
  }
  free(row);
}

void glPixelStorei(GLenum pname, GLint param)
{
  if (pname == GL_UNPACK_ALIGNMENT) {
    if (param == 1 || param == 2 || param == 4 || param == 8) {
      g_gpu_state.unpack_alignment = param;
    } else {
      g_gpu_state.error = GL_INVALID_VALUE;
    }
  }
}
