`timescale 1ns/1ps

// Formal harness for skid_buffer: checks data preservation and
// ready/valid protocol stability.

`default_nettype none

module skid_buffer_fv #(
  parameter int unsigned WIDTH = 8
) (
  input logic             clk,
  input logic             rst_n,
  input logic             i_valid,
  input logic             i_ready,
  input logic [WIDTH-1:0] i_data
);

  logic             o_ready;
  logic             o_valid;
  logic [WIDTH-1:0] o_data;

  logic             prev_valid;
  logic             prev_ready;
  logic [WIDTH-1:0] prev_data;
  logic [3:0]       boot = 4'h0;
  logic             rst_n_i;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      boot <= '0;
    end else if (boot != 4'hF) begin
      boot <= boot + 1'b1;
    end
  end

  assign rst_n_i = rst_n && (boot == 4'hF);

  skid_buffer #(
    .WIDTH(WIDTH)
  ) dut (
    .clk(clk),
    .rst_n(rst_n_i),
    .i_valid(i_valid),
    .o_ready(o_ready),
    .i_data(i_data),
    .o_valid(o_valid),
    .i_ready(i_ready),
    .o_data(o_data)
  );

  always_ff @(posedge clk) begin
    if (!rst_n_i) begin
      prev_valid <= 1'b0;
      prev_ready <= 1'b0;
      prev_data  <= '0;
    end else begin
      prev_valid <= o_valid;
      prev_ready <= i_ready;
      prev_data  <= o_data;
    end
  end

  always_ff @(posedge clk) begin
    if ((boot == 4'hF) && rst_n) begin
      assert (!(prev_valid && !prev_ready) || (o_valid && (o_data == prev_data)));
    end
  end

  always_ff @(posedge clk) begin
    cover (o_valid && !i_ready);
    cover (o_valid && i_ready);
  end

endmodule

`default_nettype wire
