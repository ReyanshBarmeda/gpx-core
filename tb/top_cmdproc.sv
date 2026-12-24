`timescale 1ns/1ps

// Cocotb test harness for gpu_cmdproc. Exposes the command ring
// memory, state RAM readback, texture lookup stub, and draw/clear
// handshake signals.

`default_nettype none

module top_cmdproc (
  input  logic         clk,
  input  logic         rst_n,
  input  logic         init_we,
  input  logic [15:0]  init_addr,
  input  logic [63:0]  init_data,
  input  logic [15:0]  obs_addr,
  output logic [63:0]  obs_data,
  output logic         obs_rlast,
  input  logic [31:0]  cmd_base,
  input  logic [31:0]  cmd_size,
  input  logic [31:0]  cmd_wptr,
  input  logic         cmd_reset,
  output logic [31:0]  cmd_rptr,
  output logic         busy,
  output logic         fault,
  output logic [31:0]  fault_info,
  output logic [31:0]  fence_seq,
  output logic [31:0]  draws_issued,
  output logic         draw_valid,
  input  logic         draw_ready,
  input  logic         draw_done,
  output logic [31:0]  draw_first,
  output logic [31:0]  draw_count,
  output logic [31:0]  draw_prim,
  output logic [31:0]  draw_tag,
  output logic [4:0]   draw_mask,
  output logic [159:0] draw_vaddr,
  output logic [159:0] draw_info,
  output logic         clear,
  output logic         present,
  input  logic [5:0]   st_field,
  input  logic [1:0]   st_index,
  output logic [31:0]  st_value,
  input  logic [6:0]   mat_addr,
  output logic [31:0]  mat_value,
  input  logic [31:0]  tex_handle,
  output logic         tex_hit,
  output logic [31:0]  tex_wh,
  output logic [31:0]  tex_fmt,
  output logic [31:0]  tex_sampler,
  input  logic [3:0]   aux_sel,
  output logic [31:0]  aux_value
);

  logic [31:0] m_araddr;
  logic        m_arvalid;
  logic        m_arready;
  logic [7:0]  m_arlen;
  logic [2:0]  m_arsize;
  logic [1:0]  m_arburst;
  logic [63:0] m_rdata;
  logic        m_rvalid;
  logic        m_rready;

  logic [31:0] m_awaddr;
  logic        m_awvalid;
  logic        m_awready;
  logic [7:0]  m_awlen;
  logic [2:0]  m_awsize;
  logic [1:0]  m_awburst;
  logic [63:0] m_wdata;
  logic [7:0]  m_wstrb;
  logic        m_wvalid;
  logic        m_wready;
  logic        m_wlast;
  logic        m_bvalid;
  logic        m_bready;
  logic        m_rlast;

  logic [223:0] clear_words;
  logic         clear_scr_en;
  logic [127:0] clear_scr;
  logic         clear_ready;
  logic         clear_done;
  logic         clear_done_q;

  assign clear_ready = 1'b1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      clear_done_q <= 1'b0;
    end else begin
      clear_done_q <= clear;
    end
  end

  assign clear_done = clear_done_q;

  gpu_cmdproc #(
    .VRAM_BASE(32'h0000_0000),
    .VRAM_SIZE(32'h0001_0000),
    .TEX_SLOTS(64),
    .VBO_FIFO_DEPTH(16)
  ) u_cmd (
    .clk(clk),
    .rst_n(rst_n),
    .i_cmd_base(cmd_base),
    .i_cmd_size(cmd_size),
    .i_cmd_wptr(cmd_wptr),
    .i_reset(cmd_reset),
    .o_cmd_rptr(cmd_rptr),
    .o_busy(busy),
    .o_fault(fault),
    .o_fault_info(fault_info),
    .o_fence_seq(fence_seq),
    .o_draws_issued(draws_issued),
    .o_draw_valid(draw_valid),
    .i_draw_ready(draw_ready),
    .i_draw_done(draw_done),
    .o_draw_first(draw_first),
    .o_draw_vertex_count(draw_count),
    .o_draw_prim(draw_prim),
    .o_draw_tag(draw_tag),
    .o_draw_mask(draw_mask),
    .o_draw_vaddr(draw_vaddr),
    .o_draw_info(draw_info),
    .o_clear(clear),
    .o_clear_words(clear_words),
    .o_clear_scr_en(clear_scr_en),
    .o_clear_scr(clear_scr),
    .i_clear_ready(clear_ready),
    .i_clear_done(clear_done),
    .o_present(present),
    .i_st_field(st_field),
    .i_st_index(st_index),
    .o_st_value(st_value),
    .i_mat_addr(mat_addr),
    .o_mat_value(mat_value),
    .i_tex_handle(tex_handle),
    .o_tex_hit(tex_hit),
    .o_tex_wh(tex_wh),
    .o_tex_fmt(tex_fmt),
    .o_tex_sampler(tex_sampler),
    .i_aux_sel(aux_sel),
    .o_aux_value(aux_value),
    .m_araddr(m_araddr),
    .m_arvalid(m_arvalid),
    .m_arready(m_arready),
    .m_arlen(m_arlen),
    .m_arsize(m_arsize),
    .m_arburst(m_arburst),
    .m_rdata(m_rdata),
    .m_rvalid(m_rvalid),
    .m_rready(m_rready),
    .m_awaddr(m_awaddr),
    .m_awvalid(m_awvalid),
    .m_awready(m_awready),
    .m_awlen(m_awlen),
    .m_awsize(m_awsize),
    .m_awburst(m_awburst),
    .m_wdata(m_wdata),
    .m_wstrb(m_wstrb),
    .m_wvalid(m_wvalid),
    .m_wready(m_wready),
    .m_wlast(m_wlast),
    .m_bvalid(m_bvalid),
    .m_bready(m_bready)
  );

  axi4_ram #(
    .ADDR_W(16),
    .DATA_W(64)
  ) u_ram (
    .clk(clk),
    .rst_n(rst_n),
    .araddr(m_araddr[15:0]),
    .arvalid(m_arvalid),
    .arready(m_arready),
    .arlen(m_arlen),
    .arsize(m_arsize),
    .arburst(m_arburst),
    .rdata(m_rdata),
    .rvalid(m_rvalid),
    .rready(m_rready),
    .rlast(m_rlast),
    .awaddr(m_awaddr[15:0]),
    .awvalid(m_awvalid),
    .awready(m_awready),
    .awlen(m_awlen),
    .awsize(m_awsize),
    .awburst(m_awburst),
    .wdata(m_wdata),
    .wstrb(m_wstrb),
    .wvalid(m_wvalid),
    .wready(m_wready),
    .wlast(m_wlast),
    .bvalid(m_bvalid),
    .bready(m_bready),
    .init_we(init_we),
    .init_addr(init_addr),
    .init_data(init_data),
    .obs_addr(obs_addr),
    .obs_data(obs_data)
  );

  assign obs_rlast = m_rlast;

endmodule

`default_nettype wire
