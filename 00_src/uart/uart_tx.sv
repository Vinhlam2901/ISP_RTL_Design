module uart_tx #(
  parameter logic [23:0] PARA_DIVISOR_Q8 = 24'h000190
) (
  input  logic        i_clk,
  input  logic        ni_rst,
  input  logic [7:0]  i_data,
  input  logic        i_valid,
  output logic        o_ready,
  output logic        o_txd,
  output logic        o_byte_done
);

  logic [9:0]  reg_shift;
  logic [23:0] reg_phase;
  logic [3:0]  reg_bit_idx;
  logic        reg_busy;
  logic [24:0] w_sum;
  logic [24:0] w_wrap;
  logic        w_bit_end;
  logic        w_stop_end;

  // The TX bit period is 16 times the RX sample period. Adding 16 per core
  // clock gives a 25-clock bit with the default scaled divisor of 400.
  assign w_sum      = {1'b0, reg_phase} + 25'd16;
  assign w_wrap     = w_sum - {1'b0, PARA_DIVISOR_Q8};
  assign w_bit_end  = reg_busy && (w_sum >= {1'b0, PARA_DIVISOR_Q8});
  assign w_stop_end = w_bit_end && (reg_bit_idx == 4'd9);
  assign o_ready    = ni_rst && (!reg_busy || w_stop_end);
  assign o_txd      = reg_shift[0];

  // Load start, eight data bits, and stop together. A byte can start while idle
  // or at the end of stop. Keep the remainder across consecutive bits/bytes.
  always_ff @(posedge i_clk or negedge ni_rst) begin : p_ff_serialize
    if (!ni_rst) begin
      reg_shift   <= '1;
      reg_phase   <= '0;
      reg_bit_idx <= '0;
      reg_busy    <= 1'b0;
      o_byte_done <= 1'b0;
    end else begin
      o_byte_done <= w_stop_end;
      if (i_valid && o_ready) begin
        reg_shift   <= {1'b1, i_data, 1'b0};
        reg_phase   <= w_stop_end ? w_wrap[23:0] : '0;
        reg_bit_idx <= '0;
        reg_busy    <= 1'b1;
      end else if (w_stop_end) begin
        reg_busy <= 1'b0;
      end else if (w_bit_end) begin
        reg_shift   <= {1'b1, reg_shift[9:1]};
        reg_phase   <= w_wrap[23:0];
        reg_bit_idx <= reg_bit_idx + 1'b1;
      end else if (reg_busy) begin
        reg_phase <= w_sum[23:0];
      end
    end
  end

endmodule
