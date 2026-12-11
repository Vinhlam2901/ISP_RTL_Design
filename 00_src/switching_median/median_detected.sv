//=============================================================================================================
// Project         : Switching Median
// Module          : Median Detection 
// File            : median_detected.sv
// Author          : Chau Tran Vinh Lam - vinhlamchautran572@gmail.com
// Create date     : 24/08/2026
// Updated date    : 25/10/2026
//=============================================================================================================
import package_param::*;
module median_detected (
	input  logic [2:0][WIDTH_PIXEL-1:0] compare_pixels,
	output logic      [WIDTH_PIXEL-1:0] px_deviation_abs
);
//=========================DEVIATION_FINDING==================================
	logic                   cout_plus;
	logic                   cout_sub;
	logic [WIDTH_PIXEL-1:0] px_side_plus;
	logic [WIDTH_PIXEL:0]   px_side_plus_ext;
  logic [WIDTH_PIXEL:0]   w_center_doubled;
	logic [WIDTH_PIXEL:0]   px_deviation;
	logic [WIDTH_PIXEL+1:0] px_deviation_ext;
  logic [WIDTH_PIXEL+1:0] w_magnitude;
//=========================DEVIATION_FINDING==================================
  //---------2_SIDES_PX_PLUS---------------------------------------
  cla_nbit # (
    .WIDTH_CLA(WIDTH_PIXEL)
  )side_plus (
    .a(compare_pixels[0]),
    .b(compare_pixels[2]), 
    .cin(1'b0),
    .sum(px_side_plus),
    .cout(cout_plus)
  );
  assign px_side_plus_ext = {cout_plus, px_side_plus};
  //--------SHIFT_LEFT_CENTER_PX------------------------------------
  assign w_center_doubled = {compare_pixels[1], 1'b0};
  //---------------PX_DEVIATION------------------------------------
  cla_nbit # (
    .WIDTH_CLA(WIDTH_PIXEL + 1)
  )subtract_side_center (
    .a(px_side_plus_ext),
    .b(~w_center_doubled),
    .cin(1'b1),
    .sum(px_deviation),
    .cout(cout_sub)
  );
  // Subtraction carry-out means no borrow, so invert it to recover the sign.
  assign px_deviation_ext = {~cout_sub, px_deviation};
  //------------PX_ABSOLUTE-----------------------------------------
  assign w_magnitude = px_deviation_ext[WIDTH_PIXEL+1] ? (~px_deviation_ext + 1'b1) : px_deviation_ext;
  // The magnitude is at most 510 for 8-bit pixels, so bit 8 detects overflow.
  assign px_deviation_abs = w_magnitude[WIDTH_PIXEL] ? '1 : w_magnitude[WIDTH_PIXEL-1:0];
endmodule
