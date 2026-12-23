`timescale 1ns/1ps

// AXI4-Lite slave front end for the CSR block. Accepts AW/W in any
// order, writes the register file with byte strobes, and serves AR/R.

`default_nettype none

module axi_lite_slave #(
  parameter int unsigned ADDR_W = 12,
  parameter int unsigned DATA_W = 32
) (
  input  logic                    clk,
  input  logic                    rst_n,
  input  logic [ADDR_W-1:0]       s_awaddr,
  input  logic                    s_awvalid,
  output logic                    s_awready,
  input  logic [DATA_W-1:0]       s_wdata,
  input  logic [DATA_W/8-1:0]     s_wstrb,
  input  logic                    s_wvalid,
  output logic                    s_wready,
  output logic [1:0]              s_bresp,
  output logic                    s_bvalid,
  input  logic                    s_bready,
  input  logic [ADDR_W-1:0]       s_araddr,
  input  logic                    s_arvalid,
  output logic                    s_arready,
  output logic [DATA_W-1:0]       s_rdata,
  output logic [1:0]              s_rresp,
  output logic                    s_rvalid,
  input  logic                    s_rready,
  output logic                    o_wr_en,
  output logic [ADDR_W-1:0]       o_wr_addr,
  output logic [DATA_W-1:0]       o_wr_data,
  output logic [DATA_W/8-1:0]     o_wr_strb,
  output logic [ADDR_W-1:0]       o_rd_addr,
  input  logic [DATA_W-1:0]       i_rd_data
);

  logic             aw_hold_q;
  logic             w_hold_q;
  logic [ADDR_W-1:0] awaddr_q;
  logic [DATA_W-1:0] wdata_q;
  logic [DATA_W/8-1:0] wstrb_q;
  logic [1:0]       bresp_q;
  logic             bvalid_q;
  logic [DATA_W-1:0] rdata_q;
  logic [1:0]       rresp_q;
  logic             rvalid_q;

  assign s_awready = !aw_hold_q && !bvalid_q;
  assign s_wready  = !w_hold_q && !bvalid_q;
  assign s_arready = !rvalid_q;
  assign s_bresp   = bresp_q;
  assign s_bvalid  = bvalid_q;
  assign s_rdata   = rdata_q;
  assign s_rresp   = rresp_q;
  assign s_rvalid  = rvalid_q;

  // Hold each write channel independently until both halves arrive, then pulse
  // the register write once and return one B response.
  assign o_wr_en   = aw_hold_q && w_hold_q && !bvalid_q;
  assign o_wr_addr = awaddr_q;
  assign o_wr_data = wdata_q;
  assign o_wr_strb = wstrb_q;
  assign o_rd_addr = s_araddr;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      aw_hold_q <= 1'b0;
      w_hold_q  <= 1'b0;
      awaddr_q  <= '0;
      wdata_q   <= '0;
      wstrb_q   <= '0;
      bresp_q   <= 2'b00;
      bvalid_q  <= 1'b0;
    end else begin
      if (s_awready && s_awvalid) begin
        aw_hold_q <= 1'b1;
        awaddr_q  <= s_awaddr;
      end
      if (s_wready && s_wvalid) begin
        w_hold_q <= 1'b1;
        wdata_q  <= s_wdata;
        wstrb_q  <= s_wstrb;
      end
      if (aw_hold_q && w_hold_q && !bvalid_q) begin
        aw_hold_q <= 1'b0;
        w_hold_q  <= 1'b0;
        bresp_q   <= 2'b00;
        bvalid_q  <= 1'b1;
      end
      if (bvalid_q && s_bready) begin
        bvalid_q <= 1'b0;
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rdata_q  <= '0;
      rresp_q  <= 2'b00;
      rvalid_q <= 1'b0;
    end else begin
      if (s_arready && s_arvalid) begin
        rdata_q  <= i_rd_data;
        rresp_q  <= 2'b00;
        rvalid_q <= 1'b1;
      end
      if (rvalid_q && s_rready) begin
        rvalid_q <= 1'b0;
      end
    end
  end

endmodule

`default_nettype wire
