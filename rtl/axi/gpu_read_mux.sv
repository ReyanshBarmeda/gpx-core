`timescale 1ns/1ps

// Two-master AXI read mux. Grants one requester when idle and holds
// the grant until the last R beat so separate AR bursts never mix.

`default_nettype none

module gpu_read_mux #(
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
  input  logic [ADDR_W-1:0]  a1_araddr,
  input  logic               a1_arvalid,
  output logic               a1_arready,
  input  logic [7:0]         a1_arlen,
  input  logic [2:0]         a1_arsize,
  input  logic [1:0]         a1_arburst,
  output logic [DATA_W-1:0]  a1_rdata,
  output logic               a1_rvalid,
  input  logic               a1_rready,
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
  logic req0;
  logic req1;
  logic chosen;
  logic first;
  logic last;

  assign req0   = a0_arvalid;
  assign req1   = a1_arvalid;
  // Hold the selected master through rlast so burst beats never cross.
  assign chosen = busy_q ? sel_q : (req0 ? 1'b0 : (req1 ? 1'b1 : sel_q));

  assign ar_araddr  = chosen ? a1_araddr : a0_araddr;
  assign ar_arvalid = !busy_q && (req0 || req1);
  assign ar_arlen   = chosen ? a1_arlen : a0_arlen;
  assign ar_arsize  = chosen ? a1_arsize : a0_arsize;
  assign ar_arburst = chosen ? a1_arburst : a0_arburst;

  assign a0_arready = !busy_q && !chosen && ar_arready;
  assign a1_arready = !busy_q && chosen && ar_arready;

  assign a0_rdata  = ar_rdata;
  assign a1_rdata  = ar_rdata;
  assign a0_rvalid = busy_q && !sel_q && ar_rvalid;
  assign a1_rvalid = busy_q && sel_q && ar_rvalid;

  assign ar_rready = busy_q ? (sel_q ? a1_rready : a0_rready) : 1'b0;

  assign first = ar_arvalid && ar_arready;
  assign last  = busy_q && ar_rvalid && ar_rlast && ar_rready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sel_q  <= 1'b0;
      busy_q <= 1'b0;
    end else if (first) begin
      sel_q  <= chosen;
      busy_q <= 1'b1;
    end else if (last) begin
      busy_q <= 1'b0;
    end else if (!busy_q && (req0 || req1)) begin
      sel_q <= chosen;
    end
  end

endmodule

`default_nettype wire
