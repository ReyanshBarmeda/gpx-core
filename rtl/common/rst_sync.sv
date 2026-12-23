`timescale 1ns/1ps

// Two-flop reset synchronizer with active-low asynchronous assert
// and synchronous release.

`default_nettype none

module rst_sync (
  input  logic clk,
  input  logic i_rst_n,
  output logic o_rst_n
);

  logic [1:0] sync_q;

  always_ff @(posedge clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      sync_q <= 2'b00;
    end else begin
      sync_q <= {sync_q[0], 1'b1};
    end
  end

  assign o_rst_n = sync_q[1];

endmodule

`default_nettype wire
