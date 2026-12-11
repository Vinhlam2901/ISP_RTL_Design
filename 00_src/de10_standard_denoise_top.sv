// Board entry point for the 50 MHz UART and denoise datapath.
// Image data flows from UART RX through input RAM and denoise to output RAM and UART TX.
module de10_standard_denoise_top #(
  parameter logic [15:0] PARA_UART_DIV_INT = 16'd1,
  parameter logic [7:0]  PARA_UART_FRT     = 8'h90
) (
  input  logic CLOCK_50,
  input  logic KEY0,
  input  logic UART_RXD,
  output logic UART_TXD,
  output logic LEDR0
);

  // One address selects one 8-bit pixel. Sixteen address bits cover 256 x 256 pixels.
  localparam int LPARA_RAM_ADDR_WIDTH = 16;

  (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *)
  logic [1:0] reg_rst_sync;
  logic       w_rst_n;
  logic       w_frame_done;
  logic       reg_frame_done_led;
  logic       reg_pix_in_valid;
  logic       w_pix_out_valid;
  logic       w_ram_in_rd;
  logic       w_ram_in_wr;
  logic       w_ram_out_rd;
  logic       w_ram_out_wr;
  logic       w_ram_out_write;
  logic [7:0] w_rx_data;
  logic [7:0] w_pix_in;
  logic [7:0] w_pix_out;
  logic [7:0] w_tx_data;

  // Pressing KEY0 clears both synchronizer stages immediately.
  // Releasing KEY0 shifts a 1 through two stages before UART and denoise resume.
  always_ff @(posedge CLOCK_50 or negedge KEY0) begin : p_ff_reset_sync
    if (!KEY0) begin
      reg_rst_sync <= 2'b00;
    end else begin
      reg_rst_sync <= {reg_rst_sync[0], 1'b1};
    end
  end

  assign w_rst_n = reg_rst_sync[1];

  // Latch the last-pixel pulse as a visible, steady LED level.
  // Reset clears the LED. A valid input pixel for the next image also clears it.
  // During idle cycles, the register holds its previous value.
  always_ff @(posedge CLOCK_50 or negedge w_rst_n) begin : p_ff_frame_done_led
    if (!w_rst_n) begin
      reg_frame_done_led <= 1'b0;
    end else if (w_frame_done) begin
      reg_frame_done_led <= 1'b1;
    end else if (reg_pix_in_valid) begin
      reg_frame_done_led <= 1'b0;
    end
  end

  assign LEDR0 = reg_frame_done_led;

  // Connect RXD and TXD to the GPIO pads and use the synchronized board reset.
  // RX supplies the input RAM write byte. TX takes its byte from the output RAM.
  // The controller will drive RX ready and TX valid when it owns the RAM ports.
  // The top keeps both handshakes inactive until the image controller is added.
  uart #(
    .PARA_DIV_INT (PARA_UART_DIV_INT),
    .PARA_FRT     (PARA_UART_FRT)
  ) u_uart (
    .i_clk            (CLOCK_50),
    .ni_rst           (w_rst_n),
    .i_rxd            (UART_RXD),
    .o_txd            (UART_TXD),
    .i_tx_data        (w_tx_data),
    .i_tx_valid       (1'b0),
    .o_tx_ready       (),
    .o_tx_byte_done   (),
    .o_rx_data        (w_rx_data),
    .o_rx_valid       (),
    .i_rx_ready       (1'b0),
    .o_rx_framing_err (),
    .o_rx_overrun     (),
    .o_rx_full        ()
  );

  // Controller connection points for both single-port RAMs. It will sequence
  // receive, process, and transmit phases and supply the address in each phase.
  // The current stage keeps access enables low and both addresses at zero.
  assign w_ram_in_rd  = 1'b0;
  assign w_ram_in_wr  = 1'b0;
  assign w_ram_out_rd = 1'b0;
  assign w_ram_out_wr = 1'b0;

  // During receive, store one FIFO byte at the selected address on a write edge.
  // During processing, read one stored pixel per requested edge into w_pix_in.
  // The shared enable activates either operation, with i_wr_en selecting write.
  frame_ram #(
    .PARA_ADDR_WIDTH (LPARA_RAM_ADDR_WIDTH)
  ) u_ram_in (
    .i_clk     (CLOCK_50),
    .i_en      (w_ram_in_rd | w_ram_in_wr),
    .i_wr_en   (w_ram_in_wr),
    .i_addr    ('0),
    .i_wr_data (w_rx_data),
    .o_rd_data (w_pix_in)
  );

  // Register the read indication on the same edge that updates the RAM output.
  // The pixel and reg_pix_in_valid are then stable for denoise to sample at the
  // following edge. A write or an idle access clears the valid indication.
  always_ff @(posedge CLOCK_50 or negedge w_rst_n) begin : p_ff_pix_in_valid
    if (!w_rst_n) begin
      reg_pix_in_valid <= 1'b0;
    end else begin
      reg_pix_in_valid <= w_ram_in_rd & ~w_ram_in_wr;
    end
  end

  // Feed the pixel and its registered valid flag to switching median and
  // bilateral filtering. Use a fixed switching median threshold of 50.
  // Each valid result can be stored in output RAM. The final result also
  // pulses w_frame_done to set the board LED.
  subblock_noise_reduction u_denoise (
    .i_clk        (CLOCK_50),
    .ni_rst       (w_rst_n),
    .i_ready      (reg_pix_in_valid),
    .threshold_i  (8'd50),
    .i_pix        (w_pix_in),
    .valid_o      (w_pix_out_valid),
    .pix_filt_o   (w_pix_out),
    .o_frame_done (w_frame_done)
  );

  // Qualify the output RAM write with both the processing phase and pixel valid.
  assign w_ram_out_write = w_ram_out_wr & w_pix_out_valid;

  // Store valid denoise results during processing. During transmission, read
  // the selected result byte into w_tx_data for the TX byte handoff.
  // The controller supplies the address and schedules these phases separately.
  frame_ram #(
    .PARA_ADDR_WIDTH (LPARA_RAM_ADDR_WIDTH)
  ) u_ram_out (
    .i_clk     (CLOCK_50),
    .i_en      (w_ram_out_rd | w_ram_out_write),
    .i_wr_en   (w_ram_out_write),
    .i_addr    ('0),
    .i_wr_data (w_pix_out),
    .o_rd_data (w_tx_data)
  );

endmodule
