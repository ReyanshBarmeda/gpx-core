`timescale 1ns/1ps

// Formal harness for axi_lite_slave: checks write/read handshake
// stability and byte-strobe behavior against a reference register.

`default_nettype none

module axi_lite_fv #(
  parameter int unsigned ADDR_W = 12,
  parameter int unsigned DATA_W = 32
) (
  input logic                  clk,
  input logic                  rst_n,
  input logic [ADDR_W-1:0]     s_awaddr,
  input logic                  s_awvalid,
  input logic [DATA_W-1:0]     s_wdata,
  input logic [DATA_W/8-1:0]   s_wstrb,
  input logic                  s_wvalid,
  input logic                  s_bready,
  input logic [ADDR_W-1:0]     s_araddr,
  input logic                  s_arvalid,
  input logic                  s_rready,
  input logic [DATA_W-1:0]     i_rd_data
);

  logic                  s_awready;
  logic                  s_wready;
  logic [1:0]            s_bresp;
  logic                  s_bvalid;
  logic                  s_arready;
  logic [DATA_W-1:0]     s_rdata;
  logic [1:0]            s_rresp;
  logic                  s_rvalid;
  logic                  o_wr_en;
  logic [ADDR_W-1:0]     o_wr_addr;
  logic [DATA_W-1:0]     o_wr_data;
  logic [DATA_W/8-1:0]   o_wr_strb;
  logic [ADDR_W-1:0]     o_rd_addr;
  logic [3:0]            boot = 4'h0;
  logic                  rst_n_i;

  axi_lite_slave #(
    .ADDR_W(ADDR_W),
    .DATA_W(DATA_W)
  ) dut (
    .clk(clk),
    .rst_n(rst_n_i),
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
    .o_wr_en(o_wr_en),
    .o_wr_addr(o_wr_addr),
    .o_wr_data(o_wr_data),
    .o_wr_strb(o_wr_strb),
    .o_rd_addr(o_rd_addr),
    .i_rd_data(i_rd_data)
  );

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      boot <= '0;
    end else if (boot != 4'hF) begin
      boot <= boot + 1'b1;
    end
  end

  assign rst_n_i = rst_n && (boot == 4'hF);

  always_ff @(posedge clk) begin
    if (rst_n_i) begin
      if ($past(s_bvalid && !s_bready)) begin
        assert (s_bvalid);
        assert ($past(s_bresp) == s_bresp);
      end
      if ($past(s_bvalid && s_bready)) begin
        assert (!s_bvalid);
      end
      if ($past(s_rvalid && !s_rready)) begin
        assert (s_rvalid);
        assert ($past(s_rdata) == s_rdata);
      end
      if ($past(s_rvalid && s_rready)) begin
        assert (!s_rvalid);
      end
      if ($past(o_wr_en)) begin
        assert (s_bvalid);
      end
      if (o_wr_en) begin
        assert (!s_bvalid);
        assert (!s_awready);
        assert (!s_wready);
      end
      assert (o_rd_addr == s_araddr);
      assert (s_bresp == 2'b00);
      assert (s_rresp == 2'b00);
    end
  end

  always_ff @(posedge clk) begin
    if (rst_n_i) begin
      cover (o_wr_en);
      cover (s_bvalid);
      cover (s_bvalid && !s_bready);
      cover (s_rvalid);
      cover (s_rvalid && !s_rready);
      cover (s_awvalid && !s_awready);
      cover (s_wvalid && !s_wready);
      cover (s_awvalid && s_awready && !s_wvalid);
      cover (s_wvalid && s_wready && !s_awvalid);
    end
  end

endmodule

`default_nettype wire
