`timescale 1ns/1ps

// Scissor-aware clear engine. Converts the GL bottom-left scissor into
// framebuffer rows, clears color in one pass and depth/stencil in a
// second pass, and drives its own AXI write port.

`default_nettype none

module gpu_clear #(
  parameter int unsigned FRAME_W = 1280,
  parameter int unsigned FRAME_H = 720
) (
  input  logic         clk,
  input  logic         rst_n,
  input  logic [31:0]  i_fb_base,
  input  logic [31:0]  i_fb_stride,
  input  logic [31:0]  i_z_base,
  input  logic         i_valid,
  output logic         o_ready,
  input  logic [223:0] i_words,
  input  logic         i_scr_en,
  input  logic [127:0] i_scr,
  output logic         o_done,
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

  localparam logic [2:0] C_IDLE = 3'd0;
  localparam logic [2:0] C_NEXT = 3'd1;
  localparam logic [2:0] C_AW   = 3'd2;
  localparam logic [2:0] C_W    = 3'd3;
  localparam logic [2:0] C_B    = 3'd4;

  localparam logic [1:0] P_COLOR = 2'd0;
  localparam logic [1:0] P_DEPTH = 2'd1;

  localparam logic [31:0] GL_COLOR_BIT   = 32'h0000_4000;
  localparam logic [31:0] GL_DEPTH_BIT   = 32'h0000_0100;
  localparam logic [31:0] GL_STENCIL_BIT = 32'h0000_0400;

  logic [2:0]  st_q;
  logic [31:0] fb_q;
  logic [31:0] stride_q;
  logic [31:0] zb_q;
  logic [31:0] color_q;
  logic [31:0] z_q;
  logic        do_color_q;
  logic        do_depth_q;
  logic        do_stencil_q;
  logic [15:0] xs_q;
  logic [15:0] xend_q;
  logic [15:0] xr_q;
  logic [15:0] y_q;
  logic [15:0] yend_q;
  logic [15:0] total_q;
  logic        start_odd_q;
  logic        tail_odd_q;
  logic        first_q;
  logic [1:0]  phase_q;
  logic [15:0] beat_q;
  logic [15:0] beats_q;
  logic [15:0] segpx_q;
  logic        done_q;

  logic signed [31:0] zf_q;
  logic [23:0]        zc_c;
  logic signed [31:0] cr_q;
  logic signed [31:0] cg_q;
  logic signed [31:0] cb_q;
  logic signed [31:0] ca_q;

  gpu_f2q u_f2q_z (
    .i_f(i_words[63:32]),
    .o_q(zf_q)
  );

  gpu_f2q u_f2q_r (
    .i_f(i_words[95:64]),
    .o_q(cr_q)
  );

  gpu_f2q u_f2q_g (
    .i_f(i_words[127:96]),
    .o_q(cg_q)
  );

  gpu_f2q u_f2q_b (
    .i_f(i_words[159:128]),
    .o_q(cb_q)
  );

  gpu_f2q u_f2q_a (
    .i_f(i_words[191:160]),
    .o_q(ca_q)
  );

  function automatic logic [7:0] q_u8(input logic signed [31:0] q);
    if (q <= 32'sd0) begin
      q_u8 = 8'h00;
    end else if (q >= 32'sd65536) begin
      q_u8 = 8'hFF;
    end else begin
      q_u8 = 8'(((32'(q) * 32'd255) + 32'd32768) >> 16);
    end
  endfunction

  logic [31:0] color_c;

  assign color_c = {q_u8(ca_q), q_u8(cb_q), q_u8(cg_q), q_u8(cr_q)};

  always_comb begin
    if (zf_q <= 32'sd0) begin
      zc_c = 24'h00_0000;
    end else if (zf_q >= 32'sd65536) begin
      zc_c = 24'hFF_FFFF;
    end else begin
      zc_c = 24'((32'(zf_q) << 8) & 32'h00FF_FFFF);
    end
  end

  logic [15:0] seg_rem_c;
  logic [15:0] segpx_c;
  logic [15:0] beats_c;
  logic [31:0] seg_addr_c;
  logic        last_beat_c;
  logic        last_seg_c;
  logic [3:0]  pix_strb_c;
  logic [7:0]  strb_c;

  assign seg_rem_c = xend_q - (xs_q + xr_q);
  assign segpx_c = (seg_rem_c > 16'd512) ? 16'd512 : seg_rem_c;
  assign beats_c = (segpx_c + 16'd1) >> 1;
  assign seg_addr_c = ((phase_q == P_COLOR) ? fb_q : zb_q) +
                      (32'(y_q) * stride_q) + (32'(xs_q + xr_q) << 2);
  assign last_beat_c = (beat_q == (beats_q - 16'd1));
  assign last_seg_c = ((xr_q + segpx_q) == total_q);

  always_comb begin
    if (phase_q == P_COLOR) begin
      pix_strb_c = 4'hF;
    end else begin
      pix_strb_c = (do_depth_q ? 4'h7 : 4'h0) | (do_stencil_q ? 4'h8 : 4'h0);
    end
    strb_c = {pix_strb_c, pix_strb_c};
    if (first_q && start_odd_q) begin
      strb_c = strb_c & 8'hF0;
    end
    if (last_beat_c && last_seg_c && tail_odd_q) begin
      strb_c = strb_c & 8'h0F;
    end
  end

  assign o_ready = (st_q == C_IDLE);
  assign o_done = done_q;

  assign m_awaddr = seg_addr_c;
  assign m_awvalid = (st_q == C_AW);
  assign m_awlen = 8'(beats_q - 16'd1);
  assign m_awsize = 3'd3;
  assign m_awburst = 2'b01;
  assign m_wdata = {(phase_q == P_COLOR) ? color_q : z_q,
                    (phase_q == P_COLOR) ? color_q : z_q};
  assign m_wstrb = strb_c;
  assign m_wvalid = (st_q == C_W);
  assign m_wlast = (st_q == C_W) && last_beat_c;
  assign m_bready = (st_q == C_B);

  logic signed [31:0] x0_c;
  logic signed [31:0] y0_c;
  logic signed [31:0] w_c;
  logic signed [31:0] h_c;
  logic signed [31:0] xe_c;
  logic signed [31:0] ye_c;
  logic [15:0]        xs_c;
  logic [15:0]        xend_c;
  logic [15:0]        ys_c;
  logic [15:0]        yend_c;

  assign x0_c = $signed(i_scr[31:0]);
  assign y0_c = $signed(i_scr[63:32]);
  assign w_c = $signed(i_scr[95:64]);
  assign h_c = $signed(i_scr[127:96]);
  assign xe_c = x0_c + w_c;
  assign ye_c = y0_c + h_c;

  always_comb begin
    if (!i_scr_en) begin
      xs_c = 16'h0;
      xend_c = 16'(FRAME_W);
      ys_c = 16'h0;
      yend_c = 16'(FRAME_H);
    end else begin
      xs_c = (x0_c <= 32'sd0) ? 16'h0 :
             (x0_c >= $signed(32'(FRAME_W))) ? 16'(FRAME_W) :
             16'(x0_c[15:0]);
      xend_c = (xe_c <= 32'sd0) ? 16'h0 :
               (xe_c >= $signed(32'(FRAME_W))) ? 16'(FRAME_W) :
               16'(xe_c[15:0]);
      ys_c = (y0_c <= 32'sd0) ? 16'h0 :
             (y0_c >= $signed(32'(FRAME_H))) ? 16'(FRAME_H) :
             16'(y0_c[15:0]);
      yend_c = (ye_c <= 32'sd0) ? 16'h0 :
               (ye_c >= $signed(32'(FRAME_H))) ? 16'(FRAME_H) :
               16'(ye_c[15:0]);
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st_q <= C_IDLE;
      fb_q <= 32'h0;
      stride_q <= 32'h0;
      zb_q <= 32'h0;
      color_q <= 32'h0;
      z_q <= 32'h0;
      do_color_q <= 1'b0;
      do_depth_q <= 1'b0;
      do_stencil_q <= 1'b0;
      xs_q <= 16'h0;
      xend_q <= 16'h0;
      xr_q <= 16'h0;
      y_q <= 16'h0;
      yend_q <= 16'h0;
      total_q <= 16'h0;
      start_odd_q <= 1'b0;
      tail_odd_q <= 1'b0;
      first_q <= 1'b0;
      phase_q <= P_COLOR;
      beat_q <= 16'h0;
      beats_q <= 16'h0;
      segpx_q <= 16'h0;
      done_q <= 1'b0;
    end else begin
      done_q <= 1'b0;

      case (st_q)
        C_IDLE: begin
          if (i_valid) begin
            fb_q <= i_fb_base;
            stride_q <= i_fb_stride;
            zb_q <= i_z_base;
            color_q <= color_c;
            z_q <= {8'(i_words[223:192]), zc_c};
            do_color_q <= ((i_words[31:0] & GL_COLOR_BIT) != 32'h0) &&
                          (i_fb_stride != 32'h0);
            do_depth_q <= ((i_words[31:0] & GL_DEPTH_BIT) != 32'h0) &&
                          (i_z_base != 32'h0);
            do_stencil_q <= ((i_words[31:0] & GL_STENCIL_BIT) != 32'h0) &&
                            (i_z_base != 32'h0);
            // GL scissor y is bottom-up. Flip it into top-down rows here;
            // the rasterizer flips its own y after scissor testing instead.
            if (i_scr_en) begin
              xs_q <= 16'(xs_c & 16'hFFFE);
              xend_q <= xend_c;
              y_q <= 16'(FRAME_H) - yend_c;
              yend_q <= 16'(FRAME_H) - ys_c;
              start_odd_q <= xs_c[0];
            end else begin
              xs_q <= 16'h0;
              xend_q <= 16'(FRAME_W);
              y_q <= 16'h0;
              yend_q <= 16'(FRAME_H);
              start_odd_q <= 1'b0;
            end
            xr_q <= 16'h0;
            phase_q <= ((i_words[31:0] & GL_COLOR_BIT) != 32'h0) &&
                       (i_fb_stride != 32'h0) ? P_COLOR : P_DEPTH;
            beat_q <= 16'h0;
            beats_q <= 16'h0;
            segpx_q <= 16'h0;
            first_q <= 1'b0;
            st_q <= C_NEXT;
          end
        end
        C_NEXT: begin
          if (!do_color_q && !do_depth_q && !do_stencil_q) begin
            done_q <= 1'b1;
            st_q <= C_IDLE;
          end else if ((xend_q <= xs_q) || (yend_q <= y_q)) begin
            done_q <= 1'b1;
            st_q <= C_IDLE;
          end else begin
            total_q <= xend_q - xs_q;
            tail_odd_q <= ((xend_q - xs_q) & 16'h1) != 16'h0;
            segpx_q <= segpx_c;
            beats_q <= beats_c;
            beat_q <= 16'h0;
            first_q <= (xr_q == 16'h0) && start_odd_q;
            st_q <= C_AW;
          end
        end
        C_AW: begin
          if (m_awready) begin
            st_q <= C_W;
          end
        end
        C_W: begin
          if (m_wready) begin
            first_q <= 1'b0;
            if (last_beat_c) begin
              st_q <= C_B;
            end else begin
              beat_q <= beat_q + 16'd1;
            end
          end
        end
        C_B: begin
          if (m_bvalid) begin
            if (last_seg_c) begin
              xr_q <= 16'h0;
              if ((phase_q == P_COLOR) && (do_depth_q || do_stencil_q)) begin
                phase_q <= P_DEPTH;
                st_q <= C_NEXT;
              end else if ((y_q + 16'd1) >= yend_q) begin
                done_q <= 1'b1;
                st_q <= C_IDLE;
              end else begin
                y_q <= y_q + 16'd1;
                phase_q <= do_color_q ? P_COLOR : P_DEPTH;
                st_q <= C_NEXT;
              end
            end else begin
              xr_q <= xr_q + segpx_q;
              st_q <= C_NEXT;
            end
          end
        end
        default: begin
          st_q <= C_IDLE;
        end
      endcase
    end
  end

endmodule

`default_nettype wire
