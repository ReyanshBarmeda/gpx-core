`timescale 1ns/1ps

// Behavioral AXI4 RAM with init and observation ports for cocotb tests.

`default_nettype none

module axi4_ram #(
  parameter int unsigned ADDR_W = 12,
  parameter int unsigned DATA_W = 64
) (
  input  logic                    clk,
  input  logic                    rst_n,
  input  logic [ADDR_W-1:0]       araddr,
  input  logic                    arvalid,
  output logic                    arready,
  input  logic [7:0]              arlen,
  input  logic [2:0]              arsize,
  input  logic [1:0]              arburst,
  output logic [DATA_W-1:0]       rdata,
  output logic                    rvalid,
  input  logic                    rready,
  output logic                    rlast,
  input  logic [ADDR_W-1:0]       awaddr,
  input  logic                    awvalid,
  output logic                    awready,
  input  logic [7:0]              awlen,
  input  logic [2:0]              awsize,
  input  logic [1:0]              awburst,
  input  logic [DATA_W-1:0]       wdata,
  input  logic [DATA_W/8-1:0]     wstrb,
  input  logic                    wvalid,
  output logic                    wready,
  input  logic                    wlast,
  output logic                    bvalid,
  input  logic                    bready,
  input  logic                    init_we,
  input  logic [ADDR_W-1:0]       init_addr,
  input  logic [DATA_W-1:0]       init_data,
  input  logic [ADDR_W-1:0]       obs_addr,
  output logic [DATA_W-1:0]       obs_data
);

  localparam int unsigned IDX_W = ADDR_W - 3;

  logic [DATA_W-1:0] mem [0:(1<<IDX_W)-1];

  initial begin
    for (int unsigned i = 0; i < (1 << IDX_W); i++) begin
      mem[i] = '0;
    end
  end

  logic [ADDR_W-1:0] rd_addr_q;
  logic [8:0]        rd_cnt_q;
  logic              rvalid_q;

  logic [ADDR_W-1:0] wr_addr_q;
  logic [8:0]        wr_cnt_q;
  logic [1:0]        wr_state_q;
  logic              bvalid_q;
  logic [DATA_W-1:0] merged;

  assign arready = !rvalid_q;
  assign rdata   = mem[rd_addr_q[ADDR_W-1:3]];
  assign rvalid  = rvalid_q;
  assign rlast   = rvalid_q && (rd_cnt_q == 9'd0);

  assign awready = (wr_state_q == 2'd0);
  assign wready  = (wr_state_q == 2'd1);
  assign bvalid  = bvalid_q;

  assign obs_data = mem[obs_addr[ADDR_W-1:3]];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_addr_q <= '0;
      rd_cnt_q  <= '0;
      rvalid_q  <= 1'b0;
    end else begin
      if (arready && arvalid) begin
        rd_addr_q <= araddr;
        rd_cnt_q  <= {1'b0, arlen};
        rvalid_q  <= 1'b1;
      end else if (rvalid_q && rready) begin
        if (rd_cnt_q == 9'd0) begin
          rvalid_q <= 1'b0;
        end else begin
          rd_addr_q <= rd_addr_q + ADDR_W'(DATA_W / 8);
          rd_cnt_q  <= rd_cnt_q - 9'd1;
        end
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wr_addr_q  <= '0;
      wr_cnt_q   <= '0;
      wr_state_q <= 2'd0;
      bvalid_q   <= 1'b0;
    end else begin
      if (init_we) begin
        mem[init_addr[ADDR_W-1:3]] <= init_data;
      end

      case (wr_state_q)
        2'd0: begin
          if (awvalid) begin
            wr_addr_q  <= awaddr;
            wr_cnt_q   <= {1'b0, awlen};
            wr_state_q <= 2'd1;
          end
        end
        2'd1: begin
          if (wvalid) begin
            merged = mem[wr_addr_q[ADDR_W-1:3]];
            for (int unsigned b = 0; b < DATA_W/8; b++) begin
              if (wstrb[b]) begin
                merged[b*8 +: 8] = wdata[b*8 +: 8];
              end
            end
            mem[wr_addr_q[ADDR_W-1:3]] <= merged;
            wr_addr_q <= wr_addr_q + ADDR_W'(DATA_W / 8);
            if (wlast) begin
              wr_state_q <= 2'd2;
              bvalid_q   <= 1'b1;
            end else begin
              wr_cnt_q <= wr_cnt_q - 9'd1;
            end
          end
        end
        2'd2: begin
          if (bready) begin
            bvalid_q   <= 1'b0;
            wr_state_q <= 2'd0;
          end
        end
        default: begin
          wr_state_q <= 2'd0;
        end
      endcase
    end
  end

endmodule

`default_nettype wire
