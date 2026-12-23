`timescale 1ns/1ps

// Small synchronous FIFO with flush and occupancy count.
// Used to stage VBO writes between cmdproc parsing and the write mux.

`default_nettype none

module fifo_sync #(
  parameter int unsigned WIDTH = 8,
  parameter int unsigned DEPTH = 16
) (
  input  logic                                    clk,
  input  logic                                    rst_n,
  input  logic                                    i_flush,
  input  logic                                    i_wr_en,
  input  logic [WIDTH-1:0]                        i_wr_data,
  input  logic                                    i_rd_en,
  output logic [WIDTH-1:0]                        o_rd_data,
  output logic                                    o_full,
  output logic                                    o_empty,
  output logic [$clog2(DEPTH+1)-1:0]              o_count
);

  localparam int unsigned PTR_W = $clog2(DEPTH);
  localparam int unsigned CNT_W = $clog2(DEPTH + 1);

  localparam logic [PTR_W-1:0] PTR_LAST = PTR_W'(DEPTH - 1);
  localparam logic [CNT_W-1:0] CNT_FULL = CNT_W'(DEPTH);

  logic [WIDTH-1:0] mem_q [0:DEPTH-1];
  logic [PTR_W-1:0] wr_ptr_q;
  logic [PTR_W-1:0] rd_ptr_q;
  logic [CNT_W-1:0] count_q;

  logic wr;
  logic rd;

  assign wr = i_wr_en && !o_full;
  assign rd = i_rd_en && !o_empty;

  assign o_full  = (count_q == CNT_FULL);
  assign o_empty = (count_q == '0);
  assign o_count = count_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wr_ptr_q <= '0;
      rd_ptr_q <= '0;
      count_q  <= '0;
    end else if (i_flush) begin
      wr_ptr_q <= '0;
      rd_ptr_q <= '0;
      count_q  <= '0;
    end else begin
      if (wr) begin
        mem_q[wr_ptr_q] <= i_wr_data;
        wr_ptr_q <= (wr_ptr_q == PTR_LAST) ? '0 : wr_ptr_q + 1'b1;
      end
      if (rd) begin
        rd_ptr_q <= (rd_ptr_q == PTR_LAST) ? '0 : rd_ptr_q + 1'b1;
      end
      if (wr && !rd) begin
        count_q <= count_q + 1'b1;
      end else if (rd && !wr) begin
        count_q <= count_q - 1'b1;
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      o_rd_data <= '0;
    end else if (rd) begin
      o_rd_data <= mem_q[rd_ptr_q];
    end
  end

endmodule

`default_nettype wire
