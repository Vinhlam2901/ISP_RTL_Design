module uart_baud #(
  parameter logic [15:0] PARA_DIV_INT = 16'd1,
  parameter logic [7:0]  PARA_FRT     = 8'h90
) (
  input  logic i_clk,
  input  logic ni_rst,
  output logic o_sample_en
);

  logic [15:0] reg_clk_cnt;
  logic [7:0]  reg_frac;
  logic [8:0]  w_frac_sum;
  logic [16:0] w_last_clk;

  // Predict the FRT addition for this sample interval. A carry extends the
  // interval from N to N+1 clocks, where N is the integer divisor parameter.
  // The clock counter starts at zero, so the last count is N-1 or N.
  assign w_frac_sum  = {1'b0, reg_frac} + {1'b0, PARA_FRT};
  assign w_last_clk  = {1'b0, PARA_DIV_INT} - (w_frac_sum[8] ? 17'd0 : 17'd1);
  assign o_sample_en = ni_rst && ({1'b0, reg_clk_cnt} == w_last_clk);

  // Count core clocks between samples. Keep the lower eight bits of the FRT
  // sum on each sample edge and start the next interval at clock count zero.
  always_ff @(posedge i_clk or negedge ni_rst) begin : p_ff_sample_interval
    if (!ni_rst) begin
      reg_clk_cnt <= '0;
      reg_frac    <= '0;
    end else if (o_sample_en) begin
      reg_clk_cnt <= '0;
      reg_frac    <= w_frac_sum[7:0];
    end else begin
      reg_clk_cnt <= reg_clk_cnt + 1'b1;
    end
  end

endmodule
