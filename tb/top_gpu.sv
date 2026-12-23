`timescale 1ns/1ps

// Full-top cocotb harness for gpu_top. Wraps the GPU, a shared RAM
// window, and the engine read mux used by the rasterizer/clear path.

`default_nettype none

module top_gpu #(
  parameter int unsigned H_ACTIVE = 64,
  parameter int unsigned H_FP     = 8,
  parameter int unsigned H_SYNC   = 4,
  parameter int unsigned H_BP     = 8,
  parameter int unsigned V_ACTIVE = 8,
  parameter int unsigned V_FP     = 2,
  parameter int unsigned V_SYNC   = 2,
  parameter int unsigned V_BP     = 2,
  parameter int unsigned VRAM_BASE = 32'h0000_0000,
  parameter int unsigned VRAM_SIZE = 32'h0001_0000,
  parameter int unsigned RAM_ADDR_W = 16,
  parameter int unsigned RAM_BASE = 32'h0000_0000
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

  logic [31:0] dma_araddr;
  logic        dma_arvalid;
  logic        dma_arready;
  logic [7:0]  dma_arlen;
  logic [2:0]  dma_arsize;
  logic [1:0]  dma_arburst;
  logic [63:0] dma_rdata;
  logic        dma_rvalid;
  logic        dma_rready;
  logic        dma_rlast;

  logic [31:0] dma_awaddr;
  logic        dma_awvalid;
  logic        dma_awready;
  logic [7:0]  dma_awlen;
  logic [2:0]  dma_awsize;
  logic [1:0]  dma_awburst;
  logic [63:0] dma_wdata;
  logic [7:0]  dma_wstrb;
  logic        dma_wvalid;
  logic        dma_wready;
  logic        dma_wlast;
  logic        dma_bvalid;
  logic        dma_bready;

  logic [31:0] scan_araddr;
  logic        scan_arvalid;
  logic        scan_arready;
  logic [7:0]  scan_arlen;
  logic [2:0]  scan_arsize;
  logic [1:0]  scan_arburst;
  logic [63:0] scan_rdata;
  logic        scan_rvalid;
  logic        scan_rready;
  logic        scan_rlast;

  logic [31:0] eng_araddr;
  logic        eng_arvalid;
  logic        eng_arready;
  logic [7:0]  eng_arlen;
  logic [2:0]  eng_arsize;
  logic [1:0]  eng_arburst;
  logic [63:0] eng_rdata;
  logic        eng_rvalid;
  logic        eng_rready;
  logic        eng_rlast;

  logic [31:0] eng_awaddr;
  logic        eng_awvalid;
  logic        eng_awready;
  logic [7:0]  eng_awlen;
  logic [2:0]  eng_awsize;
  logic [1:0]  eng_awburst;
  logic [63:0] eng_wdata;
  logic [7:0]  eng_wstrb;
  logic        eng_wvalid;
  logic        eng_wready;
  logic        eng_wlast;
  logic        eng_bvalid;
  logic        eng_bready;

  logic [31:0] ram_araddr;
  logic        ram_arvalid;
  logic        ram_arready;
  logic [7:0]  ram_arlen;
  logic [2:0]  ram_arsize;
  logic [1:0]  ram_arburst;
  logic [63:0] ram_rdata;
  logic        ram_rvalid;
  logic        ram_rready;
  logic        ram_rlast;

  logic [31:0] sys_araddr;
  logic        sys_arvalid;
  logic        sys_arready;
  logic [7:0]  sys_arlen;
  logic [2:0]  sys_arsize;
  logic [1:0]  sys_arburst;
  logic [63:0] sys_rdata;
  logic        sys_rvalid;
  logic        sys_rready;
  logic        sys_rlast;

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

  gpu_top #(
    .H_ACTIVE(H_ACTIVE),
    .H_FP(H_FP),
    .H_SYNC(H_SYNC),
    .H_BP(H_BP),
    .V_ACTIVE(V_ACTIVE),
    .V_FP(V_FP),
    .V_SYNC(V_SYNC),
    .V_BP(V_BP),
    .VRAM_BASE(VRAM_BASE),
    .VRAM_SIZE(VRAM_SIZE)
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
    .m_dma_araddr(dma_araddr),
    .m_dma_arvalid(dma_arvalid),
    .m_dma_arready(dma_arready),
    .m_dma_arlen(dma_arlen),
    .m_dma_arsize(dma_arsize),
    .m_dma_arburst(dma_arburst),
    .m_dma_rdata(dma_rdata),
    .m_dma_rvalid(dma_rvalid),
    .m_dma_rready(dma_rready),
    .m_dma_awaddr(dma_awaddr),
    .m_dma_awvalid(dma_awvalid),
    .m_dma_awready(dma_awready),
    .m_dma_awlen(dma_awlen),
    .m_dma_awsize(dma_awsize),
    .m_dma_awburst(dma_awburst),
    .m_dma_wdata(dma_wdata),
    .m_dma_wstrb(dma_wstrb),
    .m_dma_wvalid(dma_wvalid),
    .m_dma_wready(dma_wready),
    .m_dma_wlast(dma_wlast),
    .m_dma_bvalid(dma_bvalid),
    .m_dma_bready(dma_bready),
    .m_scan_araddr(scan_araddr),
    .m_scan_arvalid(scan_arvalid),
    .m_scan_arready(scan_arready),
    .m_scan_arlen(scan_arlen),
    .m_scan_arsize(scan_arsize),
    .m_scan_arburst(scan_arburst),
    .m_scan_rdata(scan_rdata),
    .m_scan_rvalid(scan_rvalid),
    .m_scan_rready(scan_rready),
    .m_eng_araddr(eng_araddr),
    .m_eng_arvalid(eng_arvalid),
    .m_eng_arready(eng_arready),
    .m_eng_arlen(eng_arlen),
    .m_eng_arsize(eng_arsize),
    .m_eng_arburst(eng_arburst),
    .m_eng_rdata(eng_rdata),
    .m_eng_rvalid(eng_rvalid),
    .m_eng_rready(eng_rready),
    .m_eng_rlast(eng_rlast),
    .m_eng_awaddr(eng_awaddr),
    .m_eng_awvalid(eng_awvalid),
    .m_eng_awready(eng_awready),
    .m_eng_awlen(eng_awlen),
    .m_eng_awsize(eng_awsize),
    .m_eng_awburst(eng_awburst),
    .m_eng_wdata(eng_wdata),
    .m_eng_wstrb(eng_wstrb),
    .m_eng_wvalid(eng_wvalid),
    .m_eng_wready(eng_wready),
    .m_eng_wlast(eng_wlast),
    .m_eng_bvalid(eng_bvalid),
    .m_eng_bready(eng_bready),
    .o_de(o_de),
    .o_hsync(o_hsync),
    .o_vsync(o_vsync),
    .o_rgb(o_rgb),
    .o_irq(o_irq)
  );

  axi_read_mux #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_mux_host (
    .clk(clk),
    .rst_n(rst_n),
    .a0_araddr(dma_araddr),
    .a0_arvalid(dma_arvalid),
    .a0_arready(dma_arready),
    .a0_arlen(dma_arlen),
    .a0_arsize(dma_arsize),
    .a0_arburst(dma_arburst),
    .a0_rdata(dma_rdata),
    .a0_rvalid(dma_rvalid),
    .a0_rready(dma_rready),
    .a0_rlast(dma_rlast),
    .a1_araddr(scan_araddr),
    .a1_arvalid(scan_arvalid),
    .a1_arready(scan_arready),
    .a1_arlen(scan_arlen),
    .a1_arsize(scan_arsize),
    .a1_arburst(scan_arburst),
    .a1_rdata(scan_rdata),
    .a1_rvalid(scan_rvalid),
    .a1_rready(scan_rready),
    .a1_rlast(scan_rlast),
    .ar_araddr(sys_araddr),
    .ar_arvalid(sys_arvalid),
    .ar_arready(sys_arready),
    .ar_arlen(sys_arlen),
    .ar_arsize(sys_arsize),
    .ar_arburst(sys_arburst),
    .ar_rdata(sys_rdata),
    .ar_rvalid(sys_rvalid),
    .ar_rready(sys_rready),
    .ar_rlast(sys_rlast)
  );

  axi_read_mux #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_mux_eng (
    .clk(clk),
    .rst_n(rst_n),
    .a0_araddr(sys_araddr),
    .a0_arvalid(sys_arvalid),
    .a0_arready(sys_arready),
    .a0_arlen(sys_arlen),
    .a0_arsize(sys_arsize),
    .a0_arburst(sys_arburst),
    .a0_rdata(sys_rdata),
    .a0_rvalid(sys_rvalid),
    .a0_rready(sys_rready),
    .a0_rlast(sys_rlast),
    .a1_araddr(eng_araddr),
    .a1_arvalid(eng_arvalid),
    .a1_arready(eng_arready),
    .a1_arlen(eng_arlen),
    .a1_arsize(eng_arsize),
    .a1_arburst(eng_arburst),
    .a1_rdata(eng_rdata),
    .a1_rvalid(eng_rvalid),
    .a1_rready(eng_rready),
    .a1_rlast(eng_rlast),
    .ar_araddr(ram_araddr),
    .ar_arvalid(ram_arvalid),
    .ar_arready(ram_arready),
    .ar_arlen(ram_arlen),
    .ar_arsize(ram_arsize),
    .ar_arburst(ram_arburst),
    .ar_rdata(ram_rdata),
    .ar_rvalid(ram_rvalid),
    .ar_rready(ram_rready),
    .ar_rlast(ram_rlast)
  );

  gpu_write_mux #(
    .ADDR_W(32),
    .DATA_W(64)
  ) u_mux_wr (
    .clk(clk),
    .rst_n(rst_n),
    .a0_awaddr(dma_awaddr),
    .a0_awvalid(dma_awvalid),
    .a0_awready(dma_awready),
    .a0_awlen(dma_awlen),
    .a0_awsize(dma_awsize),
    .a0_awburst(dma_awburst),
    .a0_wdata(dma_wdata),
    .a0_wstrb(dma_wstrb),
    .a0_wvalid(dma_wvalid),
    .a0_wready(dma_wready),
    .a0_wlast(dma_wlast),
    .a0_bvalid(dma_bvalid),
    .a0_bready(dma_bready),
    .a1_awaddr(eng_awaddr),
    .a1_awvalid(eng_awvalid),
    .a1_awready(eng_awready),
    .a1_awlen(eng_awlen),
    .a1_awsize(eng_awsize),
    .a1_awburst(eng_awburst),
    .a1_wdata(eng_wdata),
    .a1_wstrb(eng_wstrb),
    .a1_wvalid(eng_wvalid),
    .a1_wready(eng_wready),
    .a1_wlast(eng_wlast),
    .a1_bvalid(eng_bvalid),
    .a1_bready(eng_bready),
    .aw_awaddr(awaddr),
    .aw_awvalid(awvalid),
    .aw_awready(awready),
    .aw_awlen(awlen),
    .aw_awsize(awsize),
    .aw_awburst(awburst),
    .w_wdata(wdata),
    .w_wstrb(wstrb),
    .w_wvalid(wvalid),
    .w_wready(wready),
    .w_wlast(wlast),
    .b_bvalid(bvalid),
    .b_bready(bready)
  );

  logic [31:0] ram_araddr_off;
  logic [31:0] ram_awaddr_off;
  logic [31:0] ram_init_off;
  logic [31:0] ram_obs_off;

  assign ram_araddr_off = ram_araddr - 32'(RAM_BASE);
  assign ram_awaddr_off = awaddr - 32'(RAM_BASE);
  assign ram_init_off = init_addr - 32'(RAM_BASE);
  assign ram_obs_off = obs_addr - 32'(RAM_BASE);

  axi4_ram #(
    .ADDR_W(RAM_ADDR_W),
    .DATA_W(64)
  ) u_ram (
    .clk(clk),
    .rst_n(rst_n),
    .araddr(ram_araddr_off[RAM_ADDR_W-1:0]),
    .arvalid(ram_arvalid),
    .arready(ram_arready),
    .arlen(ram_arlen),
    .arsize(ram_arsize),
    .arburst(ram_arburst),
    .rdata(ram_rdata),
    .rvalid(ram_rvalid),
    .rready(ram_rready),
    .rlast(ram_rlast),
    .awaddr(ram_awaddr_off[RAM_ADDR_W-1:0]),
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
    .init_addr(ram_init_off[RAM_ADDR_W-1:0]),
    .init_data(init_data),
    .obs_addr(ram_obs_off[RAM_ADDR_W-1:0]),
    .obs_data(obs_data)
  );

endmodule

`default_nettype wire
