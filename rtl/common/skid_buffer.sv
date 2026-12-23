`timescale 1ns/1ps

// Single-entry ready/valid skid buffer for timing isolation.

`default_nettype none

module skid_buffer #(
  parameter int unsigned WIDTH = 8
) (
  input  logic             clk,
  input  logic             rst_n,
  input  logic             i_valid,
  output logic             o_ready,
  input  logic [WIDTH-1:0] i_data,
  output logic             o_valid,
  input  logic             i_ready,
  output logic [WIDTH-1:0] o_data
);

  logic             full_q;
  logic [WIDTH-1:0] data_q;

  assign o_ready = !full_q;
  assign o_valid = i_valid || full_q;
  assign o_data  = full_q ? data_q : i_data;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      full_q <= 1'b0;
      data_q <= '0;
    end else if (o_ready && !i_ready && i_valid) begin
      full_q <= 1'b1;
      data_q <= i_data;
    end else if (full_q && i_ready) begin
      full_q <= 1'b0;
    end
  end

endmodule

`default_nettype wire
