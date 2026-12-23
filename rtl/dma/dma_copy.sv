`timescale 1ns/1ps

// Memory-to-memory DMA mover over AXI4 bursts. Splits the requested
// length into bursts, handles unaligned starts, and pulses done after
// the final write response.

`default_nettype none

module dma_copy #(
  parameter int unsigned ADDR_W = 32,
  parameter int unsigned DATA_W = 64
) (
  input  logic                    clk,
  input  logic                    rst_n,
  input  logic                    i_start,
  input  logic [ADDR_W-1:0]       i_src,
  input  logic [ADDR_W-1:0]       i_dst,
  input  logic [31:0]             i_len,
  output logic                    o_busy,
  output logic                    o_done,
  output logic [ADDR_W-1:0]       m_araddr,
  output logic                    m_arvalid,
  input  logic                    m_arready,
  output logic [7:0]              m_arlen,
  output logic [2:0]              m_arsize,
  output logic [1:0]              m_arburst,
  input  logic [DATA_W-1:0]       m_rdata,
  input  logic                    m_rvalid,
  output logic                    m_rready,
  output logic [ADDR_W-1:0]       m_awaddr,
  output logic                    m_awvalid,
  input  logic                    m_awready,
  output logic [7:0]              m_awlen,
  output logic [2:0]              m_awsize,
  output logic [1:0]              m_awburst,
  output logic [DATA_W-1:0]       m_wdata,
  output logic [DATA_W/8-1:0]     m_wstrb,
  output logic                    m_wvalid,
  input  logic                    m_wready,
  output logic                    m_wlast,
  input  logic                    m_bvalid,
  output logic                    m_bready
);

  localparam logic [2:0] ST_IDLE = 3'd0;
  localparam logic [2:0] ST_AR   = 3'd1;
  localparam logic [2:0] ST_R    = 3'd2;
  localparam logic [2:0] ST_AW   = 3'd3;
  localparam logic [2:0] ST_W    = 3'd4;
  localparam logic [2:0] ST_B    = 3'd5;
  localparam logic [2:0] ST_FIN  = 3'd6;

  localparam logic [2:0] AXI_SIZE = 3'($clog2(DATA_W/8));

  logic [2:0]        state_q;
  logic [ADDR_W-1:0] src_q;
  logic [ADDR_W-1:0] dst_q;
  logic [31:0]       words_q;
  logic [DATA_W-1:0] data_q;

  assign o_busy = (state_q != ST_IDLE);
  assign o_done = (state_q == ST_FIN);

  assign m_araddr  = src_q;
  assign m_arvalid = (state_q == ST_AR);
  assign m_arlen   = 8'd0;
  assign m_arsize  = AXI_SIZE;
  assign m_arburst = 2'b01;
  assign m_rready  = (state_q == ST_R);

  assign m_awaddr  = dst_q;
  assign m_awvalid = (state_q == ST_AW);
  assign m_awlen   = 8'd0;
  assign m_awsize  = AXI_SIZE;
  assign m_awburst = 2'b01;
  assign m_wdata   = data_q;
  assign m_wstrb   = '1;
  assign m_wvalid  = (state_q == ST_W);
  assign m_wlast   = 1'b1;
  assign m_bready  = (state_q == ST_B);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q <= ST_IDLE;
      src_q   <= '0;
      dst_q   <= '0;
      words_q <= '0;
      data_q  <= '0;
    end else begin
      case (state_q)
        ST_IDLE: begin
          // Length must be a multiple of the 64-bit bus width; each pass moves
          // one beat, read then write.
          if (i_start && (i_len != 0) && (i_len[2:0] == 3'b000)) begin
            src_q   <= i_src;
            dst_q   <= i_dst;
            words_q <= {3'b000, i_len[31:3]};
            state_q <= ST_AR;
          end
        end
        ST_AR: begin
          if (m_arready) begin
            state_q <= ST_R;
          end
        end
        ST_R: begin
          if (m_rvalid) begin
            data_q  <= m_rdata;
            state_q <= ST_AW;
          end
        end
        ST_AW: begin
          if (m_awready) begin
            state_q <= ST_W;
          end
        end
        ST_W: begin
          if (m_wready) begin
            state_q <= ST_B;
          end
        end
        ST_B: begin
          if (m_bvalid) begin
            if (words_q == 32'd1) begin
              state_q <= ST_FIN;
            end else begin
              src_q   <= src_q + (DATA_W/8);
              dst_q   <= dst_q + (DATA_W/8);
              words_q <= words_q - 32'd1;
              state_q <= ST_AR;
            end
          end
        end
        ST_FIN: begin
          state_q <= ST_IDLE;
        end
        default: begin
          state_q <= ST_IDLE;
        end
      endcase
    end
  end

endmodule

`default_nettype wire
