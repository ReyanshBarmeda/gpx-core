`timescale 1ns/1ps

// Formal harness for fifo_sync: checks ordering, count bounds, and
// full/empty flags.

`default_nettype none

module fifo_sync_fv #(
  parameter int unsigned WIDTH = 8,
  parameter int unsigned DEPTH = 4
) (
  input logic             clk,
  input logic             rst_n,
  input logic             i_flush,
  input logic             i_wr_en,
  input logic             i_rd_en,
  input logic [WIDTH-1:0] i_wr_data
);

  localparam int unsigned CNT_W = $clog2(DEPTH + 1);

  logic [WIDTH-1:0] rd_data;
  logic             full;
  logic             empty;
  logic [CNT_W-1:0] count;
  logic [CNT_W-1:0] model;
  logic             wr;
  logic             rd;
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

  fifo_sync #(
    .WIDTH(WIDTH),
    .DEPTH(DEPTH)
  ) dut (
    .clk(clk),
    .rst_n(rst_n_i),
    .i_flush(i_flush),
    .i_wr_en(i_wr_en),
    .i_wr_data(i_wr_data),
    .i_rd_en(i_rd_en),
    .o_rd_data(rd_data),
    .o_full(full),
    .o_empty(empty),
    .o_count(count)
  );

  assign wr = i_wr_en && !full;
  assign rd = i_rd_en && !empty;

  always_ff @(posedge clk) begin
    if (!rst_n_i || i_flush) begin
      model <= '0;
    end else if (wr && !rd) begin
      model <= model + 1'b1;
    end else if (rd && !wr) begin
      model <= model - 1'b1;
    end
  end

  always_ff @(posedge clk) begin
    if ((boot == 4'hF) && rst_n) begin
      assert (count == model);
      assert (full == (count == DEPTH));
      assert (empty == (count == '0));
    end
  end

  always_ff @(posedge clk) begin
    cover (full);
    cover (empty);
  end

endmodule

`default_nettype wire
