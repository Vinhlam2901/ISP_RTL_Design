module tb_uart_baud;
  timeunit 1ns;
  timeprecision 100ps;

  localparam int DEFAULT_INTERVALS [0:15] = '{1, 2, 1, 2, 1, 2, 1, 2, 2, 1, 2, 1, 2, 1, 2, 2};

  logic       clk = 1'b0;
  logic       rst_n = 1'b0;
  logic       sample_default, sample_fraction, sample_integer;
  logic       tx_valid = 1'b0;
  logic       tx_ready, tx_done, txd;
  logic       rx_valid, rx_ready = 1'b0;
  logic       rx_framing_err, rx_overrun;
  logic [7:0] rx_data;

  always #10ns clk = ~clk;

  // Check the exact sample spacing of the first DE10-Standard build.
  uart_baud u_default (
    .i_clk       (clk),
    .ni_rst      (rst_n),
    .o_sample_en (sample_default)
  );

  // A quarter clock adds one extra cycle on every fourth sample interval.
  uart_baud #(
    .PARA_DIV_INT (16'd6),
    .PARA_FRT     (8'h40)
  ) u_fraction (
    .i_clk       (clk),
    .ni_rst      (rst_n),
    .o_sample_en (sample_fraction)
  );

  // A zero fractional parameter produces a fixed-length sample interval.
  uart_baud #(
    .PARA_DIV_INT (16'd6),
    .PARA_FRT     (8'h00)
  ) u_integer (
    .i_clk       (clk),
    .ni_rst      (rst_n),
    .o_sample_en (sample_integer)
  );

  // Build a second UART for nominal 921600 baud and check both serial paths.
  uart #(
    .PARA_DIV_INT (16'd3),
    .PARA_FRT     (8'h64)
  ) u_alt_uart (
    .i_clk            (clk),
    .ni_rst           (rst_n),
    .i_rxd            (txd),
    .o_txd            (txd),
    .i_tx_data        (8'hB6),
    .i_tx_valid       (tx_valid),
    .o_tx_ready       (tx_ready),
    .o_tx_byte_done   (tx_done),
    .o_rx_data        (rx_data),
    .o_rx_valid       (rx_valid),
    .i_rx_ready       (rx_ready),
    .o_rx_framing_err (rx_framing_err),
    .o_rx_overrun     (rx_overrun),
    .o_rx_full        ()
  );

  initial begin : p_test
    time tx_start;
    repeat (3) @(negedge clk);
    rst_n = 1'b1;

    // Observe the first 50 clocks after reset, including the starting phase.
    for (int n = 1, tick = 0, next_tick = 1; n <= 50; n++) begin
      @(posedge clk);
      if (sample_default !== (n == next_tick)) $fatal(1, "Default tick at clock %0d", n);
      if (sample_default) begin
        tick++;
        next_tick += DEFAULT_INTERVALS[tick % 16];
      end
      if (sample_fraction !== ((n % 25 == 6) || (n % 25 == 12) ||
                              (n % 25 == 18) || (n % 25 == 0))) begin
        $fatal(1, "Fractional tick at clock %0d", n);
      end
      if (sample_integer !== (n % 6 == 0)) $fatal(1, "Integer tick at clock %0d", n);
    end

    @(negedge clk);
    tx_valid = 1'b1;
    do @(posedge clk); while (!tx_ready);
    tx_start = $time;
    @(negedge clk);
    tx_valid = 1'b0;
    @(posedge tx_done);
    if (($time - tx_start) != 10860ns) $fatal(1, "Alternate TX period was not 543 clocks");
    if (!rx_valid || (rx_data !== 8'hB6) || rx_framing_err || rx_overrun) begin
      $fatal(1, "Alternate baud loopback failed");
    end
    @(negedge clk);
    rx_ready = 1'b1;
    @(negedge clk);
    if (rx_valid) $fatal(1, "Stream did not consume the loopback byte");

    $display("PASS: fixed baud parameters, fractional and integer RX ticks, alternate-rate loopback");
    $finish;
  end

  initial begin : p_timeout
    #50us;
    $fatal(1, "UART baud test timed out");
  end
endmodule
