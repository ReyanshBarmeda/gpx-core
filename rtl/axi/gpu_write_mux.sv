`timescale 1ns/1ps

// Two-master AXI write mux. Captures the winner on the first AW/W
// handshake and holds the grant through the B response, keeping split
// AW and W channels paired with their master.

`default_nettype none

module gpu_write_mux #(
  parameter int unsigned ADDR_W = 32,
  parameter int unsigned DATA_W = 64
) (
  input  logic               clk,
  input  logic               rst_n,
  input  logic [ADDR_W-1:0]  a0_awaddr,
  input  logic               a0_awvalid,
  output logic               a0_awready,
  input  logic [7:0]         a0_awlen,
  input  logic [2:0]         a0_awsize,
  input  logic [1:0]         a0_awburst,
  input  logic [DATA_W-1:0]  a0_wdata,
  input  logic [DATA_W/8-1:0] a0_wstrb,
  input  logic               a0_wvalid,
  output logic               a0_wready,
  input  logic               a0_wlast,
  output logic               a0_bvalid,
  input  logic               a0_bready,
  input  logic [ADDR_W-1:0]  a1_awaddr,
  input  logic               a1_awvalid,
  output logic               a1_awready,
  input  logic [7:0]         a1_awlen,
  input  logic [2:0]         a1_awsize,
  input  logic [1:0]         a1_awburst,
  input  logic [DATA_W-1:0]  a1_wdata,
  input  logic [DATA_W/8-1:0] a1_wstrb,
  input  logic               a1_wvalid,
  output logic               a1_wready,
  input  logic               a1_wlast,
  output logic               a1_bvalid,
  input  logic               a1_bready,
  output logic [ADDR_W-1:0]  aw_awaddr,
  output logic               aw_awvalid,
  input  logic               aw_awready,
  output logic [7:0]         aw_awlen,
  output logic [2:0]         aw_awsize,
  output logic [1:0]         aw_awburst,
  output logic [DATA_W-1:0]  w_wdata,
  output logic [DATA_W/8-1:0] w_wstrb,
  output logic               w_wvalid,
  input  logic               w_wready,
  output logic               w_wlast,
  input  logic               b_bvalid,
  output logic               b_bready
);

  logic sel_q;
  logic busy_q;
  logic req0;
  logic req1;
  logic chosen;
  logic active;
  logic aw_hs;
  logic w_hs;
  logic finish;

  assign req0   = a0_awvalid || a0_wvalid;
  assign req1   = a1_awvalid || a1_wvalid;
  // Once a burst starts, sel_q stays put until its B response finishes.
  assign chosen = busy_q ? sel_q : (req0 ? 1'b0 : (req1 ? 1'b1 : sel_q));
  assign active = busy_q || req0 || req1;

  assign aw_awaddr  = chosen ? a1_awaddr : a0_awaddr;
  assign aw_awvalid = active && (chosen ? a1_awvalid : a0_awvalid);
  assign aw_awlen   = chosen ? a1_awlen : a0_awlen;
  assign aw_awsize  = chosen ? a1_awsize : a0_awsize;
  assign aw_awburst = chosen ? a1_awburst : a0_awburst;

  assign w_wdata  = chosen ? a1_wdata : a0_wdata;
  assign w_wstrb  = chosen ? a1_wstrb : a0_wstrb;
  assign w_wvalid = active && (chosen ? a1_wvalid : a0_wvalid);
  assign w_wlast  = chosen ? a1_wlast : a0_wlast;

  assign a0_awready = active && !chosen && aw_awready;
  assign a1_awready = active && chosen && aw_awready;
  assign a0_wready  = active && !chosen && w_wready;
  assign a1_wready  = active && chosen && w_wready;

  assign a0_bvalid = busy_q && !sel_q && b_bvalid;
  assign a1_bvalid = busy_q && sel_q && b_bvalid;
  assign b_bready  = busy_q ? (sel_q ? a1_bready : a0_bready) : 1'b0;

  assign aw_hs  = aw_awvalid && aw_awready;
  assign w_hs   = w_wvalid && w_wready;
  assign finish = busy_q && b_bvalid && b_bready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sel_q  <= 1'b0;
      busy_q <= 1'b0;
    end else if (finish) begin
      busy_q <= 1'b0;
    end else if (!busy_q && (req0 || req1)) begin
      sel_q <= chosen;
      if (aw_hs || w_hs) begin
        busy_q <= 1'b1;
      end
    end
  end

endmodule

`default_nettype wire
