// Project         : Sub Block ISP - Noise Reduction
// Module          : Noise Reduction 
// File            : subblock_noise_reduction.sv
// Author          : Chau Tran Vinh Lam - vinhlamchautran572@gmail.com
// Create date     : 25/10/2026
// Updated date    : 25/10/2026
//=============================================================================================================
import package_param::*;

// Accept one 8-bit pixel on each cycle enabled by i_ready. Chain switching
// median and bilateral filtering and report each valid result in raster order.
module subblock_noise_reduction #(
  localparam logic [31:0] LPARA_FRAME_PIXELS = WIDTH * LENGTH,
  localparam logic [31:0] LPARA_WINDOW_FLUSH = WIDTH + 2,
  localparam logic [31:0] LPARA_FRAME_STEPS  = LPARA_FRAME_PIXELS + LPARA_WINDOW_FLUSH,
  localparam logic [31:0] LPARA_LAST_PIXEL   = LPARA_FRAME_PIXELS - 1,
  localparam logic [31:0] LPARA_COUNT_WIDTH  = $clog2(LPARA_FRAME_STEPS + 1)
) (
  input  logic                   i_clk,
  input  logic                   ni_rst,
  input  logic                   i_ready,
  input  logic [WIDTH_PIXEL-1:0] threshold_i,
  input  logic [WIDTH_PIXEL-1:0] i_pix,
  output logic                   valid_o,
  output logic [WIDTH_PIXEL-1:0] pix_filt_o,
  output logic                   o_frame_done
);
  logic [LPARA_COUNT_WIDTH-1:0] reg_sm_steps;
  logic [LPARA_COUNT_WIDTH-1:0] reg_ba_steps;
  logic [LPARA_COUNT_WIDTH-1:0] reg_output_count;
  logic                         reg_frame_clear;
  logic                         w_filters_rst_n;
  logic                         w_sm_flush;
  logic                         w_ba_flush;
  logic                         w_sm_step;
  logic                         w_ba_step;
  logic                         w_sm_valid;
  logic                         w_ba_valid;
  logic [WIDTH_PIXEL-1:0]       w_sm_input;
  logic [WIDTH_PIXEL-1:0]       w_sm_pix;
  logic [WIDTH_PIXEL-1:0]       w_ba_input;

  // Extend system reset with a one-clock local reset after the last result.
  // This clears both filter windows before the next frame enters the pipeline.
  assign w_filters_rst_n = ni_rst & ~reg_frame_clear;

  // Switching median advances on i_ready while consuming real input pixels.
  // After the frame, WIDTH + 2 extra steps drain its window. The forced zero
  // supplies a flush input while the window logic replicates border pixels.
  assign w_sm_flush = reg_sm_steps >= LPARA_FRAME_PIXELS;
  assign w_sm_step  = w_filters_rst_n & (w_sm_flush ? reg_sm_steps < LPARA_FRAME_STEPS : i_ready);
  assign w_sm_input = w_sm_flush ? '0 : i_pix;

  // Bilateral advances only on valid median results during the pixel phase.
  // It then runs its own WIDTH + 2 flush steps to emit the remaining windows.
  assign w_ba_flush = reg_ba_steps >= LPARA_FRAME_PIXELS;
  assign w_ba_step  = w_filters_rst_n & (w_ba_flush ? reg_ba_steps < LPARA_FRAME_STEPS : w_sm_valid);
  assign w_ba_input = w_ba_flush ? '0 : w_sm_pix;

  // Qualify every bilateral result with the local reset state. Assert completion
  // together with the valid result whose zero-based index is the last pixel.
  assign valid_o      = w_ba_valid & w_filters_rst_n;
  assign o_frame_done = valid_o & (reg_output_count == LPARA_LAST_PIXEL);

  // Track each filter's accepted window steps independently of valid outputs.
  // Arithmetic results can arrive after both windows have finished advancing.
  // On frame done, schedule a one-clock local clear that resets all three counts.
  always_ff @(posedge i_clk or negedge ni_rst) begin : p_ff_frame_progress
    if (!ni_rst) begin
      reg_sm_steps     <= '0;
      reg_ba_steps     <= '0;
      reg_output_count <= '0;
      reg_frame_clear  <= 1'b0;
    end else if (reg_frame_clear) begin
      reg_sm_steps     <= '0;
      reg_ba_steps     <= '0;
      reg_output_count <= '0;
      reg_frame_clear  <= 1'b0;
    end else begin
      if (w_sm_step) begin
        reg_sm_steps <= reg_sm_steps + 1'b1;
      end
      if (w_ba_step) begin
        reg_ba_steps <= reg_ba_steps + 1'b1;
      end
      if (valid_o) begin
        reg_output_count <= reg_output_count + 1'b1;
      end
      reg_frame_clear <= o_frame_done;
    end
  end

  // Apply the threshold to decide whether the center pixel needs replacement
  // by the window median. Each valid result feeds the bilateral stage.
  switching_median u_switching_median (
    .i_clk        (i_clk),
    .ni_rst       (w_filters_rst_n),
    .i_ready      (w_sm_step),
    .i_threshold  (threshold_i),
    .i_pix        (w_sm_input),
    .o_valid      (w_sm_valid),
    .o_pix_median (w_sm_pix)
  );

  // Build the bilateral window from the median output stream. Return the
  // filtered center pixel and a valid flag after the arithmetic pipeline.
  bilateral_filter u_bilateral_filter (
    .i_clk          (i_clk),
    .ni_rst         (w_filters_rst_n),
    .i_ready        (w_ba_step),
    .i_pix          (w_ba_input),
    .filter_valid_o (w_ba_valid),
    .o_pix_filter   (pix_filt_o)
  );
endmodule
