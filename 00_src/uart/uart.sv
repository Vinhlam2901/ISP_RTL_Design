// UART byte bridge with 8N1 framing. The default build uses 2 Mbaud at 50 MHz.
module uart #(
  parameter logic [15:0] PARA_DIV_INT = 16'd1,
  parameter logic [7:0]  PARA_FRT     = 8'h90
) (
  input  logic       i_clk,
  input  logic       ni_rst,

  input  logic       i_rxd,
  output logic       o_txd,

  // The serializer accepts a byte when TX valid and ready are both high.
  // TX byte done marks the end of the stop bit for that byte.
  input  logic [7:0] i_tx_data,
  input  logic       i_tx_valid,
  output logic       o_tx_ready,
  output logic       o_tx_byte_done,

  // The receive FIFO exposes its oldest byte while RX valid is high.
  // The controller pops that byte with RX ready and uses full to start RAM writes.
  output logic [7:0] o_rx_data,
  output logic       o_rx_valid,
  input  logic       i_rx_ready,
  output logic       o_rx_framing_err,
  output logic       o_rx_overrun,
  output logic       o_rx_full
);

  logic       w_sample_en;
  logic       w_rx_push;
  logic [7:0] w_rx_byte;

  // Generate the fractional 16x receive enable in the core clock domain.
  uart_baud #(
    .PARA_DIV_INT (PARA_DIV_INT),
    .PARA_FRT     (PARA_FRT)
  ) u_baud (
    .i_clk       (i_clk),
    .ni_rst      (ni_rst),
    .o_sample_en (w_sample_en)
  );

  // Convert each accepted TX byte into an 8N1 character on the serial pin.
  uart_tx #(
    .PARA_DIVISOR_Q8 ({PARA_DIV_INT, PARA_FRT})
  ) u_tx (
    .i_clk       (i_clk),
    .ni_rst      (ni_rst),
    .i_data      (i_tx_data),
    .i_valid     (i_tx_valid),
    .o_ready     (o_tx_ready),
    .o_txd       (o_txd),
    .o_byte_done (o_tx_byte_done)
  );

  // Decode the synchronized serial stream. Push a byte only on a valid stop vote.
  uart_rx u_rx (
    .i_clk         (i_clk),
    .ni_rst        (ni_rst),
    .i_rxd         (i_rxd),
    .i_sample_en   (w_sample_en),
    .o_data        (w_rx_byte),
    .o_push        (w_rx_push),
    .o_framing_err (o_rx_framing_err)
  );

  // Buffer received bytes independently of RAM write timing.
  uart_rx_fifo u_rx_fifo (
    .i_clk     (i_clk),
    .ni_rst    (ni_rst),
    .i_data    (w_rx_byte),
    .i_push    (w_rx_push),
    .i_ready   (i_rx_ready),
    .o_data    (o_rx_data),
    .o_valid   (o_rx_valid),
    .o_full    (o_rx_full),
    .o_overrun (o_rx_overrun)
  );

endmodule
