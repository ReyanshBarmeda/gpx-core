// GL entry point implementations for state, queries, matrices, fog,
// stencil, texture environment, texgen, and multitexture dispatch.
// The advertised extension string only lists features wired to RTL.

#include "gpu_gl.h"

#include <math.h>
#include <string.h>

static const char *const gpu_vendor = "gpx-core";
static const char *const gpu_renderer = "gpx-core fixed function";
static const char *const gpu_version = "1.5.0";
static const char *const gpu_extensions = "GL_ARB_multitexture GL_ARB_texture_env_combine GL_ARB_vertex_buffer_object";

static uint32_t fence_seq;

void gpx_gl_init(void)
{
  gpu_cmd_init();
  gpu_state_init();
  gpu_imm_reset();
  gpu_tex_init();
  gpu_array_init();
  fence_seq = 0;
}

void gpx_present(void)
{
  gpu_emit_pending();
  fence_seq++;
  gpu_cmd_present(0, 0);
  gpu_cmd_fence(fence_seq);
}

GLenum glGetError(void)
{
  GLenum e = g_gpu_state.error;
  g_gpu_state.error = GL_NO_ERROR;
  return e;
}

const GLubyte *glGetString(GLenum name)
{
  switch (name) {
  case GL_VENDOR:
    return (const GLubyte *)gpu_vendor;
  case GL_RENDERER:
    return (const GLubyte *)gpu_renderer;
  case GL_VERSION:
    return (const GLubyte *)gpu_version;
  case GL_EXTENSIONS:
    return (const GLubyte *)gpu_extensions;
  default:
    g_gpu_state.error = GL_INVALID_ENUM;
    return NULL;
  }
}

void glGetIntegerv(GLenum pname, GLint *params)
{
  if (params == NULL) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  switch (pname) {
  case GL_MAX_TEXTURE_SIZE:
    params[0] = 1024;
    break;
  case GL_MAX_TEXTURE_UNITS:
    params[0] = 2;
    break;
  case GL_MAX_LIGHTS:
    params[0] = 0;
    break;
  case GL_MAX_MODELVIEW_STACK_DEPTH:
    params[0] = GPU_MAT_STACK_DEPTH;
    break;
  case GL_MAX_PROJECTION_STACK_DEPTH:
    params[0] = GPU_MAT_STACK_DEPTH;
    break;
  case GL_MAX_TEXTURE_STACK_DEPTH:
    params[0] = GPU_MAT_STACK_DEPTH;
    break;
  case GL_VIEWPORT:
    params[0] = g_gpu_state.viewport[0];
    params[1] = g_gpu_state.viewport[1];
    params[2] = g_gpu_state.viewport[2];
    params[3] = g_gpu_state.viewport[3];
    break;
  case GL_SCISSOR_BOX:
    params[0] = g_gpu_state.scissor[0];
    params[1] = g_gpu_state.scissor[1];
    params[2] = g_gpu_state.scissor[2];
    params[3] = g_gpu_state.scissor[3];
    break;
  case GL_MATRIX_MODE:
    params[0] = (GLint)g_gpu_state.matrix_mode;
    break;
  case GL_TEXTURE_BINDING_2D:
    params[0] = (GLint)g_gpu_state.tex_bound[g_gpu_state.active_unit & 1];
    break;
  case GL_DEPTH_FUNC:
    params[0] = (GLint)g_gpu_state.depth_func;
    break;
  case GL_BLEND_SRC:
    params[0] = (GLint)g_gpu_state.blend_src;
    break;
  case GL_BLEND_DST:
    params[0] = (GLint)g_gpu_state.blend_dst;
    break;
  case GL_FOG_MODE:
    params[0] = (GLint)g_gpu_state.fog_mode;
    break;
  case GL_ALPHA_TEST_FUNC:
    params[0] = (GLint)g_gpu_state.alpha_func;
    break;
  case GL_STENCIL_FUNC:
    params[0] = (GLint)g_gpu_state.stencil_func;
    break;
  case GL_STENCIL_REF:
    params[0] = (GLint)g_gpu_state.stencil_ref;
    break;
  case GL_STENCIL_VALUE_MASK:
    params[0] = (GLint)g_gpu_state.stencil_mask;
    break;
  case GL_STENCIL_FAIL:
    params[0] = (GLint)g_gpu_state.stencil_fail;
    break;
  case GL_STENCIL_PASS_DEPTH_FAIL:
    params[0] = (GLint)g_gpu_state.stencil_zfail;
    break;
  case GL_STENCIL_PASS_DEPTH_PASS:
    params[0] = (GLint)g_gpu_state.stencil_zpass;
    break;
  case GL_STENCIL_WRITEMASK:
    params[0] = (GLint)g_gpu_state.stencil_wmask;
    break;
  case GL_STENCIL_CLEAR_VALUE:
    params[0] = (GLint)g_gpu_state.clear_stencil;
    break;
  case GL_TEXTURE_ENV_MODE:
    params[0] = (GLint)g_gpu_state.texenv_mode[g_gpu_state.active_unit & 1];
    break;
  case GL_TEXTURE_ENV_COLOR:
    params[0] = (GLint)(g_gpu_state.texenv_color[g_gpu_state.active_unit & 1][0] * 255.0f);
    params[1] = (GLint)(g_gpu_state.texenv_color[g_gpu_state.active_unit & 1][1] * 255.0f);
    params[2] = (GLint)(g_gpu_state.texenv_color[g_gpu_state.active_unit & 1][2] * 255.0f);
    params[3] = (GLint)(g_gpu_state.texenv_color[g_gpu_state.active_unit & 1][3] * 255.0f);
    break;
  case GL_COMBINE_RGB:
    params[0] = (GLint)g_gpu_state.combine_rgb[g_gpu_state.active_unit & 1];
    break;
  case GL_COMBINE_ALPHA:
    params[0] = (GLint)g_gpu_state.combine_alpha[g_gpu_state.active_unit & 1];
    break;
  case GL_RGB_SCALE:
    params[0] = (GLint)g_gpu_state.rgb_scale[g_gpu_state.active_unit & 1];
    break;
  case GL_ALPHA_SCALE:
    params[0] = (GLint)g_gpu_state.alpha_scale[g_gpu_state.active_unit & 1];
    break;
  case GL_TEXTURE_GEN_MODE:
    params[0] = (GLint)g_gpu_state.texgen_mode[g_gpu_state.active_unit & 1];
    break;
  default:
    params[0] = 0;
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  }
}

void glGetFloatv(GLenum pname, GLfloat *params)
{
  if (params == NULL) {
    g_gpu_state.error = GL_INVALID_VALUE;
    return;
  }
  switch (pname) {
  case GL_DEPTH_RANGE:
    params[0] = g_gpu_state.depth_range[0];
    params[1] = g_gpu_state.depth_range[1];
    break;
  case GL_FOG_COLOR:
    memcpy(params, g_gpu_state.fog_color, sizeof(g_gpu_state.fog_color));
    break;
  case GL_COLOR_CLEAR_VALUE:
    memcpy(params, g_gpu_state.clear_color, sizeof(g_gpu_state.clear_color));
    break;
  case GL_DEPTH_CLEAR_VALUE:
    params[0] = g_gpu_state.clear_depth;
    break;
  case GL_FOG_MODE:
    params[0] = (GLfloat)g_gpu_state.fog_mode;
    break;
  case GL_FOG_START:
    params[0] = g_gpu_state.fog_start;
    break;
  case GL_FOG_END:
    params[0] = g_gpu_state.fog_end;
    break;
  case GL_FOG_DENSITY:
    params[0] = g_gpu_state.fog_density;
    break;
  case GL_ALPHA_TEST_REF:
    params[0] = g_gpu_state.alpha_ref;
    break;
  case GL_TEXTURE_ENV_COLOR:
    memcpy(params, g_gpu_state.texenv_color[g_gpu_state.active_unit & 1],
           sizeof(g_gpu_state.texenv_color[0]));
    break;
  case GL_RGB_SCALE:
    params[0] = g_gpu_state.rgb_scale[g_gpu_state.active_unit & 1];
    break;
  case GL_ALPHA_SCALE:
    params[0] = g_gpu_state.alpha_scale[g_gpu_state.active_unit & 1];
    break;
  default:
    params[0] = 0.0f;
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  }
}

GLboolean glIsEnabled(GLenum cap)
{
  switch (cap) {
  case GL_BLEND:
    return g_gpu_state.blend;
  case GL_DEPTH_TEST:
    return g_gpu_state.depth_test;
  case GL_CULL_FACE:
    return g_gpu_state.cull;
  case GL_ALPHA_TEST:
    return g_gpu_state.alpha_test;
  case GL_SCISSOR_TEST:
    return g_gpu_state.scissor_test;
  case GL_STENCIL_TEST:
    return g_gpu_state.stencil_test;
  case GL_FOG:
    return g_gpu_state.fog;
  case GL_TEXTURE_2D:
    return g_gpu_state.tex2d[g_gpu_state.active_unit & 1];
  case GL_TEXTURE_GEN_S:
  case GL_TEXTURE_GEN_T:
    return g_gpu_state.texgen_enable[g_gpu_state.active_unit & 1];
  case GL_POLYGON_OFFSET_FILL:
    return g_gpu_state.poly_offset;
  default:
    return GL_FALSE;
  }
}

void glEnable(GLenum cap)
{
  gpu_state_enable(cap, 1);
}

void glDisable(GLenum cap)
{
  gpu_state_enable(cap, 0);
}

void glClearColor(GLclampf r, GLclampf g, GLclampf b, GLclampf a)
{
  g_gpu_state.clear_color[0] = r;
  g_gpu_state.clear_color[1] = g;
  g_gpu_state.clear_color[2] = b;
  g_gpu_state.clear_color[3] = a;
}

void glClearDepth(GLclampd depth)
{
  g_gpu_state.clear_depth = (GLfloat)depth;
}

void glClearStencil(GLint s)
{
  g_gpu_state.clear_stencil = (GLuint)s;
}

void glClear(GLbitfield mask)
{
  gpu_cmd_clear((uint32_t)mask, g_gpu_state.clear_color, g_gpu_state.clear_depth,
                g_gpu_state.clear_stencil);
}

void glViewport(GLint x, GLint y, GLsizei w, GLsizei h)
{
  g_gpu_state.viewport[0] = x;
  g_gpu_state.viewport[1] = y;
  g_gpu_state.viewport[2] = w;
  g_gpu_state.viewport[3] = h;
  gpu_state_int4(GPU_ST_VIEWPORT, g_gpu_state.viewport);
}

void glScissor(GLint x, GLint y, GLsizei w, GLsizei h)
{
  g_gpu_state.scissor[0] = x;
  g_gpu_state.scissor[1] = y;
  g_gpu_state.scissor[2] = w;
  g_gpu_state.scissor[3] = h;
  gpu_state_int4(GPU_ST_SCISSOR_BOX, g_gpu_state.scissor);
}

void glMatrixMode(GLenum mode)
{
  if (mode != GL_MODELVIEW && mode != GL_PROJECTION && mode != GL_TEXTURE) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  g_gpu_state.matrix_mode = mode;
}

void glLoadIdentity(void)
{
  gpu_mat_identity(gpu_matrix_current());
  gpu_matrix_touch();
}

void glLoadMatrixf(const GLfloat *m)
{
  gpu_matrix_set(gpu_matrix_current(), m);
  gpu_matrix_touch();
}

void glMultMatrixf(const GLfloat *m)
{
  gpu_mat_mul(gpu_matrix_current(), gpu_matrix_current(), m);
  gpu_matrix_touch();
}

void glTranslatef(GLfloat x, GLfloat y, GLfloat z)
{
  gpu_matrix_translate(x, y, z);
}

void glScalef(GLfloat x, GLfloat y, GLfloat z)
{
  gpu_matrix_scale(x, y, z);
}

void glRotatef(GLfloat angle, GLfloat x, GLfloat y, GLfloat z)
{
  float r[16];
  float len = sqrtf(x * x + y * y + z * z);
  float c;
  float s;
  if (len == 0.0f) {
    return;
  }
  x /= len;
  y /= len;
  z /= len;
  c = cosf(angle * 3.14159265358979323846f / 180.0f);
  s = sinf(angle * 3.14159265358979323846f / 180.0f);
  gpu_mat_identity(r);
  r[0] = x * x * (1.0f - c) + c;
  r[1] = y * x * (1.0f - c) + z * s;
  r[2] = x * z * (1.0f - c) - y * s;
  r[4] = x * y * (1.0f - c) - z * s;
  r[5] = y * y * (1.0f - c) + c;
  r[6] = y * z * (1.0f - c) + x * s;
  r[8] = x * z * (1.0f - c) + y * s;
  r[9] = y * z * (1.0f - c) - x * s;
  r[10] = z * z * (1.0f - c) + c;
  gpu_mat_mul(gpu_matrix_current(), gpu_matrix_current(), r);
  gpu_matrix_touch();
}

void glPushMatrix(void)
{
  gpu_stack_push();
}

void glPopMatrix(void)
{
  gpu_stack_pop();
}

void glBegin(GLenum mode)
{
  gpu_imm_begin(mode);
}

void glEnd(void)
{
  gpu_imm_end();
}

void glVertex2f(GLfloat x, GLfloat y)
{
  gpu_imm_vertex(x, y, 0.0f);
}

void glVertex3f(GLfloat x, GLfloat y, GLfloat z)
{
  gpu_imm_vertex(x, y, z);
}

void glVertex3fv(const GLfloat *v)
{
  gpu_imm_vertex(v[0], v[1], v[2]);
}

void glVertex4f(GLfloat x, GLfloat y, GLfloat z, GLfloat w)
{
  (void)w;
  gpu_imm_vertex(x, y, z);
}

void glColor3f(GLfloat r, GLfloat g, GLfloat b)
{
  gpu_imm_color(r, g, b, 1.0f);
}

void glColor4f(GLfloat r, GLfloat g, GLfloat b, GLfloat a)
{
  gpu_imm_color(r, g, b, a);
}

void glColor4ub(GLubyte r, GLubyte g, GLubyte b, GLubyte a)
{
  gpu_imm_color_ub(r, g, b, a);
}

void glColor4ubv(const GLubyte *v)
{
  gpu_imm_color_ub(v[0], v[1], v[2], v[3]);
}

void glTexCoord2f(GLfloat s, GLfloat t)
{
  gpu_imm_texcoord(g_gpu_state.active_unit, s, t);
}

void glTexCoord2fv(const GLfloat *v)
{
  gpu_imm_texcoord(g_gpu_state.active_unit, v[0], v[1]);
}

void glTexCoord3f(GLfloat s, GLfloat t, GLfloat r)
{
  (void)r;
  gpu_imm_texcoord(g_gpu_state.active_unit, s, t);
}

void glNormal3f(GLfloat x, GLfloat y, GLfloat z)
{
  gpu_imm_normal(x, y, z);
}

void glNormal3fv(const GLfloat *v)
{
  gpu_imm_normal(v[0], v[1], v[2]);
}

void glBlendFunc(GLenum src, GLenum dst)
{
  g_gpu_state.blend_src = src;
  g_gpu_state.blend_dst = dst;
  gpu_cmd_state(GPU_ST_BLEND_SRC, (uint32_t)src);
  gpu_cmd_state(GPU_ST_BLEND_DST, (uint32_t)dst);
}

void glDepthFunc(GLenum func)
{
  g_gpu_state.depth_func = func;
  gpu_cmd_state(GPU_ST_DEPTH_FUNC, (uint32_t)func);
}

void glDepthMask(GLboolean flag)
{
  g_gpu_state.depth_mask = flag ? GL_TRUE : GL_FALSE;
  gpu_cmd_state(GPU_ST_DEPTH_MASK, flag ? 1u : 0u);
}

void glCullFace(GLenum mode)
{
  g_gpu_state.cull_mode = mode;
  gpu_cmd_state(GPU_ST_CULL_MODE, (uint32_t)mode);
}

void glFrontFace(GLenum mode)
{
  g_gpu_state.front_face = mode;
  gpu_cmd_state(GPU_ST_FRONT_FACE, (uint32_t)mode);
}

void glShadeModel(GLenum mode)
{
  g_gpu_state.shade_model = mode;
  gpu_cmd_state(GPU_ST_SHADE_MODEL, (uint32_t)mode);
}

void glAlphaFunc(GLenum func, GLclampf ref)
{
  uint32_t bits;
  g_gpu_state.alpha_func = func;
  g_gpu_state.alpha_ref = ref;
  gpu_cmd_state(GPU_ST_ALPHA_FUNC, (uint32_t)func);
  memcpy(&bits, &ref, 4);
  gpu_cmd_state(GPU_ST_ALPHA_REF, bits);
}

void glColorMask(GLboolean r, GLboolean g, GLboolean b, GLboolean a)
{
  uint32_t v[4];
  g_gpu_state.color_mask[0] = r ? GL_TRUE : GL_FALSE;
  g_gpu_state.color_mask[1] = g ? GL_TRUE : GL_FALSE;
  g_gpu_state.color_mask[2] = b ? GL_TRUE : GL_FALSE;
  g_gpu_state.color_mask[3] = a ? GL_TRUE : GL_FALSE;
  v[0] = r ? 1u : 0u;
  v[1] = g ? 1u : 0u;
  v[2] = b ? 1u : 0u;
  v[3] = a ? 1u : 0u;
  gpu_cmd_state_n(GPU_ST_COLOR_MASK, v, 4u);
}

void glDepthRange(GLclampd near_val, GLclampd far_val)
{
  g_gpu_state.depth_range[0] = (GLfloat)near_val;
  g_gpu_state.depth_range[1] = (GLfloat)far_val;
  gpu_state_float2(GPU_ST_DEPTH_RANGE, (GLfloat)near_val, (GLfloat)far_val);
}

void glPolygonOffset(GLfloat factor, GLfloat units)
{
  g_gpu_state.poly_factor = factor;
  g_gpu_state.poly_units = units;
  gpu_state_float2(GPU_ST_POLY_FACTOR, factor, units);
}

void glLineWidth(GLfloat w)
{
  (void)w;
}

void glPointSize(GLfloat s)
{
  (void)s;
}

void glPolygonMode(GLenum face, GLenum mode)
{
  (void)face;
  (void)mode;
}

void glHint(GLenum target, GLenum mode)
{
  (void)target;
  (void)mode;
}

void glStencilFunc(GLenum func, GLint ref, GLuint mask)
{
  GLuint clamped = (ref < 0) ? 0u : (ref > 255) ? 255u : (GLuint)ref;
  g_gpu_state.stencil_func = func;
  g_gpu_state.stencil_ref = clamped;
  g_gpu_state.stencil_mask = mask;
  gpu_cmd_state(GPU_ST_STENCIL_FUNC, (uint32_t)func);
  gpu_cmd_state(GPU_ST_STENCIL_REF, clamped);
  gpu_cmd_state(GPU_ST_STENCIL_MASK, mask);
}

void glStencilOp(GLenum fail, GLenum zfail, GLenum zpass)
{
  g_gpu_state.stencil_fail = fail;
  g_gpu_state.stencil_zfail = zfail;
  g_gpu_state.stencil_zpass = zpass;
  gpu_state_enum3(GPU_ST_STENCIL_OPS, fail, zfail, zpass);
}

void glStencilMask(GLuint mask)
{
  g_gpu_state.stencil_wmask = mask;
  gpu_cmd_state(GPU_ST_STENCIL_WMASK, mask);
}

void glFogf(GLenum pname, GLfloat param)
{
  switch (pname) {
  case GL_FOG_MODE:
    g_gpu_state.fog_mode = (GLenum)param;
    gpu_cmd_state(GPU_ST_FOG_MODE, (uint32_t)param);
    break;
  case GL_FOG_DENSITY:
    g_gpu_state.fog_density = param;
    gpu_state_float(GPU_ST_FOG_DENSITY, param);
    break;
  case GL_FOG_START:
    g_gpu_state.fog_start = param;
    gpu_state_float2(GPU_ST_FOG_RANGE, g_gpu_state.fog_start, g_gpu_state.fog_end);
    break;
  case GL_FOG_END:
    g_gpu_state.fog_end = param;
    gpu_state_float2(GPU_ST_FOG_RANGE, g_gpu_state.fog_start, g_gpu_state.fog_end);
    break;
  default:
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  }
}

void glFogi(GLenum pname, GLint param)
{
  if (pname == GL_FOG_MODE) {
    g_gpu_state.fog_mode = (GLenum)param;
    gpu_cmd_state(GPU_ST_FOG_MODE, (uint32_t)param);
    return;
  }
  glFogf(pname, (GLfloat)param);
}

void glFogfv(GLenum pname, const GLfloat *params)
{
  if (pname == GL_FOG_COLOR) {
    memcpy(g_gpu_state.fog_color, params, sizeof(g_gpu_state.fog_color));
    gpu_state_float4(GPU_ST_FOG_COLOR, params);
  } else {
    glFogf(pname, params[0]);
  }
}

void glTexEnvi(GLenum target, GLenum pname, GLint param)
{
  int unit = g_gpu_state.active_unit & 1;
  if (target != GL_TEXTURE_ENV && target != (GLenum)(GL_TEXTURE0 + unit)) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  switch (pname) {
  case GL_TEXTURE_ENV_MODE:
    if (param != (GLint)GL_ADD && param != (GLint)GL_MODULATE &&
        param != (GLint)GL_DECAL && param != (GLint)GL_REPLACE &&
        param != (GLint)GL_COMBINE) {
      g_gpu_state.error = GL_INVALID_ENUM;
      return;
    }
    g_gpu_state.texenv_mode[unit] = (GLenum)param;
    gpu_cmd_state((uint16_t)(GPU_ST_TEXENV_0 + unit), (uint32_t)param);
    break;
  case GL_COMBINE_RGB:
    if (param != (GLint)GL_REPLACE && param != (GLint)GL_MODULATE &&
        param != (GLint)GL_ADD && param != (GLint)GL_ADD_SIGNED &&
        param != (GLint)GL_INTERPOLATE && param != (GLint)GL_SUBTRACT) {
      g_gpu_state.error = GL_INVALID_ENUM;
      return;
    }
    g_gpu_state.combine_rgb[unit] = (GLenum)param;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_MODE_0 + unit * 6),
                  ((uint32_t)param & 0xFFu) |
                  ((uint32_t)g_gpu_state.combine_alpha[unit] << 8));
    break;
  case GL_COMBINE_ALPHA:
    if (param != (GLint)GL_REPLACE && param != (GLint)GL_MODULATE &&
        param != (GLint)GL_ADD && param != (GLint)GL_ADD_SIGNED &&
        param != (GLint)GL_INTERPOLATE && param != (GLint)GL_SUBTRACT) {
      g_gpu_state.error = GL_INVALID_ENUM;
      return;
    }
    g_gpu_state.combine_alpha[unit] = (GLenum)param;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_MODE_0 + unit * 6),
                  ((uint32_t)g_gpu_state.combine_rgb[unit] & 0xFFu) |
                  ((uint32_t)param << 8));
    break;
  case GL_SOURCE0_RGB:
  case GL_SOURCE1_RGB:
  case GL_SOURCE2_RGB:
  case GL_SOURCE0_ALPHA:
  case GL_SOURCE1_ALPHA:
  case GL_SOURCE2_ALPHA:
  case GL_OPERAND0_RGB:
  case GL_OPERAND1_RGB:
  case GL_OPERAND2_RGB:
  case GL_OPERAND0_ALPHA:
  case GL_OPERAND1_ALPHA:
  case GL_OPERAND2_ALPHA:
    /* Single-integer combine source/operand params are stored in state;
     * the packed word is emitted on the next glTexEnviv/flush. */
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  case GL_RGB_SCALE:
    if (param != 1 && param != 2 && param != 4) {
      g_gpu_state.error = GL_INVALID_VALUE;
      return;
    }
    g_gpu_state.rgb_scale[unit] = (GLfloat)param;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_SCALE_0 + unit * 6),
                  ((uint32_t)param & 0xFFu) |
                  ((uint32_t)(g_gpu_state.alpha_scale[unit] == 1.0f ? 0 :
                              g_gpu_state.alpha_scale[unit] == 2.0f ? 1 : 2) << 8));
    break;
  case GL_ALPHA_SCALE:
    if (param != 1 && param != 2 && param != 4) {
      g_gpu_state.error = GL_INVALID_VALUE;
      return;
    }
    g_gpu_state.alpha_scale[unit] = (GLfloat)param;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_SCALE_0 + unit * 6),
                  ((uint32_t)(g_gpu_state.rgb_scale[unit] == 1.0f ? 0 :
                              g_gpu_state.rgb_scale[unit] == 2.0f ? 1 : 2) & 0xFFu) |
                  ((uint32_t)param << 8));
    break;
  default:
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  }
}

void glTexEnvf(GLenum target, GLenum pname, GLfloat param)
{
  glTexEnvi(target, pname, (GLint)param);
}

void glTexEnvfv(GLenum target, GLenum pname, const GLfloat *params)
{
  int unit = g_gpu_state.active_unit & 1;
  if (target != GL_TEXTURE_ENV && target != (GLenum)(GL_TEXTURE0 + unit)) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  if (pname == GL_TEXTURE_ENV_COLOR) {
    memcpy(g_gpu_state.texenv_color[unit], params,
           sizeof(g_gpu_state.texenv_color[unit]));
    gpu_state_float4((uint16_t)(GPU_ST_TEXENVCOLOR_0 + unit), params);
    return;
  }
  if (pname == GL_RGB_SCALE || pname == GL_ALPHA_SCALE) {
    glTexEnvi(target, pname, (GLint)params[0]);
    return;
  }
  glTexEnvi(target, pname, (GLint)params[0]);
}

void glTexEnviv(GLenum target, GLenum pname, const GLint *params)
{
  int unit = g_gpu_state.active_unit & 1;
  if (target != GL_TEXTURE_ENV && target != (GLenum)(GL_TEXTURE0 + unit)) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  switch (pname) {
  case GL_SOURCE0_RGB:
    g_gpu_state.source0_rgb[unit] = (GLenum)params[0];
    break;
  case GL_SOURCE1_RGB:
    g_gpu_state.source1_rgb[unit] = (GLenum)params[0];
    break;
  case GL_SOURCE2_RGB:
    g_gpu_state.source2_rgb[unit] = (GLenum)params[0];
    break;
  case GL_SOURCE0_ALPHA:
    g_gpu_state.source0_alpha[unit] = (GLenum)params[0];
    break;
  case GL_SOURCE1_ALPHA:
    g_gpu_state.source1_alpha[unit] = (GLenum)params[0];
    break;
  case GL_SOURCE2_ALPHA:
    g_gpu_state.source2_alpha[unit] = (GLenum)params[0];
    break;
  case GL_OPERAND0_RGB:
    g_gpu_state.operand0_rgb[unit] = (GLenum)params[0];
    break;
  case GL_OPERAND1_RGB:
    g_gpu_state.operand1_rgb[unit] = (GLenum)params[0];
    break;
  case GL_OPERAND2_RGB:
    g_gpu_state.operand2_rgb[unit] = (GLenum)params[0];
    break;
  case GL_OPERAND0_ALPHA:
    g_gpu_state.operand0_alpha[unit] = (GLenum)params[0];
    break;
  case GL_OPERAND1_ALPHA:
    g_gpu_state.operand1_alpha[unit] = (GLenum)params[0];
    break;
  case GL_OPERAND2_ALPHA:
    g_gpu_state.operand2_alpha[unit] = (GLenum)params[0];
    break;
  default:
    glTexEnvi(target, pname, params[0]);
    return;
  }
  /* Emit the packed combine word for this unit after any source/operand
   * change so the RTL sees a consistent configuration. */
  {
    uint32_t word = 0;
    word |= (uint32_t)g_gpu_state.source0_rgb[unit] & 0xFFu;
    word |= (uint32_t)g_gpu_state.source1_rgb[unit] << 8;
    word |= (uint32_t)g_gpu_state.source2_rgb[unit] << 16;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_SRC_RGB_0 + unit * 6), word);
    word = 0;
    word |= (uint32_t)g_gpu_state.source0_alpha[unit] & 0xFFu;
    word |= (uint32_t)g_gpu_state.source1_alpha[unit] << 8;
    word |= (uint32_t)g_gpu_state.source2_alpha[unit] << 16;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_SRC_ALPHA_0 + unit * 6), word);
    word = 0;
    word |= (uint32_t)g_gpu_state.operand0_rgb[unit] & 0xFFu;
    word |= (uint32_t)g_gpu_state.operand1_rgb[unit] << 8;
    word |= (uint32_t)g_gpu_state.operand2_rgb[unit] << 16;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_OPERAND_RGB_0 + unit * 6), word);
    word = 0;
    word |= (uint32_t)g_gpu_state.operand0_alpha[unit] & 0xFFu;
    word |= (uint32_t)g_gpu_state.operand1_alpha[unit] << 8;
    word |= (uint32_t)g_gpu_state.operand2_alpha[unit] << 16;
    gpu_cmd_state((uint16_t)(GPU_ST_COMBINE_OPERAND_ALPHA_0 + unit * 6), word);
  }
}

void glTexGeni(GLenum coord, GLenum pname, GLint param)
{
  int unit = g_gpu_state.active_unit & 1;
  if (coord != GL_TEXTURE_GEN_S && coord != GL_TEXTURE_GEN_T) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  switch (pname) {
  case GL_TEXTURE_GEN_MODE:
    if (param != (GLint)GL_OBJECT_LINEAR && param != (GLint)GL_EYE_LINEAR &&
        param != (GLint)GL_SPHERE_MAP) {
      g_gpu_state.error = GL_INVALID_ENUM;
      return;
    }
    g_gpu_state.texgen_mode[unit] = (GLenum)param;
    gpu_cmd_state((uint16_t)(GPU_ST_TEXGEN_MODE_0 + unit), (uint32_t)param);
    break;
  default:
    g_gpu_state.error = GL_INVALID_ENUM;
    break;
  }
}

void glTexGenf(GLenum coord, GLenum pname, GLfloat param)
{
  glTexGeni(coord, pname, (GLint)param);
}

void glTexGenfv(GLenum coord, GLenum pname, const GLfloat *params)
{
  if (coord != GL_TEXTURE_GEN_S && coord != GL_TEXTURE_GEN_T) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  if (pname == GL_TEXTURE_GEN_MODE) {
    glTexGeni(coord, pname, (GLint)params[0]);
    return;
  }
  g_gpu_state.error = GL_INVALID_ENUM;
}

void glActiveTexture(GLenum texture)
{
  if (texture < (GLenum)GL_TEXTURE0 || texture > (GLenum)(GL_TEXTURE0 + 1u)) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  g_gpu_state.active_unit = (GLint)(texture - GL_TEXTURE0);
}

void glClientActiveTexture(GLenum texture)
{
  if (texture < (GLenum)GL_TEXTURE0 || texture > (GLenum)(GL_TEXTURE0 + 1u)) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  g_gpu_state.client_unit = (GLint)(texture - GL_TEXTURE0);
}

void glActiveTextureARB(GLenum texture)
{
  glActiveTexture(texture);
}

void glClientActiveTextureARB(GLenum texture)
{
  glClientActiveTexture(texture);
}

static int tex_unit_of(GLenum target)
{
  if (target < (GLenum)GL_TEXTURE0 || target > (GLenum)(GL_TEXTURE0 + 1u)) {
    return -1;
  }
  return (int)(target - GL_TEXTURE0);
}

void glMultiTexCoord1f(GLenum target, GLfloat s)
{
  int u = tex_unit_of(target);
  if (u < 0) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  gpu_imm_texcoord(u, s, 0.0f);
}

void glMultiTexCoord2f(GLenum target, GLfloat s, GLfloat t)
{
  int u = tex_unit_of(target);
  if (u < 0) {
    g_gpu_state.error = GL_INVALID_ENUM;
    return;
  }
  gpu_imm_texcoord(u, s, t);
}

void glMultiTexCoord2fv(GLenum target, const GLfloat *v)
{
  glMultiTexCoord2f(target, v[0], v[1]);
}

void glMultiTexCoord3f(GLenum target, GLfloat s, GLfloat t, GLfloat r)
{
  (void)r;
  glMultiTexCoord2f(target, s, t);
}

void glMultiTexCoord4f(GLenum target, GLfloat s, GLfloat t, GLfloat r, GLfloat q)
{
  (void)r;
  (void)q;
  glMultiTexCoord2f(target, s, t);
}

void glMultiTexCoord1fARB(GLenum target, GLfloat s)
{
  glMultiTexCoord1f(target, s);
}

void glMultiTexCoord2fARB(GLenum target, GLfloat s, GLfloat t)
{
  glMultiTexCoord2f(target, s, t);
}

void glMultiTexCoord2fvARB(GLenum target, const GLfloat *v)
{
  glMultiTexCoord2fv(target, v);
}

void glMultiTexCoord3fARB(GLenum target, GLfloat s, GLfloat t, GLfloat r)
{
  glMultiTexCoord3f(target, s, t, r);
}

void glMultiTexCoord4fARB(GLenum target, GLfloat s, GLfloat t, GLfloat r, GLfloat q)
{
  glMultiTexCoord4f(target, s, t, r, q);
}

void glFlush(void)
{
  gpu_emit_pending();
}

void glFinish(void)
{
  gpu_emit_pending();
  gpu_cmd_fence(++fence_seq);
}
