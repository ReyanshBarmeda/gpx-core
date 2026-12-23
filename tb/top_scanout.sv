`timescale 1ns/1ps

// Cocotb test harness for scanout and VTG with a behavioral AXI RAM.

`default_nettype none

module top_scanout (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_enable,
  input  logic [31:0] i_fb_base,
  input  logic [31:0] i_fb_stride,
  output logic        o_de,
  output logic        o_hsync,
  output logic        o_vsync,
  output logic [23:0] o_rgb,
  output logic        o_underrun,
  input  logic        init_we,
  input  logic [12:0] init_addr,
  input  logic [63:0] init_data,
  input  logic [12:0] obs_addr,
  output logic [63:0] obs_data
);

  logic [31:0] araddr;
  logic        arvalid;
  logic        arready;
  logic [7:0]  arlen;
  logic [2:0]  arsize;
  logic [1:0]  arburst;
  logic [63:0] rdata;
  logic        rvalid;
  logic        rready;
  logic        rlast;

  scanout #(
    .H_ACTIVE(64),
    .H_FP(8),
    .H_SYNC(4),
    .H_BP(8),
    .V_ACTIVE(8),
    .V_FP(2),
    .V_SYNC(2),
    .V_BP(2),
    .BURST(64),
    .ADDR_W(32)
  ) u_scan (
    .clk(clk),
    .rst_n(rst_n),
    .i_enable(i_enable),
    .i_fb_base(i_fb_base),
    .i_fb_stride(i_fb_stride),
    .m_araddr(araddr),
    .m_arvalid(arvalid),
    .m_arready(arready),
    .m_arlen(arlen),
    .m_arsize(arsize),
    .m_arburst(arburst),
    .m_rdata(rdata),
    .m_rvalid(rvalid),
    .m_rready(rready),
    .o_de(o_de),
    .o_hsync(o_hsync),
    .o_vsync(o_vsync),
    .o_rgb(o_rgb),
    .o_underrun(o_underrun)
  );

  axi4_ram #(
    .ADDR_W(13),
    .DATA_W(64)
  ) u_ram (
    .clk(clk),
    .rst_n(rst_n),
    .araddr(araddr[12:0]),
    .arvalid(arvalid),
    .arready(arready),
    .arlen(arlen),
    .arsize(arsize),
    .arburst(arburst),
    .rdata(rdata),
    .rvalid(rvalid),
    .rready(rready),
    .rlast(rlast),
    .awaddr(13'h0),
    .awvalid(1'b0),
    .awready(),
    .awlen(8'h0),
    .awsize(3'h3),
    .awburst(2'b01),
    .wdata(64'h0),
    .wstrb(8'h0),
    .wvalid(1'b0),
    .wready(),
    .wlast(1'b0),
    .bvalid(),
    .bready(1'b0),
    .init_we(init_we),
    .init_addr(init_addr),
    .init_data(init_data),
    .obs_addr(obs_addr),
    .obs_data(obs_data)
  );

endmodule

`default_nettype wire
