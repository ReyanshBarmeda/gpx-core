`timescale 1ns/1ps

// Iterative signed restoring divider, width parameterized. Accepts one
// start pulse and reports done with the truncated quotient.

`default_nettype none

module gpu_div #(
  parameter int unsigned W = 64
) (
  input  logic                clk,
  input  logic                rst_n,
  input  logic                i_start,
  input  logic signed [W-1:0] i_num,
  input  logic signed [W-1:0] i_den,
  output logic                o_busy,
  output logic                o_done,
  output logic signed [W-1:0] o_quot
);

  localparam int unsigned CW = (W <= 2) ? 1 : $clog2(W);

  logic [W-1:0]  num_abs_q;
  logic [W-1:0]  den_abs_q;
  logic [W-1:0]  rem_q;
  logic [W-1:0]  quot_q;
  logic [CW-1:0] cnt_q;
  logic          busy_q;
  logic          done_q;
  logic          neg_q;
  logic [W:0]    rem_shift;

  assign o_busy = busy_q;
  assign o_done = done_q;
  assign o_quot = neg_q ? -$signed(quot_q) : $signed(quot_q);

  always_comb begin
    rem_shift = {rem_q, num_abs_q[cnt_q]};
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      num_abs_q <= '0;
      den_abs_q <= '0;
      rem_q     <= '0;
      quot_q    <= '0;
      cnt_q     <= '0;
      busy_q    <= 1'b0;
      done_q    <= 1'b0;
      neg_q     <= 1'b0;
    end else begin
      done_q <= 1'b0;
      if (i_start && !busy_q) begin
        num_abs_q <= i_num[W-1] ? -i_num : i_num;
        den_abs_q <= i_den[W-1] ? -i_den : i_den;
        neg_q     <= i_num[W-1] ^ i_den[W-1];
        rem_q     <= '0;
        quot_q    <= '0;
        cnt_q     <= CW'(W - 1);
        busy_q    <= 1'b1;
        if (i_den == '0) begin
          quot_q <= '1;
          busy_q <= 1'b0;
          done_q <= 1'b1;
        end
      end else if (busy_q) begin
        if (rem_shift >= {1'b0, den_abs_q}) begin
          rem_q  <= W'(rem_shift - {1'b0, den_abs_q});
          quot_q[cnt_q] <= 1'b1;
        end else begin
          rem_q <= W'(rem_shift);
        end
        if (cnt_q == '0) begin
          busy_q <= 1'b0;
          done_q <= 1'b1;
        end else begin
          cnt_q <= cnt_q - 1'b1;
        end
      end
    end
  end

endmodule

`default_nettype wire
