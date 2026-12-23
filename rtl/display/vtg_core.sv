`timescale 1ns/1ps

// Video timing generator. Drives hsync/vsync/data-enable and active
// pixel coordinates; line_start marks the beginning of each line.

`default_nettype none

module vtg_core #(
  parameter int unsigned H_ACTIVE = 1280,
  parameter int unsigned H_FP     = 110,
  parameter int unsigned H_SYNC   = 40,
  parameter int unsigned H_BP     = 220,
  parameter int unsigned V_ACTIVE = 720,
  parameter int unsigned V_FP     = 5,
  parameter int unsigned V_SYNC   = 5,
  parameter int unsigned V_BP     = 20
) (
  input  logic        clk,
  input  logic        rst_n,
  output logic        o_hsync,
  output logic        o_vsync,
  output logic        o_de,
  output logic [11:0] o_x,
  output logic [11:0] o_y,
  output logic        o_line_start
);

  localparam logic [11:0] H_ACT      = 12'(H_ACTIVE);
  localparam logic [11:0] H_TOTAL    = 12'(H_ACTIVE + H_FP + H_SYNC + H_BP);
  localparam logic [11:0] H_SYNC_ON  = 12'(H_ACTIVE + H_FP);
  localparam logic [11:0] H_SYNC_OFF = 12'(H_ACTIVE + H_FP + H_SYNC);
  localparam logic [11:0] V_ACT      = 12'(V_ACTIVE);
  localparam logic [11:0] V_TOTAL    = 12'(V_ACTIVE + V_FP + V_SYNC + V_BP);
  localparam logic [11:0] V_SYNC_ON  = 12'(V_ACTIVE + V_FP);
  localparam logic [11:0] V_SYNC_OFF = 12'(V_ACTIVE + V_FP + V_SYNC);

  logic [11:0] h_cnt;
  logic [11:0] v_cnt;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      h_cnt <= '0;
      v_cnt <= '0;
    end else if (h_cnt == H_TOTAL - 12'd1) begin
      h_cnt <= '0;
      v_cnt <= (v_cnt == V_TOTAL - 12'd1) ? '0 : v_cnt + 12'd1;
    end else begin
      h_cnt <= h_cnt + 12'd1;
    end
  end

  assign o_hsync = (h_cnt >= H_SYNC_ON) && (h_cnt < H_SYNC_OFF);
  assign o_vsync = (v_cnt >= V_SYNC_ON) && (v_cnt < V_SYNC_OFF);
  assign o_de    = (h_cnt < H_ACT) && (v_cnt < V_ACT);
  assign o_x     = h_cnt;
  assign o_y     = v_cnt;

  assign o_line_start = (h_cnt == '0);

endmodule

`default_nettype wire
