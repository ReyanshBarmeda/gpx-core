`timescale 1ns/1ps

// Command ring processor. Parses packet headers and bodies, keeps the
// shadow state RAM and texture metadata table, stages VBO writes,
// and issues draws, clears, presents, and fences in order.

`default_nettype none

module gpu_cmdproc #(
  parameter int unsigned VRAM_BASE = 32'h0100_0000,
  parameter int unsigned VRAM_SIZE = 32'h2000_0000,
  parameter int unsigned TEX_SLOTS = 64,
  parameter int unsigned VBO_FIFO_DEPTH = 16
) (
  input  logic         clk,
  input  logic         rst_n,
  input  logic [31:0]  i_cmd_base,
  input  logic [31:0]  i_cmd_size,
  input  logic [31:0]  i_cmd_wptr,
  input  logic         i_reset,
  output logic [31:0]  o_cmd_rptr,
  output logic         o_busy,
  output logic         o_fault,
  output logic [31:0]  o_fault_info,
  output logic [31:0]  o_fence_seq,
  output logic [31:0]  o_draws_issued,
  output logic         o_draw_valid,
  input  logic         i_draw_ready,
  input  logic         i_draw_done,
  output logic [31:0]  o_draw_first,
  output logic [31:0]  o_draw_vertex_count,
  output logic [31:0]  o_draw_prim,
  output logic [31:0]  o_draw_tag,
  output logic [4:0]   o_draw_mask,
  output logic [159:0] o_draw_vaddr,
  output logic [159:0] o_draw_info,
  output logic         o_clear,
  output logic [223:0] o_clear_words,
  output logic         o_clear_scr_en,
  output logic [127:0] o_clear_scr,
  input  logic         i_clear_ready,
  input  logic         i_clear_done,
  output logic         o_present,
  input  logic [5:0]   i_st_field,
  input  logic [1:0]   i_st_index,
  output logic [31:0]  o_st_value,
  input  logic [6:0]   i_mat_addr,
  output logic [31:0]  o_mat_value,
  input  logic [31:0]  i_tex_handle,
  output logic         o_tex_hit,
  output logic [31:0]  o_tex_wh,
  output logic [31:0]  o_tex_fmt,
  output logic [31:0]  o_tex_sampler,
  input  logic [3:0]   i_aux_sel,
  output logic [31:0]  o_aux_value,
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

  localparam logic [2:0] S_IDLE  = 3'd0;
  localparam logic [2:0] S_AR    = 3'd1;
  localparam logic [2:0] S_R     = 3'd2;
  localparam logic [2:0] S_PROC  = 3'd3;
  localparam logic [2:0] S_END   = 3'd4;
  localparam logic [2:0] S_FAULT = 3'd5;

  localparam logic [2:0] W_IDLE = 3'd0;
  localparam logic [2:0] W_WAIT = 3'd1;
  localparam logic [2:0] W_BOTH = 3'd2;
  localparam logic [2:0] W_AW   = 3'd3;
  localparam logic [2:0] W_W    = 3'd4;
  localparam logic [2:0] W_B    = 3'd5;

  localparam logic [7:0] W_MATRIX    = 8'd17;
  localparam logic [7:0] W_VTEX      = 8'd16;
  localparam logic [7:0] W_TEXDEF    = 8'd8;
  localparam logic [7:0] W_VBO_ALLOC = 8'd4;
  localparam logic [7:0] W_DRAW      = 8'd4;
  localparam logic [7:0] W_FENCE     = 8'd1;
  localparam logic [7:0] W_PRESENT   = 8'd2;
  localparam logic [7:0] W_CLEAR     = 8'd8;

  localparam logic [31:0] GL_LESS     = 32'h0000_0201;
  localparam logic [31:0] GL_ONE      = 32'h0000_0001;
  localparam logic [31:0] GL_ZERO     = 32'h0000_0000;
  localparam logic [31:0] GL_BACK     = 32'h0000_0405;
  localparam logic [31:0] GL_CCW      = 32'h0000_0901;
  localparam logic [31:0] GL_ALWAYS   = 32'h0000_0207;
  localparam logic [31:0] GL_SMOOTH   = 32'h0000_1D01;
  localparam logic [31:0] GL_KEEP     = 32'h0000_1E00;
  localparam logic [31:0] GL_MODULATE = 32'h0000_2100;
  localparam logic [31:0] GL_SPHERE_MAP = 32'h0000_2402;
  localparam logic [31:0] F_ONE      = 32'h3F80_0000;
  localparam logic [31:0] GL_REPLACE  = 32'h0000_1E01;
  localparam logic [31:0] GL_TEXTURE  = 32'h0000_1702;

  logic [2:0]  state_q;
  logic [31:0] rptr_q;
  logic [31:0] cur_addr_q;
  logic [31:0] word_q;
  logic        hdr_q;
  logic [7:0]  op_q;
  logic [7:0]  words_q;
  logic [7:0]  body_idx_q;

  logic        fault_q;
  logic [31:0] fault_info_q;
  logic [31:0] fence_q;
  logic [31:0] draws_q;
  logic [7:0]  inflight_q;
  logic        vtex_bad;

  logic [31:0] state_q_mem [0:63][0:3];
  logic [31:0] mat_q [0:79];

  logic [5:0]  st_field_q;
  logic [2:0]  st_width_q;
  logic [2:0]  st_left_q;
  logic [2:0]  st_phase_q;
  logic [1:0]  st_index_q;

  logic [2:0]  mat_slot_q;
  logic [6:0]  mat_waddr;

  logic [4:0]  vtex_mask_q;
  logic        vtex_seen_q;
  logic [31:0] vtex_vaddr_q [0:4];
  logic [31:0] vtex_info_q [0:4];

  logic [31:0] tex_tag_q [0:63];
  logic [31:0] tex_wh_q [0:63];
  logic [31:0] tex_fmt_q [0:63];
  logic [31:0] tex_smp_q [0:63];
  logic        tex_valid_q [0:63];
  logic [5:0]  tex_alloc_q;
  logic [31:0] tex_h_q;
  logic [31:0] tex_v_q;
  logic [31:0] tex_wh_in_q;
  logic [31:0] tex_fmt_in_q;
  logic [31:0] tex_smp_in_q;
  logic [5:0]  tex_wr_slot;
  logic        tex_wr_new;

  logic [31:0] vbo_handle_q;
  logic [31:0] vbo_offset_q;
  logic [31:0] vbo_bytes_q;
  logic [31:0] vbo_base_q;
  logic [31:0] vbo_k;
  logic [31:0] vbo_rem;
  logic [31:0] vbo_pay_addr;
  logic [3:0]  vbo_strb;

  logic [31:0] job_first_q;
  logic [31:0] job_count_q;
  logic [31:0] job_prim_q;
  logic [31:0] job_tag_q;
  logic        draw_pending_q;

  logic        fence_pending_q;
  logic [31:0] fence_pend_seq_q;

  logic        present_pending_q;
  logic [31:0] present_pend_buf_q;
  logic [31:0] present_pend_flags_q;

  logic        clear_pending_q;
  logic        clear_active_q;
  logic [223:0] clear_words_q;
  logic        clear_scr_en_q;
  logic [127:0] clear_scr_q;
  logic        present_pulse_q;
  logic [31:0] clear_stage_q [0:7];
  logic [31:0] aux_q [0:15];

  logic        fifo_wr_en;
  logic [67:0] fifo_wr_data;
  logic        fifo_rd_en;
  logic [67:0] fifo_rd_data;
  logic        fifo_empty;
  logic        fifo_full;
  logic [4:0]  fifo_count;
  logic        fifo_flush;

  logic [2:0]  wstate_q;
  logic [31:0] waddr_q;
  logic [31:0] wword_q;
  logic [3:0]  wstrb_q;

  logic [32:0] hdr_end;
  logic [32:0] vbo_addr;
  logic [32:0] vbo_span;
  logic [32:0] vbo_bytes_ext;
  logic [32:0] vbo_expected;

  logic        body_last;
  logic        writes_idle;

  function automatic logic op_known(input logic [7:0] op);
    case (op)
      PKT_NOP, PKT_STATE, PKT_MATRIX, PKT_VTEX, PKT_TEXDEF,
      PKT_VBO_ALLOC, PKT_VBO_WRITE, PKT_DRAW, PKT_FENCE,
      PKT_PRESENT, PKT_CLEAR: op_known = 1'b1;
      default: op_known = 1'b0;
    endcase
  endfunction

  function automatic logic hdr_words_ok(input logic [7:0] op, input logic [7:0] words);
    case (op)
      PKT_MATRIX: hdr_words_ok = (words == W_MATRIX);
      PKT_VTEX: hdr_words_ok = (words == W_VTEX);
      PKT_TEXDEF: hdr_words_ok = (words == W_TEXDEF);
      PKT_VBO_ALLOC: hdr_words_ok = (words == W_VBO_ALLOC);
      PKT_VBO_WRITE: hdr_words_ok = (words >= 8'd4);
      PKT_DRAW: hdr_words_ok = (words == W_DRAW);
      PKT_FENCE: hdr_words_ok = (words == W_FENCE);
      PKT_PRESENT: hdr_words_ok = (words == W_PRESENT);
      PKT_CLEAR: hdr_words_ok = (words == W_CLEAR);
      default: hdr_words_ok = 1'b1;
    endcase
  endfunction

  function automatic logic [2:0] state_width(input logic [15:0] field);
    case (field)
      GPU_ST_VIEWPORT, GPU_ST_SCISSOR_BOX, GPU_ST_FOG_COLOR,
      GPU_ST_COLOR_MASK, GPU_ST_TEXENVCOLOR_0, GPU_ST_TEXENVCOLOR_1: state_width = 3'd4;
      GPU_ST_STENCIL_OPS: state_width = 3'd3;
      GPU_ST_DEPTH_RANGE, GPU_ST_POLY_FACTOR, GPU_ST_FOG_RANGE: state_width = 3'd2;
      default: state_width = 3'd1;
    endcase
  endfunction

  function automatic logic [3:0] byte_mask(input logic [31:0] remaining);
    if (remaining >= 32'd4) begin
      byte_mask = 4'hF;
    end else if (remaining == 32'd3) begin
      byte_mask = 4'h7;
    end else if (remaining == 32'd2) begin
      byte_mask = 4'h3;
    end else if (remaining == 32'd1) begin
      byte_mask = 4'h1;
    end else begin
      byte_mask = 4'h0;
    end
  endfunction

  function automatic logic vtex_bad_addr(input logic [31:0] vaddr);
    vtex_bad_addr = ((vaddr - VRAM_BASE) >= VRAM_SIZE);
  endfunction

  assign hdr_end      = {1'b0, rptr_q} + 33'd4 + {23'd0, word_q[15:8], 2'b00};
  assign vbo_span     = {1'b0, vbo_handle_q} + {1'b0, vbo_offset_q} + {1'b0, word_q};
  assign vbo_bytes_ext = {1'b0, word_q} + 33'd3;
  assign vbo_expected = 33'd3 + (vbo_bytes_ext >> 2);

  assign vbo_k        = {24'd0, body_idx_q} - 32'd3;
  assign vbo_rem      = vbo_bytes_q - (vbo_k << 2);
  assign vbo_pay_addr = vbo_base_q + (vbo_k << 2);
  assign vbo_strb     = byte_mask(vbo_rem);
  assign vbo_addr     = {1'b0, vbo_handle_q} + {1'b0, vbo_offset_q};

  assign mat_waddr    = {mat_slot_q, 4'h0} + 7'(body_idx_q[4:0] - 5'd1);
  assign body_last    = (body_idx_q + 8'd1 == words_q);
  assign writes_idle  = (wstate_q == W_IDLE) && fifo_empty;

  assign o_cmd_rptr   = rptr_q;
  assign o_fault      = fault_q;
  assign o_fault_info = fault_info_q;
  assign o_fence_seq  = fence_q;
  assign o_draws_issued = draws_q;

  logic draw_start_c;
  logic clear_start_c;

  // Clears are drained before any queued draw. Once a clear is handed off,
  // clear_active_q keeps draws back until the clear engine reports done.
  assign o_clear      = clear_pending_q && writes_idle && !clear_active_q &&
                        (inflight_q == 8'd0);
  assign clear_start_c = o_clear && i_clear_ready;
  assign o_draw_valid = draw_pending_q && writes_idle && !clear_active_q &&
                        !clear_start_c;
  assign draw_start_c = o_draw_valid && i_draw_ready;

  assign o_draw_first = job_first_q;
  assign o_draw_vertex_count = job_count_q;
  assign o_draw_prim  = job_prim_q;
  assign o_draw_tag   = job_tag_q;
  assign o_draw_mask  = vtex_mask_q;
  assign o_draw_vaddr = {vtex_vaddr_q[4], vtex_vaddr_q[3], vtex_vaddr_q[2],
                         vtex_vaddr_q[1], vtex_vaddr_q[0]};
  assign o_draw_info  = {vtex_info_q[4], vtex_info_q[3], vtex_info_q[2],
                         vtex_info_q[1], vtex_info_q[0]};
  assign o_clear_words = clear_words_q;
  assign o_clear_scr_en = clear_scr_en_q;
  assign o_clear_scr = clear_scr_q;
  assign o_present    = present_pulse_q;
  assign o_st_value   = state_q_mem[i_st_field][i_st_index];
  assign o_mat_value  = mat_q[i_mat_addr];
  assign o_aux_value  = aux_q[i_aux_sel];

  assign o_busy = (state_q != S_IDLE && state_q != S_FAULT) ||
                  draw_pending_q || fence_pending_q || present_pending_q ||
                  clear_pending_q || clear_active_q ||
                  !writes_idle || (i_cmd_wptr != rptr_q) ||
                  (inflight_q != 8'd0);

  assign m_araddr  = cur_addr_q;
  assign m_arvalid = (state_q == S_AR);
  assign m_arlen   = 8'd0;
  assign m_arsize  = 3'd2;
  assign m_arburst = 2'b01;
  assign m_rready  = (state_q == S_R);

  assign m_awaddr  = waddr_q;
  assign m_awvalid = (wstate_q == W_BOTH) || (wstate_q == W_AW);
  assign m_awlen   = 8'd0;
  assign m_awsize  = 3'd2;
  assign m_awburst = 2'b01;
  assign m_wdata   = waddr_q[2] ? {wword_q, 32'h0} : {32'h0, wword_q};
  assign m_wstrb   = waddr_q[2] ? {wstrb_q, 4'h0} : {4'h0, wstrb_q};
  assign m_wvalid  = (wstate_q == W_BOTH) || (wstate_q == W_W);
  assign m_wlast   = 1'b1;
  assign m_bready  = (wstate_q == W_B);

  assign fifo_flush = i_reset;
  assign fifo_rd_en = (wstate_q == W_IDLE) && !fifo_empty;

  always_comb begin
    vtex_bad = 1'b0;
    for (int unsigned a = 0; a < 5; a++) begin
      if (vtex_mask_q[a] && vtex_bad_addr(vtex_vaddr_q[a])) begin
        vtex_bad = 1'b1;
      end
    end
  end

  always_comb begin
    o_tex_hit = 1'b0;
    o_tex_wh = 32'h0;
    o_tex_fmt = 32'h0;
    o_tex_sampler = 32'h0;
    for (int unsigned k = 0; k < TEX_SLOTS; k++) begin
      if (tex_valid_q[k] && tex_tag_q[k] == i_tex_handle) begin
        o_tex_hit = 1'b1;
        o_tex_wh = tex_wh_q[k];
        o_tex_fmt = tex_fmt_q[k];
        o_tex_sampler = tex_smp_q[k];
      end
    end
  end

  always_comb begin
    tex_wr_slot = tex_alloc_q;
    tex_wr_new = 1'b1;
    for (int unsigned k = 0; k < TEX_SLOTS; k++) begin
      if (tex_valid_q[k] && tex_tag_q[k] == tex_h_q) begin
        tex_wr_slot = 6'(k);
        tex_wr_new = 1'b0;
      end
    end
  end

  fifo_sync #(
    .WIDTH(68),
    .DEPTH(VBO_FIFO_DEPTH)
  ) u_vbo_fifo (
    .clk(clk),
    .rst_n(rst_n),
    .i_flush(fifo_flush),
    .i_wr_en(fifo_wr_en),
    .i_wr_data(fifo_wr_data),
    .i_rd_en(fifo_rd_en),
    .o_rd_data(fifo_rd_data),
    .o_full(fifo_full),
    .o_empty(fifo_empty),
    .o_count(fifo_count)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wstate_q <= W_IDLE;
      waddr_q <= 32'h0;
      wword_q <= 32'h0;
      wstrb_q <= 4'h0;
    end else begin
      case (wstate_q)
        W_IDLE: begin
          if (!fifo_empty) begin
            wstate_q <= W_WAIT;
          end
        end
        W_WAIT: begin
          waddr_q <= fifo_rd_data[67:36];
          wword_q <= fifo_rd_data[35:4];
          wstrb_q <= fifo_rd_data[3:0];
          wstate_q <= W_BOTH;
        end
        W_BOTH: begin
          if (m_awready && m_wready) begin
            wstate_q <= W_B;
          end else if (m_awready) begin
            wstate_q <= W_W;
          end else if (m_wready) begin
            wstate_q <= W_AW;
          end
        end
        W_AW: begin
          if (m_awready) begin
            wstate_q <= W_B;
          end
        end
        W_W: begin
          if (m_wready) begin
            wstate_q <= W_B;
          end
        end
        W_B: begin
          if (m_bvalid) begin
            wstate_q <= W_IDLE;
          end
        end
        default: begin
          wstate_q <= W_IDLE;
        end
      endcase
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n || i_reset) begin
      state_q <= S_IDLE;
      rptr_q <= rst_n ? i_cmd_wptr : 32'h0;
      cur_addr_q <= 32'h0;
      word_q <= 32'h0;
      hdr_q <= 1'b1;
      op_q <= PKT_NOP;
      words_q <= 8'd0;
      body_idx_q <= 8'd0;
      fault_q <= 1'b0;
      fault_info_q <= 32'h0;
      fence_q <= 32'h0;
      draws_q <= 32'h0;
      inflight_q <= 8'd0;
      st_field_q <= 6'h0;
      st_width_q <= 3'd0;
      st_left_q <= 3'd0;
      st_phase_q <= 3'd0;
      st_index_q <= 2'd0;
      mat_slot_q <= 3'd0;
      vtex_mask_q <= 5'd0;
      vtex_seen_q <= 1'b0;
      tex_alloc_q <= 6'd0;
      tex_h_q <= 32'h0;
      tex_v_q <= 32'h0;
      tex_wh_in_q <= 32'h0;
      tex_fmt_in_q <= 32'h0;
      tex_smp_in_q <= 32'h0;
      vbo_handle_q <= 32'h0;
      vbo_offset_q <= 32'h0;
      vbo_bytes_q <= 32'h0;
      vbo_base_q <= 32'h0;
      job_first_q <= 32'h0;
      job_count_q <= 32'h0;
      job_prim_q <= 32'h0;
      job_tag_q <= 32'h0;
      draw_pending_q <= 1'b0;
      fence_pending_q <= 1'b0;
      fence_pend_seq_q <= 32'h0;
      present_pending_q <= 1'b0;
      present_pend_buf_q <= 32'h0;
      present_pend_flags_q <= 32'h0;
      clear_pending_q <= 1'b0;
      clear_active_q <= 1'b0;
      clear_words_q <= 224'h0;
      clear_scr_en_q <= 1'b0;
      clear_scr_q <= 128'h0;
      present_pulse_q <= 1'b0;
      fifo_wr_en <= 1'b0;
      fifo_wr_data <= 68'h0;
      for (int unsigned f = 0; f < 64; f++) begin
        for (int unsigned e = 0; e < 4; e++) begin
          state_q_mem[f][e] <= 32'h0;
        end
      end
      state_q_mem[GPU_ST_DEPTH_FUNC[5:0]][0] <= GL_LESS;
      state_q_mem[GPU_ST_DEPTH_MASK[5:0]][0] <= 32'h1;
      state_q_mem[GPU_ST_BLEND_SRC[5:0]][0] <= GL_ONE;
      state_q_mem[GPU_ST_BLEND_DST[5:0]][0] <= GL_ZERO;
      state_q_mem[GPU_ST_CULL_MODE[5:0]][0] <= GL_BACK;
      state_q_mem[GPU_ST_FRONT_FACE[5:0]][0] <= GL_CCW;
      state_q_mem[GPU_ST_ALPHA_FUNC[5:0]][0] <= GL_ALWAYS;
      state_q_mem[GPU_ST_SHADE_MODEL[5:0]][0] <= GL_SMOOTH;
      state_q_mem[GPU_ST_STENCIL_FUNC[5:0]][0] <= GL_ALWAYS;
      state_q_mem[GPU_ST_STENCIL_OPS[5:0]][0] <= GL_KEEP;
      state_q_mem[GPU_ST_STENCIL_OPS[5:0]][1] <= GL_KEEP;
      state_q_mem[GPU_ST_STENCIL_OPS[5:0]][2] <= GL_KEEP;
      state_q_mem[GPU_ST_STENCIL_MASK[5:0]][0] <= 32'hFFFF_FFFF;
      state_q_mem[GPU_ST_STENCIL_WMASK[5:0]][0] <= 32'hFFFF_FFFF;
      for (int unsigned c = 0; c < 4; c++) begin
        state_q_mem[GPU_ST_COLOR_MASK[5:0]][c] <= 32'h1;
      end
      state_q_mem[GPU_ST_DEPTH_RANGE[5:0]][0] <= 32'h0;
      state_q_mem[GPU_ST_DEPTH_RANGE[5:0]][1] <= F_ONE;
      state_q_mem[GPU_ST_FOG_DENSITY[5:0]][0] <= F_ONE;
      state_q_mem[GPU_ST_FOG_RANGE[5:0]][0] <= 32'h0;
      state_q_mem[GPU_ST_FOG_RANGE[5:0]][1] <= F_ONE;
      state_q_mem[GPU_ST_TEXENV_0[5:0]][0] <= GL_MODULATE;
      state_q_mem[GPU_ST_TEXENV_1[5:0]][0] <= GL_MODULATE;
      state_q_mem[GPU_ST_TEXGEN[5:0]][0] <= GL_SPHERE_MAP;
      // Per-unit texgen defaults: disabled, sphere map mode.
      state_q_mem[GPU_ST_TEXGEN_ENABLE_0[5:0]][0] <= 32'h0;
      state_q_mem[GPU_ST_TEXGEN_ENABLE_1[5:0]][0] <= 32'h0;
      state_q_mem[GPU_ST_TEXGEN_MODE_0[5:0]][0] <= GL_SPHERE_MAP;
      state_q_mem[GPU_ST_TEXGEN_MODE_1[5:0]][0] <= GL_SPHERE_MAP;
      // Per-unit combine defaults: REPLACE, src0=TEXTURE src1=PRIMARY_COLOR
      // src2=CONSTANT, operand0/1/2=SRC_COLOR/SRC_ALPHA, scale=1.0.
      // Packed words use the low 8 bits of each GL enum.
      state_q_mem[GPU_ST_COMBINE_MODE_0[5:0]][0] <= {16'h0, 8'h01, 8'h01};
      state_q_mem[GPU_ST_COMBINE_SRC_RGB_0[5:0]][0] <= {8'h00, 8'h76, 8'h77, 8'h02};
      state_q_mem[GPU_ST_COMBINE_SRC_ALPHA_0[5:0]][0] <= {8'h00, 8'h76, 8'h77, 8'h02};
      state_q_mem[GPU_ST_COMBINE_OPERAND_RGB_0[5:0]][0] <= 32'h0;
      state_q_mem[GPU_ST_COMBINE_OPERAND_ALPHA_0[5:0]][0] <= {8'h00, 8'h02, 8'h02, 8'h02};
      state_q_mem[GPU_ST_COMBINE_SCALE_0[5:0]][0] <= 32'h0;
      state_q_mem[GPU_ST_COMBINE_MODE_1[5:0]][0] <= {16'h0, 8'h01, 8'h01};
      state_q_mem[GPU_ST_COMBINE_SRC_RGB_1[5:0]][0] <= {8'h00, 8'h76, 8'h77, 8'h02};
      state_q_mem[GPU_ST_COMBINE_SRC_ALPHA_1[5:0]][0] <= {8'h00, 8'h76, 8'h77, 8'h02};
      state_q_mem[GPU_ST_COMBINE_OPERAND_RGB_1[5:0]][0] <= 32'h0;
      state_q_mem[GPU_ST_COMBINE_OPERAND_ALPHA_1[5:0]][0] <= {8'h00, 8'h02, 8'h02, 8'h02};
      state_q_mem[GPU_ST_COMBINE_SCALE_1[5:0]][0] <= 32'h0;
      for (int unsigned m = 0; m < 80; m++) begin
        mat_q[m] <= ((m % 16) == 0 || (m % 16) == 5 || (m % 16) == 10 || (m % 16) == 15) ? F_ONE : 32'h0;
      end
      for (int unsigned t = 0; t < TEX_SLOTS; t++) begin
        tex_tag_q[t] <= 32'h0;
        tex_wh_q[t] <= 32'h0;
        tex_fmt_q[t] <= 32'h0;
        tex_smp_q[t] <= 32'h0;
        tex_valid_q[t] <= 1'b0;
      end
      for (int unsigned v = 0; v < 5; v++) begin
        vtex_vaddr_q[v] <= 32'h0;
        vtex_info_q[v] <= 32'h0;
      end
      for (int unsigned cs = 0; cs < 8; cs++) begin
        clear_stage_q[cs] <= 32'h0;
      end
      for (int unsigned a = 0; a < 16; a++) begin
        aux_q[a] <= 32'h0;
      end
    end else begin
      present_pulse_q <= 1'b0;
      fifo_wr_en <= 1'b0;

      if (draw_start_c) begin
        draw_pending_q <= 1'b0;
        draws_q <= draws_q + 32'd1;
      end

      if (i_clear_done) begin
        clear_active_q <= 1'b0;
      end

      if (clear_start_c) begin
        clear_pending_q <= 1'b0;
        clear_active_q <= 1'b1;
      end

      inflight_q <= inflight_q +
                    8'(draw_start_c ? 1 : 0) +
                    8'(clear_start_c ? 1 : 0) -
                    8'((i_draw_done && (inflight_q != 8'd0)) ? 1 : 0) -
                    8'((i_clear_done && (inflight_q != 8'd0)) ? 1 : 0);

      // Fences and presents wait for outstanding draws and clears so the host
      // sees completed work before the sequence number or scanout swap moves.
      if (fence_pending_q && writes_idle && inflight_q == 8'd0) begin
        fence_q <= fence_pend_seq_q;
        fence_pending_q <= 1'b0;
      end

      if (present_pending_q && writes_idle && inflight_q == 8'd0) begin
        aux_q[9] <= present_pend_buf_q;
        aux_q[10] <= present_pend_flags_q;
        present_pulse_q <= 1'b1;
        present_pending_q <= 1'b0;
      end

      case (state_q)
        S_IDLE: begin
          if (!draw_pending_q && !fence_pending_q && !present_pending_q &&
              !clear_pending_q) begin
            if (i_cmd_wptr != rptr_q) begin
              if (i_cmd_base[1:0] != 2'b00 || i_cmd_size[1:0] != 2'b00 ||
                  i_cmd_size < 32'd8 || rptr_q >= i_cmd_size ||
                  i_cmd_wptr >= i_cmd_size) begin
                fault_q <= 1'b1;
                fault_info_q <= {8'h00, PKT_NOP, 8'd0, GPU_FAULT_RING};
                state_q <= S_FAULT;
              end else if (!hdr_q && op_q == PKT_VBO_WRITE &&
                           body_idx_q >= 8'd3 &&
                           (fifo_full || fifo_count >= 5'(VBO_FIFO_DEPTH / 2))) begin
                state_q <= S_IDLE;
              end else begin
                cur_addr_q <= i_cmd_base + rptr_q;
                state_q <= S_AR;
              end
            end
          end
        end

        S_AR: begin
          if (m_arready) begin
            state_q <= S_R;
          end
        end

        S_R: begin
          if (m_rvalid) begin
            word_q <= cur_addr_q[2] ? m_rdata[63:32] : m_rdata[31:0];
            state_q <= S_PROC;
          end
        end

        S_PROC: begin
          if (hdr_q) begin
            if (!op_known(word_q[7:0])) begin
              fault_q <= 1'b1;
              fault_info_q <= {8'h00, word_q[7:0], word_q[15:8], GPU_FAULT_OPCODE};
              state_q <= S_FAULT;
            end else if (!hdr_words_ok(word_q[7:0], word_q[15:8])) begin
              fault_q <= 1'b1;
              fault_info_q <= {8'h00, word_q[7:0], word_q[15:8], GPU_FAULT_LENGTH};
              state_q <= S_FAULT;
            end else if (hdr_end > {1'b0, i_cmd_size}) begin
              fault_q <= 1'b1;
              fault_info_q <= {8'h00, word_q[7:0], word_q[15:8], GPU_FAULT_RING};
              state_q <= S_FAULT;
            end else begin
              op_q <= word_q[7:0];
              words_q <= word_q[15:8];
              body_idx_q <= 8'd0;
              st_phase_q <= 3'd0;
              st_field_q <= 6'h0;
              mat_slot_q <= 3'd0;
              if (rptr_q + 32'd4 == i_cmd_size) begin
                rptr_q <= 32'h0;
              end else begin
                rptr_q <= rptr_q + 32'd4;
              end
              hdr_q <= 1'b0;
              state_q <= (word_q[15:8] == 8'd0) ? S_END : S_IDLE;
            end
          end else begin
            body_idx_q <= body_last ? 8'd0 : body_idx_q + 8'd1;
            if (rptr_q + 32'd4 == i_cmd_size) begin
              rptr_q <= 32'h0;
            end else begin
              rptr_q <= rptr_q + 32'd4;
            end
            state_q <= body_last ? S_END : S_IDLE;

            case (op_q)
              PKT_STATE: begin
                // Each entry is field, word count, then the value words.
                if (st_phase_q == 3'd0) begin
                  if (word_q < {16'h0, GPU_ST_BLEND} ||
                      word_q > {16'h0, GPU_ST_COMBINE_SCALE_1}) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_FIELD};
                    state_q <= S_FAULT;
                  end else begin
                    st_field_q <= word_q[5:0];
                    st_width_q <= state_width(word_q[15:0]);
                    st_phase_q <= 3'd1;
                  end
                end else if (st_phase_q == 3'd1) begin
                  if (word_q != {29'd0, st_width_q}) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_LENGTH};
                    state_q <= S_FAULT;
                  end else begin
                    st_phase_q <= 3'd2;
                    st_left_q <= st_width_q;
                    st_index_q <= 2'd0;
                  end
                end else begin
                  state_q_mem[st_field_q][st_index_q] <= word_q;
                  if (st_left_q == 3'd1) begin
                    st_phase_q <= 3'd0;
                    st_left_q <= 3'd0;
                  end else begin
                    st_left_q <= st_left_q - 3'd1;
                    st_index_q <= st_index_q + 2'd1;
                  end
                end
              end

              PKT_MATRIX: begin
                if (body_idx_q == 8'd0) begin
                  if (word_q > 32'd4) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_LENGTH};
                    state_q <= S_FAULT;
                  end else begin
                    mat_slot_q <= word_q[2:0];
                  end
                end else begin
                  mat_q[mat_waddr] <= word_q;
                end
              end

              PKT_VTEX: begin
                if (body_idx_q == 8'd0) begin
                  if (word_q[31:5] != 27'h0 || word_q[0] != 1'b1) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_VTEX};
                    state_q <= S_FAULT;
                  end else begin
                    vtex_mask_q <= word_q[4:0];
                  end
                end else if (body_idx_q <= 8'd5) begin
                  vtex_vaddr_q[3'(body_idx_q - 8'd1)] <= word_q;
                end else if (body_idx_q <= 8'd10) begin
                  vtex_info_q[3'(body_idx_q - 8'd6)] <= word_q;
                end
              end

              PKT_TEXDEF: begin
                case (body_idx_q)
                  8'd0: tex_h_q <= word_q;
                  8'd1: tex_v_q <= word_q;
                  8'd2: tex_wh_in_q <= word_q;
                  8'd3: tex_fmt_in_q <= word_q;
                  8'd4: tex_smp_in_q <= word_q;
                  default: begin
                  end
                endcase
              end

              PKT_VBO_ALLOC: begin
              end

              PKT_VBO_WRITE: begin
                if (body_idx_q == 8'd0) begin
                  vbo_handle_q <= word_q;
                end else if (body_idx_q == 8'd1) begin
                  vbo_offset_q <= word_q;
                end else if (body_idx_q == 8'd2) begin
                  if (word_q == 32'h0) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_LENGTH};
                    state_q <= S_FAULT;
                  end else if (vbo_expected != {25'd0, words_q}) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_LENGTH};
                    state_q <= S_FAULT;
                  end else if (vbo_addr[1:0] != 2'b00) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_ALIGN};
                    state_q <= S_FAULT;
                  end else if ((vbo_addr - {1'b0, VRAM_BASE} >= {1'b0, VRAM_SIZE}) ||
                               (vbo_span - {1'b0, VRAM_BASE} > {1'b0, VRAM_SIZE})) begin
                    fault_q <= 1'b1;
                    fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_VRAM};
                    state_q <= S_FAULT;
                  end else begin
                    vbo_bytes_q <= word_q;
                    vbo_base_q <= vbo_handle_q + vbo_offset_q;
                  end
                end else begin
                  fifo_wr_en <= 1'b1;
                  fifo_wr_data <= {vbo_pay_addr, word_q, vbo_strb};
                end
              end

              PKT_DRAW: begin
                case (body_idx_q)
                  8'd0: job_first_q <= word_q;
                  8'd1: job_count_q <= word_q;
                  8'd2: job_prim_q <= word_q;
                  default: job_tag_q <= word_q;
                endcase
              end

              PKT_FENCE: begin
                fence_pend_seq_q <= word_q;
              end

              PKT_PRESENT: begin
                if (body_idx_q == 8'd0) begin
                  present_pend_buf_q <= word_q;
                end else begin
                  present_pend_flags_q <= word_q;
                end
              end

              PKT_CLEAR: begin
                clear_stage_q[body_idx_q[2:0]] <= word_q;
              end

              default: begin
              end
            endcase
          end
        end

        S_END: begin
          state_q <= S_IDLE;
          hdr_q <= 1'b1;
          body_idx_q <= 8'd0;
          case (op_q)
            PKT_STATE: begin
              if (st_phase_q != 3'd0) begin
                fault_q <= 1'b1;
                fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_LENGTH};
                state_q <= S_FAULT;
              end
            end
            PKT_MATRIX: begin
            end
            PKT_VTEX: begin
              if (vtex_mask_q == 5'd0) begin
                fault_q <= 1'b1;
                fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_VTEX};
                state_q <= S_FAULT;
              end else if (vtex_bad) begin
                fault_q <= 1'b1;
                fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_VRAM};
                state_q <= S_FAULT;
              end else begin
                vtex_seen_q <= 1'b1;
              end
            end
            PKT_TEXDEF: begin
              if (tex_h_q == 32'h0 || tex_h_q != tex_v_q ||
                  tex_wh_in_q[15:0] == 16'h0 || tex_wh_in_q[15:0] > 16'd1024 ||
                  tex_wh_in_q[31:16] == 16'h0 || tex_wh_in_q[31:16] > 16'd1024 ||
                  (tex_wh_in_q[15:0] & (tex_wh_in_q[15:0] - 16'd1)) != 16'h0 ||
                  (tex_wh_in_q[31:16] & (tex_wh_in_q[31:16] - 16'd1)) != 16'h0 ||
                  tex_fmt_in_q[7:0] == 8'h0 || tex_fmt_in_q[7:0] > 8'd11 ||
                  tex_fmt_in_q[15:8] > 8'd4) begin
                fault_q <= 1'b1;
                fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_TEX};
                state_q <= S_FAULT;
              end else begin
                tex_tag_q[tex_wr_slot] <= tex_h_q;
                tex_wh_q[tex_wr_slot] <= tex_wh_in_q;
                tex_fmt_q[tex_wr_slot] <= tex_fmt_in_q;
                tex_smp_q[tex_wr_slot] <= tex_smp_in_q;
                tex_valid_q[tex_wr_slot] <= 1'b1;
                if (tex_wr_new) begin
                  tex_alloc_q <= (tex_wr_slot == 6'(TEX_SLOTS - 1)) ? 6'd0 : tex_wr_slot + 6'd1;
                end
              end
            end
            PKT_DRAW: begin
              if (vtex_seen_q != 1'b1 || vtex_mask_q == 5'd0) begin
                fault_q <= 1'b1;
                fault_info_q <= {8'h00, op_q, words_q, GPU_FAULT_VTEX};
                state_q <= S_FAULT;
              end else if (job_count_q != 32'h0) begin
                draw_pending_q <= 1'b1;
              end
            end
            PKT_FENCE: begin
              fence_pending_q <= 1'b1;
            end
            PKT_PRESENT: begin
              present_pending_q <= 1'b1;
            end
            PKT_CLEAR: begin
              // Host layout is {mask, depth, stencil, r, g, b, a, 0}; the
              // clear engine wants a different order and drops the pad word.
              aux_q[0] <= clear_stage_q[0];
              aux_q[1] <= clear_stage_q[1];
              aux_q[2] <= clear_stage_q[2];
              aux_q[3] <= clear_stage_q[3];
              aux_q[4] <= clear_stage_q[4];
              aux_q[5] <= clear_stage_q[5];
              aux_q[6] <= clear_stage_q[6];
              aux_q[7] <= clear_stage_q[7];
              clear_words_q <= {clear_stage_q[2], clear_stage_q[6],
                                clear_stage_q[5], clear_stage_q[4],
                                clear_stage_q[3], clear_stage_q[1],
                                clear_stage_q[0]};
              // Capture the scissor at packet time; state writes that follow
              // this clear should not change the rectangle it uses.
              clear_scr_en_q <= state_q_mem[GPU_ST_SCISSOR_TEST[5:0]][0] != 32'h0;
              clear_scr_q <= {state_q_mem[GPU_ST_SCISSOR_BOX[5:0]][3],
                              state_q_mem[GPU_ST_SCISSOR_BOX[5:0]][2],
                              state_q_mem[GPU_ST_SCISSOR_BOX[5:0]][1],
                              state_q_mem[GPU_ST_SCISSOR_BOX[5:0]][0]};
              clear_pending_q <= 1'b1;
            end
            default: begin
            end
          endcase
        end

        S_FAULT: begin
          state_q <= S_FAULT;
        end

        default: begin
          state_q <= S_IDLE;
        end
      endcase
    end
  end

endmodule

`default_nettype wire
