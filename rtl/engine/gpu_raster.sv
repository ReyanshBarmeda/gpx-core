`timescale 1ns/1ps

// Fixed-function triangle rasterizer. Loads the per-draw state block,
// transforms three vertices to window space, interpolates ten
// attributes (z, RGBA, uv0, fog, uv1), samples up to two texture
// units with env modes, mixes fog, then runs alpha, stencil, depth,
// and blend before writing color and packed depth/stencil words.

`default_nettype none

module gpu_raster #(
  parameter int unsigned FRAME_W = 1280,
  parameter int unsigned FRAME_H = 720
) (
  input  logic         clk,
  input  logic         rst_n,
  input  logic [31:0]  i_fb_base,
  input  logic [31:0]  i_fb_stride,
  input  logic [31:0]  i_z_base,
  output logic [31:0]  o_tex_handle,
  input  logic         i_tex_hit,
  input  logic [31:0]  i_tex_wh,
  input  logic [31:0]  i_tex_fmt,
  input  logic [31:0]  i_tex_sampler,
  input  logic         i_draw_valid,
  output logic         o_draw_ready,
  input  logic [31:0]  i_draw_first,
  input  logic [31:0]  i_draw_count,
  input  logic [31:0]  i_draw_prim,
  input  logic [4:0]   i_draw_mask,
  input  logic [159:0] i_draw_vaddr,
  input  logic [159:0] i_draw_info,
  output logic         o_draw_done,
  output logic [5:0]   o_st_field,
  output logic [1:0]   o_st_index,
  input  logic [31:0]  i_st_value,
  output logic [6:0]   o_mat_addr,
  input  logic [31:0]  i_mat_value,
  output logic [31:0]  m_araddr,
  output logic         m_arvalid,
  input  logic         m_arready,
  output logic [7:0]   m_arlen,
  output logic [2:0]   m_arsize,
  output logic [1:0]   m_arburst,
  input  logic [63:0]  m_rdata,
  input  logic         m_rvalid,
  output logic         m_rready,
  output logic [31:0]  m_awaddr,
  output logic         m_awvalid,
  input  logic         m_awready,
  output logic [7:0]   m_awlen,
  output logic [2:0]   m_awsize,
  output logic [1:0]   m_awburst,
  output logic [63:0]  m_wdata,
  output logic [7:0]   m_wstrb,
  output logic         m_wvalid,
  input  logic         m_wready,
  output logic         m_wlast,
  input  logic         m_bvalid,
  output logic         m_bready
);

  import gpu_pkg::*;

  localparam logic [4:0] S_IDLE   = 5'd0;
  localparam logic [4:0] S_CFG    = 5'd1;
  localparam logic [4:0] S_VREQ   = 5'd2;
  localparam logic [4:0] S_VWAIT  = 5'd3;
  localparam logic [4:0] S_MAC    = 5'd4;
  localparam logic [4:0] S_MAC_MV = 5'd5;
  localparam logic [4:0] S_MAC_NRM = 5'd6;
  localparam logic [4:0] S_TEXGEN = 5'd7;
  localparam logic [4:0] S_PDIV   = 5'd8;
  localparam logic [4:0] S_PWAIT  = 5'd9;
  localparam logic [4:0] S_VMAP   = 5'd10;
  localparam logic [4:0] S_SETUP  = 5'd11;
  localparam logic [4:0] S_GDIV   = 5'd12;
  localparam logic [4:0] S_GWAIT  = 5'd13;
  localparam logic [4:0] S_GINIT  = 5'd14;
  localparam logic [4:0] S_SCAN   = 5'd15;
  localparam logic [4:0] S_ZDEC   = 5'd16;
  localparam logic [4:0] S_ZRD    = 5'd17;
  localparam logic [4:0] S_ZTEST  = 5'd18;
  localparam logic [4:0] S_ZWR    = 5'd19;
  localparam logic [4:0] S_CWR    = 5'd20;
  localparam logic [4:0] S_ADV    = 5'd21;
  localparam logic [4:0] S_TRIEND = 5'd22;
  localparam logic [4:0] S_FINISH = 5'd23;
  localparam logic [4:0] S_LOAD_MV = 5'd24;
  localparam logic [4:0] S_LOAD_NRM = 5'd25;
  localparam logic [4:0] S_TXRD   = 5'd26;
  localparam logic [4:0] S_CREQ   = 5'd27;
  localparam logic [4:0] S_CRD    = 5'd28;
  localparam logic [4:0] S_STEST  = 5'd29;
  localparam logic [4:0] S_SWR    = 5'd30;

  localparam logic [31:0] GL_NEVER    = 32'h0000_0200;
  localparam logic [31:0] GL_LESS     = 32'h0000_0201;
  localparam logic [31:0] GL_EQUAL    = 32'h0000_0202;
  localparam logic [31:0] GL_LEQUAL   = 32'h0000_0203;
  localparam logic [31:0] GL_GREATER  = 32'h0000_0204;
  localparam logic [31:0] GL_NOTEQUAL = 32'h0000_0205;
  localparam logic [31:0] GL_GEQUAL   = 32'h0000_0206;
  localparam logic [31:0] GL_ALWAYS   = 32'h0000_0207;
  localparam logic [31:0] GL_FRONT    = 32'h0000_0404;
  localparam logic [31:0] GL_BACK     = 32'h0000_0405;
  localparam logic [31:0] GL_BOTH     = 32'h0000_0408;
  localparam logic [31:0] GL_CW       = 32'h0000_0900;
  localparam logic [31:0] GL_TRIANGLES = 32'h0000_0004;
  localparam logic [31:0] GL_LINEAR    = 32'h0000_2601;
  localparam logic [31:0] GL_SPHERE_MAP = 32'h0000_2402;
  localparam logic [31:0] GL_MODULATE  = 32'h0000_2100;
  localparam logic [31:0] GL_DECAL     = 32'h0000_2101;
  localparam logic [31:0] GL_BLEND     = 32'h0000_0BE2;
  localparam logic [31:0] GL_ADD       = 32'h0000_0104;
  localparam logic [31:0] GL_ZERO     = 32'h0000_0000;
  localparam logic [31:0] GL_ONE      = 32'h0000_0001;
  localparam logic [31:0] GL_KEEP      = 32'h0000_1E00;
  localparam logic [31:0] GL_REPLACE   = 32'h0000_1E01;
  localparam logic [31:0] GL_INCR      = 32'h0000_1E02;
  localparam logic [31:0] GL_DECR      = 32'h0000_1E03;
  localparam logic [31:0] GL_INVERT    = 32'h0000_150A;
  localparam logic [31:0] GL_INCR_WRAP = 32'h0000_8507;
  localparam logic [31:0] GL_DECR_WRAP = 32'h0000_8508;
  localparam logic [31:0] GL_SRC_COLOR           = 32'h0000_0300;
  localparam logic [31:0] GL_ONE_MINUS_SRC_COLOR = 32'h0000_0301;
  localparam logic [31:0] GL_SRC_ALPHA           = 32'h0000_0302;
  localparam logic [31:0] GL_ONE_MINUS_SRC_ALPHA = 32'h0000_0303;
  localparam logic [31:0] GL_DST_ALPHA           = 32'h0000_0304;
  localparam logic [31:0] GL_ONE_MINUS_DST_ALPHA = 32'h0000_0305;
  localparam logic [31:0] GL_DST_COLOR           = 32'h0000_0306;
  localparam logic [31:0] GL_ONE_MINUS_DST_COLOR = 32'h0000_0307;
  localparam logic [31:0] GL_SRC_ALPHA_SATURATE  = 32'h0000_0308;

  localparam logic signed [63:0] SCREEN_MAX = 64'sd536_870_912;
  localparam logic signed [63:0] WMAX = 64'(FRAME_W) - 64'sd1;
  localparam logic signed [63:0] HMAX = 64'(FRAME_H) - 64'sd1;
  localparam logic signed [63:0] AREA_MIN = 64'sd268_435_456;

  logic [4:0]  state_q;
  logic [6:0]  cfg_q;
  logic [31:0] rem_q;
  logic [31:0] next_idx_q;
  logic [1:0]  vseq_q;
  logic [2:0]  vphase_q;
  logic        done_q;
  logic [3:0]  mat_load_q;

  logic [3:0]  job_mask_q;
  logic [31:0] ja_vaddr_q [0:4];
  logic [31:0] ja_info_q [0:4];

  logic signed [31:0] mat_q [0:47];
  logic signed [31:0] vp_x_q;
  logic signed [31:0] vp_y_q;
  logic signed [31:0] vp_w_q;
  logic signed [31:0] vp_h_q;
  logic signed [31:0] dr_near_q;
  logic signed [31:0] dr_far_q;
  logic        depth_test_q;
  logic [31:0] depth_func_q;
  logic        depth_mask_q;
  logic        blend_q;
  logic [31:0] blend_src_q;
  logic [31:0] blend_dst_q;
  logic        alpha_test_q;
  logic [31:0] alpha_func_q;
  logic [7:0]  alpha_ref_q;
  logic [31:0] dst_col_c;
  logic [31:0] blend_c;
  logic        cull_face_q;
  logic [31:0] cull_mode_q;
  logic [31:0] front_face_q;
  logic        scissor_test_q;
  logic signed [31:0] sc_x_q;
  logic signed [31:0] sc_y_q;
  logic signed [31:0] sc_w_q;
  logic signed [31:0] sc_h_q;
  logic        stencil_test_q;
  logic [31:0] stencil_func_q;
  logic [7:0]  stencil_ref_q;
  logic [7:0]  stencil_mask_q;
  logic [31:0] stencil_fail_q;
  logic [31:0] stencil_zfail_q;
  logic [31:0] stencil_zpass_q;
  logic [7:0]  stencil_wmask_q;

  logic        tex_en_q;
  logic [31:0] tex_bind_q;
  logic        tex_on_q;
  logic [15:0] tex_w_q;
  logic [15:0] tex_h_q;
  logic [1:0]  tex_ws_q;
  logic [1:0]  tex_wt_q;
  logic [31:0] tex_base_q;
  logic        tex1_en_q;
  logic [31:0] tex1_bind_q;
  logic        tex1_on_q;
  logic [15:0] tex1_w_q;
  logic [15:0] tex1_h_q;
  logic [1:0]  tex1_ws_q;
  logic [1:0]  tex1_wt_q;
  logic [31:0] tex1_base_q;
  logic [31:0] texenv0_q;
  logic [31:0] texenv1_q;
  logic [23:0] texenvc0_q;
  logic [23:0] texenvc1_q;
  /* Per-unit combine configuration, packed as described in gpu_pkg.sv:
   * mode word [7:0]=combine_rgb,[15:8]=combine_alpha;
   * src_rgb/src_alpha/operand_rgb/operand_alpha words [7:0]=arg0,[15:8]=arg1,[23:16]=arg2;
   * scale word [7:0]=rgb_scale,[15:8]=alpha_scale (0=1.0,1=2.0,2=4.0). */
  logic [31:0] combine_mode_0_q;
  logic [31:0] combine_src_rgb_0_q;
  logic [31:0] combine_src_alpha_0_q;
  logic [31:0] combine_operand_rgb_0_q;
  logic [31:0] combine_operand_alpha_0_q;
  logic [31:0] combine_scale_0_q;
  logic [31:0] combine_mode_1_q;
  logic [31:0] combine_src_rgb_1_q;
  logic [31:0] combine_src_alpha_1_q;
  logic [31:0] combine_operand_rgb_1_q;
  logic [31:0] combine_operand_alpha_1_q;
  logic [31:0] combine_scale_1_q;
  /* Per-unit texgen: enable bit per unit, mode per unit. */
  logic [1:0]  texgen_en_q;
  logic [31:0] texgen_mode_0_q;
  logic [31:0] texgen_mode_1_q;
  logic [31:0] tex0_q;
  logic        fetch1_q;
  logic        setup_phase_q;
  logic        txaddr_q;
  logic [31:0] txaddr_c;
  logic [31:0] txaddr1_c;
  logic [31:0] texel_c;

  logic        fog_en_q;
  logic [31:0] fog_mode_q;
  logic [7:0]  fog_r_q;
  logic [7:0]  fog_g_q;
  logic [7:0]  fog_b_q;
  logic [7:0]  fog_a_q;
  logic [31:0] fog_start_q;
  logic [31:0] fog_end_q;
  logic        fog_on_c;
  logic [31:0] fogf_q;
  logic [31:0] fog_col_c;
  logic [31:0] scan_col_c;

  logic signed [31:0] pvtx_q [0:3];
  logic [31:0] pcol_q;
  logic [31:0] pcol_raw_q;
  logic signed [31:0] puv_q [0:1];
  logic signed [31:0] puv1_q [0:1];
  logic signed [31:0] pnrm_q [0:3];
  logic [2:0]  mac_q;
  logic signed [63:0] pacc_q [0:3];
  logic signed [63:0] mac_prod [0:3];
  logic signed [63:0] mac_sum [0:3];
  logic signed [63:0] mac_prod_nrm [0:3];
  logic signed [63:0] mac_sum_nrm [0:3];
  /* Accumulator for the normal-matrix (eye-space normal) pass used by
   * sphere texgen. */
  logic signed [63:0] pacc_nrm_q [0:3];
  logic signed [31:0] eye_nrm_q [0:3];
  logic signed [31:0] cx_q;
  logic signed [31:0] cy_q;
  logic signed [31:0] cz_q;
  logic signed [31:0] cw_q;
  logic        cbad_q;
  logic signed [31:0] ndc_x_q;
  logic signed [31:0] ndc_y_q;
  logic signed [31:0] ndc_z_q;

  logic signed [31:0] vx_q [0:2];
  logic signed [31:0] vy_q [0:2];
  // Three vertices, ten Q16.16 attributes each:
  // z, r, g, b, a, u0, v0, fog, u1, v1.
  logic signed [31:0] vatt_q [0:29];
  logic [2:0]  vbad_q;

  logic [31:0] xmin_q;
  logic [31:0] xmax_q;
  logic [31:0] ymin_q;
  logic [31:0] ymax_q;
  logic signed [63:0] area_q;
  logic signed [31:0] dx0_q;
  logic signed [31:0] dy0_q;
  logic signed [63:0] incx_q [0:2];
  logic signed [63:0] incy_q [0:2];
  logic signed [63:0] rowe_q [0:2];
  logic signed [63:0] cure_q [0:2];
  logic signed [31:0] g1x_q;
  logic signed [31:0] g1y_q;
  logic signed [31:0] g2x_q;
  logic signed [31:0] g2y_q;
  logic signed [31:0] agx_q [0:9];
  logic signed [31:0] agy_q [0:9];
  logic signed [63:0] arow_q [0:9];
  logic signed [63:0] acur_q [0:9];
  logic [3:0]  sel_q;

  logic [31:0] px_q;
  logic [31:0] py_q;
  logic        inside_q;
  logic signed [63:0] pz_q;
  logic [31:0] pcolor_q;
  logic [31:0] zaddr_q;
  logic [31:0] caddr_q;
  logic [23:0] dst_z_q;
  logic [7:0]  dst_st_q;
  logic [31:0] z_word_q;
  logic        z_dirty_q;
  logic        st_act_c;
  logic        dp_act_c;
  logic        st_pass_c;
  logic        dp_pass_c;
  logic [7:0]  st_fail_c;
  logic [7:0]  st_zfail_c;
  logic [7:0]  st_zpass_c;
  logic [31:0] tex_col_c;

  logic        rd_req;
  logic [31:0] rd_req_addr;
  logic [3:0]  rd_req_beats;
  logic        rd_done;
  logic [1:0]  rd_state_q;
  logic [31:0] rd_addr_q;
  logic [3:0]  rd_beats_q;
  logic [2:0]  rd_beat_q;
  logic [191:0] rd_buf_q;
  logic [2:0]  pos_off_q;
  logic [2:0]  col_off_q;
  logic [2:0]  uv_off_q;
  logic [2:0]  uv1_off_q;

  logic        wr_req;
  logic [31:0] wr_req_addr;
  logic [31:0] wr_req_data;
  logic        wr_done;
  logic [2:0]  wr_state_q;
  logic [31:0] wr_addr_q;
  logic [31:0] wr_data_q;

  logic signed [31:0] qx_pos;
  logic signed [31:0] qy_pos;
  logic signed [31:0] qz_pos;
  logic signed [31:0] qu_tex;
  logic signed [31:0] qv_tex;
  logic signed [31:0] qu_tex1;
  logic signed [31:0] qv_tex1;
  logic signed [31:0] q_cfg;

  logic [31:0] pos_fx_c;
  logic [31:0] pos_fy_c;
  logic [31:0] pos_fz_c;
  logic [31:0] col_c;
  logic [31:0] uv_u_c;
  logic [31:0] uv_v_c;
  logic [31:0] uv1_u_c;
  logic [31:0] uv1_v_c;

  logic [31:0] a_pos_c;
  logic [31:0] a_col_c;
  logic [31:0] a_uv_c;
  logic [31:0] a_uv1_c;
  logic [31:0] a_nrm_c;
  logic [3:0]  pos_beats_c;
  logic [3:0]  col_beats_c;
  logic [3:0]  uv_beats_c;
  logic [3:0]  uv1_beats_c;
  logic [3:0]  nrm_beats_c;

  logic signed [63:0] std_area_c;
  logic signed [63:0] e0i_c;
  logic signed [63:0] e1i_c;
  logic signed [63:0] e2i_c;
  logic signed [63:0] bx0_c;
  logic signed [63:0] bx1_c;
  logic signed [63:0] by0_c;
  logic signed [63:0] by1_c;
  logic        cull_kill_c;

  logic signed [31:0] attr_v0_c;
  logic signed [31:0] attr_v1_c;
  logic signed [31:0] attr_v2_c;
  logic signed [63:0] attr_d1_c;
  logic signed [63:0] attr_d2_c;
  logic signed [31:0] attr_gx_c;
  logic signed [31:0] attr_gy_c;
  logic signed [63:0] attr_t_c;

  logic signed [47:0] pd_num [0:2];
  logic signed [47:0] pd_den;
  logic signed [47:0] pd_quot [0:2];
  logic        pd_done [0:2];
  logic        pd_busy [0:2];
  logic        pd_start;

  logic signed [63:0] gd_num [0:3];
  logic signed [63:0] gd_den;
  logic signed [63:0] gd_quot [0:3];
  logic        gd_done [0:3];
  logic        gd_busy [0:3];
  logic        gd_start;

  logic signed [47:0] fd_num;
  logic signed [47:0] fd_den;
  logic signed [47:0] fd_quot;
  logic        fd_done;
  logic        fd_busy;
  logic        fd_start;

  assign o_draw_ready = (state_q == S_IDLE) && !done_q;
  assign o_draw_done  = done_q;
  assign o_tex_handle = setup_phase_q ? tex1_bind_q : tex_bind_q;
  assign fog_on_c     = fog_en_q && (fog_mode_q == GL_LINEAR);

  assign m_araddr  = rd_addr_q;
  assign m_arvalid = (rd_state_q == 2'd1);
  assign m_arlen   = 8'(rd_beats_q - 4'd1);
  assign m_arsize  = 3'd3;
  assign m_arburst = 2'b01;
  assign m_rready  = (rd_state_q == 2'd2);

  assign m_awaddr  = wr_addr_q;
  assign m_awvalid = (wr_state_q == 3'd1) || (wr_state_q == 3'd2);
  assign m_awlen   = 8'd0;
  assign m_awsize  = 3'd2;
  assign m_awburst = 2'b01;
  assign m_wdata   = wr_addr_q[2] ? {wr_data_q, 32'h0} : {32'h0, wr_data_q};
  assign m_wstrb   = wr_addr_q[2] ? 8'hF0 : 8'h0F;
  assign m_wvalid  = (wr_state_q == 3'd1) || (wr_state_q == 3'd3);
  assign m_wlast   = 1'b1;
  assign m_bready  = (wr_state_q == 3'd4);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_state_q <= 2'd0;
      rd_addr_q  <= 32'h0;
      rd_beats_q <= 4'd0;
      rd_beat_q  <= 3'd0;
      rd_buf_q   <= 192'h0;
      rd_done    <= 1'b0;
    end else begin
      rd_done <= 1'b0;
      case (rd_state_q)
        2'd0: begin
          if (rd_req) begin
            rd_addr_q  <= rd_req_addr & 32'hFFFF_FFF8;
            rd_beats_q <= rd_req_beats;
            rd_beat_q  <= 3'd0;
            rd_buf_q   <= 192'h0;
            rd_state_q <= 2'd1;
          end
        end
        2'd1: begin
          if (m_arready) begin
            rd_state_q <= 2'd2;
          end
        end
        2'd2: begin
          if (m_rvalid) begin
            rd_buf_q[rd_beat_q * 64 +: 64] <= m_rdata;
            if (rd_beat_q + 3'd1 == rd_beats_q[2:0]) begin
              rd_state_q <= 2'd0;
              rd_done    <= 1'b1;
            end else begin
              rd_beat_q <= rd_beat_q + 3'd1;
            end
          end
        end
        default: begin
          rd_state_q <= 2'd0;
        end
      endcase
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wr_state_q <= 3'd0;
      wr_addr_q  <= 32'h0;
      wr_data_q  <= 32'h0;
      wr_done    <= 1'b0;
    end else begin
      wr_done <= 1'b0;
      case (wr_state_q)
        3'd0: begin
          if (wr_req) begin
            wr_addr_q  <= wr_req_addr;
            wr_data_q  <= wr_req_data;
            wr_state_q <= 3'd1;
          end
        end
        3'd1: begin
          if (m_awready && m_wready) begin
            wr_state_q <= 3'd4;
          end else if (m_awready) begin
            wr_state_q <= 3'd3;
          end else if (m_wready) begin
            wr_state_q <= 3'd2;
          end
        end
        3'd2: begin
          if (m_awready) begin
            wr_state_q <= 3'd4;
          end
        end
        3'd3: begin
          if (m_wready) begin
            wr_state_q <= 3'd4;
          end
        end
        3'd4: begin
          if (m_bvalid) begin
            wr_state_q <= 3'd0;
            wr_done    <= 1'b1;
          end
        end
        default: begin
          wr_state_q <= 3'd0;
        end
      endcase
    end
  end

  always_comb begin
    pos_fx_c = rd_buf_q[pos_off_q * 8 +: 32];
    pos_fy_c = rd_buf_q[pos_off_q * 8 + 32 +: 32];
    pos_fz_c = rd_buf_q[pos_off_q * 8 + 64 +: 32];
    col_c    = rd_buf_q[col_off_q * 8 +: 32];
    uv_u_c   = rd_buf_q[uv_off_q * 8 +: 32];
    uv_v_c   = rd_buf_q[uv_off_q * 8 + 32 +: 32];
    uv1_u_c  = rd_buf_q[uv1_off_q * 8 +: 32];
    uv1_v_c  = rd_buf_q[uv1_off_q * 8 + 32 +: 32];
  end

  logic [31:0] cfg_f_c;

  always_comb begin
    cfg_f_c = (cfg_q < 7'd16) ? i_mat_value : i_st_value;
  end

  gpu_f2q u_f2q_px (
    .i_f(pos_fx_c),
    .o_q(qx_pos)
  );

  gpu_f2q u_f2q_py (
    .i_f(pos_fy_c),
    .o_q(qy_pos)
  );

  gpu_f2q u_f2q_pz (
    .i_f(pos_fz_c),
    .o_q(qz_pos)
  );

  gpu_f2q u_f2q_u0 (
    .i_f(uv_u_c),
    .o_q(qu_tex)
  );

  gpu_f2q u_f2q_v0 (
    .i_f(uv_v_c),
    .o_q(qv_tex)
  );

  gpu_f2q u_f2q_u1 (
    .i_f(uv1_u_c),
    .o_q(qu_tex1)
  );

  gpu_f2q u_f2q_v1 (
    .i_f(uv1_v_c),
    .o_q(qv_tex1)
  );

  gpu_f2q u_f2q_cfg (
    .i_f(cfg_f_c),
    .o_q(q_cfg)
  );

  gpu_div #(
    .W(48)
  ) u_pd0 (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(pd_start),
    .i_num(pd_num[0]),
    .i_den(pd_den),
    .o_done(pd_done[0]),
    .o_busy(pd_busy[0]),
    .o_quot(pd_quot[0])
  );

  gpu_div #(
    .W(48)
  ) u_pd1 (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(pd_start),
    .i_num(pd_num[1]),
    .i_den(pd_den),
    .o_done(pd_done[1]),
    .o_busy(pd_busy[1]),
    .o_quot(pd_quot[1])
  );

  gpu_div #(
    .W(48)
  ) u_pd2 (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(pd_start),
    .i_num(pd_num[2]),
    .i_den(pd_den),
    .o_done(pd_done[2]),
    .o_busy(pd_busy[2]),
    .o_quot(pd_quot[2])
  );

  gpu_div #(
    .W(64)
  ) u_gd0 (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(gd_start),
    .i_num(gd_num[0]),
    .i_den(gd_den),
    .o_done(gd_done[0]),
    .o_busy(gd_busy[0]),
    .o_quot(gd_quot[0])
  );

  gpu_div #(
    .W(64)
  ) u_gd1 (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(gd_start),
    .i_num(gd_num[1]),
    .i_den(gd_den),
    .o_done(gd_done[1]),
    .o_busy(gd_busy[1]),
    .o_quot(gd_quot[1])
  );

  gpu_div #(
    .W(64)
  ) u_gd2 (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(gd_start),
    .i_num(gd_num[2]),
    .i_den(gd_den),
    .o_done(gd_done[2]),
    .o_busy(gd_busy[2]),
    .o_quot(gd_quot[2])
  );

  gpu_div #(
    .W(64)
  ) u_gd3 (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(gd_start),
    .i_num(gd_num[3]),
    .i_den(gd_den),
    .o_done(gd_done[3]),
    .o_busy(gd_busy[3]),
    .o_quot(gd_quot[3])
  );

  gpu_div #(
    .W(48)
  ) u_fd (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(fd_start),
    .i_num(fd_num),
    .i_den(fd_den),
    .o_done(fd_done),
    .o_busy(fd_busy),
    .o_quot(fd_quot)
  );

  function automatic logic signed [31:0] sat32(input logic signed [63:0] v);
    if (v > 64'sd2_147_483_647) begin
      sat32 = 32'sh7FFF_FFFF;
    end else if (v < -64'sd2_147_483_648) begin
      sat32 = -32'sh8000_0000;
    end else begin
      sat32 = v[31:0];
    end
  endfunction

  function automatic logic [23:0] to_depth(input logic signed [63:0] v);
    if (v <= 64'sd0) begin
      to_depth = 24'h00_0000;
    end else if (v >= 64'sd65_536) begin
      to_depth = 24'hFF_FFFF;
    end else begin
      to_depth = 24'((v[31:0] << 8) & 32'h00FF_FFFF);
    end
  endfunction

  function automatic logic [7:0] to_u8(input logic signed [63:0] v);
    logic signed [63:0] t;
    t = v >>> 16;
    if (t <= 64'sd0) begin
      to_u8 = 8'h00;
    end else if (t >= 64'sd255) begin
      to_u8 = 8'hFF;
    end else begin
      to_u8 = t[7:0];
    end
  endfunction

  function automatic logic signed [31:0] grad32(
    input logic signed [31:0] g1,
    input logic signed [31:0] g2,
    input logic signed [63:0] d1,
    input logic signed [63:0] d2
  );
    logic signed [63:0] t;
    t = (64'($signed(g1)) * d1 + 64'($signed(g2)) * d2) >>> 16;
    grad32 = sat32(t);
  endfunction

  function automatic logic [15:0] wrap_tex(
    input logic signed [63:0] s,
    input logic [15:0] size,
    input logic [1:0] mode
  );
    logic [15:0] mask;
    mask = size - 16'd1;
    if (mode == 2'd0) begin
      wrap_tex = 16'(s[15:0]) & mask;
    end else if (s < 64'sd0) begin
      wrap_tex = 16'h0;
    end else if (s >= 64'($signed({48'h0, size}))) begin
      wrap_tex = size - 16'd1;
    end else begin
      wrap_tex = 16'(s);
    end
  endfunction

  function automatic logic [7:0] mod8(input logic [7:0] a, input logic [7:0] b);
    logic [15:0] p;
    p = 16'(a) * 16'(b) + 16'd128;
    mod8 = 8'((p + (p >> 8)) >> 8);
  endfunction

  function automatic logic [7:0] mix8(
    input logic [7:0] a,
    input logic [7:0] b,
    input logic [7:0] f
  );
    logic [16:0] t;
    t = 17'(a) * 17'(8'hFF - f) + 17'(b) * 17'(f);
    mix8 = 8'((t + 17'd1 + (t >> 8)) >> 8);
  endfunction

  function automatic logic [7:0] add8(input logic [7:0] a, input logic [7:0] b);
    logic [8:0] s;
    s = 9'(a) + 9'(b);
    add8 = (s >= 9'd255) ? 8'hFF : s[7:0];
  endfunction

  function automatic logic [31:0] env_apply(
    input logic [31:0] mode,
    input logic [31:0] c,
    input logic [31:0] t,
    input logic [23:0] ec
  );
    logic [7:0] r;
    logic [7:0] g;
    logic [7:0] b;
    logic [7:0] a;
    case (mode)
      GL_REPLACE: begin
        r = t[7:0];
        g = t[15:8];
        b = t[23:16];
        a = t[31:24];
      end
      GL_ADD: begin
        r = add8(c[7:0], t[7:0]);
        g = add8(c[15:8], t[15:8]);
        b = add8(c[23:16], t[23:16]);
        a = mod8(c[31:24], t[31:24]);
      end
      GL_DECAL: begin
        r = mix8(c[7:0], t[7:0], t[31:24]);
        g = mix8(c[15:8], t[15:8], t[31:24]);
        b = mix8(c[23:16], t[23:16], t[31:24]);
        a = c[31:24];
      end
      GL_BLEND: begin
        r = mix8(c[7:0], ec[7:0], t[7:0]);
        g = mix8(c[15:8], ec[15:8], t[15:8]);
        b = mix8(c[23:16], ec[23:16], t[23:16]);
        a = mod8(c[31:24], t[31:24]);
      end
      default: begin
        r = mod8(c[7:0], t[7:0]);
        g = mod8(c[15:8], t[15:8]);
        b = mod8(c[23:16], t[23:16]);
        a = mod8(c[31:24], t[31:24]);
      end
    endcase
    env_apply = {a, b, g, r};
  endfunction

  /* Select a source color for a combine stage. src_sel uses the low 8 bits of
   * the GL enum: 0x02=TEXTURE, 0x76=CONSTANT, 0x77=PRIMARY_COLOR, 0x78=PREVIOUS. */
  function automatic logic [31:0] combine_source(
    input logic [7:0] src_sel,
    input logic [31:0] prev,
    input logic [31:0] texel,
    input logic [31:0] ec,
    input logic [31:0] primary
  );
    case (src_sel)
      8'h02: combine_source = texel;
      8'h76: combine_source = ec;
      8'h77: combine_source = primary;
      8'h78: combine_source = prev;
      default: combine_source = 32'h0;
    endcase
  endfunction

  /* Apply a combine operand transform to a color. operand uses low 8 bits:
   * 0x00=SRC_COLOR, 0x01=ONE_MINUS_SRC_COLOR, 0x02=SRC_ALPHA, 0x03=ONE_MINUS_SRC_ALPHA. */
  function automatic logic [31:0] combine_operand(
    input logic [31:0] color,
    input logic [7:0] operand
  );
    logic [7:0] a;
    a = color[31:24];
    case (operand)
      8'h00: combine_operand = color;
      8'h01: combine_operand = {8'hFF - color[31:24], 8'hFF - color[23:16],
                                8'hFF - color[15:8], 8'hFF - color[7:0]};
      8'h02: combine_operand = {a, a, a, a};
      8'h03: combine_operand = {8'hFF - a, 8'hFF - a, 8'hFF - a, 8'hFF - a};
      default: combine_operand = color;
    endcase
  endfunction

  /* Evaluate the RGB combine function for one channel group. mode uses low 8 bits:
   * 0x01=REPLACE, 0x00=MODULATE, 0x04=ADD, 0x74=ADD_SIGNED, 0x75=INTERPOLATE,
   * 0xE7=SUBTRACT. scale_enc: 0=1.0, 1=2.0, 2=4.0. The upper byte of each
   * packed argument is reserved, so keep 32-bit ports and ignore it. */
  /* verilator lint_off UNUSEDSIGNAL */
  function automatic logic [31:0] combine_rgb(
    input logic [7:0] mode,
    input logic [31:0] arg0,
    input logic [31:0] arg1,
    input logic [31:0] arg2,
    input logic [7:0] scale_enc
  );
    logic [7:0] r, g, b;
    logic [9:0] t10;
    logic [15:0] p;
    begin
      case (mode)
        8'h01: begin
          r = arg0[7:0]; g = arg0[15:8]; b = arg0[23:16];
        end
        8'h00: begin
          p = 16'(arg0[7:0]) * 16'(arg1[7:0]);
          r = 8'((p + 16'd128 + (p >> 8)) >> 8);
          p = 16'(arg0[15:8]) * 16'(arg1[15:8]);
          g = 8'((p + 16'd128 + (p >> 8)) >> 8);
          p = 16'(arg0[23:16]) * 16'(arg1[23:16]);
          b = 8'((p + 16'd128 + (p >> 8)) >> 8);
        end
        8'h04: begin
          t10 = 10'(arg0[7:0]) + 10'(arg1[7:0]);
          r = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
          t10 = 10'(arg0[15:8]) + 10'(arg1[15:8]);
          g = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
          t10 = 10'(arg0[23:16]) + 10'(arg1[23:16]);
          b = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
        end
        8'h74: begin
          t10 = 10'(arg0[7:0]) + 10'(arg1[7:0]);
          if (t10 < 10'd128) r = 8'h00;
          else if (t10 >= 10'd383) r = 8'hFF;
          else r = 8'(t10 - 10'd128);
          t10 = 10'(arg0[15:8]) + 10'(arg1[15:8]);
          if (t10 < 10'd128) g = 8'h00;
          else if (t10 >= 10'd383) g = 8'hFF;
          else g = 8'(t10 - 10'd128);
          t10 = 10'(arg0[23:16]) + 10'(arg1[23:16]);
          if (t10 < 10'd128) b = 8'h00;
          else if (t10 >= 10'd383) b = 8'hFF;
          else b = 8'(t10 - 10'd128);
        end
        8'hE7: begin
          r = (arg0[7:0] <= arg1[7:0]) ? 8'h00 : 8'(arg0[7:0] - arg1[7:0]);
          g = (arg0[15:8] <= arg1[15:8]) ? 8'h00 : 8'(arg0[15:8] - arg1[15:8]);
          b = (arg0[23:16] <= arg1[23:16]) ? 8'h00 : 8'(arg0[23:16] - arg1[23:16]);
        end
        8'h75: begin
          logic [16:0] t;
          t = 17'(arg1[7:0]) * 17'(8'hFF - arg2[7:0]) + 17'(arg0[7:0]) * 17'(arg2[7:0]);
          r = 8'((t + 17'd1 + (t >> 8)) >> 8);
          t = 17'(arg1[15:8]) * 17'(8'hFF - arg2[15:8]) + 17'(arg0[15:8]) * 17'(arg2[15:8]);
          g = 8'((t + 17'd1 + (t >> 8)) >> 8);
          t = 17'(arg1[23:16]) * 17'(8'hFF - arg2[23:16]) + 17'(arg0[23:16]) * 17'(arg2[23:16]);
          b = 8'((t + 17'd1 + (t >> 8)) >> 8);
        end
        default: begin
          r = arg0[7:0]; g = arg0[15:8]; b = arg0[23:16];
        end
      endcase
      case (scale_enc)
        8'd1: begin
          t10 = 10'(r) << 1;
          r = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
          t10 = 10'(g) << 1;
          g = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
          t10 = 10'(b) << 1;
          b = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
        end
        8'd2: begin
          t10 = 10'(r) << 2;
          r = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
          t10 = 10'(g) << 2;
          g = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
          t10 = 10'(b) << 2;
          b = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
        end
        default: begin
        end
      endcase
      combine_rgb = {8'h00, b, g, r};
    end
  endfunction
  /* verilator lint_on UNUSEDSIGNAL */

  /* Evaluate the alpha combine function. */
  function automatic logic [7:0] combine_alpha(
    input logic [7:0] mode,
    input logic [7:0] arg0,
    input logic [7:0] arg1,
    input logic [7:0] arg2,
    input logic [7:0] scale_enc
  );
    logic [9:0] t10;
    logic [15:0] p;
    begin
      case (mode)
        8'h01: combine_alpha = arg0;
        8'h00: begin
          p = 16'(arg0) * 16'(arg1);
          combine_alpha = 8'((p + 16'd128 + (p >> 8)) >> 8);
        end
        8'h04: begin
          p = 16'(arg0) + 16'(arg1);
          combine_alpha = (p >= 16'd255) ? 8'hFF : p[7:0];
        end
        8'h74: begin
          p = 16'(arg0) + 16'(arg1);
          if (p < 16'd128) combine_alpha = 8'h00;
          else if (p >= 16'd383) combine_alpha = 8'hFF;
          else combine_alpha = 8'(p - 16'd128);
        end
        8'h75: begin
          logic [16:0] t;
          t = 17'(arg1) * 17'(8'hFF - arg2) + 17'(arg0) * 17'(arg2);
          combine_alpha = 8'((t + 17'd1 + (t >> 8)) >> 8);
        end
        8'hE7: combine_alpha = (arg0 <= arg1) ? 8'h00 : 8'(arg0 - arg1);
        default: combine_alpha = arg0;
      endcase
      case (scale_enc)
        8'd1: begin
          t10 = 10'(combine_alpha) << 1;
          combine_alpha = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
        end
        8'd2: begin
          t10 = 10'(combine_alpha) << 2;
          combine_alpha = (t10 >= 10'd255) ? 8'hFF : t10[7:0];
        end
        default: begin
        end
      endcase
    end
  endfunction

  /* Full per-unit combine evaluation. Returns the combined RGBA color.
   * cmode = packed combine mode word [7:0]=combine_rgb,[15:8]=combine_alpha.
   * src_rgb = packed source RGB word. src_alpha = packed source alpha word.
   * opr_rgb = packed operand RGB word. opr_alpha = packed operand alpha word.
   * scl = packed scale word [7:0]=rgb_scale,[15:8]=alpha_scale.
   * Reserved state bits stay in the 32-bit packed words. */
  /* verilator lint_off UNUSEDSIGNAL */
  function automatic logic [31:0] combine_apply(
    input logic [31:0] cmode,
    input logic [31:0] src_rgb,
    input logic [31:0] src_alpha,
    input logic [31:0] opr_rgb,
    input logic [31:0] opr_alpha,
    input logic [31:0] scl,
    input logic [31:0] prev,
    input logic [31:0] texel,
    input logic [31:0] ec,
    input logic [31:0] primary
  );
    logic [31:0] s0, s1, s2;
    logic [31:0] o0, o1, o2;
    logic [7:0] a0, a1, a2;
    logic [31:0] rgb_res;
    logic [7:0] alpha_res;
    begin
      /* Source selection for RGB. */
      s0 = combine_source(src_rgb[7:0], prev, texel, ec, primary);
      s1 = combine_source(src_rgb[15:8], prev, texel, ec, primary);
      s2 = combine_source(src_rgb[23:16], prev, texel, ec, primary);
      /* Operand transforms for RGB. */
      o0 = combine_operand(s0, opr_rgb[7:0]);
      o1 = combine_operand(s1, opr_rgb[15:8]);
      o2 = combine_operand(s2, opr_rgb[23:16]);
      /* RGB combine returns {8'h00, b, g, r}. */
      rgb_res = combine_rgb(cmode[7:0], o0, o1, o2, scl[7:0]);

      /* Source selection for alpha: extract alpha channel of each source. */
      a0 = combine_source(src_alpha[7:0], prev, texel, ec, primary)[31:24];
      a1 = combine_source(src_alpha[15:8], prev, texel, ec, primary)[31:24];
      a2 = combine_source(src_alpha[23:16], prev, texel, ec, primary)[31:24];
      /* Operand transforms for alpha: replicate alpha into every channel so
       * both color-based and alpha-based operand selects pick the same value. */
      o0 = combine_operand({4{a0}}, opr_alpha[7:0]);
      o1 = combine_operand({4{a1}}, opr_alpha[15:8]);
      o2 = combine_operand({4{a2}}, opr_alpha[23:16]);
      /* Alpha combine. */
      alpha_res = combine_alpha(cmode[15:8], o0[7:0], o1[7:0], o2[7:0], scl[15:8]);

      /* Pack result: {alpha, blue, green, red}. */
      combine_apply = {alpha_res, rgb_res[23:16], rgb_res[15:8], rgb_res[7:0]};
    end
  endfunction
  /* verilator lint_on UNUSEDSIGNAL */

  function automatic logic tex_meta_ok(
    input logic        hit,
    input logic [31:0] wh,
    input logic [31:0] fmt,
    input logic [31:0] smp
  );
    tex_meta_ok = hit && (fmt[31:8] == 24'h0) && (fmt[7:0] != 8'h0) &&
                  (smp[31:12] == 20'h0) &&
                  (smp[3:0] <= 4'd5) && (smp[7:4] <= 4'd5) &&
                  (smp[9:8] <= 2'd2) && (smp[11:10] <= 2'd2) &&
                  (wh[15:0] != 16'h0) && (wh[31:16] != 16'h0);
  endfunction

  function automatic logic [7:0] blend_factor(
    input logic [31:0] mode,
    input logic [7:0]  sc,
    input logic [7:0]  dc,
    input logic [7:0]  sa,
    input logic [7:0]  da,
    input logic        src_side
  );
    logic [7:0] sat;
    sat = (sa < (8'hFF - da)) ? sa : (8'hFF - da);
    case (mode)
      GL_ZERO:                blend_factor = 8'h00;
      GL_ONE:                 blend_factor = 8'hFF;
      GL_SRC_COLOR:           blend_factor = sc;
      GL_ONE_MINUS_SRC_COLOR: blend_factor = 8'hFF - sc;
      GL_SRC_ALPHA:           blend_factor = sa;
      GL_ONE_MINUS_SRC_ALPHA: blend_factor = 8'hFF - sa;
      GL_DST_ALPHA:           blend_factor = da;
      GL_ONE_MINUS_DST_ALPHA: blend_factor = 8'hFF - da;
      GL_DST_COLOR:           blend_factor = dc;
      GL_ONE_MINUS_DST_COLOR: blend_factor = 8'hFF - dc;
      GL_SRC_ALPHA_SATURATE:  blend_factor = src_side ? sat : 8'h00;
      default:                blend_factor = 8'h00;
    endcase
  endfunction

  function automatic logic alpha_pass(
    input logic [7:0]  a,
    input logic [31:0] func,
    input logic [7:0]  aref
  );
    case (func)
      GL_NEVER:    alpha_pass = 1'b0;
      GL_LESS:     alpha_pass = (a < aref);
      GL_EQUAL:    alpha_pass = (a == aref);
      GL_LEQUAL:   alpha_pass = (a <= aref);
      GL_GREATER:  alpha_pass = (a > aref);
      GL_NOTEQUAL: alpha_pass = (a != aref);
      GL_GEQUAL:   alpha_pass = (a >= aref);
      default:     alpha_pass = 1'b1;
    endcase
  endfunction

  function automatic logic st_ref_cmp(
    input logic [7:0]  s,
    input logic [7:0]  r,
    input logic [7:0]  m,
    input logic [31:0] func
  );
    logic [7:0] a;
    logic [7:0] b;
    a = r & m;
    b = s & m;
    case (func)
      GL_NEVER:    st_ref_cmp = 1'b0;
      GL_LESS:     st_ref_cmp = (a < b);
      GL_EQUAL:    st_ref_cmp = (a == b);
      GL_LEQUAL:   st_ref_cmp = (a <= b);
      GL_GREATER:  st_ref_cmp = (a > b);
      GL_NOTEQUAL: st_ref_cmp = (a != b);
      GL_GEQUAL:   st_ref_cmp = (a >= b);
      default:     st_ref_cmp = 1'b1;
    endcase
  endfunction

  function automatic logic [7:0] st_op_apply(
    input logic [31:0] op,
    input logic [7:0]  cur,
    input logic [7:0]  r,
    input logic [7:0]  wm
  );
    logic [7:0] v;
    case (op)
      GL_ZERO:      v = 8'h00;
      GL_REPLACE:   v = r;
      GL_INCR:      v = (cur == 8'hFF) ? 8'hFF : (cur + 8'h01);
      GL_DECR:      v = (cur == 8'h00) ? 8'h00 : (cur - 8'h01);
      GL_INVERT:    v = ~cur;
      GL_INCR_WRAP: v = cur + 8'h01;
      GL_DECR_WRAP: v = cur - 8'h01;
      default:      v = cur;
    endcase
    st_op_apply = (cur & ~wm) | (v & wm);
  endfunction

  function automatic logic [7:0] to_ref(input logic signed [31:0] q);
    logic signed [63:0] r;
    r = (64'($signed(q)) * 64'sd255 + 64'sd32_768) >>> 16;
    if (r <= 64'sd0) begin
      to_ref = 8'h00;
    end else if (r >= 64'sd255) begin
      to_ref = 8'hFF;
    end else begin
      to_ref = r[7:0];
    end
  endfunction

  function automatic logic signed [63:0] sat31(input logic signed [63:0] v);
    if (v > 64'sd2_147_483_647) begin
      sat31 = 64'sd2_147_483_647;
    end else if (v < -64'sd2_147_483_648) begin
      sat31 = -64'sd2_147_483_648;
    end else begin
      sat31 = v;
    end
  endfunction

  function automatic logic [7:0] fog_u8(input logic signed [31:0] q);
    logic signed [63:0] t;
    t = (64'($signed(q)) * 64'sd255 + 64'sd32_768) >>> 16;
    if (t <= 64'sd0) begin
      fog_u8 = 8'h00;
    end else if (t >= 64'sd255) begin
      fog_u8 = 8'hFF;
    end else begin
      fog_u8 = t[7:0];
    end
  endfunction

  function automatic logic [31:0] fog_mix(
    input logic [31:0] c,
    input logic [31:0] fc,
    input logic signed [31:0] fq
  );
    logic [7:0]  f;
    logic [7:0]  inv;
    logic [7:0]  a;
    logic [7:0]  b;
    logic [16:0] t;
    f = fog_u8(fq);
    inv = 8'hFF - f;
    for (int unsigned i = 0; i < 4; i++) begin
      a = c[8 * i +: 8];
      b = fc[8 * i +: 8];
      t = 17'(a) * 17'(inv) + 17'(b) * 17'(f);
      fog_mix[8 * i +: 8] = 8'((t + 17'd1 + (t >> 8)) >> 8);
    end
  endfunction

  always_comb begin
    logic [7:0]  s;
    logic [7:0]  d;
    logic [7:0]  fs;
    logic [7:0]  fd;
    logic [16:0] t;
    if (caddr_q[2]) begin
      dst_col_c = rd_buf_q[63:32];
    end else begin
      dst_col_c = rd_buf_q[31:0];
    end
    for (int unsigned ch = 0; ch < 4; ch++) begin
      s  = pcolor_q[8 * ch +: 8];
      d  = dst_col_c[8 * ch +: 8];
      fs = blend_factor(blend_src_q, s, d, pcolor_q[31:24], dst_col_c[31:24], 1'b1);
      fd = blend_factor(blend_dst_q, s, d, pcolor_q[31:24], dst_col_c[31:24], 1'b0);
      t  = 17'(s) * 17'(fs) + 17'(d) * 17'(fd);
      blend_c[8 * ch +: 8] = 8'((t + 17'd1 + (t >> 8)) >> 8);
    end
  end

  always_comb begin
    fog_col_c = {fog_a_q, fog_b_q, fog_g_q, fog_r_q};
    fd_num = 48'(sat31(64'($signed(cw_q)) - 64'($signed(fog_start_q))) <<< 16);
    fd_den = 48'(sat31(64'($signed(fog_end_q)) - 64'($signed(fog_start_q))));
  end

  always_comb begin
    scan_col_c = {to_u8(acur_q[4]), to_u8(acur_q[3]),
                  to_u8(acur_q[2]), to_u8(acur_q[1])};
  end

  always_comb begin
    logic signed [63:0] tu;
    logic signed [63:0] tv;
    logic [15:0] ti_u;
    logic [15:0] ti_v;
    tu = (64'($signed(acur_q[5])) * 64'($signed({48'h0, tex_w_q}))) >>> 16;
    tv = (64'($signed(acur_q[6])) * 64'($signed({48'h0, tex_h_q}))) >>> 16;
    ti_u = wrap_tex(tu, tex_w_q, tex_ws_q);
    ti_v = wrap_tex(tv, tex_h_q, tex_wt_q);
    txaddr_c = tex_base_q + 32'((64'(ti_v) * 64'(tex_w_q) + 64'(ti_u)) << 2);
  end

  always_comb begin
    logic signed [63:0] tu;
    logic signed [63:0] tv;
    logic [15:0] ti_u;
    logic [15:0] ti_v;
    tu = (64'($signed(acur_q[8])) * 64'($signed({48'h0, tex1_w_q}))) >>> 16;
    tv = (64'($signed(acur_q[9])) * 64'($signed({48'h0, tex1_h_q}))) >>> 16;
    ti_u = wrap_tex(tu, tex1_w_q, tex1_ws_q);
    ti_v = wrap_tex(tv, tex1_h_q, tex1_wt_q);
    txaddr1_c = tex1_base_q + 32'((64'(ti_v) * 64'(tex1_w_q) + 64'(ti_u)) << 2);
  end

  // Texture units run in order over the interpolated color, then fog is mixed
  // in before alpha test. fetch1_q says the texel now in rd_buf_q belongs to
  // unit 1; tex0_q holds unit 0's sample while unit 1 is being fetched. When
  // texenv_mode is GL_COMBINE, use the full combine evaluation; otherwise use
  // the legacy env_apply (REPLACE/MODULATE/ADD/DECAL/BLEND).
  always_comb begin
    logic [31:0] prev;
    logic [31:0] unit0_res;
    if (txaddr_q) begin
      texel_c = rd_buf_q[63:32];
    end else begin
      texel_c = rd_buf_q[31:0];
    end
    prev = pcol_raw_q;
    if (tex_on_q) begin
      if (texenv0_q[7:0] == 8'h70) begin  // GL_COMBINE low byte
        if (fetch1_q) begin
          unit0_res = combine_apply(combine_mode_0_q, combine_src_rgb_0_q,
                                    combine_src_alpha_0_q, combine_operand_rgb_0_q,
                                    combine_operand_alpha_0_q, combine_scale_0_q,
                                    prev, tex0_q,
                                    {8'h00, texenvc0_q}, prev);
        end else begin
          unit0_res = combine_apply(combine_mode_0_q, combine_src_rgb_0_q,
                                    combine_src_alpha_0_q, combine_operand_rgb_0_q,
                                    combine_operand_alpha_0_q, combine_scale_0_q,
                                    prev, texel_c,
                                    {8'h00, texenvc0_q}, prev);
        end
      end else begin
        if (fetch1_q) begin
          unit0_res = env_apply(texenv0_q, prev, tex0_q, texenvc0_q);
        end else begin
          unit0_res = env_apply(texenv0_q, prev, texel_c, texenvc0_q);
        end
      end
    end else begin
      unit0_res = prev;
    end
    if (tex1_on_q && fetch1_q) begin
      if (texenv1_q[7:0] == 8'h70) begin
        prev = combine_apply(combine_mode_1_q, combine_src_rgb_1_q,
                             combine_src_alpha_1_q, combine_operand_rgb_1_q,
                             combine_operand_alpha_1_q, combine_scale_1_q,
                             unit0_res, texel_c,
                             {8'h00, texenvc1_q}, pcol_raw_q);
      end else begin
        prev = env_apply(texenv1_q, unit0_res, texel_c, texenvc1_q);
      end
    end else begin
      prev = unit0_res;
    end
    tex_col_c = fog_on_c ? fog_mix(prev, fog_col_c, sat32(acur_q[7])) : prev;
  end

  always_comb begin
    st_act_c  = stencil_test_q && (i_z_base != 32'h0);
    dp_act_c  = depth_test_q && (i_z_base != 32'h0);
    st_pass_c = !st_act_c || st_ref_cmp(dst_st_q, stencil_ref_q, stencil_mask_q,
                                        stencil_func_q);
    dp_pass_c = 1'b1;
    if (dp_act_c) begin
      case (depth_func_q)
        GL_NEVER:    dp_pass_c = 1'b0;
        GL_LESS:     dp_pass_c = (to_depth(pz_q) < dst_z_q);
        GL_EQUAL:    dp_pass_c = (to_depth(pz_q) == dst_z_q);
        GL_LEQUAL:   dp_pass_c = (to_depth(pz_q) <= dst_z_q);
        GL_GREATER:  dp_pass_c = (to_depth(pz_q) > dst_z_q);
        GL_NOTEQUAL: dp_pass_c = (to_depth(pz_q) != dst_z_q);
        GL_GEQUAL:   dp_pass_c = (to_depth(pz_q) >= dst_z_q);
        default:     dp_pass_c = 1'b1;
      endcase
    end
    st_fail_c  = st_op_apply(stencil_fail_q, dst_st_q, stencil_ref_q, stencil_wmask_q);
    st_zfail_c = st_op_apply(stencil_zfail_q, dst_st_q, stencil_ref_q, stencil_wmask_q);
    st_zpass_c = st_op_apply(stencil_zpass_q, dst_st_q, stencil_ref_q, stencil_wmask_q);
  end

  always_comb begin
    o_st_field = 6'h0;
    o_st_index = 2'h0;
    o_mat_addr = 7'h0;
    if (state_q == S_CFG) begin
      if (cfg_q < 7'd16) begin
        o_mat_addr = cfg_q;
      end else begin
        case (cfg_q)
          7'd16: begin
            o_st_field = 6'(GPU_ST_VIEWPORT);
            o_st_index = 2'd0;
          end
          7'd17: begin
            o_st_field = 6'(GPU_ST_VIEWPORT);
            o_st_index = 2'd1;
          end
          7'd18: begin
            o_st_field = 6'(GPU_ST_VIEWPORT);
            o_st_index = 2'd2;
          end
          7'd19: begin
            o_st_field = 6'(GPU_ST_VIEWPORT);
            o_st_index = 2'd3;
          end
          7'd20: begin
            o_st_field = 6'(GPU_ST_DEPTH_RANGE);
            o_st_index = 2'd0;
          end
          7'd21: begin
            o_st_field = 6'(GPU_ST_DEPTH_RANGE);
            o_st_index = 2'd1;
          end
          7'd22: o_st_field = 6'(GPU_ST_DEPTH_TEST);
          7'd23: o_st_field = 6'(GPU_ST_DEPTH_FUNC);
          7'd24: o_st_field = 6'(GPU_ST_DEPTH_MASK);
          7'd25: o_st_field = 6'(GPU_ST_CULL_FACE);
          7'd26: o_st_field = 6'(GPU_ST_CULL_MODE);
          7'd27: o_st_field = 6'(GPU_ST_FRONT_FACE);
          7'd28: o_st_field = 6'(GPU_ST_SCISSOR_TEST);
          7'd29: begin
            o_st_field = 6'(GPU_ST_SCISSOR_BOX);
            o_st_index = 2'd0;
          end
          7'd30: begin
            o_st_field = 6'(GPU_ST_SCISSOR_BOX);
            o_st_index = 2'd1;
          end
          7'd31: begin
            o_st_field = 6'(GPU_ST_SCISSOR_BOX);
            o_st_index = 2'd2;
          end
          7'd32: begin
            o_st_field = 6'(GPU_ST_SCISSOR_BOX);
            o_st_index = 2'd3;
          end
          7'd33: o_st_field = 6'(GPU_ST_TEX2D_0);
          7'd34: o_st_field = 6'(GPU_ST_TEXBIND_0);
          7'd35: o_st_field = 6'(GPU_ST_BLEND);
          7'd36: o_st_field = 6'(GPU_ST_BLEND_SRC);
          7'd37: o_st_field = 6'(GPU_ST_BLEND_DST);
          7'd38: o_st_field = 6'(GPU_ST_ALPHA_TEST);
          7'd39: o_st_field = 6'(GPU_ST_ALPHA_FUNC);
          7'd40: o_st_field = 6'(GPU_ST_ALPHA_REF);
          7'd41: o_st_field = 6'(GPU_ST_FOG);
          7'd42: o_st_field = 6'(GPU_ST_FOG_MODE);
          7'd43: begin
            o_st_field = 6'(GPU_ST_FOG_COLOR);
            o_st_index = 2'd0;
          end
          7'd44: begin
            o_st_field = 6'(GPU_ST_FOG_COLOR);
            o_st_index = 2'd1;
          end
          7'd45: begin
            o_st_field = 6'(GPU_ST_FOG_COLOR);
            o_st_index = 2'd2;
          end
          7'd46: begin
            o_st_field = 6'(GPU_ST_FOG_COLOR);
            o_st_index = 2'd3;
          end
          7'd47: begin
            o_st_field = 6'(GPU_ST_FOG_RANGE);
            o_st_index = 2'd0;
          end
          7'd48: begin
            o_st_field = 6'(GPU_ST_FOG_RANGE);
            o_st_index = 2'd1;
          end
          7'd49: o_st_field = 6'(GPU_ST_STENCIL_TEST);
          7'd50: o_st_field = 6'(GPU_ST_STENCIL_FUNC);
          7'd51: o_st_field = 6'(GPU_ST_STENCIL_REF);
          7'd52: o_st_field = 6'(GPU_ST_STENCIL_MASK);
          7'd53: begin
            o_st_field = 6'(GPU_ST_STENCIL_OPS);
            o_st_index = 2'd0;
          end
          7'd54: begin
            o_st_field = 6'(GPU_ST_STENCIL_OPS);
            o_st_index = 2'd1;
          end
          7'd55: begin
            o_st_field = 6'(GPU_ST_STENCIL_OPS);
            o_st_index = 2'd2;
          end
          7'd56: o_st_field = 6'(GPU_ST_STENCIL_WMASK);
          7'd57: o_st_field = 6'(GPU_ST_TEX2D_1);
          7'd58: o_st_field = 6'(GPU_ST_TEXENV_0);
          7'd59: o_st_field = 6'(GPU_ST_TEXENV_1);
          7'd60: o_st_field = 6'(GPU_ST_TEXBIND_1);
          7'd61: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_0);
            o_st_index = 2'd0;
          end
          7'd62: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_0);
            o_st_index = 2'd1;
          end
          7'd63: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_0);
            o_st_index = 2'd2;
          end
          7'd64: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_0);
            o_st_index = 2'd3;
          end
          7'd65: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_1);
            o_st_index = 2'd0;
          end
          7'd66: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_1);
            o_st_index = 2'd1;
          end
          7'd67: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_1);
            o_st_index = 2'd2;
          end
          7'd68: begin
            o_st_field = 6'(GPU_ST_TEXENVCOLOR_1);
            o_st_index = 2'd3;
          end
          7'd69: o_st_field = 6'(GPU_ST_COMBINE_MODE_0);
          7'd70: o_st_field = 6'(GPU_ST_COMBINE_SRC_RGB_0);
          7'd71: o_st_field = 6'(GPU_ST_COMBINE_SRC_ALPHA_0);
          7'd72: o_st_field = 6'(GPU_ST_COMBINE_OPERAND_RGB_0);
          7'd73: o_st_field = 6'(GPU_ST_COMBINE_OPERAND_ALPHA_0);
          7'd74: o_st_field = 6'(GPU_ST_COMBINE_SCALE_0);
          7'd75: o_st_field = 6'(GPU_ST_COMBINE_MODE_1);
          7'd76: o_st_field = 6'(GPU_ST_COMBINE_SRC_RGB_1);
          7'd77: o_st_field = 6'(GPU_ST_COMBINE_SRC_ALPHA_1);
          7'd78: o_st_field = 6'(GPU_ST_COMBINE_OPERAND_RGB_1);
          7'd79: o_st_field = 6'(GPU_ST_COMBINE_OPERAND_ALPHA_1);
          7'd80: o_st_field = 6'(GPU_ST_COMBINE_SCALE_1);
          7'd81: o_st_field = 6'(GPU_ST_TEXGEN_ENABLE_0);
          7'd82: o_st_field = 6'(GPU_ST_TEXGEN_ENABLE_1);
          7'd83: o_st_field = 6'(GPU_ST_TEXGEN_MODE_0);
          7'd84: o_st_field = 6'(GPU_ST_TEXGEN_MODE_1);
          default: o_st_field = 6'(GPU_ST_STENCIL_WMASK);
        endcase
      end
    end else if (state_q == S_LOAD_MV) begin
      o_mat_addr = 7'd48 + {3'b000, mat_load_q};
    end else if (state_q == S_LOAD_NRM) begin
      o_mat_addr = 7'd64 + {3'b000, mat_load_q};
    end
  end

  always_comb begin
    a_pos_c = ja_vaddr_q[0] + 32'(64'(next_idx_q) * 64'(ja_info_q[0][15:0]));
    a_col_c = ja_vaddr_q[1] + 32'(64'(next_idx_q) * 64'(ja_info_q[1][15:0]));
    a_uv_c  = ja_vaddr_q[2] + 32'(64'(next_idx_q) * 64'(ja_info_q[2][15:0]));
    a_uv1_c = ja_vaddr_q[3] + 32'(64'(next_idx_q) * 64'(ja_info_q[3][15:0]));
    a_nrm_c = ja_vaddr_q[4] + 32'(64'(next_idx_q) * 64'(ja_info_q[4][15:0]));
    pos_beats_c = 4'(({2'b00, a_pos_c[2:0]} + 5'd11) >> 3) + 4'd1;
    col_beats_c = 4'(({2'b00, a_col_c[2:0]} + 5'd3) >> 3) + 4'd1;
    uv_beats_c  = 4'(({2'b00, a_uv_c[2:0]} + 5'd7) >> 3) + 4'd1;
    uv1_beats_c = 4'(({2'b00, a_uv1_c[2:0]} + 5'd7) >> 3) + 4'd1;
    nrm_beats_c = 4'(({2'b00, a_nrm_c[2:0]} + 5'd11) >> 3) + 4'd1;
  end

  always_comb begin
    logic signed [63:0] mnx;
    logic signed [63:0] mxx;
    logic signed [63:0] mny;
    logic signed [63:0] mxy;
    mnx = 64'($signed(vx_q[0]));
    mxx = 64'($signed(vx_q[0]));
    mny = 64'($signed(vy_q[0]));
    mxy = 64'($signed(vy_q[0]));
    if (64'($signed(vx_q[1])) < mnx) mnx = 64'($signed(vx_q[1]));
    if (64'($signed(vx_q[1])) > mxx) mxx = 64'($signed(vx_q[1]));
    if (64'($signed(vy_q[1])) < mny) mny = 64'($signed(vy_q[1]));
    if (64'($signed(vy_q[1])) > mxy) mxy = 64'($signed(vy_q[1]));
    if (64'($signed(vx_q[2])) < mnx) mnx = 64'($signed(vx_q[2]));
    if (64'($signed(vx_q[2])) > mxx) mxx = 64'($signed(vx_q[2]));
    if (64'($signed(vy_q[2])) < mny) mny = 64'($signed(vy_q[2]));
    if (64'($signed(vy_q[2])) > mxy) mxy = 64'($signed(vy_q[2]));
    mnx = mnx >>> 16;
    mxx = mxx >>> 16;
    mny = mny >>> 16;
    mxy = mxy >>> 16;
    if (mnx < 64'sd0) mnx = 64'sd0;
    if (mxx > WMAX) mxx = WMAX;
    if (mny < 64'sd0) mny = 64'sd0;
    if (mxy > HMAX) mxy = HMAX;
    if (scissor_test_q) begin
      if (mnx < 64'($signed(sc_x_q))) mnx = 64'($signed(sc_x_q));
      if (mxx > 64'($signed(sc_x_q + sc_w_q)) - 64'sd1) begin
        mxx = 64'($signed(sc_x_q + sc_w_q)) - 64'sd1;
      end
      if (mny < 64'($signed(sc_y_q))) mny = 64'($signed(sc_y_q));
      if (mxy > 64'($signed(sc_y_q + sc_h_q)) - 64'sd1) begin
        mxy = 64'($signed(sc_y_q + sc_h_q)) - 64'sd1;
      end
    end
    bx0_c = mnx;
    bx1_c = mxx;
    by0_c = mny;
    by1_c = mxy;
  end

  always_comb begin
    std_area_c = 64'((64'($signed(vx_q[1])) - 64'($signed(vx_q[0]))) *
                     (64'($signed(vy_q[2])) - 64'($signed(vy_q[0])))) -
                 64'((64'($signed(vx_q[2])) - 64'($signed(vx_q[0]))) *
                     (64'($signed(vy_q[1])) - 64'($signed(vy_q[0]))));
    e0i_c = 64'(((bx0_c <<< 16) + 64'sd32768 - 64'($signed(vx_q[1]))) *
                (64'($signed(vy_q[2])) - 64'($signed(vy_q[1])))) -
            64'(((by0_c <<< 16) + 64'sd32768 - 64'($signed(vy_q[1]))) *
                (64'($signed(vx_q[2])) - 64'($signed(vx_q[1]))));
    e1i_c = 64'(((bx0_c <<< 16) + 64'sd32768 - 64'($signed(vx_q[2]))) *
                (64'($signed(vy_q[0])) - 64'($signed(vy_q[2])))) -
            64'(((by0_c <<< 16) + 64'sd32768 - 64'($signed(vy_q[2]))) *
                (64'($signed(vx_q[0])) - 64'($signed(vx_q[2]))));
    e2i_c = 64'(((bx0_c <<< 16) + 64'sd32768 - 64'($signed(vx_q[0]))) *
                (64'($signed(vy_q[1])) - 64'($signed(vy_q[0])))) -
            64'(((by0_c <<< 16) + 64'sd32768 - 64'($signed(vy_q[0]))) *
                (64'($signed(vx_q[1])) - 64'($signed(vx_q[0]))));
  end

  always_comb begin
    logic ccw;
    logic front;
    logic kill;
    ccw = std_area_c > 64'sd0;
    front = (front_face_q == GL_CW) ? !ccw : ccw;
    kill = 1'b0;
    if (cull_face_q) begin
      if (cull_mode_q == GL_BACK) begin
        kill = !front;
      end else if (cull_mode_q == GL_FRONT) begin
        kill = front;
      end else if (cull_mode_q == GL_BOTH) begin
        kill = 1'b1;
      end
    end
    cull_kill_c = kill || (std_area_c < AREA_MIN && std_area_c > -AREA_MIN) ||
                  (bx0_c > bx1_c) || (by0_c > by1_c) || (vbad_q != 3'h0);
  end

  always_comb begin
    mac_prod[0] = 64'sd0;
    mac_prod[1] = 64'sd0;
    mac_prod[2] = 64'sd0;
    mac_prod[3] = 64'sd0;
    case (mac_q)
      3'd0: begin
        mac_prod[0] = 64'($signed(pvtx_q[0])) * 64'($signed(mat_q[0]));
        mac_prod[1] = 64'($signed(pvtx_q[0])) * 64'($signed(mat_q[1]));
        mac_prod[2] = 64'($signed(pvtx_q[0])) * 64'($signed(mat_q[2]));
        mac_prod[3] = 64'($signed(pvtx_q[0])) * 64'($signed(mat_q[3]));
      end
      3'd1: begin
        mac_prod[0] = 64'($signed(pvtx_q[1])) * 64'($signed(mat_q[4]));
        mac_prod[1] = 64'($signed(pvtx_q[1])) * 64'($signed(mat_q[5]));
        mac_prod[2] = 64'($signed(pvtx_q[1])) * 64'($signed(mat_q[6]));
        mac_prod[3] = 64'($signed(pvtx_q[1])) * 64'($signed(mat_q[7]));
      end
      3'd2: begin
        mac_prod[0] = 64'($signed(pvtx_q[2])) * 64'($signed(mat_q[8]));
        mac_prod[1] = 64'($signed(pvtx_q[2])) * 64'($signed(mat_q[9]));
        mac_prod[2] = 64'($signed(pvtx_q[2])) * 64'($signed(mat_q[10]));
        mac_prod[3] = 64'($signed(pvtx_q[2])) * 64'($signed(mat_q[11]));
      end
      3'd3: begin
        mac_prod[0] = 64'($signed(pvtx_q[3])) * 64'($signed(mat_q[12]));
        mac_prod[1] = 64'($signed(pvtx_q[3])) * 64'($signed(mat_q[13]));
        mac_prod[2] = 64'($signed(pvtx_q[3])) * 64'($signed(mat_q[14]));
        mac_prod[3] = 64'($signed(pvtx_q[3])) * 64'($signed(mat_q[15]));
      end
      default: begin
        mac_prod[0] = 64'sd0;
        mac_prod[1] = 64'sd0;
        mac_prod[2] = 64'sd0;
        mac_prod[3] = 64'sd0;
      end
    endcase
    mac_sum[0] = pacc_q[0] + mac_prod[0];
    mac_sum[1] = pacc_q[1] + mac_prod[1];
    mac_sum[2] = pacc_q[2] + mac_prod[2];
    mac_sum[3] = pacc_q[3] + mac_prod[3];
  end

  /* NRM matrix-vector multiply for eye-space normal (sphere texgen).
   * Uses pnrm_q as input and mat_q[32:47] as the normal matrix. */
  always_comb begin
    mac_prod_nrm[0] = 64'sd0;
    mac_prod_nrm[1] = 64'sd0;
    mac_prod_nrm[2] = 64'sd0;
    mac_prod_nrm[3] = 64'sd0;
    case (mac_q)
      3'd0: begin
        mac_prod_nrm[0] = 64'($signed(pnrm_q[0])) * 64'($signed(mat_q[32]));
        mac_prod_nrm[1] = 64'($signed(pnrm_q[0])) * 64'($signed(mat_q[33]));
        mac_prod_nrm[2] = 64'($signed(pnrm_q[0])) * 64'($signed(mat_q[34]));
        mac_prod_nrm[3] = 64'($signed(pnrm_q[0])) * 64'($signed(mat_q[35]));
      end
      3'd1: begin
        mac_prod_nrm[0] = 64'($signed(pnrm_q[1])) * 64'($signed(mat_q[36]));
        mac_prod_nrm[1] = 64'($signed(pnrm_q[1])) * 64'($signed(mat_q[37]));
        mac_prod_nrm[2] = 64'($signed(pnrm_q[1])) * 64'($signed(mat_q[38]));
        mac_prod_nrm[3] = 64'($signed(pnrm_q[1])) * 64'($signed(mat_q[39]));
      end
      3'd2: begin
        mac_prod_nrm[0] = 64'($signed(pnrm_q[2])) * 64'($signed(mat_q[40]));
        mac_prod_nrm[1] = 64'($signed(pnrm_q[2])) * 64'($signed(mat_q[41]));
        mac_prod_nrm[2] = 64'($signed(pnrm_q[2])) * 64'($signed(mat_q[42]));
        mac_prod_nrm[3] = 64'($signed(pnrm_q[2])) * 64'($signed(mat_q[43]));
      end
      3'd3: begin
        mac_prod_nrm[0] = 64'($signed(pnrm_q[3])) * 64'($signed(mat_q[44]));
        mac_prod_nrm[1] = 64'($signed(pnrm_q[3])) * 64'($signed(mat_q[45]));
        mac_prod_nrm[2] = 64'($signed(pnrm_q[3])) * 64'($signed(mat_q[46]));
        mac_prod_nrm[3] = 64'($signed(pnrm_q[3])) * 64'($signed(mat_q[47]));
      end
      default: begin
        mac_prod_nrm[0] = 64'sd0;
        mac_prod_nrm[1] = 64'sd0;
        mac_prod_nrm[2] = 64'sd0;
        mac_prod_nrm[3] = 64'sd0;
      end
    endcase
    mac_sum_nrm[0] = pacc_nrm_q[0] + mac_prod_nrm[0];
    mac_sum_nrm[1] = pacc_nrm_q[1] + mac_prod_nrm[1];
    mac_sum_nrm[2] = pacc_nrm_q[2] + mac_prod_nrm[2];
    mac_sum_nrm[3] = pacc_nrm_q[3] + mac_prod_nrm[3];
  end

  always_comb begin
    pd_num[0] = 48'(64'($signed(cx_q)) <<< 16);
    pd_num[1] = 48'(64'($signed(cy_q)) <<< 16);
    pd_num[2] = 48'(64'($signed(cz_q)) <<< 16);
    pd_den    = 48'($signed(cw_q));
    gd_num[0] = (64'($signed(vy_q[0])) - 64'($signed(vy_q[2]))) <<< 32;
    gd_num[1] = (64'($signed(vx_q[2])) - 64'($signed(vx_q[0]))) <<< 32;
    gd_num[2] = (64'($signed(vy_q[1])) - 64'($signed(vy_q[0]))) <<< 32;
    gd_num[3] = (64'($signed(vx_q[0])) - 64'($signed(vx_q[1]))) <<< 32;
    gd_den    = area_q;
  end

  always_comb begin
    attr_v0_c = vatt_q[{1'b0, sel_q}];
    attr_v1_c = vatt_q[5'd10 + {1'b0, sel_q}];
    attr_v2_c = vatt_q[5'd20 + {1'b0, sel_q}];
    attr_d1_c = 64'($signed(sat32(64'($signed(attr_v1_c)) - 64'($signed(attr_v0_c)))));
    attr_d2_c = 64'($signed(sat32(64'($signed(attr_v2_c)) - 64'($signed(attr_v0_c)))));
    attr_gx_c = grad32(g1x_q, g2x_q, attr_d1_c, attr_d2_c);
    attr_gy_c = grad32(g1y_q, g2y_q, attr_d1_c, attr_d2_c);
    attr_t_c  = 64'($signed(attr_v0_c)) +
                ((64'($signed(attr_gx_c)) * 64'($signed(dx0_q))) >>> 16) +
                ((64'($signed(attr_gy_c)) * 64'($signed(dy0_q))) >>> 16);
  end

  logic signed [63:0] svx_c;
  logic signed [63:0] svy_c;
  logic signed [63:0] svz_c;

  always_comb begin
    svx_c = ((64'($signed(ndc_x_q)) + 64'sd65_536) *
             (64'($signed(vp_w_q)) <<< 16)) >>> 17;
    svx_c = svx_c + (64'($signed(vp_x_q)) <<< 16);
    svy_c = ((64'($signed(ndc_y_q)) + 64'sd65_536) *
             (64'($signed(vp_h_q)) <<< 16)) >>> 17;
    svy_c = svy_c + (64'($signed(vp_y_q)) <<< 16);
    svz_c = ((64'($signed(ndc_z_q)) + 64'sd65_536) *
             (64'($signed(dr_far_q)) - 64'($signed(dr_near_q)))) >>> 17;
    svz_c = svz_c + 64'($signed(dr_near_q));
  end

  function automatic logic signed [31:0] clamp_screen(input logic signed [63:0] v);
    if (v > SCREEN_MAX) begin
      clamp_screen = 32'sd536_870_912;
    end else if (v < -SCREEN_MAX) begin
      clamp_screen = -32'sd536_870_912;
    end else begin
      clamp_screen = v[31:0];
    end
  endfunction

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q   <= S_IDLE;
      cfg_q     <= 7'd0;
      rem_q     <= 32'h0;
      next_idx_q <= 32'h0;
      vseq_q    <= 2'h0;
      vphase_q  <= 3'h0;
      done_q    <= 1'b0;
      job_mask_q <= 4'h0;
      for (int unsigned a = 0; a < 5; a++) begin
        ja_vaddr_q[a] <= 32'h0;
        ja_info_q[a]  <= 32'h0;
      end
      for (int unsigned m = 0; m < 48; m++) begin
        mat_q[m] <= 32'sd0;
      end
      vp_x_q <= 32'sd0;
      vp_y_q <= 32'sd0;
      vp_w_q <= 32'sd0;
      vp_h_q <= 32'sd0;
      dr_near_q <= 32'sd0;
      dr_far_q  <= 32'sd65_536;
      depth_test_q  <= 1'b0;
      depth_func_q  <= GL_LESS;
      depth_mask_q  <= 1'b1;
      blend_q       <= 1'b0;
      blend_src_q   <= GL_ONE;
      blend_dst_q   <= GL_ZERO;
      alpha_test_q  <= 1'b0;
      alpha_func_q  <= GL_ALWAYS;
      alpha_ref_q   <= 8'h00;
      fog_en_q      <= 1'b0;
      fog_mode_q    <= GL_LINEAR;
      fog_r_q       <= 8'h00;
      fog_g_q       <= 8'h00;
      fog_b_q       <= 8'h00;
      fog_a_q       <= 8'h00;
      fog_start_q   <= 32'sd0;
      fog_end_q     <= 32'sd65_536;
      fogf_q        <= 32'd65_536;
      cull_face_q   <= 1'b0;
      cull_mode_q   <= GL_BACK;
      front_face_q  <= 32'h0000_0901;
      scissor_test_q <= 1'b0;
      sc_x_q <= 32'sd0;
      sc_y_q <= 32'sd0;
      sc_w_q <= 32'sd0;
      sc_h_q <= 32'sd0;
      stencil_test_q  <= 1'b0;
      stencil_func_q  <= GL_ALWAYS;
      stencil_ref_q   <= 8'h00;
      stencil_mask_q  <= 8'hFF;
      stencil_fail_q  <= GL_KEEP;
      stencil_zfail_q <= GL_KEEP;
      stencil_zpass_q <= GL_KEEP;
      stencil_wmask_q <= 8'hFF;
      tex_en_q <= 1'b0;
      tex_bind_q <= 32'h0;
      tex_on_q <= 1'b0;
      tex_w_q <= 16'h0;
      tex_h_q <= 16'h0;
      tex_ws_q <= 2'h0;
      tex_wt_q <= 2'h0;
      tex_base_q <= 32'h0;
      tex1_en_q <= 1'b0;
      tex1_bind_q <= 32'h0;
      tex1_on_q <= 1'b0;
      tex1_w_q <= 16'h0;
      tex1_h_q <= 16'h0;
      tex1_ws_q <= 2'h0;
      tex1_wt_q <= 2'h0;
      tex1_base_q <= 32'h0;
      texenv0_q <= GL_MODULATE;
      texenv1_q <= GL_MODULATE;
      texenvc0_q <= 24'h0;
      texenvc1_q <= 24'h0;
      combine_mode_0_q <= {16'h0, 8'h01, 8'h01};
      combine_src_rgb_0_q <= {8'h00, 8'h76, 8'h77, 8'h02};
      combine_src_alpha_0_q <= {8'h00, 8'h76, 8'h77, 8'h02};
      combine_operand_rgb_0_q <= 32'h0;
      combine_operand_alpha_0_q <= {8'h00, 8'h02, 8'h02, 8'h02};
      combine_scale_0_q <= 32'h0;
      combine_mode_1_q <= {16'h0, 8'h01, 8'h01};
      combine_src_rgb_1_q <= {8'h00, 8'h76, 8'h77, 8'h02};
      combine_src_alpha_1_q <= {8'h00, 8'h76, 8'h77, 8'h02};
      combine_operand_rgb_1_q <= 32'h0;
      combine_operand_alpha_1_q <= {8'h00, 8'h02, 8'h02, 8'h02};
      combine_scale_1_q <= 32'h0;
      texgen_en_q <= 2'h0;
      texgen_mode_0_q <= GL_SPHERE_MAP;
      texgen_mode_1_q <= GL_SPHERE_MAP;
      tex0_q <= 32'h0;
      fetch1_q <= 1'b0;
      setup_phase_q <= 1'b0;
      txaddr_q <= 1'b0;
      uv1_off_q <= 3'h0;
      for (int unsigned p = 0; p < 4; p++) begin
        pvtx_q[p] <= 32'sd0;
        pacc_q[p] <= 64'sd0;
        pacc_nrm_q[p] <= 64'sd0;
        eye_nrm_q[p] <= 32'sd0;
        pnrm_q[p] <= 32'sd0;
      end
      pcol_q <= 32'hFFFF_FFFF;
      pcol_raw_q <= 32'hFFFF_FFFF;
      puv_q[0] <= 32'sd0;
      puv_q[1] <= 32'sd0;
      puv1_q[0] <= 32'sd0;
      puv1_q[1] <= 32'sd0;
      mac_q <= 3'h0;
      cx_q <= 32'sd0;
      cy_q <= 32'sd0;
      cz_q <= 32'sd0;
      cw_q <= 32'sd0;
      cbad_q <= 1'b0;
      ndc_x_q <= 32'sd0;
      ndc_y_q <= 32'sd0;
      ndc_z_q <= 32'sd0;
      for (int unsigned v = 0; v < 3; v++) begin
        vx_q[v] <= 32'sd0;
        vy_q[v] <= 32'sd0;
      end
      for (int unsigned v = 0; v < 30; v++) begin
        vatt_q[v] <= 32'sd0;
      end
      vbad_q <= 3'h0;
      xmin_q <= 32'h0;
      xmax_q <= 32'h0;
      ymin_q <= 32'h0;
      ymax_q <= 32'h0;
      area_q <= 64'sd0;
      dx0_q  <= 32'sd0;
      dy0_q  <= 32'sd0;
      for (int unsigned e = 0; e < 3; e++) begin
        incx_q[e] <= 64'sd0;
        incy_q[e] <= 64'sd0;
        rowe_q[e] <= 64'sd0;
        cure_q[e] <= 64'sd0;
      end
      g1x_q <= 32'sd0;
      g1y_q <= 32'sd0;
      g2x_q <= 32'sd0;
      g2y_q <= 32'sd0;
      for (int unsigned g = 0; g < 10; g++) begin
        agx_q[g]  <= 32'sd0;
        agy_q[g]  <= 32'sd0;
        arow_q[g] <= 64'sd0;
        acur_q[g] <= 64'sd0;
      end
      sel_q <= 4'h0;
      px_q <= 32'h0;
      py_q <= 32'h0;
      inside_q <= 1'b0;
      pz_q <= 64'sd0;
      pcolor_q <= 32'h0;
      zaddr_q <= 32'h0;
      caddr_q <= 32'h0;
      dst_z_q <= 24'h0;
      dst_st_q <= 8'h0;
      z_word_q <= 32'h0;
      z_dirty_q <= 1'b0;
      rd_req <= 1'b0;
      rd_req_addr <= 32'h0;
      rd_req_beats <= 4'd0;
      pos_off_q <= 3'h0;
      col_off_q <= 3'h0;
      uv_off_q <= 3'h0;
      wr_req <= 1'b0;
      wr_req_addr <= 32'h0;
      wr_req_data <= 32'h0;
      pd_start <= 1'b0;
      gd_start <= 1'b0;
      fd_start <= 1'b0;
    end else begin
      done_q   <= 1'b0;
      pd_start <= 1'b0;
      gd_start <= 1'b0;
      fd_start <= 1'b0;
      rd_req   <= 1'b0;
      wr_req   <= 1'b0;

      if (state_q == S_IDLE) begin
        if (i_draw_valid && !done_q) begin
          job_mask_q <= i_draw_mask[4:1];
          for (int unsigned a = 0; a < 5; a++) begin
            ja_vaddr_q[a] <= i_draw_vaddr[32 * a +: 32];
            ja_info_q[a]  <= i_draw_info[32 * a +: 32];
          end
          vseq_q   <= 2'h0;
          vphase_q <= 3'h0;
          vbad_q   <= 3'h0;
          cfg_q    <= 7'h0;
          setup_phase_q <= 1'b0;
          if (i_draw_count < 32'd3 || i_draw_prim != GL_TRIANGLES || !i_draw_mask[0]) begin
            rem_q   <= 32'h0;
            state_q <= S_FINISH;
          end else begin
            rem_q      <= i_draw_count;
            next_idx_q <= i_draw_first;
            state_q    <= S_CFG;
          end
        end
      end else if (state_q == S_CFG) begin
        if (cfg_q < 7'd16) begin
          mat_q[cfg_q[5:0]] <= q_cfg;
          cfg_q <= cfg_q + 7'd1;
        end else begin
          case (cfg_q)
            7'd16: vp_x_q <= i_st_value;
            7'd17: vp_y_q <= i_st_value;
            7'd18: vp_w_q <= i_st_value;
            7'd19: vp_h_q <= i_st_value;
            7'd20: dr_near_q <= q_cfg;
            7'd21: dr_far_q <= q_cfg;
            7'd22: depth_test_q <= i_st_value[0];
            7'd23: depth_func_q <= i_st_value;
            7'd24: depth_mask_q <= i_st_value[0];
            7'd25: cull_face_q <= i_st_value[0];
            7'd26: cull_mode_q <= i_st_value;
            7'd27: front_face_q <= i_st_value;
            7'd28: scissor_test_q <= i_st_value[0];
            7'd29: sc_x_q <= i_st_value;
            7'd30: sc_y_q <= i_st_value;
            7'd31: sc_w_q <= i_st_value;
            7'd32: sc_h_q <= i_st_value;
            7'd33: tex_en_q <= i_st_value[0];
            7'd34: tex_bind_q <= i_st_value;
            7'd35: blend_q <= i_st_value[0];
            7'd36: blend_src_q <= i_st_value;
            7'd37: blend_dst_q <= i_st_value;
            7'd38: alpha_test_q <= i_st_value[0];
            7'd39: alpha_func_q <= i_st_value;
            7'd40: alpha_ref_q <= to_ref(q_cfg);
            7'd41: fog_en_q <= i_st_value[0];
            7'd42: fog_mode_q <= i_st_value;
            7'd43: fog_r_q <= to_ref(q_cfg);
            7'd44: fog_g_q <= to_ref(q_cfg);
            7'd45: fog_b_q <= to_ref(q_cfg);
            7'd46: fog_a_q <= to_ref(q_cfg);
            7'd47: fog_start_q <= q_cfg;
            7'd48: fog_end_q <= q_cfg;
            7'd49: stencil_test_q <= i_st_value[0];
            7'd50: stencil_func_q <= i_st_value;
            7'd51: begin
              if (i_st_value[31]) begin
                stencil_ref_q <= 8'h00;
              end else if (i_st_value > 32'd255) begin
                stencil_ref_q <= 8'hFF;
              end else begin
                stencil_ref_q <= i_st_value[7:0];
              end
            end
            7'd52: stencil_mask_q <= i_st_value[7:0];
            7'd53: stencil_fail_q <= i_st_value;
            7'd54: stencil_zfail_q <= i_st_value;
            7'd55: stencil_zpass_q <= i_st_value;
            7'd56: stencil_wmask_q <= i_st_value[7:0];
            7'd57: tex1_en_q <= i_st_value[0];
            7'd58: texenv0_q <= i_st_value;
            7'd59: texenv1_q <= i_st_value;
            7'd60: tex1_bind_q <= i_st_value;
            7'd61: texenvc0_q[7:0] <= to_ref(q_cfg);
            7'd62: texenvc0_q[15:8] <= to_ref(q_cfg);
            7'd63: texenvc0_q[23:16] <= to_ref(q_cfg);
            7'd64: begin
            end
            7'd65: texenvc1_q[7:0] <= to_ref(q_cfg);
            7'd66: texenvc1_q[15:8] <= to_ref(q_cfg);
            7'd67: texenvc1_q[23:16] <= to_ref(q_cfg);
            7'd68: begin
            end
            7'd69: combine_mode_0_q <= i_st_value;
            7'd70: combine_src_rgb_0_q <= i_st_value;
            7'd71: combine_src_alpha_0_q <= i_st_value;
            7'd72: combine_operand_rgb_0_q <= i_st_value;
            7'd73: combine_operand_alpha_0_q <= i_st_value;
            7'd74: combine_scale_0_q <= i_st_value;
            7'd75: combine_mode_1_q <= i_st_value;
            7'd76: combine_src_rgb_1_q <= i_st_value;
            7'd77: combine_src_alpha_1_q <= i_st_value;
            7'd78: combine_operand_rgb_1_q <= i_st_value;
            7'd79: combine_operand_alpha_1_q <= i_st_value;
            7'd80: combine_scale_1_q <= i_st_value;
            7'd81: texgen_en_q[0] <= i_st_value[0];
            7'd82: texgen_en_q[1] <= i_st_value[0];
            7'd83: texgen_mode_0_q <= i_st_value;
            7'd84: texgen_mode_1_q <= i_st_value;
            default: begin
            end
          endcase
          if (cfg_q == 7'd84) begin
            mat_load_q <= 4'd0;
            state_q <= S_LOAD_MV;
          end else begin
            cfg_q <= cfg_q + 7'd1;
          end
        end
      end else if (state_q == S_VREQ) begin
        if (vphase_q == 3'd0) begin
          pcol_q <= 32'hFFFF_FFFF;
          puv_q[0] <= 32'sd0;
          puv_q[1] <= 32'sd0;
          puv1_q[0] <= 32'sd0;
          puv1_q[1] <= 32'sd0;
          pnrm_q[0] <= 32'sd0;
          pnrm_q[1] <= 32'sd0;
          pnrm_q[2] <= 32'sd0;
          pnrm_q[3] <= 32'sd0;
          pacc_q[0] <= 64'sd0;
          pacc_q[1] <= 64'sd0;
          pacc_q[2] <= 64'sd0;
          pacc_q[3] <= 64'sd0;
          rd_req <= 1'b1;
          rd_req_addr <= a_pos_c;
          rd_req_beats <= pos_beats_c;
          pos_off_q <= a_pos_c[2:0];
          state_q <= S_VWAIT;
        end else if (vphase_q == 3'd1) begin
          if (job_mask_q[0]) begin
            rd_req <= 1'b1;
            rd_req_addr <= a_col_c;
            rd_req_beats <= col_beats_c;
            col_off_q <= a_col_c[2:0];
            state_q <= S_VWAIT;
          end else begin
            vphase_q <= 3'd2;
          end
        end else if (vphase_q == 3'd2) begin
          if (job_mask_q[1]) begin
            rd_req <= 1'b1;
            rd_req_addr <= a_uv_c;
            rd_req_beats <= uv_beats_c;
            uv_off_q <= a_uv_c[2:0];
            state_q <= S_VWAIT;
          end else begin
            vphase_q <= 3'd3;
          end
        end else if (vphase_q == 3'd3) begin
          if (job_mask_q[2]) begin
            rd_req <= 1'b1;
            rd_req_addr <= a_uv1_c;
            rd_req_beats <= uv1_beats_c;
            uv1_off_q <= a_uv1_c[2:0];
            state_q <= S_VWAIT;
          end else begin
            vphase_q <= 3'd4;
          end
        end else if (vphase_q == 3'd4) begin
          if (job_mask_q[3]) begin
            rd_req <= 1'b1;
            rd_req_addr <= a_nrm_c;
            rd_req_beats <= nrm_beats_c;
            pos_off_q <= a_nrm_c[2:0];
            state_q <= S_VWAIT;
          end else begin
            vphase_q <= 3'd5;
          end
        end else begin
          mac_q <= 3'h0;
          state_q <= S_MAC;
        end
      end else if (state_q == S_VWAIT) begin
        if (rd_done) begin
          case (vphase_q)
            3'd0: begin
              pvtx_q[0] <= qx_pos;
              pvtx_q[1] <= qy_pos;
              pvtx_q[2] <= qz_pos;
              pvtx_q[3] <= 32'sd65_536;
            end
            3'd1: begin
              pcol_q <= col_c;
            end
            3'd2: begin
              puv_q[0] <= qu_tex;
              puv_q[1] <= qv_tex;
            end
            3'd3: begin
              puv1_q[0] <= qu_tex1;
              puv1_q[1] <= qv_tex1;
            end
            3'd4: begin
              pnrm_q[0] <= qx_pos;
              pnrm_q[1] <= qy_pos;
              pnrm_q[2] <= qz_pos;
              pnrm_q[3] <= 32'sd65_536;
            end
            default: begin
            end
          endcase
          vphase_q <= vphase_q + 3'd1;
          state_q  <= S_VREQ;
        end
      end else if (state_q == S_MAC) begin
        if (mac_q < 3'd3) begin
          pacc_q[0] <= mac_sum[0];
          pacc_q[1] <= mac_sum[1];
          pacc_q[2] <= mac_sum[2];
          pacc_q[3] <= mac_sum[3];
          mac_q <= mac_q + 3'd1;
        end else begin
          cx_q <= sat32(mac_sum[0] >>> 16);
          cy_q <= sat32(mac_sum[1] >>> 16);
          cz_q <= sat32(mac_sum[2] >>> 16);
          cw_q <= sat32(mac_sum[3] >>> 16);
          cbad_q <= (mac_sum[3] <= 64'sd0) || (mac_sum[2] < -mac_sum[3]);
          if (texgen_en_q != 2'h0) begin
            mac_q <= 3'h0;
            state_q <= S_MAC_NRM;
          end else begin
            state_q <= S_PDIV;
          end
        end
      end else if (state_q == S_MAC_NRM) begin
        if (mac_q < 3'd3) begin
          pacc_nrm_q[0] <= mac_sum_nrm[0];
          pacc_nrm_q[1] <= mac_sum_nrm[1];
          pacc_nrm_q[2] <= mac_sum_nrm[2];
          pacc_nrm_q[3] <= mac_sum_nrm[3];
          mac_q <= mac_q + 3'd1;
        end else begin
          eye_nrm_q[0] <= sat32(mac_sum_nrm[0] >>> 16);
          eye_nrm_q[1] <= sat32(mac_sum_nrm[1] >>> 16);
          eye_nrm_q[2] <= sat32(mac_sum_nrm[2] >>> 16);
          eye_nrm_q[3] <= sat32(mac_sum_nrm[3] >>> 16);
          mac_q <= 3'h0;
          state_q <= S_TEXGEN;
        end
      end else if (state_q == S_TEXGEN) begin
        /* Sphere map: u = (0,0,-1), n' = eye-space normal (normalized).
         * f = u - 2*n'*(n'^T u) = (2*nz*nx, 2*nz*ny, -1+2*nz^2)
         * m = 2*sqrt(fx^2+fy^2+(fz+1)^2) = 4*|nz|  (for unit n')
         * s = fx/m + 1/2 = sign(nz)*nx/2 + 1/2
         * t = fy/m + 1/2 = sign(nz)*ny/2 + 1/2
         * In Q16.16: s = 32768 + (nz>=0 ? nx : -nx)>>1, t = same for ny. */
        logic signed [31:0] nx, ny, nz;
        logic signed [31:0] s_tmp, t_tmp;
        nx = eye_nrm_q[0];
        ny = eye_nrm_q[1];
        nz = eye_nrm_q[2];
        s_tmp = (nz >= 32'sd0) ? (32'sd32768 + (nx >>> 1)) : (32'sd32768 - (nx >>> 1));
        t_tmp = (nz >= 32'sd0) ? (32'sd32768 + (ny >>> 1)) : (32'sd32768 - (ny >>> 1));
        if (s_tmp > 32'sd65535) s_tmp = 32'sd65535;
        if (s_tmp < 32'sd0) s_tmp = 32'sd0;
        if (t_tmp > 32'sd65535) t_tmp = 32'sd65535;
        if (t_tmp < 32'sd0) t_tmp = 32'sd0;
        if (texgen_en_q[0] && texgen_mode_0_q == GL_SPHERE_MAP) begin
          puv_q[0] <= s_tmp;
          puv_q[1] <= t_tmp;
        end
        if (texgen_en_q[1] && texgen_mode_1_q == GL_SPHERE_MAP) begin
          puv1_q[0] <= s_tmp;
          puv1_q[1] <= t_tmp;
        end
        mac_q <= 3'h0;
        state_q <= S_PDIV;
      end else if (state_q == S_PDIV) begin
        if (!pd_busy[0] && !fd_busy) begin
          pd_start <= 1'b1;
          fd_start <= 1'b1;
          state_q <= S_PWAIT;
        end
      end else if (state_q == S_PWAIT) begin
        if (pd_done[0] && pd_done[1] && pd_done[2] && fd_done) begin
          ndc_x_q <= sat32(64'(pd_quot[0]));
          ndc_y_q <= sat32(64'(pd_quot[1]));
          ndc_z_q <= sat32(64'(pd_quot[2]));
          if (fd_quot <= 48'sd0) begin
            fogf_q <= 32'd0;
          end else if (fd_quot >= 48'sd65_536) begin
            fogf_q <= 32'd65_536;
          end else begin
            fogf_q <= 32'(fd_quot);
          end
          state_q <= S_VMAP;
        end
      end else if (state_q == S_VMAP) begin
        vx_q[vseq_q] <= clamp_screen(svx_c);
        vy_q[vseq_q] <= clamp_screen(svy_c);
        if (svz_c <= 64'sd0) begin
          vatt_q[10 * vseq_q] <= 32'sd0;
        end else if (svz_c >= 64'sd65_536) begin
          vatt_q[10 * vseq_q] <= 32'sd65_536;
        end else begin
          vatt_q[10 * vseq_q] <= svz_c[31:0];
        end
        vatt_q[10 * vseq_q + 1] <= 32'($signed({24'h0, pcol_q[7:0]}) <<< 16);
        vatt_q[10 * vseq_q + 2] <= 32'($signed({24'h0, pcol_q[15:8]}) <<< 16);
        vatt_q[10 * vseq_q + 3] <= 32'($signed({24'h0, pcol_q[23:16]}) <<< 16);
        vatt_q[10 * vseq_q + 4] <= 32'($signed({24'h0, pcol_q[31:24]}) <<< 16);
        vatt_q[10 * vseq_q + 5] <= puv_q[0];
        vatt_q[10 * vseq_q + 6] <= puv_q[1];
        vatt_q[10 * vseq_q + 7] <= 32'(fogf_q);
        vatt_q[10 * vseq_q + 8] <= puv1_q[0];
        vatt_q[10 * vseq_q + 9] <= puv1_q[1];
        vbad_q[vseq_q] <= cbad_q;
        rem_q <= rem_q - 32'd1;
        next_idx_q <= next_idx_q + 32'd1;
        if (vseq_q == 2'd2) begin
          vseq_q   <= 2'h0;
          vphase_q <= 3'h0;
          setup_phase_q <= 1'b0;
          state_q  <= S_SETUP;
        end else begin
          vseq_q   <= vseq_q + 2'd1;
          vphase_q <= 3'h0;
          state_q  <= S_VREQ;
        end
      end else if (state_q == S_SETUP) begin
        // Two metadata lookups share the texture port: phase 0 asks for
        // unit 0, phase 1 for unit 1, then the edge setup starts.
        if (cull_kill_c) begin
          setup_phase_q <= 1'b0;
          state_q <= S_TRIEND;
        end else if (!setup_phase_q) begin
          if (tex_en_q && (tex_bind_q != 32'h0) && job_mask_q[1] &&
              tex_meta_ok(i_tex_hit, i_tex_wh, i_tex_fmt, i_tex_sampler)) begin
            tex_on_q   <= 1'b1;
            tex_w_q    <= i_tex_wh[15:0];
            tex_h_q    <= i_tex_wh[31:16];
            tex_ws_q   <= i_tex_sampler[9:8];
            tex_wt_q   <= i_tex_sampler[11:10];
            tex_base_q <= tex_bind_q;
          end else begin
            tex_on_q <= 1'b0;
          end
          setup_phase_q <= 1'b1;
        end else begin
          if (tex1_en_q && (tex1_bind_q != 32'h0) && job_mask_q[2] &&
              tex_meta_ok(i_tex_hit, i_tex_wh, i_tex_fmt, i_tex_sampler)) begin
            tex1_on_q   <= 1'b1;
            tex1_w_q    <= i_tex_wh[15:0];
            tex1_h_q    <= i_tex_wh[31:16];
            tex1_ws_q   <= i_tex_sampler[9:8];
            tex1_wt_q   <= i_tex_sampler[11:10];
            tex1_base_q <= tex1_bind_q;
          end else begin
            tex1_on_q <= 1'b0;
          end
          setup_phase_q <= 1'b0;
          area_q <= -std_area_c;
          xmin_q <= 32'(bx0_c);
          xmax_q <= 32'(bx1_c);
          ymin_q <= 32'(by0_c);
          ymax_q <= 32'(by1_c);
          dx0_q <= sat32((bx0_c <<< 16) + 64'sd32_768 - 64'($signed(vx_q[0])));
          dy0_q <= sat32((by0_c <<< 16) + 64'sd32_768 - 64'($signed(vy_q[0])));
          incx_q[0] <= (64'($signed(vy_q[2])) - 64'($signed(vy_q[1]))) <<< 16;
          incy_q[0] <= -(64'($signed(vx_q[2])) - 64'($signed(vx_q[1]))) <<< 16;
          incx_q[1] <= (64'($signed(vy_q[0])) - 64'($signed(vy_q[2]))) <<< 16;
          incy_q[1] <= -(64'($signed(vx_q[0])) - 64'($signed(vx_q[2]))) <<< 16;
          incx_q[2] <= (64'($signed(vy_q[1])) - 64'($signed(vy_q[0]))) <<< 16;
          incy_q[2] <= -(64'($signed(vx_q[1])) - 64'($signed(vx_q[0]))) <<< 16;
          rowe_q[0] <= e0i_c;
          rowe_q[1] <= e1i_c;
          rowe_q[2] <= e2i_c;
          sel_q <= 4'd0;
          state_q <= S_GDIV;
        end
      end else if (state_q == S_GDIV) begin
        if (!gd_busy[0]) begin
          gd_start <= 1'b1;
          state_q <= S_GWAIT;
        end
      end else if (state_q == S_GWAIT) begin
        if (gd_done[0] && gd_done[1] && gd_done[2] && gd_done[3]) begin
          g1x_q <= sat32(gd_quot[0]);
          g1y_q <= sat32(gd_quot[1]);
          g2x_q <= sat32(gd_quot[2]);
          g2y_q <= sat32(gd_quot[3]);
          sel_q <= 4'd0;
          state_q <= S_GINIT;
        end
      end else if (state_q == S_GINIT) begin
        agx_q[sel_q]  <= attr_gx_c;
        agy_q[sel_q]  <= attr_gy_c;
        arow_q[sel_q] <= attr_t_c;
        acur_q[sel_q] <= attr_t_c;
        if (sel_q == 4'd9) begin
          px_q <= xmin_q;
          py_q <= ymin_q;
          cure_q[0] <= rowe_q[0];
          cure_q[1] <= rowe_q[1];
          cure_q[2] <= rowe_q[2];
          state_q <= S_SCAN;
        end else begin
          sel_q <= sel_q + 4'd1;
        end
      end else if (state_q == S_SCAN) begin
        inside_q <= (area_q > 64'sd0) ?
                    (cure_q[0] >= 64'sd0 && cure_q[1] >= 64'sd0 && cure_q[2] >= 64'sd0) :
                    (cure_q[0] <= 64'sd0 && cure_q[1] <= 64'sd0 && cure_q[2] <= 64'sd0);
        pz_q <= acur_q[0];
        pcol_raw_q <= scan_col_c;
        pcolor_q <= fog_on_c ?
                    fog_mix(scan_col_c, fog_col_c, sat32(acur_q[7])) :
                    scan_col_c;
        // Window y is bottom-up; framebuffer rows are top-down.
        zaddr_q <= i_z_base + (32'(FRAME_H - 1) - py_q) * i_fb_stride + (px_q << 2);
        caddr_q <= i_fb_base + (32'(FRAME_H - 1) - py_q) * i_fb_stride + (px_q << 2);
        fetch1_q <= 1'b0;
        state_q <= S_ZDEC;
      end else if (state_q == S_ZDEC) begin
        if (!inside_q) begin
          state_q <= S_ADV;
        end else if (tex_on_q) begin
          rd_req <= 1'b1;
          rd_req_addr <= txaddr_c;
          rd_req_beats <= 4'd1;
          txaddr_q <= txaddr_c[2];
          fetch1_q <= 1'b0;
          state_q <= S_TXRD;
        end else if (tex1_on_q) begin
          rd_req <= 1'b1;
          rd_req_addr <= txaddr1_c;
          rd_req_beats <= 4'd1;
          txaddr_q <= txaddr1_c[2];
          fetch1_q <= 1'b1;
          state_q <= S_TXRD;
        end else if (alpha_test_q &&
                     !alpha_pass(pcolor_q[31:24], alpha_func_q, alpha_ref_q)) begin
          state_q <= S_ADV;
        end else begin
          state_q <= S_STEST;
        end
      end else if (state_q == S_TXRD) begin
        if (rd_done) begin
          if (!fetch1_q && tex1_on_q) begin
            tex0_q <= texel_c;
            rd_req <= 1'b1;
            rd_req_addr <= txaddr1_c;
            rd_req_beats <= 4'd1;
            txaddr_q <= txaddr1_c[2];
            fetch1_q <= 1'b1;
          end else begin
            pcolor_q <= tex_col_c;
            if (alpha_test_q &&
                !alpha_pass(tex_col_c[31:24], alpha_func_q, alpha_ref_q)) begin
              state_q <= S_ADV;
            end else begin
              state_q <= S_STEST;
            end
          end
        end
      end else if (state_q == S_STEST) begin
        if (st_act_c || dp_act_c) begin
          rd_req <= 1'b1;
          rd_req_addr <= zaddr_q;
          rd_req_beats <= 4'd1;
          state_q <= S_ZRD;
        end else if (blend_q) begin
          state_q <= S_CREQ;
        end else begin
          wr_req <= 1'b1;
          wr_req_addr <= caddr_q;
          wr_req_data <= pcolor_q;
          state_q <= S_CWR;
        end
      end else if (state_q == S_ZRD) begin
        if (rd_done) begin
          if (zaddr_q[2]) begin
            dst_z_q <= rd_buf_q[55:32];
            dst_st_q <= rd_buf_q[63:56];
          end else begin
            dst_z_q <= rd_buf_q[23:0];
            dst_st_q <= rd_buf_q[31:24];
          end
          state_q <= S_ZTEST;
        end
      end else if (state_q == S_ZTEST) begin
        logic [7:0] sn;
        logic [23:0] dn;
        logic dirty;
        sn = dst_st_q;
        dn = dst_z_q;
        dirty = 1'b0;
        if (!st_pass_c) begin
          sn = st_fail_c;
          dirty = st_act_c && (sn != dst_st_q);
          if (dirty) begin
            z_word_q <= {sn, dn};
            wr_req <= 1'b1;
            wr_req_addr <= zaddr_q;
            wr_req_data <= {sn, dn};
            state_q <= S_SWR;
          end else begin
            state_q <= S_ADV;
          end
        end else if (!dp_pass_c) begin
          sn = st_zfail_c;
          dirty = st_act_c && (sn != dst_st_q);
          if (dirty) begin
            z_word_q <= {sn, dn};
            wr_req <= 1'b1;
            wr_req_addr <= zaddr_q;
            wr_req_data <= {sn, dn};
            state_q <= S_SWR;
          end else begin
            state_q <= S_ADV;
          end
        end else begin
          if (st_act_c) begin
            sn = st_zpass_c;
          end
          if (dp_act_c && depth_mask_q) begin
            dn = to_depth(pz_q);
            dirty = 1'b1;
          end else if (st_act_c && (sn != dst_st_q)) begin
            dirty = 1'b1;
          end
          z_word_q <= {sn, dn};
          z_dirty_q <= dirty;
          if (blend_q) begin
            state_q <= S_CREQ;
          end else if (dirty) begin
            wr_req <= 1'b1;
            wr_req_addr <= zaddr_q;
            wr_req_data <= {sn, dn};
            state_q <= S_ZWR;
          end else begin
            wr_req <= 1'b1;
            wr_req_addr <= caddr_q;
            wr_req_data <= pcolor_q;
            state_q <= S_CWR;
          end
        end
      end else if (state_q == S_SWR) begin
        if (wr_done) begin
          state_q <= S_ADV;
        end
      end else if (state_q == S_ZWR) begin
        if (wr_done) begin
          wr_req <= 1'b1;
          wr_req_addr <= caddr_q;
          wr_req_data <= pcolor_q;
          state_q <= S_CWR;
        end
      end else if (state_q == S_CREQ) begin
        rd_req <= 1'b1;
        rd_req_addr <= caddr_q;
        rd_req_beats <= 4'd1;
        state_q <= S_CRD;
      end else if (state_q == S_CRD) begin
        if (rd_done) begin
          pcolor_q <= blend_c;
          if (z_dirty_q) begin
            wr_req <= 1'b1;
            wr_req_addr <= zaddr_q;
            wr_req_data <= z_word_q;
            state_q <= S_ZWR;
          end else begin
            wr_req <= 1'b1;
            wr_req_addr <= caddr_q;
            wr_req_data <= blend_c;
            state_q <= S_CWR;
          end
        end
      end else if (state_q == S_CWR) begin
        if (wr_done) begin
          state_q <= S_ADV;
        end
      end else if (state_q == S_ADV) begin
        if (px_q == xmax_q) begin
          if (py_q == ymax_q) begin
            state_q <= S_TRIEND;
          end else begin
            px_q <= xmin_q;
            py_q <= py_q + 32'd1;
            for (int unsigned g = 0; g < 10; g++) begin
              arow_q[g] <= arow_q[g] + 64'($signed(agy_q[g]));
              acur_q[g] <= arow_q[g] + 64'($signed(agy_q[g]));
            end
            for (int unsigned e = 0; e < 3; e++) begin
              rowe_q[e] <= rowe_q[e] + incy_q[e];
              cure_q[e] <= rowe_q[e] + incy_q[e];
            end
            state_q <= S_SCAN;
          end
        end else begin
          px_q <= px_q + 32'd1;
          for (int unsigned g = 0; g < 10; g++) begin
            acur_q[g] <= acur_q[g] + 64'($signed(agx_q[g]));
          end
          for (int unsigned e = 0; e < 3; e++) begin
            cure_q[e] <= cure_q[e] + incx_q[e];
          end
          state_q <= S_SCAN;
        end
      end else if (state_q == S_TRIEND) begin
        if (rem_q >= 32'd3) begin
          vseq_q   <= 2'h0;
          vphase_q <= 3'h0;
          vbad_q   <= 3'h0;
          state_q  <= S_VREQ;
        end else begin
          state_q <= S_FINISH;
        end
      end else if (state_q == S_FINISH) begin
        done_q <= 1'b1;
        state_q <= S_IDLE;
      end else if (state_q == S_LOAD_MV) begin
        if (mat_load_q == 4'd15) begin
          mat_load_q <= 4'd0;
          state_q <= S_LOAD_NRM;
        end else begin
          mat_load_q <= mat_load_q + 4'd1;
        end
        mat_q[{2'b01, mat_load_q}] <= $signed(i_mat_value);
      end else if (state_q == S_LOAD_NRM) begin
        if (mat_load_q == 4'd15) begin
          mat_load_q <= 4'd0;
          state_q <= S_VREQ;
        end else begin
          mat_load_q <= mat_load_q + 4'd1;
        end
        mat_q[{2'b10, mat_load_q}] <= $signed(i_mat_value);
      end
    end
  end

endmodule

`default_nettype wire
