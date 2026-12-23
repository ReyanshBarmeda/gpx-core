`timescale 1ns/1ps

// Test-only read mux combining scan and engine reads onto one RAM port.

`default_nettype none

module axi_read_mux #(
  parameter int unsigned ADDR_W = 32,
  parameter int unsigned DATA_W = 64
) (
  input  logic               clk,
  input  logic               rst_n,
  input  logic [ADDR_W-1:0]  a0_araddr,
  input  logic               a0_arvalid,
  output logic               a0_arready,
  input  logic [7:0]         a0_arlen,
  input  logic [2:0]         a0_arsize,
  input  logic [1:0]         a0_arburst,
  output logic [DATA_W-1:0]  a0_rdata,
  output logic               a0_rvalid,
  input  logic               a0_rready,
  output logic               a0_rlast,
  input  logic [ADDR_W-1:0]  a1_araddr,
  input  logic               a1_arvalid,
  output logic               a1_arready,
  input  logic [7:0]         a1_arlen,
  input  logic [2:0]         a1_arsize,
  input  logic [1:0]         a1_arburst,
  output logic [DATA_W-1:0]  a1_rdata,
  output logic               a1_rvalid,
  input  logic               a1_rready,
  output logic               a1_rlast,
  output logic [ADDR_W-1:0]  ar_araddr,
  output logic               ar_arvalid,
  input  logic               ar_arready,
  output logic [7:0]         ar_arlen,
  output logic [2:0]         ar_arsize,
  output logic [1:0]         ar_arburst,
  input  logic [DATA_W-1:0]  ar_rdata,
  input  logic               ar_rvalid,
  output logic               ar_rready,
  input  logic               ar_rlast
);

  logic sel_q;
  logic busy_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sel_q  <= 1'b0;
      busy_q <= 1'b0;
    end else begin
      if (ar_arvalid && ar_arready) begin
        busy_q <= 1'b1;
      end else if (ar_rvalid && ar_rlast) begin
        busy_q <= 1'b0;
      end else if (!busy_q) begin
        sel_q <= a0_arvalid ? 1'b0 : (a1_arvalid ? 1'b1 : sel_q);
      end
    end
  end

  assign ar_araddr  = sel_q ? a1_araddr : a0_araddr;
  assign ar_arvalid = sel_q ? a1_arvalid : a0_arvalid;
  assign ar_arlen   = sel_q ? a1_arlen : a0_arlen;
  assign ar_arsize  = sel_q ? a1_arsize : a0_arsize;
  assign ar_arburst = sel_q ? a1_arburst : a0_arburst;

  assign a0_arready = !sel_q && ar_arready;
  assign a1_arready = sel_q && ar_arready;

  assign a0_rdata  = ar_rdata;
  assign a1_rdata  = ar_rdata;
  assign a0_rvalid = !sel_q && ar_rvalid;
  assign a1_rvalid = sel_q && ar_rvalid;
  assign a0_rlast  = !sel_q && ar_rlast;
  assign a1_rlast  = sel_q && ar_rlast;

  assign ar_rready = sel_q ? a1_rready : a0_rready;

endmodule

`default_nettype wire
