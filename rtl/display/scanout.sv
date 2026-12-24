`timescale 1ns/1ps

// Framebuffer scanout. Prefetches scanlines into a line buffer using
// the AXI read port and streams pixels alongside the VTG. Latches the
// scan base at line 0 so present swaps happen on frame boundaries.

`default_nettype none

module scanout #(
  parameter int unsigned H_ACTIVE = 1280,
  parameter int unsigned H_FP     = 110,
  parameter int unsigned H_SYNC   = 40,
  parameter int unsigned H_BP     = 220,
  parameter int unsigned V_ACTIVE = 720,
  parameter int unsigned V_FP     = 5,
  parameter int unsigned V_SYNC   = 5,
  parameter int unsigned V_BP     = 20,
  parameter int unsigned BURST    = 64,
  parameter int unsigned ADDR_W   = 32
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              i_enable,
  input  logic [ADDR_W-1:0] i_fb_base,
  input  logic [ADDR_W-1:0] i_fb_stride,
  output logic [ADDR_W-1:0] m_araddr,
  output logic              m_arvalid,
  input  logic              m_arready,
  output logic [7:0]        m_arlen,
  output logic [2:0]        m_arsize,
  output logic [1:0]        m_arburst,
  input  logic [63:0]       m_rdata,
  input  logic              m_rvalid,
  output logic              m_rready,
  output logic              o_de,
  output logic              o_hsync,
  output logic              o_vsync,
  output logic [23:0]       o_rgb,
  output logic              o_underrun
);

  localparam int unsigned LINE_WORDS = H_ACTIVE / 2;
  localparam int unsigned WCNT_W     = $clog2(LINE_WORDS + 1);
  localparam int unsigned IDX_W      = $clog2(LINE_WORDS);
  localparam logic [WCNT_W-1:0] LINE_CNT = WCNT_W'(LINE_WORDS);
  localparam logic [WCNT_W-1:0] BURST_CNT = (LINE_WORDS < BURST) ? LINE_CNT : WCNT_W'(BURST);

  logic [11:0] v_x;
  logic [11:0] v_y;
  logic        v_hs;
  logic        v_vs;
  logic        v_de;
  logic        v_line_start;

  logic [11:0] x_d;
  logic [11:0] y_d;
  logic        x_par_d;
  logic        y_par_d;
  logic        de_d;
  logic        hs_d;
  logic        vs_d;
  logic        de_dd;
  logic        hs_dd;
  logic        vs_dd;

  logic [63:0] line_buf [0:1][0:LINE_WORDS-1];
  logic [11:0] held_line [0:1];
  logic        held_ok [0:1];

  logic [WCNT_W-1:0] fetch_left;
  logic [WCNT_W-1:0] burst_left;
  logic [WCNT_W-1:0] wr_ptr;
  logic [ADDR_W-1:0] fetch_addr;
  logic [ADDR_W-1:0] base_q;
  logic [11:0]       fetch_line;
  logic [11:0]       req_line;
  logic              req_set;
  logic [1:0]        state_q;

  localparam logic [1:0] ST_IDLE = 2'd0;
  localparam logic [1:0] ST_ADDR = 2'd1;
  localparam logic [1:0] ST_DATA = 2'd2;

  vtg_core #(
    .H_ACTIVE(H_ACTIVE),
    .H_FP(H_FP),
    .H_SYNC(H_SYNC),
    .H_BP(H_BP),
    .V_ACTIVE(V_ACTIVE),
    .V_FP(V_FP),
    .V_SYNC(V_SYNC),
    .V_BP(V_BP)
  ) u_vtg (
    .clk(clk),
    .rst_n(rst_n),
    .o_hsync(v_hs),
    .o_vsync(v_vs),
    .o_de(v_de),
    .o_x(v_x),
    .o_y(v_y),
    .o_line_start(v_line_start)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      x_d    <= '0;
      y_d    <= '0;
      de_d   <= 1'b0;
      hs_d   <= 1'b0;
      vs_d   <= 1'b0;
      x_par_d <= 1'b0;
      y_par_d <= 1'b0;
      de_dd  <= 1'b0;
      hs_dd  <= 1'b0;
      vs_dd  <= 1'b0;
    end else begin
      x_d   <= v_x;
      y_d   <= v_y;
      de_d  <= v_de;
      hs_d  <= v_hs;
      vs_d  <= v_vs;
      x_par_d <= x_d[0];
      y_par_d <= y_d[0];
      de_dd <= de_d;
      hs_dd <= hs_d;
      vs_dd <= vs_d;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q   <= ST_IDLE;
      fetch_addr <= '0;
      base_q     <= '0;
      fetch_line <= '0;
      fetch_left <= '0;
      burst_left <= '0;
      wr_ptr     <= '0;
      req_line   <= '0;
      req_set    <= 1'b0;
      held_line[0] <= '0;
      held_ok[0]   <= 1'b0;
      held_line[1] <= '0;
      held_ok[1]   <= 1'b0;
    end else begin
      if (!i_enable) begin
        req_set <= 1'b0;
        base_q  <= i_fb_base;
        if (state_q == ST_IDLE) begin
          held_ok[0] <= 1'b0;
          held_ok[1] <= 1'b0;
        end
      end else if (v_line_start && v_de) begin
        // Prefetch one line ahead, wrapping back to line 0 at end of frame.
        req_line <= (v_y + 12'd1 == 12'(V_ACTIVE)) ? 12'd0 : v_y + 12'd1;
        req_set  <= 1'b1;
      end

      case (state_q)
        ST_IDLE: begin
          if (req_set && i_enable) begin
            fetch_line <= req_line;
            // Line 0 takes the current scan base and latches it for the rest
            // of the frame, so a present mid-frame cannot tear the image.
            fetch_addr <= ((req_line == 12'd0) ? i_fb_base : base_q) +
                          ADDR_W'(req_line * i_fb_stride);
            if (req_line == 12'd0) begin
              base_q <= i_fb_base;
            end
            fetch_left <= LINE_CNT;
            burst_left <= BURST_CNT;
            wr_ptr     <= '0;
            req_set    <= 1'b0;
            state_q    <= ST_ADDR;
          end
        end
        ST_ADDR: begin
          if (m_arready) begin
            state_q <= ST_DATA;
          end
        end
        ST_DATA: begin
          if (m_rvalid) begin
            line_buf[fetch_line[0]][wr_ptr[IDX_W-1:0]] <= m_rdata;
            wr_ptr     <= wr_ptr + 1'b1;
            fetch_left <= fetch_left - 1'b1;
            burst_left <= burst_left - 1'b1;
            if (fetch_left == WCNT_W'(1)) begin
              held_line[fetch_line[0]] <= fetch_line;
              held_ok[fetch_line[0]]   <= 1'b1;
              state_q   <= ST_IDLE;
            end else if (burst_left == WCNT_W'(1)) begin
              fetch_addr <= fetch_addr + ADDR_W'(BURST_CNT * 8);
              burst_left <= (fetch_left - 1'b1 < BURST_CNT) ? fetch_left - 1'b1 : BURST_CNT;
              state_q    <= ST_ADDR;
            end
          end
        end
        default: begin
          state_q <= ST_IDLE;
        end
      endcase
    end
  end

  assign m_araddr  = fetch_addr;
  assign m_arvalid = (state_q == ST_ADDR);
  assign m_arlen   = 8'(burst_left - 1'b1);
  assign m_arsize  = 3'd3;
  assign m_arburst = 2'b01;
  assign m_rready  = (state_q == ST_DATA);

  logic [47:0] rd_word;
  logic [IDX_W-1:0] rd_idx;
  logic        hit_d;
  logic        hit_dd;
  logic [23:0] pix;

  assign rd_idx = IDX_W'(x_d >> 1);
  assign pix    = x_par_d ? rd_word[47:24] : rd_word[23:0];
  assign hit_d  = held_ok[y_d[0]] && (held_line[y_d[0]] == y_d);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_word <= '0;
      hit_dd  <= 1'b0;
      o_underrun <= 1'b0;
    end else begin
      if (de_d) begin
        rd_word <= {line_buf[y_d[0]][rd_idx][55:32], line_buf[y_d[0]][rd_idx][23:0]};
      end
      hit_dd <= hit_d;
      if (!i_enable || (v_line_start && v_y == 12'd0)) begin
        o_underrun <= 1'b0;
      end else if (de_dd && !hit_dd && held_ok[y_par_d]) begin
        o_underrun <= 1'b1;
      end
    end
  end

  assign o_de    = de_dd;
  assign o_hsync = hs_dd;
  assign o_vsync = vs_dd;
  assign o_rgb   = (de_dd && hit_dd && i_enable) ? {pix[7:0], pix[15:8], pix[23:16]} : 24'h000000;

endmodule

`default_nettype wire
