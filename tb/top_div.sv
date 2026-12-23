`timescale 1ns/1ps

// Cocotb test harness for gpu_div.

`default_nettype none

module top_div (
  input  logic                clk,
  input  logic                rst_n,
  input  logic                start,
  input  logic signed [63:0]  num,
  input  logic signed [63:0]  den,
  output logic                busy,
  output logic                done,
  output logic signed [63:0]  quot
);

  gpu_div #(
    .W(64)
  ) u_dut (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(start),
    .i_num(num),
    .i_den(den),
    .o_busy(busy),
    .o_done(done),
    .o_quot(quot)
  );

endmodule

`default_nettype wire
