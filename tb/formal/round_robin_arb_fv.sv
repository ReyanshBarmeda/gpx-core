`timescale 1ns/1ps

`default_nettype none

module round_robin_arb_fv #(
  parameter int unsigned N = 4
) (
  input logic         clk,
  input logic         rst_n,
  input logic [N-1:0] i_req
);

  logic [N-1:0] gnt;

  round_robin_arb #(
    .N(N)
  ) dut (
    .clk(clk),
    .rst_n(rst_n),
    .i_req(i_req),
    .o_gnt(gnt)
  );

  always_ff @(posedge clk) begin
    if (rst_n) begin
      assert ((gnt & (gnt - 1'b1)) == '0);
      assert ((gnt & ~i_req) == '0);
      assert ((i_req == '0) == (gnt == '0));
    end
  end

  always_ff @(posedge clk) begin
    cover (i_req == '1);
    cover (gnt == '1);
  end

endmodule

`default_nettype wire
