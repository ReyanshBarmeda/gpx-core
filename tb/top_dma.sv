`timescale 1ns/1ps

// Cocotb test harness for dma_copy with a behavioral AXI RAM.

`default_nettype none

module top_dma (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_start,
  input  logic [31:0] i_src,
  input  logic [31:0] i_dst,
  input  logic [31:0] i_len,
  output logic        o_busy,
  output logic        o_done,
  input  logic        init_we,
  input  logic [11:0] init_addr,
  input  logic [63:0] init_data,
  input  logic [11:0] obs_addr,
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

  logic [31:0] awaddr;
  logic        awvalid;
  logic        awready;
  logic [7:0]  awlen;
  logic [2:0]  awsize;
  logic [1:0]  awburst;
  logic [63:0] wdata;
  logic [7:0]  wstrb;
  logic        wvalid;
  logic        wready;
  logic        wlast;
  logic        bvalid;
  logic        bready;

  dma_copy #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_dma (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(i_start),
    .i_src(i_src),
    .i_dst(i_dst),
    .i_len(i_len),
    .o_busy(o_busy),
    .o_done(o_done),
    .m_araddr(araddr),
    .m_arvalid(arvalid),
    .m_arready(arready),
    .m_arlen(arlen),
    .m_arsize(arsize),
    .m_arburst(arburst),
    .m_rdata(rdata),
    .m_rvalid(rvalid),
    .m_rready(rready),
    .m_awaddr(awaddr),
    .m_awvalid(awvalid),
    .m_awready(awready),
    .m_awlen(awlen),
    .m_awsize(awsize),
    .m_awburst(awburst),
    .m_wdata(wdata),
    .m_wstrb(wstrb),
    .m_wvalid(wvalid),
    .m_wready(wready),
    .m_wlast(wlast),
    .m_bvalid(bvalid),
    .m_bready(bready)
  );

  axi4_ram #(
    .ADDR_W(12),
    .DATA_W(64)
  ) u_ram (
    .clk(clk),
    .rst_n(rst_n),
    .araddr(araddr[11:0]),
    .arvalid(arvalid),
    .arready(arready),
    .arlen(arlen),
    .arsize(arsize),
    .arburst(arburst),
    .rdata(rdata),
    .rvalid(rvalid),
    .rready(rready),
    .rlast(rlast),
    .awaddr(awaddr[11:0]),
    .awvalid(awvalid),
    .awready(awready),
    .awlen(awlen),
    .awsize(awsize),
    .awburst(awburst),
    .wdata(wdata),
    .wstrb(wstrb),
    .wvalid(wvalid),
    .wready(wready),
    .wlast(wlast),
    .bvalid(bvalid),
    .bready(bready),
    .init_we(init_we),
    .init_addr(init_addr),
    .init_data(init_data),
    .obs_addr(obs_addr),
    .obs_data(obs_data)
  );

endmodule

`default_nettype wire
