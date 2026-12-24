`timescale 1ns/1ps

// Cocotb test harness for gpu_raster with a small state/matrix RAM
// and programmable texture metadata port.

`default_nettype none

module top_raster (
  input  logic         clk,
  input  logic         rst_n,
  input  logic         init_we,
  input  logic [16:0]  init_addr,
  input  logic [63:0]  init_data,
  input  logic [16:0]  obs_addr,
  output logic [63:0]  obs_data,
  input  logic         cfg_we,
  input  logic         cfg_sel,
  input  logic [7:0]   cfg_addr,
  input  logic [31:0]  cfg_data,
  input  logic         job_valid,
  output logic         job_ready,
  input  logic [31:0]  job_first,
  input  logic [31:0]  job_count,
  input  logic [31:0]  job_prim,
  input  logic [4:0]   job_mask,
  input  logic [31:0]  job_vaddr0,
  input  logic [31:0]  job_vaddr1,
  input  logic [31:0]  job_vaddr2,
  input  logic [31:0]  job_vaddr3,
  input  logic [31:0]  job_vaddr4,
  input  logic [31:0]  job_info0,
  input  logic [31:0]  job_info1,
  input  logic [31:0]  job_info2,
  input  logic [31:0]  job_info3,
  input  logic [31:0]  job_info4,
  input  logic [31:0]  tex_wh,
  input  logic [31:0]  tex_fmt,
  input  logic [31:0]  tex_sampler,
  input  logic [31:0]  tex1_wh,
  input  logic [31:0]  tex1_fmt,
  input  logic [31:0]  tex1_sampler,
  input  logic [31:0]  tex1_handle,
  output logic         job_done
);

  logic [31:0]  m_araddr;
  logic         m_arvalid;
  logic         m_arready;
  logic [7:0]   m_arlen;
  logic [2:0]   m_arsize;
  logic [1:0]   m_arburst;
  logic [63:0]  m_rdata;
  logic         m_rvalid;
  logic         m_rready;
  logic [31:0]  m_awaddr;
  logic         m_awvalid;
  logic         m_awready;
  logic [7:0]   m_awlen;
  logic [2:0]   m_awsize;
  logic [1:0]   m_awburst;
  logic [63:0]  m_wdata;
  logic [7:0]   m_wstrb;
  logic         m_wvalid;
  logic         m_wready;
  logic         m_wlast;
  logic         m_bvalid;
  logic         m_bready;

  logic [5:0]   st_field;
  logic [1:0]   st_index;
  logic [31:0]  st_value;
  logic [5:0]   mat_addr;
  logic [31:0]  mat_value;
  logic [31:0]  tex_handle;
  logic         tex_hit;
  logic [31:0]  tex_sel_wh;
  logic [31:0]  tex_sel_fmt;
  logic [31:0]  tex_sel_sampler;

  logic [31:0]  mat_mem [0:47];
  logic [31:0]  st_mem [0:255];

  always_ff @(posedge clk) begin
    if (cfg_we) begin
      if (cfg_sel) begin
        st_mem[cfg_addr] <= cfg_data;
      end else begin
        mat_mem[cfg_addr[5:0]] <= cfg_data;
      end
    end
  end

  always_comb begin
    mat_value = mat_mem[mat_addr[5:0]];
    st_value = st_mem[{st_field, st_index}];
    tex_hit = (tex_handle != 32'h0);
    if (tex1_handle != 32'h0 && tex_handle == tex1_handle) begin
      tex_sel_wh = tex1_wh;
      tex_sel_fmt = tex1_fmt;
      tex_sel_sampler = tex1_sampler;
    end else begin
      tex_sel_wh = tex_wh;
      tex_sel_fmt = tex_fmt;
      tex_sel_sampler = tex_sampler;
    end
  end

  gpu_raster #(
    .FRAME_W(64),
    .FRAME_H(48)
  ) u_dut (
    .clk(clk),
    .rst_n(rst_n),
    .i_fb_base(32'h0000_0000),
    .i_fb_stride(32'h0000_0100),
    .i_z_base(32'h0000_4000),
    .o_tex_handle(tex_handle),
    .i_tex_hit(tex_hit),
    .i_tex_wh(tex_sel_wh),
    .i_tex_fmt(tex_sel_fmt),
    .i_tex_sampler(tex_sel_sampler),
    .i_draw_valid(job_valid),
    .o_draw_ready(job_ready),
    .i_draw_first(job_first),
    .i_draw_count(job_count),
    .i_draw_prim(job_prim),
    .i_draw_mask(job_mask),
    .i_draw_vaddr({job_vaddr4, job_vaddr3, job_vaddr2, job_vaddr1, job_vaddr0}),
    .i_draw_info({job_info4, job_info3, job_info2, job_info1, job_info0}),
    .o_draw_done(job_done),
    .o_st_field(st_field),
    .o_st_index(st_index),
    .i_st_value(st_value),
    .o_mat_addr(mat_addr),
    .i_mat_value(mat_value),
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
    .ADDR_W(17),
    .DATA_W(64)
  ) u_ram (
    .clk(clk),
    .rst_n(rst_n),
    .araddr(m_araddr[16:0]),
    .arvalid(m_arvalid),
    .arready(m_arready),
    .arlen(m_arlen),
    .arsize(m_arsize),
    .arburst(m_arburst),
    .rdata(m_rdata),
    .rvalid(m_rvalid),
    .rready(m_rready),
    .rlast(),
    .awaddr(m_awaddr[16:0]),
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

endmodule

`default_nettype wire
