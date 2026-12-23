`timescale 1ns/1ps

// Combinational float32 to signed Q16.16 converter with saturation
// and round-to-nearest. Used for vertex and state values entering RTL.

`default_nettype none

module gpu_f2q (
  input  logic [31:0]        i_f,
  output logic signed [31:0] o_q
);

  logic        sign;
  logic [7:0]  exp;
  logic [22:0] frac;
  logic [23:0] mant;
  logic [31:0] mag;
  logic [5:0]  shift;
  logic [24:0] rounded;

  always_comb begin
    sign  = i_f[31];
    exp   = i_f[30:23];
    frac  = i_f[22:0];
    mant  = {1'b1, frac};
    mag   = 32'h0;
    shift = 6'h0;
    rounded = 25'h0;
    if (exp == 8'd0) begin
      mag = 32'h0;
    end else if (exp == 8'd255) begin
      mag = 32'h7FFF_FFFF;
    end else if (exp >= 8'd142) begin
      mag = 32'h7FFF_FFFF;
    end else if (exp >= 8'd134) begin
      shift = 6'(exp - 8'd134);
      mag = 32'({8'h0, mant} << shift);
    end else if (exp >= 8'd111) begin
      shift = 6'(8'd134 - exp);
      rounded = {1'b0, mant} + (25'd1 << (shift - 6'd1));
      mag = 32'(rounded >> shift);
    end else begin
      mag = 32'h0;
    end
    o_q = sign ? -$signed(mag) : $signed(mag);
  end

endmodule

`default_nettype wire
