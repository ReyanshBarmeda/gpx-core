`timescale 1ns/1ps

// Replay wrapper around top_gpu with the video timing scaled to the
// synthetic scene resolution. Tests preload the packet stream and read
// the framebuffer through the RAM init/observe ports.

`default_nettype none

module top_replay #(
  parameter int unsigned SCENE_W = 320,
  parameter int unsigned SCENE_H = 200
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [11:0] s_awaddr,
  input  logic        s_awvalid,
  output logic        s_awready,
  input  logic [31:0] s_wdata,
  input  logic [3:0]  s_wstrb,
  input  logic        s_wvalid,
  output logic        s_wready,
  output logic [1:0]  s_bresp,
  output logic        s_bvalid,
  input  logic        s_bready,
  input  logic [11:0] s_araddr,
  input  logic        s_arvalid,
  output logic        s_arready,
  output logic [31:0] s_rdata,
  output logic [1:0]  s_rresp,
  output logic        s_rvalid,
  input  logic        s_rready,
  input  logic        init_we,
  input  logic [31:0] init_addr,
  input  logic [63:0] init_data,
  input  logic [31:0] obs_addr,
  output logic [63:0] obs_data,
  output logic        o_de,
  output logic        o_hsync,
  output logic        o_vsync,
  output logic [23:0] o_rgb,
  output logic        o_irq
);

  top_gpu #(
    .H_ACTIVE(SCENE_W),
    .H_FP(SCENE_W / 20),
    .H_SYNC(SCENE_W / 10),
    .H_BP((SCENE_W * 3) / 20),
    .V_ACTIVE(SCENE_H),
    .V_FP(SCENE_H / 20),
    .V_SYNC(2),
    .V_BP((SCENE_H * 33) / 200),
    .VRAM_BASE(32'h0100_0000),
    .VRAM_SIZE(32'h0020_0000),
    .RAM_ADDR_W(21),
    .RAM_BASE(32'h0100_0000)
  ) u_gpu (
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
    .init_we(init_we),
    .init_addr(init_addr),
    .init_data(init_data),
    .obs_addr(obs_addr),
    .obs_data(obs_data),
    .o_de(o_de),
    .o_hsync(o_hsync),
    .o_vsync(o_vsync),
    .o_rgb(o_rgb),
    .o_irq(o_irq)
  );

endmodule

`default_nettype wire
