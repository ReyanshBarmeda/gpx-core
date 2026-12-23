`timescale 1ns/1ps

// Shared RTL constants for CSR offsets, packet opcodes, state fields,
// texture formats, and sampler encoding. Keep in sync with
// host/libgpx/gpu_regs.h; ci/regmap.py and ci/pktmap.py enforce parity.

package gpu_pkg;

  localparam logic [11:0] CSR_CTRL    = 12'h000;
  localparam logic [11:0] CSR_STATUS  = 12'h004;
  localparam logic [11:0] CSR_DMA_SRC = 12'h008;
  localparam logic [11:0] CSR_DMA_DST = 12'h00C;
  localparam logic [11:0] CSR_DMA_LEN = 12'h010;
  localparam logic [11:0] CSR_DMA_GO  = 12'h014;
  localparam logic [11:0] CSR_IRQ     = 12'h018;
  localparam logic [11:0] CSR_FB_BASE    = 12'h01C;
  localparam logic [11:0] CSR_STRIDE     = 12'h020;
  localparam logic [11:0] CSR_CMD_BASE   = 12'h024;
  localparam logic [11:0] CSR_CMD_SIZE   = 12'h028;
  localparam logic [11:0] CSR_CMD_WPTR   = 12'h02C;
  localparam logic [11:0] CSR_CMD_RPTR   = 12'h030;
  localparam logic [11:0] CSR_DOORBELL   = 12'h034;
  localparam logic [11:0] CSR_FENCE_SEQ  = 12'h038;
  localparam logic [11:0] CSR_ENG_STATUS = 12'h03C;
  localparam logic [11:0] CSR_FAULT_INFO = 12'h040;
  localparam logic [11:0] CSR_DRAWS      = 12'h044;
  localparam logic [11:0] CSR_LAST_TAG   = 12'h048;
  localparam logic [11:0] CSR_EVENTS     = 12'h04C;
  localparam logic [11:0] CSR_SCAN_BASE  = 12'h050;
  localparam logic [11:0] CSR_ID         = 12'h0FC;

  localparam logic [31:0] GPU_ID = 32'h4750_5531;

  localparam logic [31:0] GPU_VRAM_BASE = 32'h0100_0000;
  localparam logic [31:0] GPU_VRAM_SIZE = 32'h2000_0000;

  localparam logic [7:0] GPU_FAULT_NONE   = 8'h00;
  localparam logic [7:0] GPU_FAULT_OPCODE = 8'h01;
  localparam logic [7:0] GPU_FAULT_LENGTH = 8'h02;
  localparam logic [7:0] GPU_FAULT_FIELD  = 8'h03;
  localparam logic [7:0] GPU_FAULT_RING   = 8'h04;
  localparam logic [7:0] GPU_FAULT_VRAM   = 8'h05;
  localparam logic [7:0] GPU_FAULT_VTEX   = 8'h06;
  localparam logic [7:0] GPU_FAULT_TEX    = 8'h07;
  localparam logic [7:0] GPU_FAULT_ALIGN  = 8'h08;

  localparam int unsigned CTRL_SOFT_RESET = 1;

  localparam logic [7:0] PKT_NOP        = 8'h00;
  localparam logic [7:0] PKT_STATE      = 8'h01;
  localparam logic [7:0] PKT_MATRIX     = 8'h02;
  localparam logic [7:0] PKT_VTEX       = 8'h03;
  localparam logic [7:0] PKT_TEXDEF     = 8'h04;
  localparam logic [7:0] PKT_VBO_ALLOC  = 8'h05;
  localparam logic [7:0] PKT_VBO_WRITE  = 8'h06;
  localparam logic [7:0] PKT_DRAW       = 8'h07;
  localparam logic [7:0] PKT_FENCE      = 8'h08;
  localparam logic [7:0] PKT_PRESENT    = 8'h09;
  localparam logic [7:0] PKT_CLEAR      = 8'h0A;

  // Packet word: header = {word_count[15:8], opcode[7:0]}, then the body.
  localparam int unsigned PKT_MATRIX_WORDS    = 17;
  localparam int unsigned PKT_VTEX_WORDS      = 16;
  localparam int unsigned PKT_TEXDEF_WORDS    = 8;
  localparam int unsigned PKT_VBO_ALLOC_WORDS = 4;
  localparam int unsigned PKT_DRAW_WORDS      = 4;
  localparam int unsigned PKT_FENCE_WORDS     = 1;
  localparam int unsigned PKT_PRESENT_WORDS   = 2;
  localparam int unsigned PKT_CLEAR_WORDS     = 8;

  localparam logic [15:0] GPU_ST_BLEND         = 16'h0001;
  localparam logic [15:0] GPU_ST_DEPTH_TEST    = 16'h0002;
  localparam logic [15:0] GPU_ST_DEPTH_FUNC    = 16'h0003;
  localparam logic [15:0] GPU_ST_DEPTH_MASK    = 16'h0004;
  localparam logic [15:0] GPU_ST_BLEND_SRC     = 16'h0005;
  localparam logic [15:0] GPU_ST_BLEND_DST     = 16'h0006;
  localparam logic [15:0] GPU_ST_CULL_FACE     = 16'h0007;
  localparam logic [15:0] GPU_ST_CULL_MODE     = 16'h0008;
  localparam logic [15:0] GPU_ST_FRONT_FACE    = 16'h0009;
  localparam logic [15:0] GPU_ST_ALPHA_TEST    = 16'h000A;
  localparam logic [15:0] GPU_ST_ALPHA_FUNC    = 16'h000B;
  localparam logic [15:0] GPU_ST_ALPHA_REF     = 16'h000C;
  localparam logic [15:0] GPU_ST_SHADE_MODEL   = 16'h000D;
  localparam logic [15:0] GPU_ST_SCISSOR_TEST  = 16'h000E;
  localparam logic [15:0] GPU_ST_SCISSOR_BOX   = 16'h000F;
  localparam logic [15:0] GPU_ST_VIEWPORT      = 16'h0010;
  localparam logic [15:0] GPU_ST_DEPTH_RANGE   = 16'h0011;
  localparam logic [15:0] GPU_ST_POLY_OFFSET   = 16'h0012;
  localparam logic [15:0] GPU_ST_POLY_FACTOR   = 16'h0013;
  localparam logic [15:0] GPU_ST_POLY_UNITS    = 16'h0014;
  localparam logic [15:0] GPU_ST_STENCIL_TEST  = 16'h0015;
  localparam logic [15:0] GPU_ST_STENCIL_FUNC  = 16'h0016;
  localparam logic [15:0] GPU_ST_STENCIL_REF   = 16'h0017;
  localparam logic [15:0] GPU_ST_STENCIL_MASK  = 16'h0018;
  localparam logic [15:0] GPU_ST_STENCIL_OPS   = 16'h0019;
  localparam logic [15:0] GPU_ST_STENCIL_WMASK = 16'h001A;
  localparam logic [15:0] GPU_ST_FOG           = 16'h001B;
  localparam logic [15:0] GPU_ST_FOG_MODE      = 16'h001C;
  localparam logic [15:0] GPU_ST_FOG_COLOR     = 16'h001D;
  localparam logic [15:0] GPU_ST_FOG_RANGE     = 16'h001E;
  localparam logic [15:0] GPU_ST_FOG_DENSITY   = 16'h001F;
  localparam logic [15:0] GPU_ST_TEX2D_0       = 16'h0020;
  localparam logic [15:0] GPU_ST_TEX2D_1       = 16'h0021;
  localparam logic [15:0] GPU_ST_TEXENV_0      = 16'h0022;
  localparam logic [15:0] GPU_ST_TEXENV_1      = 16'h0023;
  localparam logic [15:0] GPU_ST_TEXGEN        = 16'h0024;
  localparam logic [15:0] GPU_ST_COLOR_MASK    = 16'h0025;
  localparam logic [15:0] GPU_ST_TEXBIND_0     = 16'h0026;
  localparam logic [15:0] GPU_ST_TEXBIND_1     = 16'h0027;
  localparam logic [15:0] GPU_ST_TEXENVCOLOR_0 = 16'h0028;
  localparam logic [15:0] GPU_ST_TEXENVCOLOR_1 = 16'h0029;
  // Texture generation enable and mode per unit (sphere map target).
  localparam logic [15:0] GPU_ST_TEXGEN_ENABLE_0 = 16'h002A;
  localparam logic [15:0] GPU_ST_TEXGEN_ENABLE_1 = 16'h002B;
  localparam logic [15:0] GPU_ST_TEXGEN_MODE_0   = 16'h002C;
  localparam logic [15:0] GPU_ST_TEXGEN_MODE_1   = 16'h002D;
  // Texture environment combine state per unit. Six packed fields per unit:
  // mode word [7:0]=combine_rgb,[15:8]=combine_alpha;
  // src_rgb word [7:0]=src0,[15:8]=src1,[23:16]=src2;
  // src_alpha word same layout; operand_rgb word same layout;
  // operand_alpha word same layout; scale word [7:0]=rgb_scale,[15:8]=alpha_scale
  // where scale 0=1.0,1=2.0,2=4.0.
  localparam logic [15:0] GPU_ST_COMBINE_MODE_0     = 16'h002E;
  localparam logic [15:0] GPU_ST_COMBINE_SRC_RGB_0  = 16'h002F;
  localparam logic [15:0] GPU_ST_COMBINE_SRC_ALPHA_0= 16'h0030;
  localparam logic [15:0] GPU_ST_COMBINE_OPERAND_RGB_0 = 16'h0031;
  localparam logic [15:0] GPU_ST_COMBINE_OPERAND_ALPHA_0 = 16'h0032;
  localparam logic [15:0] GPU_ST_COMBINE_SCALE_0    = 16'h0033;
  localparam logic [15:0] GPU_ST_COMBINE_MODE_1     = 16'h0034;
  localparam logic [15:0] GPU_ST_COMBINE_SRC_RGB_1  = 16'h0035;
  localparam logic [15:0] GPU_ST_COMBINE_SRC_ALPHA_1= 16'h0036;
  localparam logic [15:0] GPU_ST_COMBINE_OPERAND_RGB_1 = 16'h0037;
  localparam logic [15:0] GPU_ST_COMBINE_OPERAND_ALPHA_1 = 16'h0038;
  localparam logic [15:0] GPU_ST_COMBINE_SCALE_1    = 16'h0039;

  localparam logic [15:0] GPU_MAT_MVP  = 16'h0000;
  localparam logic [15:0] GPU_MAT_TEX0 = 16'h0001;
  localparam logic [15:0] GPU_MAT_TEX1 = 16'h0002;
  localparam logic [15:0] GPU_MAT_MV   = 16'h0003;
  localparam logic [15:0] GPU_MAT_NRM  = 16'h0004;

  localparam logic [15:0] GPU_ATTR_POS    = 16'h0000;
  localparam logic [15:0] GPU_ATTR_COLOR  = 16'h0001;
  localparam logic [15:0] GPU_ATTR_TEX0   = 16'h0002;
  localparam logic [15:0] GPU_ATTR_TEX1   = 16'h0003;
  localparam logic [15:0] GPU_ATTR_NORMAL = 16'h0004;
  localparam logic [15:0] GPU_ATTR_COUNT  = 16'h0005;

  localparam logic [15:0] GPU_TYPE_U8  = 16'h0000;
  localparam logic [15:0] GPU_TYPE_U16 = 16'h0001;
  localparam logic [15:0] GPU_TYPE_U32 = 16'h0002;
  localparam logic [15:0] GPU_TYPE_F32 = 16'h0003;

  localparam logic [15:0] GPU_TEXFMT_RGBA8 = 16'h0000;
  localparam logic [15:0] GPU_TEXFMT_RGB8  = 16'h0001;
  localparam logic [15:0] GPU_TEXFMT_A8    = 16'h0002;
  localparam logic [15:0] GPU_TEXFMT_L8    = 16'h0003;
  localparam logic [15:0] GPU_TEXFMT_LA8   = 16'h0004;

  // Sampler word packs both filters and both wrap modes, four bits per filter
  // and two bits per wrap.
  localparam logic [15:0] GPU_SAMP_MIN_SHIFT = 16'd0;
  localparam logic [15:0] GPU_SAMP_MAG_SHIFT = 16'd4;
  localparam logic [15:0] GPU_SAMP_WS_SHIFT  = 16'd8;
  localparam logic [15:0] GPU_SAMP_WT_SHIFT  = 16'd10;
  localparam logic [15:0] GPU_SAMP_MIN_MASK  = 16'h000F;
  localparam logic [15:0] GPU_SAMP_MAG_MASK  = 16'h000F;
  localparam logic [15:0] GPU_SAMP_WS_MASK   = 16'h0003;
  localparam logic [15:0] GPU_SAMP_WT_MASK   = 16'h0003;

  localparam logic [15:0] GPU_FILTER_NEAREST                = 16'd0;
  localparam logic [15:0] GPU_FILTER_LINEAR                 = 16'd1;
  localparam logic [15:0] GPU_FILTER_NEAREST_MIPMAP_NEAREST = 16'd2;
  localparam logic [15:0] GPU_FILTER_LINEAR_MIPMAP_NEAREST  = 16'd3;
  localparam logic [15:0] GPU_FILTER_NEAREST_MIPMAP_LINEAR  = 16'd4;
  localparam logic [15:0] GPU_FILTER_LINEAR_MIPMAP_LINEAR   = 16'd5;

  localparam logic [15:0] GPU_WRAP_REPEAT        = 16'd0;
  localparam logic [15:0] GPU_WRAP_CLAMP         = 16'd1;
  localparam logic [15:0] GPU_WRAP_CLAMP_TO_EDGE = 16'd2;

  localparam logic [15:0] GPU_IRQ_ACK = 16'd1;

  function automatic logic [31:0] byte_merge(
    input logic [31:0] old_data,
    input logic [31:0] new_data,
    input logic [3:0]  strb
  );
    logic [31:0] merged;
    merged = old_data;
    for (int unsigned i = 0; i < 4; i++) begin
      if (strb[i]) begin
        merged[i*8 +: 8] = new_data[i*8 +: 8];
      end
    end
    return merged;
  endfunction

endpackage
