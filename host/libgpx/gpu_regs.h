// Host mirror of the CSR offsets, packet opcodes, state fields,
// texture formats, sampler encoding, and attribute ids defined in
// rtl/common/gpu_pkg.sv. ci/regmap.py and ci/pktmap.py enforce parity.

#ifndef GPX_REGS_H
#define GPX_REGS_H

#include <stdint.h>

#define GPU_CSR_CTRL    0x000u
#define GPU_CSR_STATUS  0x004u
#define GPU_CSR_DMA_SRC 0x008u
#define GPU_CSR_DMA_DST 0x00Cu
#define GPU_CSR_DMA_LEN 0x010u
#define GPU_CSR_DMA_GO  0x014u
#define GPU_CSR_IRQ     0x018u
#define GPU_CSR_FB_BASE 0x01Cu
#define GPU_CSR_STRIDE  0x020u
#define GPU_CSR_CMD_BASE   0x024u
#define GPU_CSR_CMD_SIZE   0x028u
#define GPU_CSR_CMD_WPTR   0x02Cu
#define GPU_CSR_CMD_RPTR   0x030u
#define GPU_CSR_DOORBELL   0x034u
#define GPU_CSR_FENCE_SEQ  0x038u
#define GPU_CSR_ENG_STATUS 0x03Cu
#define GPU_CSR_FAULT_INFO 0x040u
#define GPU_CSR_DRAWS      0x044u
#define GPU_CSR_LAST_TAG   0x048u
#define GPU_CSR_EVENTS     0x04Cu
#define GPU_CSR_SCAN_BASE  0x050u
#define GPU_CSR_ID      0x0FCu

#define GPU_ID 0x47505531u

#define GPU_VRAM_BASE 0x01000000u
#define GPU_VRAM_SIZE 0x20000000u

#define GPU_FAULT_NONE   0x00u
#define GPU_FAULT_OPCODE 0x01u
#define GPU_FAULT_LENGTH 0x02u
#define GPU_FAULT_FIELD  0x03u
#define GPU_FAULT_RING   0x04u
#define GPU_FAULT_VRAM   0x05u
#define GPU_FAULT_VTEX   0x06u
#define GPU_FAULT_TEX    0x07u
#define GPU_FAULT_ALIGN  0x08u

#define GPU_CTRL_ENABLE     (1u << 0)
#define GPU_CTRL_SOFT_RESET (1u << 1)

#define GPU_STATUS_BUSY     (1u << 0)
#define GPU_STATUS_DONE     (1u << 1)
#define GPU_STATUS_UNDERRUN (1u << 2)

#define GPU_ENG_BUSY  (1u << 0)
#define GPU_ENG_FAULT (1u << 1)

#define GPU_PKT_NOP       0x00u
#define GPU_PKT_STATE     0x01u
#define GPU_PKT_MATRIX    0x02u
#define GPU_PKT_VTEX      0x03u
#define GPU_PKT_TEXDEF    0x04u
#define GPU_PKT_VBO_ALLOC 0x05u
#define GPU_PKT_VBO_WRITE 0x06u
#define GPU_PKT_DRAW      0x07u
#define GPU_PKT_FENCE     0x08u
#define GPU_PKT_PRESENT   0x09u
#define GPU_PKT_CLEAR     0x0Au

#define GPU_PKT_MATRIX_WORDS    17u
#define GPU_PKT_VTEX_WORDS      16u
#define GPU_PKT_TEXDEF_WORDS    8u
#define GPU_PKT_VBO_ALLOC_WORDS 4u
#define GPU_PKT_DRAW_WORDS      4u
#define GPU_PKT_FENCE_WORDS     1u
#define GPU_PKT_PRESENT_WORDS   2u
#define GPU_PKT_CLEAR_WORDS     8u

#define GPU_ST_BLEND         0x0001u
#define GPU_ST_DEPTH_TEST    0x0002u
#define GPU_ST_DEPTH_FUNC    0x0003u
#define GPU_ST_DEPTH_MASK    0x0004u
#define GPU_ST_BLEND_SRC     0x0005u
#define GPU_ST_BLEND_DST     0x0006u
#define GPU_ST_CULL_FACE     0x0007u
#define GPU_ST_CULL_MODE     0x0008u
#define GPU_ST_FRONT_FACE    0x0009u
#define GPU_ST_ALPHA_TEST    0x000Au
#define GPU_ST_ALPHA_FUNC    0x000Bu
#define GPU_ST_ALPHA_REF     0x000Cu
#define GPU_ST_SHADE_MODEL   0x000Du
#define GPU_ST_SCISSOR_TEST  0x000Eu
#define GPU_ST_SCISSOR_BOX   0x000Fu
#define GPU_ST_VIEWPORT      0x0010u
#define GPU_ST_DEPTH_RANGE   0x0011u
#define GPU_ST_POLY_OFFSET   0x0012u
#define GPU_ST_POLY_FACTOR   0x0013u
#define GPU_ST_POLY_UNITS    0x0014u
#define GPU_ST_STENCIL_TEST  0x0015u
#define GPU_ST_STENCIL_FUNC  0x0016u
#define GPU_ST_STENCIL_REF   0x0017u
#define GPU_ST_STENCIL_MASK  0x0018u
#define GPU_ST_STENCIL_OPS   0x0019u
#define GPU_ST_STENCIL_WMASK 0x001Au
#define GPU_ST_FOG           0x001Bu
#define GPU_ST_FOG_MODE      0x001Cu
#define GPU_ST_FOG_COLOR     0x001Du
#define GPU_ST_FOG_RANGE     0x001Eu
#define GPU_ST_FOG_DENSITY   0x001Fu
#define GPU_ST_TEX2D_0       0x0020u
#define GPU_ST_TEX2D_1       0x0021u
#define GPU_ST_TEXENV_0      0x0022u
#define GPU_ST_TEXENV_1      0x0023u
#define GPU_ST_TEXGEN        0x0024u
#define GPU_ST_COLOR_MASK    0x0025u
#define GPU_ST_TEXBIND_0     0x0026u
#define GPU_ST_TEXBIND_1     0x0027u
#define GPU_ST_TEXENVCOLOR_0 0x0028u
#define GPU_ST_TEXENVCOLOR_1 0x0029u
// Texture generation enable and mode per unit (sphere map target).
#define GPU_ST_TEXGEN_ENABLE_0 0x002Au
#define GPU_ST_TEXGEN_ENABLE_1 0x002Bu
#define GPU_ST_TEXGEN_MODE_0   0x002Cu
#define GPU_ST_TEXGEN_MODE_1   0x002Du
// Texture environment combine state per unit. Six packed fields per unit:
// mode word [7:0]=combine_rgb,[15:8]=combine_alpha;
// src_rgb word [7:0]=src0,[15:8]=src1,[23:16]=src2;
// src_alpha word same layout; operand_rgb word same layout;
// operand_alpha word same layout; scale word [7:0]=rgb_scale,[15:8]=alpha_scale
// where scale 0=1.0,1=2.0,2=4.0.
#define GPU_ST_COMBINE_MODE_0            0x002Eu
#define GPU_ST_COMBINE_SRC_RGB_0         0x002Fu
#define GPU_ST_COMBINE_SRC_ALPHA_0       0x0030u
#define GPU_ST_COMBINE_OPERAND_RGB_0     0x0031u
#define GPU_ST_COMBINE_OPERAND_ALPHA_0   0x0032u
#define GPU_ST_COMBINE_SCALE_0           0x0033u
#define GPU_ST_COMBINE_MODE_1            0x0034u
#define GPU_ST_COMBINE_SRC_RGB_1         0x0035u
#define GPU_ST_COMBINE_SRC_ALPHA_1       0x0036u
#define GPU_ST_COMBINE_OPERAND_RGB_1     0x0037u
#define GPU_ST_COMBINE_OPERAND_ALPHA_1   0x0038u
#define GPU_ST_COMBINE_SCALE_1           0x0039u

#define GPU_TEXFMT_RGBA8 0u
#define GPU_TEXFMT_RGB8  1u
#define GPU_TEXFMT_A8    2u
#define GPU_TEXFMT_L8    3u
#define GPU_TEXFMT_LA8   4u

#define GPU_SAMP_MIN_SHIFT  0u
#define GPU_SAMP_MAG_SHIFT  4u
#define GPU_SAMP_WS_SHIFT   8u
#define GPU_SAMP_WT_SHIFT   10u
#define GPU_SAMP_MIN_MASK   0xFu
#define GPU_SAMP_MAG_MASK   0xFu
#define GPU_SAMP_WS_MASK    0x3u
#define GPU_SAMP_WT_MASK    0x3u

#define GPU_FILTER_NEAREST                0u
#define GPU_FILTER_LINEAR                 1u
#define GPU_FILTER_NEAREST_MIPMAP_NEAREST 2u
#define GPU_FILTER_LINEAR_MIPMAP_NEAREST  3u
#define GPU_FILTER_NEAREST_MIPMAP_LINEAR  4u
#define GPU_FILTER_LINEAR_MIPMAP_LINEAR   5u

#define GPU_WRAP_REPEAT       0u
#define GPU_WRAP_CLAMP        1u
#define GPU_WRAP_CLAMP_TO_EDGE 2u

#define GPU_MAT_MVP  0u
#define GPU_MAT_TEX0 1u
#define GPU_MAT_TEX1 2u
#define GPU_MAT_MV   3u
#define GPU_MAT_NRM  4u

#define GPU_ATTR_POS    0u
#define GPU_ATTR_COLOR  1u
#define GPU_ATTR_TEX0   2u
#define GPU_ATTR_TEX1   3u
#define GPU_ATTR_NORMAL 4u
#define GPU_ATTR_COUNT  5u

#define GPU_TYPE_U8  0u
#define GPU_TYPE_U16 1u
#define GPU_TYPE_U32 2u
#define GPU_TYPE_F32 3u

#define GPU_IRQ_ACK 1u

#endif
