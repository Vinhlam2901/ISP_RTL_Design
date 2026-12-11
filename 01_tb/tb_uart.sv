module tb_uart;
  timeunit 1ns;
  timeprecision 100ps;

  logic       clk = 1'b0;
  logic       rst_n = 1'b0;
  logic       serial_rx = 1'b1;
  logic       loopback = 1'b0;
  logic       tx_valid = 1'b0;
  logic [7:0] tx_data = '0;
  logic       rx_ready = 1'b0;
  logic       txd, tx_ready, tx_done;
  logic       rx_valid, rx_full, framing_err, overrun;
  logic [7:0] rx_data;
  logic       unit_rst_n = 1'b0;
  logic       unit_rxd = 1'b1;
  logic       unit_sample_en = 1'b0;
  int         framing_count = 0;
  int         overrun_count = 0;

  always #10ns clk = ~clk;

  uart dut (
    .i_clk            (clk),
    .ni_rst           (rst_n),
    .i_rxd            (loopback ? txd : serial_rx),
    .o_txd            (txd),
    .i_tx_data        (tx_data),
    .i_tx_valid       (tx_valid),
    .o_tx_ready       (tx_ready),
    .o_tx_byte_done   (tx_done),
    .o_rx_data        (rx_data),
    .o_rx_valid       (rx_valid),
    .i_rx_ready       (rx_ready),
    .o_rx_framing_err (framing_err),
    .o_rx_overrun     (overrun),
    .o_rx_full        (rx_full)
  );

  // Manual sample enables make RX boundary and glitch cases deterministic.
  uart_rx unit_rx (
    .i_clk         (clk),
    .ni_rst        (unit_rst_n),
    .i_rxd         (unit_rxd),
    .i_sample_en   (unit_sample_en),
    .o_data        (),
    .o_push        (),
    .o_framing_err ()
  );

  // Count every reported RX error so that spurious or repeated pulses fail.
  always @(posedge clk) begin : p_error_counts
    if (rst_n) begin
      if (framing_err) framing_count++;
      if (overrun)    overrun_count++;
    end
  end

  task automatic send_tx(input logic [7:0] value);
    @(negedge clk);
    tx_data  = value;
    tx_valid = 1'b1;
    do @(posedge clk); while (!tx_ready);
  endtask

  task automatic take_rx(input logic [7:0] expected);
    do @(posedge clk); while (!rx_valid);
    if (!rx_ready || (rx_data !== expected)) begin
      $fatal(1, "RX expected %02h, got %02h", expected, rx_data);
    end
  endtask

  task automatic serial_byte(input logic [7:0] value, input logic stop, input time bit_time);
    serial_rx = 1'b0;
    #(bit_time);
    for (int bit_idx = 0; bit_idx < 8; bit_idx++) begin
      serial_rx = value[bit_idx];
      #(bit_time);
    end
    serial_rx = stop;
    #(bit_time);
  endtask

  task automatic unit_tick(input logic level);
    @(negedge clk);
    unit_rxd = level;
    repeat (3) @(negedge clk);
    unit_sample_en = 1'b1;
    @(negedge clk);
    unit_sample_en = 1'b0;
  endtask

  task automatic unit_start;
    @(negedge clk);
    unit_rst_n = 1'b0;
    unit_rxd   = 1'b1;
    @(negedge clk);
    unit_rst_n = 1'b1;
    unit_tick(1'b0);
    unit_tick(1'b0);
    if (unit_rx.reg_state != unit_rx.ST_START || unit_rx.reg_phase != 4'd2) begin
      $fatal(1, "Start edge did not establish phase 1 on confirmation");
    end
  endtask

  task automatic unit_seek(input logic [3:0] phase, input logic level);
    while (unit_rx.reg_phase != phase) unit_tick(level);
  endtask

  task automatic check_resync(input logic [3:0] edge_phase);
    unit_start();
    if ((edge_phase == 4'd1) || (edge_phase == 4'd2)) begin
      while (unit_rx.reg_state != unit_rx.ST_DATA) unit_tick(1'b0);
    end
    unit_seek(edge_phase, 1'b0);
    unit_tick(1'b1);
    unit_tick(1'b1);
    if ((unit_rx.reg_state != unit_rx.ST_DATA) || (unit_rx.reg_phase != 4'd2) ||
        (unit_rx.reg_bit_idx != 3'd0) || !unit_rx.reg_resync_locked) begin
      $fatal(1, "Rising resync failed at candidate phase %0d", edge_phase);
    end

    // A second stable transition during the same bit leaves the phase alone.
    unit_tick(1'b0);
    unit_tick(1'b0);
    if ((unit_rx.reg_phase != 4'd4) || !unit_rx.reg_resync_locked) begin
      $fatal(1, "Resync lock released before the center vote");
    end
    unit_seek(4'd10, 1'b0);
    if (unit_rx.reg_resync_locked || (unit_rx.reg_bit_idx != 3'd0)) begin
      $fatal(1, "Vote did not unlock resync or advanced the bit index early");
    end
  endtask

  initial begin : p_test
    int tick_count;
    time last_done;
    logic [9:0] expected_frame;

    repeat (3) @(negedge clk);
    rst_n = 1'b1;

    // Each nominal 25-clock group must produce exactly 16 RX enables.
    repeat (4) begin
      tick_count = 0;
      repeat (25) begin
        @(posedge clk);
        if (dut.w_sample_en) tick_count++;
      end
      if (tick_count != 16) $fatal(1, "Fractional tick count: %0d", tick_count);
    end

    // Check TX independently at the wire so matching TX/RX bit-order bugs fail.
    expected_frame = {1'b1, 8'hA3, 1'b0};
    fork
      begin
        send_tx(8'hA3);
        @(negedge clk);
        tx_valid = 1'b0;
      end
      begin
        @(negedge txd);
        repeat (12) @(negedge clk);
        for (int n = 0; n < 10; n++) begin
          if (txd !== expected_frame[n]) $fatal(1, "TX wire bit %0d", n);
          repeat (25) @(negedge clk);
        end
        if (!txd || !tx_ready) $fatal(1, "TX idle after one byte");
      end
    join

    // Check all data values in consecutive characters at the nominal bit rate.
    @(negedge clk);
    loopback = 1'b1;
    rx_ready = 1'b1;
    fork
      begin
        for (int n = 0; n < 256; n++) send_tx(8'(n));
        @(negedge clk);
        tx_valid = 1'b0;
      end
      begin
        for (int n = 0; n < 256; n++) take_rx(8'(n));
      end
      begin
        last_done = 0;
        repeat (256) begin
          do @(posedge clk); while (!tx_done);
          if ((last_done != 0) && ($time - last_done != 5000ns)) begin
            $fatal(1, "Bubble in consecutive TX characters");
          end
          last_done = $time;
        end
      end
    join
    @(negedge clk);
    if (!txd || framing_count != 0 || overrun_count != 0) $fatal(1, "Loopback errors");
    loopback = 1'b0;
    rx_ready = 1'b0;

    // Receive a bad stop, stay low, then re-arm on a high level and retry.
    serial_byte(8'hA6, 1'b0, 500ns);
    #1000ns;
    if ((framing_count != 1) || rx_valid) $fatal(1, "Framing error was not isolated");
    serial_rx = 1'b1;
    #500ns;
    serial_byte(8'h3C, 1'b1, 500ns);
    @(negedge clk);
    rx_ready = 1'b1;
    take_rx(8'h3C);
    @(negedge clk);
    rx_ready = 1'b0;

    // Hold all 16 bytes, then reject a new byte both with and without a pop.
    for (int n = 0; n < 16; n++) serial_byte(8'(n), 1'b1, 500ns);
    if (!rx_full || !rx_valid || (rx_data != 8'h00)) $fatal(1, "FIFO full/show-ahead");
    serial_byte(8'hFF, 1'b1, 500ns);
    if ((overrun_count != 1) || !rx_full) $fatal(1, "FIFO full overrun");
    fork
      serial_byte(8'hEE, 1'b1, 500ns);
      begin
        do @(negedge clk); while (!dut.w_rx_push);
        rx_ready = 1'b1;
        take_rx(8'h00);
        @(negedge clk);
        rx_ready = 1'b0;
      end
    join
    if ((overrun_count != 2) || rx_full) $fatal(1, "FIFO simultaneous full push and pop");
    serial_byte(8'hA5, 1'b1, 500ns);
    @(negedge clk);
    rx_ready = 1'b1;
    for (int n = 1; n < 16; n++) take_rx(8'(n));
    take_rx(8'hA5);
    @(negedge clk);
    if (rx_valid) $fatal(1, "FIFO failed to drain");
    rx_ready = 1'b0;

    // Sample independent serial traffic with shorter and longer bit periods.
    @(negedge clk);
    rx_ready = 1'b1;
    fork
      begin
        #7ns;
        serial_byte(8'h55, 1'b1, 490ns);
        serial_byte(8'h00, 1'b1, 490ns);
        #500ns;
        serial_byte(8'hAA, 1'b1, 510ns);
        serial_byte(8'hFF, 1'b1, 510ns);
      end
      begin
        take_rx(8'h55);
        take_rx(8'h00);
        take_rx(8'hAA);
        take_rx(8'hFF);
      end
    join
    if ((framing_count != 1) || (overrun_count != 2)) $fatal(1, "Unexpected errors at offset bit periods");

    check_resync(4'd14);
    check_resync(4'd15);
    check_resync(4'd0);
    check_resync(4'd1);
    check_resync(4'd2);

    // A falling edge at the next data boundary advances exactly once.
    unit_start();
    unit_seek(4'd0, 1'b0);
    unit_tick(1'b1);
    unit_tick(1'b1);
    unit_seek(4'd14, 1'b1);
    unit_tick(1'b0);
    unit_tick(1'b0);
    if ((unit_rx.reg_bit_idx != 3'd1) || (unit_rx.reg_phase != 4'd2)) begin
      $fatal(1, "Falling resync did not advance to the next data bit");
    end

    // Reject a glitch starting before the window and returning inside it.
    unit_start();
    unit_seek(4'd13, 1'b0);
    unit_tick(1'b1);
    unit_tick(1'b0);
    unit_tick(1'b0);
    if ((unit_rx.reg_phase != 4'd0) || unit_rx.reg_resync_locked) $fatal(1, "Glitch changed phase");

    // Reject a falling glitch that starts at phase 2 and returns at phase 3.
    unit_start();
    unit_seek(4'd0, 1'b0);
    unit_tick(1'b1);
    unit_tick(1'b1);
    unit_seek(4'd2, 1'b1);
    // First finish DATA[0], then get to DATA[1] with the line still high.
    while (unit_rx.reg_bit_idx == 3'd0) unit_tick(1'b1);
    unit_seek(4'd2, 1'b1);
    unit_tick(1'b0);
    unit_tick(1'b1);
    if ((unit_rx.reg_phase != 4'd4) || unit_rx.reg_resync_locked) $fatal(1, "Falling glitch changed phase");

    // A single bad center sample cannot change the majority result.
    unit_start();
    while (unit_rx.reg_state != unit_rx.ST_DATA) unit_tick(1'b0);
    unit_seek(4'd7, 1'b0);
    unit_tick(1'b1);
    unit_tick(1'b0);
    unit_tick(1'b1);
    if (unit_rx.reg_data[7] !== 1'b1) $fatal(1, "Center majority vote failed");

    // Reject a one-tick idle pulse and a qualified edge with an invalid start vote.
    @(negedge clk);
    unit_rst_n = 1'b0;
    @(negedge clk);
    unit_rst_n = 1'b1;
    unit_tick(1'b0);
    unit_tick(1'b1);
    if (unit_rx.reg_state != unit_rx.ST_IDLE) $fatal(1, "Idle glitch started a frame");
    unit_tick(1'b0);
    unit_tick(1'b0);
    repeat (8) unit_tick(1'b1);
    if (unit_rx.reg_state != unit_rx.ST_IDLE) $fatal(1, "Bad start vote started DATA");

    // Reset during TX with a byte still queued in RX. Idle and empty must return.
    @(negedge clk);
    rx_ready = 1'b0;
    serial_byte(8'h81, 1'b1, 500ns);
    if (!rx_valid) $fatal(1, "Reset test FIFO setup failed");
    send_tx(8'h00);
    @(negedge clk);
    rst_n    = 1'b0;
    tx_valid = 1'b0;
    #1ns;
    if (!txd || rx_valid || tx_ready || tx_done) $fatal(1, "Reset during TX");
    @(negedge clk);
    rst_n = 1'b1;
    #500ns;
    serial_byte(8'hC7, 1'b1, 500ns);
    @(negedge clk);
    rx_ready = 1'b1;
    take_rx(8'hC7);

    $display("PASS: UART tick, 256 back-to-back bytes, framing, FIFO, resync, and reset");
    $finish;
  end

  initial begin : p_timeout
    #2ms;
    $fatal(1, "UART test timed out");
  end
endmodule
