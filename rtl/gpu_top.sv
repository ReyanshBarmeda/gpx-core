`timescale 1ns/1ps

// Top-level GPU integration: CSR block, DMA, command processor,
// rasterizer, clear engine, scanout/VTG, and three AXI4 masters
// (DMA, scan, engine). Internal read/write muxes share the engine
// master between cmdproc, raster, and clear; z_base is derived from
// fb_base + fb_stride*V_ACTIVE whenever both are nonzero.

`default_nettype none

module gpu_top
  import gpu_pkg::*;
#(
  parameter int unsigned H_ACTIVE = 1280,
  parameter int unsigned H_FP     = 110,
  parameter int unsigned H_SYNC   = 40,
  parameter int unsigned H_BP     = 220,
  parameter int unsigned V_ACTIVE = 720,
  parameter int unsigned V_FP     = 5,
  parameter int unsigned V_SYNC   = 5,
  parameter int unsigned V_BP     = 20,
  parameter int unsigned VRAM_BASE = GPU_VRAM_BASE,
  parameter int unsigned VRAM_SIZE = GPU_VRAM_SIZE
) (
  input  logic         clk,
  input  logic         rst_n,
  input  logic [11:0]  s_awaddr,
  input  logic         s_awvalid,
  output logic         s_awready,
  input  logic [31:0]  s_wdata,
  input  logic [3:0]   s_wstrb,
  input  logic         s_wvalid,
  output logic         s_wready,
  output logic [1:0]   s_bresp,
  output logic         s_bvalid,
  input  logic         s_bready,
  input  logic [11:0]  s_araddr,
  input  logic         s_arvalid,
  output logic         s_arready,
  output logic [31:0]  s_rdata,
  output logic [1:0]   s_rresp,
  output logic         s_rvalid,
  input  logic         s_rready,
  output logic [31:0]  m_dma_araddr,
  output logic         m_dma_arvalid,
  input  logic         m_dma_arready,
  output logic [7:0]   m_dma_arlen,
  output logic [2:0]   m_dma_arsize,
  output logic [1:0]   m_dma_arburst,
  input  logic [63:0]  m_dma_rdata,
  input  logic         m_dma_rvalid,
  output logic         m_dma_rready,
  output logic [31:0]  m_dma_awaddr,
  output logic         m_dma_awvalid,
  input  logic         m_dma_awready,
  output logic [7:0]   m_dma_awlen,
  output logic [2:0]   m_dma_awsize,
  output logic [1:0]   m_dma_awburst,
  output logic [63:0]  m_dma_wdata,
  output logic [7:0]   m_dma_wstrb,
  output logic         m_dma_wvalid,
  input  logic         m_dma_wready,
  output logic         m_dma_wlast,
  input  logic         m_dma_bvalid,
  output logic         m_dma_bready,
  output logic [31:0]  m_scan_araddr,
  output logic         m_scan_arvalid,
  input  logic         m_scan_arready,
  output logic [7:0]   m_scan_arlen,
  output logic [2:0]   m_scan_arsize,
  output logic [1:0]   m_scan_arburst,
  input  logic [63:0]  m_scan_rdata,
  input  logic         m_scan_rvalid,
  output logic         m_scan_rready,
  output logic [31:0]  m_eng_araddr,
  output logic         m_eng_arvalid,
  input  logic         m_eng_arready,
  output logic [7:0]   m_eng_arlen,
  output logic [2:0]   m_eng_arsize,
  output logic [1:0]   m_eng_arburst,
  input  logic [63:0]  m_eng_rdata,
  input  logic         m_eng_rvalid,
  output logic         m_eng_rready,
  input  logic         m_eng_rlast,
  output logic [31:0]  m_eng_awaddr,
  output logic         m_eng_awvalid,
  input  logic         m_eng_awready,
  output logic [7:0]   m_eng_awlen,
  output logic [2:0]   m_eng_awsize,
  output logic [1:0]   m_eng_awburst,
  output logic [63:0]  m_eng_wdata,
  output logic [7:0]   m_eng_wstrb,
  output logic         m_eng_wvalid,
  input  logic         m_eng_wready,
  output logic         m_eng_wlast,
  input  logic         m_eng_bvalid,
  output logic         m_eng_bready,
  output logic         o_de,
  output logic         o_hsync,
  output logic         o_vsync,
  output logic [23:0]  o_rgb,
  output logic         o_irq
);

  logic        dma_start;
  logic [31:0] dma_src;
  logic [31:0] dma_dst;
  logic [31:0] dma_len;
  logic        dma_busy;
  logic        dma_done;
  logic [31:0] fb_base;
  logic [31:0] fb_stride;
  logic [31:0] scan_base;
  logic [31:0] z_base;
  logic        disp_en;
  logic        disp_underrun;
  logic [31:0] cmd_base;
  logic [31:0] cmd_size;
  logic [31:0] cmd_wptr;
  logic        soft_reset;
  logic [31:0] cmd_rptr;
  logic        cmd_busy;
  logic        cmd_fault;
  logic [31:0] cmd_fault_info;
  logic [31:0] cmd_fence_seq;
  logic [31:0] cmd_draws;
  logic        cmd_draw_valid;
  logic        cmd_draw_ready;
  logic        cmd_draw_done;
  logic [31:0] cmd_draw_first;
  logic [31:0] cmd_draw_count;
  logic [31:0] cmd_draw_prim;
  logic [31:0] cmd_draw_tag;
  logic [4:0]  cmd_draw_mask;
  logic [159:0] cmd_draw_vaddr;
  logic [159:0] cmd_draw_info;
  logic        cmd_clear;
  logic [223:0] cmd_clear_words;
  logic        cmd_clear_scr_en;
  logic [127:0] cmd_clear_scr;
  logic        cmd_clear_ready;
  logic        cmd_clear_done;
  logic        cmd_present;
  logic [5:0]  cmd_st_field;
  logic [1:0]  cmd_st_index;
  logic [31:0] cmd_st_value;
  logic [5:0]  cmd_mat_addr;
  logic [31:0] cmd_mat_value;
  logic [31:0] cmd_tex_handle;
  logic        cmd_tex_hit;
  logic [31:0] cmd_tex_wh;
  logic [31:0] cmd_tex_fmt;
  logic [31:0] cmd_tex_sampler;
  logic [3:0]  cmd_aux_sel;
  logic [31:0] cmd_aux_value;

  logic [31:0] cmd_araddr;
  logic        cmd_arvalid;
  logic        cmd_arready;
  logic [7:0]  cmd_arlen;
  logic [2:0]  cmd_arsize;
  logic [1:0]  cmd_arburst;
  logic [63:0] cmd_rdata;
  logic        cmd_rvalid;
  logic        cmd_rready;
  logic [31:0] cmd_awaddr;
  logic        cmd_awvalid;
  logic        cmd_awready;
  logic [7:0]  cmd_awlen;
  logic [2:0]  cmd_awsize;
  logic [1:0]  cmd_awburst;
  logic [63:0] cmd_wdata;
  logic [7:0]  cmd_wstrb;
  logic        cmd_wvalid;
  logic        cmd_wready;
  logic        cmd_wlast;
  logic        cmd_bvalid;
  logic        cmd_bready;

  logic [31:0] clr_awaddr;
  logic        clr_awvalid;
  logic        clr_awready;
  logic [7:0]  clr_awlen;
  logic [2:0]  clr_awsize;
  logic [1:0]  clr_awburst;
  logic [63:0] clr_wdata;
  logic [7:0]  clr_wstrb;
  logic        clr_wvalid;
  logic        clr_wready;
  logic        clr_wlast;
  logic        clr_bvalid;
  logic        clr_bready;

  logic [31:0] cc_awaddr;
  logic        cc_awvalid;
  logic        cc_awready;
  logic [7:0]  cc_awlen;
  logic [2:0]  cc_awsize;
  logic [1:0]  cc_awburst;
  logic [63:0] cc_wdata;
  logic [7:0]  cc_wstrb;
  logic        cc_wvalid;
  logic        cc_wready;
  logic        cc_wlast;
  logic        cc_bvalid;
  logic        cc_bready;

  logic [31:0] ras_araddr;
  logic        ras_arvalid;
  logic        ras_arready;
  logic [7:0]  ras_arlen;
  logic [2:0]  ras_arsize;
  logic [1:0]  ras_arburst;
  logic [63:0] ras_rdata;
  logic        ras_rvalid;
  logic        ras_rready;
  logic [31:0] ras_awaddr;
  logic        ras_awvalid;
  logic        ras_awready;
  logic [7:0]  ras_awlen;
  logic [2:0]  ras_awsize;
  logic [1:0]  ras_awburst;
  logic [63:0] ras_wdata;
  logic [7:0]  ras_wstrb;
  logic        ras_wvalid;
  logic        ras_wready;
  logic        ras_wlast;
  logic        ras_bvalid;
  logic        ras_bready;

  gpu_csr u_csr (
    .clk(clk),
    .rst_n(rst_n),
    .s_awaddr(s_awaddr),
    .s_awvalid(s_awvalid),
    .s_awready(s_awready),
    .s_wdata(s_wdata),
    .s_wstrb(s_wstrb),
    .s_wvalid(s_wvalid),
    .s_wready(s_wready),
    .s_bresp(s_bresp),
    .s_bvalid(s_bvalid),
    .s_bready(s_bready),
    .s_araddr(s_araddr),
    .s_arvalid(s_arvalid),
    .s_arready(s_arready),
    .s_rdata(s_rdata),
    .s_rresp(s_rresp),
    .s_rvalid(s_rvalid),
    .s_rready(s_rready),
    .o_dma_start(dma_start),
    .o_dma_src(dma_src),
    .o_dma_dst(dma_dst),
    .o_dma_len(dma_len),
    .i_dma_busy(dma_busy),
    .i_dma_done(dma_done),
    .o_fb_base(fb_base),
    .o_fb_stride(fb_stride),
    .o_cmd_base(cmd_base),
    .o_cmd_size(cmd_size),
    .o_cmd_wptr(cmd_wptr),
    .o_soft_reset(soft_reset),
    .o_disp_en(disp_en),
    .i_disp_underrun(disp_underrun),
    .i_cmd_rptr(cmd_rptr),
    .i_fence_seq(cmd_fence_seq),
    .i_eng_busy(cmd_busy),
    .i_eng_fault(cmd_fault),
    .i_fault_info(cmd_fault_info),
    .i_eng_draws(cmd_draws),
    .i_eng_tag(cmd_draw_tag),
    .i_clear(cmd_clear),
    .i_present(cmd_present),
    .i_present_buf(cmd_aux_value),
    .o_scan_base(scan_base),
    .o_irq(o_irq)
  );

  // Depth/stencil plane sits directly after the color plane. The host only
  // programs FB_BASE and stride, so this address is derived here.
  assign z_base = (fb_base != 32'h0 && fb_stride != 32'h0) ?
                  fb_base + (fb_stride * V_ACTIVE) : 32'h0;

  dma_copy #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_dma (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(dma_start),
    .i_src(dma_src),
    .i_dst(dma_dst),
    .i_len(dma_len),
    .o_busy(dma_busy),
    .o_done(dma_done),
    .m_araddr(m_dma_araddr),
    .m_arvalid(m_dma_arvalid),
    .m_arready(m_dma_arready),
    .m_arlen(m_dma_arlen),
    .m_arsize(m_dma_arsize),
    .m_arburst(m_dma_arburst),
    .m_rdata(m_dma_rdata),
    .m_rvalid(m_dma_rvalid),
    .m_rready(m_dma_rready),
    .m_awaddr(m_dma_awaddr),
    .m_awvalid(m_dma_awvalid),
    .m_awready(m_dma_awready),
    .m_awlen(m_dma_awlen),
    .m_awsize(m_dma_awsize),
    .m_awburst(m_dma_awburst),
    .m_wdata(m_dma_wdata),
    .m_wstrb(m_dma_wstrb),
    .m_wvalid(m_dma_wvalid),
    .m_wready(m_dma_wready),
    .m_wlast(m_dma_wlast),
    .m_bvalid(m_dma_bvalid),
    .m_bready(m_dma_bready)
  );

  scanout #(
    .H_ACTIVE(H_ACTIVE),
    .H_FP(H_FP),
    .H_SYNC(H_SYNC),
    .H_BP(H_BP),
    .V_ACTIVE(V_ACTIVE),
    .V_FP(V_FP),
    .V_SYNC(V_SYNC),
    .V_BP(V_BP),
    .BURST(64),
    .ADDR_W(32)
  ) u_scan (
    .clk(clk),
    .rst_n(rst_n),
    .i_enable(disp_en),
    .i_fb_base(scan_base),
    .i_fb_stride(fb_stride),
    .m_araddr(m_scan_araddr),
    .m_arvalid(m_scan_arvalid),
    .m_arready(m_scan_arready),
    .m_arlen(m_scan_arlen),
    .m_arsize(m_scan_arsize),
    .m_arburst(m_scan_arburst),
    .m_rdata(m_scan_rdata),
    .m_rvalid(m_scan_rvalid),
    .m_rready(m_scan_rready),
    .o_de(o_de),
    .o_hsync(o_hsync),
    .o_vsync(o_vsync),
    .o_rgb(o_rgb),
    .o_underrun(disp_underrun)
  );

  gpu_cmdproc #(
    .VRAM_BASE(VRAM_BASE),
    .VRAM_SIZE(VRAM_SIZE)
  ) u_cmd (
    .clk(clk),
    .rst_n(rst_n),
    .i_cmd_base(cmd_base),
    .i_cmd_size(cmd_size),
    .i_cmd_wptr(cmd_wptr),
    .i_reset(soft_reset),
    .o_cmd_rptr(cmd_rptr),
    .o_busy(cmd_busy),
    .o_fault(cmd_fault),
    .o_fault_info(cmd_fault_info),
    .o_fence_seq(cmd_fence_seq),
    .o_draws_issued(cmd_draws),
    .o_draw_valid(cmd_draw_valid),
    .i_draw_ready(cmd_draw_ready),
    .i_draw_done(cmd_draw_done),
    .o_draw_first(cmd_draw_first),
    .o_draw_vertex_count(cmd_draw_count),
    .o_draw_prim(cmd_draw_prim),
    .o_draw_tag(cmd_draw_tag),
    .o_draw_mask(cmd_draw_mask),
    .o_draw_vaddr(cmd_draw_vaddr),
    .o_draw_info(cmd_draw_info),
    .o_clear(cmd_clear),
    .o_clear_words(cmd_clear_words),
    .o_clear_scr_en(cmd_clear_scr_en),
    .o_clear_scr(cmd_clear_scr),
    .i_clear_ready(cmd_clear_ready),
    .i_clear_done(cmd_clear_done),
    .o_present(cmd_present),
    .i_st_field(cmd_st_field),
    .i_st_index(cmd_st_index),
    .o_st_value(cmd_st_value),
    .i_mat_addr(cmd_mat_addr),
    .o_mat_value(cmd_mat_value),
    .i_tex_handle(cmd_tex_handle),
    .o_tex_hit(cmd_tex_hit),
    .o_tex_wh(cmd_tex_wh),
    .o_tex_fmt(cmd_tex_fmt),
    .o_tex_sampler(cmd_tex_sampler),
    .i_aux_sel(cmd_aux_sel),
    .o_aux_value(cmd_aux_value),
    .m_araddr(cmd_araddr),
    .m_arvalid(cmd_arvalid),
    .m_arready(cmd_arready),
    .m_arlen(cmd_arlen),
    .m_arsize(cmd_arsize),
    .m_arburst(cmd_arburst),
    .m_rdata(cmd_rdata),
    .m_rvalid(cmd_rvalid),
    .m_rready(cmd_rready),
    .m_awaddr(cmd_awaddr),
    .m_awvalid(cmd_awvalid),
    .m_awready(cmd_awready),
    .m_awlen(cmd_awlen),
    .m_awsize(cmd_awsize),
    .m_awburst(cmd_awburst),
    .m_wdata(cmd_wdata),
    .m_wstrb(cmd_wstrb),
    .m_wvalid(cmd_wvalid),
    .m_wready(cmd_wready),
    .m_wlast(cmd_wlast),
    .m_bvalid(cmd_bvalid),
    .m_bready(cmd_bready)
  );

  assign cmd_aux_sel  = 4'd9;

  gpu_raster #(
    .FRAME_W(H_ACTIVE),
    .FRAME_H(V_ACTIVE)
  ) u_ras (
    .clk(clk),
    .rst_n(rst_n),
    .i_fb_base(fb_base),
    .i_fb_stride(fb_stride),
    .i_z_base(z_base),
    .o_tex_handle(cmd_tex_handle),
    .i_tex_hit(cmd_tex_hit),
    .i_tex_wh(cmd_tex_wh),
    .i_tex_fmt(cmd_tex_fmt),
    .i_tex_sampler(cmd_tex_sampler),
    .i_draw_valid(cmd_draw_valid),
    .o_draw_ready(cmd_draw_ready),
    .i_draw_first(cmd_draw_first),
    .i_draw_count(cmd_draw_count),
    .i_draw_prim(cmd_draw_prim),
    .i_draw_mask(cmd_draw_mask),
    .i_draw_vaddr(cmd_draw_vaddr),
    .i_draw_info(cmd_draw_info),
    .o_draw_done(cmd_draw_done),
    .o_st_field(cmd_st_field),
    .o_st_index(cmd_st_index),
    .i_st_value(cmd_st_value),
    .o_mat_addr(cmd_mat_addr),
    .i_mat_value(cmd_mat_value),
    .m_araddr(ras_araddr),
    .m_arvalid(ras_arvalid),
    .m_arready(ras_arready),
    .m_arlen(ras_arlen),
    .m_arsize(ras_arsize),
    .m_arburst(ras_arburst),
    .m_rdata(ras_rdata),
    .m_rvalid(ras_rvalid),
    .m_rready(ras_rready),
    .m_awaddr(ras_awaddr),
    .m_awvalid(ras_awvalid),
    .m_awready(ras_awready),
    .m_awlen(ras_awlen),
    .m_awsize(ras_awsize),
    .m_awburst(ras_awburst),
    .m_wdata(ras_wdata),
    .m_wstrb(ras_wstrb),
    .m_wvalid(ras_wvalid),
    .m_wready(ras_wready),
    .m_wlast(ras_wlast),
    .m_bvalid(ras_bvalid),
    .m_bready(ras_bready)
  );

  gpu_clear #(
    .FRAME_W(H_ACTIVE),
    .FRAME_H(V_ACTIVE)
  ) u_clr (
    .clk(clk),
    .rst_n(rst_n),
    .i_fb_base(fb_base),
    .i_fb_stride(fb_stride),
    .i_z_base(z_base),
    .i_valid(cmd_clear),
    .o_ready(cmd_clear_ready),
    .i_words(cmd_clear_words),
    .i_scr_en(cmd_clear_scr_en),
    .i_scr(cmd_clear_scr),
    .o_done(cmd_clear_done),
    .m_awaddr(clr_awaddr),
    .m_awvalid(clr_awvalid),
    .m_awready(clr_awready),
    .m_awlen(clr_awlen),
    .m_awsize(clr_awsize),
    .m_awburst(clr_awburst),
    .m_wdata(clr_wdata),
    .m_wstrb(clr_wstrb),
    .m_wvalid(clr_wvalid),
    .m_wready(clr_wready),
    .m_wlast(clr_wlast),
    .m_bvalid(clr_bvalid),
    .m_bready(clr_bready)
  );

  gpu_read_mux #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_rdmux (
    .clk(clk),
    .rst_n(rst_n),
    .a0_araddr(cmd_araddr),
    .a0_arvalid(cmd_arvalid),
    .a0_arready(cmd_arready),
    .a0_arlen(cmd_arlen),
    .a0_arsize(cmd_arsize),
    .a0_arburst(cmd_arburst),
    .a0_rdata(cmd_rdata),
    .a0_rvalid(cmd_rvalid),
    .a0_rready(cmd_rready),
    .a1_araddr(ras_araddr),
    .a1_arvalid(ras_arvalid),
    .a1_arready(ras_arready),
    .a1_arlen(ras_arlen),
    .a1_arsize(ras_arsize),
    .a1_arburst(ras_arburst),
    .a1_rdata(ras_rdata),
    .a1_rvalid(ras_rvalid),
    .a1_rready(ras_rready),
    .ar_araddr(m_eng_araddr),
    .ar_arvalid(m_eng_arvalid),
    .ar_arready(m_eng_arready),
    .ar_arlen(m_eng_arlen),
    .ar_arsize(m_eng_arsize),
    .ar_arburst(m_eng_arburst),
    .ar_rdata(m_eng_rdata),
    .ar_rvalid(m_eng_rvalid),
    .ar_rready(m_eng_rready),
    .ar_rlast(m_eng_rlast)
  );

  // Engine writes are a two-level mux: cmdproc and clear share the first
  // stage, and that winner meets the rasterizer at the second stage.
  gpu_write_mux #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_wrmux_cc (
    .clk(clk),
    .rst_n(rst_n),
    .a0_awaddr(cmd_awaddr),
    .a0_awvalid(cmd_awvalid),
    .a0_awready(cmd_awready),
    .a0_awlen(cmd_awlen),
    .a0_awsize(cmd_awsize),
    .a0_awburst(cmd_awburst),
    .a0_wdata(cmd_wdata),
    .a0_wstrb(cmd_wstrb),
    .a0_wvalid(cmd_wvalid),
    .a0_wready(cmd_wready),
    .a0_wlast(cmd_wlast),
    .a0_bvalid(cmd_bvalid),
    .a0_bready(cmd_bready),
    .a1_awaddr(clr_awaddr),
    .a1_awvalid(clr_awvalid),
    .a1_awready(clr_awready),
    .a1_awlen(clr_awlen),
    .a1_awsize(clr_awsize),
    .a1_awburst(clr_awburst),
    .a1_wdata(clr_wdata),
    .a1_wstrb(clr_wstrb),
    .a1_wvalid(clr_wvalid),
    .a1_wready(clr_wready),
    .a1_wlast(clr_wlast),
    .a1_bvalid(clr_bvalid),
    .a1_bready(clr_bready),
    .aw_awaddr(cc_awaddr),
    .aw_awvalid(cc_awvalid),
    .aw_awready(cc_awready),
    .aw_awlen(cc_awlen),
    .aw_awsize(cc_awsize),
    .aw_awburst(cc_awburst),
    .w_wdata(cc_wdata),
    .w_wstrb(cc_wstrb),
    .w_wvalid(cc_wvalid),
    .w_wready(cc_wready),
    .w_wlast(cc_wlast),
    .b_bvalid(cc_bvalid),
    .b_bready(cc_bready)
  );

  gpu_write_mux #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_wrmux (
    .clk(clk),
    .rst_n(rst_n),
    .a0_awaddr(cc_awaddr),
    .a0_awvalid(cc_awvalid),
    .a0_awready(cc_awready),
    .a0_awlen(cc_awlen),
    .a0_awsize(cc_awsize),
    .a0_awburst(cc_awburst),
    .a0_wdata(cc_wdata),
    .a0_wstrb(cc_wstrb),
    .a0_wvalid(cc_wvalid),
    .a0_wready(cc_wready),
    .a0_wlast(cc_wlast),
    .a0_bvalid(cc_bvalid),
    .a0_bready(cc_bready),
    .a1_awaddr(ras_awaddr),
    .a1_awvalid(ras_awvalid),
    .a1_awready(ras_awready),
    .a1_awlen(ras_awlen),
    .a1_awsize(ras_awsize),
    .a1_awburst(ras_awburst),
    .a1_wdata(ras_wdata),
    .a1_wstrb(ras_wstrb),
    .a1_wvalid(ras_wvalid),
    .a1_wready(ras_wready),
    .a1_wlast(ras_wlast),
    .a1_bvalid(ras_bvalid),
    .a1_bready(ras_bready),
    .aw_awaddr(m_eng_awaddr),
    .aw_awvalid(m_eng_awvalid),
    .aw_awready(m_eng_awready),
    .aw_awlen(m_eng_awlen),
    .aw_awsize(m_eng_awsize),
    .aw_awburst(m_eng_awburst),
    .w_wdata(m_eng_wdata),
    .w_wstrb(m_eng_wstrb),
    .w_wvalid(m_eng_wvalid),
    .w_wready(m_eng_wready),
    .w_wlast(m_eng_wlast),
    .b_bvalid(m_eng_bvalid),
    .b_bready(m_eng_bready)
  );

endmodule

`default_nettype wire
