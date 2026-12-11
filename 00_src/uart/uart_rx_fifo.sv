module uart_rx_fifo (
  input  logic       i_clk,
  input  logic       ni_rst,
  input  logic [7:0] i_data,
  input  logic       i_push,
  input  logic       i_ready,
  output logic [7:0] o_data,
  output logic       o_valid,
  output logic       o_full,
  output logic       o_overrun
);

  logic [7:0] memory [0:15];
  logic [3:0] reg_wr_ptr;
  logic [3:0] reg_rd_ptr;
  logic [4:0] reg_count;
  logic       w_push;
  logic       w_pop;

  // Show-ahead output lets a RAM write consume the head on the same edge as
  // the pop. A full FIFO rejects a push even when a pop occurs on that edge.
  assign o_full  = (reg_count == 5'd16);
  assign o_valid = (reg_count != 5'd0);
  assign o_data  = memory[reg_rd_ptr];
  assign w_push  = ni_rst && i_push && !o_full;
  assign w_pop   = ni_rst && i_ready && o_valid;

  // Reset the pointers and occupancy to invalidate the stored bytes. Pointers
  // wrap naturally at 16. A simultaneous accepted push and pop keeps occupancy.
  always_ff @(posedge i_clk or negedge ni_rst) begin : p_ff_queue
    if (!ni_rst) begin
      reg_wr_ptr <= '0;
      reg_rd_ptr <= '0;
      reg_count  <= '0;
      o_overrun  <= 1'b0;
    end else begin
      o_overrun <= i_push && o_full;
      if (w_push) begin
        reg_wr_ptr <= reg_wr_ptr + 1'b1;
      end
      if (w_pop) begin
        reg_rd_ptr <= reg_rd_ptr + 1'b1;
      end
      case ({w_push, w_pop})
        2'b10: reg_count <= reg_count + 1'b1;
        2'b01: reg_count <= reg_count - 1'b1;
        default: ;
      endcase
    end
  end

  // Write only accepted bytes. The contents are meaningful while valid is high.
  always_ff @(posedge i_clk) begin : p_ff_storage
    if (w_push) begin
      memory[reg_wr_ptr] <= i_data;
    end
  end

endmodule
