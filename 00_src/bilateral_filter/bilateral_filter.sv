//=============================================================================================================
// Project         : Bilateral Filter
// Module          : Bilateral Filter
// File            : bilateral_filter.sv
// Author          : Chau Tran Vinh Lam - vinhlamchautran572@gmail.com
// Create date     : 09/09/2026
// Updated date    : 25/10/2026
//=============================================================================================================
import package_param::*;
module bilateral_filter (
	input  logic      	           i_clk,
	input  logic      	           ni_rst,
	input  logic      	           i_ready,
	input  logic [WIDTH_PIXEL-1:0] i_pix,
  output logic                   filter_valid_o,
	output logic [WIDTH_PIXEL-1:0] o_pix_filter
);
//==============DECLARATION=======================================================================================
  logic                        compute_start;
  logic                        mac_valid_o;
  logic [WIDTH_REM-1:0]        remain_o;
  //----------------window_pixel--------------------------
	logic [8:0][WIDTH_PIXEL-1:0] compute_pixels;
  //---------------compute_intensity_difference------------
  logic [7:0]                  cout_diff;
  logic [WIDTH_PIXEL-1:0]      diff_center_00, diff_center_01, diff_center_02;
  logic [WIDTH_PIXEL-1:0]      diff_center_10, diff_center_12;
  logic [WIDTH_PIXEL-1:0]      diff_center_20, diff_center_21, diff_center_22;
  logic [WIDTH_PIXEL:0]        abs_diff_00, abs_diff_01, abs_diff_02;
  logic [WIDTH_PIXEL:0]        abs_diff_10, abs_diff_12;
  logic [WIDTH_PIXEL:0]        abs_diff_20, abs_diff_21, abs_diff_22;
  //---------------ws_lut----------------------------------
  logic [7:0]                  awr_00, awr_01, awr_02;
  logic [7:0]                  awr_10, awr_11, awr_12;
  logic [7:0]                  awr_20, awr_21, awr_22;
  logic [9:0]                  wmul_00, wmul_01, wmul_02;
  logic [9:0]                  wmul_10, wmul_11, wmul_12;
  logic [9:0]                  wmul_20, wmul_21, wmul_22;
  logic [8:0][9:0]             mac_wc_array;
  logic [21:0]                 mac_num_out;
  logic [12:0]                 mac_den_out;
  //----------------pipeline--------------------------------
  logic            [1:0]       valid_shift_reg;
  STAGE1_ABS                   stage1_reg, stage1_next;
  STAGE2_LUT                   stage2_reg, stage2_next;
//==============INSTANTIATION WINDOW GENERATOR====================================================================
  window_generator_3x3 image_coordinated (
    .i_clk          (i_clk),
    .ni_rst         (ni_rst),
    .i_ready        (i_ready),
    .i_pix          (i_pix),
    .o_valid_window (compute_start),
    .window_00      (compute_pixels[0]), .window_01(compute_pixels[1]), .window_02(compute_pixels[2]),
    .window_10      (compute_pixels[3]), .window_11(compute_pixels[4]), .window_12(compute_pixels[5]),
    .window_20      (compute_pixels[6]), .window_21(compute_pixels[7]), .window_22(compute_pixels[8])
  );
//===========================COMPUTE_INTENSITY_DIFFERENCE==============================================
  cla_nbit # (.WIDTH_CLA(8)) diff_11_00 (.a(compute_pixels[4]),.b(~compute_pixels[0]), .cin(1'b1),.sum(diff_center_00),.cout(cout_diff[0]));
  cla_nbit # (.WIDTH_CLA(8)) diff_11_01 (.a(compute_pixels[4]),.b(~compute_pixels[1]), .cin(1'b1),.sum(diff_center_01),.cout(cout_diff[1]));
  cla_nbit # (.WIDTH_CLA(8)) diff_11_02 (.a(compute_pixels[4]),.b(~compute_pixels[2]), .cin(1'b1),.sum(diff_center_02),.cout(cout_diff[2]));
  cla_nbit # (.WIDTH_CLA(8)) diff_11_10 (.a(compute_pixels[4]),.b(~compute_pixels[3]), .cin(1'b1),.sum(diff_center_10),.cout(cout_diff[3]));
  cla_nbit # (.WIDTH_CLA(8)) diff_11_12 (.a(compute_pixels[4]),.b(~compute_pixels[5]), .cin(1'b1),.sum(diff_center_12),.cout(cout_diff[4]));
  cla_nbit # (.WIDTH_CLA(8)) diff_11_20 (.a(compute_pixels[4]),.b(~compute_pixels[6]), .cin(1'b1),.sum(diff_center_20),.cout(cout_diff[5]));
  cla_nbit # (.WIDTH_CLA(8)) diff_11_21 (.a(compute_pixels[4]),.b(~compute_pixels[7]), .cin(1'b1),.sum(diff_center_21),.cout(cout_diff[6]));
  cla_nbit # (.WIDTH_CLA(8)) diff_11_22 (.a(compute_pixels[4]),.b(~compute_pixels[8]), .cin(1'b1),.sum(diff_center_22),.cout(cout_diff[7]));
//========================PIPELINE CONTROL========================================================================
  // i_ready advances the window. The arithmetic stages advance every clock.
  // A missing window inserts an invalid slot and does not stall older results.
  always_ff @(posedge i_clk or negedge ni_rst) begin : valid_tracking_register
    if (~ni_rst) begin
      valid_shift_reg <= '0;
    end else begin
      valid_shift_reg <= {valid_shift_reg[0], compute_start};
    end
  end
  //========================STAGE 1:ABS=======================================================
  always_comb begin : stage1_comb
    //-------------INTENSITY_DIFFERENCE------------------------
    stage1_next.diff[0]   = diff_center_00;
    stage1_next.diff[1]   = diff_center_01;
    stage1_next.diff[2]   = diff_center_02;
    stage1_next.diff[3]   = diff_center_10;
    stage1_next.diff[4]   = 8'd0;
    stage1_next.diff[5]   = diff_center_12;
    stage1_next.diff[6]   = diff_center_20;
    stage1_next.diff[7]   = diff_center_21;
    stage1_next.diff[8]   = diff_center_22;
    //-------------PREVIOUS_PIXEL_COMPUTE------------------------
    stage1_next.pre_px    = compute_pixels;
    stage1_next.cout_diff = cout_diff;
  end
  always_ff @(posedge i_clk or negedge ni_rst) begin : stage1_register
    if(~ni_rst) begin
      stage1_reg <= '0;
    end else if (compute_start) begin
      stage1_reg <= stage1_next;
    end
  end
  //------------------ABSOLUTE VALUE LOGIC--------------------------------------
  always_comb begin
    abs_diff_00 = stage1_reg.cout_diff[0] ? {1'b0, stage1_reg.diff[0]} : (~{1'b0, stage1_reg.diff[0]} + 1'b1);
    abs_diff_01 = stage1_reg.cout_diff[1] ? {1'b0, stage1_reg.diff[1]} : (~{1'b0, stage1_reg.diff[1]} + 1'b1);
    abs_diff_02 = stage1_reg.cout_diff[2] ? {1'b0, stage1_reg.diff[2]} : (~{1'b0, stage1_reg.diff[2]} + 1'b1);
    abs_diff_10 = stage1_reg.cout_diff[3] ? {1'b0, stage1_reg.diff[3]} : (~{1'b0, stage1_reg.diff[3]} + 1'b1);
    abs_diff_12 = stage1_reg.cout_diff[4] ? {1'b0, stage1_reg.diff[5]} : (~{1'b0, stage1_reg.diff[5]} + 1'b1);
    abs_diff_20 = stage1_reg.cout_diff[5] ? {1'b0, stage1_reg.diff[6]} : (~{1'b0, stage1_reg.diff[6]} + 1'b1);
    abs_diff_21 = stage1_reg.cout_diff[6] ? {1'b0, stage1_reg.diff[7]} : (~{1'b0, stage1_reg.diff[7]} + 1'b1);
    abs_diff_22 = stage1_reg.cout_diff[7] ? {1'b0, stage1_reg.diff[8]} : (~{1'b0, stage1_reg.diff[8]} + 1'b1);
  end
  //========================STAGE 2:LUT=======================================================
  always_comb begin : stage2_comb
    //-------------INTENSITY_DIFFERENCE------------------------
    stage2_next.abs_diff[0] = abs_diff_00[WIDTH_PIXEL-1:0];
    stage2_next.abs_diff[1] = abs_diff_01[WIDTH_PIXEL-1:0];
    stage2_next.abs_diff[2] = abs_diff_02[WIDTH_PIXEL-1:0];
    stage2_next.abs_diff[3] = abs_diff_10[WIDTH_PIXEL-1:0];
    stage2_next.abs_diff[4] = 8'd0;
    stage2_next.abs_diff[5] = abs_diff_12[WIDTH_PIXEL-1:0];
    stage2_next.abs_diff[6] = abs_diff_20[WIDTH_PIXEL-1:0];
    stage2_next.abs_diff[7] = abs_diff_21[WIDTH_PIXEL-1:0];
    stage2_next.abs_diff[8] = abs_diff_22[WIDTH_PIXEL-1:0];
    //-------------PREVIOUS_PIXEL_COMPUTE------------------------
    stage2_next.pre_px  = stage1_reg.pre_px;
  end
  always_ff @(posedge i_clk or negedge ni_rst) begin : stage2_register
    if(~ni_rst) begin
      stage2_reg <= '0;
    end else if (valid_shift_reg[0]) begin
      stage2_reg <= stage2_next;
    end
  end
//======================WEIGHTED_INTENSITY_RANGE_LUT========= ========================================================================
  weighted_range_lut ws_lut_00 (.delta_i(stage2_reg.abs_diff[0]),.awr_o(awr_00));
  weighted_range_lut ws_lut_01 (.delta_i(stage2_reg.abs_diff[1]),.awr_o(awr_01));
  weighted_range_lut ws_lut_02 (.delta_i(stage2_reg.abs_diff[2]),.awr_o(awr_02));
  weighted_range_lut ws_lut_10 (.delta_i(stage2_reg.abs_diff[3]),.awr_o(awr_10));
  weighted_range_lut ws_lut_11 (.delta_i(stage2_reg.abs_diff[4]),.awr_o(awr_11));
  weighted_range_lut ws_lut_12 (.delta_i(stage2_reg.abs_diff[5]),.awr_o(awr_12));
  weighted_range_lut ws_lut_20 (.delta_i(stage2_reg.abs_diff[6]),.awr_o(awr_20));
  weighted_range_lut ws_lut_21 (.delta_i(stage2_reg.abs_diff[7]),.awr_o(awr_21));
  weighted_range_lut ws_lut_22 (.delta_i(stage2_reg.abs_diff[8]),.awr_o(awr_22));
//=====================WS_WP_CONVOLUTION=============================================================================
  coefficiency_mul ws_wp_mul (
    .awr_00 (awr_00 ), .awr_01 (awr_01 ), .awr_02 (awr_02 ), 
    .awr_10 (awr_10 ), .awr_11 (awr_11 ), .awr_12 (awr_12 ),
    .awr_20 (awr_20 ), .awr_21 (awr_21 ), .awr_22 (awr_22 ),
    .wmul_00(wmul_00), .wmul_01(wmul_01), .wmul_02(wmul_02),
    .wmul_10(wmul_10), .wmul_11(wmul_11), .wmul_12(wmul_12),
    .wmul_20(wmul_20), .wmul_21(wmul_21), .wmul_22(wmul_22)
  );
  always_comb begin : pack_weights
    mac_wc_array[0] = wmul_00; mac_wc_array[1] = wmul_01; mac_wc_array[2] = wmul_02;
    mac_wc_array[3] = wmul_10; mac_wc_array[4] = wmul_11; mac_wc_array[5] = wmul_12;
    mac_wc_array[6] = wmul_20; mac_wc_array[7] = wmul_21; mac_wc_array[8] = wmul_22;
  end
//========================STAGE 3:COMPUTE_MAC_NUMERATOR_DENOMINATOR=======================================================
  mac_bilateral mac_bilateral (
    .i_clk        (i_clk),
    .ni_rst       (ni_rst),
    .i_mac_en     (valid_shift_reg[1]),
    .i_px         (stage2_reg.pre_px),
    .i_wc         (mac_wc_array),
    .o_mac_valid  (mac_valid_o),
    .o_mac_num_out(mac_num_out),
    .o_mac_den_out(mac_den_out)
  );
//========================STAGE 3:DIVISION=======================================================
  // Match the free-running MAC so every valid numerator reaches the divider.
  div_pipeline div_out (
    .i_clk   (i_clk),
    .ni_rst  (ni_rst),
    .i_ready (1'b1),
    .i_valid (mac_valid_o),
    .i_rem   (mac_num_out[21:8]), 
    .i_quoti (mac_num_out[7:0]), 
    .i_den   (mac_den_out), 
    .o_valid (filter_valid_o), 
    .o_remain(remain_o), 
    .o_quoti (o_pix_filter)
  );
endmodule
