`timescale 1ns/1ps

// Cocotb test harness for gpu_clear with a behavioral AXI RAM.

`default_nettype none

module top_clear (
  input  logic         clk,
  input  logic         rst_n,
  input  logic         init_we,
  input  logic [15:0]  init_addr,
  input  logic [63:0]  init_data,
  input  logic [15:0]  obs_addr,
  output logic [63:0]  obs_data,
  input  logic [31:0]  fb_base,
  input  logic [31:0]  fb_stride,
  input  logic [31:0]  z_base,
  input  logic         clear_valid,
  output logic         clear_ready,
  input  logic [223:0] clear_words,
  input  logic         scr_en,
  input  logic [127:0] scr,
  output logic         clear_done
);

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

  gpu_clear #(
    .FRAME_W(64),
    .FRAME_H(48)
  ) u_dut (
    .clk(clk),
    .rst_n(rst_n),
    .i_fb_base(fb_base),
    .i_fb_stride(fb_stride),
    .i_z_base(z_base),
    .i_valid(clear_valid),
    .o_ready(clear_ready),
    .i_words(clear_words),
    .i_scr_en(scr_en),
    .i_scr(scr),
    .o_done(clear_done),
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
    .araddr(16'h0),
    .arvalid(1'b0),
    .arready(),
    .arlen(8'h0),
    .arsize(3'b0),
    .arburst(2'b0),
    .rdata(),
    .rvalid(),
    .rready(1'b0),
    .rlast(),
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

endmodule

`default_nettype wire
