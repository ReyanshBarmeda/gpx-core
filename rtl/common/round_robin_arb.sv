`timescale 1ns/1ps

// Round-robin arbiter. Priority rotates past the most recent grant.

`default_nettype none

module round_robin_arb #(
  parameter int unsigned N = 4
) (
  input  logic         clk,
  input  logic         rst_n,
  input  logic [N-1:0] i_req,
  output logic [N-1:0] o_gnt
);

  logic [N-1:0]     mask_q;
  logic [N-1:0]     cand;
  logic [N-1:0]     gnt;
  logic [N-1:0]     next_mask;
  int unsigned      idx;

  assign cand = (i_req & mask_q) != '0 ? (i_req & mask_q) : i_req;

  always_comb begin
    gnt = '0;
    for (int unsigned i = 0; i < N; i++) begin
      if (cand[i] && (gnt == '0)) begin
        gnt[i] = 1'b1;
      end
    end
    idx = '0;
    for (int unsigned i = 0; i < N; i++) begin
      if (gnt[i]) begin
        idx = i;
      end
    end
    next_mask = '0;
    for (int unsigned i = 0; i < N; i++) begin
      if (i > idx) begin
        next_mask[i] = 1'b1;
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mask_q <= '1;
    end else if (i_req != '0) begin
      mask_q <= next_mask;
    end
  end

  assign o_gnt = gnt;

endmodule

`default_nettype wire
