// Internal shim state and helper declarations shared by the libGL
// implementation files.

#ifndef GPU_GL_H
#define GPU_GL_H

#include "../gpu_regs.h"
#include "gpu_gl_types.h"
#include "gpu_gl_api.h"

#define GPU_MAT_STACK_DEPTH 16
#define GPU_IMM_MAX_VERTS 4096
#define GPU_IMM_MAX_OUT 8192
#define GPU_MAX_TEXTURES 1024

typedef struct {
  uint32_t mask;
  uint32_t vaddr[GPU_ATTR_COUNT];
  uint32_t info[GPU_ATTR_COUNT];
} gpu_vtex;

typedef struct {
  GLboolean blend;
  GLboolean depth_test;
  GLboolean depth_mask;
  GLboolean cull;
  GLboolean alpha_test;
  GLboolean scissor_test;
  GLboolean stencil_test;
  GLboolean fog;
  GLboolean tex2d[2];
  GLboolean poly_offset;
  GLenum depth_func;
  GLenum blend_src;
  GLenum blend_dst;
  GLenum cull_mode;
  GLenum front_face;
  GLenum alpha_func;
  GLenum shade_model;
  GLenum stencil_func;
  GLenum stencil_fail;
  GLenum stencil_zfail;
  GLenum stencil_zpass;
  GLenum texenv_mode[2];
  /* Per-unit texture environment combine state. combine_rgb/combine_alpha
   * select the combine function; source and operand select the RGB/alpha
   * arguments; rgb_scale/alpha_scale apply the 1/2/4 factor. texenv_color
   * holds the GL_TEXTURE_ENV_COLOR constant color per unit. */
  GLenum combine_rgb[2];
  GLenum combine_alpha[2];
  GLenum source0_rgb[2];
  GLenum source1_rgb[2];
  GLenum source2_rgb[2];
  GLenum source0_alpha[2];
  GLenum source1_alpha[2];
  GLenum source2_alpha[2];
  GLenum operand0_rgb[2];
  GLenum operand1_rgb[2];
  GLenum operand2_rgb[2];
  GLenum operand0_alpha[2];
  GLenum operand1_alpha[2];
  GLenum operand2_alpha[2];
  GLfloat rgb_scale[2];
  GLfloat alpha_scale[2];
  GLfloat texenv_color[2][4];
  /* Per-unit texture generation state. texgen_enable gates sphere/EYE_LINEAR
   * texgen per unit; texgen_mode selects the generation mode; the plane
   * coefficients supply the object/eye linear coefficients when used. */
  GLboolean texgen_enable[2];
  GLenum texgen_mode[2];
  GLfloat texgen_s_plane[2][4];
  GLfloat texgen_t_plane[2][4];
  GLfloat alpha_ref;
  GLenum fog_mode;
  GLfloat fog_density;
  GLfloat fog_start;
  GLfloat fog_end;
  GLfloat fog_color[4];
  GLfloat depth_range[2];
  GLfloat poly_factor;
  GLfloat poly_units;
  GLint viewport[4];
  GLint scissor[4];
  GLboolean color_mask[4];
  GLuint stencil_ref;
  GLuint stencil_mask;
  GLuint stencil_wmask;
  GLfloat clear_color[4];
  GLfloat clear_depth;
  GLuint clear_stencil;
  GLenum matrix_mode;
  GLfloat mv[16];
  GLfloat proj[16];
  GLfloat texmat[2][16];
  GLfloat mv_stack[GPU_MAT_STACK_DEPTH][16];
  GLfloat proj_stack[GPU_MAT_STACK_DEPTH][16];
  GLfloat tex_stack[2][GPU_MAT_STACK_DEPTH][16];
  int mv_depth;
  int proj_depth;
  int tex_depth[2];
  GLuint tex_bound[2];
  GLint active_unit;
  GLint client_unit;
  GLint unpack_alignment;
  GLbitfield client_state;
  uint32_t serial;
  uint8_t mat_dirty;      /* bit 0: MVP dirty (MV or PROJ changed) */
  uint8_t mv_dirty;       /* modelview matrix needs re-emit */
  uint8_t nrm_dirty;      /* inverse-transpose normal matrix needs re-emit */
  uint8_t texmat_dirty;
  GLenum error;
} gpu_state;

typedef struct {
  GLenum prim;
  int active;
  unsigned count;
  int has_color;
  int has_tex0;
  int has_tex1;
  int has_normal;
  float color[4];
  float tex[2][2];
  float normal[3];
  float pos[GPU_IMM_MAX_VERTS][3];
  unsigned char col[GPU_IMM_MAX_VERTS][4];
  float uv0[GPU_IMM_MAX_VERTS][2];
  float uv1[GPU_IMM_MAX_VERTS][2];
  float nrm[GPU_IMM_MAX_VERTS][3];
} gpu_imm_state;

typedef struct {
  unsigned count;
  float pos[GPU_IMM_MAX_OUT][3];
  unsigned char col[GPU_IMM_MAX_OUT][4];
  float uv0[GPU_IMM_MAX_OUT][2];
  float uv1[GPU_IMM_MAX_OUT][2];
  float nrm[GPU_IMM_MAX_OUT][3];
} gpu_tri_buffer;

extern gpu_state g_gpu_state;
extern gpu_imm_state g_gpu_imm;
extern gpu_tri_buffer g_gpu_tri;

void gpu_cmd_init(void);
void gpu_cmd_reset(void);
int gpu_cmd_open_file(const char *path);
void gpu_cmd_use_memory(void);
void gpu_cmd_close(void);
const unsigned char *gpu_cmd_data(unsigned *len);
unsigned gpu_cmd_packets(void);
unsigned gpu_cmd_words(void);
void gpu_cmd_emit(unsigned char op, const uint32_t *body, unsigned words);
void gpu_cmd_state(uint16_t field, uint32_t value);
void gpu_cmd_state_n(uint16_t field, const uint32_t *values, unsigned count);
void gpu_cmd_state_flush(void);
void gpu_cmd_matrix(unsigned char slot, const float *m);
void gpu_cmd_vtex(const gpu_vtex *t);
void gpu_cmd_clear(uint32_t mask, const float *color, float depth, uint32_t stencil);
uint32_t gpu_cmd_vbo_alloc(uint32_t size, uint32_t flags);
void gpu_cmd_vbo_write(uint32_t handle, uint32_t offset, const void *data, uint32_t bytes);
void gpu_cmd_draw(uint32_t first, uint32_t count, uint32_t prim, uint16_t tag);
void gpu_cmd_texdef(uint32_t handle, uint32_t vaddr, uint32_t w, uint32_t h,
                    uint32_t levels, uint32_t format, uint32_t sampler);
void gpu_cmd_fence(uint32_t seq);
void gpu_cmd_present(uint32_t buffer, uint32_t flags);

void gpu_state_init(void);
void gpu_state_mark(uint16_t field);
void gpu_state_mark_matrix(unsigned char slot);
void gpu_state_enable(GLenum cap, int on);
void gpu_state_float(uint16_t field, float value);
void gpu_state_float2(uint16_t field, float a, float b);
void gpu_state_float4(uint16_t field, const float *f);
void gpu_state_int4(uint16_t field, const GLint *iv);
void gpu_state_uint(uint16_t field, GLuint value);
void gpu_state_enum3(uint16_t field, GLenum a, GLenum b, GLenum c);
void gpu_emit_pending(void);
void gpu_mat_identity(float *m);
void gpu_mat_mul(float *out, const float *a, const float *b);
void gpu_mat_mvp(float *out);
void gpu_mat_inverse_transpose(float *out, const float *m);
float *gpu_matrix_current(void);
int *gpu_matrix_depth(void);
float *gpu_matrix_stack(void);
void gpu_matrix_touch(void);
void gpu_matrix_set(float *dst, const float *src);
void gpu_matrix_translate(float x, float y, float z);
void gpu_matrix_scale(float x, float y, float z);
void gpu_stack_push(void);
void gpu_stack_pop(void);

void gpu_imm_begin(GLenum mode);
void gpu_imm_end(void);
void gpu_imm_vertex(float x, float y, float z);
void gpu_imm_color(float r, float g, float b, float a);
void gpu_imm_color_ub(unsigned char r, unsigned char g, unsigned char b, unsigned char a);
void gpu_imm_texcoord(int unit, float s, float t);
void gpu_imm_normal(float x, float y, float z);
void gpu_imm_reset(void);
void gpu_emit_batch(unsigned prim, unsigned count, int has_tex0, int has_tex1, int has_normal);

void gpu_tex_init(void);
void gpu_tex_emit_bindings(void);

void gpu_array_init(void);

void gpx_gl_init(void);
void gpx_present(void);

#endif
