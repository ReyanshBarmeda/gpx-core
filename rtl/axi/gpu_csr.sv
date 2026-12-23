`timescale 1ns/1ps

// GPU control and status registers. Starts DMA and the command ring,
// configures framebuffer/scanout, and aggregates fence, fault, draw,
// event, and underrun status for the host.

`default_nettype none

module gpu_csr (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [11:0] s_awaddr,
  input  logic        s_awvalid,
  output logic        s_awready,
  input  logic [31:0] s_wdata,
  input  logic [3:0]  s_wstrb,
  input  logic        s_wvalid,
  output logic        s_wready,
  output logic [1:0]  s_bresp,
  output logic        s_bvalid,
  input  logic        s_bready,
  input  logic [11:0] s_araddr,
  input  logic        s_arvalid,
  output logic        s_arready,
  output logic [31:0] s_rdata,
  output logic [1:0]  s_rresp,
  output logic        s_rvalid,
  input  logic        s_rready,
  output logic        o_dma_start,
  output logic [31:0] o_dma_src,
  output logic [31:0] o_dma_dst,
  output logic [31:0] o_dma_len,
  input  logic        i_dma_busy,
  input  logic        i_dma_done,
  output logic [31:0] o_fb_base,
  output logic [31:0] o_fb_stride,
  output logic [31:0] o_cmd_base,
  output logic [31:0] o_cmd_size,
  output logic [31:0] o_cmd_wptr,
  output logic        o_soft_reset,
  output logic        o_disp_en,
  input  logic        i_disp_underrun,
  input  logic [31:0] i_cmd_rptr,
  input  logic [31:0] i_fence_seq,
  input  logic        i_eng_busy,
  input  logic        i_eng_fault,
  input  logic [31:0] i_fault_info,
  input  logic [31:0] i_eng_draws,
  input  logic [31:0] i_eng_tag,
  input  logic        i_clear,
  input  logic        i_present,
  input  logic [31:0] i_present_buf,
  output logic [31:0] o_scan_base,
  output logic        o_irq
);

  import gpu_pkg::*;

  logic             wr_en;
  logic [11:0]      wr_addr;
  logic [31:0]      wr_data;
  logic [3:0]       wr_strb;
  logic [11:0]      rd_addr;
  logic [31:0]      rd_data;

  logic [31:0]      ctrl_q;
  logic [31:0]      src_q;
  logic [31:0]      dst_q;
  logic [31:0]      len_q;
  logic [31:0]      fb_base_q;
  logic [31:0]      fb_stride_q;
  logic [31:0]      scan_base_q;
  logic             scan_valid_q;
  logic [31:0]      cmd_base_q;
  logic [31:0]      cmd_size_q;
  logic [31:0]      cmd_wptr_q;
  logic [31:0]      pub_wptr_q;
  logic             doorbell_q;
  logic             eng_busy;
  logic             done_q;
  logic             irq_q;
  logic             go_q;
  logic             soft_rst_q;
  logic             clear_seen_q;
  logic             present_seen_q;

  axi_lite_slave #(
    .ADDR_W(12),
    .DATA_W(32)
  ) u_axi (
    .clk(clk),
    .rst_n(rst_n),
    .s_awaddr(s_awaddr),
    .s_awvalid(s_awvalid),
    .s_awready(s_awready),
    .s_wdata(s_wdata),
    .s_wstrb(s_wstrb),
    .s_wvalid(s_wvalid),
    .s_wready(s_wready),
    .s_bresp(s_bresp),
    .s_bvalid(s_bvalid),
    .s_bready(s_bready),
    .s_araddr(s_araddr),
    .s_arvalid(s_arvalid),
    .s_arready(s_arready),
    .s_rdata(s_rdata),
    .s_rresp(s_rresp),
    .s_rvalid(s_rvalid),
    .s_rready(s_rready),
    .o_wr_en(wr_en),
    .o_wr_addr(wr_addr),
    .o_wr_data(wr_data),
    .o_wr_strb(wr_strb),
    .o_rd_addr(rd_addr),
    .i_rd_data(rd_data)
  );

  always_comb begin
    case (rd_addr)
      CSR_CTRL:    rd_data = ctrl_q;
      CSR_STATUS:  rd_data = {29'b0, i_disp_underrun, done_q, i_dma_busy};
      CSR_DMA_SRC: rd_data = src_q;
      CSR_DMA_DST: rd_data = dst_q;
      CSR_DMA_LEN: rd_data = len_q;
      CSR_DMA_GO:  rd_data = {31'b0, go_q};
      CSR_IRQ:     rd_data = {31'b0, irq_q};
      CSR_FB_BASE: rd_data = fb_base_q;
      CSR_STRIDE:  rd_data = fb_stride_q;
      CSR_CMD_BASE:   rd_data = cmd_base_q;
      CSR_CMD_SIZE:   rd_data = cmd_size_q;
      CSR_CMD_WPTR:   rd_data = cmd_wptr_q;
      CSR_CMD_RPTR:   rd_data = i_cmd_rptr;
      CSR_DOORBELL:   rd_data = {31'b0, doorbell_q};
      CSR_FENCE_SEQ:  rd_data = i_fence_seq;
      CSR_ENG_STATUS: rd_data = {30'b0, i_eng_fault, eng_busy};
      CSR_FAULT_INFO: rd_data = i_fault_info;
      CSR_DRAWS:      rd_data = i_eng_draws;
      CSR_LAST_TAG:   rd_data = i_eng_tag;
      CSR_EVENTS:     rd_data = {30'b0, present_seen_q, clear_seen_q};
      CSR_SCAN_BASE:  rd_data = scan_base_q;
      CSR_ID:      rd_data = GPU_ID;
      default:     rd_data = 32'h0;
    endcase
  end

  assign o_dma_start = go_q;
  assign o_dma_src   = src_q;
  assign o_dma_dst   = dst_q;
  assign o_dma_len   = len_q;
  assign o_fb_base   = fb_base_q;
  assign o_fb_stride = fb_stride_q;
  assign o_scan_base = scan_valid_q ? scan_base_q : fb_base_q;
  assign o_cmd_base  = cmd_base_q;
  assign o_cmd_size  = cmd_size_q;
  assign o_cmd_wptr  = pub_wptr_q;
  assign o_soft_reset = soft_rst_q;
  assign o_disp_en   = ctrl_q[0];
  assign eng_busy    = i_eng_busy | (pub_wptr_q != i_cmd_rptr);
  assign o_irq       = irq_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ctrl_q  <= '0;
      src_q   <= '0;
      dst_q   <= '0;
      len_q   <= '0;
      fb_base_q <= '0;
      fb_stride_q <= '0;
      scan_base_q <= '0;
      scan_valid_q <= 1'b0;
      cmd_base_q <= '0;
      cmd_size_q <= '0;
      cmd_wptr_q <= '0;
      pub_wptr_q <= '0;
      doorbell_q <= 1'b0;
      done_q  <= 1'b0;
      irq_q   <= 1'b0;
      go_q    <= 1'b0;
      soft_rst_q <= 1'b0;
      clear_seen_q <= 1'b0;
      present_seen_q <= 1'b0;
    end else begin
      go_q <= 1'b0;
      doorbell_q <= 1'b0;
      soft_rst_q <= 1'b0;

      if (wr_en) begin
        case (wr_addr)
          CSR_CTRL: begin
            ctrl_q <= byte_merge(ctrl_q, wr_data, wr_strb) & 32'h0000_0001;
            if (wr_strb[0] && wr_data[CTRL_SOFT_RESET]) begin
              done_q <= 1'b0;
              irq_q  <= 1'b0;
              doorbell_q <= 1'b0;
              soft_rst_q <= 1'b1;
            end
          end
          CSR_DMA_SRC: src_q <= byte_merge(src_q, wr_data, wr_strb);
          CSR_DMA_DST: dst_q <= byte_merge(dst_q, wr_data, wr_strb);
          CSR_DMA_LEN: len_q <= byte_merge(len_q, wr_data, wr_strb);
          CSR_FB_BASE: fb_base_q <= byte_merge(fb_base_q, wr_data, wr_strb);
          CSR_STRIDE:  fb_stride_q <= byte_merge(fb_stride_q, wr_data, wr_strb);
          CSR_CMD_BASE: cmd_base_q <= byte_merge(cmd_base_q, wr_data, wr_strb);
          CSR_CMD_SIZE: cmd_size_q <= byte_merge(cmd_size_q, wr_data, wr_strb);
          CSR_CMD_WPTR: cmd_wptr_q <= byte_merge(cmd_wptr_q, wr_data, wr_strb);
          CSR_DOORBELL: begin
            if (wr_strb[0]) begin
              doorbell_q <= 1'b1;
              pub_wptr_q <= cmd_wptr_q;
            end
          end
          CSR_DMA_GO: begin
            if (wr_strb[0] && wr_data[0]) begin
              go_q   <= 1'b1;
              done_q <= 1'b0;
            end
          end
          CSR_IRQ: begin
            if (wr_strb[0] && wr_data[0]) begin
              irq_q <= 1'b0;
            end
          end
          CSR_EVENTS: begin
            if (wr_strb[0]) begin
              if (wr_data[0]) begin
                clear_seen_q <= 1'b0;
              end
              if (wr_data[1]) begin
                present_seen_q <= 1'b0;
              end
            end
          end
          default: begin
          end
        endcase
      end

      if (i_clear) begin
        clear_seen_q <= 1'b1;
      end

      if (i_present) begin
        present_seen_q <= 1'b1;
        // Present only moves scanout. FB_BASE stays the draw target.
        scan_base_q <= (i_present_buf != 32'h0) ? i_present_buf : fb_base_q;
        scan_valid_q <= 1'b1;
      end

      if (i_dma_done) begin
        done_q <= 1'b1;
        irq_q  <= 1'b1;
      end
    end
  end

endmodule

`default_nettype wire
