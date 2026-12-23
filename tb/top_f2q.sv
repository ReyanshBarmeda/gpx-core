`timescale 1ns/1ps

`default_nettype none

module top_f2q (
  input  logic [31:0]        i_f,
  output logic signed [31:0] o_q
);

  gpu_f2q u_dut (
    .i_f(i_f),
    .o_q(o_q)
  );

endmodule

`default_nettype wire
